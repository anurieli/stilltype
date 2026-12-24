import AVFoundation
import AppKit
import DictationCore
import Foundation

struct BenchCase: Codable {
  var raw: String
  var expected: String
  var label: String
  var terms: [String: String]?
}
struct Sample: Codable {
  var file: String
  var expected: String
  var group: String
}
enum Verification {
  static func write(_ object: Any, _ url: URL) throws {
    try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
      .write(to: url, options: .atomic)
  }
  static func now() -> Double { ProcessInfo.processInfo.systemUptime }
  @MainActor static func run(_ args: [String]) async throws {
    if args[0] == "--verify-workflow" {
      try await WorkflowCheck.run(args)
      return
    }
    guard args.count == 5 else {
      throw Issue("Usage: OpenSpeech --benchmark RESOURCES RUNTIME FIXTURES RESULTS")
    }
    let base = URL(fileURLWithPath: args[1])
    let runtime = URL(fileURLWithPath: args[2])
    let fixtures = URL(fileURLWithPath: args[3])
    let results = URL(fileURLWithPath: args[4])
    try Files.dir(results)
    let cases = try JSONDecoder().decode(
      [BenchCase].self, from: Data(contentsOf: fixtures.appendingPathComponent("cleanup.json")))
    let samples = try JSONDecoder().decode(
      [Sample].self, from: Data(contentsOf: fixtures.appendingPathComponent("audio.json")))
    let speech = SpeechEngine()
    let engine = CleanupEngine()
    let t = now()
    try await speech.prepare(folder: base.appendingPathComponent("Models/Speech"))
    let load = now() - t
    var recognized = [[String: Any]]()
    for sample in samples {
      let path = fixtures.appendingPathComponent(sample.file)
      let audio = try AVAudioFile(forReading: path)
      let start = now()
      let raw = try await speech.transcribe(path)
      recognized.append([
        "file": sample.file, "source": sample.group,
        "audio_seconds": Double(audio.length) / audio.processingFormat.sampleRate,
        "expected": sample.expected, "raw": raw, "seconds": now() - start,
      ])
    }
    try write(
      ["load_seconds": load, "samples": recognized], results.appendingPathComponent("speech.json"))
    let models = try Files.catalog(base)
    for model in models {
      guard let path = Files.model(model, resources: base) else { continue }
      let start = now()
      try await engine.prepare(model: path, runtime: runtime)
      let loadSeconds = now() - start
      var rows = [[String: Any]]()
      for c in cases {
        let terms = (c.terms ?? [:]).map { Term($0.key, $0.value) }
        let prompt = FormatterEngine.prompt(.light, .standard, terms: terms)
        let began = now()
        let result = try await engine.edit(c.raw, mode: .light, terms: terms, instruction: prompt)
        rows.append([
          "label": c.label, "input": c.raw, "expected": c.expected, "output": result.0,
          "guard": result.1 ?? "", "seconds": now() - began,
        ])
      }
      var endToEnd = [[String: Any]]()
      for sample in recognized {
        let raw = sample["raw"] as! String
        let t = now()
        let (clean, detail) = try await engine.edit(
          raw, mode: .light, terms: [],
          instruction: FormatterEngine.prompt(.light, .standard, terms: []))
        endToEnd.append([
          "file": sample["file"]!, "clean": clean,
          "asr_plus_cleanup_seconds": (sample["seconds"] as! Double) + now() - t,
          "guard": detail ?? "",
        ])
      }
      try write(
        [
          "model": model.name, "load_seconds": loadSeconds, "cases": rows,
          "audio_pipeline": endToEnd,
        ], results.appendingPathComponent(model.id + ".json"))
      await engine.stop()
    }
  }
}

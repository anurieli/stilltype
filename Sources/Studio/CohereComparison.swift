import FluidAudio
import Foundation

enum CohereComparison {
  static func run(_ args: [String]) async throws {
    guard args.count == 5, ["Cohere2", "CohereNano"].contains(args[1]) else {
      throw Issue(
        "Usage: OpenSpeech --compare-speech Cohere2|CohereNano MODEL_FOLDER FIXTURES REPORT")
    }
    let folder = URL(fileURLWithPath: args[2])
    let fixtures = URL(fileURLWithPath: args[3])
    let start = Verification.now()
    let loaded = try await CoherePipeline.loadModels(
      encoderDir: folder, decoderDir: folder, vocabDir: folder,
      model: args[1] == "Cohere2" ? .transcribe2 : .transcribe2Nano, wordTimestamps: false)
    let load = Verification.now() - start
    let pipeline = CoherePipeline()
    let converter = AudioConverter(sampleRate: 16000)
    let cases = try JSONDecoder().decode(
      [Sample].self, from: Data(contentsOf: fixtures.appendingPathComponent("audio.json")))
    var rows = [[String: Any]]()
    for c in cases {
      let before = Verification.now()
      let samples = try converter.resampleAudioFile(fixtures.appendingPathComponent(c.file))
      let result = try await pipeline.transcribeLong(
        audio: samples, models: loaded, language: nil, transcriptMode: .verbatim)
      rows.append([
        "file": c.file, "source": c.group, "audio_seconds": Double(samples.count) / 16000,
        "expected": c.expected, "raw": result.text, "seconds": Verification.now() - before,
      ])
    }
    try Verification.write(
      ["model": args[1], "load_seconds": load, "samples": rows], URL(fileURLWithPath: args[4]))
  }
}

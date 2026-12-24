import AppKit
import DictationCore
import Testing
@testable import Studio

@MainActor struct LocalDataTests {
  @Test func independentDeletionStorageFeedbackAndOldPreferences() throws {
    let root = Files.fm.temporaryDirectory.appendingPathComponent("OpenSpeech-data-test-" + UUID().uuidString)
    defer { try? Files.fm.removeItem(at: root) }
    try Files.dir(root.appendingPathComponent("Recordings"))
    let s = Studio(root: root)
    let prefs = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(Preferences()))
    #expect(prefs.showMenuBarIcon == nil && prefs.diagnosticLogging == nil)
    #expect(s.showsMenuIcon)
    s.library.preferences.showMenuBarIcon = false
    s.library.preferences.diagnosticLogging = false
    var e = Entry(raw: "original", clean: "correctable", model: "fixture", mode: .light, profile: .standard,
                  application: "Test", seconds: 2, asrSeconds: 0.1, cleanSeconds: 0.1, dictionary: [], instruction: "Edit")
    e.approved = true
    e.correction = "approved"
    e.audioFile = e.id.uuidString + ".wav"
    let wav = try #require(s.recordingURL(e.audioFile!))
    try Data(repeating: 7, count: 4096).write(to: wav)
    var other = e
    other.id = UUID(); other.audioFile = nil; other.approved = false
    other.instruction = FormatterEngine.prompt(.light, .standard, terms: [], examples: [e])
    s.library.entries = [e, other]
    #expect(s.commit(s.library))
    #expect(s.note("Keep the keyboard shortcut", category: "Idea"))
    let measured = StorageUsage.measure(root: root, resources: root.appendingPathComponent("bundle"))
    #expect(measured.recordings == 4096 && measured.library > 0 && measured.total >= 4096)
    s.remove(.audio(e.id))
    #expect(!Files.fm.fileExists(atPath: wav.path))
    #expect(s.library.entries[0].audioFile == nil && s.library.entries[0].approved)
    #expect(!((try Training.jsonl(s.library.entries)).isEmpty))
    s.remove(.entry(e.id))
    #expect(s.library.entries.count == 1 && !s.library.entries[0].instruction.contains(" → "))
    #expect(try Training.jsonl(s.library.entries).isEmpty)
    #expect(s.recordingURL("../Library.json") == nil)
    try Data([1]).write(to: root.appendingPathComponent("Recordings/orphan.wav"))
    s.remove(.allEntries)
    #expect(s.library.entries.isEmpty && !Files.fm.fileExists(atPath: root.appendingPathComponent("Recordings/orphan.wav").path))
    let saved = try JSONDecoder().decode(Library.self, from: Data(contentsOf: root.appendingPathComponent("Library.json")))
    #expect(saved.feedback?.first?.text == "Keep the keyboard shortcut" && saved.preferences.showMenuBarIcon == false)
    s.remove(.note(try #require(saved.feedback?.first?.id)))
    #expect(s.library.feedback?.isEmpty == true)
  }

  @Test func diagnosticsAreBoundedAndClearable() throws {
    let root = Files.fm.temporaryDirectory.appendingPathComponent("OpenSpeech-log-test-" + UUID().uuidString)
    defer { try? Files.fm.removeItem(at: root) }
    let log = LocalDiagnostics(root: root, capacity: 420)
    for _ in 0..<40 { log.append(DiagnosticLine(event: .transcribed, session: UUID(), milliseconds: 72)) }
    let events = log.recent()
    #expect(events.last?.event == .transcribed && events.count < 40)
    let usage = StorageUsage.measure(root: root, resources: root)
    #expect(usage.logs > 0 && usage.logs <= 840)
    let data = try Data(contentsOf: log.directory.appendingPathComponent("events.jsonl"))
    let line = try #require(data.split(separator: 10).first)
    let payload = try #require(JSONSerialization.jsonObject(with: Data(line)) as? [String: Any])
    #expect(Set(payload.keys) == Set(["time","event","session","milliseconds"]))
    try log.clear()
    #expect(log.recent().isEmpty && StorageUsage.measure(root: root, resources: root).logs == 0)
  }
}

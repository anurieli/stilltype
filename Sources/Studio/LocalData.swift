import AppKit
import DictationCore
import Foundation

struct FeedbackNote: Codable, Identifiable {
  var id = UUID()
  var date = Date()
  var category: String
  var text: String
  var version: String
}

enum DiagnosticEvent: String, Codable {
  case launched, permissionsChanged, modelsReady, modelFailure, recordingStarted, recordingFailed
  case paused, resumed, cancelling, kept, cancelled, transcribed, cleanupFallback, delivery, pasteBack, undo
  case processingFailed, libraryChanged, transformRequested, transformed, transformFailed
}

/// Only operational fields are accepted here. Transcript, clipboard and field content
/// have no representation in this schema.
struct DiagnosticLine: Codable {
  var time = Date()
  var event: DiagnosticEvent
  var session: UUID?
  var milliseconds: Int?
  var model: String?
  var outcome: String?
  var errorCode: Int?
  var microphone: Bool?
  var accessibility: Bool?
  var shortcuts: Bool?
}

final class LocalDiagnostics: @unchecked Sendable {
  let directory: URL
  private let queue = DispatchQueue(label: "local.openspeech.diagnostics", qos: .utility)
  private let capacity: Int
  init(root: URL, capacity: Int = 512 * 1024) {
    directory = root.appendingPathComponent("Diagnostics", isDirectory: true)
    self.capacity = capacity
  }
  private var current: URL { directory.appendingPathComponent("events.jsonl") }
  private var previous: URL { directory.appendingPathComponent("previous.jsonl") }
  func append(_ line: DiagnosticLine) {
    queue.async { [self] in
      let fm = FileManager.default
      do {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        var bytes = try encoder.encode(line)
        bytes.append(10)
        try Files.dir(directory)
        if fm.fileExists(atPath: current.path) {
          let size = try current.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
          if size + bytes.count > capacity {
            if fm.fileExists(atPath: previous.path) { try fm.removeItem(at: previous) }
            try fm.moveItem(at: current, to: previous)
          }
        }
        if !fm.fileExists(atPath: current.path) {
          guard fm.createFile(atPath: current.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { return }
        }
        let handle = try FileHandle(forWritingTo: current)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: bytes)
      } catch {
        NSLog("OpenSpeech could not write its local diagnostic log (%ld).", (error as NSError).code)
      }
    }
  }
  func clear() throws {
    try queue.sync {
      for url in [previous, current] where FileManager.default.fileExists(atPath: url.path) {
        try FileManager.default.removeItem(at: url)
      }
    }
  }
  func recent() -> [DiagnosticLine] {
    queue.sync {
      let decoder = JSONDecoder()
      decoder.dateDecodingStrategy = .iso8601
      return [previous, current].compactMap { try? Data(contentsOf: $0) }
        .flatMap { $0.split(separator: 10).suffix(30).compactMap { try? decoder.decode(DiagnosticLine.self, from: Data($0)) } }
        .suffix(30).reversed()
    }
  }
}

struct StorageUsage: Sendable {
  var recordings = 0, library = 0, logs = 0, temporary = 0, models = 0
  var total: Int { recordings + library + logs + temporary + models }
  static func measure(root: URL, resources: URL) -> Self {
    let fm = FileManager.default
    let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
    func bytes(_ url: URL) -> Int {
      guard let attributes = try? url.resourceValues(forKeys: keys), attributes.isSymbolicLink != true else { return 0 }
      if attributes.isRegularFile == true { return attributes.fileSize ?? 0 }
      guard let files = fm.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else { return 0 }
      var count = 0
      for case let child as URL in files {
        guard let v = try? child.resourceValues(forKeys: keys) else { continue }
        if v.isSymbolicLink == true { files.skipDescendants(); continue }
        if v.isRegularFile == true { count += v.fileSize ?? 0 }
      }
      return count
    }
    return Self(recordings: bytes(root.appendingPathComponent("Recordings")), library: bytes(root.appendingPathComponent("Library.json")),
      logs: bytes(root.appendingPathComponent("Diagnostics")), temporary: bytes(root.appendingPathComponent("Temporary")),
      models: bytes(root.appendingPathComponent("Models")) + bytes(resources.appendingPathComponent("Models")))
  }
}

enum DataRemoval {
  case audio(UUID), entry(UUID), allAudio, allEntries, logs, note(UUID)
  var title: String {
    switch self {
    case .audio: return "Delete this recording?"
    case .entry: return "Delete this dictation?"
    case .allAudio: return "Delete all retained audio?"
    case .allEntries: return "Delete all dictations?"
    case .logs: return "Clear diagnostic logs?"
    case .note: return "Delete this feedback note?"
    }
  }
  var detail: String {
    switch self {
    case .audio, .allAudio: return "The audio files are permanently deleted. Transcripts, corrections and training approvals are kept."
    case .entry, .allEntries: return "This permanently deletes the selected transcripts, their recordings, corrections and approvals. Previously exported files are yours to manage."
    case .logs: return "This removes all local diagnostic events."
    case .note: return "This permanently removes the saved note from this Mac."
    }
  }
}

extension Studio {
  var showsMenuIcon: Bool { library.preferences.showMenuBarIcon ?? true }
  func log(_ event: DiagnosticEvent, session: UUID? = nil, seconds: Double? = nil,
           model: String? = nil, outcome: String? = nil, errorCode: Int? = nil) {
    guard library.preferences.diagnosticLogging ?? true else { return }
    diagnostics.append(DiagnosticLine(event: event, session: session,
      milliseconds: seconds.map { Int(($0 * 1000).rounded()) }, model: model, outcome: outcome, errorCode: errorCode,
      microphone: (event == .permissionsChanged || event == .launched) ? mic : nil,
      accessibility: (event == .permissionsChanged || event == .launched) ? access : nil,
      shortcuts: (event == .permissionsChanged || event == .launched) ? keysReady : nil))
  }
  func note(_ text: String, category: String) -> Bool {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty, value.count <= 4000 else { return false }
    var next = library
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development"
    next.feedback = [FeedbackNote(category: category, text: value, version: version)] + (next.feedback ?? [])
    return commit(next)
  }
  func recordingURL(_ filename: String) -> URL? {
    guard filename == (filename as NSString).lastPathComponent,
          filename.lowercased().hasSuffix(".wav"), !filename.hasPrefix(".") else { return nil }
    return root.appendingPathComponent("Recordings").appendingPathComponent(filename)
  }
  func remove(_ choice: DataRemoval) {
    guard canChangeData else { message = "Finish the current dictation before deleting data."; return }
    do {
      var next = library
      var files = [URL]()
      switch choice {
      case .logs:
        try diagnostics.clear()
        dataRevision += 1
        return
      case .note(let id):
        next.feedback?.removeAll { $0.id == id }
      case .audio(let id), .entry(let id):
        guard let i = next.entries.firstIndex(where: { $0.id == id }) else { return }
        if let filename = next.entries[i].audioFile, let url = recordingURL(filename) { files.append(url) }
        if case .entry = choice {
          let removed = next.entries.remove(at: i)
          // Older prompts may contain a prior approved example. Rebuild those prompts
          // from the surviving settings before saving the deletion.
          scrubExample(from: &next, removed: removed)
        } else { next.entries[i].audioFile = nil }
      case .allAudio, .allEntries:
        let location = root.appendingPathComponent("Recordings")
        if Files.fm.fileExists(atPath: location.path) {
          files = try Files.fm.contentsOfDirectory(at: location, includingPropertiesForKeys: nil)
            .filter { recordingURL($0.lastPathComponent) != nil }
        }
        if case .allEntries = choice { next.entries.removeAll() }
        else { for i in next.entries.indices { next.entries[i].audioFile = nil } }
      }
      for url in files where Files.fm.fileExists(atPath: url.path) { try Files.fm.removeItem(at: url) }
      guard commit(next) else { return }
      if case .entry = choice { dismissReceipt() }
      if case .allEntries = choice { dismissReceipt() }
      log(.libraryChanged, outcome: "deleted")
    } catch { message = "Could not finish deleting data. " + error.localizedDescription }
  }
  private func scrubExample(from next: inout Library, removed: Entry) {
    for i in next.entries.indices {
      let e = next.entries[i]
      if e.instruction.contains("\nExample of this writer's editing preference: " + String(removed.clean.prefix(170)) + " → ") {
        next.entries[i].instruction = FormatterEngine.prompt(e.mode, e.profile, terms: e.dictionary)
      }
    }
  }
}

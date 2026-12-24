import AppKit
import DictationCore
import Testing

@testable import Studio

/// Only runs on an Accessibility-authorized test runner, against child editors
/// created by this test. The packaged app has its own independent permission check.
extension DesktopTests {
  @MainActor struct FieldIntegrationTests {
    @Test(
      .enabled(
        if: ProcessInfo.processInfo.environment["OPENSPEECH_TEST_EDITOR"] != nil
          && AXIsProcessTrusted()))
    func insertAtExternalCaretAndUndo() async throws {
      _ = NSApplication.shared
      let editorBinary = URL(
        fileURLWithPath: ProcessInfo.processInfo.environment["OPENSPEECH_TEST_EDITOR"]!)
      for browser in [false, true] {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(
          "OpenSpeech-field-test-" + UUID().uuidString)
        try Files.dir(dir)
        defer { try? fm.removeItem(at: dir) }
        let process = Process()
        process.executableURL = editorBinary
        process.arguments = [dir.path] + (browser ? ["--web"] : [])
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        let content = {
          (try? String(contentsOf: dir.appendingPathComponent("editor.txt"), encoding: .utf8)) ?? ""
        }
        func wait(_ description: String, _ predicate: () -> Bool) async throws {
          let end = Date().addingTimeInterval(6)
          while !predicate() {
            if Date() > end {
              throw NSError(
                domain: "OpenSpeech.FieldTests", code: 1,
                userInfo: [NSLocalizedDescriptionKey: description])
            }
            try await Task.sleep(nanoseconds: 40_000_000)
          }
        }
        try await wait("Test editor focus") {
          NSWorkspace.shared.frontmostApplication?.processIdentifier == process.processIdentifier
            && content() == "Draft "
        }
        var dest: Destination?
        var original: AXField?
        var before: FieldState?
        try await wait("Readable test caret in " + (browser ? "WebKit" : "AppKit")) {
          guard
            NSWorkspace.shared.frontmostApplication?.processIdentifier == process.processIdentifier
          else { return false }
          original = AXField()
          before = original?.read()
          dest = original.flatMap(Destination.init)
          return dest != nil
        }
        let board = NSPasteboard(name: .init("OpenSpeech-field-" + UUID().uuidString))
        defer { board.releaseGlobally() }
        let receipt = Delivery().send(
          "Ayla ✓", id: UUID(), to: dest, clipboard: Clipboard(board),
          now: ProcessInfo.processInfo.systemUptime, countdown: 5)
        guard case .inserted(let ticket) = receipt else {
          try await Task.sleep(nanoseconds: 300_000_000)
          print(
            "Test editor state", browser, original?.direct as Any, before as Any,
            original?.read() as Any, content())
          throw NSError(
            domain: "OpenSpeech.FieldTests", code: 2,
            userInfo: [
              NSLocalizedDescriptionKey: "Insertion failed in " + (browser ? "WebKit" : "AppKit")
            ])
        }
        try await wait("External field received the text") { content() == "Draft Ayla ✓" }
        #expect(ticket != nil)
        let undone = ticket?.undo(at: ProcessInfo.processInfo.systemUptime)
        #expect(undone == true)
        try await wait("Original value after undo") { content() == "Draft " }
        try Data().write(to: dir.appendingPathComponent("switch-field"))
        try await wait("Second test field focused") {
          fm.fileExists(atPath: dir.appendingPathComponent("second.ready").path)
        }
        let app = Studio(root: dir)
        app.clipboard = Clipboard(board)
        app.library.entries = [
          Entry(
            raw: "Ayla", clean: "Ayla ✓", model: "Test", mode: .light, profile: .standard,
            application: "Test", seconds: 1, asrSeconds: 0, cleanSeconds: 0, dictionary: [],
            instruction: "Edit")
        ]
        guard
          NSWorkspace.shared.frontmostApplication?.processIdentifier == process.processIdentifier
        else { throw NSError(domain: "OpenSpeech.FieldTests", code: 3) }
        app.act(.recall)
        try await wait("Paste Back replaced only the second field selection") {
          let second = try? String(
            contentsOf: dir.appendingPathComponent("second.txt"), encoding: .utf8)
          return second == "Start Ayla ✓ end" && content() == "Draft "
        }
        #expect(app.receipt == "Pasted" && app.previewText.isEmpty)

      }
    }
  }

}

import AppKit
import DictationCore
import Testing

@testable import Studio

extension DesktopTests {
  @MainActor struct ChromiumTests {
    @Test(
      .enabled(
        if: ProcessInfo.processInfo.environment["OPENSPEECH_TEST_CHROME"] == "1"
          && AXIsProcessTrusted()))
    func pasteBackReplacesASelectionInChrome() async throws {
      _ = NSApplication.shared
      let folder = Files.fm.temporaryDirectory.appendingPathComponent(
        "OpenSpeech-chrome-test-" + UUID().uuidString)
      try Files.dir(folder)
      let document = folder.appendingPathComponent("input.html")
      try """
      <meta charset="utf-8"><title>OpenSpeech input test</title><label>Dictation target <textarea autofocus>Start replace-me end</textarea></label>
      <script>const field=document.querySelector('textarea'); function place(){if(field.value==="Start replace-me end"){field.focus();field.setSelectionRange(6,16)}};place();window.addEventListener("focus",place,{once:true});field.oninput=()=>document.title='Received '+field.value;</script>
      """.write(to: document, atomically: true, encoding: .utf8)
      let configuration = NSWorkspace.OpenConfiguration()
      configuration.activates = true
      configuration.createsNewApplicationInstance = true
      configuration.arguments = [
        "--user-data-dir=" + folder.appendingPathComponent("profile").path, "--no-first-run",
        "--no-default-browser-check", "--disable-sync", "--disable-background-networking",
        "--disable-extensions", "--app=" + document.absoluteString,
      ]
      let p = try await NSWorkspace.shared.openApplication(
        at: URL(fileURLWithPath: "/Applications/Google Chrome.app"), configuration: configuration)
      defer {
        if !p.isTerminated { p.terminate() }
        try? Files.fm.removeItem(at: folder)
      }
      func waitFor(_ goal: String, _ check: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(12)
        while !check() {
          if Date() > deadline {
            print(
              "Chrome fixture running", !p.isTerminated, "front",
              NSWorkspace.shared.frontmostApplication?.processIdentifier == p.processIdentifier)
            throw NSError(
              domain: "OpenSpeech.Chrome", code: 1, userInfo: [NSLocalizedDescriptionKey: goal])
          }
          try await Task.sleep(nanoseconds: 70_000_000)
        }
      }
      try await Task.sleep(nanoseconds: 1_000_000_000)
      AXField.prepareAccessibility(
        for: NSRunningApplication(processIdentifier: p.processIdentifier))
      let active = {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == p.processIdentifier
      }
      var field: AXField?
      try await waitFor("Focus and select text in the isolated Chrome profile") {
        guard active() else { return false }
        field = AXField()
        return field?.read() == FieldState("Start replace-me end", NSRange(location: 6, length: 10))
      }
      let model = Studio(root: folder)
      let board = NSPasteboard(name: .init("OpenSpeech-chrome-" + UUID().uuidString))
      defer { board.releaseGlobally() }
      model.clipboard = Clipboard(board)
      model.library.entries = [
        Entry(
          raw: "Ayla", clean: "Ayla ✓", model: "Test", mode: .light, profile: .standard,
          application: "Test", seconds: 1, asrSeconds: 0, cleanSeconds: 0, dictionary: [],
          instruction: "Edit")
      ]
      model.act(.recall)
      try await waitFor("Chrome input event after Paste Back. " + model.receipt) {
        guard active(), let f = field, let window = f.window,
          f.read()?.value == "Start Ayla ✓ end" else { return false }
        var title: CFTypeRef?
        return AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &title)
          == .success && (title as? String ?? "").contains("Received Start Ayla ✓ end")
      }
      guard active() else { throw NSError(domain: "OpenSpeech.Chrome.FocusChanged", code: 2) }
      let beforeUndo = field?.read()?.range
      let undoWasAvailable = model.remaining > 0
      model.undo()
      try await waitFor("Chrome undo (selection " + String(describing: beforeUndo) + ", available " + String(undoWasAvailable) + ", result " + model.receipt + ")") {
        active() && field?.read()?.value == "Start replace-me end"
      }
    }
  }

}

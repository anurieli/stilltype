import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

extension DesktopTests {
  /// Records a muted fixture, asks for a change and inserts the result, with the
  /// shipping panel and the real local models. Needs OPENSPEECH_TEST_APP.
  @MainActor struct TransformTests {
    private final class Field: FieldAccess {
      var text = "", selection = NSRange(location: 0, length: 0)
      func read() -> FieldState? { FieldState(text, selection) }
      func select(_ range: NSRange) -> Bool {
        selection = range
        return true
      }
      func replaceSelected(_ value: String) -> Bool {
        text = (text as NSString).replacingCharacters(in: selection, with: value)
        selection = NSRange(location: selection.location + (value as NSString).length, length: 0)
        return true
      }
    }
    @Test func boxWrapsButStaysSmall() {
      #expect(TransformBox.size("").width == TransformBox.width)
      let long = String(repeating: "make this much more formal please ", count: 30)
      #expect(TransformBox.lines("bullet points") == 1)
      #expect(TransformBox.lines(long) == TransformBox.maxLines)
      #expect(TransformBox.size(long).width == TransformBox.width)
    }
    @Test func unusableRepliesAreRejected() {
      #expect(ReshapeNode.accept("  Done.\n", finishReason: "stop") == "Done.")
      #expect(ReshapeNode.accept("half a", finishReason: "length") == nil)
      #expect(ReshapeNode.accept("<think>hm</think>", finishReason: "stop") == nil)
    }
    @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENSPEECH_TEST_APP"] != nil))
    func transformInsertsTheReshapedTake() async throws {
      _ = NSApplication.shared
      let environment = ProcessInfo.processInfo.environment
      let resources = URL(fileURLWithPath: environment["OPENSPEECH_TEST_APP"]!)
        .appendingPathComponent("Contents/Resources")
      let audio = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Verification/Audio/dictation-2.wav")
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
        "OpenSpeech-transform-test-" + UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: directory) }
      let s = Studio(root: directory, resources: resources)
      let delegate = AppDelegate(studio: s)
      let panel = DockPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
        defer: false)
      panel.isReleasedWhenClosed = false
      panel.isOpaque = false
      panel.backgroundColor = .clear
      panel.alphaValue = 0  // Keep the test widget off the user's screen.
      panel.contentView = WidgetHost(rootView: Indicator(s: s))
      delegate.hud = panel
      defer { panel.close() }
      s.onHUD = { delegate.presentHUD($0) }
      let field = Field()
      s.destinationProvider = { Destination(field) }
      let board = NSPasteboard(name: .init("OpenSpeech-transform-" + UUID().uuidString))
      defer { board.releaseGlobally() }
      s.clipboard = Clipboard(board)
      s.launch(interactive: false)
      func waitFor(_ predicate: () -> Bool, _ seconds: Double = 60) async throws {
        let until = s.uptime + seconds
        while !predicate() {
          if s.uptime > until { throw Issue("Timed out. " + s.message) }
          try await Task.sleep(nanoseconds: 30_000_000)
        }
      }
      func snapshot(_ name: String) {
        guard let path = environment["OPENSPEECH_WIDGET_CAPTURES"], let v = panel.contentView,
          let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)
        else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(
          to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
      }
      defer { Task { await s.shutdown() } }
      try await waitFor({ s.ready }, 90)
      func take() async throws {
        s.recorder.fixtureInput = audio
        s.act(.toggle)
        try await Task.sleep(nanoseconds: 3_500_000_000)
      }

      // Typed request: the take waits for Return, then the reshaped text lands.
      try await take()
      snapshot("recording")
      s.transform()
      #expect(s.asking && panel.takesTyping && panel.canBecomeKey)
      try await Task.sleep(nanoseconds: 1_500_000_000)
      #expect(field.text.isEmpty && s.asking)
      snapshot("transform-empty")
      s.ask = "rewrite it all in capital letters and keep it on one line, because I want it to stand out"
      try await Task.sleep(nanoseconds: 200_000_000)
      #expect(panel.frame.width == TransformBox.width)
      snapshot("transform-long")
      s.ask = "translate it to French"
      let started = s.uptime
      s.submitTransform()
      #expect(!panel.takesTyping && !panel.canBecomeKey)
      try await waitFor({ s.phase == .idle })
      let entry = try #require(s.library.entries.first)
      print("TRANSFORM \(s.uptime - started)s | \(entry.model) | \(entry.raw) -> \(entry.clean)")
      #expect(field.text == entry.clean && entry.clean != entry.raw)
      #expect(entry.model.hasPrefix(ReshapeNode.name))

      // Return on an empty box inserts the take as usual. The keys go through
      // the panel, as they do from the keyboard.
      func press(_ characters: String, _ code: UInt16) throws {
        let event = try #require(NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: [], timestamp: s.uptime,
          windowNumber: panel.windowNumber, context: nil, characters: characters,
          charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
        panel.sendEvent(event)
      }
      field.text = ""
      field.selection = NSRange(location: 0, length: 0)
      try await take()
      s.transform()
      try await Task.sleep(nanoseconds: 300_000_000)
      for character in "hi" { try press(String(character), character == "h" ? 4 : 34) }
      try await waitFor({ s.ask == "hi" }, 3)
      for _ in 0..<2 { try press("\u{7F}", 51) }
      try await waitFor({ s.ask.isEmpty }, 3)
      try press("\r", 36)
      try await waitFor({ !s.asking }, 3)
      try await waitFor({ s.phase == .idle })
      #expect(s.library.entries.count == 2 && !s.library.entries[0].model.hasPrefix(ReshapeNode.name))
      #expect(field.text == s.library.entries[0].clean)

      // Cancelling from the box can still be undone, and the box comes back.
      try await take()
      s.transform()
      s.act(.cancel)
      #expect(s.cancelling && !panel.takesTyping)
      s.keep()
      #expect(s.asking && panel.takesTyping)
      s.discard()
      #expect(!s.asking && s.phase == .idle && s.library.entries.count == 2)
    }
  }
}

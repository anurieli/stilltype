import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

extension DesktopTests {
  /// Uses the two real models and the muted fixture player, like WidgetTests.
  @MainActor struct CancelTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENSPEECH_TEST_APP"] != nil))
    func cancelledTakeCanBeKeptUntilTheCountdownEnds() async throws {
      _ = NSApplication.shared
      let bundle = URL(fileURLWithPath: ProcessInfo.processInfo.environment["OPENSPEECH_TEST_APP"]!)
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
        "OpenSpeech-cancel-test-" + UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: directory) }
      let s = Studio(
        root: directory, resources: bundle.appendingPathComponent("Contents/Resources"))
      let delegate = AppDelegate(studio: s)
      delegate.hud = DockPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
        defer: false)
      delegate.hud.isReleasedWhenClosed = false
      delegate.hud.isOpaque = false
      delegate.hud.backgroundColor = .clear
      delegate.hud.contentView = WidgetHost(rootView: Indicator(s: s))
      s.onHUD = { delegate.presentHUD($0) }
      s.destinationProvider = { nil }
      let board = NSPasteboard(name: .init("OpenSpeech-cancel-" + UUID().uuidString))
      s.clipboard = Clipboard(board)
      defer {
        board.releaseGlobally()
        delegate.hud.close()
      }
      s.launch(interactive: false)
      func waitFor(_ seconds: Double = 15, _ predicate: () -> Bool) async throws {
        let until = s.uptime + seconds
        while !predicate() {
          if s.uptime > until { throw Issue("Cancel test timed out. " + s.message) }
          try await Task.sleep(nanoseconds: 30_000_000)
        }
      }
      func pause(_ seconds: Double) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
      }
      func snapshot(_ name: String) {
        guard let path = ProcessInfo.processInfo.environment["OPENSPEECH_WIDGET_CAPTURES"],
          let v = delegate.hud.contentView,
          let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)
        else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(
          to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
      }
      func clickKeep() {
        // The Keep button occupies the right half of the pill.
        let view = delegate.hud.contentView!
        let point = NSPoint(x: view.bounds.width * 0.7, y: view.bounds.midY)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
          delegate.hud.sendEvent(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: s.uptime,
            windowNumber: delegate.hud.windowNumber, context: nil, eventNumber: 0,
            clickCount: 1, pressure: 1)!)
        }
      }
      func temporary() throws -> [String] {
        try Files.fm.contentsOfDirectory(atPath: directory.appendingPathComponent("Temporary").path)
      }
      try await waitFor(120) { s.ready }
      let audio = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Verification/Audio")
      let long = audio.appendingPathComponent("dictation-2.wav")
      s.recorder.fixtureInput = long

      // Hold, cancel with the button while still holding, release, then keep.
      s.gesture(.start)
      try await waitFor { s.elapsed > 2.1 }
      s.act(.cancel)
      #expect(s.cancelling && s.phase == .recording && s.keys.phase() == .idle)
      s.gesture(.finish)
      #expect(s.cancelling && s.phase == .recording)
      let frozen = s.recorder.elapsed
      try await pause(2.5)
      #expect(s.recorder.elapsed == frozen && s.cancelFraction > 0.4 && s.cancelFraction < 0.7)
      snapshot("cancelling")
      clickKeep()
      try await waitFor(1) { !s.cancelling }
      #expect(s.phase == .recording && s.recordingLocked)
      try await waitFor { s.recorder.elapsed > frozen + 0.3 }

      // Cancel during processing, let the models finish, and nothing is delivered until kept.
      s.act(.toggle)
      s.act(.cancel)
      #expect(s.cancelling)
      try await pause(3)
      #expect(s.library.entries.isEmpty && s.cancelling)
      s.keep()
      try await waitFor { s.phase == .idle }
      #expect(s.library.entries.count == 1 && !s.previewText.isEmpty)
      s.dismissReceipt()

      // Left alone, the take is discarded after five seconds.
      s.gesture(.start)
      try await waitFor { s.elapsed > 2.1 }
      let asked = s.uptime
      s.act(.cancel)
      try await waitFor(7) { s.phase == .idle }
      #expect(s.uptime - asked > 4.9 && s.uptime - asked < 5.6)
      #expect(s.receipt == "Cancelled" && !s.cancelling)
      #expect(try temporary().isEmpty && s.library.entries.count == 1)

      // An interrupted microphone cannot resume, so keeping transcribes the capture.
      s.gesture(.start)
      try await waitFor { s.elapsed > 2.5 }
      s.failRecording("Test interruption")
      #expect(s.cancelling)
      s.keep()
      #expect(s.phase == .transcribing)
      try await waitFor { s.phase == .idle }
      #expect(s.library.entries.count == 2)

      // A failed transcription keeps its audio and can be retried.
      let broken = directory.appendingPathComponent("broken.wav")
      try Data("not audio".utf8).write(to: broken)
      try s.runFixture(broken, duration: 3)
      try await waitFor { s.cancelling }
      let owned = directory.appendingPathComponent("Temporary/" + (try #require(temporary().first)))
      try Data(contentsOf: long).write(to: owned)
      s.keep()
      try await waitFor { s.phase == .idle }
      #expect(s.library.entries.count == 3)

      // A new dictation replaces the cancelled one, and a misfire skips the countdown.
      s.gesture(.start)
      try await waitFor { s.elapsed > 2.1 }
      s.act(.cancel)
      s.gesture(.start)
      #expect(s.phase == .recording && !s.cancelling && s.elapsed < 1)
      s.act(.cancel)
      #expect(s.phase == .idle && !s.cancelling)
      #expect(try temporary().isEmpty && s.library.entries.count == 3)
      s.onHUD = { _ in }
      await s.shutdown()
    }
  }
}

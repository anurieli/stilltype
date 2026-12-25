import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

/// Runs without a keyboard tap or microphone permission. Supply OPENSPEECH_TEST_APP
/// to exercise the shipping panel and two real models in an isolated library.
extension DesktopTests {
  @MainActor struct WidgetTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENSPEECH_TEST_APP"] != nil))
    func closedStudioHoldLockPreviewAndTimeout() async throws {
      _ = NSApplication.shared
      let bundle = URL(fileURLWithPath: ProcessInfo.processInfo.environment["OPENSPEECH_TEST_APP"]!)
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
        "OpenSpeech-widget-test-" + UUID().uuidString)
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
      delegate.hud.alphaValue = 0  // Keep the test widget off the user's screen.
      delegate.hud.contentView = WidgetHost(rootView: Indicator(s: s))
      delegate.window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 200, height: 80), styleMask: [.titled, .closable],
        backing: .buffered, defer: false)
      delegate.window.isReleasedWhenClosed = false
      delegate.window.orderFront(nil)
      delegate.window.close()
      s.onHUD = { show in delegate.presentHUD(show) }
      s.destinationProvider = { nil }
      let board = NSPasteboard(name: .init("OpenSpeech-widget-" + UUID().uuidString))
      defer {
        board.releaseGlobally()
        delegate.hud.close()
      }
      s.clipboard = Clipboard(board)
      s.launch(interactive: false)
      func waitFor(_ predicate: () -> Bool, _ seconds: Double = 15) async throws {
        let until = s.uptime + seconds
        while !predicate() {
          if s.uptime > until {
            throw NSError(
              domain: "OpenSpeech.WidgetTests", code: 1,
              userInfo: [
                NSLocalizedDescriptionKey: "Widget acceptance condition timed out. " + s.message
              ])
          }
          try await Task.sleep(nanoseconds: 30_000_000)
        }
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
      func clickCancel() throws {
        let view = try #require(delegate.hud.contentView)
        view.layoutSubtreeIfNeeded()
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        // Find the red button in the rendered widget so the simulated mouse
        // click exercises its actual hit target in every expanded layout.
        var columns = Set<Int>()
        for y in 0..<bitmap.pixelsHigh {
          for x in 0..<bitmap.pixelsWide {
            guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
              color.redComponent > 0.8, color.greenComponent < 0.65,
              color.blueComponent < 0.65, color.alphaComponent > 0.8
            else { continue }
            columns.insert(x)
          }
        }
        let first = try #require(columns.min()), last = try #require(columns.max())
        let point = view.convert(NSPoint(
          x: CGFloat(first + last) / 2 / CGFloat(bitmap.pixelsWide) * view.bounds.width,
          y: view.bounds.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
          let event = try #require(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: s.uptime,
            windowNumber: delegate.hud.windowNumber, context: nil, eventNumber: 0,
            clickCount: 1, pressure: 1))
          delegate.hud.sendEvent(event)
        }
      }
      try await waitFor({ s.ready }, 90)
      delegate.presentHUD(true)
      #expect(!delegate.window.isVisible && delegate.hud.isVisible)
      #expect(!delegate.hud.canBecomeKey && !delegate.hud.canBecomeMain)
      #expect(delegate.hud.frame.height == 20)
      snapshot("dormant")
      s.hoverWidget(true)
      #expect(s.widgetHovered && delegate.hud.frame.width == 134)
      snapshot("hover")
      var opened: Page?
      s.onOpenStudio = { opened = $0 }
      s.openFromWidget(.settings)
      #expect(opened == .settings && !s.widgetHovered)
      s.hoverWidget(true)
      s.hoverWidget(false)
      #expect(delegate.hud.frame.height == 20)

      let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
      s.recorder.fixtureInput = project.appendingPathComponent("Verification/Audio/dictation-1.wav")
      s.gesture(.start)
      #expect(s.phase == .recording && !s.recordingLocked)
      try await Task.sleep(nanoseconds: 850_000_000)
      snapshot("waveform")
      s.gesture(.lock)
      #expect(s.recordingLocked)
      try await Task.sleep(nanoseconds: 1_200_000_000)
      s.act(.pause)
      #expect(s.phase == .paused)
      s.act(.pause)
      #expect(s.phase == .recording)
      s.gesture(.finish)
      try await waitFor({ s.phase == .idle && !s.previewText.isEmpty })
      #expect(s.previewText == "Hello, John.")
      #expect(s.clipboard.contains(s.previewText))
      #expect(delegate.hud.frame.height > 60 && !delegate.window.isVisible)
      try await waitFor({ s.previewFraction < 0.97 })
      snapshot("fallback")
      s.copyPreview()
      #expect(s.receipt == "Copied" && s.previewText.isEmpty)
      s.show(.retained, reason: .missingField, text: "Example")
      // An editor accepts Paste but drops AX readback. Exercise the actual
      // Paste Back route with a stale preview already on screen.
      final class OpaqueEditor: FieldAccess {
        var inserted = ""
        func read() -> FieldState? {
          inserted.isEmpty ? FieldState("", NSRange(location: 0, length: 0)) : nil
        }
        func replaceSelected(_ text: String) -> Bool { inserted = text; return true }
        func select(_ range: NSRange) -> Bool { false }
      }
      let editor = OpaqueEditor()
      s.destinationProvider = { Destination(editor) }
      s.act(.recall)
      #expect(editor.inserted == "Hello, John.")
      #expect(s.receipt.isEmpty && s.previewText.isEmpty && delegate.hud.frame.height == 20)
      s.show(.clipboard, reason: .targetChanged, text: "Example")
      #expect(s.previewText.isEmpty && delegate.hud.frame.height <= 42)
      s.show(.inserted(nil), reason: .confirmed, text: "Example")
      #expect(s.receipt == "Pasted" && s.previewText.isEmpty && delegate.hud.frame.width == 96)
      s.dismissReceipt()
      #expect(s.receipt.isEmpty && delegate.hud.isVisible && delegate.hud.frame.height == 20)
      let entryCount = s.library.entries.count
      for (locked, paused) in [(false, false), (true, false), (true, true)] {
        s.gesture(.start)
        if locked { s.gesture(.lock) }
        if paused { s.act(.pause) }
        #expect(s.phase == (paused ? .paused : .recording))
        try await Task.sleep(nanoseconds: 100_000_000)
        snapshot(paused ? "paused-cancel" : locked ? "locked-cancel" : "hold-cancel")
        try clickCancel()
        try await waitFor({ s.phase == .idle })
        #expect(s.receipt == "Cancelled")
        #expect(s.library.entries.count == entryCount)
        #expect(try Files.fm.contentsOfDirectory(atPath: directory.appendingPathComponent("Temporary").path).isEmpty)
        s.dismissReceipt()
      }
      s.show(.retained, reason: .missingField, text: "Example")
      try await waitFor({ s.previewText.isEmpty }, 8)
      #expect(delegate.hud.isVisible && delegate.hud.frame.height == 20)
      s.onHUD = { _ in }
      await s.shutdown()
    }
  }

}

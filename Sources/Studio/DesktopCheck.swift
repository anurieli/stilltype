import AVFoundation
import AppKit
import DictationCore

/// Optional GUI acceptance run. All generated keyboard events are gated on
/// a test-owned frontmost editor process. The system clipboard is read only by change count.
@MainActor enum DesktopCheck {
  static func run(_ args: [String]) async throws {
    guard args.count == 4 || (args.count == 5 && args[4] == "--web") else {
      throw Issue("Usage: --verify-desktop AUDIO EDITOR_EXECUTABLE REPORT")
    }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    guard AXIsProcessTrusted() else {
      throw Issue("Grant OpenSpeech Accessibility before running the external-editor test.")
    }
    let base = Files.fm.temporaryDirectory.appendingPathComponent(
      "OpenSpeech-desktop-" + UUID().uuidString)
    let s = Studio(root: base)
    defer { try? Files.fm.removeItem(at: base) }
    let editor = Process()
    editor.executableURL = URL(fileURLWithPath: args[2])
    editor.arguments = [base.path] + Array(args.dropFirst(4))
    try Files.dir(base)
    defer { if editor.isRunning { editor.terminate() } }
    s.clipboard = Clipboard(NSPasteboard(name: .init("OpenSpeech-desktop-" + UUID().uuidString)))
    let delegate = AppDelegate(studio: s)
    app.delegate = delegate
    app.finishLaunching()
    if delegate.hud == nil {
      delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    }
    defer { withExtendedLifetime(delegate) {} }
    guard let hud = delegate.hud, let window = delegate.window else {
      throw Issue("Studio did not initialize.")
    }
    window.close()
    guard !window.isVisible, hud.isVisible, !hud.canBecomeKey, !hud.canBecomeMain,
      hud.frame.height <= 24
    else { throw Issue("Dormant widget did not survive closing the studio.") }
    try editor.run()
    let file = URL(fileURLWithPath: args[1])
    let af = try AVAudioFile(forReading: file)
    let duration = Double(af.length) / af.processingFormat.sampleRate
    s.recorder.fixtureInput = file
    func front() throws {
      guard NSWorkspace.shared.frontmostApplication?.processIdentifier == editor.processIdentifier
      else { throw Issue("The test editor is no longer focused.") }
    }
    var stage = "editor launch"
    func wait(_ condition: () -> Bool, seconds: Double = 10) async throws {
      let end = s.uptime + seconds
      while !condition() {
        guard s.uptime < end else {
          throw Issue(
            "Desktop test timed out during " + stage + ". Phase " + s.phase.rawValue + ". "
              + s.receipt + " " + s.message)
        }
        try await Task.sleep(nanoseconds: 25_000_000)
      }
    }
    func post(_ code: CGKeyCode, _ type: CGEventType, _ flags: CGEventFlags) async throws {
      try front()
      guard let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: type != .keyUp)
      else { throw Issue("Could not create test event.") }
      e.type = type
      e.flags = flags
      e.post(tap: .cghidEventTap)
      try await Task.sleep(nanoseconds: 45_000_000)
    }
    func hold() async throws {
      try await post(58, .flagsChanged, .maskAlternate)
      try await post(55, .flagsChanged, [.maskAlternate, .maskCommand])
    }
    func release() async throws {
      try await post(55, .flagsChanged, .maskAlternate)
      try await post(58, .flagsChanged, [])
    }
    func typeOrdinaryKeys() async throws {
      for key: CGKeyCode in [49, 36, 0] {
        try await post(key, .keyDown, [])
        try await post(key, .keyUp, [])
      }
    }
    let value = {
      (try? String(contentsOf: base.appendingPathComponent("editor.txt"), encoding: .utf8)) ?? ""
    }
    do {
      try await wait({ s.ready && s.keysReady && value() == "Draft " }, seconds: 100)
      try front()
      func boardSnapshot() -> [[String: Data]] {
        (NSPasteboard.general.pasteboardItems ?? []).map { item in
          var saved = [String: Data]()
          for type in item.types {
            if let data = item.data(forType: type) { saved[type.rawValue] = data }
          }
          return saved
        }
      }
      let change = NSPasteboard.general.changeCount
      let originalClipboard = boardSnapshot()
      stage = "hold"
      try await hold()
      try await wait({ s.phase == .recording && !s.recordingLocked })
      guard hud.isVisible, hud.frame.height > 24 else {
        throw Issue("Recording indicator failed to expand.")
      }
      try front()
      try await Task.sleep(nanoseconds: UInt64((duration + 0.25) * 1e9))
      // A queued activation notification can arrive while the original editor
      // is already frontmost again. The captured field must still be usable.
      NSWorkspace.shared.notificationCenter.post(
        name: NSWorkspace.didActivateApplicationNotification, object: nil,
        userInfo: [NSWorkspace.applicationUserInfoKey: NSRunningApplication.current])
      try await Task.sleep(nanoseconds: 50_000_000)
      try await release()
      try await wait({ s.phase == .idle && s.library.entries.count == 1 })
      stage = "verify text in editor"
      let e = s.library.entries[0]
      try await wait({ value() == "Draft " + e.clean })
      guard change == NSPasteboard.general.changeCount || boardSnapshot() == originalClipboard
      else {
        throw Issue("Clipboard changed during automatic insertion.")
      }
      stage = "undo"
      s.undo()
      try await wait({ value() == "Draft " })
      stage = "Paste Back into a different selected field"
      try Data().write(to: base.appendingPathComponent("switch-field"))
      try await wait({
        Files.fm.fileExists(atPath: base.appendingPathComponent("second.ready").path)
      })
      try await post(59, .flagsChanged, .maskControl)
      try await post(55, .flagsChanged, [.maskControl, .maskCommand])
      try await post(9, .keyDown, [.maskControl, .maskCommand])
      try await post(9, .keyUp, [.maskControl, .maskCommand])
      try await post(55, .flagsChanged, .maskControl)
      try await post(59, .flagsChanged, [])
      try await wait({
        let second = try? String(
          contentsOf: base.appendingPathComponent("second.txt"), encoding: .utf8)
        return second == "Start " + e.clean + " end" && value() == "Draft "
      })
      try await hold()
      try await post(49, .keyDown, [.maskAlternate, .maskCommand])
      try await post(49, .keyUp, [.maskAlternate, .maskCommand])
      try await release()
      try await wait({ s.phase == .recording && s.recordingLocked })
      stage = "typing during recording and pause"
      try await typeOrdinaryKeys()
      guard s.phase == .recording else { throw Issue("Typing interrupted recording.") }
      s.act(.pause)
      guard s.phase == .paused else { throw Issue("Pause failed.") }
      try await typeOrdinaryKeys()
      guard s.phase == .paused else { throw Issue("Typing interrupted pause.") }
      try await wait({
        let second = try? String(contentsOf: base.appendingPathComponent("second.txt"), encoding: .utf8)
        return second == "Start " + e.clean + " \na \na end"
      })
      s.act(.pause)
      guard s.phase == .recording else { throw Issue("Resume failed.") }
      try await post(53, .keyDown, [])
      try await post(53, .keyUp, [])
      try await wait({ s.phase == .idle })
      stage = "switch editor during processing"
      let otherValue = try String(contentsOf: base.appendingPathComponent("second.txt"), encoding: .utf8)
      try await hold()
      try await wait({ s.phase == .recording && !s.recordingLocked })
      try await Task.sleep(nanoseconds: UInt64((duration + 0.25) * 1e9))
      // Force a transient lookup miss until the test editor has processed the
      // focus change, then use the real Accessibility path for delivery.
      let provider = s.destinationProvider
      s.destinationProvider = {
        guard Files.fm.fileExists(atPath: base.appendingPathComponent("first.ready").path) else { return nil }
        return provider()
      }
      try await release()
      try Data().write(to: base.appendingPathComponent("focus-first"))
      try await wait({ s.phase == .idle && s.library.entries.count == 2 })
      guard let switched = s.library.entries.first else { throw Issue("Missing dictation") }
      try await wait({
        let second = try? String(contentsOf: base.appendingPathComponent("second.txt"), encoding: .utf8)
        return value() == switched.clean + " " && second == otherValue
      })
      s.destinationProvider = provider
      s.undo()
      try await wait({ value() == "Draft " })
      // Remove the test editor's text target while keeping the same app active.
      stage = "preview"
      try Data().write(to: base.appendingPathComponent("blur"))
      try await wait({ Files.fm.fileExists(atPath: base.appendingPathComponent("blurred").path) })
      try await hold()
      try await wait({ s.phase == .recording })
      try await post(49, .keyDown, [.maskAlternate, .maskCommand])
      try await post(49, .keyUp, [.maskAlternate, .maskCommand])
      try await release()
      try await wait({ s.recordingLocked })
      try await Task.sleep(nanoseconds: UInt64((duration + 0.25) * 1e9))
      try await hold()
      try await release()
      try await wait({ s.phase == .idle && !s.previewText.isEmpty })
      guard s.previewText == s.library.entries.first?.clean, hud.isVisible, hud.frame.height > 60
      else { throw Issue("Transcript preview did not open.") }
      try await wait({ s.previewFraction < 0.95 })
      let preview = s.previewText
      s.copyPreview()
      guard s.previewText.isEmpty, s.receipt == "Copied", s.clipboard.contains(preview) else {
        throw Issue("Preview copy failed.")
      }
      s.show(.retained, reason: .missingField, text: preview)
      s.dismissReceipt()
      guard !window.isVisible, hud.isVisible, hud.frame.height <= 24 else {
        throw Issue("Dismiss did not return to the dormant widget.")
      }
      s.show(.retained, reason: .missingField, text: preview)
      stage = "preview expiration"
      try await wait({ s.previewText.isEmpty && s.receipt.isEmpty }, seconds: 8)
      try Verification.write(
        [
          "raw": e.raw, "clean": e.clean, "global_event_tap": true,
          "source": "Muted test audio through production recording tap",
          "external_native_editor": true,
          "field_kind": args.count == 5 ? "WebKit textarea" : "AppKit NSTextView",
          "pause_resume": true, "ordinary_typing_during_recording_and_pause": true, "undo": true, "recall": true,
          "paste_back_into_second_selection": true,
          "clipboard_preserved": true, "cancel": s.library.entries.count == 3, "hold_release": true,
          "switched_focus_during_processing": true,
          "chord_plus_space_lock": true, "locked_finish": true, "window_closed": true,
          "dormant_widget": true, "nonactivating_widget": true, "fallback_preview": true,
          "preview_copy": true, "preview_dismiss": true, "preview_auto_expiry": true,
        ], URL(fileURLWithPath: args[3]))
    } catch {
      await s.shutdown()
      throw error
    }
    await s.shutdown()
  }
}

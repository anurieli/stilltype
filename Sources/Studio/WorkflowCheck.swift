import AVFoundation
import AppKit
import DictationCore
import Foundation

/// Test against a real AppKit text view. Cross-process verification can additionally
/// target the focused control in a separately launched test editor via Accessibility.
private final class PracticeField: FieldAccess {
  let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 120))
  func read() -> FieldState? { FieldState(text.string, text.selectedRange()) }
  func select(_ range: NSRange) -> Bool {
    text.setSelectedRange(range)
    return text.selectedRange() == range
  }
  func replaceSelected(_ value: String) -> Bool {
    text.insertText(value, replacementRange: text.selectedRange())
    return true
  }
}
enum WorkflowCheck {
  @MainActor static func run(_ args: [String]) async throws {
    guard args.count == 5 else {
      throw Issue("Usage: Stilltype --verify-workflow RESOURCES RUNTIME WAV REPORT")
    }
    _ = NSApplication.shared
    let root = Files.fm.temporaryDirectory.appendingPathComponent(
      "Stilltype-test-" + UUID().uuidString)
    defer { try? Files.fm.removeItem(at: root) }
    let base = URL(fileURLWithPath: args[1])
    let url = URL(fileURLWithPath: args[3])
    let s = Studio(root: root, resources: base, runtime: URL(fileURLWithPath: args[2]))
    let field = PracticeField()
    field.text.string = "Draft "
    _ = field.select(NSRange(location: 6, length: 0))
    let pb = NSPasteboard(name: .init("Stilltype-private-test-" + UUID().uuidString))
    defer { pb.releaseGlobally() }
    _ = Clipboard(pb).put("Previous clipboard")
    s.clipboard = Clipboard(pb)
    s.destinationProvider = { Destination(field) }
    s.launch(interactive: false)
    while s.warming { try await Task.sleep(nanoseconds: 30_000_000) }
    guard s.ready else { throw Issue(s.message) }
    let audio = try AVAudioFile(forReading: url)
    let duration = Double(audio.length) / audio.processingFormat.sampleRate
    do {
      s.recorder.fixtureInput = url
      s.act(.toggle)
      guard s.phase == .recording else { throw Issue("Audio graph failed to record: " + s.message) }
      try await Task.sleep(nanoseconds: UInt64((duration + 0.35) * 1e9))
      s.act(.pause)
      let captured = s.recorder.elapsed
      try await Task.sleep(nanoseconds: 180_000_000)
      guard s.phase == .paused, s.recorder.elapsed == captured else {
        throw Issue("Pause wrote audio frames")
      }
      s.act(.pause)
      guard s.phase == .recording else { throw Issue("Resume failed") }
      let start = s.uptime
      s.act(.toggle)
      while s.phase != .idle { try await Task.sleep(nanoseconds: 10_000_000) }
      let elapsed = s.uptime - start
      guard let e = s.library.entries.first, field.text.string == "Draft " + e.clean,
        s.receipt == "Pasted", s.previewText.isEmpty, s.remaining > 0, pb.string(forType: .string) == "Previous clipboard"
      else { throw Issue("Insertion or clipboard preservation failed. " + s.message) }
      try await Task.sleep(nanoseconds: 1_250_000_000)
      guard s.receipt.isEmpty, s.previewText.isEmpty, s.remaining > 0 else {
        throw Issue("Pasted confirmation did not return to idle with safe undo available.")
      }
      s.undo()
      guard field.text.string == "Draft " else { throw Issue("Undo failed") }
      s.act(.recall)
      guard field.text.string == "Draft " + e.clean else { throw Issue("Recall failed") }
      s.destinationProvider = { nil }
      s.act(.recall)
      guard pb.string(forType: .string) == e.clean else { throw Issue("Clipboard fallback failed") }
      let db = try JSONDecoder().decode(
        Library.self, from: Data(contentsOf: root.appendingPathComponent("Library.json")))
      guard db.entries.count == 1, db.entries[0].raw == e.raw else { throw Issue("History failed") }
      let testStart = s.uptime
      try s.runFixture(url, duration: duration)
      s.cancel()
      try await Task.sleep(nanoseconds: 1_000_000_000)
      guard s.phase == .idle, s.library.entries.count == 1 else {
        throw Issue("Cancelled session committed")
      }
      try Verification.write(
        [
          "source":
            "Muted AVAudioPlayerNode → production recording tap, pause/resume, WAV writer → Parakeet → cleanup → native NSTextView adapter",
          "captured_seconds": captured, "pause_resume": true, "raw": e.raw, "clean": e.clean,
          "audio_seconds": duration, "processing_to_insert_seconds": elapsed,
          "asr_seconds": e.asrSeconds, "cleanup_seconds": e.cleanSeconds,
          "clipboard_unchanged": true, "undo": true, "pasted_receipt_returned_to_idle": true, "recall": true, "clipboard_fallback": true,
          "persistent_history": true, "cancelled_without_commit": true,
          "cancellation_observation_seconds": s.uptime - testStart,
          "accessibility_trusted": AXIsProcessTrusted(),
          "microphone_authorized": AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
        ], URL(fileURLWithPath: args[4]))
    } catch {
      await s.shutdown()
      throw error
    }
    await s.shutdown()
  }
}

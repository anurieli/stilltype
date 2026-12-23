import AppKit
import ApplicationServices
import DictationCore

/// Native Paste also works in editors whose AX value is absent or volatile.
/// Retain the original focus, send at most one event pair, and only restore the
/// clipboard after a confirmed edit while its temporary contents are still ours.
enum ClipboardPaste {
  static func perform(
    _ text: String, in target: AXField, before: FieldState?, requireUnchanged: Bool
  ) -> NativePasteResult {
    func current() -> Bool {
      target.isPasteTargetCurrent() && (!requireUnchanged || target.read() == before)
    }
    guard current() else { return .unavailable }
    let board = NSPasteboard.general
    let first = board.changeCount
    var snapshot = [[NSPasteboard.PasteboardType: Data]]()
    var bytes = 0
    for item in board.pasteboardItems ?? [] {
      var copy = [NSPasteboard.PasteboardType: Data]()
      for type in item.types {
        guard !type.rawValue.lowercased().contains("concealed"), let data = item.data(forType: type)
        else { return .unavailable }
        bytes += data.count
        guard bytes <= 16 * 1024 * 1024 else { return .unavailable }
        copy[type] = data
      }
      snapshot.append(copy)
    }
    guard first == board.changeCount, current() else { return .unavailable }
    guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
      let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false)
    else { return .unavailable }
    board.clearContents()
    guard board.setString(text, forType: .string) else { return .unavailable }
    let owned = board.changeCount
    func restoreIfOwned() {
      guard board.changeCount == owned else { return }
      let items = snapshot.map { data -> NSPasteboardItem in
        let item = NSPasteboardItem()
        for (type, value) in data { item.setData(value, forType: type) }
        return item
      }
      board.clearContents()
      if !items.isEmpty { _ = board.writeObjects(items) }
    }
    guard current() else {
      restoreIfOwned()
      return .unavailable
    }
    let verifiedBefore = before.flatMap { $0.valid && target.read() == $0 ? $0 : nil }
    down.flags = .maskCommand
    up.flags = .maskCommand
    down.postToPid(target.pid)
    up.postToPid(target.pid)
    guard let before = verifiedBefore else { return .dispatched }
    let expected = (before.value as NSString).replacingCharacters(in: before.range, with: text)
    let deadline = ProcessInfo.processInfo.systemUptime + 0.48
    repeat {
      if target.showsValue(expected, before: before, inserted: text) {
        restoreIfOwned()
        return .confirmed
      }
      if board.changeCount != owned { return .dispatched }
      Thread.sleep(forTimeInterval: 0.009)
    } while ProcessInfo.processInfo.systemUptime < deadline
    // The target may have consumed Paste asynchronously. Leave the text available;
    // The event is never posted again.
    return .dispatched
  }
}

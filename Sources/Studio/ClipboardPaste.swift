import AppKit
import ApplicationServices
import DictationCore

/// The direct AX write is preferred. A web editor may expose a readable value and
/// caret but use its native Paste handler for mutations. Address that process only.
enum ClipboardPaste {
  static func perform(_ text: String, in target: AXField) -> Bool {
    guard let before = target.read(), before.valid else { return false }
    let expected = (before.value as NSString).replacingCharacters(in: before.range, with: text)
    let board = NSPasteboard.general
    let first = board.changeCount
    var snapshot = [[NSPasteboard.PasteboardType: Data]]()
    var bytes = 0
    for item in board.pasteboardItems ?? [] {
      var copy = [NSPasteboard.PasteboardType: Data]()
      for type in item.types {
        guard !type.rawValue.lowercased().contains("concealed"), let data = item.data(forType: type)
        else { return false }
        bytes += data.count
        guard bytes <= 16 * 1024 * 1024 else { return false }
        copy[type] = data
      }
      snapshot.append(copy)
    }
    guard first == board.changeCount, target.read() == before else { return false }
    guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
      let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false)
    else { return false }
    board.clearContents()
    guard board.setString(text, forType: .string) else { return false }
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
    guard target.read() == before else {
      restoreIfOwned()
      return false
    }
    down.flags = .maskCommand
    up.flags = .maskCommand
    down.postToPid(target.pid)
    up.postToPid(target.pid)
    let deadline = ProcessInfo.processInfo.systemUptime + 0.48
    repeat {
      if target.showsValue(expected, before: before, inserted: text) {
        restoreIfOwned()
        return true
      }
      if board.changeCount != owned { return false }
      Thread.sleep(forTimeInterval: 0.009)
    } while ProcessInfo.processInfo.systemUptime < deadline
    // The target may have consumed Paste asynchronously. Leave the text available;
    // The event is never posted again.
    return false
  }
}

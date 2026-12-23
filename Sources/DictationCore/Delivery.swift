import Foundation

/// A field implementation binds reads/writes to a single retained target.
public protocol FieldAccess: AnyObject {
  func read() -> FieldState?
  func replaceSelected(_ text: String) -> Bool
  func select(_ range: NSRange) -> Bool
  func insert(_ text: String, replacing before: FieldState, expected: String) -> Bool
}
extension FieldAccess {
  public func insert(_ text: String, replacing before: FieldState, expected: String) -> Bool {
    _ = replaceSelected(text)
    return read()?.value == expected
  }
}
/// Some editors accept Paste through their normal keyboard handler even when
/// Accessibility cannot reliably describe their editable text or selection.
public protocol NativePasteAccess: FieldAccess {
  var usesNativePaste: Bool { get }
  func isPasteTargetCurrent() -> Bool
  func paste(_ text: String, before: FieldState?) -> NativePasteResult
}
public enum NativePasteResult { case confirmed, dispatched, unavailable }
public struct FieldState: Equatable {
  public let value: String, range: NSRange
  public init(_ value: String, _ range: NSRange) {
    self.value = value
    self.range = range
  }
  public var valid: Bool {
    range.location >= 0 && range.location <= (value as NSString).length && range.length >= 0
      && range.length <= (value as NSString).length - range.location
  }
}
public protocol ClipboardSink {
  func put(_ text: String) -> Bool
  var revision: Int? { get }
  func contains(_ text: String) -> Bool
}
extension ClipboardSink {
  public var revision: Int? { nil }
  public func contains(_ text: String) -> Bool { false }
}
public final class Destination {
  let target: FieldAccess, initial: FieldState?
  public init?(_ target: FieldAccess) {
    let state = target.read().flatMap { $0.valid ? $0 : nil }
    let native = target as? NativePasteAccess
    guard state != nil || (native?.usesNativePaste == true && native?.isPasteTargetCurrent() == true)
    else { return nil }
    self.target = target
    initial = state
  }
  public func isUnchanged() -> Bool {
    guard let initial else { return false }
    return target.read() == initial
  }
  /// Refresh the text and caret only on the retained original field after the
  /// user types during dictation. A different focused editor is never captured.
  public func atCurrentCaret() -> Destination? { Destination(target) }
}
public final class UndoTicket {
  private let target: FieldAccess, after: FieldState, span: NSRange, old: String, before: FieldState
  private let expires: TimeInterval
  private var used = false
  fileprivate init(
    _ target: FieldAccess, before: FieldState, after: FieldState, inserted: String,
    expires: TimeInterval
  ) {
    self.target = target
    self.after = after
    self.before = before
    self.expires = expires
    span = NSRange(location: before.range.location, length: (inserted as NSString).length)
    old = (before.value as NSString).substring(with: before.range)
  }
  public func available(at time: TimeInterval) -> Bool {
    !used && time < expires && target.read() == after
  }
  @discardableResult public func undo(at time: TimeInterval) -> Bool {
    guard available(at: time) else { return false }
    used = true
    guard target.select(span), target.read() == FieldState(after.value, span) else { return false }
    _ = target.replaceSelected(old)
    guard target.read()?.value == before.value else { return false }
    _ = target.select(before.range)
    return true
  }
}
public enum DeliveryResult {
  case inserted(UndoTicket?)
  case pasteDispatched, clipboard, retained, duplicate
}
public enum DeliveryReason: String { case confirmed, pasteDispatched, missingField, targetChanged, editUnconfirmed, duplicate }
public final class Delivery {
  public private(set) var lastReason: DeliveryReason = .missingField
  private var lastID: UUID?
  public init() {}
  public func send(
    _ text: String, id: UUID, to destination: Destination?, clipboard: ClipboardSink,
    now: TimeInterval, countdown: Int
  ) -> DeliveryResult {
    guard lastID != id else { lastReason = .duplicate; return .duplicate }
    lastID = id
    let originalRevision = clipboard.revision
    func fallback() -> DeliveryResult {
      if let originalRevision, originalRevision != clipboard.revision {
        return clipboard.contains(text) ? .clipboard : .retained
      }
      return clipboard.put(text) ? .clipboard : .retained
    }
    guard let d = destination else { lastReason = .missingField; return fallback() }
    let before: FieldState
    if let native = d.target as? NativePasteAccess, native.usesNativePaste {
      guard native.isPasteTargetCurrent() else { lastReason = .targetChanged; return fallback() }
      // The original editor and window are still focused. Its accessible text
      // may have changed independently (terminal output, web editor rendering).
      let current = d.target.read().flatMap { $0.valid ? $0 : nil }
      switch native.paste(text, before: current) {
      case .unavailable:
        lastReason = .targetChanged
        return fallback()
      case .dispatched:
        lastReason = .pasteDispatched
        return .pasteDispatched
      case .confirmed:
        lastReason = .confirmed
        guard let current else { return .inserted(nil) }
        before = current
      }
    } else {
      guard let initial = d.initial, d.isUnchanged() else {
        lastReason = .targetChanged
        return fallback()
      }
      before = initial
      let expectedValue = (before.value as NSString).replacingCharacters(in: before.range, with: text)
      // A target can apply a write even when it reports an AX timeout. Never send a second edit.
      guard d.target.insert(text, replacing: before, expected: expectedValue) else {
        lastReason = .editUnconfirmed
        return fallback()
      }
    }
    let expectedValue = (before.value as NSString).replacingCharacters(in: before.range, with: text)
    let expected = FieldState(
      expectedValue,
      NSRange(location: before.range.location + (text as NSString).length, length: 0))
    lastReason = .confirmed
    let ticket =
      countdown > 0 && d.target.read() == expected
      ? UndoTicket(
        d.target, before: before, after: expected, inserted: text,
        expires: now + Double(countdown)) : nil
    return .inserted(ticket)
  }
}

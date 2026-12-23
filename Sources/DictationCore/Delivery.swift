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
  let target: FieldAccess, initial: FieldState
  public init?(_ target: FieldAccess) {
    guard let state = target.read(), state.valid else { return nil }
    self.target = target
    initial = state
  }
  public func isUnchanged() -> Bool { target.read() == initial }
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
  case clipboard, retained, duplicate
}
public enum DeliveryReason: String { case confirmed, missingField, targetChanged, editUnconfirmed, duplicate }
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
    guard d.isUnchanged() else { lastReason = .targetChanged; return fallback() }
    let expectedValue = (d.initial.value as NSString).replacingCharacters(
      in: d.initial.range, with: text)
    let expected = FieldState(
      expectedValue,
      NSRange(location: d.initial.range.location + (text as NSString).length, length: 0))
    // A target can apply a write even when it reports an AX timeout. Never send a second edit.
    guard d.target.insert(text, replacing: d.initial, expected: expectedValue) else { lastReason = .editUnconfirmed; return fallback() }
    lastReason = .confirmed
    let ticket =
      countdown > 0 && d.target.read() == expected
      ? UndoTicket(
        d.target, before: d.initial, after: expected, inserted: text,
        expires: now + Double(countdown)) : nil
    return .inserted(ticket)
  }
}

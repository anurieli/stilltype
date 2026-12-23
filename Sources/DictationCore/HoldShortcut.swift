import Foundation

public enum HoldEffect: Equatable { case arm, start, lock, finish, cancel, disarm }
/// Resolves the global hold chord before regular shortcuts are evaluated.
/// The short arming delay lets ordinary Option-Command key combinations pass through.
public struct HoldShortcut {
  private enum Contact { case none, pending, speaking, finishLocked, spent }
  private var contact = Contact.none
  private var mods = 0, pressed = Set<Int>(), consumed = Set<Int>()
  private var dirty = false
  public init() {}
  public mutating func fire() -> HoldEffect? {
    guard contact == .pending else { return nil }
    contact = .speaking
    return .start
  }
  public mutating func handle(
    _ event: KeyEvent, phase: Phase, locked: Bool, start: BindingKey, lock: BindingKey,
    cancel: BindingKey
  ) -> (HoldEffect?, Bool) {
    mutatingResetIfReleased()
    switch event {
    case .flags(let next):
      let last = mods
      mods = next
      if contact == .pending || contact == .speaking || contact == .finishLocked {
        if next == start.mods { return (nil, false) }
        // Releasing one of the required modifiers submits immediately.
        if (next & start.mods) != start.mods && (last & start.mods) == start.mods {
          return release(false)
        }
        return interrupt()
      }
      if (next & ~start.mods) != 0 { dirty = true }
      if start.key == nil && next == start.mods && next != last && !dirty && pressed.isEmpty
        && contact == .none
      {
        return arm(phase, locked, false)
      }
    case .down(let key, let flags, let repeated):
      mods = flags
      if consumed.contains(key) { return (nil, true) }
      if repeated { return (nil, false) }
      pressed.insert(key)
      if lock.isAllowed(for: .lock), lock == .init(flags, key),
        contact == .pending || contact == .speaking || (phase == .idle && !dirty)
      {
        consumed.insert(key)
        contact = .spent
        dirty = true
        return (.lock, true)
      }
      if contact == .speaking || contact == .pending || contact == .finishLocked {
        let chord = BindingKey(flags & ~start.mods, key)
        if chord == .escape || (cancel.isAllowed(for: .cancel) && chord == cancel) {
          consumed.insert(key)
          contact = .spent
          dirty = true
          return (.cancel, true)
        }
      }
      if start.key == key && flags == start.mods && contact == .none && pressed.count == 1 {
        if phase == .idle || locked {
          consumed.insert(key)
          return arm(phase, locked, true)
        }
      }
      dirty = true
      return interrupt()
    case .up(let key):
      pressed.remove(key)
      let swallow = consumed.remove(key) != nil
      if start.key == key
        && (contact == .speaking || contact == .pending || contact == .finishLocked)
      {
        return release(swallow)
      }
      return (nil, swallow)
    case .pointer:
      if mods != 0 { dirty = true }
      return interrupt()
    }
    return (nil, false)
  }
  private mutating func arm(_ phase: Phase, _ locked: Bool, _ swallow: Bool) -> (HoldEffect?, Bool)
  {
    if phase == .idle {
      contact = .pending
      return (.arm, swallow)
    }
    if locked && (phase == .recording || phase == .paused) { contact = .finishLocked }
    return (nil, swallow)
  }
  private mutating func release(_ swallow: Bool) -> (HoldEffect?, Bool) {
    let result: HoldEffect = contact == .pending ? .disarm : .finish
    contact = .spent
    dirty = true
    return (result, swallow)
  }
  private mutating func interrupt() -> (HoldEffect?, Bool) {
    // Before capture, ordinary shortcuts disarm the chord. Once recording has
    // started, keys and clicks pass through; releasing the hold still finishes.
    guard contact != .speaking else { return (nil, false) }
    let action: HoldEffect? = contact == .pending ? .disarm : nil
    if contact != .none { contact = .spent }
    return (action, false)
  }
  private mutating func mutatingResetIfReleased() {
    if mods == 0 && pressed.isEmpty && (contact == .spent || contact == .none) {
      contact = .none
      dirty = false
    }
  }
}

import AVFoundation
import AppKit
import ApplicationServices
import Carbon
import DictationCore

private func attribute(_ item: AXUIElement, _ name: String) -> CFTypeRef? {
  var value: CFTypeRef?
  guard AXUIElementCopyAttributeValue(item, name as CFString, &value) == .success else {
    return nil
  }
  return value
}
private func element(_ object: CFTypeRef?) -> AXUIElement? {
  guard let object, CFGetTypeID(object) == AXUIElementGetTypeID() else { return nil }
  return (object as! AXUIElement)
}
private func isWebField(_ field: AXUIElement) -> Bool {
  var node: AXUIElement? = field
  for _ in 0..<32 {
    guard let current = node else { return false }
    if attribute(current, kAXRoleAttribute) as? String == "AXWebArea" { return true }
    node = element(attribute(current, kAXParentAttribute))
  }
  return false
}
final class AXField: NativePasteAccess {
  let pid: pid_t, app: AXUIElement, field: AXUIElement
  let window: AXUIElement?
  private(set) var direct: Bool
  private let terminal: Bool
  var usesNativePaste: Bool { !direct }
  static func prepareAccessibility(for application: NSRunningApplication?) {
    guard AXIsProcessTrusted(), let application, application.processIdentifier != getpid() else {
      return
    }
    let app = AXUIElementCreateApplication(application.processIdentifier)
    AXUIElementSetMessagingTimeout(app, 0.15)
    _ = AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    _ = attribute(app, kAXFocusedUIElementAttribute)
  }
  private static func editor(in app: AXUIElement, pid: pid_t) -> AXUIElement? {
    // Some web views publish focus on the system-wide AX element before the
    // application's focused-element attribute catches up.
    let system = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(system, 0.15)
    let focus = element(attribute(app, kAXFocusedUIElementAttribute))
      ?? element(attribute(system, kAXFocusedUIElementAttribute))
    guard let focus else { return nil }
    var owner: pid_t = 0
    guard AXUIElementGetPid(focus, &owner) == .success, owner == pid else { return nil }
    var current: AXUIElement? = focus
    for _ in 0..<8 {
      guard let node = current else { break }
      if attribute(node, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole { return nil }
      let role = attribute(node, kAXRoleAttribute) as? String ?? ""
      let editable = attribute(node, "AXEditable") as? Bool ?? false
      var writable: DarwinBoolean = false
      let selectedTextWritable =
        AXUIElementIsAttributeSettable(node, kAXSelectedTextAttribute as CFString, &writable)
        == .success && writable.boolValue
      if [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role) || editable || selectedTextWritable {
        return node
      }
      current = element(attribute(node, kAXParentAttribute))
    }
    return nil
  }
  init?() {
    guard AXIsProcessTrusted(), let front = NSWorkspace.shared.frontmostApplication else {
      return nil
    }
    pid = front.processIdentifier
    guard pid != getpid() else { return nil }
    terminal = front.bundleIdentifier == "com.apple.Terminal"
    app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.25)
    var focused = Self.editor(in: app, pid: pid)
    if focused == nil {
      _ = AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
      _ = AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
      focused = Self.editor(in: app, pid: pid)
    }
    guard let focused,
      attribute(focused, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole
    else { return nil }
    var writable: DarwinBoolean = false
    direct =
      !terminal && AXUIElementIsAttributeSettable(focused, kAXSelectedTextAttribute as CFString, &writable)
      == .success && writable.boolValue && !isWebField(focused)
    field = focused
    window = element(attribute(app, kAXFocusedWindowAttribute))
    AXUIElementSetMessagingTimeout(field, 0.25)
    // An editor can report SelectedText as writable but fail to provide a
    // usable value or caret. Its native Paste handler can still insert text.
    if direct, read()?.valid != true { direct = false }
  }
  func isPasteTargetCurrent() -> Bool {
    guard AXIsProcessTrusted(), NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
      let current = Self.editor(in: app, pid: pid), CFEqual(current, field)
    else { return false }
    if let window {
      guard let win = element(attribute(app, kAXFocusedWindowAttribute)), CFEqual(win, window)
      else { return false }
    }
    return NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
  }
  func read() -> FieldState? {
    // Terminal's AXValue contains the entire changing screen and scrollback,
    // not the input buffer. Its native Paste handler owns caret placement.
    guard !terminal, isPasteTargetCurrent(), let value = attribute(field, kAXValueAttribute) as? String,
      let selection = attribute(field, kAXSelectedTextRangeAttribute),
      CFGetTypeID(selection) == AXValueGetTypeID()
    else { return nil }
    var range = CFRange()
    guard AXValueGetValue(selection as! AXValue, .cfRange, &range), range.location >= 0,
      range.length >= 0
    else { return nil }
    return FieldState(value, NSRange(location: range.location, length: range.length))
  }
  func select(_ range: NSRange) -> Bool {
    var r = CFRange(location: range.location, length: range.length)
    guard isPasteTargetCurrent(), let value = AXValueCreate(.cfRange, &r) else { return false }
    return AXUIElementSetAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, value)
      == .success
  }
  // A receipt may read the original field after a focus transition. All writes
  // and every undo still require the original window, field and selection.
  func showsValue(_ expected: String, before: FieldState, inserted: String) -> Bool {
    guard let value = attribute(field, kAXValueAttribute) as? String else { return false }
    if value == expected { return true }
    func displayedText(_ text: String) -> String {
      text.replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\u{00a0}", with: " ")
    }
    if value == before.value { return false }
    if displayedText(value) == displayedText(expected) { return true }
    // Rich editors may rewrite whitespace or add a trailing paragraph. Match
    // the insertion at its original position, never an unrelated occurrence.
    func compact(_ string: String) -> String {
      string.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
    let prefix = (before.value as NSString).substring(to: before.range.location)
    let needle = compact(prefix + inserted)
    let actual = compact(value)
    guard !compact(inserted).isEmpty, !compact(before.value).hasPrefix(needle) else { return false }
    return actual.hasPrefix(needle)
  }
  func insert(_ text: String, replacing before: FieldState, expected: String) -> Bool {
    guard read() == before else { return false }
    if !direct { return ClipboardPaste.perform(text, in: self, before: before, requireUnchanged: true) == .confirmed }
    _ = replaceSelected(text)
    let deadline = ProcessInfo.processInfo.systemUptime + 0.32
    repeat {
      if showsValue(expected, before: before, inserted: text) { return true }
      Thread.sleep(forTimeInterval: 0.01)
    } while ProcessInfo.processInfo.systemUptime < deadline
    return false
  }
  func replaceSelected(_ text: String) -> Bool {
    guard isPasteTargetCurrent() else { return false }
    if !direct {
      guard let before = read(), before.valid else { return false }
      return ClipboardPaste.perform(text, in: self, before: before, requireUnchanged: true) == .confirmed
    }
    return AXUIElementSetAttributeValue(
      field, kAXSelectedTextAttribute as CFString, text as CFString) == .success
  }
  func paste(_ text: String, before: FieldState?) -> NativePasteResult {
    ClipboardPaste.perform(text, in: self, before: before, requireUnchanged: false)
  }
}
struct Clipboard: ClipboardSink {
  let board: NSPasteboard
  init(_ board: NSPasteboard = .general) { self.board = board }
  var revision: Int? { board.changeCount }
  func contains(_ text: String) -> Bool { board.string(forType: .string) == text }
  func put(_ text: String) -> Bool {
    board.clearContents()
    return board.setString(text, forType: .string)
  }
}
extension BindingKey {
  static func flags(_ f: CGEventFlags) -> Int {
    (f.contains(.maskControl) ? 1 : 0) | (f.contains(.maskAlternate) ? 2 : 0)
      | (f.contains(.maskShift) ? 4 : 0) | (f.contains(.maskCommand) ? 8 : 0)
      | (f.contains(.maskSecondaryFn) ? 16 : 0)
  }
  var label: String {
    var s = [(1, "⌃"), (2, "⌥"), (4, "⇧"), (8, "⌘"), (16, "fn")].filter { mods & $0.0 != 0 }.map(
      \.1
    ).joined()
    if let key {
      let names = [
        49: "Space", 53: "Esc", 36: "Return", 48: "Tab", 51: "Delete", 123: "←", 124: "→", 125: "↓",
        126: "↑",
      ]
      s += names[key] ?? Self.keyName(key)
    }
    return s
  }
  private static func keyName(_ code: Int) -> String {
    let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource().takeRetainedValue()
    guard let ptr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
      return "Key \(code)"
    }
    let data = unsafeBitCast(ptr, to: CFData.self)
    let layout = UnsafeRawPointer(CFDataGetBytePtr(data)!).assumingMemoryBound(
      to: UCKeyboardLayout.self)
    var state: UInt32 = 0
    var count = 0
    var buffer = [UniChar](repeating: 0, count: 8)
    let result = UCKeyTranslate(
      layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
      OptionBits(kUCKeyTranslateNoDeadKeysBit), &state, 8, &count, &buffer)
    return result == noErr && count > 0
      ? String(utf16CodeUnits: buffer, count: count).uppercased() : "Key \(code)"
  }
}
final class Keys {
  private var port: CFMachPort?
  private var source: CFRunLoopSource?
  private var router = ShortcutRouter()
  var hold = HoldShortcut()
  var usesHold = true
  var locked: () -> Bool = { false }
  var onHold: (HoldEffect) -> Void = { _ in }
  var pending: DispatchWorkItem?
  var bindings = BindingKey.defaults
  var phase: () -> Phase = { .idle }
  var onAction: (Action) -> Void = { _ in }
  var learn: ((BindingKey) -> Void)?
  private let systemChords = SystemChords()
  private var learnMods = 0
  private var ignoreUp: Int?
  var active: Bool {
    guard let port, CFMachPortIsValid(port) else { return false }
    return CGEvent.tapIsEnabled(tap: port)
  }
  func start() -> Bool {
    if active { return true }
    stop()
    let kinds: [CGEventType] = [
      .flagsChanged, .keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .otherMouseDown,
      .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel,
    ]
    let mask = kinds.reduce(UInt64(0)) { $0 | 1 << $1.rawValue }
    let callback: CGEventTapCallBack = { _, type, event, ref in
      let keys = Unmanaged<Keys>.fromOpaque(ref!).takeUnretainedValue()
      if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        keys.router = ShortcutRouter()
        keys.hold = HoldShortcut()
        keys.pending?.cancel()
        if keys.usesHold && keys.phase() == .recording && !keys.locked() {
          DispatchQueue.main.async { keys.onHold(.cancel) }
        }
        if let p = keys.port { CGEvent.tapEnable(tap: p, enable: true) }
        return Unmanaged.passUnretained(event)
      }
      let mods = BindingKey.flags(event.flags)
      let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
      if type == .keyUp, keys.ignoreUp == code {
        keys.ignoreUp = nil
        return nil
      }
      if let learn = keys.learn {
        if type == .flagsChanged {
          keys.learnMods |= mods
          if mods == 0, keys.learnMods != 0 {
            let value = BindingKey(keys.learnMods)
            keys.endLearn()
            learn(value)
          }
        } else if type == .keyDown {
          keys.ignoreUp = code
          keys.endLearn()
          learn(.init(mods, code))
          return nil
        }
        return Unmanaged.passUnretained(event)
      }
      let input: KeyEvent
      switch type {
      case .flagsChanged: input = .flags(mods)
      case .keyDown:
        input = .down(code, mods, event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
      case .keyUp: input = .up(code)
      default: input = .pointer
      }
      return keys.route(input) ? nil : Unmanaged.passUnretained(event)
    }
    guard
      let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: mask, callback: callback,
        userInfo: Unmanaged.passUnretained(self).toOpaque())
    else { return false }
    port = tap
    source = CFMachPortCreateRunLoopSource(nil, tap, 0)
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    return active
  }
  /// Applies one keyboard event to the shortcuts. True means it was ours to swallow.
  private func route(_ input: KeyEvent) -> Bool {
    var regular = bindings
    if usesHold, let start = regular.removeValue(forKey: .toggle), let lock = regular[.lock],
      let cancel = regular[.cancel]
    {
      let (effect, consumed) = hold.handle(
        input, phase: phase(), locked: locked(), start: start, lock: lock,
        cancel: cancel)
      if let effect {
        pending?.cancel()
        if effect == .arm {
          let work = DispatchWorkItem { [weak self] in
            guard let self, let action = self.hold.fire() else { return }
            self.onHold(action)
          }
          pending = work
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.065, execute: work)
        } else if effect != .disarm {
          DispatchQueue.main.async { self.onHold(effect) }
        }
      }
      if lock.key != nil { regular.removeValue(forKey: .lock) }
      if consumed { return true }
    }
    let (action, consume) = router.handle(
      input, time: ProcessInfo.processInfo.systemUptime, phase: phase(),
      bindings: regular)
    if let action { DispatchQueue.main.async { self.onAction(action) } }
    return consume
  }
  /// Password prompts in any app, even in the background, hide Space and Escape
  /// from the tap. Registered system chords still arrive, so use those meanwhile.
  func followSecureInput() {
    guard active, learn == nil, IsSecureEventInputEnabled() else {
      systemChords.register([])
      return
    }
    systemChords.onPress = { [weak self] chord in
      guard let self, let key = chord.key else { return }
      _ = self.route(.down(key, chord.mods, false))
      _ = self.route(.up(key))
    }
    systemChords.register(
      SecureInputChords.needed(phase: phase(), holding: usesHold, bindings: bindings))
  }
  func stop() {
    systemChords.register([])
    guard let port else { return }
    if CFMachPortIsValid(port) {
      CGEvent.tapEnable(tap: port, enable: false)
    }
    if let source {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
      CFRunLoopSourceInvalidate(source)
    }
    CFMachPortInvalidate(port)
    self.port = nil
    source = nil
    ignoreUp = nil
    pending?.cancel()
    pending = nil
    router = ShortcutRouter()
    hold = HoldShortcut()
    if usesHold && phase() == .recording && !locked() { onHold(.cancel) }
  }
  func endLearn() {
    learn = nil
    learnMods = 0
    pending?.cancel()
    hold = HoldShortcut()
    router = ShortcutRouter()
  }
}

/// Global chords delivered by the system itself, independent of the event tap.
final class SystemChords {
  var onPress: (BindingKey) -> Void = { _ in }
  private var chords = [BindingKey](), references = [EventHotKeyRef]()
  private var handler: EventHandlerRef?
  private let signature: OSType = 0x4F53_504B  // OSPK

  func register(_ wanted: [BindingKey]) {
    guard wanted != chords else { return }
    references.forEach { UnregisterEventHotKey($0) }
    references = []
    chords = wanted
    guard !wanted.isEmpty else { return }
    installHandler()
    for (index, chord) in wanted.enumerated() {
      guard let key = chord.key else { continue }
      let mods =
        (chord.mods & 1 != 0 ? controlKey : 0) | (chord.mods & 2 != 0 ? optionKey : 0)
        | (chord.mods & 4 != 0 ? shiftKey : 0) | (chord.mods & 8 != 0 ? cmdKey : 0)
      var reference: EventHotKeyRef?
      let status = RegisterEventHotKey(
        UInt32(key), UInt32(mods), EventHotKeyID(signature: signature, id: UInt32(index)),
        GetApplicationEventTarget(), 0, &reference)
      if status == noErr, let reference { references.append(reference) }
    }
  }
  private func installHandler() {
    guard handler == nil else { return }
    var kind = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, context in
        let me = Unmanaged<SystemChords>.fromOpaque(context!).takeUnretainedValue()
        var id = EventHotKeyID()
        guard
          GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
            MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
          id.signature == me.signature, me.chords.indices.contains(Int(id.id))
        else { return OSStatus(eventNotHandledErr) }
        me.onPress(me.chords[Int(id.id)])
        return noErr
      }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
  }
  deinit {
    references.forEach { UnregisterEventHotKey($0) }
    if let handler { RemoveEventHandler(handler) }
  }
}

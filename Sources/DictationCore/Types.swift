import Foundation

public enum Phase: String, Codable { case idle, recording, paused, transcribing, cleaning }
public enum Action: String, Codable, CaseIterable {
  case toggle, lock, pause, cancel, recall
  public func available(in phase: Phase) -> Bool {
    switch self {
    case .lock: return phase == .idle || phase == .recording
    case .pause: return phase == .recording || phase == .paused
    case .cancel: return phase != .idle
    case .recall: return phase == .idle
    case .toggle: return phase == .idle || phase == .recording || phase == .paused
    }
  }
}
public enum Mode: String, Codable, CaseIterable {
  case verbatim = "Verbatim"
  case light = "Light"
  case polished = "Polished"
}
public enum Profile: String, Codable, CaseIterable {
  case standard = "General"
  case email = "Email"
  case messaging = "Messaging"
  case code = "Coding"
  case notes = "Notes"
  case prompt = "AI prompts"
}

public struct Session {
  public private(set) var phase = Phase.idle
  public private(set) var id = UUID()
  public init() {}
  @discardableResult public mutating func apply(_ action: Action) -> Bool {
    switch (phase, action) {
    case (.idle, .toggle):
      id = UUID()
      phase = .recording
    case (.recording, .toggle), (.paused, .toggle): phase = .transcribing
    case (.recording, .pause): phase = .paused
    case (.paused, .pause): phase = .recording
    case (_, .cancel) where phase != .idle:
      id = UUID()
      phase = .idle
    default: return false
    }
    return true
  }
  public mutating func recognized(_ token: UUID) -> Bool {
    guard id == token, phase == .transcribing else { return false }
    phase = .cleaning
    return true
  }
  public mutating func complete(_ token: UUID) -> Bool {
    guard id == token, phase == .cleaning else { return false }
    phase = .idle
    return true
  }
}

/// The grace period between asking to cancel a take and discarding it.
public struct CancelCountdown {
  public static let seconds = 5.0
  /// Anything shorter is treated as a misfire and discarded at once.
  public static let minimumTake = 2.0
  public static func applies(to take: Double) -> Bool { take >= minimumTake }
  private let started: Double
  public init(at time: Double) { started = time }
  public func fraction(at time: Double) -> Double {
    min(1, max(0, (time - started) / Self.seconds))
  }
  public func expired(at time: Double) -> Bool { fraction(at: time) >= 1 }
}

public struct BindingKey: Codable, Equatable {
  public var mods: Int  // control 1, option 2, shift 4, command 8, function 16
  public var key: Int?  // physical macOS virtual key, nil for a clean modifier tap
  public init(_ mods: Int, _ key: Int? = nil) {
    self.mods = mods
    self.key = key
  }
  public static let escape = BindingKey(0, 53)
  public static let defaults: [Action: BindingKey] = [
    .toggle: .init(10), .lock: .init(10, 49), .cancel: .escape,
    .recall: .init(9, 9),
  ]
  public func isAllowed(for action: Action) -> Bool {
    mods != 0 || (action == .cancel && self == .escape)
  }
  public static func resolved(_ stored: [Action: BindingKey]) -> [Action: BindingKey] {
    defaults.merging(stored.filter { $0.value.isAllowed(for: $0.key) }) { _, saved in saved }
  }
}
/// Chords to register with the system while Secure Input hides key presses from
/// the event tap. Modifier changes still reach the tap, so a modifier-only hold
/// needs nothing here.
public enum SecureInputChords {
  public static func needed(
    phase: Phase, holding: Bool, bindings: [Action: BindingKey]
  ) -> [BindingKey] {
    var chords = [BindingKey]()
    func add(_ chord: BindingKey) {
      // The system cannot register chords that include fn.
      if chord.key != nil, chord.mods & 16 == 0, !chords.contains(chord) { chords.append(chord) }
    }
    for action in Action.allCases {
      guard action.available(in: phase), let chord = bindings[action],
        chord.isAllowed(for: action)
      else { continue }
      // A held key needs its release, which a registered chord does not report here.
      if holding && action == .toggle { continue }
      add(chord)
    }
    if phase != .idle {
      add(.escape)
      if holding, let start = bindings[.toggle] { add(.init(start.mods, BindingKey.escape.key)) }
    }
    return chords
  }
}
public enum KeyEvent {
  case flags(Int)
  case down(Int, Int, Bool)
  case up(Int)
  case pointer
}
public struct ShortcutRouter {
  public init() {}
  private var started: Double?
  private var peak = 0
  private var tainted = false
  private var held = Set<Int>()
  private var swallowed = Set<Int>()
  public mutating func handle(
    _ e: KeyEvent, time: Double, phase: Phase, bindings: [Action: BindingKey]
  ) -> (Action?, Bool) {
    func available(_ action: Action) -> Bool { action.available(in: phase) }
    switch e {
    case .flags(let mods):
      if mods != 0 {
        if started == nil {
          started = time
          tainted = !held.isEmpty
        }
        peak |= mods
        // An overlapping union of two unrelated taps is not a chord.
        if peak == mods { observedPeak = mods }
        return (nil, false)
      }
      defer {
        started = nil
        peak = 0
        tainted = false
        observedPeak = 0
      }
      guard let start = started, time - start <= 0.55, !tainted, observedPeak == peak else {
        return (nil, false)
      }
      return (Action.allCases.first { available($0) && bindings[$0] == .init(peak) }, false)
    case .down(let key, let mods, let repeated):
      if started != nil { tainted = true }
      held.insert(key)
      if swallowed.contains(key) { return (nil, true) }
      guard !repeated else { return (nil, false) }
      let chord = BindingKey(mods, key)
      let action = available(.cancel) && chord == .escape
        ? Action.cancel
        : Action.allCases.first { available($0) && chord.isAllowed(for: $0) && bindings[$0] == chord }
      guard let action else { return (nil, false) }
      swallowed.insert(key)
      return (action, true)
    case .up(let key):
      held.remove(key)
      return (nil, swallowed.remove(key) != nil)
    case .pointer:
      if started != nil { tainted = true }
      return (nil, false)
    }
  }
  private var observedPeak = 0
}

public struct Term: Identifiable, Codable, Equatable {
  public var id = UUID()
  public var spoken: String
  public var written: String
  public var category: String
  public init(_ spoken: String, _ written: String, _ category: String = "Term") {
    self.spoken = spoken
    self.written = written
    self.category = category
  }
}
public struct Entry: Codable, Identifiable {
  public var id = UUID()
  public var date = Date()
  public var raw: String, clean: String, model: String, speech = "Parakeet TDT 0.6B v3"
  public var mode: Mode, profile: Profile, application: String
  public var seconds: Double, asrSeconds: Double, cleanSeconds: Double
  public var correction: String?
  public var rating: Int = 0
  public var approved = false
  public var audioFile: String?
  public var dictionary: [Term]
  public var instruction: String
  public init(
    raw: String, clean: String, model: String, mode: Mode, profile: Profile, application: String,
    seconds: Double, asrSeconds: Double, cleanSeconds: Double, dictionary: [Term],
    instruction: String
  ) {
    self.raw = raw
    self.clean = clean
    self.model = model
    self.mode = mode
    self.profile = profile
    self.application = application
    self.seconds = seconds
    self.asrSeconds = asrSeconds
    self.cleanSeconds = cleanSeconds
    self.dictionary = dictionary
    self.instruction = instruction
  }
}
public enum Training {
  public static func jsonl(_ entries: [Entry]) throws -> Data {
    var output = Data()
    for e in entries where e.approved {
      let answer = (e.correction ?? e.clean).trimmingCharacters(in: .whitespaces)
      guard !answer.isEmpty else { continue }
      let messages = [
        ["role": "system", "content": e.instruction], ["role": "user", "content": e.raw],
        ["role": "assistant", "content": answer],
      ]
      output.append(
        try JSONSerialization.data(withJSONObject: ["messages": messages], options: [.sortedKeys]))
      output.append(10)
    }
    return output
  }
  public static func suggestions(_ entries: [Entry]) -> [Term] {
    var counts = [String: Int]()
    for e in entries {
      guard let corrected = e.correction, corrected != e.clean else { continue }
      var a = e.clean.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
      var b = corrected.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
      while let x = a.first, x == b.first {
        a.removeFirst()
        b.removeFirst()
      }
      while let x = a.last, x == b.last {
        a.removeLast()
        b.removeLast()
      }
      guard (1...5).contains(a.count), (1...5).contains(b.count) else { continue }
      let pair = [a, b].map {
        $0.joined(separator: " ").trimmingCharacters(in: .punctuationCharacters)
      }
      guard !pair.contains(""), pair[0] != pair[1] else { continue }
      counts[pair.joined(separator: "\u{1F}"), default: 0] += 1
    }
    return counts.filter { $0.value >= 2 }.sorted { $0.key < $1.key }.map {
      let p = $0.key.components(separatedBy: "\u{1F}")
      return Term(p[0], p[1])
    }
  }
}

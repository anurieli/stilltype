import Foundation

public enum UsageLevel: Int, Comparable, Sendable {
  case normal, elevated, high
  public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// The point where a reading turns orange (elevated) and then red (high).
public struct UsageLimit: Equatable, Sendable {
  public let elevated: Double, high: Double
  public init(elevated: Double, high: Double) {
    self.elevated = elevated
    self.high = high
  }
  public func level(_ value: Double) -> UsageLevel {
    value >= high ? .high : value >= elevated ? .elevated : .normal
  }
  /// The meter is full once usage is high.
  public func fraction(_ value: Double) -> Double { min(1, max(0, value / high)) }

  /// The default models settle near 1.7 GB. Macs with little memory get lower limits.
  public static func memory(installed: UInt64) -> UsageLimit {
    let total = Double(installed)
    return UsageLimit(elevated: min(3e9, total * 0.25), high: min(5e9, total * 0.4))
  }
  /// Percent of one core, averaged over a minute, so a normal dictation burst stays green.
  public static let cpu = UsageLimit(elevated: 40, high: 100)
}

public struct ProcessUsage: Equatable, Sendable {
  public let id: String, memory: UInt64, cpuSeconds: Double
  public init(id: String, memory: UInt64, cpuSeconds: Double) {
    self.id = id
    self.memory = memory
    self.cpuSeconds = cpuSeconds
  }
}

/// Totals across the app and its workers. CPU is a rolling average.
public struct UsageHistory: Sendable {
  public private(set) var memory = 0.0
  public private(set) var peakMemory = 0.0
  private let window: Double
  private var seen: [String: Double]?
  private var spent = 0.0
  private var points = [(time: Double, spent: Double)]()
  public init(window: Double = 60) { self.window = window }

  public var cpuPercent: Double {
    guard let first = points.first, let last = points.last else { return 0 }
    // Always divide by a full window, so loading models at launch is not an alarm.
    return (last.spent - first.spent) / max(window, last.time - first.time) * 100
  }
  public mutating func record(_ processes: [ProcessUsage], at time: Double) {
    guard !processes.isEmpty else { return }
    memory = processes.reduce(0) { $0 + Double($1.memory) }
    peakMemory = max(peakMemory, memory)
    // A process that appeared since the last reading did all its work since then.
    if let seen {
      for p in processes { spent += max(0, p.cpuSeconds - (seen[p.id] ?? 0)) }
    }
    seen = Dictionary(processes.map { ($0.id, $0.cpuSeconds) }, uniquingKeysWith: max)
    points.append((time, spent))
    while points.count > 2, points[1].time <= time - window { points.removeFirst() }
  }
}

import AppKit
import Darwin
import DictationCore
import SwiftUI

enum UsageProbe {
  private static let secondsPerTick: Double = {
    var t = mach_timebase_info()
    mach_timebase_info(&t)
    return Double(t.numer) / Double(t.denom) / 1e9
  }()
  static func read(_ pid: pid_t) -> ProcessUsage? {
    var info = rusage_info_v4()
    let result = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
        proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
      }
    }
    guard result == 0 else { return nil }
    return ProcessUsage(
      id: "\(pid)-\(info.ri_proc_start_abstime)", memory: info.ri_phys_footprint,
      cpuSeconds: Double(info.ri_user_time + info.ri_system_time) * secondsPerTick)
  }
  static func children(_ pid: pid_t) -> [pid_t] {
    var ids = [pid_t](repeating: 0, count: 64)
    let count = proc_listchildpids(pid, &ids, Int32(ids.count * MemoryLayout<pid_t>.size))
    return count > 0 ? Array(ids.prefix(Int(count))) : []
  }
  /// This process and everything it started, including the cleanup model.
  static func tree(_ root: pid_t = getpid()) -> [ProcessUsage] {
    var queue = [root]
    var visited = Set<pid_t>()
    var found = [ProcessUsage]()
    while let pid = queue.popLast() {
      guard visited.insert(pid).inserted else { continue }
      if let usage = read(pid) { found.append(usage) }
      queue += children(pid)
    }
    return found
  }
}

@MainActor final class UsageMonitor: ObservableObject {
  @Published private(set) var history = UsageHistory()
  let memoryLimit = UsageLimit.memory(installed: ProcessInfo.processInfo.physicalMemory)
  private var timer: Timer?

  var level: UsageLevel {
    max(memoryLimit.level(history.memory), UsageLimit.cpu.level(history.cpuPercent))
  }
  func start() { schedule(every: 5) }
  func menu(open: Bool) { schedule(every: open ? 1 : 5) }
  func stop() {
    timer?.invalidate()
    timer = nil
  }
  func sample() {
    history.record(UsageProbe.tree(), at: ProcessInfo.processInfo.systemUptime)
  }
  private func schedule(every seconds: TimeInterval) {
    stop()
    sample()
    let next = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.sample() }
    }
    next.tolerance = seconds / 5
    // Common modes keep the numbers moving while the menu is open.
    RunLoop.main.add(next, forMode: .common)
    timer = next
  }
}

extension UsageLevel {
  var color: Color {
    switch self {
    case .normal: .green
    case .elevated: .orange
    case .high: .red
    }
  }
  var label: String {
    switch self {
    case .normal: "Normal"
    case .elevated: "Elevated"
    case .high: "High"
    }
  }
  var symbol: String {
    switch self {
    case .normal: "gauge.with.dots.needle.33percent"
    case .elevated: "gauge.with.dots.needle.67percent"
    case .high: "exclamationmark.triangle.fill"
    }
  }
}

struct UsageMeterView: View {
  @ObservedObject var monitor: UsageMonitor
  var body: some View {
    UsagePanel(
      memory: monitor.history.memory, peak: monitor.history.peakMemory,
      cpu: monitor.history.cpuPercent, memoryLimit: monitor.memoryLimit)
  }
}

struct UsagePanel: View {
  let memory: Double, peak: Double, cpu: Double, memoryLimit: UsageLimit
  private var level: UsageLevel { max(memoryLimit.level(memory), UsageLimit.cpu.level(cpu)) }
  static func size(_ bytes: Double) -> String {
    bytes >= 1e9
      ? String(format: "%.1f GB", bytes / 1e9) : String(format: "%.0f MB", bytes / 1e6)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 6) {
        Image(systemName: level.symbol).foregroundStyle(level.color)
        Text("Usage").fontWeight(.semibold)
        Spacer()
        Text(level.label).foregroundStyle(.secondary)
      }.font(.system(size: 12))
      row("Memory", Self.size(memory), memory, memoryLimit)
      row("CPU", String(format: "%.0f%%", cpu), cpu, .cpu)
      Text("Peak memory \(Self.size(peak)) · CPU is a 1 min average")
        .font(.system(size: 10)).foregroundStyle(.secondary)
    }
    .padding(.horizontal, 14).padding(.vertical, 6)
    .frame(width: 270)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      "Usage \(level.label). Memory \(Self.size(memory)). CPU \(Int(cpu.rounded())) percent.")
  }
  private func row(_ name: String, _ text: String, _ value: Double, _ limit: UsageLimit)
    -> some View
  {
    HStack(spacing: 8) {
      Text(name).frame(width: 50, alignment: .leading)
      GeometryReader { area in
        ZStack(alignment: .leading) {
          Capsule().fill(.primary.opacity(0.12))
          Capsule().fill(limit.level(value).color)
            .frame(width: max(6, area.size.width * limit.fraction(value)))
        }
      }.frame(height: 6)
      Text(text).monospacedDigit().frame(width: 52, alignment: .trailing)
    }.font(.system(size: 11))
  }
}

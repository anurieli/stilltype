import Testing

@testable import DictationCore

struct UsageTests {
  @Test func thresholdsChangeLevelAtTheLimit() {
    let limit = UsageLimit(elevated: 3, high: 5)
    #expect(limit.level(2.9) == .normal)
    #expect(limit.level(3) == .elevated)
    #expect(limit.level(5) == .high)
    #expect(limit.fraction(2.5) == 0.5)
    #expect(limit.fraction(50) == 1)
  }
  @Test func memoryLimitsShrinkOnSmallMacs() {
    #expect(UsageLimit.memory(installed: 96 << 30) == UsageLimit(elevated: 3e9, high: 5e9))
    let small = UsageLimit.memory(installed: 8 << 30)
    #expect(small.level(1.7e9) == .normal)
    #expect(small.level(2.5e9) == .elevated)
    #expect(small.level(4e9) == .high)
  }
  @Test func totalsMemoryAndKeepsThePeak() {
    var h = UsageHistory()
    h.record([.init(id: "a", memory: 100, cpuSeconds: 0), .init(id: "b", memory: 50, cpuSeconds: 0)], at: 0)
    h.record([.init(id: "a", memory: 40, cpuSeconds: 0)], at: 5)
    #expect(h.memory == 40)
    #expect(h.peakMemory == 150)
  }
  @Test func cpuIgnoresWorkBeforeTheFirstReadingAndAveragesTheWindow() {
    var h = UsageHistory(window: 60)
    h.record([.init(id: "a", memory: 1, cpuSeconds: 500)], at: 0)
    #expect(h.cpuPercent == 0)
    h.record([.init(id: "a", memory: 1, cpuSeconds: 510)], at: 10)
    #expect(h.cpuPercent == 100)
    for t in stride(from: 20.0, through: 80, by: 10) {
      h.record([.init(id: "a", memory: 1, cpuSeconds: 510)], at: t)
    }
    #expect(h.cpuPercent == 0)
  }
  @Test func cpuCountsNewWorkersAndSurvivesTheirExit() {
    var h = UsageHistory()
    h.record([.init(id: "a", memory: 1, cpuSeconds: 1)], at: 0)
    h.record([.init(id: "a", memory: 1, cpuSeconds: 1), .init(id: "w", memory: 1, cpuSeconds: 5)], at: 10)
    #expect(h.cpuPercent == 50)
    h.record([.init(id: "a", memory: 1, cpuSeconds: 1)], at: 20)
    #expect(h.cpuPercent == 25)
  }
}

import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

struct UsageMeterTests {
  @Test func readsThisProcessAndItsChildren() throws {
    let child = Process()
    child.executableURL = URL(fileURLWithPath: "/bin/sleep")
    child.arguments = ["20"]
    try child.run()
    defer { child.terminate() }
    #expect(UsageProbe.children(getpid()).contains(child.processIdentifier))
    let tree = UsageProbe.tree()
    #expect(tree.contains { $0.id.hasPrefix("\(child.processIdentifier)-") })
    let own = try #require(tree.first { $0.id.hasPrefix("\(getpid())-") })
    #expect(own.memory > 1_000_000)
  }
  @Test func cpuTimeIsInSeconds() throws {
    // `yes` keeps one core busy, so it gains about one CPU second per second.
    let child = Process()
    child.executableURL = URL(fileURLWithPath: "/usr/bin/yes")
    child.standardOutput = FileHandle.nullDevice
    try child.run()
    defer { child.terminate() }
    let first = try #require(UsageProbe.read(child.processIdentifier))
    Thread.sleep(forTimeInterval: 1)
    let second = try #require(UsageProbe.read(child.processIdentifier))
    let spent = second.cpuSeconds - first.cpuSeconds
    #expect(spent > 0.3 && spent < 1.5)
  }
  @MainActor @Test func levelsAndRepeatedChecksDoNotRedrawTheApp() {
    let studio = Studio()
    studio.refreshPermissions()
    var redraws = 0
    let watch = studio.objectWillChange.sink { redraws += 1 }
    studio.refreshPermissions()
    for i in 1...10 {
      studio.meter.add(Double(i) / 10)
      studio.elapsed = Double(i) * 0.09
    }
    #expect(redraws == 0)
    #expect(studio.meter.levels.count == 20 && studio.meter.levels.last == 1)
    studio.elapsed = 1.1
    #expect(redraws == 1 && studio.elapsedSeconds == 1)
    watch.cancel()
  }
  @MainActor @Test func meterIsTheLastMenuItem() throws {
    let delegate = AppDelegate(studio: Studio())
    let menu = delegate.makeStatusMenu()
    delegate.addUsageMeter(to: menu)
    #expect(menu.items.last?.view != nil)
    #expect(menu.items.last(where: { $0.view == nil && !$0.isSeparatorItem })?.title == "Quit OpenSpeech")
    #expect(menu.delegate === delegate)
  }
  @MainActor @Test func rendersEveryLevel() throws {
    let limit = UsageLimit(elevated: 3e9, high: 5e9)
    for (name, memory, cpu) in [("normal", 1.7e9, 3.0), ("elevated", 3.4e9, 12), ("high", 5.6e9, 130)] {
      for scheme in [ColorScheme.light, .dark] {
        let renderer = ImageRenderer(
          content: UsagePanel(memory: memory, peak: 5.6e9, cpu: cpu, memoryLimit: limit)
            .background(scheme == .dark ? Color(white: 0.15) : .white).environment(\.colorScheme, scheme))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        #expect(image.width == 540)
        if let folder = ProcessInfo.processInfo.environment["USAGE_RENDER_DIR"] {
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
          try png?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name)-\(scheme).png"))
        }
      }
    }
  }
}

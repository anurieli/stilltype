import Foundation
import Testing

@testable import DictationCore

struct HoldTests {
  struct Driver {
    var r = HoldShortcut()
    var phase = Phase.idle, locked = false
    var start = BindingKey(10)
    var cancel = BindingKey.escape
    mutating func event(_ e: KeyEvent) -> (HoldEffect?, Bool) {
      r.handle(
        e, phase: phase, locked: locked, start: start, lock: .init(10, 49), cancel: cancel)
    }
  }
  @Test func releaseEitherModifierFinishesOnce() {
    for remaining in [2, 8, 0] {
      var d = Driver()
      _ = d.event(.flags(2))
      let armed = d.event(.flags(10))
      #expect(armed.0 == .arm)
      let active = d.r.fire()
      #expect(active == .start)
      d.phase = .recording
      let released = d.event(.flags(remaining))
      #expect(released.0 == .finish)
      let rest = d.event(.flags(0))
      #expect(rest.0 == nil)
    }
  }
  @Test func lockWorksBeforeAndAfterMicStarts() {
    for quick in [true, false] {
      var d = Driver()
      _ = d.event(.flags(10))
      if !quick {
        _ = d.r.fire()
        d.phase = .recording
      }
      let lock = d.event(.down(49, 10, false))
      #expect(lock.0 == .lock)
      #expect(lock.1)
      d.phase = .recording
      d.locked = true
      let repeated = d.event(.down(49, 10, true))
      #expect(repeated.0 == nil && repeated.1)
      _ = d.event(.up(49))
      let release = d.event(.flags(0))
      #expect(release.0 == nil)
      let arm = d.event(.flags(10))
      #expect(arm.0 == nil)
      let end = d.event(.flags(2))
      #expect(end.0 == .finish)
    }
  }
  @Test func unrelatedChordDisarmsPendingButDoesNotCancelRunningCapture() {
    for late in [true, false] {
      var d = Driver()
      _ = d.event(.flags(2))
      _ = d.event(.flags(10))
      if late {
        _ = d.r.fire()
        d.phase = .recording
      }
      let out = d.event(.down(8, 10, false))
      #expect(out.0 == (late ? nil : .disarm))
      #expect(!out.1)
      _ = d.event(.up(8))
      let release = d.event(.flags(0))
      #expect(release.0 == (late ? .finish : nil))
      let obsolete = d.r.fire()
      #expect(obsolete == nil)
    }
  }
  @Test func extraModifierAndPointerDoNotInterruptRunningCapture() {
    var d = Driver()
    _ = d.event(.flags(10))
    _ = d.r.fire()
    d.phase = .recording
    let pointer = d.event(.pointer)
    #expect(pointer.0 == nil && !pointer.1)
    let modifier = d.event(.flags(14))
    #expect(modifier.0 == nil && !modifier.1)
    let typed = d.event(.down(36, 14, false))
    #expect(typed.0 == nil && !typed.1)
    #expect(d.event(.flags(6)).0 == .finish)
  }
  @Test func releasedBeforeArmingDoesNotStartLater() {
    var d = Driver()
    _ = d.event(.flags(10))
    let release = d.event(.flags(0))
    #expect(release.0 == .disarm)
    let late = d.r.fire()
    #expect(late == nil)
  }
  @Test func escapeDiscardsHoldAndLockedTakeWithoutFinishingOnRelease() {
    for phase in [Phase.recording, .paused] {
      var d = Driver()
      d.cancel = .init(8, 51)
      d.phase = phase
      d.locked = true
      _ = d.event(.flags(10))
      let cancelled = d.event(.down(53, 10, false))
      #expect(cancelled.0 == .cancel && cancelled.1)
      d.phase = .idle
      #expect(d.event(.up(53)).1)
      #expect(d.event(.flags(0)).0 == nil)
    }
    var d = Driver()
    _ = d.event(.flags(10))
    _ = d.r.fire()
    d.phase = .recording
    let cancelled = d.event(.down(53, 10, false))
    #expect(cancelled.0 == .cancel && cancelled.1)
    #expect(d.event(.flags(0)).0 == nil)
  }
  @Test func secureInputRegistersOnlyTheKeysTheTapCannotSee() {
    let custom: [Action: BindingKey] = [
      .toggle: .init(3), .lock: .init(3, 49), .cancel: .escape, .recall: .init(9, 9),
    ]
    func chords(_ phase: Phase, holding: Bool = true) -> [BindingKey] {
      SecureInputChords.needed(phase: phase, holding: holding, bindings: custom)
    }
    #expect(chords(.idle) == [.init(3, 49), .init(9, 9)])
    #expect(chords(.recording) == [.init(3, 49), .escape, .init(3, 53)])
    #expect(chords(.cleaning) == [.escape, .init(3, 53)])
    #expect(
      SecureInputChords.needed(
        phase: .idle, holding: false, bindings: [.toggle: .init(2, 49), .lock: .init(16, 49)])
        == [.init(2, 49)])
  }
  @Test func registeredSpaceLocksAHoldAndReleaseDoesNotFinish() {
    // Under Secure Input the modifiers come from the tap and Space from the system.
    var d = Driver()
    _ = d.event(.flags(10))
    _ = d.r.fire()
    d.phase = .recording
    #expect(d.event(.down(49, 10, false)).0 == .lock)
    _ = d.event(.up(49))
    d.locked = true
    #expect(d.event(.flags(0)).0 == nil)
  }
  @Test func lockWithAllKeysReportedTogether() {
    var d = Driver()
    let combo = d.event(.down(49, 10, false))
    #expect(combo.0 == .lock && combo.1)
  }
  @Test func customNonModifierPushToTalk() {
    var d = Driver()
    d.start = .init(2, 49)
    _ = d.event(.flags(2))
    let press = d.event(.down(49, 2, false))
    #expect(press.0 == .arm && press.1)
    _ = d.r.fire()
    let up = d.event(.up(49))
    #expect(up.0 == .finish && up.1)
  }
  @Test func extraModifierAndClickDisarm() {
    for input in [KeyEvent.flags(14), .pointer] {
      var d = Driver()
      _ = d.event(.flags(10))
      let cancelled = d.event(input)
      #expect(cancelled.0 == .disarm && !cancelled.1)
      let released = d.event(.flags(0))
      #expect(released.0 == nil)
    }
  }
}

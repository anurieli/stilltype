import AppKit
import Testing

@testable import Studio

struct MenuTests {
  @MainActor @Test func quitUsesStandardCommandQ() throws {
    let delegate = AppDelegate(studio: Studio())
    let menu = delegate.makeStatusMenu()
    let quit = try #require(menu.item(withTitle: "Quit OpenSpeech"))
    #expect(quit.keyEquivalent == "q")
    #expect(quit.keyEquivalentModifierMask == .command)
    #expect(quit.action == #selector(AppDelegate.quit))
    let applicationMenu = try #require(menu.copy() as? NSMenu)
    #expect(applicationMenu.item(withTitle: "Quit OpenSpeech")?.keyEquivalent == "q")
  }
}

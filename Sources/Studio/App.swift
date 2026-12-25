import AVFoundation
import AppKit
import DictationCore
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate,
  NSMenuDelegate
{
  let studio: Studio
  let usage = UsageMonitor()
  init(studio: Studio) {
    self.studio = studio
    super.init()
  }
  var item: NSStatusItem!, window: NSWindow!, hud: NSPanel!
  func makeStatusMenu() -> NSMenu {
    let menu = NSMenu()
    menu.autoenablesItems = false
    for (name, action, key) in [
      ("Open OpenSpeech", #selector(openStudio), ""),
      ("Start / finish dictation", #selector(toggle), ""),
      ("Paste Back", #selector(recall), ""),
      ("Settings…", #selector(settings), ""),
      ("Undo Last Paste", #selector(undoLastPaste), ""),
      ("Quit OpenSpeech", #selector(quit), "q"),
    ] {
      let entry = NSMenuItem(title: name, action: action, keyEquivalent: key)
      entry.target = self
      menu.addItem(entry)
    }
    menu.item(withTitle: "Undo Last Paste")?.isHidden = true
    return menu
  }
  func addUsageMeter(to menu: NSMenu) {
    let view = NSHostingView(rootView: UsageMeterView(monitor: usage))
    view.frame.size = view.fittingSize
    let entry = NSMenuItem()
    entry.view = view
    menu.addItem(.separator())
    menu.addItem(entry)
    menu.delegate = self
  }
  func menuWillOpen(_ menu: NSMenu) { usage.menu(open: true) }
  func menuDidClose(_ menu: NSMenu) { usage.menu(open: false) }
  func applicationDidFinishLaunching(_ note: Notification) {
    guard hud == nil else { return }
    if let id = Bundle.main.bundleIdentifier,
      let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: {
        $0.processIdentifier != getpid() && !$0.isTerminated
      })
    {
      other.activate(options: [])
      NSApp.terminate(nil)
      return
    }
    NSApp.setActivationPolicy(.accessory)
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.image = NSImage(
      systemSymbolName: "waveform", accessibilityDescription: "OpenSpeech")
    let menu = makeStatusMenu()
    item.menu = menu
    let mainMenu = NSMenu()
    let appItem = NSMenuItem()
    let editItem = NSMenuItem()
    mainMenu.addItem(appItem)
    mainMenu.setSubmenu((menu.copy() as! NSMenu), for: appItem)
    addUsageMeter(to: menu)
    usage.start()
    let edit = NSMenu(title: "Edit")
    for (name, action, key) in [
      ("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
      ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"),
    ] { edit.addItem(withTitle: name, action: NSSelectorFromString(action), keyEquivalent: key) }
    mainMenu.addItem(editItem)
    mainMenu.setSubmenu(edit, for: editItem)
    let windowMenu = NSMenu(title: "Window")
    windowMenu.addItem(
      withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    let windowItem = NSMenuItem()
    mainMenu.addItem(windowItem)
    mainMenu.setSubmenu(windowMenu, for: windowItem)
    NSApp.mainMenu = mainMenu
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 930, height: 650),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
    )
    window.title = "OpenSpeech"
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.contentView = NSHostingView(rootView: StudioView(s: studio))
    window.center()
    window.setFrameAutosaveName("OpenSpeechStudio")
    hud = DockPanel(
      contentRect: NSRect(x: 0, y: 0, width: 340, height: 60),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    hud.isOpaque = false
    hud.backgroundColor = .clear
    hud.hasShadow = false
    hud.isFloatingPanel = true
    hud.level = .floating
    hud.hidesOnDeactivate = false
    hud.becomesKeyOnlyIfNeeded = true
    hud.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    hud.acceptsMouseMovedEvents = true
    let hosting = WidgetHost(rootView: Indicator(s: studio))
    hosting.onHover = { [weak self] hover in self?.studio.hoverWidget(hover) }
    hud.contentView = hosting
    studio.onOpenStudio = { [weak self] page in
      self?.studio.page = page
      self?.openStudio()
    }
    studio.onHUD = { [weak self] show in self?.presentHUD(show) }
    studio.onMenu = { [weak self] in
      guard let self else { return }
      if self.item.isVisible != self.studio.showsMenuIcon { self.item.isVisible = self.studio.showsMenuIcon }
      self.item.button?.image = NSImage(
        systemSymbolName: self.studio.phase == .recording && !self.studio.cancelling
          ? "waveform.circle.fill" : "waveform",
        accessibilityDescription: "OpenSpeech")
      self.item.menu?.item(at: 2)?.isEnabled = !self.studio.library.entries.isEmpty
      if let undo = self.item.menu?.item(withTitle: "Undo Last Paste") {
        undo.isHidden = self.studio.remaining == 0
      }
    }
    studio.launch()
    item.isVisible = studio.showsMenuIcon
    presentHUD(true)
    NotificationCenter.default.addObserver(
      self, selector: #selector(reposition),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(reposition), name: NSWorkspace.activeSpaceDidChangeNotification,
      object: nil)
    if !UserDefaults.standard.bool(forKey: "hasOpenedStudio") || !studio.access || !studio.mic {
      openStudio()
      UserDefaults.standard.set(true, forKey: "hasOpenedStudio")
    }
    let args = CommandLine.arguments
    if args.contains("--setup") {
      studio.page = .settings
      openStudio()
      let requestKeyboard = {
        self.studio.refreshPermissions()
        if !self.studio.access {
          _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        } else if !self.studio.keysReady {
          self.studio.permissions("Keyboard")
        }
      }
      if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
        AVCaptureDevice.requestAccess(for: .audio) { _ in
          DispatchQueue.main.async { requestKeyboard() }
        }
      } else {
        requestKeyboard()
      }
    }
    if let i = args.firstIndex(of: "--check-window"), args.count > i + 1 {
      let directory = URL(fileURLWithPath: args[i + 1])
      Task {
        while studio.warming { try? await Task.sleep(nanoseconds: 100_000_000) }
        openStudio()
        try? await Task.sleep(nanoseconds: 350_000_000)
        if let view = window.contentView,
          let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        {
          view.cacheDisplay(in: view.bounds, to: bitmap)
          try? bitmap.representation(using: .png, properties: [:])?.write(
            to: directory.appendingPathComponent("window.png"))
        }
        studio.refreshPermissions()
        try? Verification.write(
          [
            "models_ready": studio.ready, "mic": studio.mic, "accessibility": studio.access,
            "global_shortcuts": studio.keysReady, "message": studio.message,
            "window_visible": window.isVisible,
          ], directory.appendingPathComponent("launch.json"))
      }
    }
  }
  @objc func reposition() { presentHUD(true) }
  func presentHUD(_ visible: Bool) {
    let size: NSSize
    if studio.phase == .idle, !studio.previewText.isEmpty {
      let lines = max(1, min(4, Int(ceil(Double(studio.previewText.count) / 43))))
      size = NSSize(width: 330, height: CGFloat(70 + lines * 17))
    } else if studio.phase == .idle, studio.receipt.isEmpty {
      size =
        studio.widgetHovered
        ? NSSize(width: 134, height: 40) : NSSize(width: 54, height: 20)
    } else if studio.phase == .idle && studio.receipt == "Pasted" {
      size = NSSize(width: 96, height: 40)
    } else if studio.cancelling {
      size = NSSize(width: 252, height: 42)
    } else if studio.asking {
      size = TransformBox.size(studio.ask)
    } else if studio.phase == .recording || studio.phase == .paused {
      size = NSSize(width: studio.recordingLocked ? 244 : 181, height: 42)
    } else {
      size = NSSize(width: studio.phase == .idle ? 240 : 178, height: 42)
    }
    let screen =
      NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
      ?? NSScreen.main
    if let frame = screen?.visibleFrame {
      hud.setFrame(
        NSRect(
          x: (frame.midX - size.width / 2).rounded(), y: frame.minY + 5, width: size.width,
          height: size.height), display: true)
    }
    let typing = studio.asking && !studio.cancelling
    if let panel = hud as? DockPanel, panel.takesTyping != typing {
      panel.takesTyping = typing
      // Ordering out hands the keyboard back to the app in front.
      if !typing { panel.orderOut(nil) }
      panel.orderFrontRegardless()
      if typing { panel.makeKey() }
      return
    }
    hud.orderFrontRegardless()
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
  @objc func openStudio() {
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  @objc func undoLastPaste() { studio.undo() }
  @objc func settings() {
    studio.page = .settings
    openStudio()
  }
  @objc func toggle() { studio.act(.toggle) }
  @objc func recall() { studio.act(.recall) }
  @objc func quit() { NSApp.terminate(nil) }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    openStudio()
    return true
  }
  func windowWillClose(_ notification: Notification) { studio.stopLearning() }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    Task {
      await studio.shutdown()
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }
}
@main struct OpenSpeechMain {
  @MainActor static func main() async {
    let args = Array(CommandLine.arguments.dropFirst())
    if args.first == "--verify-desktop" {
      do {
        try await DesktopCheck.run(args)
        exit(0)
      } catch {
        if args.count >= 4 {
          try? Verification.write(
            ["completed": false, "reason": error.localizedDescription],
            URL(fileURLWithPath: args[3]))
        }
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
      }
    }
    if args.first == "--compare-speech" {
      do {
        try await CohereComparison.run(args)
        exit(0)
      } catch {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
      }
    }
    if args.first == "--benchmark" || args.first == "--verify-workflow" {
      do {
        try await Verification.run(args)
        exit(0)
      } catch {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
      }
    }
    let app = NSApplication.shared
    let delegate = AppDelegate(studio: Studio())
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }
}

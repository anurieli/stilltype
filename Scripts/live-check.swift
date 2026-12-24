// Acoustic acceptance check for the running GUI. Requires the default toggle chord.
// The dedicated test editor must remain frontmost for every generated keystroke.
import AppKit
import AVFoundation
import Foundation

struct CheckError:LocalizedError {
    let reason:String
    var errorDescription:String? { reason }
}
func run() throws {
    let args = CommandLine.arguments
    guard args.count == 4 else { throw CheckError(reason:"Usage: live-check EDITOR_EXECUTABLE TEST_WAV REPORT") }
    guard CGPreflightPostEventAccess() else { throw CheckError(reason:"The test driver needs event posting access.") }
    guard NSRunningApplication.runningApplications(withBundleIdentifier:"local.stilltype.studio").count == 1 else { throw CheckError(reason:"Open one OpenSpeech window before running the check.") }
    let fm = FileManager.default
    let support = fm.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("OpenSpeech")
    let temp = support.appendingPathComponent("Temporary")
    func takes() -> [URL] { ((try? fm.contentsOfDirectory(at:temp,includingPropertiesForKeys:nil)) ?? []).filter { $0.pathExtension == "wav" } }
    guard takes().isEmpty else { throw CheckError(reason:"A recording is already in progress.") }
    let directory = fm.temporaryDirectory.appendingPathComponent("OpenSpeech-acoustic-"+UUID().uuidString)
    try fm.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
    defer { try? fm.removeItem(at:directory) }
    let url = URL(fileURLWithPath:args[1])
    var child: Process?
    var running: NSRunningApplication?
    let editorPID: pid_t
    if url.pathExtension == "app" {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.createsNewApplicationInstance = true
        config.arguments = [directory.path]
        var result: Result<NSRunningApplication,Error>?
        NSWorkspace.shared.openApplication(at:url,configuration:config) { app,error in
            if let app { result = .success(app) }
            else { result = .failure(error ?? CheckError(reason:"The editor did not open.")) }
        }
        let until = Date().addingTimeInterval(8)
        while result == nil && Date() < until { RunLoop.current.run(until:Date().addingTimeInterval(0.04)) }
        guard let result else { throw CheckError(reason:"The editor launch timed out.") }
        let application = try result.get()
        running = application
        editorPID = application.processIdentifier
    } else {
        let process = Process()
        process.executableURL = url
        process.arguments = [directory.path]
        try process.run()
        child = process
        editorPID = process.processIdentifier
    }
    defer {
        if let child,child.isRunning { child.terminate() }
        if let running,!running.isTerminated { running.terminate() }
    }
    var stage = "focus the test editor"
    let front = { NSWorkspace.shared.frontmostApplication?.processIdentifier == editorPID }
    let value = { (try? String(contentsOf:directory.appendingPathComponent("editor.txt"),encoding:.utf8)) ?? "" }
    func wait(_ seconds:Double,_ check:()->Bool) throws {
        let until = Date().addingTimeInterval(seconds)
        while !check() {
            if Date() > until { throw CheckError(reason:"Timed out during \(stage). The editor was \(front() ? "focused" : "out of focus").") }
            RunLoop.current.run(until:Date().addingTimeInterval(0.035))
        }
    }
    func post(_ code:CGKeyCode,_ type:CGEventType,_ flags:CGEventFlags) throws {
        guard front(), let e = CGEvent(keyboardEventSource:nil,virtualKey:code,keyDown:type != .keyUp) else { throw CheckError(reason:"The test editor lost focus during \(stage).") }
        e.flags = flags; e.type = type; e.post(tap:.cghidEventTap)
        RunLoop.current.run(until:Date().addingTimeInterval(0.04))
    }
    func hold() throws {
        try post(58,.flagsChanged,.maskAlternate); try post(55,.flagsChanged,[.maskAlternate,.maskCommand])
    }
    func release() throws {
        try post(55,.flagsChanged,.maskAlternate); try post(58,.flagsChanged,[])
    }
    try wait(5) { front() && value() == "Draft " }
    let target = AXUIElementCreateApplication(editorPID)
    stage = "read the native caret"
    try wait(4) {
        var focused:CFTypeRef?, selection:CFTypeRef?
        guard AXUIElementCopyAttributeValue(target,kAXFocusedUIElementAttribute as CFString,&focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return false }
        return AXUIElementCopyAttributeValue(focused as! AXUIElement,kAXSelectedTextRangeAttribute as CFString,&selection) == .success
    }
    Thread.sleep(forTimeInterval:0.25)
    let before = NSPasteboard.general.changeCount
    var started = false
    defer {
        if started && front() && !takes().isEmpty { try? post(53,.keyDown,[]); try? post(53,.keyUp,[]) }
    }
    stage = "start recording"
    try hold(); started = true
    try wait(4) { front() && !takes().isEmpty }
    Thread.sleep(forTimeInterval:0.28)
    let sound = Process()
    sound.executableURL = URL(fileURLWithPath:"/usr/bin/afplay"); sound.arguments = ["-v","0.35",args[2]]
    try sound.run(); sound.waitUntilExit()
    Thread.sleep(forTimeInterval:0.3)
    let finish = ProcessInfo.processInfo.systemUptime
    stage = "release the recording chord and insert"
    try release()
    try wait(12) { value() != "Draft " }
    started = false
    let observedFinish = ProcessInfo.processInfo.systemUptime - finish
    let actual = value()
    let words = actual.lowercased().components(separatedBy:CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    guard words == ["draft","hello","john"] else { throw CheckError(reason:"The acoustic recording did not match the known phrase.") }
    guard before == NSPasteboard.general.changeCount else { throw CheckError(reason:"Clipboard changed during the acoustic test.") }
    stage = "Paste Back in the second field"
    let insertion = String(actual.dropFirst("Draft ".count))
    try Data().write(to: directory.appendingPathComponent("switch-field"))
    try wait(4) { front() && fm.fileExists(atPath: directory.appendingPathComponent("second.ready").path) }
    try post(59, .flagsChanged, .maskControl)
    try post(55, .flagsChanged, [.maskControl, .maskCommand])
    try post(9, .keyDown, [.maskControl, .maskCommand])
    try post(9, .keyUp, [.maskControl, .maskCommand])
    try post(55, .flagsChanged, .maskControl)
    try post(59, .flagsChanged, [])
    try wait(4) {
        guard front(), value() == actual else { return false }
        let second = try? String(contentsOf: directory.appendingPathComponent("second.txt"), encoding: .utf8)
        return second == "Start " + insertion + " end"
    }
    let report:[String:Any] = ["completed":true,"route":"System speaker → physical default input → running OpenSpeech GUI → external NSTextView","input":AVCaptureDevice.default(for:.audio)?.localizedName ?? "System default","text_in_test_editor":actual,"seconds_from_finish_chord_to_observation":observedFinish,"paste_back_into_second_selection":true,"clipboard_preserved":true]
    try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:args[3]))
}
do { try run() } catch {
    if CommandLine.arguments.count == 4 {
        try? JSONSerialization.data(withJSONObject:["completed":false,"reason":error.localizedDescription],options:.prettyPrinted).write(to:URL(fileURLWithPath:CommandLine.arguments[3]))
    }
    FileHandle.standardError.write(Data((error.localizedDescription+"\n").utf8)); exit(1)
}

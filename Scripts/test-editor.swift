import AppKit
import WebKit

final class Editor:NSObject,NSApplicationDelegate,WKNavigationDelegate,WKScriptMessageHandler {
    let window = NSWindow(contentRect:NSRect(x:100,y:100,width:440,height:180),styleMask:[.titled,.closable],backing:.buffered,defer:false)
    let text = NSTextView(), second = NSTextView()
    var switched = false, refocused = false
    let directory = URL(fileURLWithPath:CommandLine.arguments[1])
    let isWeb = CommandLine.arguments.contains("--web")
    var web:WKWebView?, previous:String?, blurred = false
    func applicationDidFinishLaunching(_ note:Notification) {
        NSApp.setActivationPolicy(.regular)
        let main = NSMenu(), appItem = NSMenuItem(), editItem = NSMenuItem()
        main.addItem(appItem); main.setSubmenu(NSMenu(title:"Editor"),for:appItem)
        let edit = NSMenu(title:"Edit")
        edit.addItem(withTitle:"Paste",action:NSSelectorFromString("paste:"),keyEquivalent:"v")
        main.addItem(editItem); main.setSubmenu(edit,for:editItem); NSApp.mainMenu = main
        window.title = "OpenSpeech acceptance test"
        if isWeb {
            let configuration = WKWebViewConfiguration()
            configuration.userContentController.add(self,name:"field")
            let web = WKWebView(frame:window.contentView!.bounds,configuration:configuration)
            self.web = web; web.navigationDelegate = self; window.contentView = web
            web.loadHTMLString("""
              <meta charset="utf-8"><label for="field">Test editor</label><textarea id="field" style="display:block;width:96%;height:100px">Draft </textarea>
              <textarea id="second">Start replace-me end</textarea><script>const second=document.querySelector("#second");second.addEventListener("input",()=>window.webkit.messageHandlers.field.postMessage({second:second.value}));const field=document.querySelector('textarea');field.addEventListener('input',()=>window.webkit.messageHandlers.field.postMessage(field.value));</script>
              """,baseURL:nil)
        } else {
            let view = NSView(frame:window.contentView!.bounds)
            text.frame = NSRect(x:8,y:90,width:420,height:78)
            second.frame = NSRect(x:8,y:8,width:420,height:72)
            view.addSubview(text); view.addSubview(second); window.contentView = view
            second.isRichText = false; second.string = "Start replace-me end"
            text.isRichText = false; text.string = "Draft "
            text.setSelectedRange(NSRange(location:6,length:0)); window.makeFirstResponder(text)
        }
        window.center(); window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps:true)
        _ = Timer.scheduledTimer(withTimeInterval:0.04,repeats:true) { [weak self] _ in self?.tick() }
        tick()
    }
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) {
        window.makeFirstResponder(webView)
        webView.evaluateJavaScript("field.focus();field.setSelectionRange(6,6);field.value") { value,_ in if let s = value as? String { self.persist(s) } }
    }
    func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage) {
        if let s = message.body as? String { persist(s) }
        if let obj = message.body as? [String:String], let value = obj["second"] { saveSecond(value) }
    }
    func persist(_ value:String) {
        if previous == nil && NSWorkspace.shared.frontmostApplication?.processIdentifier != getpid() {
            pendingInitialValue = value
            return
        }
        pendingInitialValue = nil
        guard previous != value else { return }; previous = value
        try? value.write(to:directory.appendingPathComponent("editor.txt"),atomically:true,encoding:.utf8)
    }
    var pendingInitialValue:String?
    var lastSecond:String?
    func saveSecond(_ value:String) {
        guard lastSecond != value else { return }; lastSecond = value
        try? value.write(to:directory.appendingPathComponent("second.txt"),atomically:true,encoding:.utf8)
    }
    func tick() {
        if let pendingInitialValue { persist(pendingInitialValue) }
        if !switched && FileManager.default.fileExists(atPath:directory.appendingPathComponent("switch-field").path) {
            switched = true
            let ready = { try? Data().write(to:self.directory.appendingPathComponent("second.ready")) }
            if isWeb {
                web?.evaluateJavaScript("second.focus();second.setSelectionRange(6,16);second.value") { value,_ in
                    if let value = value as? String { self.saveSecond(value); _ = ready() }
                }
            } else {
                window.makeFirstResponder(second); second.setSelectedRange(NSRange(location:6,length:10))
                saveSecond(second.string); _ = ready()
            }
        }
        if !refocused && FileManager.default.fileExists(atPath:directory.appendingPathComponent("focus-first").path) {
            refocused = true
            let ready = { try? Data().write(to:self.directory.appendingPathComponent("first.ready")) }
            if isWeb {
                web?.evaluateJavaScript("field.focus();field.setSelectionRange(0,5);field.value") { value,_ in
                    if let value = value as? String { self.persist(value); _ = ready() }
                }
            } else {
                window.makeFirstResponder(text); text.setSelectedRange(NSRange(location:0,length:5))
                persist(text.string); _ = ready()
            }
        }
        if !blurred && FileManager.default.fileExists(atPath:directory.appendingPathComponent("blur").path) {
            let button = NSButton(title:"Empty destination",target:nil,action:nil)
            window.contentView = button; window.makeFirstResponder(button); blurred = true
            try? Data().write(to:directory.appendingPathComponent("blurred"))
        }
        if !isWeb { persist(text.string); saveSecond(second.string) }
    }
}
let app = NSApplication.shared, delegate = Editor()
app.delegate = delegate; app.run()


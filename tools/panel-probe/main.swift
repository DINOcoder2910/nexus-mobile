// Does this Mac's own folder window open at all? A plain app: how long NSOpenPanel takes to be made, and whether it shows as a sheet.
// `observer`: made inside a run loop observer, as a tao (Tauri) app does it; else from the main queue.
import AppKit
let how = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "queue", out = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "/dev/stdout"
let t0 = Date(); var made = false
func say(_ s: String) { let l = "\(how): \(s) (\(String(format: "%.1f", Date().timeIntervalSince(t0))) s)\n"; if let h = FileHandle(forWritingAtPath: out) { h.seekToEndOfFile(); h.write(l.data(using: .utf8)!) } }
let app = NSApplication.shared; app.setActivationPolicy(.regular)
let w = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 700, height: 500), styleMask: [.titled, .closable], backing: .buffered, defer: false)
func pick() {
  say("asking for the panel"); let p = NSOpenPanel(); made = true; say("panel made"); p.canChooseDirectories = true; p.canChooseFiles = false
  p.beginSheetModal(for: w) { r in say("answered \(r.rawValue)"); exit(0) }
  DispatchQueue.main.asyncAfter(deadline: .now() + 5) { say("sheet on the window: \(w.attachedSheet != nil), visible: \(p.isVisible)") }
  DispatchQueue.main.asyncAfter(deadline: .now() + 9) { exit(0) }
}
Thread.detachNewThread { sleep(100); say(made ? "made, never ended" : "STUCK: never made"); exit(3) }
DispatchQueue.main.async {
  w.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true); say("window up")
  if how == "observer" {
    var ready = false, done = false; DispatchQueue.main.asyncAfter(deadline: .now() + 3) { ready = true }
    let o = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 0) { _, _ in if ready && !done { done = true; pick() } }
    CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
  } else { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { pick() } }
}
app.run()

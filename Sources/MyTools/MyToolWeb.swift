import SwiftUI
import WebKit
import NexusCore

/// One of his own tools on screen (nexus desktop/src/mytools/frame.ts is the laptop's): the page Claude wrote, inside the laptop's two
/// sandboxed frames, inside Resources/MyTools/host.html (tools/mytools/build.mjs). It can reach nothing: the frames' own rules allow no
/// network, a content rule blocks every request, every navigation is cancelled, nothing is stored, and the page is loaded as text, so it
/// has no file access. It talks to the app through the host page only, and `pressed` says whether he really just pressed something:
/// press.js sees that from a script world of its own, which the page can neither see nor speak for.
@MainActor
final class MyToolWeb: NSObject, WKNavigationDelegate {
    struct Page {
        var name: String
        var page: String
        var kept: JSONValue
        var today: String
    }

    let web: WKWebView
    var onMessage: ((MyToolMessage) -> Void)?
    /// WebKit ended the page's process (the app was in the background): it starts again from here
    var onLost: (() -> Void)?
    var dark = false { didSet { if dark != oldValue { say([("type", .string("look")), ("data", .object([("theme", theme)]))]) } } }
    private var theme: JSONValue { .string(dark ? "dark" : "light") }
    private var gate = PressGate()
    private var ready = false
    private var waiting: Page?

    private static let store = WKWebsiteDataStore.nonPersistent()
    private static let pressWorld = WKContentWorld.world(name: "nexus-press")
    private static func resource(_ name: String, _ ext: String) -> String {
        guard let u = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "MyTools") else { return "" }
        return (try? String(contentsOf: u, encoding: .utf8)) ?? ""
    }
    private static let hostPage = resource("host", "html")
    private static let pressScript = resource("press", "js")

    override init() {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = Self.store
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = false
        cfg.dataDetectorTypes = []
        cfg.userContentController.addUserScript(WKUserScript(source: Self.pressScript, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: Self.pressWorld))
        web = WKWebView(frame: .zero, configuration: cfg)
        super.init()
        let ear = MyToolEar(self)
        cfg.userContentController.add(ear, name: "nexusMyTool")
        cfg.userContentController.add(ear, contentWorld: Self.pressWorld, name: "nexusPress")
        web.navigationDelegate = self
        web.isOpaque = false
        web.backgroundColor = Kit.ui.page
        web.scrollView.backgroundColor = Kit.ui.page
        web.scrollView.isScrollEnabled = false // (the tool's own frame scrolls)
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsLinkPreview = false
        web.accessibilityIdentifier = "mytool-web"
        load()
    }

    private func load() {
        ready = false
        // without the rule the page doesn't load at all
        ToolPage.withRules { [weak self] list in
            guard let self, let list else { return }
            let ucc = self.web.configuration.userContentController
            ucc.removeAllContentRuleLists()
            ucc.add(list)
            self.web.loadHTMLString(Self.hostPage, baseURL: nil)
        }
    }

    /// He pressed something in the tool a moment ago.
    var pressed: Bool { gate.open() }

    func open(_ p: Page) {
        guard ready else { waiting = p; return }
        let t = JSONValue.object([("name", .string(p.name)), ("page", .string(p.page)), ("kept", p.kept), ("today", .string(p.today)),
                                  ("now", .string(Self.now())), ("theme", theme)])
        web.evaluateJavaScript("host.open(\(t.text))", completionHandler: nil)
    }

    /// His data changed, or what the tool keeps did: it draws again.
    func changed(today: String, kept: JSONValue? = nil) {
        var m: [(String, JSONValue)] = [("type", .string("changed")), ("today", .string(today)), ("now", .string(Self.now()))]
        if let kept { m.append(("kept", kept)) }
        if waiting != nil {
            waiting?.today = today
            if let kept { waiting?.kept = kept }
        }
        say(m)
    }

    func answer(_ n: Int, _ r: Result<JSONValue, Error>) {
        var m: [(String, JSONValue)] = [("type", .string("answer")), ("n", .number(Double(n)))]
        switch r {
        case .success(let v): m.append(("value", v))
        case .failure(let e): m.append(("error", .string(MyTools.words(e))))
        }
        say(m)
    }

    private func say(_ m: [(String, JSONValue)]) {
        guard ready else { return }
        web.evaluateJavaScript("host.say(\(JSONValue.object(m).text))", completionHandler: nil)
    }

    static func now() -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    fileprivate func hear(_ m: WKScriptMessage) {
        if m.name == "nexusPress" { gate.press(); return }
        // only the host page speaks for a tool: a frame inside it can find this door too, and is not answered
        guard m.frameInfo.isMainFrame, let text = m.body as? String, let msg = MyToolMessage(text) else { return }
        onMessage?(msg)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !ready else { return }
        ready = true
        if let p = waiting { waiting = nil; open(p) }
    }

    // the host page (loaded as text, so about:blank) and the two frames in it, and nothing else
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        let to = action.request.url?.absoluteString ?? ""
        decisionHandler(to == "about:blank" || to == "about:srcdoc" ? .allow : .cancel)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        load()
        onLost?()
    }
}

/// (the web view's controller keeps its handlers: this one doesn't keep the tool)
private final class MyToolEar: NSObject, WKScriptMessageHandler {
    weak var tool: MyToolWeb?
    init(_ t: MyToolWeb) { tool = t }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { tool?.hear(m) }
}

struct MyToolWebBox: UIViewRepresentable {
    let tool: MyToolWeb
    func makeUIView(context: Context) -> WKWebView { tool.web }
    func updateUIView(_ web: WKWebView, context: Context) { tool.dark = context.environment.colorScheme == .dark }
}

/// A tool drawn once out of sight on his real data, before he sees it: what stopped it, or nil when it drew.
@MainActor
enum MyToolTry {
    static func run(name: String, page: String, id: String, store: NexusStore, seconds: Double = 12) async -> String? {
        let tool = MyToolWeb()
        let w = tool.web
        w.isUserInteractionEnabled = false
        w.accessibilityElementsHidden = true
        // a web view only runs inside a window: behind everything, the window's size (as WebRender's)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let win = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first {
            w.frame = win.bounds
            win.insertSubview(w, at: 0)
        }
        // (the tool is held to the end by this: its web view only knows it weakly)
        defer { w.removeFromSuperview(); tool.onMessage = nil }
        let folder = store.folder
        let (results, end) = AsyncStream<String?>.makeStream()
        tool.onMessage = { [weak tool] m in
            switch m {
            case .get(let n, let what, let with):
                Task { @MainActor in tool?.answer(n, await MyTools.read(id, what, with, folder: folder)) }
            case .change(let n, _): tool?.answer(n, .failure(SharedBackend.Failure(description: "not while it is being tried")))
            case .drew: end.yield(nil)
            case .fail(let e, _): end.yield(e.isEmpty ? "it stopped" : e)
            default: break
            }
        }
        tool.open(.init(name: name, page: page, kept: .object([]), today: store.today))
        let clock = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            end.yield("it never finished drawing")
        }
        defer { clock.cancel(); end.finish() }
        for await r in results { return r }
        return nil
    }
}

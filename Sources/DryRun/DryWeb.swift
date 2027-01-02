import NexusCore
import SwiftUI
import WebKit

/// The drawing: Resources/Tools/dryrun.html (tools/dryrun/build.mjs), the laptop's own with its engine, on the app's ground. Let go when the page closes.
struct DryWeb: UIViewRepresentable {
    let model: DryModel
    let dark: Bool

    func makeCoordinator() -> DryBridge { DryBridge(model: model) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        cfg.setURLSchemeHandler(context.coordinator, forURLScheme: DryBridge.scheme)
        cfg.userContentController.add(WeakDryMessages(context.coordinator), name: "nexusDry")
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        // the page moves and zooms the drawing itself
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.accessibilityIdentifier = "dry-drawing"
        web.isInspectable = true
        web.navigationDelegate = context.coordinator
        model.web = web
        model.dark = dark
        if let url = URL(string: "\(DryBridge.scheme)://localhost/dryrun.html?theme=\(dark ? "dark" : "light")") { web.load(URLRequest(url: url)) }
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) { model.theme(dark: dark) }

    static func dismantleUIView(_ web: WKWebView, coordinator: DryBridge) {
        coordinator.end()
        web.configuration.userContentController.removeScriptMessageHandler(forName: "nexusDry")
        web.stopLoading()
        web.loadHTMLString("", baseURL: nil)
    }
}

@MainActor final class DryBridge: NSObject, WKScriptMessageHandler, WKURLSchemeHandler, WKNavigationDelegate {
    static let scheme = "nexus-dry"
    private weak var model: DryModel?
    private let words: AsyncStream<String>.Continuation
    private var reading: Task<Void, Never>?

    init(model: DryModel) {
        self.model = model
        let (stream, words) = AsyncStream<String>.makeStream()
        self.words = words
        super.init()
        // read away from the screen, in the order they came: a run's answer is some 100 KB
        reading = Task.detached(priority: .userInitiated) { [weak self] in
            for await text in stream {
                guard let m = DryRun.said(text) else { continue }
                await self?.pass(m)
            }
        }
    }

    private func pass(_ m: DryRun.Said) { model?.heard(m) }

    func end() {
        words.finish()
        reading?.cancel()
        model = nil
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let text = message.body as? String else { return }
        words.yield(text)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { model?.lost() }

    /// the page itself and nothing else: a sketch or a name in it can lead nowhere
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        let to = action.request.url?.scheme
        decisionHandler(to == Self.scheme || to == "about" ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        let data = task.request.url?.path == "/dryrun.html" ? Bundle.main.url(forResource: "dryrun", withExtension: "html", subdirectory: "Tools").flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) } : nil
        guard let url = task.request.url, let data else { task.didFailWithError(URLError(.fileDoesNotExist)); return }
        let head = ["Content-Type": "text/html; charset=utf-8", "Content-Length": String(data.count)]
        if let r = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: head) { task.didReceive(r) }
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

/// the web view keeps its handler; this one doesn't keep the page
private final class WeakDryMessages: NSObject, WKScriptMessageHandler {
    weak var target: DryBridge?
    init(_ t: DryBridge) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { target?.userContentController(c, didReceive: m) }
}

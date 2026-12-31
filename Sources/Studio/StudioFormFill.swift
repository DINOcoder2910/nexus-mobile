import NexusCore
import SwiftUI
import UIKit
import WebKit

/// "Fill it in": the laptop's own page (Resources/Tools/form-fill.html, nexus desktop/src/studio/form/ipad/fill.ts) over the whole screen,
/// handed from person to person. The page can reach nothing but this app; each finished answer comes here and goes into answers.json.
struct StudioFormFill: View {
    let model: StudioFormModel
    @Environment(\.dismiss) private var dismiss
    @State private var sheet: StudioFormSheet?
    @State private var asking = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(count).font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted).lineLimit(2)
                    .accessibilityIdentifier("form-fill-count")
                Spacer(minLength: 8)
                Button("Done") { leave() }.buttonStyle(.kit).accessibilityIdentifier("form-fill-done")
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Kit.page)
            ZStack {
                if let sheet {
                    StudioFormWeb(web: sheet.web).ignoresSafeArea(.container, edges: .bottom)
                    if let words = sheet.failed { failure(words, sheet) }
                }
                if sheet?.opened != true && sheet?.failed == nil { LoadingNote(what: "Opening the form", page: true).background(Kit.page) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Kit.page)
        .task {
            guard sheet == nil else { return }
            let s = StudioFormSheet(model)
            s.leave = { leave() }
            sheet = s
            s.begin()
        }
        .onDisappear { sheet?.close() }
        .alert("Leave this one unfinished?", isPresented: $asking) {
            Button("Go on with it", role: .cancel) {}
            Button("Leave", role: .destructive) { dismiss() }
        } message: {
            Text("What was filled in so far isn’t kept.")
        }
    }

    private var count: String {
        let n: Int = model.page?.count ?? 0
        if n == 0 { return "Every answer is kept in Nexus" }
        return n == 1 ? "1 answer so far" : "\(n) answers so far"
    }

    private func leave() {
        guard let sheet else { dismiss(); return }
        Task { if await sheet.begun() { asking = true } else { dismiss() } }
    }

    private func failure(_ words: String, _ s: StudioFormSheet) -> some View {
        VStack(spacing: 12) {
            EmptyNote(title: "The form stopped", detail: words, icon: "exclamationmark.triangle")
            Button("Open it again") { s.begin() }.buttonStyle(.kitPrimary).accessibilityIdentifier("form-fill-again")
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Kit.page)
    }
}

/// The page and what it asks for: the form (`start`), an answer kept (`keep`), and the way out (`leave`).
@MainActor
@Observable
final class StudioFormSheet: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
    private(set) var opened = false
    private(set) var failed: String?
    @ObservationIgnored let web: WKWebView
    @ObservationIgnored var leave: () -> Void = {}
    @ObservationIgnored private let model: StudioFormModel
    @ObservationIgnored private var closed = false
    /// the page's own loading is let through once; anywhere else is refused
    @ObservationIgnored private var loading = false

    /// An address that leads nowhere: the page needs one that counts as safe, and never asks it for anything.
    private static let base = "https://form.nexus.invalid/"

    init(_ model: StudioFormModel) {
        self.model = model
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = false
        cfg.dataDetectorTypes = []
        web = WKWebView(frame: .zero, configuration: cfg)
        super.init()
        cfg.userContentController.addScriptMessageHandler(WeakFormMessages(self), contentWorld: .page, name: "form")
        web.navigationDelegate = self
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        // the form scrolls inside its own frame
        web.scrollView.isScrollEnabled = false
        web.scrollView.bounces = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsLinkPreview = false
        web.allowsBackForwardNavigationGestures = false
        web.accessibilityIdentifier = "form-web"
    }

    func begin() {
        opened = false
        failed = nil
        guard let url = Bundle.main.url(forResource: "form-fill", withExtension: "html", subdirectory: "Tools"), let html = try? String(contentsOf: url, encoding: .utf8) else {
            failed = "Its page is missing from this version of Nexus."
            return
        }
        loading = true
        web.loadHTMLString(html, baseURL: URL(string: StudioFormSheet.base))
    }

    func close() {
        closed = true
        web.stopLoading()
        web.configuration.userContentController.removeAllScriptMessageHandlers()
    }

    /// Somebody has filled something in that isn't kept. A page that is gone has nothing to lose.
    func begun() async -> Bool {
        guard opened, failed == nil else { return false }
        return await withCheckedContinuation { (told: CheckedContinuation<Bool, Never>) in
            web.evaluateJavaScript("!!(window.__formApp && window.__formApp.begun())") { (said: Any?, _: Error?) in told.resume(returning: said as? Bool ?? false) }
        }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        // the page itself, never the form's own frame in it
        guard !closed, message.frameInfo.isMainFrame, let d = message.body as? [String: Any], let what = d["do"] as? String else { replyHandler(nil, "closed"); return }
        switch what {
        case "start":
            Task {
                guard let s = await model.sheet() else { replyHandler(nil, "This form can’t be read here."); return }
                let given: [String: Any] = ["form": s.form, "files": s.files]
                replyHandler(given, nil)
            }
        case "open":
            opened = true
            replyHandler(true, nil)
        case "failed":
            failed = d["why"] as? String ?? "It couldn’t open."
            replyHandler(true, nil)
        case "keep":
            do {
                try model.keep(d["answer"] as? String ?? "")
                replyHandler(true, nil)
            } catch {
                replyHandler(nil, error.localizedDescription)
            }
        case "leave":
            replyHandler(true, nil)
            leave()
        default:
            replyHandler(nil, "This Nexus doesn’t know \(what).")
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        let to: String = action.request.url?.absoluteString ?? ""
        if let frame = action.targetFrame, !frame.isMainFrame {
            decisionHandler(to.hasPrefix("about:") ? .allow : .cancel)
            return
        }
        let own: Bool = loading && to == StudioFormSheet.base
        if own { loading = false }
        decisionHandler(own ? .allow : .cancel)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard !closed else { return }
        failed = "What this person filled in so far wasn’t kept. The answers before it are."
    }
}

/// WKUserContentController keeps its handlers alive; this keeps the page's free to go.
@MainActor
private final class WeakFormMessages: NSObject, WKScriptMessageHandlerWithReply {
    weak var page: StudioFormSheet?
    init(_ page: StudioFormSheet) { self.page = page }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        guard let page else { replyHandler(nil, "closed"); return }
        page.userContentController(controller, didReceive: message, replyHandler: replyHandler)
    }
}

private struct StudioFormWeb: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

import NexusCore
import SwiftUI
import WebKit

/// Calls on the iPad and iPhone: the laptop's call engine and panels (its messages/callapp.tsx, built into Resources/Tools/calls.html
/// by tools/calls/copy.sh) in one web view laid over the whole app while Messages is set up. The page asks for the laptop's command
/// names (`nexus` handler, answered by MessagesService.command) and says where its panels are (`nexusLayout`): touches anywhere
/// else go through to the app. WebRTC, the camera and the microphone are WebKit's own; the page loads with an https base so it
/// counts as a secure page (getUserMedia needs one).
@MainActor
@Observable
final class CallState {
    static let shared = CallState()
    /// a ring card or a call panel is showing
    var active = false
}

@MainActor
final class CallWeb: NSObject, WKScriptMessageHandler, WKUIDelegate {
    static let shared = CallWeb()
    let web: PassThroughWeb

    /// The page is the laptop's, whose ring card stands 12 points from the top: on an iPhone that is behind the Dynamic Island,
    /// where her name can't be read and Decline takes no tap. The card and the call panels stand under the status bar.
    private static let belowTheStatusBar = """
    (() => { const s = document.createElement('style'); s.textContent = `
    html .callring, html .callp.big { top: max(12px, calc(env(safe-area-inset-top) + 4px)); }
    html .callp:not(.big), html .csettings { top: max(56px, calc(env(safe-area-inset-top) + 48px)); }`; document.head.append(s); })();
    """

    override init() {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.userContentController.addUserScript(WKUserScript(source: Self.belowTheStatusBar, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        web = PassThroughWeb(frame: .zero, configuration: cfg)
        super.init()
        let weak = WeakCallMessages(self)
        cfg.userContentController.add(weak, name: "nexus")
        cfg.userContentController.add(weak, name: "nexusLayout")
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.isScrollEnabled = false
        web.uiDelegate = self
        web.accessibilityIdentifier = "call-web"
        // clear and over everything: with no card or panel up, VoiceOver (and the UI tests) must find what is under it
        web.accessibilityElementsHidden = true
        if let url = Bundle.main.url(forResource: "calls", withExtension: "html", subdirectory: "Tools"), let html = try? String(contentsOf: url, encoding: .utf8) {
            web.loadHTMLString(html, baseURL: URL(string: "https://calls.nexus.invalid/"))
        }
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "nexusLayout" {
            var rects: [CGRect] = []
            for r in message.body as? [[Double]] ?? [] where r.count == 4 { rects.append(CGRect(x: r[0], y: r[1], width: r[2], height: r[3])) }
            web.rects = rects
            CallState.shared.active = !rects.isEmpty
            return
        }
        guard let d = message.body as? [String: Any], let id = d["id"] as? Int, let cmd = d["cmd"] as? String else { return }
        var args: JSONValue = .object([])
        if let a = d["args"], let data = try? JSONSerialization.data(withJSONObject: a), let v = try? JSONValue.parse(String(decoding: data, as: UTF8.self)) { args = v }
        Task { @MainActor in
            do {
                let r = try await MessagesService.shared.command(cmd, args)
                self.reply(id, r.text, nil)
            } catch {
                self.reply(id, "null", (error as? MessagesService.Failure)?.words ?? error.localizedDescription)
            }
        }
    }

    private func reply(_ id: Int, _ json: String, _ err: String?) {
        let e = err.map { JSONValue.string($0).text } ?? "undefined"
        web.evaluateJavaScript("window.__nexusReply && __nexusReply(\(id), \(json), \(e))", completionHandler: nil)
    }

    /// A study group's room (the laptop's Open a study room): the group's video call, joined when one is going on, else started.
    func studyRoom(_ conv: String, title: String) {
        let c = JSONValue.string(conv).text, t = JSONValue.string(title).text
        let going = MessagesService.shared.callGoing(conv).map { JSONValue.string($0.call).text }
        let ask = going.map { "join(\(c), \(t), \($0), true)" } ?? "start(\(c), \(t), true)"
        web.evaluateJavaScript("window.__nexusGroup && void __nexusGroup.\(ask)", completionHandler: nil)
    }

    /// the camera and microphone for a call: iOS asks the person once (NSCameraUsageDescription, NSMicrophoneUsageDescription)
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.grant)
    }
}

/// A web view that only takes touches on the call's panels.
final class PassThroughWeb: WKWebView {
    var rects: [CGRect] = [] { didSet { accessibilityElementsHidden = rects.isEmpty } }
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        for r in rects where r.contains(point) { return super.hitTest(point, with: event) }
        return nil
    }
}

private final class WeakCallMessages: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { target?.userContentController(c, didReceive: m) }
}

/// The calls page over the window (WindowRoot's overlay): it takes touches only while something shows.
struct CallOverlay: UIViewRepresentable {
    func makeUIView(context: Context) -> PassThroughWeb { CallWeb.shared.web }
    func updateUIView(_ v: PassThroughWeb, context: Context) {}
}

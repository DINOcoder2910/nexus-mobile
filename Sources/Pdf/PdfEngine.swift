import UIKit
import WebKit

/// The laptop's own Nexus PDF editing code on the iPad (round 3: Edit's words and pictures, the Pages tools, Make a PDF): nexus
/// desktop/src/pdf/edit/ built by tools/pdfedit/build.mjs into Resources/PdfEdit/pdfedit.html, run in one hidden web view, so a PDF
/// changed here is changed exactly as the laptop changes it. PDFs, pictures and Office files go in and out as base64.
/// Jobs run one at a time; the view loads on the first one.
@MainActor
final class PdfEngine: NSObject, WKNavigationDelegate {
    static let shared = PdfEngine()

    struct Failure: LocalizedError, Sendable {
        let message: String
        var errorDescription: String? { message }
    }

    private var web: WKWebView?
    private var loaded = false
    private var waiting: [CheckedContinuation<WKWebView?, Never>] = []
    private var tail: Task<Void, Never>?

    /// `window.nx[fn](...args)`'s answer (an object); its error's words when it throws
    func call(_ fn: String, _ args: [Any], within seconds: Double = 60) async throws -> [String: Any] {
        let before = tail
        let box = Args(args)
        // the answer travels as JSON text (Sendable) and is read here; a job that doesn't answer in time fails (and the page
        // starts again for the next one) rather than leaving the iPad waiting
        let task = Task { @MainActor () -> Result<String, Failure> in
            await before?.value
            return await withCheckedContinuation { (c: CheckedContinuation<Result<String, Failure>, Never>) in
                let once = Once()
                Task { @MainActor in
                    let r = await self.run(fn, box)
                    if once.first() { c.resume(returning: r) }
                }
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(seconds))
                    if once.first() {
                        // which step it stuck at, in its words
                        let stuck = self.loaded ? "didn't answer" : self.web == nil ? "didn't start" : "didn't load"
                        self.gone()
                        c.resume(returning: .failure(Failure(message: "Nexus PDF's editor \(stuck).")))
                    }
                }
            }
        }
        tail = Task { _ = await task.value }
        let json = try await task.value.get()
        guard let d = json.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d) else { return [:] }
        if let dict = o as? [String: Any] { return dict }
        // an answer that is a list comes back under "list"
        if let list = o as? [Any] { return ["list": list] }
        return [:]
    }

    private func run(_ fn: String, _ box: Args) async -> Result<String, Failure> {
        guard let w = await view() else { return .failure(Failure(message: "Nexus PDF's editor didn't start.")) }
        do {
            let r = try await w.callAsyncJavaScript("const r = await window.nx[fn](...args); return JSON.stringify(r ?? {})",
                                                    arguments: ["fn": fn, "args": box.args], in: nil, contentWorld: .page)
            return .success(r as? String ?? "{}")
        } catch {
            return .failure(Failure(message: Self.words(error)))
        }
    }

    /// true only the first time it is asked (the answer or the time limit, whichever comes first)
    private final class Once: @unchecked Sendable {
        private var done = false
        func first() -> Bool {
            if done { return false }
            done = true
            return true
        }
    }

    /// the arguments, carried into the job (they are only read on the main actor)
    private final class Args: @unchecked Sendable {
        let args: [Any]
        init(_ a: [Any]) { args = a }
    }

    /// the PDF the job answered with
    func pdf(_ fn: String, _ args: [Any]) async throws -> Data {
        let r = try await call(fn, args)
        guard let s = r["pdf"] as? String, let d = Data(base64Encoded: s) else { throw Failure(message: "Nexus couldn't make that change.") }
        return d
    }

    /// a JavaScript error's own message (WebKit wraps it)
    private static func words(_ e: Error) -> String {
        let ns = e as NSError
        if let m = ns.userInfo["WKJavaScriptExceptionMessage"] as? String { return m.replacingOccurrences(of: "Error: ", with: "") }
        return ns.localizedDescription
    }

    private func view() async -> WKWebView? {
        if let web, loaded { return web }
        if web == nil {
            guard let url = Bundle.main.url(forResource: "pdfedit", withExtension: "html", subdirectory: "PdfEdit") else { return nil }
            let w = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 400), configuration: WKWebViewConfiguration())
            // tiny and under everything, but not hidden: iOS suspends a hidden web view's page, and its jobs never answer
            w.frame = CGRect(x: 0, y: 0, width: 2, height: 2)
            w.alpha = 0.02
            w.isUserInteractionEnabled = false
            w.accessibilityElementsHidden = true
            w.navigationDelegate = self
            web = w
            // kept in the window so WebKit doesn't put its work to sleep
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            if let win = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first { win.insertSubview(w, at: 0) }
            w.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return await withCheckedContinuation { waiting.append($0) }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated {
            loaded = true
            let all = waiting
            waiting = []
            for c in all { c.resume(returning: webView) }
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { gone() }
    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { gone() }
    nonisolated func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { gone() }

    /// the page is gone (a load failed, or WebKit ended it): the next job starts it again
    private nonisolated func gone() {
        MainActor.assumeIsolated {
            web?.removeFromSuperview()
            web = nil
            loaded = false
            let all = waiting
            waiting = []
            for c in all { c.resume(returning: nil) }
        }
    }
}

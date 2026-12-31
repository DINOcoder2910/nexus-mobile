import UIKit
import WebKit
import NexusCore

/// One look inside a OneNote notebook, or one import of it: the laptop's importer (nexus renderer/src/onenote, built by tools/onenote
/// into Resources/Tools/onenote.html) in a web view of its own, whose process does the work, so no screen waits on a big notebook.
/// The page reads and writes only through `said` below: the shared backend's onenote* commands, off the main thread. A job has its
/// own page, so stopping it ends the work for good and leaves nothing behind for the next.
@MainActor
final class OneNoteJob: NSObject, WKNavigationDelegate {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private let folder: URL
    private var web: WKWebView?
    private var start = ""
    private var answer: CheckedContinuation<String, Error>?
    private var onProgress: ((JSONValue) -> Void)?
    /// the last thing the backend was asked, still going when the job is stopped
    private var asked: Task<Result<String, Failure>, Never>?
    private(set) var ended = false
    /// the notebook's folder, once the import made it
    private(set) var made: String?

    init(folder: URL) { self.folder = folder }

    /// Runs the page's `start(job)` to its end and gives what it says.
    func run(_ job: JSONValue, progress: @escaping (JSONValue) -> Void) async throws -> JSONValue {
        guard let url = Bundle.main.url(forResource: "onenote", withExtension: "html", subdirectory: "Tools") else {
            throw Failure(message: "The importer isn't in this copy of Nexus")
        }
        start = job.text
        onProgress = progress
        let text: String = try await withCheckedThrowingContinuation { c in
            answer = c
            open(url)
        }
        return try JSONValue.parse(text)
    }

    /// Ends it now: nothing more is read or written.
    func stop() { end(.failure(Failure(message: "You stopped it"))) }

    /// Waits for the write that was going when it ended.
    func settled() async { _ = await asked?.value }

    private func open(_ url: URL) {
        let conf = WKWebViewConfiguration()
        conf.websiteDataStore = .nonPersistent()
        conf.userContentController.addScriptMessageHandler(OneNoteMessages(self), contentWorld: .page, name: "nexus")
        // tiny and under everything, but not hidden: iOS suspends a hidden web view's page (as PdfEngine)
        let w = WKWebView(frame: CGRect(x: 0, y: 0, width: 2, height: 2), configuration: conf)
        w.alpha = 0.02
        w.isUserInteractionEnabled = false
        w.accessibilityElementsHidden = true
        w.navigationDelegate = self
        web = w
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let win = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first { win.insertSubview(w, at: 0) }
        w.loadFileURL(url, allowingReadAccessTo: url)
    }

    private func end(_ r: Result<String, Error>) {
        guard !ended else { return }
        ended = true
        web?.navigationDelegate = nil
        web?.stopLoading()
        web?.configuration.userContentController.removeAllScriptMessageHandlers()
        web?.removeFromSuperview()
        web = nil
        onProgress = nil
        let a = answer
        answer = nil
        a?.resume(with: r)
    }

    /// What the page says (tools/onenote/page.js): `io` is answered with the backend's answer as JSON text; the rest is about the job.
    fileprivate func said(_ text: String) async -> (String?, String?) {
        guard !ended else { return (nil, "stopped") }
        // (page.js puts `what` first; a batch of writes is megabytes, so it is only read away from the screen's thread)
        guard text.hasPrefix(#"{"what":"io""#) else {
            guard let m = try? JSONValue.parse(text) else { return (nil, "Nexus didn't understand the page") }
            switch m["what"]?.string {
            case "progress": if let p = m["data"] { onProgress?(p) }
            case "done": end(.success((m["data"] ?? .null).text))
            default: end(.failure(Failure(message: Self.plain(m["data"]?.string ?? "it didn't say why"))))
            }
            return ("null", nil)
        }
        let folder = folder
        let t = Task.detached(priority: .userInitiated) { () -> Result<String, Failure> in
            do {
                let m = try JSONValue.parse(text)
                guard let cmd = m["cmd"]?.string, OneNoteWords.allowed.contains(cmd) else { return .failure(Failure(message: "The importer may not do that")) }
                return .success(try SharedBackend.shared.call(cmd, m["args"]?.object ?? [], folder: folder).text)
            } catch { return .failure(Failure(message: error.localizedDescription)) }
        }
        asked = t
        let r = await t.value
        if made == nil, text.hasPrefix(#"{"what":"io","cmd":"onenoteMkdir""#), case .success = r {
            made = (try? JSONValue.parse(text))?["args"]?["path"]?.string
        }
        await TestHooks.oneNotePause()
        switch r {
        case .success(let s): return (s, nil)
        case .failure(let f): return (nil, f.message)
        }
    }

    /// without a last full stop: the screen's sentence goes on after it
    private static func plain(_ s: String) -> String { s.hasSuffix(".") ? String(s.dropLast()) : s }

    // MARK: the page

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated {
            // (the job as text: the page reads it itself)
            webView.callAsyncJavaScript("return window.nxOneNote.start(JSON.parse(job))", arguments: ["job": start], in: nil, in: .page) { [weak self] r in
                if case .failure(let e) = r { self?.end(.failure(Failure(message: Self.plain(e.localizedDescription)))) }
            }
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { gone("The importer didn't open") }
    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { gone("The importer didn't open") }
    /// iOS ended the page's process: most often a notebook too big for the memory it gives one
    nonisolated func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { gone(nil) }

    private nonisolated func gone(_ why: String?) {
        MainActor.assumeIsolated { end(.failure(Failure(message: why ?? "the \(Device.name) ended it, most likely because it ran out of memory"))) }
    }
}

/// WKUserContentController keeps its handlers alive; this keeps the job free to go.
@MainActor
private final class OneNoteMessages: NSObject, WKScriptMessageHandlerWithReply {
    private weak var job: OneNoteJob?
    init(_ job: OneNoteJob) { self.job = job }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        guard let job, let text = message.body as? String else { replyHandler(nil, "stopped"); return }
        // (these start in the order they came, and what isn't asked of the backend is taken in without a wait)
        Task { @MainActor in
            let (answer, error) = await job.said(text)
            replyHandler(answer, error)
        }
    }
}

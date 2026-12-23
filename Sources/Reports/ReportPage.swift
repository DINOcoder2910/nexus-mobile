import NexusCore
import QuickLook
import SwiftUI
import UIKit
import WebKit

/// One live report: the laptop's own page (nexus `desktop/src/reports/pad/main.tsx`, built into Resources/Tools/reports.html by
/// tools/reports/copy.sh) in a web view: its dashboard, arranged by touch, every month's report as a page, slides or a tall clip, its
/// numbers, and Claude's pieces. Its commands (`nexus` handler: readText, dir, writeText, claudeOnce, …) are answered by the shared Rust
/// backend on this data folder, so it is the same report as on the laptop; what only the app can do it asks for (`nexusReports`):
/// choose sheets, share a saved copy, open a file, go back to the list. The page loads from a `nexus-reports:` address and fetches
/// nothing.
struct ReportPage: View {
    let ask: ReportAsk
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var name = ""
    /// which report the page is on: a new one gets its id once the sheet is read
    @State private var at = ""
    @State private var preview: URL?

    var body: some View {
        ReportWebView(ask: ask, store: store, dark: scheme == .dark) { m in handle(m) }
            .ignoresSafeArea(.container, edges: .bottom)
            .navigationTitle(name.isEmpty ? ask.name : name)
            .navigationBarTitleDisplayMode(.inline)
            .quickLookPreview($preview)
            // which report is on the page, for the UI check: a web page's own ids aren't in the app's tree
            .overlay(alignment: .topLeading) {
                if !at.isEmpty { Text("report \(at)").accessibilityIdentifier("report-at").font(.system(size: 2)).opacity(0.02).allowsHitTesting(false) }
            }
    }

    private func handle(_ m: [String: Any]) {
        if let id = m["at"] as? String {
            at = id
            if let t = m["title"] as? String, !t.isEmpty { name = t }
        } else if let path = m["share"] as? String {
            if let u = file(path) { PdfShare.present(u) }
        } else if let path = m["open"] as? String {
            if let u = file(path) { preview = u }
        } else if m["list"] != nil {
            if let id = m["away"] as? String {
                let folder = store.folder
                var toast = NexusStore.Toast(message: "Put away \(m["name"] as? String ?? "the report")")
                toast.action = .init(label: "Undo", testId: "report-away-undo") {
                    Task { @MainActor in
                        do {
                            try await Task.detached { try ReportLine.putBack(id, folder) }.value
                            store.didWrite(touched: [ReportLine.path(id)])
                            store.reload()
                        } catch { store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription }
                    }
                }
                store.toast = toast
            }
            dismiss()
        }
    }

    /// a file of the data folder, never one outside it
    private func file(_ path: String) -> URL? {
        let u = store.folder.appendingPathComponent(path).standardizedFileURL
        guard u.path.hasPrefix(store.folder.standardizedFileURL.path + "/"), FileManager.default.fileExists(atPath: u.path) else { return nil }
        return u
    }
}

struct ReportWebView: UIViewRepresentable {
    let ask: ReportAsk
    let store: NexusStore
    let dark: Bool
    let onHost: ([String: Any]) -> Void

    func makeCoordinator() -> ReportBridge { ReportBridge(store: store, sheets: ask.sheets) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.setURLSchemeHandler(context.coordinator, forURLScheme: ReportBridge.scheme)
        let weak = WeakReportMessages(context.coordinator)
        cfg.userContentController.add(weak, name: "nexus")
        cfg.userContentController.add(weak, name: "nexusReports")
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.isOpaque = false
        web.backgroundColor = Kit.ui.page
        web.scrollView.backgroundColor = Kit.ui.page
        // the page scrolls inside itself, so its own bar stays put
        web.scrollView.isScrollEnabled = false
        web.accessibilityIdentifier = "report-web"
        web.isInspectable = true
        context.coordinator.web = web
        context.coordinator.onHost = onHost
        context.coordinator.dark = dark
        var u = URLComponents()
        u.scheme = ReportBridge.scheme
        u.host = "app"
        u.path = "/reports.html"
        u.queryItems = [URLQueryItem(name: "id", value: ask.id), URLQueryItem(name: "theme", value: dark ? "dark" : "light"), URLQueryItem(name: "today", value: store.today)]
        if let url = u.url { web.load(URLRequest(url: url)) }
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        context.coordinator.onHost = onHost
        if context.coordinator.dark != dark {
            context.coordinator.dark = dark
            web.evaluateJavaScript("window.__reportsTheme && __reportsTheme('\(dark ? "dark" : "light")')", completionHandler: nil)
        }
    }

    /// Left within half a second of a change: the page writes what waits (nexus flush.ts) before it goes.
    static func dismantleUIView(_ web: WKWebView, coordinator: ReportBridge) {
        coordinator.onHost = nil
        web.evaluateJavaScript("window.__flushAll && void __flushAll()", completionHandler: nil)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            withExtendedLifetime((web, coordinator)) {}
        }
    }
}

@MainActor
final class ReportBridge: NSObject, WKScriptMessageHandler, WKURLSchemeHandler {
    static let scheme = "nexus-reports"
    /// what the page may ask of the backend: its own files, the preferences (which Claude), and one question to Claude
    private static let allowed: Set<String> = ["readText", "dir", "writeText", "prefs", "claudeOnce", "claudeJob"]
    let store: NexusStore
    /// the sheets a new report starts from, handed over once the page is up
    private var sheets: [URL]
    weak var web: WKWebView?
    var onHost: (([String: Any]) -> Void)?
    var dark = false

    init(store: NexusStore, sheets: [URL]) {
        self.store = store
        self.sheets = sheets
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        // a piece Claude wrote runs in a frame of its own: only the page itself may ask for anything
        guard message.frameInfo.isMainFrame, let d = message.body as? [String: Any] else { return }
        if message.name == "nexusReports" {
            if d["pick"] != nil {
                FilePicker.pick(ReportAsk.types) { [weak self] urls in self?.give(urls) }
                return
            }
            onHost?(d)
            if d["at"] as? String == "new", !sheets.isEmpty {
                let first = sheets
                sheets = []
                give(first)
            }
            return
        }
        guard let id = d["id"] as? Int, let cmd = d["cmd"] as? String else { return }
        guard Self.allowed.contains(cmd) else { reply(id, "null", "Reports can't do \(cmd) here"); return }
        var args: [(String, JSONValue)] = []
        if let a = d["args"], let data = try? JSONSerialization.data(withJSONObject: a), let v = try? JSONValue.parse(String(decoding: data, as: UTF8.self)) {
            args = v.object ?? []
        }
        let path = (d["args"] as? [String: Any])?["path"] as? String ?? ""
        if cmd == "writeText", !path.hasPrefix("reports/") || path.contains("..") { reply(id, "null", "Reports only writes in its own folder"); return }
        let folder = store.folder
        let sent = args
        // the backend answers one call at a time and may read much: off the main thread
        Task.detached {
            let answer: (String, String?)
            do {
                let v = try SharedBackend.shared.call(cmd, sent, folder: folder)
                answer = (v.text, nil)
            } catch {
                answer = ("null", (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
            }
            await MainActor.run {
                if cmd == "writeText", answer.1 == nil { self.store.didWrite(touched: [path]) }
                self.reply(id, answer.0, answer.1)
            }
        }
    }

    private func reply(_ id: Int, _ json: String, _ err: String?) {
        let e = err.map { JSONValue.string($0).text } ?? "undefined"
        web?.evaluateJavaScript("window.__nexusReply && __nexusReply(\(id), \(json), \(e))", completionHandler: nil)
    }

    /// Sheets picked in Files, to the page (read off the main thread).
    private func give(_ urls: [URL]) {
        Task {
            let json: String = await Task.detached {
                var out: [JSONValue] = []
                for u in urls {
                    guard let data = try? Data(contentsOf: u) else { continue }
                    out.append(.object([("name", .string(u.lastPathComponent)), ("data", .string(data.base64EncodedString()))]))
                }
                return JSONValue.array(out).text
            }.value
            web?.evaluateJavaScript("window.__reportsFiles && void __reportsFiles(\(json))", completionHandler: nil)
        }
    }

    // MARK: the page

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, url.path == "/reports.html", let data = Self.page() else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let head = ["Content-Type": "text/html; charset=utf-8", "Content-Length": String(data.count)]
        if let r = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: head) { task.didReceive(r) }
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    static func page() -> Data? {
        Bundle.main.url(forResource: "reports", withExtension: "html", subdirectory: "Tools").flatMap { try? Data(contentsOf: $0) }
    }
}

private final class WeakReportMessages: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { target?.userContentController(c, didReceive: m) }
}

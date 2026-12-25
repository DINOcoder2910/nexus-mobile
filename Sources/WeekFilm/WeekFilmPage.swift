import NexusCore
import SwiftUI
import UIKit
import WebKit

/// Your week, month or year as a film: the laptop's own player (nexus `desktop/src/weekfilm/pad/main.tsx`, built into
/// Resources/Tools/weekfilm.html by tools/weekfilm/copy.sh) in a web view over the whole screen. Its two reads (`filmData`, `filmSpans`)
/// are answered by the shared Rust backend on this data folder; a video it makes comes over in pieces and goes to the share sheet.
/// Nothing of it exists until it is opened, and the page fetches nothing.
struct WeekFilmPage: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    let done: () -> Void
    @State private var ready = false

    /// Over whatever is on screen, from Planner's Plan tools and Go anywhere.
    @MainActor static func open(_ store: NexusStore) {
        guard let top = FilePicker.topController() else { return }
        let host = UIHostingController(rootView: AnyView(EmptyView()))
        host.rootView = AnyView(WeekFilmPage(done: { [weak host] in host?.dismiss(animated: true) }).environment(store).tint(Theme.accent))
        host.modalPresentationStyle = .fullScreen
        top.present(host, animated: true)
    }

    var body: some View {
        NavigationStack {
            WeekFilmWeb(store: store, dark: scheme == .dark) { ready = true }
                .ignoresSafeArea(.container, edges: .bottom)
                .navigationTitle("Your week as a film")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done", action: done).accessibilityIdentifier("week-film-done") }
                }
        }
        // the page is up, for the UI check: a web page's own ids aren't in the app's tree
        .overlay(alignment: .topLeading) {
            if ready { Text("film ready").accessibilityIdentifier("week-film-ready").font(.system(size: 2)).opacity(0.02).allowsHitTesting(false) }
        }
    }
}

private struct WeekFilmWeb: UIViewRepresentable {
    let store: NexusStore
    let dark: Bool
    let onReady: () -> Void

    func makeCoordinator() -> WeekFilmBridge { WeekFilmBridge(store: store) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.setURLSchemeHandler(context.coordinator, forURLScheme: WeekFilmBridge.scheme)
        // it starts by itself, with its music
        cfg.mediaTypesRequiringUserActionForPlayback = []
        let weak = WeakFilmMessages(context.coordinator)
        cfg.userContentController.add(weak, name: "nexus")
        cfg.userContentController.add(weak, name: "nexusFilm")
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.isOpaque = false
        web.backgroundColor = Kit.ui.page
        web.scrollView.backgroundColor = Kit.ui.page
        web.scrollView.isScrollEnabled = false
        web.accessibilityIdentifier = "week-film-web"
        web.isInspectable = true
        context.coordinator.web = web
        context.coordinator.onReady = onReady
        context.coordinator.dark = dark
        var u = URLComponents()
        u.scheme = WeekFilmBridge.scheme
        // "localhost" counts as a secure page, which the video encoder asks for
        u.host = "localhost"
        u.path = "/weekfilm.html"
        u.queryItems = [URLQueryItem(name: "theme", value: dark ? "dark" : "light"), URLQueryItem(name: "today", value: store.today)]
        if let url = u.url { web.load(URLRequest(url: url)) }
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        guard context.coordinator.dark != dark else { return }
        context.coordinator.dark = dark
        web.evaluateJavaScript("window.__filmTheme && __filmTheme('\(dark ? "dark" : "light")')", completionHandler: nil)
    }

    /// Closed: the music stops with the page, and a video half made is dropped.
    static func dismantleUIView(_ web: WKWebView, coordinator: WeekFilmBridge) {
        coordinator.onReady = nil
        web.stopLoading()
        web.loadHTMLString("", baseURL: nil)
    }
}

@MainActor
final class WeekFilmBridge: NSObject, WKScriptMessageHandler, WKURLSchemeHandler {
    static let scheme = "nexus-film"
    /// it only ever reads its two answers
    private static let allowed: Set<String> = ["filmData", "filmSpans"]
    let store: NexusStore
    weak var web: WKWebView?
    var onReady: (() -> Void)?
    var dark = false
    private let made = FilmFile()

    init(store: NexusStore) { self.store = store }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let d = message.body as? [String: Any] else { return }
        if message.name == "nexusFilm" { film(d); return }
        guard let id = d["id"] as? Int, let cmd = d["cmd"] as? String else { return }
        guard Self.allowed.contains(cmd) else { reply(id, "null", "The film can't do \(cmd) here"); return }
        var args: [(String, JSONValue)] = []
        if let a = d["args"], let data = try? JSONSerialization.data(withJSONObject: a), let v = try? JSONValue.parse(String(decoding: data, as: UTF8.self)) {
            args = v.object ?? []
        }
        let folder = store.folder
        let sent = args
        // a year reads much: off the main thread
        Task.detached {
            let answer: (String, String?)
            do {
                let v = try SharedBackend.shared.call(cmd, sent, folder: folder)
                answer = (v.text, nil)
            } catch {
                answer = ("null", (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
            }
            await MainActor.run { self.reply(id, answer.0, answer.1) }
        }
    }

    private func film(_ d: [String: Any]) {
        if d["ready"] != nil {
            onReady?()
        } else if let piece = d["piece"] as? String, let at = d["at"] as? Int {
            made.add(piece, at: at)
        } else if let name = d["file"] as? String, let size = d["size"] as? Int {
            made.finish(name, size: size) { [weak self] u in
                if let u { PdfShare.present(u) } else { self?.store.problem = "The film couldn't be saved on this device. Is there room left on it?" }
            }
        }
    }

    private func reply(_ id: Int, _ json: String, _ err: String?) {
        let e = err.map { JSONValue.string($0).text } ?? "undefined"
        web?.evaluateJavaScript("window.__nexusReply && __nexusReply(\(id), \(json), \(e))", completionHandler: nil)
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, url.path == "/weekfilm.html", let data = Self.page() else {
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
        Bundle.main.url(forResource: "weekfilm", withExtension: "html", subdirectory: "Tools").flatMap { try? Data(contentsOf: $0) }
    }
}

/// The video as it comes over, piece by piece and in order, into one file in the temporary folder (off the main thread). The next film
/// takes the last one's place.
private final class FilmFile: @unchecked Sendable {
    private let line = DispatchQueue(label: "week-film-file", qos: .userInitiated)
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("week-film", isDirectory: true)
    private var part: URL { folder.appendingPathComponent("part") }

    func add(_ piece: String, at: Int) {
        line.async { [self] in
            guard let data = Data(base64Encoded: piece) else { return }
            if at == 0 {
                try? FileManager.default.removeItem(at: folder)
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                FileManager.default.createFile(atPath: part.path, contents: nil)
            }
            guard let h = try? FileHandle(forWritingTo: part) else { return }
            defer { try? h.close() }
            // a piece that couldn't be written leaves the file short, and `finish` says so
            try? h.seek(toOffset: UInt64(at))
            try? h.write(contentsOf: data)
        }
    }

    func finish(_ name: String, size: Int, then: @escaping @MainActor (URL?) -> Void) {
        line.async { [self] in
            let to = folder.appendingPathComponent(name.replacingOccurrences(of: "/", with: "-"))
            let whole = (try? FileManager.default.attributesOfItem(atPath: part.path)[.size] as? Int) == size
            let moved = whole && (try? FileManager.default.moveItem(at: part, to: to)) != nil
            Task { @MainActor in then(moved ? to : nil) }
        }
    }
}

private final class WeakFilmMessages: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { target?.userContentController(c, didReceive: m) }
}

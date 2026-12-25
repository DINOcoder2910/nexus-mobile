import NexusCore
import SafariServices
import SwiftUI
import UIKit
import WebKit

/// Learn on the iPad and iPhone: the laptop's Learn (course map, lessons, live figures, scenes, checks, the tutor-and-notes panel)
/// for a class, in a web view. The page is nexus `desktop/src/learn/pad/main.tsx`, built into Resources/Tools/learn.html by
/// tools/learn/copy.sh. Its commands (`nexus` handler: learn, learnLesson, learnCheck, learnDone, learnNotes, …) are answered by
/// the shared Rust backend on this data folder, so progress, checks and notes are the same files the laptop reads; what it can't
/// do itself it asks of the app (`nexusLearn`: another site's page over the lesson, Claude beside the lesson, the lesson's tutor board, back to Study, a lesson's video in
/// the app's player, LessonPlayerView). The page loads from a `nexus-learn:` address, which also serves the folder's files (`/file/<path>`).
struct LearnView: View {
    let workstream: Workstream
    /// where the page starts: "" the course map, or a subject's workbench (`econ:bench`, `physics:bench`, `maths:bench`)
    var at = ""
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented
    @Environment(\.selectScreen) private var selectScreen
    @Environment(\.colorScheme) private var scheme
    /// what the page last asked of the app (its keys) and how many times it asked for Claude: unseen markers the UI check reads,
    /// so a Claude that doesn't open says whether the ask never came, never opened, or opened where nothing shows it
    @State private var lastAsk = ""
    @State private var claudeAsks = 0
    /// Claude beside the lesson (iPad): the page's own column. The app's column on the detail stack (App.swift ClaudeBeside) never
    /// showed over a page pushed inside a Study page's stack (train 3 runs 4-6: presented set, no inspector in the tree)
    @State private var beside = false
    /// a lesson's explainer video, playing in the app's player (the page's Watch the video asks with {video}: nexus learn/pad/VideoWatch.tsx)
    @State private var playing: LessonVideos.Lesson?
    /// the page has had its first answer, so it has something to draw: until then a line says it is opening
    @State private var ready = false
    /// another site's page (a YouTube video, a simulation in its own tab, a link in a lesson), over the lesson, which stays where it was
    @State private var site: Site?
    private struct Site: Identifiable { let url: URL; var id: String { url.absoluteString } }
    private var intro: Bool { workstream.id == IntroCourse.id }

    var body: some View {
        LearnWebView(workstream: workstream, at: at, folder: store.folder, dark: scheme == .dark, onReady: { ready = true },
                     onWrite: { store.didWrite(touched: [workstream.folder + "/study"]) }) { msg in handle(msg) }
            .ignoresSafeArea(.container, edges: .bottom)
            .overlay { if !ready { LoadingNote(what: bench ? "Opening the workbench" : intro ? "Opening the course" : "Opening Learn", page: true) } }
            // a page that asks for nothing (a workbench) is there long before this
            .task { try? await Task.sleep(for: .seconds(5)); ready = true }
            .navigationTitle(intro ? workstream.name : bench ? "Workbench" : "Learn")
            .navigationBarTitleDisplayMode(.inline)
            .overlay(alignment: .topLeading) { markers }
            .modifier(LearnClaudeColumn(shown: $beside))
            .fullScreenCover(item: $playing) { lesson in LessonPlayerView(lesson: lesson, root: store.folder) }
            .fullScreenCover(item: $site) { s in SitePage(url: s.url).ignoresSafeArea() }
            // a lesson may be done now: Study's line, a unit's ring and Go anywhere read the course again
            .onDisappear { LearnMap.shared.forget(workstream.id) }
    }

    /// a subject's workbench, not a lesson or a unit
    private var bench: Bool { at.hasSuffix(":bench") }

    private var markers: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !lastAsk.isEmpty { Text("asked \(lastAsk)").accessibilityIdentifier("learn-host") }
            if claudeAsks > 0 { Text("Claude asked \(claudeAsks)").accessibilityIdentifier("learn-host-claude") }
            if let key = ClaudeChatSession.shared.presented { Text("Claude open \(key)").accessibilityIdentifier("learn-claude-presented") }
            if beside { Text("Claude open learn").accessibilityIdentifier("learn-claude-presented") }
        }
        .font(.system(size: 2)).opacity(0.02).allowsHitTesting(false)
    }

    private func handle(_ m: [String: Any]) {
        lastAsk = m.keys.sorted().joined(separator: ",")
        if let web = m["web"] as? String {
            // (Safari's view takes web addresses only and stops the app at any other)
            if let u = URL(string: web), let s = u.scheme?.lowercased(), s == "https" || s == "http" { site = Site(url: u) }
            else { store.toast = .init(message: "That link can't be opened here.") }
        } else if let clip = m["video"] as? String, !clip.isEmpty {
            let title = m["title"] as? String ?? ""
            playing = LessonVideos.Lesson(id: clip, unit: "", title: title.isEmpty ? "The lesson's video" : title, order: 0, clip: clip)
        } else if let words = m["claude"] as? String {
            claudeAsks += 1
            // after the web view's tap has finished, as a SwiftUI button's open would be
            let looking = "Learn · \(workstream.name)"
            if Device.isPhone {
                Task { @MainActor in ClaudeChatSession.open(conversation: "learn", looking: looking, draft: words) }
            } else {
                let c = ClaudeChatSession.shared.conversation("learn")
                c.looking = looking
                c.draft = words
                beside = true
            }
        } else if let board = m["board"] as? String, !board.isEmpty {
            var t = NexusStore.BoardTarget(path: board)
            t.tutor = m["tutor"] as? Bool ?? false
            store.openBoard = t
        } else if let rec = m["recording"] as? String, !rec.isEmpty {
            // a lesson's "Taught in your class": the recording, in Recordings
            let enc = rec.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? rec
            WindowRouter.shared.link = URL(string: "nexus://recording/" + enc)
        } else if m["study"] != nil {
            // pushed (from Study, the subject's page): back to it; the screen itself (the sidebar's Learn row): the subject's Study
            if isPresented { dismiss() } else if let selectScreen {
                SubjectNav.shared.tabs[workstream.id] = .study
                selectScreen(.subject(workstream.id))
            }
        }
    }
}

/// Claude's column beside the lesson, on the iPad only: the iPhone opens it as a sheet of its own, and a closed column there still gave
/// the page its title ("Claude" stood over every Learn page).
private struct LearnClaudeColumn: ViewModifier {
    @Binding var shown: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if Device.isPhone { content } else {
            content.inspector(isPresented: $shown) {
                ClaudeChatView(conversation: "learn", onClose: { shown = false }, inColumn: true)
                    .inspectorColumnWidth(min: 320, ideal: 400, max: 520)
            }
        }
    }
}

/// The 10-hour intro to physics (NexusCore IntroCourse): Learn's page at the course, in no class. A pin or a kept tab where the course
/// isn't says so: opening its page would make its folder.
struct IntroCoursePage: View {
    var at = ""
    @Environment(NexusStore.self) private var store

    var body: some View {
        if store.snapshot.introCourse {
            LearnView(workstream: IntroCourse.workstream, at: at)
        } else {
            EmptyNote(title: "The course isn't in this folder", icon: "atom").frame(maxHeight: .infinity)
        }
    }
}

/// A page of another site in Safari's own view: its Done comes back to the lesson.
private struct SitePage: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ c: SFSafariViewController, context: Context) {}
}

struct LearnWebView: UIViewRepresentable {
    let workstream: Workstream
    var at = ""
    let folder: URL
    let dark: Bool
    var onReady: () -> Void = {}
    /// the page wrote in the 10-hour intro's folder (its record, checks, notes)
    var onWrite: () -> Void = {}
    let onHost: ([String: Any]) -> Void

    func makeCoordinator() -> LearnBridge { LearnBridge(folder: folder) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.setURLSchemeHandler(context.coordinator, forURLScheme: LearnBridge.scheme)
        let weak = WeakLearnMessages(context.coordinator)
        cfg.userContentController.add(weak, name: "nexus")
        cfg.userContentController.add(weak, name: "nexusLearn")
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.isOpaque = false
        web.backgroundColor = Kit.ui.page
        web.scrollView.backgroundColor = Kit.ui.page
        web.accessibilityIdentifier = "learn-web"
        web.isInspectable = true
        context.coordinator.web = web
        context.coordinator.onHost = onHost
        context.coordinator.onReady = onReady
        context.coordinator.onWrite = workstream.id == IntroCourse.id ? onWrite : nil
        web.uiDelegate = context.coordinator
        context.coordinator.dark = dark
        var q = URLComponents()
        let hex = Theme.workstreamHex(workstream.color, key: workstream.id)
        q.queryItems = [
            URLQueryItem(name: "ws", value: workstream.id), URLQueryItem(name: "name", value: workstream.name),
            URLQueryItem(name: "theme", value: dark ? "dark" : "light"), URLQueryItem(name: "color", value: dark ? hex.dark : hex.light),
        ]
        if !at.isEmpty { q.queryItems?.append(URLQueryItem(name: "at", value: at)) }
        if let url = URL(string: "\(LearnBridge.scheme)://app/learn.html?\(q.percentEncodedQuery ?? "")") { web.load(URLRequest(url: url)) }
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        context.coordinator.onHost = onHost
        if context.coordinator.dark != dark {
            context.coordinator.dark = dark
            web.evaluateJavaScript("window.__learnTheme && __learnTheme('\(dark ? "dark" : "light")')", completionHandler: nil)
        }
    }
}

extension LearnWebView {
    /// The page notes the last minute of a lesson as it goes off the screen: it is kept a moment longer, so that note arrives.
    static func dismantleUIView(_ web: WKWebView, coordinator: LearnBridge) {
        guard coordinator.onWrite != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { _ = (web, coordinator) }
    }
}

@MainActor
final class LearnBridge: NSObject, WKScriptMessageHandler, WKURLSchemeHandler, WKUIDelegate {
    static let scheme = "nexus-learn"
    let folder: URL
    weak var web: WKWebView?
    var onHost: (([String: Any]) -> Void)?
    /// called once, when the page has had its first answer
    var onReady: (() -> Void)?
    var onWrite: (() -> Void)?
    var dark = false

    init(folder: URL) { self.folder = folder }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "nexusLearn" {
            if let m = message.body as? [String: Any] { onHost?(m) }
            return
        }
        guard let d = message.body as? [String: Any], let id = d["id"] as? Int, let cmd = d["cmd"] as? String else { return }
        var args: [(String, JSONValue)] = []
        if let a = d["args"], let data = try? JSONSerialization.data(withJSONObject: a), let v = try? JSONValue.parse(String(decoding: data, as: UTF8.self)) {
            args = v.object ?? []
        }
        let folder = self.folder
        // the backend answers one call at a time and may read much: off the main thread
        Task.detached {
            let answer: (String, String?)
            do {
                let v = try SharedBackend.shared.call(cmd, args, folder: folder)
                answer = (v.text, nil)
            } catch {
                answer = ("null", (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
            }
            await MainActor.run {
                self.reply(id, answer.0, answer.1)
                if answer.1 == nil, IntroCourse.writes(cmd) { self.onWrite?() }
            }
        }
    }

    private func reply(_ id: Int, _ json: String, _ err: String?) {
        let e = err.map { JSONValue.string($0).text } ?? "undefined"
        web?.evaluateJavaScript("window.__nexusReply && __nexusReply(\(id), \(json), \(e))") { [weak self] _, _ in
            self?.onReady?()
            self?.onReady = nil
        }
    }

    /// a link in another site's frame (a simulation's own menu) that asks for a new window: shown over the lesson
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = action.request.url { onHost?(["web": u.absoluteString]) }
        return nil
    }

    // MARK: the page and the folder's files

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        let path = url.path
        var data: Data?
        var type = "text/html"
        if path == "/learn.html" || path == "/" {
            data = Self.page(folder: folder)
        } else if path.hasPrefix("/file/") {
            let rel = String(path.dropFirst(6))
            let file = folder.appendingPathComponent(rel).standardizedFileURL
            // only what is inside the data folder
            if file.path.hasPrefix(folder.standardizedFileURL.path + "/") {
                data = try? Data(contentsOf: file)
                type = Self.mime(file.pathExtension)
            }
        }
        guard let data else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let head = ["Content-Type": type, "Content-Length": String(data.count), "Access-Control-Allow-Origin": "*"]
        if let r = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: head) { task.didReceive(r) }
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    /// learn.html: the laptop's copy in the data folder's .nexus-tools/ when its signature holds and it is at least as new (the live
    /// lane: a change to Learn reaches the iPad without a new build, NexusCore LivePage), else the one the app carries
    static func page(folder: URL? = nil) -> Data? {
        let own = Bundle.main.url(forResource: "learn", withExtension: "html", subdirectory: "Tools").flatMap { try? Data(contentsOf: $0) }
        return LivePage.pick(file: folder?.appendingPathComponent(".nexus-tools/learn.html"), own: own)
    }

    static func mime(_ ext: String) -> String {
        switch ext.lowercased() {
        case "mp4", "m4v": return "video/mp4"
        case "mov": return "video/quicktime"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "svg": return "image/svg+xml"
        case "webm": return "video/webm"
        default: return "application/octet-stream"
        }
    }
}

private final class WeakLearnMessages: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { target?.userContentController(c, didReceive: m) }
}

import AVFoundation
import NexusCore
import SwiftUI
import UIKit
import WebKit

/// What the app shows round a design's page.
@MainActor
@Observable
final class StudioDesignState {
    enum Phase: Equatable { case opening, open, failed(String) }
    var phase: Phase = .opening
    var title = ""
    /// what was shared; nil until the room has said
    var kind: StudioRooms.Kind?
    /// "this design", "this film"
    var word: String { (kind ?? .design).word }
    /// who else is in it, when the page tells
    var here: [String] = []
    var unsent = false
    /// a line over the page (the page had to start again)
    var notice: String?
    var link: String?
    var leaving = false
    /// why it shouldn't close yet: what hasn't gone out
    var stay: String?
    /// the page alone, without the app's bar
    var full = false
    /// test runs: what the page's console said, and what the pretend relay heard
    var errors = ""
    var heard = ""
}

/// A shared design or deck in its editor, or a film to watch and comment on (the page picks which by the room's `kind`), the laptop's own page (Resources/Tools/studio-design.html, built from nexus
/// desktop/src/studio/link/app.tsx) in a web view. The page never reaches the internet: it asks the app, through one handler named
/// `studio` (nexus docs/studio.md "On the iPad and iPhone" › "Designs"), and the app carries only the relay's routes for this one room
/// (StudioRooms.mayAsk), with this device's own sign-in, which the page never sees.
@MainActor
final class StudioDesignPage: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate, WKUIDelegate {
    let target: StudioDesignBox.Target
    let state = StudioDesignState()
    let web: RichWebView
    private let room: String
    /// nil: opened by a link, by someone who isn't in Messages here
    private var key: Data?
    /// the key a visitor's page was handed with the link, only to tell a film from a design
    private var visiting: Data?
    private var dark = false
    private var began = false
    private var closed = false
    /// the page's own loading is let through once; anywhere else is refused
    private var loading = false
    private var opening: Task<Void, Never>?
    private var asks: [UUID: Task<Void, Never>] = [:]
    /// when its process died, to stop starting a page that can't stay up
    private var deaths: [Date] = []
    private var turn = 0
    private var close: () -> Void = {}
    private var afterwards: (() -> Void)?

    private static let base = StudioRooms.site + "/"

    init(_ target: StudioDesignBox.Target) {
        self.target = target
        room = target.room
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = false
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.dataDetectorTypes = []
        if MessagesService.test {
            cfg.userContentController.addUserScript(WKUserScript(source: StudioDesignPage.listening, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        web = RichWebView(frame: .zero, configuration: cfg)
        // a comment's box takes the cursor a moment after the tap on the slide: without this it opened with no keyboard on the iPad
        web.focusesItself = true
        super.init()
        cfg.userContentController.addScriptMessageHandler(WeakStudioMessages(self), contentWorld: .page, name: "studio")
        web.navigationDelegate = self
        web.uiDelegate = self
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        // the page fills the screen and scrolls inside itself: no pulling the whole of it about
        web.scrollView.isScrollEnabled = false
        web.scrollView.bounces = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsLinkPreview = false
        web.allowsBackForwardNavigationGestures = false
        web.isInspectable = MessagesService.test
        web.accessibilityIdentifier = "design-web"
        let known: StudioRooms.Room? = StudioRoomsService.shared.rooms.first { $0.id == target.room }
        state.kind = StudioRoomsService.shared.kind(target.room)
        state.title = known?.title ?? (state.kind.map { $0 == .film ? "Film" : "Design" } ?? "Studio")
        state.link = known?.link
        if case .link(let l) = target { state.link = l.url }
    }

    /// (what closes it is known only once it is about to show)
    func closing(_ close: @escaping () -> Void) -> StudioDesignPage {
        self.close = close
        return self
    }

    // MARK: opening

    func begin(dark: Bool) {
        self.dark = dark
        guard !began else { return }
        began = true
        open()
    }

    func open() {
        state.phase = .opening
        opening?.cancel()
        opening = Task { @MainActor [weak self] in await self?.prepare() }
    }

    private func prepare() async {
        if MessagesService.test { await StudioDesignTest.joining?.value }
        let rooms = StudioRoomsService.shared
        do {
            switch target {
            case .room(let id): key = try await rooms.key(id)
            case .link(let l): if MessagesService.shared.setUp { key = try await rooms.enter(l) } else { key = nil }
            }
        } catch {
            if !Task.isCancelled && !closed { state.phase = .failed((error as? MessagesService.Failure)?.words ?? "It couldn't open just now.") }
            return
        }
        guard !Task.isCancelled, !closed else { return }
        if let kind = rooms.kind(room) { state.kind = kind }
        sound()
        await load()
    }

    private func load() async {
        let url = Bundle.main.url(forResource: "studio-design", withExtension: "html", subdirectory: "Tools")
        let read: Task<String?, Never> = Task.detached {
            guard let url else { return nil }
            return try? String(contentsOf: url, encoding: .utf8)
        }
        let html: String? = await read.value
        guard !closed else { return }
        guard let html else {
            state.phase = .failed("The page for it is missing from this version of Nexus.")
            return
        }
        loading = true
        web.loadHTMLString(html, baseURL: URL(string: StudioDesignPage.base))
    }

    /// A film is heard with the silent switch on, as his own films are (StudioModel.play). A recording going on keeps the sound as it has it.
    private func sound() {
        guard state.kind == .film, !RecordingService.shared.isRecording else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
    }

    /// What was shared, from the relay's answers to the page, when the list didn't know: a link pressed by someone it is new to.
    private func learn(_ answer: [String: Any]) {
        guard state.kind == nil, let said = answer["json"] as? [String: Any] else { return }
        if key == nil, visiting == nil, case .link(let l) = target, let wrap = said["wrap"] as? String { visiting = StudioRooms.key(link: l, wrap: wrap) }
        guard let k = key ?? visiting, let about = said["room"] as? [String: Any], let head = about["head"] as? String,
              let kind = StudioRooms.kind(room: room, head: head, key: k) else { return }
        state.kind = kind
        sound()
    }

    func look(dark on: Bool) {
        guard dark != on else { return }
        dark = on
        web.evaluateJavaScript("window.__studioApp && window.__studioApp.dark(\(on)); 0", completionHandler: nil)
    }

    // MARK: closing

    /// Back: the page first says whether everything he did has gone to the others, for a few seconds at most.
    func leave(then: (() -> Void)? = nil) {
        if let then { afterwards = then }
        guard !state.leaving else { return }
        guard state.phase == .open else { shut(); return }
        state.leaving = true
        turn += 1
        let mine = turn
        let js = """
        const a = window.__studioApp;
        const slow = new Promise((ok) => setTimeout(() => ok({ slow: true }), 7000));
        return JSON.stringify((a && a.leave ? await Promise.race([a.leave(), slow]) : null) ?? { sent: true });
        """
        web.callAsyncJavaScript(js, arguments: [:], in: nil, in: .page) { [weak self] (result: Result<Any, Error>) in
            var said: String?
            if case .success(let v) = result { said = v as? String }
            self?.answered(mine, said)
        }
        // (a page that hangs never answers)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(9))
            self?.answered(mine, nil)
        }
    }

    private func answered(_ mine: Int, _ said: String?) {
        guard mine == turn, state.leaving, !closed else { return }
        state.leaving = false
        turn += 1
        let v: JSONValue? = said.flatMap { try? JSONValue.parse($0) }
        if v?["sent"]?.bool == true || (v?["sent"] == nil && !state.unsent) { shut(); return }
        state.stay = v?["why"]?.string ?? "Your last changes haven't reached the others yet. They are only on this screen until they do."
    }

    /// Closed for good: nothing it asked for goes on.
    func shut() {
        guard !closed else { return }
        closed = true
        state.stay = nil
        opening?.cancel()
        for t in asks.values { t.cancel() }
        asks = [:]
        web.navigationDelegate = nil
        web.stopLoading()
        web.pauseAllMediaPlayback(completionHandler: nil)
        web.configuration.userContentController.removeScriptMessageHandler(forName: "studio", contentWorld: .page)
        StudioDesignBox.closed(self)
        close()
        let next = afterwards
        afterwards = nil
        Task { @MainActor in
            next?()
            await StudioRoomsService.shared.load()
        }
    }

    func keepOpen() {
        state.stay = nil
        afterwards = nil
    }

    // MARK: what the page says

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        guard !closed, let d = message.body as? [String: Any], let what = d["do"] as? String else { replyHandler(nil, "closed"); return }
        if what == "log" {
            heardError(d["text"] as? String ?? "")
            replyHandler(nil, nil)
            return
        }
        // the page itself and nobody in it: a design's own frames are other people's work
        guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.host == StudioRooms.host else { replyHandler(nil, "not from here"); return }
        switch what {
        case "start":
            replyHandler(start(), nil)
        case "ask":
            carry(d, replyHandler)
        case "title":
            if let t = d["title"] as? String, !t.isEmpty { state.title = t }
            state.unsent = d["unsent"] as? Bool ?? false
            state.here = d["here"] as? [String] ?? []
            replyHandler(true, nil)
        case "over":
            // (the page says why, in its own words)
            state.unsent = false
            state.link = nil
            replyHandler(true, nil)
        case "full":
            state.full = d["on"] as? Bool ?? false
            replyHandler(true, nil)
        case "close":
            replyHandler(true, nil)
            shut()
        case "save":
            save(d, replyHandler)
        case "open":
            if let s = d["url"] as? String, let u = URL(string: s), ["https", "http", "mailto"].contains(u.scheme?.lowercased() ?? ""), !MailLinks.open(u) { MailLinks.outside(u) }
            replyHandler(true, nil)
        case "browser":
            if let s = state.link, let u = URL(string: s) { MailLinks.outside(u) }
            replyHandler(true, nil)
        default:
            replyHandler(nil, "This Nexus doesn't know \(what).")
        }
    }

    private func start() -> [String: Any] {
        var out: [String: Any] = ["phone": Device.isPhone, "dark": dark]
        let msg = MessagesService.shared
        if let key, let a = msg.account {
            let me: [String: Any] = ["account": a.account, "device": a.device, "name": msg.name(a.account)]
            out["room"] = room
            out["key"] = key.base64EncodedString()
            out["me"] = me
        } else if case .link(let l) = target {
            out["link"] = l.tail
        }
        return out
    }

    /// One request to the relay for the page.
    private func carry(_ d: [String: Any], _ reply: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        let method: String = (d["method"] as? String ?? "GET").uppercased()
        let path: String = d["path"] as? String ?? ""
        let signed: Bool = d["auth"] as? Bool ?? false
        let sent: Any? = d["json"]
        let bodyRoom: String? = (sent as? [String: Any])?["room"] as? String
        guard StudioRooms.mayAsk(method, path, room: room, bodyRoom: bodyRoom, signed: signed) else {
            let no: [String: Any] = ["status": 403, "json": ["error": "The app doesn't carry that."]]
            reply(no, nil)
            return
        }
        var written: Data?
        if let sent, JSONSerialization.isValidJSONObject(sent) { written = try? JSONSerialization.data(withJSONObject: sent) }
        let words: Data? = written
        let file: String? = d["b64"] as? String
        let given: String? = signed ? nil : d["token"] as? String
        let patience: Double = StudioRooms.patience(ms: d["ms"] as? Double)
        let id = UUID()
        asks[id] = Task { @MainActor [weak self] in
            var body: Data? = words
            if let file { body = await Task.detached { Data(base64Encoded: file) }.value }
            var answer: [String: Any] = ["offline": true]
            if !Task.isCancelled {
                answer = await StudioDesignPage.ask(method, path, body: body, isFile: file != nil, signed: signed, given: given, patience: patience)
            }
            if let self {
                self.asks[id] = nil
                self.learn(answer)
                if let fake = MessagesService.shared.fake { self.state.heard = fake.rooms.heard.joined(separator: "\n") }
            }
            reply(answer, nil)
        }
    }

    private static func ask(_ method: String, _ path: String, body: Data?, isFile: Bool, signed: Bool, given: String?, patience: Double) async -> [String: Any] {
        let msg = MessagesService.shared
        if signed && msg.account == nil { return ["status": 401, "json": ["error": "This device isn't signed in to Messages any more."]] }
        let server: String? = signed ? nil : (msg.account?.server ?? StudioRooms.relay)
        do {
            let data = try await msg.http(method, path, raw: body, server: server, auth: signed, timeout: patience, type: isFile ? nil : "application/json", given: given)
            if method == "GET" && path.hasPrefix("room_file/") {
                let text: String = await Task.detached { data.base64EncodedString() }.value
                return ["status": 200, "b64": text]
            }
            guard let v = try? JSONSerialization.jsonObject(with: data) else { return ["offline": true] }
            return ["status": 200, "json": told(v)]
        } catch let f as MessagesService.Failure {
            // (the way to the relay answers 502 while it starts again)
            if [0, 502, 504].contains(f.status) { return ["offline": true] }
            let said: Any? = f.body.flatMap { try? JSONSerialization.jsonObject(with: $0) }
            if f.status == 503 && said == nil { return ["offline": true] }
            let plain: [String: Any] = ["error": f.words]
            return ["status": f.status, "json": said ?? plain]
        } catch {
            return ["offline": true]
        }
    }

    /// The relay leaves it to a member's own device to say who is who (hub chat.rs `names` does it for visitors), and to give the
    /// room's key to devices that lack it.
    private static func told(_ v: Any) -> Any {
        guard var d = v as? [String: Any], MessagesService.shared.setUp else { return v }
        let msg = MessagesService.shared
        var names: [String: String] = [:]
        for p in msg.people { names[p.id] = p.name }
        if var room = d["room"] as? [String: Any] {
            let members: [String] = (room["members"] as? [String: Any]).map { Array($0.keys) } ?? []
            var known: [String: String] = room["names"] as? [String: String] ?? [:]
            for m in members { if let n = names[m] { known[m] = n } }
            room["names"] = known
            d["room"] = room
            let missing: [String] = room["missing"] as? [String] ?? []
            if let id = room["id"] as? String, !missing.isEmpty {
                Task { @MainActor in await StudioRoomsService.shared.giveMissing(id, members: members, missing: missing) }
            }
            if members.contains(where: { names[$0] == nil }) { Task { @MainActor in try? await msg.refresh() } }
        }
        for part in ["ops", "here"] {
            guard var l = d[part] as? [[String: Any]] else { continue }
            for i in l.indices {
                if let who = l[i]["acct"] as? String, let n = names[who] { l[i]["name"] = n }
            }
            d[part] = l
        }
        return d
    }

    /// Something he takes with him: the share sheet, from a copy that iOS clears away.
    private func save(_ d: [String: Any], _ reply: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        guard let b64 = d["b64"] as? String else { reply(nil, "There is nothing in that file."); return }
        let name: String = StudioRooms.fileName(d["name"] as? String ?? "")
        Task { @MainActor in
            let made: Task<URL?, Never> = Task.detached {
                guard let data = Data(base64Encoded: b64) else { return nil }
                let dir = FileManager.default.temporaryDirectory.appendingPathComponent("studio-" + UUID().uuidString, isDirectory: true)
                let url = dir.appendingPathComponent(name)
                do {
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    try data.write(to: url)
                    return url
                } catch { return nil }
            }
            guard let url = await made.value else { reply(nil, "That file couldn't be made on this \(Device.name)."); return }
            PdfShare.present(url)
            reply(true, nil)
        }
    }

    func share() {
        if let s = state.link, let u = URL(string: s) { PdfShare.present(u) }
    }

    // MARK: the page's own life

    /// Shown once the page has drawn something: it is big, and an iPad showed an empty page for a moment.
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !closed else { return }
        // no second bar over the keyboard: the page has its own, with Done
        web.keepsAccessory()
        let js = """
        const began = Date.now();
        while (!document.querySelector("#tool > *") && Date.now() - began < 4000) await new Promise((ok) => setTimeout(ok, 30));
        await new Promise((ok) => requestAnimationFrame(() => requestAnimationFrame(ok)));
        return true;
        """
        web.callAsyncJavaScript(js, arguments: [:], in: nil, in: .page) { [weak self] (_: Result<Any, Error>) in self?.drawn() }
        // (a page that never draws still shows, with what it says)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(5))
            self?.drawn()
        }
    }

    private func drawn() {
        guard !closed, state.phase == .opening else { return }
        state.phase = .open
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
    private func failed(_ error: Error) {
        // (a navigation this page refused reports itself as a failure: the design is still there)
        guard !closed, state.phase == .opening else { return }
        state.phase = .failed("The page couldn't start: \(error.localizedDescription)")
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        let to: String = action.request.url?.absoluteString ?? ""
        // the frames a design is drawn in are made on the spot; the page itself is loaded by this app alone
        if let frame = action.targetFrame, !frame.isMainFrame {
            let own: Bool = ["about:", "blob:", "data:"].contains { to.hasPrefix($0) }
            decisionHandler(own ? .allow : .cancel)
            return
        }
        if loading && to == StudioDesignPage.base {
            loading = false
            decisionHandler(.allow)
            return
        }
        decisionHandler(action.targetFrame != nil && to.hasPrefix(StudioDesignPage.base + "#") ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void) {
        decisionHandler(.deny)
    }

    /// iOS ended the page's process (memory, or long in the background): it starts again from what the others have.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard !closed else { return }
        for t in asks.values { t.cancel() }
        asks = [:]
        if state.leaving { state.leaving = false; turn += 1 }
        let now = Date()
        deaths = deaths.filter { now.timeIntervalSince($0) < 60 } + [now]
        if deaths.count > 3 {
            state.phase = .failed("This \(state.word) is too much for this \(Device.name) at the moment. Close other apps, or open it on your laptop.")
            return
        }
        state.notice = state.unsent ? "The page had to start again. Your last change may not have reached the others." : "The page had to start again."
        state.unsent = false
        state.full = false
        open()
    }

    // MARK: test runs

    /// The page's errors to the app's log and to the test (`design-page-errors`): the first time this page runs in Safari's engine is here.
    private static let listening = """
    (() => {
      const say = (text) => { try { window.webkit.messageHandlers.studio.postMessage({ do: 'log', text: String(text).slice(0, 700) }).catch(() => {}); } catch (e) {} };
      const words = (a) => a.map((x) => x && x.stack ? x.message + ' ' + x.stack : typeof x === 'object' ? JSON.stringify(x) : String(x)).join(' ');
      const old = console.error; console.error = (...a) => { say('console: ' + words(a)); old.apply(console, a); };
      window.addEventListener('error', (e) => say('error: ' + (e.message || 'a file that did not load') + ' ' + (e.filename || '') + ':' + (e.lineno || 0) + ' ' + ((e.error && e.error.stack) || '')), true);
      window.addEventListener('unhandledrejection', (e) => say('promise: ' + words([e.reason])));
    })();
    """

    private func heardError(_ text: String) {
        guard MessagesService.test, state.errors.count < 4000 else { return }
        NSLog("STUDIO PAGE %@", text)
        state.errors += text + "\n"
    }
}

/// WKUserContentController keeps its handlers alive; this keeps the page's free to go.
@MainActor
private final class WeakStudioMessages: NSObject, WKScriptMessageHandlerWithReply {
    weak var page: StudioDesignPage?
    init(_ page: StudioDesignPage) { self.page = page }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        guard let page else { replyHandler(nil, "closed"); return }
        page.userContentController(controller, didReceive: message, replyHandler: replyHandler)
    }
}

private struct StudioWeb: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

/// The page with the app's bar over it: Back, the title, who is here, Share link, full screen on the iPad.
struct StudioDesignView: View {
    let page: StudioDesignPage
    @Environment(\.colorScheme) private var scheme
    private var state: StudioDesignState { page.state }

    var body: some View {
        NavigationStack {
            content
                // the web view makes its own room for the keyboard: shrinking it as well would do it twice
                .ignoresSafeArea(.keyboard)
                .background(Kit.page)
                .navigationTitle(state.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { bar }
                .toolbar(state.full ? .hidden : .visible, for: .navigationBar)
        }
        .statusBarHidden(state.full)
        .onAppear { page.begin(dark: scheme == .dark) }
        .onChange(of: scheme) { _, now in page.look(dark: now == .dark) }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
            // (iOS moves the page up for the keyboard and may leave it there)
            page.web.scrollView.setContentOffset(.zero, animated: false)
        }
        .alert("Not everything has gone out yet", isPresented: Binding(get: { state.stay != nil }, set: { if !$0 { state.stay = nil } })) {
            Button("Keep it open", role: .cancel) { page.keepOpen() }
            Button("Close anyway", role: .destructive) { page.shut() }
        } message: { Text(state.stay ?? "") }
    }

    @ToolbarContentBuilder
    private var bar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { page.leave() } label: { Label("Back", systemImage: "chevron.backward") }
                .disabled(state.leaving)
                .accessibilityIdentifier("design-back")
        }
        if !state.here.isEmpty {
            ToolbarItem(placement: .topBarTrailing) {
                Text(state.here.joined(separator: ", ")).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).frame(maxWidth: 180)
                    .accessibilityIdentifier("design-here")
            }
        }
        if state.link != nil {
            ToolbarItem(placement: .topBarTrailing) {
                Button { page.share() } label: { Label("Share link", systemImage: "square.and.arrow.up") }
                    .accessibilityIdentifier("design-share")
            }
        }
        if !Device.isPhone {
            ToolbarItem(placement: .topBarTrailing) {
                Button { state.full = true } label: { Label("Full screen", systemImage: "arrow.up.left.and.arrow.down.right") }
                    .accessibilityIdentifier("design-full")
            }
        }
    }

    private var content: some View {
        ZStack {
            // (never hidden, only covered: what WebKit thinks is out of sight it doesn't draw)
            StudioWeb(web: page.web)
            switch state.phase {
            case .opening:
                LoadingNote(what: state.kind.map { "Opening the \($0.word)" } ?? "Opening it", now: true, page: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Kit.page)
                    .accessibilityIdentifier("design-opening")
            case .failed(let words):
                failure(words)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Kit.page)
            case .open:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) { if let words = state.notice { notice(words) } }
        .overlay(alignment: .top) { if state.leaving { leavingNote } }
        .overlay(alignment: .topTrailing) { if state.full { fullOff } }
        .overlay(alignment: .bottomLeading) { if MessagesService.test { testWords } }
    }

    private func failure(_ words: String) -> some View {
        VStack(spacing: 14) {
            EmptyNote(title: "It can't open just now", detail: words, icon: "rectangle.on.rectangle.slash")
            HStack(spacing: 10) {
                Button("Try again") { page.open() }.buttonStyle(.kitPrimary).accessibilityIdentifier("design-again")
                Button("Close") { page.shut() }.buttonStyle(.kit)
            }
        }
        .padding(24)
    }

    private func notice(_ words: String) -> some View {
        HStack(spacing: 10) {
            Text(words).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
            Button("OK") { state.notice = nil }.buttonStyle(KitButtonStyle(kind: .tone, small: true))
        }
        .padding(12)
        .kitSurface(Kit.warnWash)
        .padding(12)
    }

    private var leavingNote: some View {
        HStack(spacing: 8) {
            ProgressView()
            Text("Sending your last changes").font(.nx(.subheadline)).foregroundStyle(Kit.ink)
        }
        .padding(12)
        .kitSurface()
        .padding(12)
    }

    /// Faint, in the corner: the only way the app itself is seen in full screen.
    private var fullOff: some View {
        Button { state.full = false } label: {
            Image(systemName: "arrow.down.right.and.arrow.up.left").font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                .frame(width: 44, height: 44)
                .background(Kit.rests.opacity(0.8), in: Circle())
        }
        .buttonStyle(.plain)
        .padding(10)
        .accessibilityLabel("Leave full screen")
        .accessibilityIdentifier("design-full-off")
    }

    /// Only in test runs: what the page's console said and what the pretend relay heard, for the test to read.
    private var testWords: some View {
        VStack(spacing: 0) {
            Text(state.errors.isEmpty ? "none" : state.errors).accessibilityIdentifier("design-page-errors")
            Text(state.heard.isEmpty ? "none" : state.heard).accessibilityIdentifier("design-relay-heard")
        }
        .font(.system(size: 1)).foregroundStyle(.clear)
        .frame(width: 4, height: 4)
        .allowsHitTesting(false)
    }
}

/// The set-ups the UI tests ask for (`-NexusTestStudioDesigns`, with `-NexusTestMessages`): this device joined to the pretend relay, on
/// which Kyra shares a deck (MsgRoomsFake), and the list open. `-NexusTestStudioOut` leaves it signed out.
@MainActor
enum StudioDesignTest {
    /// joining the pretend relay, which a link that starts the app waits for
    private(set) static var joining: Task<Void, Never>?

    static func start() {
        guard MessagesService.test else { return }
        joining = Task { @MainActor in
            if !ProcessInfo.processInfo.arguments.contains("-NexusTestStudioOut") {
                try? await MessagesService.shared.setup(name: "Murtaza", invite: "https://g14.example.ts.net:8443#nx-test")
            }
            // (a link that started the app has its design up already)
            if !StudioDesignBox.busy { StudioDesignBox.showList() }
        }
    }
}

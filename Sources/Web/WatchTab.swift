import SwiftUI
import WebKit
import NexusCore

/// Watching mode in one Browser tab (Dec 24 2026, his "every time I press something on the website it keeps opening a random page
/// in a new tab … make the experience better and block all these redirects without accidentally closing the actual site"; "it shld
/// be like a mode, not on at all times"). While it is on, the tab's web view is one of its own: Resources/Watch/watch.js runs in
/// every frame, and no page moves the tab off the show's site or opens another (NexusCore `Watching.decide`). A stopped page is
/// counted, never lost: one tap opens it. His place goes into nexus-watching.yaml, which the laptop reads too.
@MainActor @Observable
final class WatchTab: NSObject, WKNavigationDelegate {
    struct Stopped: Identifiable, Equatable {
        let id = UUID()
        var url: String
        var site: String
        var at: Date
    }
    struct Video: Equatable {
        var t: Int
        var d: Int
        var paused: Bool
        var ended: Bool
    }

    // MARK: what the bar shows

    /// what is on, as the page says it (the last page's until the new one has spoken: `fresh`)
    private(set) var show: Watching.Show?
    private(set) var prev = ""
    private(set) var fresh = false
    private(set) var video: Video?
    private(set) var stopped: [Stopped] = []
    /// the page stopped a moment ago, in the counter's place for four seconds
    private(set) var just: Stopped?
    var big = false
    /// seconds until the next episode starts by itself (nil: nothing waiting)
    private(set) var countdown: Int?

    var playing: Bool { video.map { !$0.paused && !$0.ended } ?? false }
    var name: String { show?.show ?? WebLists.site(page) }
    /// "Episode 3 · 12:40 of 23:40"
    var line: String {
        let v = fresh ? video : nil
        let words = Watching.place(episode: show?.episode, t: v?.t ?? 0, d: v?.d ?? 0)
        return words.isEmpty ? WebLists.site(page) : words
    }
    var next: String { show?.next ?? "" }
    var nextName: String { show?.episode.map { "Episode \($0 + 1)" } ?? "The next one" }

    // MARK: the tab

    @ObservationIgnored private weak var model: BrowserModel?
    @ObservationIgnored private weak var store: NexusStore?
    /// the page the tab is on (what a page asks for is decided from here)
    @ObservationIgnored private var page: String
    /// a page of each site he is on by his own choice: the show's, and one he opened from the stopped list
    @ObservationIgnored private var homes: [String]
    /// a load Nexus started: it goes wherever its site sends it, up to its commit
    @ObservationIgnored private var mine = false
    /// the page that load ends on is the show's, whatever its site
    @ObservationIgnored private var adopt = false
    @ObservationIgnored private var kept = Date.distantPast
    @ObservationIgnored private var placed = false
    @ObservationIgnored private var stayed = false
    @ObservationIgnored private var justTask: Task<Void, Never>?
    @ObservationIgnored private var nextTask: Task<Void, Never>?

    init(model: BrowserModel, store: NexusStore, page: String) {
        self.model = model
        self.store = store
        self.page = page
        homes = [page]
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(leaving), name: UIApplication.didEnterBackgroundNotification, object: nil)
    }

    @objc private func leaving() { keep() }

    /// what only a watching tab's web view has
    func configure(_ config: WKWebViewConfiguration) {
        config.preferences.isElementFullscreenEnabled = true
        config.mediaTypesRequiringUserActionForPlayback = []
        if let js = Self.script {
            config.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        config.userContentController.add(WatchEar(self), name: "nexusWatch")
    }

    private static let script: String? = Bundle.main.url(forResource: "watch", withExtension: "js", subdirectory: "Watch").flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    /// Nexus itself is loading a page here (`adopt`: wherever it ends is the show's page)
    func starting(adopt: Bool = false) {
        mine = true
        if adopt { self.adopt = true }
    }

    /// his own page: one of a site he chose here
    func isHome(_ url: String) -> Bool { homes.contains { Watching.sameSite($0, url) } }

    /// the mode goes off, or the page goes to sleep
    func stop() {
        keep()
        justTask?.cancel()
        leaveNext()
    }

    /// the page goes to sleep and loads again later
    func slept() {
        stop()
        turned()
    }

    // MARK: what the page asks

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        let url = navigationAction.request.url?.absoluteString ?? ""
        // (a link to a new window: decided here, so nothing of it reaches iOS)
        guard let frame = navigationAction.targetFrame else {
            window(url)
            decisionHandler(.cancel)
            return
        }
        guard frame.isMainFrame else {
            let scheme = navigationAction.request.url?.scheme?.lowercased() ?? ""
            decisionHandler(["http", "https", "about", "blob", "data"].contains(scheme) ? .allow : .cancel)
            return
        }
        let his = mine || navigationAction.navigationType == .backForward || navigationAction.navigationType == .reload
        if !his, Watching.decide(.move, at: page, to: url) == .stop {
            refuse(url)
            decisionHandler(.cancel)
            return
        }
        // (a UI test's pages are Nexus's own words, never the web's)
        if BrowserModel.test, !mine, let u = URL(string: url) {
            decisionHandler(.cancel)
            Task { [weak self] in self?.model?.load(u, his: false) }
            return
        }
        decisionHandler(.allow)
    }

    /// a window the page asked for: its real page opens in the tab he has, an advert is stopped
    func window(_ url: String) {
        switch Watching.decide(.window, at: page, to: url) {
        case .here, .allow: if let u = URL(string: url) { model?.load(u, his: false) }
        case .stop: refuse(url)
        case .nothing: break
        }
    }

    private func refuse(_ url: String) {
        // nothing to open later
        guard !url.isEmpty, !url.lowercased().hasPrefix("about:") else { return }
        let s = Stopped(url: url, site: WebLists.site(url), at: Date())
        // (one tap often asks twice)
        if let last = stopped.first, last.site == s.site, s.at.timeIntervalSince(last.at) < 1 { return }
        stopped.insert(s, at: 0)
        if stopped.count > 200 { stopped.removeLast() }
        just = s
        justTask?.cancel()
        justTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self?.just = nil }
        }
    }

    /// a stopped page he wants after all: a new tab on the iPad, in place where there are no tabs (Back comes back to the show)
    func open(_ s: Stopped) {
        just = nil
        guard let u = URL(string: s.url) else { return }
        if !Watching.isWeb(s.url) {
            UIApplication.shared.open(u)
        } else if let tab = model?.tab {
            NotificationCenter.default.post(name: NavTabs.openWeb, object: nil, userInfo: ["url": u, "from": tab, "front": true])
        } else {
            model?.load(u, adopt: true)
        }
    }

    // MARK: where the tab is

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        let url = webView.url?.absoluteString ?? ""
        mine = false
        keep()
        turned()
        guard Watching.isWeb(url) else { return }
        page = url
        if adopt || homes.isEmpty {
            adopt = false
            homes.append(url)
        } else if !isHome(url) {
            // he went to another site himself: the mode was for the show
            Task { [weak self] in self?.model?.endWatching() }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { over() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { over() }
    private func over() {
        mine = false
        adopt = false
    }

    /// another page is in the tab: nothing is known of it yet
    private func turned() {
        fresh = false
        video = nil
        placed = false
        stayed = false
        leaveNext()
    }

    // MARK: what the page says

    fileprivate func hear(_ body: Any, main: Bool) {
        guard let o = body as? [String: Any] else { return }
        if let url = o["ask"] as? String { window(url) }
        if main, let i = o["info"] as? [String: Any] { hearInfo(i) }
        if let v = o["video"] as? [String: Any] { hearVideo(v) }
    }

    private func hearInfo(_ o: [String: Any]) {
        guard let s = Watching.show(o), isHome(s.url) else { return }
        // (a site that changes episode without a new page: the old one's place first)
        if fresh, let was = show, !was.sameEpisode(s) || was.id != s.id {
            keep()
            turned()
        }
        let new = !fresh
        show = s
        prev = o["prev"] as? String ?? ""
        page = s.url
        fresh = true
        guard new else { return }
        if big { act(["do": "big", "on": true]) }
        act(["do": "ask"])
        resume()
    }

    private func hearVideo(_ o: [String: Any]) {
        guard let d = Watching.whole(o["d"]), d > 0 else { return }
        let was = video
        let v = Video(t: Watching.whole(o["t"]) ?? 0, d: d, paused: o["paused"] as? Bool ?? false, ended: o["ended"] as? Bool ?? false)
        video = v
        if was == nil, big { act(["do": "big", "on": true]) }
        resume()
        if v.ended, was?.ended != true { finished() } else if playing { leaveNext() }
        let turnedOff = (v.paused && was?.paused != true) || (v.ended && was?.ended != true)
        if turnedOff || Date().timeIntervalSince(kept) >= 60 { keep() }
    }

    /// the page's first word from its video: at the start of an episode he was part way through, it goes on from there
    private func resume() {
        guard !placed, fresh, let show, let v = video else { return }
        placed = true
        guard v.t < 5, let was = saved.first(where: { $0.id == show.id }), was.sameEpisode(show), was.t > 30, !was.finished else { return }
        act(["do": "seek", "t": was.t])
    }

    // MARK: his place

    private var saved: [Watching.Show] { store.map { Watching.parse(DataFolder.text($0.folder, Watching.file)) } ?? [] }

    /// where he is, into the file (quietly; an episode's page counts even when its player says nothing)
    func keep() {
        guard fresh, var s = show, video != nil || s.episode != nil, let store, store.snapshot.readOnlyReason == nil else { return }
        kept = Date()
        if let v = video {
            s.t = v.ended ? v.d : v.t
            s.d = v.d
        }
        let was = saved
        let items = Watching.put(was, s, now: Int64(Date().timeIntervalSince1970 * 1000))
        guard items != was else { return }
        do {
            try FolderAccess.write(store.folder.appendingPathComponent(Watching.file), Watching.text(items))
            store.didWrite(touched: [Watching.file])
        } catch {}
    }

    // MARK: what the bar asks

    /// a word to the page (watch.js hands it down to the frame with the video)
    private func act(_ o: [String: Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: o), let s = String(data: d, encoding: .utf8) else { return }
        model?.web.evaluateJavaScript("window.__nexusWatch?.act(\(s))", completionHandler: nil)
    }

    /// the usual length of an opening
    func skipOpening() { act(["do": "skip", "by": 85]) }

    func setBig(_ on: Bool) {
        big = on
        act(["do": "big", "on": on])
    }

    func goNext() { go(next) }
    func goPrev() { go(prev) }
    private func go(_ url: String) {
        guard let u = URL(string: url) else { return }
        leaveNext()
        // (`adopt`: a site that moved keeps the mode on)
        model?.load(u, adopt: true)
    }

    // MARK: the end of an episode

    /// the next one starts in eight seconds, unless he stays
    private func finished() {
        guard !next.isEmpty, !stayed, countdown == nil else { return }
        countdown = 8
        nextTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, let n = self.countdown else { return }
                if n <= 1 { self.goNext(); return }
                self.countdown = n - 1
            }
        }
    }

    func stay() {
        stayed = true
        leaveNext()
    }

    private func leaveNext() {
        nextTask?.cancel()
        nextTask = nil
        if countdown != nil { countdown = nil }
    }
}

/// (the web view keeps its listener: this one doesn't keep the tab)
private final class WatchEar: NSObject, WKScriptMessageHandler {
    weak var to: WatchTab?
    init(_ to: WatchTab) { self.to = to }
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) { to?.hear(message.body, main: message.frameInfo.isMainFrame) }
}

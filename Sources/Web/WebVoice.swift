import SwiftUI
import UIKit
import WebKit
import NexusCore

/// Voice that acts while he is still speaking, in the Browser (Dec 23 2026, Roadmap i653ligi), as on the laptop: "open Drive, scroll
/// down, click the lab report and…" and each step happens as its words finish. Hearing gives the words that stand, NexusCore's
/// VoiceLoop runs them (its rules are the laptop's own, `webVoice…` in the shared backend), and here are its two ends: the page in
/// front (the laptop's page scripts, run in a script world of Nexus's own) and Claude (Haiku, the plan or the key as the chip says).
/// Plain steps never wait for Claude. A step that sends or can't be undone asks first (WebVoiceStrip, or "yes" said).
/// It follows the web tab in front, and stops when no web page shows or Nexus goes to the background: the microphone never stays on
/// unseen. `-NexusWebVoiceDemo` (with -NexusTestBrowser) stands in for the microphone, the page and Claude (WebVoiceDemo).
@MainActor
@Observable
final class WebVoice: VoiceHands {
    static let shared = WebVoice()

    private(set) var on = false
    /// The page it acts on.
    private(set) var page: BrowserModel?
    private(set) var working = false
    private(set) var reading = false
    /// The last steps done, the newest at the end.
    private(set) var steps: [String] = []
    private(set) var answer = ""
    /// What it asks before a step that sends ("Press the button “Send”").
    private(set) var question = ""
    private(set) var problem = ""
    let hearing = Hearing()

    @ObservationIgnored private var loop: VoiceLoop?
    /// the web pages on screen now (two when a tab shows beside another)
    @ObservationIgnored private var visible: [BrowserModel] = []
    @ObservationIgnored private var numbers: [UUID: Int] = [:]
    @ObservationIgnored private var sayings: [String] = []
    @ObservationIgnored private var reader: Task<Void, Never>?
    @ObservationIgnored private var leaving: Task<Void, Never>?
    @ObservationIgnored private var demo: Task<Void, Never>?
    @ObservationIgnored private var scripts: (look: String, act: String)?
    /// what the last act may have set off, for `settle`: the address it left, and whether it opens a page (else a click, which may)
    @ObservationIgnored private var left = ""
    @ObservationIgnored private var opens = false
    @ObservationIgnored private var background: NSObjectProtocol?

    // MARK: on and off

    func toggle(_ model: BrowserModel) {
        if on { stop() } else { Task { await start(model) } }
    }

    func start(_ model: BrowserModel) async {
        guard !on else { return }
        if TalkSession.shared.phase != .off { TalkSession.shared.stop() }
        StudyWalkSession.shared.end()
        on = true
        page = model
        steps = []; answer = ""; question = ""; problem = ""; sayings = []
        let loop = VoiceLoop(rules: { cmd, args in WebVoice.rules(cmd, args) }, hands: self, mind: WebMind())
        loop.tell = { [weak self] e in self?.told(e) }
        self.loop = loop
        hearing.onTake = { [weak loop] t in loop?.hear(t) }
        hearing.onGone = { [weak self] why in self?.stop(); self?.problem = why ?? "" }
        if let why = await hearing.start(quiet: WebVoiceDemo.active) { stop(); problem = why; return }
        guard on else { hearing.stop(); return }
        if background == nil {
            background = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { WebVoice.shared.stop() }
            }
        }
        if WebVoiceDemo.active { demo = Task { @MainActor [weak self] in await WebVoiceDemo.speak { self?.hearing.heard($0) } } }
    }

    /// The web page showing now, for Nexus Live as it starts.
    var inFront: BrowserModel? { visible.last }

    /// The microphone off and everything it was doing stopped. `leaving`: he left the Browser, and Nexus Live, when it is on, goes on.
    func stop(leaving: Bool = false) {
        guard on else { LiveSession.shared.pageDone(leaving: leaving); return }
        on = false
        demo?.cancel()
        self.leaving?.cancel()
        hearing.stop()
        hushed()
        loop?.stop()
        loop = nil
        page = nil
        working = false
        question = ""
        LiveSession.shared.pageDone(leaving: leaving)
    }

    /// Stop: what it is doing and what waits; it goes on listening.
    func stopWork() {
        hushed()
        loop?.stop()
        if hearing.phase == .resting { hearing.resume() }
    }

    func reply(allow: Bool) { loop?.answer(allow) }
    func clearProblem() { problem = "" }

    private static func rules(_ cmd: String, _ args: [(String, JSONValue)]) -> JSONValue? {
        try? SharedBackend.shared.call(cmd, args, folder: AppServices.store.folder)
    }

    // MARK: the page in front

    /// A web page shows (BrowserPage): voice moves to it when the one it was on has gone.
    func shown(_ m: BrowserModel) {
        if !visible.contains(where: { $0 === m }) { visible.append(m) }
        if !on { LiveSession.shared.toPage(m); return }
        leaving?.cancel()
        if let p = page, visible.contains(where: { $0 === p }) { return }
        page = m
    }

    func hidden(_ m: BrowserModel) {
        visible.removeAll { $0 === m }
        guard on, page === m || page == nil else { return }
        if let other = visible.last { page = other; return }
        // (a change of tab takes one page away before it shows the next)
        leaving?.cancel()
        leaving = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, !Task.isCancelled, self.visible.isEmpty else { return }
            self.stop(leaving: true)
        }
    }

    // MARK: what the loop says

    private func told(_ e: VoiceEvent) {
        switch e {
        case .phrase: problem = ""
        case .step(let t): if !t.isEmpty { step(t) }
        case .asks(let q):
            // he has to be heard to answer it
            hushed()
            if hearing.phase == .resting { hearing.resume() }
            question = q
            UIAccessibility.post(notification: .announcement, argument: q + "?")
        case .answered: question = ""
        case .say(let t):
            answer = t
            if TalkSession.shared.speak && !WebVoiceDemo.active { sayings.append(t); read() } else { UIAccessibility.post(notification: .announcement, argument: t) }
        case .live(let t): toClaude(t)
        case .working(let w):
            working = w
            if w { answer = "" }
        case .failed(let t): problem = t
        case .stopped: step("Stopped")
        }
    }

    private func step(_ t: String) {
        steps.append(t)
        if steps.count > 3 { steps.removeFirst() }
    }

    /// More than the page: the Claude conversation takes it, and answers there.
    private func toClaude(_ t: String) {
        // (with Nexus Live on, "open planner" leaves the Browser for the Planner)
        if LiveSession.shared.onPage, LiveSession.shared.place(t) { step(t); return }
        let c = ClaudeChatSession.shared.conversation("main")
        if c.busy { problem = "Claude is still answering something else: say it again when it's done"; return }
        c.send(t)
        step("Sent to Claude")
    }

    // MARK: answers read aloud (the microphone rests, once he has finished what he is saying)

    private func read() {
        guard reader == nil else { return }
        reader = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, !self.sayings.isEmpty {
                if !self.hearing.quiet { try? await Task.sleep(for: .milliseconds(100)); continue }
                let text = self.sayings.removeFirst()
                self.hearing.rest()
                self.reading = true
                let v = WebVoice.rules("talkSpeakable", [("text", .string(text))])
                for l in (v?["lines"]?.array ?? []).compactMap({ $0.string }) where !Task.isCancelled { await Speaker.shared.say(l) }
                if !Task.isCancelled { await Speaker.shared.untilDone() }
            }
            // (`hushed` has put a stopped reading away itself)
            guard let self, !Task.isCancelled else { return }
            self.reader = nil
            self.reading = false
            self.hearing.resume()
        }
    }

    private func hushed() {
        sayings = []
        guard let r = reader else { return }
        r.cancel()
        reader = nil
        if reading { Speaker.shared.stop() }
        reading = false
    }

    // MARK: the browser's half (VoiceHands)

    private static let world = WKContentWorld.world(name: "NexusVoice")

    private func current() throws -> BrowserModel {
        guard let p = page, !p.showStart else { throw ClaudeError("No page is open.") }
        return p
    }

    private func script() throws -> (look: String, act: String) {
        if let s = scripts { return s }
        guard let v = Self.rules("webVoicePage", []), let look = v["look"]?.string, let act = v["act"]?.string else { throw ClaudeError("Nexus's page scripts are missing.") }
        scripts = (look, act)
        return (look, act)
    }

    private func ask(_ js: String, _ p: BrowserModel) async throws -> JSONValue {
        let got = try await p.web.evaluateJavaScript(js, in: nil, contentWorld: Self.world)
        let v = try JSONValue.parse(got as? String ?? "null")
        if let e = v["error"]?.string { throw ClaudeError(e) }
        return v
    }

    func look() async throws -> JSONValue { try await ask(try script().look, try current()) }

    /// An act as the page script takes it.
    private func run(_ act: JSONValue, check: Bool) async throws -> JSONValue {
        var o: [(String, JSONValue)] = [("action", act["do"] ?? .null)]
        for k in ["ref", "text", "enter", "key"] { if let v = act[k] { o.append((k, v)) } }
        if act["do"]?.string == "scroll" { o.append(("text", act["to"] ?? .string("down"))) }
        if check { o.append(("check", .bool(true))) }
        let js = try script().act.replacingOccurrences(of: "__A__", with: JSONValue.object(o).text)
        return try await ask(js, try current())
    }

    func check(_ act: JSONValue) async throws -> String? {
        let what = act["do"]?.string ?? ""
        if what == "type" && act["enter"]?.bool != true { return nil }
        let c = try await run(act, check: true)
        // `loose`: Enter in a writing box with no form, which sends it on many sites
        guard c["risky"]?.bool == true || c["loose"]?.bool == true else { return nil }
        let name = c["what"]?.string ?? "", it = name.isEmpty ? "this" : name
        switch what {
        case "type": return "Type “\(act["text"]?.string ?? "")” and send it with Enter (\(it))"
        case "press": return "Press \(act["key"]?.string ?? "") to send the form (\(it))"
        default: return "Press \(it)"
        }
    }

    func act(_ act: JSONValue) async throws {
        let what = act["do"]?.string ?? ""
        guard let p = page else { throw ClaudeError("No page is open.") }
        left = p.showStart ? "" : p.address
        opens = !["click", "type", "select", "press", "scroll"].contains(what)
        switch what {
        case "go", "search": try open(act, in: p)
        case "open":
            // a tab of its own; where there are no tabs, in place
            guard let t = p.tab, Device.isPhone || nav?.index(t) != nil else { try open(act, in: p); return }
            NotificationCenter.default.post(name: NavTabs.openWeb, object: nil, userInfo: ["url": try address(act), "from": t, "front": true])
            await moved(from: p)
        case "back":
            if p.canBack { p.web.goBack(); p.showStart = false } else { throw ClaudeError("There is no page to go back to.") }
        case "forward":
            if p.canForward { p.web.goForward(); p.showStart = false } else { throw ClaudeError("There is no page to go forward to.") }
        case "reload": _ = try current(); p.web.reload()
        case "tab": try await tab(act, from: p)
        case "close": try await close(act, from: p)
        default: _ = try await run(act, check: false)
        }
    }

    private func address(_ act: JSONValue) throws -> URL {
        guard let u = URL(string: act["url"]?.string ?? ""), ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { throw ClaudeError("That isn't a web address.") }
        return u
    }
    private func open(_ act: JSONValue, in p: BrowserModel) throws { p.open(try address(act)) }

    // MARK: tabs (the iPad's, NexusTabs.swift; the iPhone's, PhoneWebTabs.swift)

    /// the window's tabs the page is in (nil on the iPhone)
    private var nav: NavTabs? { page?.tab.flatMap { NavTabs.holding($0) } }
    private func webTabs() -> [UUID] {
        if Device.isPhone { return PhoneWebTabs.shared.ids }
        guard let nav, let here = page?.tab, nav.index(here) != nil else { return [] }
        return nav.list.filter { $0.id == here || ($0.top == .browser && $0.board == nil) }.map(\.id)
    }
    private func number(_ id: UUID) -> Int {
        if let n = numbers[id] { return n }
        let n = (numbers.values.max() ?? 0) + 1
        numbers[id] = n
        return n
    }

    func tabs() -> [JSONValue] {
        func row(_ n: Int, _ m: BrowserModel?, _ front: Bool) -> JSONValue {
            let bare = m == nil || m?.showStart == true
            return .object([("n", .number(Double(n))), ("title", .string(bare ? "Start page" : m?.title ?? "")), ("url", .string(bare ? "" : m?.address ?? "")), ("last", .bool(front))])
        }
        let all = webTabs()
        if all.isEmpty { return page.map { [row(1, $0, true)] } ?? [] }
        return all.map { row(number($0), BrowserModel.peek($0), $0 == page?.tab) }
    }

    func front() -> String { page?.tab?.uuidString ?? "" }

    private func tab(_ act: JSONValue, from p: BrowserModel) async throws {
        let to = act["to"]?.string ?? ""
        let all = webTabs()
        if to == "new" {
            guard let t = p.tab, !all.isEmpty else { p.showStart = true; return }
            NotificationCenter.default.post(name: NavTabs.steer, object: nil, userInfo: ["new": t])
            await moved(from: p)
            return
        }
        let id: UUID
        if let n = act["n"]?.number {
            if all.isEmpty && n == 1 { return }
            guard let t = all.first(where: { number($0) == Int(n) }) else { throw ClaudeError("That tab isn't open any more.") }
            id = t
        } else {
            guard all.count > 1, let i = all.firstIndex(where: { $0 == p.tab }) else { throw ClaudeError("There is no other tab.") }
            id = all[(i + (to == "next" ? 1 : all.count - 1)) % all.count]
        }
        if id == p.tab { return }
        NotificationCenter.default.post(name: NavTabs.steer, object: nil, userInfo: ["show": id])
        await moved(from: p)
    }

    private func close(_ act: JSONValue, from p: BrowserModel) async throws {
        let all = webTabs()
        // the only page: the start page instead
        if all.count < 2 { p.showStart = true; return }
        var gone = p.tab
        if let n = act["n"]?.number {
            guard let t = all.first(where: { number($0) == Int(n) }) else { throw ClaudeError("That tab isn't open any more.") }
            gone = t
        }
        guard let gone, let i = all.firstIndex(where: { $0 == gone }) else { return }
        // another web page takes its place, not whatever tab he was on before
        if gone == p.tab {
            NotificationCenter.default.post(name: NavTabs.steer, object: nil, userInfo: ["show": all[i > 0 ? i - 1 : 1]])
            await moved(from: p)
        }
        NotificationCenter.default.post(name: NavTabs.steer, object: nil, userInfo: ["close": gone])
    }

    /// Waits for the window to show another tab, and moves to it.
    private func moved(from p: BrowserModel) async {
        let t0 = Date()
        while on, page === p, Date().timeIntervalSince(t0) < 2 {
            if Device.isPhone {
                if PhoneWebTabs.shared.active != p.tab { page = PhoneWebTabs.shared.page; break }
            } else if let a = nav?.active, a != p.tab, nav?.tab(a)?.top == .browser { page = BrowserModel.page(a); break }
            try? await Task.sleep(for: .milliseconds(60))
        }
        left = ""
    }

    /// Whether the page can be used yet, and where it is (nothing is numbered here: the numbers Claude has must stay the ones it saw).
    private static let readyJS = "JSON.stringify({ ready: document.readyState !== 'loading' && !!document.body && !!document.querySelector('a[href], button, input, textarea, [role=button]'), url: location.href })"

    func settle() async {
        let t0 = Date()
        try? await Task.sleep(for: .milliseconds(opens ? 150 : 350))
        while on, let p = page, !p.showStart, Date().timeIntervalSince(t0) < 5 {
            if let v = try? await ask(Self.readyJS, p), v["ready"]?.bool == true {
                let moved = v["url"]?.string != left
                // (a reload, or an address that stays the same, shows no change)
                if moved || (!p.web.isLoading && (!opens || Date().timeIntervalSince(t0) > 1.2)) { return }
            }
            try? await Task.sleep(for: .milliseconds(120))
        }
    }
}

/// Claude for the voice: one conversation with Haiku, its reply handed on a line at a time as it streams. In plan mode every turn starts
/// Claude Code on the computer through the hub first (ClaudeClient.plan), which plain steps never wait for.
@MainActor
private final class WebMind: VoiceMind {
    private var history: [ClaudeMessage] = []
    private var session: String?
    private var running: Task<ClaudeReply, Error>?
    private lazy var system = (try? SharedBackend.shared.call("webVoicePrompt", folder: AppServices.store.folder))?["system"]?.string ?? ""

    func turn(_ text: String, line: @MainActor (String) async -> Void) async throws {
        history.append(.user(text))
        let req = ClaudeRequest(model: "haiku", system: system, messages: history, maxTokens: 800, sessionId: session)
        let (pieces, feed) = AsyncStream<String>.makeStream()
        let task = Task<ClaudeReply, Error> {
            defer { feed.finish() }
            if WebVoiceDemo.active { return await WebVoiceDemo.reply(text) { feed.yield($0) } }
            return try await ClaudeClient.shared.stream(req) { feed.yield($0) }
        }
        running = task
        defer { running = nil }
        var lines = VoiceLoop.Lines()
        for await p in pieces { for l in lines.add(p) { await line(l) } }
        let r = try await task.value
        if !r.stopped, let l = lines.last() { await line(l) }
        // (a session cut off part way on the computer doesn't hold the turn: the next one starts over)
        if r.stopped && r.mode == .plan { throw CancellationError() }
        let said = r.text.trimmingCharacters(in: .whitespacesAndNewlines)
        history.append(.assistant(said.isEmpty ? "wait" : said))
        session = r.sessionId
    }

    func cancel() { running?.cancel() }
    func renew() { history = []; session = nil }
}

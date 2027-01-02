import SwiftUI
import UIKit
import NexusCore

/// What Nexus Live asks the window in front to do (WindowRouter.live).
enum LiveAsk: Equatable {
    case screen(Screen), tab(String, SubjectPage.Tab), back
    /// only tell Claude what is on screen
    case looking
}

/// Nexus Live on the iPad and iPhone (Dec 23 2026, Roadmap i653ligi), as the laptop's: the microphone stays on over every screen in a small
/// pill, he talks while he works, and it does what he says. "Open planner" and "go back" happen as he says them, matched to Go anywhere's
/// places with no Claude; everything else goes to the Claude conversation at each pause (or at "go", with "Wait until I say go" on), whose
/// steps, cards and Undo are its own. The answer is read aloud while the microphone rests. In the Browser the page takes over (WebVoice:
/// it uses the page as he speaks) and Live comes back when he leaves it. Hearing listens, NexusCore's LiveLoop decides.
/// It stops when Nexus goes to the background: the microphone never stays on unseen. Nothing it does sends anything to anyone.
/// `-NexusLiveDemo` (with -NexusClaudeDemo) stands in for the microphone in the UI check (LiveUITests).
@MainActor
@Observable
final class LiveSession: LiveHands {
    static let shared = LiveSession()
    static let demoActive = ProcessInfo.processInfo.arguments.contains("-NexusLiveDemo")

    private(set) var on = false
    /// The Browser's page has the microphone now (WebVoice, with its own strip).
    private(set) var onPage = false
    private(set) var reading = false
    /// The answer to what he said last, in plain words.
    private(set) var reply = ""
    private(set) var note = ""
    private(set) var problem = ""
    /// Said and not sent yet (waiting for "go", or for Claude to finish).
    private(set) var held = ""
    /// "Wait until I say go" (the laptop's Settings › Voice), kept per device.
    private(set) var waitForGo: Bool = UserDefaults.standard.bool(forKey: "live.waitForGo")
    let hearing = Hearing()

    @ObservationIgnored private var loop: LiveLoop?
    /// The window he started it in: its places are what "open …" means.
    @ObservationIgnored private weak var store: NexusStore?
    /// The cards and steps from before Live: "accept" and "undo that" never mean those.
    @ObservationIgnored private var before: Set<UUID> = []
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var reader: Task<Void, Never>?
    @ObservationIgnored private var fade: Task<Void, Never>?
    @ObservationIgnored private var demo: Task<Void, Never>?
    @ObservationIgnored private var background: NSObjectProtocol?

    var claude: ClaudeConversation { ClaudeChatSession.shared.conversation("main") }
    private var mine: [ChatItem] { claude.items.filter { !before.contains($0.id) } }
    /// The changes of this Live waiting for his yes.
    var waiting: [ChatItem] { claude.busy ? [] : mine.filter(\.waits) }
    /// The last thing Claude did in this Live, while it can be taken back.
    var did: ChatItem? {
        let done = mine.last { ($0.kind == .did || $0.kind == .change) && $0.state != .pending }
        return done?.state == .accepted ? done : nil
    }

    // MARK: on and off

    func toggle(_ store: NexusStore) {
        if on { stop() } else { Task { await start(store) } }
    }

    func start(_ store: NexusStore) async {
        guard !on else { return }
        if TalkSession.shared.phase != .off { TalkSession.shared.stop() }
        StudyWalkSession.shared.end()
        self.store = store
        on = true
        reply = ""; note = ""; problem = ""; held = ""
        before = Set(claude.items.map(\.id))
        WindowRouter.shared.live = .looking
        let l = LiveLoop(rules: { cmd, args in try? SharedBackend.shared.call(cmd, args, folder: AppServices.store.folder) }, hands: self)
        l.waitForGo = waitForGo
        if let w = UserDefaults.standard.string(forKey: "talk.words") { l.sendWords = w }
        l.note = { [weak self] t in self?.say(t) }
        loop = l
        hearing.onTake = { [weak self] t in self?.heard(t) }
        hearing.onGone = { [weak self] why in self?.stop(); self?.problem = why ?? "" }
        if background == nil {
            background = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { LiveSession.shared.stop() }
            }
        }
        // a page is in front already: it takes what he says
        if let m = WebVoice.shared.inFront { toPage(m); return }
        await listen()
        guard on, !onPage else { return }
        watchTurns()
        if Self.demoActive { runDemo() }
    }

    private func listen() async {
        if let why = await hearing.start(quiet: Self.demoActive) { stop(); problem = why; return }
        // (stopped, or the Browser opened, while iOS asked him)
        if !on || onPage { hearing.stop() }
    }

    /// The microphone off. What was said and not sent goes into the Claude box, to send or edit.
    func stop() {
        guard on else { return }
        on = false
        let page = onPage
        onPage = false
        watch?.cancel(); demo?.cancel(); fade?.cancel()
        hearing.stop()
        hush()
        let left = loop?.leftOver() ?? ""
        loop = nil
        if !left.isEmpty { claude.draft = left }
        held = ""; reply = ""; note = ""
        if page { WebVoice.shared.stop() }
    }

    func clearProblem() { problem = "" }

    func setWaitForGo(_ wait: Bool) {
        waitForGo = wait
        loop?.waitForGo = wait
        UserDefaults.standard.set(wait, forKey: "live.waitForGo")
    }

    // MARK: the Browser (WebVoice)

    /// A web page came to the front while Live is on: it hears him now.
    func toPage(_ m: BrowserModel) {
        guard on, !onPage else { return }
        onPage = true
        watch?.cancel()
        hush()
        hearing.stop()
        Task {
            await WebVoice.shared.start(m)
            // (he left the page while it started: the microphone never stays on unseen)
            if WebVoice.shared.inFront == nil { WebVoice.shared.stop(leaving: true) }
        }
    }

    /// The page's voice stopped: with Live (`leaving` false, he stopped it), or because he left the Browser, and Live hears him again.
    func pageDone(leaving: Bool) {
        guard on, onPage else { return }
        if !leaving { onPage = false; stop(); return }
        onPage = false
        Task {
            await listen()
            if on && !onPage { watchTurns() }
        }
    }

    // MARK: what he says

    private func heard(_ t: HearingWords.Take) {
        if !t.text.isEmpty { reply = ""; problem = "" }
        loop?.hear(t)
        held = loop?.held.joined(separator: " ") ?? ""
    }

    private func say(_ t: String) {
        note = t
        fade?.cancel()
        fade = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self?.note = "" }
        }
        UIAccessibility.post(notification: .announcement, argument: t)
    }

    /// Send, in the pill, for what waits for "go".
    func sendNow() { loop?.go(); held = loop?.held.joined(separator: " ") ?? "" }

    // MARK: LiveHands

    var isWaiting: Bool { !waiting.isEmpty }
    var isReading: Bool { reading }

    func open(_ name: String) -> Bool {
        guard let store else { return false }
        let places = (GoAnywhereSheet.places(store) + GoAnywhereSheet.subjects(store)).filter { $0.id != "p:whats-new" }
        guard let i = LivePlace.pick(name, among: places.map(\.title)) else { return false }
        switch places[i].act {
        case .screen(let s): WindowRouter.shared.live = .screen(s)
        case .subjectTab(let id, let t): WindowRouter.shared.live = .tab(id, t)
        default: return false
        }
        return true
    }

    /// Words that name a place of Nexus's, said over a web page (WebVoice): opened; false when they don't.
    func place(_ text: String) -> Bool {
        let v = try? SharedBackend.shared.call("webVoiceCut", [("text", .string(text)), ("end", .bool(true)), ("place", .string("nexus"))], folder: AppServices.store.folder)
        guard let l = v?["phrases"]?.array, l.count == 1, l[0]["act"]?["do"]?.string == "place", let name = l[0]["act"]?["name"]?.string else { return false }
        return open(name)
    }

    func back() { WindowRouter.shared.live = .back }

    func send(_ text: String) -> Bool {
        let c = claude
        if c.busy { return false }
        reply = ""
        c.send(text)
        return true
    }

    func answer(allow: Bool, all: Bool) {
        let pick = all ? waiting : Array(waiting.prefix(1))
        for it in pick { if allow { claude.accept(it.id) } else { claude.reject(it.id) } }
        if !pick.isEmpty { say((allow ? "Accepted" : "Rejected") + (pick.count > 1 ? " all \(pick.count)" : "")) }
    }

    func halt() -> Bool {
        hush()
        guard claude.busy else { return false }
        claude.stop()
        return true
    }

    func undo() -> Bool {
        guard !claude.busy, let it = did else { return false }
        claude.undo(it.id)
        return true
    }

    func end() { stop() }

    // MARK: Claude's turn, and its answer read aloud

    private func watchTurns() {
        watch?.cancel()
        watch = Task { @MainActor [weak self] in
            var wasBusy = self?.claude.busy ?? false
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled, self.on, !self.onPage else { return }
                let busy = self.claude.busy
                if wasBusy && !busy { self.answered() }
                wasBusy = busy
            }
        }
    }

    private func answered() {
        // what he said while it answered goes first; its answer is in the conversation
        loop?.free()
        held = loop?.held.joined(separator: " ") ?? ""
        if claude.busy { return }
        // (only words after his last message: a turn that failed or was stopped has none)
        let since = claude.items.lastIndex { $0.kind == .user }.map { claude.items[($0 + 1)...] } ?? []
        // (a secret from the Wallet isn't said aloud)
        let words = claude.hidden.cover(since.last { $0.kind == .claude }?.text ?? "")
        if let bad = since.last, bad.kind == .note { problem = bad.text }
        let v = words.isEmpty ? nil : try? SharedBackend.shared.call("talkSpeakable", [("text", .string(words))], folder: AppServices.store.folder)
        var lines = (v?["lines"]?.array ?? []).compactMap { $0.string }
        reply = lines.joined(separator: " ")
        if let first = waiting.first { lines.append("Claude wants to \(TalkSession.describe(first, count: waiting.count)). Accept or reject?") }
        if TalkSession.shared.speak && !lines.isEmpty { read(lines) } else if !reply.isEmpty { UIAccessibility.post(notification: .announcement, argument: reply) }
    }

    private func read(_ lines: [String]) {
        hush()
        reader = Task { @MainActor [weak self] in
            // once he has finished what he is saying
            while let self, !Task.isCancelled, self.on, !self.hearing.quiet { try? await Task.sleep(for: .milliseconds(100)) }
            // (what he said may have started another turn: its answer is read instead)
            guard let self, !Task.isCancelled, self.on, !self.claude.busy else { return }
            self.hearing.rest()
            self.reading = true
            if Self.demoActive { try? await Task.sleep(for: .milliseconds(1200)) } else {
                for l in lines where !Task.isCancelled { await Speaker.shared.say(l) }
                if !Task.isCancelled { await Speaker.shared.untilDone() }
            }
            // (`hush` has put a stopped reading away itself)
            guard !Task.isCancelled else { return }
            self.reader = nil
            self.reading = false
            self.hearing.resume()
        }
    }

    /// Stops reading aloud and listens again.
    func hush() {
        reader?.cancel()
        reader = nil
        guard reading else { return }
        Speaker.shared.stop()
        reading = false
        hearing.resume()
    }

    // MARK: the UI check

    private func runDemo() {
        demo = Task { @MainActor [weak self] in
            // (Apple's text goes on in one run: the second sentence comes after the first)
            var run: [String] = []
            let said: [(Int, String)] = [(1200, "Open planner and show me my tasks"), (3000, "What should I file from my Inbox?")]
            for (wait, text) in said {
                try? await Task.sleep(for: .milliseconds(wait))
                for w in text.split(separator: " ") {
                    if Task.isCancelled { return }
                    run.append(String(w))
                    self?.hearing.heard(run.joined(separator: " "))
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
        }
    }
}

/// The pill at the window's foot while Live is on: his words as he says them, what it is doing, the answer, a change waiting for his yes,
/// and Stop. Over every screen but a web page, which has its own strip (WebVoiceStrip).
struct LivePill: View {
    @Environment(NexusStore.self) private var store
    private var l: LiveSession { LiveSession.shared }

    var body: some View {
        Group {
            if l.on && !l.onPage { pill } else if !l.on && !l.problem.isEmpty { trouble } else if StudyWalkPill.shows { glass { StudyWalkPill() } }
        }
        .frame(maxWidth: 480)
        .padding(.horizontal, 16)
        // over the iPhone's + and timer, and over the Undo bar when it shows
        .modifier(AboveUndoBar(rest: Device.isPhone ? 84 : 20, lifted: Device.isPhone ? 150 : 84))
        .animation(.snappy, value: l.on)
        .animation(.snappy, value: StudyWalkPill.shows)
    }

    private func glass<C: View>(@ViewBuilder _ inside: () -> C) -> some View {
        inside()
            .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 8)
            .glassLayer(RoundedRectangle(cornerRadius: 24, style: .continuous), solid: Kit.page)
            .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var pill: some View {
        glass { lines }
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let first = l.waiting.first { asks(first) } else if !l.reply.isEmpty { answered }
            HStack(spacing: 10) {
                Image(systemName: l.reading ? "speaker.wave.2.fill" : "waveform")
                    .foregroundStyle(l.reading ? Theme.claude : Color.red)
                    .symbolEffect(.pulse, isActive: !l.reading)
                    .accessibilityHidden(true)
                words.frame(maxWidth: .infinity, alignment: .leading)
                if l.reading {
                    Button("Stop reading") { l.hush() }.font(.nx(.footnote, .semibold)).accessibilityIdentifier("live-hush")
                } else if !l.held.isEmpty {
                    Button("Send") { l.sendNow() }.font(.nx(.footnote, .semibold)).disabled(l.claude.busy).accessibilityIdentifier("live-send")
                }
                menu
                Button { l.stop() } label: { Image(systemName: "stop.fill").frame(width: 32, height: 32).contentShape(Rectangle()) }
                    .accessibilityLabel("Stop Nexus Live").accessibilityIdentifier("live-stop")
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var words: some View {
        let settled = l.hearing.settled, loose = l.hearing.loose
        VStack(alignment: .leading, spacing: 2) {
            if !l.hearing.quiet {
                (Text(settled + (settled.isEmpty || loose.isEmpty ? "" : " ")).foregroundStyle(Kit.ink) + Text(loose).foregroundStyle(Kit.muted))
                    .lineLimit(2).truncationMode(.head)
                    .accessibilityIdentifier("live-words")
            } else {
                Text(doing).foregroundStyle(Kit.muted).lineLimit(2).accessibilityIdentifier("live-doing")
            }
        }
        .font(.nx(.subheadline))
    }

    private var doing: String {
        if !l.note.isEmpty { return l.note }
        if l.reading { return "Reading the answer" }
        if l.claude.busy { return l.claude.status ?? "Thinking" }
        if !l.problem.isEmpty { return l.problem }
        if !l.held.isEmpty { return l.waitForGo ? "“\(l.held)” Say go to send" : l.held }
        if !l.waiting.isEmpty { return "Say accept or reject" }
        return "Listening"
    }

    private var menu: some View {
        Menu {
            Toggle("Read answers aloud", isOn: Binding(get: { TalkSession.shared.speak }, set: { TalkSession.shared.setSpeak($0); if !$0 { l.hush() } }))
            Toggle("Wait until I say go", isOn: Binding(get: { l.waitForGo }, set: { l.setWaitForGo($0) }))
            Button { openClaude() } label: { Label("Open the conversation", systemImage: "sparkles") }
        } label: {
            Image(systemName: "ellipsis").frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .foregroundStyle(Kit.muted)
        .accessibilityLabel("Nexus Live options").accessibilityIdentifier("live-menu")
    }

    private func asks(_ it: ChatItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button { openClaude() } label: {
                Text("Claude wants to \(TalkSession.describe(it, count: l.waiting.count))")
                    .font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading).lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain).accessibilityHint("Opens the conversation").accessibilityIdentifier("live-asks")
            Button("Reject") { l.answer(allow: false, all: false) }.buttonStyle(.bordered).accessibilityIdentifier("live-reject")
            Button("Accept") { l.answer(allow: true, all: false) }.buttonStyle(.borderedProminent).tint(Theme.accent).accessibilityIdentifier("live-accept")
        }
        .controlSize(.small)
        .padding(.top, 6).padding(.trailing, 8)
    }

    private var answered: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button { openClaude() } label: {
                Text(l.reply).font(.nx(.subheadline)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading).lineLimit(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain).accessibilityHint("Opens the conversation").accessibilityIdentifier("live-answer")
            if l.did != nil {
                Button("Undo") { _ = l.undo() }.font(.nx(.footnote, .semibold)).buttonStyle(.plain).foregroundStyle(Theme.accent).accessibilityIdentifier("live-undo")
            }
        }
        .padding(.top, 6).padding(.trailing, 8)
    }

    /// Why it isn't listening (no microphone allowed, no recogniser): said once, gone with a tap.
    private var trouble: some View {
        Button { l.clearProblem() } label: {
            Text(l.problem).font(.nx(.footnote)).foregroundStyle(Theme.late).multilineTextAlignment(.leading).padding(.horizontal, 16).padding(.vertical, 10)
        }
        .buttonStyle(.plain)
        .glassLayer(RoundedRectangle(cornerRadius: 18, style: .continuous), solid: Kit.page)
        .accessibilityIdentifier("live-problem")
    }

    private func openClaude() {
        l.hush()
        ClaudeChatSession.open()
    }
}

/// Starts and stops Live, at the end of the iPad's tab row (the iPhone has it in the +'s hold menu, both in Go anywhere).
struct LiveButton: View {
    @Environment(NexusStore.self) private var store

    var body: some View {
        if store.snapshot.isDataFolder {
            let on = LiveSession.shared.on
            Button { LiveSession.shared.toggle(store) } label: { Image(systemName: "waveform").frame(width: 32, height: 30).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(on ? Color.red : Kit.muted)
                .accessibilityLabel(on ? "Stop Nexus Live" : "Nexus Live: talk while you work").accessibilityIdentifier("live-button")
        }
    }
}

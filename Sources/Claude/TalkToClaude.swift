import SwiftUI
import NexusCore

/// Talk to Claude (the laptop's `voice/talk.ts` and `claude/Talk.tsx`): talk freely and Claude gets it all when you say "go". The
/// microphone stays on; each stretch of speech (what comes between two pauses) is written down on this device by the tutor's
/// Listener (Apple's on-device recogniser), and what it means is TalkWords's (the laptop's talkwords.ts): words for the message,
/// "go" (send, reply, over) on its own, which sends everything said so far to the main conversation as if typed, "scratch that",
/// "start over" or "stop listening". The answer is read aloud with the tutor's voice (Settings › Voice; off on the strip) while the
/// microphone rests, so Claude never hears itself; while Claude is still working you can already talk about the next thing. What was
/// said and not sent when talking stops goes into the box. With -NexusClaudeDemo the stretches are fed in (no microphone, no voice).
@MainActor
@Observable
final class TalkSession {
    static let shared = TalkSession()
    enum Phase { case off, starting, listening, answering, speaking }

    private(set) var phase: Phase = .off
    /// what has been said for the next message, a stretch a line
    private(set) var parts: [String] = []
    /// what the recogniser has of the stretch being said
    private(set) var hearing = ""
    private(set) var problem: String?
    var speak: Bool = UserDefaults.standard.object(forKey: "talk.speak") as? Bool ?? true {
        didSet { UserDefaults.standard.set(speak, forKey: "talk.speak"); if !speak { Speaker.shared.stop() } }
    }

    @ObservationIgnored private var listener: Listener?
    @ObservationIgnored private var pause: Task<Void, Never>?
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var demo: Task<Void, Never>?
    /// a message waiting for Claude to finish the one before
    @ObservationIgnored private var waiting: String?
    /// a stretch ends after this much quiet
    static let quiet: Duration = .milliseconds(1300)
    static let demoStretches: [(Int, String)] = [(900, "What's due this week"), (1400, "and what should I start tonight?"), (1400, "Go.")]

    var on: Bool { phase != .off }
    private var convo: ClaudeConversation { ClaudeChatSession.shared.conversation("main") }

    func toggle() { if on { stop() } else { Task { await start() } } }

    func start() async {
        guard phase == .off else { return }
        phase = .starting
        problem = nil
        parts = []
        if !ClaudeDemo.active, let why = await Listener.ask() {
            problem = why
            phase = .off
            return
        }
        ClaudeChatSession.open(conversation: "main")
        listen()
        if ClaudeDemo.active { feedDemo() }
    }

    /// Talking off: what was said and not sent goes into the box.
    func stop() {
        demo?.cancel(); demo = nil
        pause?.cancel(); pause = nil
        listener?.cancel(); listener = nil
        Speaker.shared.stop()
        let left = TalkWords.join(parts + [hearing])
        if !left.isEmpty { convo.draft = TalkWords.join([convo.draft, left]) }
        parts = []
        hearing = ""
        phase = .off
    }

    func sendNow() { stretchEnded(); send("") }
    func scratchLast() { if !parts.isEmpty { parts.removeLast() } }
    func clear() { parts = []; hearing = "" }
    func stopReading() { Speaker.shared.stop() }

    // MARK: listening

    private func listen() {
        guard !ClaudeDemo.active else { if phase != .answering { phase = .listening }; return }
        let l = Listener()
        l.onPartial = { [weak self] text in self?.heard(text) }
        if let why = l.start() { problem = why; phase = .off; return }
        listener = l
        if phase != .answering { phase = .listening }
    }

    private func heard(_ text: String) {
        hearing = text
        pause?.cancel()
        pause = Task { [weak self] in
            try? await Task.sleep(for: Self.quiet)
            guard !Task.isCancelled, let self else { return }
            self.stretchEnded()
            // a fresh recogniser for the next stretch, so each one is read whole
            self.listener?.cancel()
            self.listener = nil
            if self.phase != .off && self.phase != .speaking { self.listen() }
        }
    }

    private func stretchEnded() {
        let text = hearing
        hearing = ""
        switch TalkWords.read(text) {
        case .words(let w): if !w.isEmpty { parts.append(w) }
        case .send(let rest): send(rest)
        case .scratch: scratchLast()
        case .clear: clear()
        case .stop: stop()
        }
    }

    private func feedDemo() {
        demo = Task { [weak self] in
            for (wait, words) in Self.demoStretches {
                try? await Task.sleep(for: .milliseconds(wait))
                guard let self, !Task.isCancelled else { return }
                self.hearing = words
                self.stretchEnded()
            }
        }
    }

    // MARK: sending and the answer

    private func send(_ rest: String) {
        let message = TalkWords.join(parts + [rest])
        parts = []
        guard !message.isEmpty else { return }
        if convo.busy { waiting = TalkWords.join([waiting ?? "", message]); return }
        convo.send(message)
        phase = .answering
        follow()
    }

    /// waits for Claude's answer, reads it aloud with the microphone resting, then listens on (and sends what waited meanwhile)
    private func follow() {
        watch?.cancel()
        watch = Task { [weak self] in
            while let self, self.convo.busy, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(300)) }
            guard let self, !Task.isCancelled, self.phase != .off else { return }
            let answer = self.convo.items.last { $0.kind == .claude }?.text ?? ""
            let words = TalkWords.speakable(answer)
            if self.speak && !ClaudeDemo.active && !words.isEmpty {
                self.phase = .speaking
                self.pause?.cancel()
                self.listener?.cancel(); self.listener = nil
                self.hearing = ""
                await Speaker.shared.say(words, lang: Voices.language(of: words))
                guard self.phase != .off else { return }
            }
            self.phase = .listening
            if self.listener == nil { self.listen() }
            if let next = self.waiting { self.waiting = nil; self.send(next) }
        }
    }

    var doing: String {
        switch phase {
        case .off: return ""
        case .starting: return "Starting…"
        case .listening: return parts.isEmpty && hearing.isEmpty ? "Listening. Say \"go\" to send" : "Listening. Say \"go\" to send it"
        case .answering: return "Claude is answering. Say the next thing"
        case .speaking: return "Reading the answer aloud"
        }
    }
}

/// The strip over the box while talking: what it is doing, what you have said so far, Send now, Scratch last, Clear, the answer
/// read aloud on or off, Stop reading and Stop talking (the laptop's Talk.tsx).
struct TalkStrip: View {
    @State private var talk = TalkSession.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: talk.phase == .speaking ? "speaker.wave.2.fill" : "waveform")
                    .foregroundStyle(Theme.claude).symbolEffect(.variableColor.iterative, isActive: talk.phase == .listening)
                Text(talk.doing).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                    .accessibilityIdentifier("talk-doing")
                Spacer()
                Button { talk.speak.toggle() } label: { Image(systemName: talk.speak ? "speaker.wave.2" : "speaker.slash") }
                    .accessibilityLabel(talk.speak ? "Don't read answers aloud" : "Read answers aloud")
                    .accessibilityIdentifier("talk-speak")
                if talk.phase == .speaking {
                    Button("Stop reading") { talk.stopReading() }.font(.nx(.caption, .semibold)).accessibilityIdentifier("talk-stop-reading")
                }
                Button { talk.stop() } label: { Label("Stop talking", systemImage: "mic.slash.fill").labelStyle(.iconOnly) }
                    .tint(Theme.late)
                    .accessibilityLabel("Stop talking")
                    .accessibilityIdentifier("talk-stop")
            }
            .buttonStyle(.borderless)
            ForEach(Array(talk.parts.enumerated()), id: \.offset) { _, p in
                Text(p).font(.nx(.callout)).foregroundStyle(Kit.ink).accessibilityIdentifier("talk-part")
            }
            if !talk.hearing.isEmpty { Text(talk.hearing).font(.nx(.callout)).foregroundStyle(.secondary) }
            if !talk.parts.isEmpty {
                HStack(spacing: 14) {
                    Button("Send now") { talk.sendNow() }.font(.nx(.caption, .semibold)).accessibilityIdentifier("talk-send")
                    Button("Scratch last") { talk.scratchLast() }.font(.nx(.caption)).accessibilityIdentifier("talk-scratch")
                    Button("Clear") { talk.clear() }.font(.nx(.caption)).accessibilityIdentifier("talk-clear")
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.claude.opacity(0.08))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("talk-strip")
    }
}

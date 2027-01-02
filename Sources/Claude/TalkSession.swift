import Foundation
import SwiftUI
import NexusCore

/// Talk to Claude on the iPad and iPhone (Roadmap n02tlk03), as on the laptop: the microphone stays on, you talk freely, and
/// "go" said on its own after a pause sends everything said so far to the Claude conversation. The words are written down by the
/// iPad's own recogniser, on the device (Listener, the tutor's), rather than through the hub to the laptop's Whisper: no sound
/// leaves the iPad and it works away from home (nexus docs/decisions.md 2026-12-06). What a stretch means (send, "scratch that",
/// "start over", "stop listening", "accept" / "reject" while a change waits, "stop" while it reads) is the laptop's own rule, the
/// shared backend's `talkRead` (nexus desktop/backend talk.rs). A stretch is what was said between two pauses of 0.9 s.
/// The answer is read aloud (Speaker, the tutor's voice) while the microphone rests; a change Claude proposes is read out, and
/// "accept" or "reject" said alone answers it ("accept all" answers every one).
/// `-NexusTalkDemo` (with -NexusClaudeDemo) stands in for the microphone in the UI check: it says a question, "go", then "accept all".
@MainActor
@Observable
final class TalkSession {
    static let shared = TalkSession()
    static let demoActive = ProcessInfo.processInfo.arguments.contains("-NexusTalkDemo")

    enum Phase: String { case off, listening, answering, reading }
    var phase: Phase = .off
    /// The stretches said since the last send.
    var parts: [String] = []
    /// A change Claude proposed, in a few words ("change inbox.yaml"), while one waits.
    var waiting = ""
    var note = ""
    var error = ""
    /// Answers read aloud (kept between runs).
    var speak: Bool = UserDefaults.standard.object(forKey: "talk.speak") as? Bool ?? true
    /// The conversation it talks to ("main", or "apps").
    private(set) var key = "main"

    @ObservationIgnored private var listener: Listener?
    @ObservationIgnored private var heardText = ""
    @ObservationIgnored private var used = 0
    @ObservationIgnored private var pause: Task<Void, Never>?
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var demo: Task<Void, Never>?
    @ObservationIgnored private var gen = 0

    /// The send words (the laptop's Settings › Voice default).
    var words: String { UserDefaults.standard.string(forKey: "talk.words") ?? "go, send, send it, reply, over" }
    var firstWord: String { words.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? "go" }
    private var conversation: ClaudeConversation { ClaudeChatSession.shared.conversation(key) }

    /// What the strip says it is doing.
    var doing: String {
        if !waiting.isEmpty && phase != .reading { return "Claude wants to \(waiting). Say “accept” or “reject”" }
        switch phase {
        case .off: return ""
        case .answering: return "Answering. Say the next thing"
        case .reading: return "Reading the answer"
        case .listening: return parts.isEmpty ? "Listening. Talk, then say “\(firstWord)”" : "Listening. Say “\(firstWord)” to send"
        }
    }

    func toggle(_ key: String = "main") {
        if phase != .off { stop(); return }
        Task { await start(key) }
    }

    func start(_ key: String) async {
        guard phase == .off else { return }
        // (one thing has the microphone at a time: the Browser's voice, WebVoice)
        LiveSession.shared.stop()
        WebVoice.shared.stop()
        StudyWalkSession.shared.end()
        self.key = key
        gen += 1
        parts = []; waiting = ""; note = ""; error = ""
        if !Self.demoActive, let why = await Listener.ask() { error = why; return }
        phase = .listening
        watchTurns()
        if Self.demoActive { runDemo(); return }
        listenAgain()
    }

    /// Talking off: the microphone off; what was said and not sent goes into the box, to send or edit.
    func stop() {
        gen += 1
        pause?.cancel(); watch?.cancel(); demo?.cancel()
        listener?.cancel(); listener = nil
        if phase == .reading { Speaker.shared.stop() }
        let left = parts.joined(separator: " ")
        if !left.isEmpty { conversation.draft = left }
        parts = []; waiting = ""; note = ""
        phase = .off
    }

    func setSpeak(_ on: Bool) {
        speak = on
        UserDefaults.standard.set(on, forKey: "talk.speak")
    }

    func scratch() { if !parts.isEmpty { parts.removeLast() } }
    func clear() { parts = [] }

    // MARK: the microphone

    private func listenAgain() {
        listener?.cancel()
        heardText = ""
        used = 0
        let l = Listener()
        l.onPartial = { [weak self] all in self?.partial(all) }
        l.onTaken = { [weak self] in self?.stop() }
        if let why = l.start() { error = why; listener = nil; return }
        listener = l
    }

    private func partial(_ all: String) {
        heardText = all
        pause?.cancel()
        let g = gen
        pause = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard let self, !Task.isCancelled, g == self.gen else { return }
            self.takeStretch()
        }
    }

    /// What was said since the last pause, as one stretch.
    private func takeStretch() {
        let n = heardText.count
        guard n > used else { return }
        let from = heardText.index(heardText.startIndex, offsetBy: used)
        let stretch = String(heardText[from...]).trimmingCharacters(in: .whitespacesAndNewlines)
        used = n
        if stretch.isEmpty { return }
        act(stretch)
    }

    // MARK: what a stretch means

    func act(_ text: String) {
        let c = conversation
        let isWaiting = c.pendingCount > 0 && !c.busy
        let said = read(text, waiting: isWaiting)
        let kind = said["kind"]?.string ?? "words"
        if kind == "answer" { answer(allow: said["allow"]?.bool ?? false, all: said["all"]?.bool ?? false); return }
        if kind == "hush" { stopReading(); return }
        if kind == "scratch" { scratch(); note = "Took out the last part"; return }
        if kind == "clear" { clear(); note = "Cleared: start again"; return }
        if kind == "stop" { stop(); return }
        if kind == "send" {
            let rest = said["rest"]?.string ?? ""
            if !rest.isEmpty { parts.append(rest) }
            sendNow()
            return
        }
        let t = said["text"]?.string ?? text
        if !t.isEmpty { parts.append(t); note = "" }
    }

    private func read(_ text: String, waiting: Bool) -> JSONValue {
        let args: [(String, JSONValue)] = [("text", .string(text)), ("words", .string(words)), ("waiting", .bool(waiting)), ("reading", .bool(phase == .reading))]
        if let v = try? SharedBackend.shared.call("talkRead", args, folder: AppServices.store.folder) { return v }
        return .object([("kind", .string("words")), ("text", .string(text))])
    }

    /// Everything said so far, to Claude (the send word, or Send now).
    func sendNow() {
        let text = parts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { note = "Nothing to send yet: say what you want, then “\(firstWord)”"; return }
        let c = conversation
        if c.busy { note = "Claude is still answering: say it again when it's done"; return }
        parts = []
        note = ""
        waiting = ""
        c.send(text)
        phase = .answering
    }

    /// "accept" / "reject" said alone: the first change waiting, or every one.
    private func answer(allow: Bool, all: Bool) {
        let c = conversation
        let pending = c.items.filter(\.waits)
        let pick = all ? pending : Array(pending.prefix(1))
        for it in pick {
            if allow { c.accept(it.id) } else { c.reject(it.id) }
        }
        if pick.isEmpty { note = "Nothing is waiting"; return }
        let word = allow ? "Accepted" : "Rejected"
        note = pick.count > 1 ? "\(word) all \(pick.count)" : word
        let left = c.items.filter(\.waits)
        waiting = left.first.map { Self.describe($0, count: left.count) } ?? ""
    }

    /// A change in a few words, as it is said aloud.
    static func describe(_ it: ChatItem, count: Int) -> String {
        if it.kind == .did {
            let what = it.text.prefix(1).lowercased() + it.text.dropFirst()
            return count > 1 ? "\(what) and \(count - 1) more" : what
        }
        let name = (it.path ?? "a file").split(separator: "/").last.map(String.init) ?? "a file"
        let verb = it.isNew ? "make" : "change"
        return count > 1 ? "\(verb) \(name) and \(count - 1) more" : "\(verb) \(name)"
    }

    // MARK: Claude's turn

    /// Watches the conversation: when a turn ends, its answer is read aloud, then a change it proposed.
    private func watchTurns() {
        watch?.cancel()
        let g = gen
        watch = Task { @MainActor [weak self] in
            var wasBusy = false
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(300))
                guard let self, g == self.gen, self.phase != .off else { return }
                let c = self.conversation
                if c.busy {
                    wasBusy = true
                    if self.phase == .listening { self.phase = .answering }
                    continue
                }
                if wasBusy {
                    wasBusy = false
                    await self.turnEnded(c, g)
                }
            }
        }
    }

    private func turnEnded(_ c: ClaudeConversation, _ g: Int) async {
        // (a secret from the Wallet isn't said aloud)
        let answer = c.hidden.cover(c.items.last { $0.kind == .claude }?.text ?? "")
        let pending = c.items.filter(\.waits)
        var out = speak ? answer : ""
        if let first = pending.first {
            waiting = Self.describe(first, count: pending.count)
            if speak { out += "\n\nClaude wants to \(waiting). Accept or reject?" }
        }
        if !out.isEmpty { await readAloud(out, g) }
        if g == gen && phase != .off { phase = .listening }
    }

    private func readAloud(_ text: String, _ g: Int) async {
        let v = try? SharedBackend.shared.call("talkSpeakable", [("text", .string(text))], folder: AppServices.store.folder)
        let lines: [String] = (v?["lines"]?.array ?? []).compactMap { $0.string }
        if lines.isEmpty { return }
        // the microphone rests while it reads, so Claude never hears itself
        pause?.cancel()
        listener?.cancel(); listener = nil
        phase = .reading
        if Self.demoActive {
            try? await Task.sleep(for: .milliseconds(1500))
        } else {
            for l in lines {
                guard g == gen, phase == .reading else { break }
                await Speaker.shared.say(l)
            }
            if g == gen && phase == .reading { await Speaker.shared.untilDone() }
        }
        guard g == gen, phase == .reading else { return }
        phase = .listening
        if !Self.demoActive { listenAgain() }
    }

    /// Stop reading: the answer stays in the conversation, listening starts again.
    func stopReading() {
        guard phase == .reading else { return }
        Speaker.shared.stop()
        phase = .listening
        if !Self.demoActive { listenAgain() }
    }

    // MARK: the UI check

    private func runDemo() {
        let g = gen
        demo = Task { @MainActor [weak self] in
            let said: [(Int, String)] = [(1200, "What should I file from my Inbox?"), (1500, "Go.")]
            for (wait, words) in said {
                try? await Task.sleep(for: .milliseconds(wait))
                guard let self, g == self.gen, !Task.isCancelled else { return }
                self.act(words)
            }
            // the change cards come with the answer: "accept all" once they are read out
            for _ in 0..<120 {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, g == self.gen else { return }
                if !self.waiting.isEmpty && self.phase == .listening { break }
            }
            try? await Task.sleep(for: .milliseconds(2500))
            guard let self, g == self.gen, !Task.isCancelled else { return }
            self.act("Accept all.")
        }
    }
}

/// The strip over the conversation's box while talking: what it is doing, what you have said so far, Send now, Scratch last, Clear,
/// read aloud on or off, Stop reading and Stop talking.
struct TalkStrip: View {
    var conversation: String = "main"
    private var t: TalkSession { TalkSession.shared }

    var body: some View {
        let s = t
        if s.phase != .off && s.key == conversation {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: s.phase == .reading ? "speaker.wave.2.fill" : "mic.fill")
                        .foregroundStyle(s.phase == .listening ? Color.red : Theme.claude)
                        .symbolEffect(.pulse, isActive: s.phase == .listening)
                    Text(s.doing).font(.nx(.subheadline, .semibold)).accessibilityIdentifier("talk-doing")
                    Button { s.setSpeak(!s.speak) } label: { Image(systemName: s.speak ? "speaker.wave.2" : "speaker.slash") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(s.speak ? "Answers read aloud" : "Answers not read aloud")
                        .accessibilityIdentifier("talk-speak")
                    Button { s.stop() } label: { Image(systemName: "mic.slash") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Stop talking")
                        .accessibilityIdentifier("talk-stop")
                    // (the buttons stay by the words: at the column's right edge the floating feedback button lay over Stop)
                    Spacer(minLength: 0)
                }
                if !s.note.isEmpty {
                    Text(s.note).font(.nx(.caption)).foregroundStyle(.secondary).accessibilityIdentifier("talk-note")
                }
                if !s.parts.isEmpty {
                    Text(s.parts.joined(separator: "\n")).font(.nx(.body)).lineLimit(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("talk-said")
                }
                HStack(spacing: 10) {
                    if s.phase == .reading {
                        Button("Stop reading") { s.stopReading() }.font(.nx(.caption, .semibold)).accessibilityIdentifier("talk-stop-reading")
                    } else {
                        Button("Send now") { s.sendNow() }.font(.nx(.caption, .semibold)).disabled(s.parts.isEmpty).accessibilityIdentifier("talk-send")
                    }
                    Button("Scratch last") { s.scratch() }.font(.nx(.caption)).disabled(s.parts.isEmpty).accessibilityIdentifier("talk-scratch")
                    Button("Clear") { s.clear() }.font(.nx(.caption)).disabled(s.parts.isEmpty).accessibilityIdentifier("talk-clear")
                    Spacer(minLength: 0)
                }
                .buttonStyle(.borderless)
            }
            .padding(10)
            .background(Theme.claude.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        } else if !s.error.isEmpty && s.key == conversation {
            Text(s.error).font(.nx(.caption)).foregroundStyle(Theme.late).accessibilityIdentifier("talk-error")
        }
    }
}

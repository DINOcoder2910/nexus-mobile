import SwiftUI
import NexusCore

/// Oral practice › Speak live on the iPad and iPhone, the laptop's Oral › Live (Oral.tsx LiveTab): say something in Spanish (Apple's
/// speech recognition, in Spanish) or type it, and each piece is checked as you go by the laptop's backend running here
/// (`spanishLiveStart`, `spanishLiveSay`: Haiku, its mistakes kept, one you put right in a later piece marked fixed, the mistakes
/// counted in the month's log). Every session is the same file as the laptop's (study/spanish/live/), so either one lists it.
struct OralLivePage: View {
    let workstreamId: String
    @Environment(NexusStore.self) private var store
    @State private var path = ""
    @State private var session: JSONValue?
    @State private var past: [JSONValue] = []
    @State private var draft = ""
    @State private var listening = false
    @State private var busy = false
    @State private var problem = ""
    @State private var listener = Listener()
    /// Keep listening: on until its button, leaving, or three minutes of silence; the pieces cut meanwhile wait their turn
    @State private var keeping: Task<Void, Never>?
    @State private var waiting: [String] = []
    @State private var hearing = ""
    @Environment(\.scenePhase) private var scene

    var body: some View {
        List {
            Section {
                if pieces.isEmpty {
                    Text("Say something in Spanish, one thing at a time, the way you would say it. Each piece is checked as you go; put a mistake right in your next piece and it is marked fixed.")
                        .font(.nx(.callout)).foregroundStyle(.secondary)
                }
                ForEach(Array(pieces.enumerated()), id: \.offset) { i, p in
                    piece(i, p)
                }
                if busy { HStack { ProgressView(); Text("Checking…").foregroundStyle(.secondary) } }
                if !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle").font(.nx(.callout)).foregroundStyle(Theme.late) }
            } header: {
                Text(path.isEmpty ? "New session" : "This session").textCase(nil)
            }
            Section {
                TextField("Or type it in Spanish", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.sentences)
                    .accessibilityIdentifier("oral-live-in")
                HStack(spacing: 12) {
                    Button { speak() } label: { Label(listening ? "Stop and check" : "Speak", systemImage: listening ? "stop.circle.fill" : "mic.fill") }
                        .buttonStyle(.borderedProminent)
                        .tint(listening ? Theme.late : Theme.accent)
                        .disabled(busy || keeping != nil)
                        .accessibilityIdentifier("oral-live-speak")
                    Spacer()
                    Button("Check") { check(draft, spoken: false) }
                        .buttonStyle(.bordered)
                        .disabled(busy || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("oral-live-check")
                }
                Button { if keeping == nil { keepListening() } else { stopKeeping(sendRest: true) } } label: {
                    Label(keeping == nil ? "Keep listening" : "Stop listening", systemImage: keeping == nil ? "waveform.badge.mic" : "stop.circle.fill")
                }
                .disabled(listening)
                .foregroundStyle(keeping == nil ? Theme.accent : Theme.late)
                .accessibilityIdentifier("oral-live-keep")
                if keeping != nil {
                    Text(hearing.isEmpty ? "Listening. Talk, and pause when a thought is finished: each piece is checked by itself." : hearing)
                        .font(.nx(.callout)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("oral-live-hearing")
                }
                if !path.isEmpty {
                    Button("New session") { path = ""; session = nil; problem = "" }
                        .accessibilityIdentifier("oral-live-new")
                }
            } footer: {
                Text("Speak listens in Spanish on this device, one piece at a time. Keep listening goes on hands free until you stop it, leave, or say nothing for three minutes. The sessions are the laptop's too (Oral › Live).")
            }
            if !past.isEmpty {
                Section("Past sessions") {
                    ForEach(Array(past.prefix(20).enumerated()), id: \.offset) { _, r in
                        Button { openSession(r["path"]?.string ?? "") } label: { pastRow(r) }
                            .accessibilityIdentifier("oral-live-row")
                    }
                }
            }
        }
        .navigationTitle("Speak live")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadPast() }
        .onDisappear { stopKeeping(sendRest: false); if listening { listener.cancel(); listening = false } }
        .onChange(of: scene) { _, now in if now == .background { stopKeeping(sendRest: true) } }
    }

    private var pieces: [JSONValue] { session?["pieces"]?.array ?? [] }
    private var marks: [JSONValue] { session?["marks"]?.array ?? [] }

    private func piece(_ i: Int, _ p: JSONValue) -> some View {
        let text = p["text"]?.string ?? ""
        let mine = Self.marksOf(marks, piece: i)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if p["spoken"]?.bool == true { Image(systemName: "mic").font(.caption).foregroundStyle(.secondary) }
                Text(Self.marked(text, mine)).font(.nx(.body))
            }
            ForEach(Array(mine.enumerated()), id: \.offset) { _, m in
                markLine(m)
            }
        }
        .padding(.vertical, 2)
    }

    private func markLine(_ m: JSONValue) -> some View {
        let fixed = m["fixed"]?.number != nil
        let said = m["said"]?.string ?? ""
        let right = m["right"]?.string ?? ""
        let why = m["why"]?.string ?? ""
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: fixed ? "checkmark.circle.fill" : "exclamationmark.circle").foregroundStyle(fixed ? Theme.accent : Theme.late)
            Text(said).strikethrough()
            Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
            Text(right).bold()
            if !why.isEmpty { Text(why).foregroundStyle(.secondary) }
            if fixed { Text("fixed").foregroundStyle(Theme.accent) }
        }
        .font(.nx(.callout))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(fixed ? "oral-live-fixed" : "oral-live-mark")
    }

    static func marksOf(_ all: [JSONValue], piece: Int) -> [JSONValue] {
        var out: [JSONValue] = []
        for m in all {
            let n: Double = m["piece"]?.number ?? -1
            if Int(n) == piece { out.append(m) }
        }
        return out
    }

    /// the piece with each mistake's words in red (the first place each is found)
    static func marked(_ text: String, _ ms: [JSONValue]) -> AttributedString {
        var a = AttributedString(text)
        for m in ms {
            let said = m["said"]?.string ?? ""
            if said.isEmpty { continue }
            if let r = a.range(of: said) { a[r].swiftUI.foregroundColor = Theme.late }
        }
        return a
    }

    private func pastRow(_ r: JSONValue) -> some View {
        let started = r["started"]?.string ?? ""
        let n = Int(r["pieces"]?.number ?? 0)
        let ms = Int(r["mistakes"]?.number ?? 0)
        let fx = Int(r["fixed"]?.number ?? 0)
        let line: String = Self.pastLine(n, ms, fx)
        let when: String = String(started.prefix(16)).replacingOccurrences(of: "T", with: " ")
        let title: String = (r["title"]?.string ?? "Speaking practice") + " · " + when
        return VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.nx(.callout)).foregroundStyle(Color.primary)
            Text(line).font(.nx(.caption)).foregroundStyle(.secondary)
        }
    }

    static func pastLine(_ pieces: Int, _ mistakes: Int, _ fixed: Int) -> String {
        let said: String = "\(pieces) " + (pieces == 1 ? "piece" : "pieces")
        if mistakes == 0 { return said + " · no mistakes" }
        let open: Int = mistakes - fixed
        var out: String = said + " · \(open) to fix"
        if fixed > 0 { out += " · \(fixed) fixed" }
        return out
    }

    // MARK: the backend

    static func call(_ cmd: String, _ args: [(String, JSONValue)], folder: URL) async throws -> JSONValue {
        try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
    }

    static func job(_ cmd: String, _ args: [(String, JSONValue)], folder: URL) async throws -> JSONValue {
        try await Task.detached(priority: .userInitiated) { try await SharedBackend.shared.job(cmd, args, folder: folder) }.value
    }

    private func loadPast() async {
        let folder = store.folder
        let id = workstreamId
        let v = try? await Self.call("spanishLive", [("id", .string(id))], folder: folder)
        past = v?["sessions"]?.array ?? []
    }

    private func openSession(_ p: String) {
        guard !p.isEmpty else { return }
        let folder = store.folder
        let id = workstreamId
        Task {
            do {
                let v = try await Self.call("spanishLiveOne", [("id", .string(id)), ("path", .string(p))], folder: folder)
                session = v
                path = p
                problem = ""
            } catch { problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription }
        }
    }

    private func check(_ raw: String, spoken: Bool) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        BackendClaude.install()
        if !spoken { draft = "" }
        busy = true
        problem = ""
        let folder = store.folder
        let id = workstreamId
        let known = path
        Task {
            do {
                var p = known
                if p.isEmpty {
                    let s = try await Self.call("spanishLiveStart", [("id", .string(id)), ("where", .string("practice"))], folder: folder)
                    p = s["session"]?["path"]?.string ?? ""
                    path = p
                }
                let q = p
                let v = try await Self.job("spanishLiveSay", [("id", .string(id)), ("path", .string(q)), ("text", .string(text)), ("spoken", .bool(spoken))], folder: folder)
                session = v["session"]
                store.didWrite(touched: [q])
                await loadPast()
            } catch {
                problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
                if !spoken { draft = text }
            }
            busy = false
            if !waiting.isEmpty { check(waiting.removeFirst(), spoken: true) }
        }
    }

    /// A piece heard while another is being checked waits for it.
    private func hand(_ words: String) {
        let t = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if busy { waiting.append(t) } else { check(t, spoken: true) }
    }

    private func keepListening() {
        Task {
            if let why = await Listener.ask() { problem = why; return }
            guard keeping == nil, !listening else { return }
            listener.locale = Locale(identifier: "es-ES")
            if let why = listener.start() { problem = why; return }
            problem = ""
            hearing = ""
            listener.onPartial = { hearing = $0 }
            keeping = Task {
                var rule = KeepListening(now: Date().timeIntervalSince1970)
                var last = ""
                var revived: Double = 0
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(200))
                    if Task.isCancelled { return }
                    let now = Date().timeIntervalSince1970
                    if hearing != last { last = hearing; rule.heard(last, now: now) }
                    switch rule.ask(now: now) {
                    case .wait:
                        // a recogniser that gave up in a long silence is started again
                        if hearing.isEmpty, !listener.hearing, now - revived > 2 { revived = now; _ = listener.cut() }
                    case .cut:
                        let words = listener.cut()
                        hearing = ""
                        last = ""
                        hand(words)
                    case .stop:
                        stopKeeping(sendRest: false)
                        problem = "Nothing was said for three minutes, so it stopped listening."
                        return
                    }
                }
            }
        }
    }

    private func stopKeeping(sendRest: Bool) {
        guard let k = keeping else { return }
        k.cancel()
        keeping = nil
        hearing = ""
        listener.onPartial = nil
        if sendRest {
            Task { hand(await listener.stop()) }
        } else {
            listener.cancel()
        }
    }

    private func speak() {
        if listening {
            listening = false
            Task {
                let words = await listener.stop()
                if words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { problem = "Nothing was heard. Tap Speak and talk in Spanish." } else { check(words, spoken: true) }
            }
            return
        }
        Task {
            if let why = await Listener.ask() { problem = why; return }
            listener.locale = Locale(identifier: "es-ES")
            if let why = listener.start() { problem = why; return }
            problem = ""
            listening = true
        }
    }
}

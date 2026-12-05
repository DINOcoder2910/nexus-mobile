import SwiftUI
import AVFoundation
import NexusCore

/// A practice oral with the examiner, on the iPad and iPhone as on the laptop (its Oral page's practice oral, OralRun.tsx): two
/// pictures from the themes your units covered (or a conversation only), the prep with its countdown and up to ten bullet points,
/// Part 1 (the presentation), Part 2 (questions on the picture) and Part 3 (another theme). The examiner asks in Spanish with the
/// iPad's Spanish voice, each question written by Haiku from what you said (your teacher's questions when the settings say so;
/// Nexus's own when no model answers). Every answer is its own recording beside oral.yaml, written after each answer, and this
/// device's speech recognition writes down what you said. At the end the laptop's marking (`oralMark`, Opus, by the criteria and
/// your teacher's standard) runs here through the backend. The laptop's ears (how you said it, sounds and pauses) are not here.
/// The pure half is NexusCore's OralRun.
@MainActor
@Observable
final class OralPracticeRun {
    enum Phase: Equatable { case loading, setup, prep, part(Int), marking, marked, failed(String) }
    var phase: Phase = .loading { didSet { report() } }
    var kind = "full"
    var offered: [OralRun.Pic] = []
    var pic: OralRun.Pic?
    var theme = ""
    var other = ""
    var notes = ""
    var preset = OralRun.preset("missk")
    var mode = "exam"
    var source = "claude"
    var showText = true
    var questions: [OralRun.BankQ] = []
    var taught: [String] = []
    var covered: [(id: String, now: Bool)] = []
    var bank: [OralRun.Pic] = []
    var framework = ""
    var id = ""
    var started = ""
    var segments: [OralRun.Seg] = []
    var turns: [Int: [OralRun.Turn]] = [2: [], 3: []]
    var asked: [String] = []
    var q: OralRun.Q?
    var gloss = false
    var t0 = Date()
    var partStart = Date() { didSet { report() } }
    var answering = false
    var thinking: String?
    var warn: String?
    var total: Double?
    let mic = OralMic()
    @ObservationIgnored var skipPart = false

    let workstreamId: String
    init(workstreamId: String) { self.workstreamId = workstreamId }

    /// the run going on in each subject: the page takes it back when you come back to it (another place in between, Dec 5 2026)
    static var kept: [String: OralPracticeRun] = [:]
    /// the subject's run under way, or a new one
    static func take(_ workstreamId: String) -> OralPracticeRun {
        if let r = kept[workstreamId], r.live { return r }
        let r = OralPracticeRun(workstreamId: workstreamId)
        kept[workstreamId] = r
        return r
    }
    /// started and not yet marked
    var live: Bool {
        switch phase {
        case .prep, .part, .marking: return true
        default: return false
        }
    }
    /// the sidebar's Running now row (Common/RunningNow.swift)
    private func report() {
        let key = "oral:" + workstreamId
        guard live else { RunningNow.shared.clear(key); return }
        let label = kind == "full" ? "Spanish oral" : "Spanish conversation"
        var detail = "Conversation"
        var until: Date?
        var since: Date?
        switch phase {
        case .prep:
            detail = "Preparing"
            until = t0.addingTimeInterval(Double(preset.prep))
        case .part(let n):
            detail = n == 1 ? "Presentation" : "Conversation"
            since = partStart
        default:
            detail = "Being marked"
        }
        RunningNow.shared.put(.init(id: key, label: label, detail: detail, until: until, since: since, screen: .oralPage(workstreamId)))
    }

    var part: Int? { if case .part(let n) = phase { return n }; return nil }

    // MARK: setup

    func load(_ store: NexusStore) {
        let folder = store.folder, wid = workstreamId
        Task {
            do {
                let h = try await Task.detached { try SharedBackend.shared.call("oral", [("id", .string(wid))], folder: folder) }.value
                let st = h["settings"]
                preset = OralRun.preset(st?["preset"]?.string ?? "missk")
                mode = st?["mode"]?.string ?? "exam"
                showText = st?["showText"]?.bool ?? true
                covered = (h["covered"]?.array ?? []).map { (id: $0["id"]?.string ?? "", now: $0["now"]?.bool ?? false) }
                bank = (h["bank"]?.array ?? []).map { b in
                    OralRun.Pic(file: b["file"]?.string ?? "", path: b["path"]?.string ?? "", theme: b["theme"]?.string ?? "", topic: b["topic"]?.string ?? "",
                                label: b["label"]?.string ?? "", about: b["about"]?.string ?? "", uses: Int(b["uses"]?.number ?? 0), tagged: b["tagged"]?.bool ?? false)
                }
                questions = (h["questions"]?.array ?? []).map { x in
                    let p: String = x["part"]?.number.map { String(Int($0)) } ?? x["part"]?.string ?? "any"
                    return OralRun.BankQ(id: x["id"]?.string ?? "", text: x["text"]?.string ?? "", theme: x["theme"]?.string ?? "", part: p, source: x["source"]?.string ?? "teacher")
                }
                source = OralRun.sourceFor(st?["source"]?.string ?? "pick", teacherCount: questions.filter { $0.source == "teacher" }.count)
                taught = (h["taught"]?.array ?? []).compactMap(\.string)
                framework = h["frameworkText"]?.string ?? ""
                offered = OralRun.pickTwo(bank, covered: covered)
                if offered.isEmpty { offered = OralRun.pickTwo(bank, covered: []) }
                if offered.isEmpty { kind = "conversation" }
                choose(offered.first)
                phase = .setup
            } catch {
                phase = .failed((error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
            }
        }
    }

    func choose(_ p: OralRun.Pic?) {
        pic = kind == "full" ? p : nil
        theme = kind == "full" ? (p?.theme ?? "") : (covered.first { $0.now } ?? covered.first)?.id ?? "experiencias"
        other = OralRun.otherTheme(covered: covered.map(\.id), not: theme)
    }

    // MARK: the oral

    func begin(_ store: NexusStore) {
        if kind == "full" { phase = .prep; t0 = Date() } else { Task { await toPart(2, store) } }
    }

    func toPart(_ n: Int, _ store: NexusStore) async {
        if id.isEmpty {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
            started = f.string(from: Date())
            id = SpanishOral.oralId(started)
            let have = Set(OralLibrary.shared.home(workstreamId).orals.map(\.id))
            while have.contains(id) { id += "b" }
        }
        phase = .part(n); partStart = Date(); q = nil; gloss = false; skipPart = false
        save(store)
        if n == 1 {
            await say("Puedes empezar cuando quieras.")
            await startAnswer(nil)
            return
        }
        let intro = n == 2 ? (kind == "full" ? "Gracias. Ahora te voy a hacer unas preguntas sobre la foto." : "Vamos a hablar de \(SpanishOral.themeName(theme).lowercased()).")
                           : "Gracias. Ahora vamos a hablar de otro tema: \(SpanishOral.themeName(other).lowercased())."
        thinking = "The examiner is thinking…"
        await say(intro)
        await ask(await nextQuestion(n, followUp: false), store)
    }

    private func ask(_ next: OralRun.Q, _ store: NexusStore) async {
        guard part != nil else { return }
        thinking = nil
        q = next; gloss = false
        asked.append(next.from.isEmpty ? next.q : next.from)
        await say(next.q)
        await startAnswer(next)
    }

    private func startAnswer(_ q: OralRun.Q?) async {
        if let why = await mic.start() { warn = why; return }
        answering = true
    }

    /// The answer is over: its recording kept and written down, then the next question or the next part.
    func endAnswer(_ store: NexusStore, w: Workstream) async {
        guard answering, let n = part else { return }
        let ms = Int(mic.seconds * 1000)
        answering = false
        guard let tmp = mic.stop() else { return }
        let file = OralRun.file(part: n, n: segments.filter { $0.part == n }.count + 1)
        let dest = OralLibrary.shared.url(store, w, "orals/\(id)/\(file)")
        do {
            try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: tmp, to: dest)
        } catch { warn = "The recording could not be saved: \(error.localizedDescription)" }
        thinking = "Writing down what you said…"
        let heard = await hear(dest)
        segments.append(OralRun.Seg(part: n, file: file, ms: ms, q: q?.q ?? "", by: q?.by ?? "", heard: heard))
        if n > 1 { turns[n, default: []].append(.init(q: q?.q ?? "", a: heard)) }
        save(store)
        thinking = nil
        guard part == n else { return }
        let el = Date().timeIntervalSince(partStart)
        if n == 1 {
            if mode == "exam" && el < Double(preset.p1.min) { warn = "The presentation lasted \(OralMic.time(el)): the oral expects at least \(OralMic.time(Double(preset.p1.min)))." }
            await toPart(2, store); return
        }
        if el >= Double(preset.part(n).min) || skipPart {
            if n == 2 { await toPart(3, store) } else { await finish(store, w: w) }
            return
        }
        thinking = "The examiner is thinking…"
        await ask(await nextQuestion(n, followUp: !heard.isEmpty), store)
    }

    /// "Next part": after the answer under way, or now when none is.
    func nextPart(_ store: NexusStore, w: Workstream) async {
        if answering { skipPart = true; await endAnswer(store, w: w); return }
        guard let n = part else { return }
        if n == 1 { await toPart(2, store) } else if n == 2 { await toPart(3, store) } else { await finish(store, w: w) }
    }

    private func nextQuestion(_ n: Int, followUp: Bool) async -> OralRun.Q {
        let t = n == 2 ? theme : other
        let qs = OralRun.questionsFor(questions, theme: t, part: n)
        if source == "teacher" && !followUp, let tq = OralRun.teacherQuestion(qs, theme: t, part: n, asked: asked) { return tq }
        let prompt = OralRun.questionPrompt(part: n, picture: kind == "full" ? pic : nil, theme: theme, otherTheme: other,
                                            presentation: segments.first { $0.part == 1 }?.heard ?? "", turns: turns[n] ?? [], questions: qs,
                                            source: source, taught: taught, followUp: followUp)
        do {
            let (reply, _) = try await BackendClaude.ask(system: OralRun.examinerSystem, content: [.text(prompt)], model: "haiku", maxTokens: 400)
            if let q = OralRun.readQuestion(OralRun.jsonIn(reply), questions: qs), !asked.contains(q.q) { return q }
        } catch { warn = "The examiner could not write a question: \((error as? ClaudeError)?.message ?? error.localizedDescription)" }
        return OralRun.fallbackQuestion(part: n, theme: t, asked: asked)
    }

    private func hear(_ url: URL) async -> String {
        if SpanishDemo.active { return segments.isEmpty ? "En la foto hay una familia en la playa. Hace sol y están contentos." : "Me gusta mucho porque es divertido." }
        do {
            let t = try await Transcriber.transcribe(url, locale: Locale(identifier: "es-ES"))
            return t.segments.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            warn = "This \(UIDevice.current.model) could not write down that answer: \(error.localizedDescription)"
            return ""
        }
    }

    private func say(_ text: String) async {
        guard !SpanishDemo.active else { return }
        await Speaker.shared.say(text, lang: "es")
        await Speaker.shared.untilDone()
    }

    func quit(_ store: NexusStore, w: Workstream) async {
        mic.cancel(); answering = false
        Speaker.shared.stop()
        if segments.isEmpty { phase = .setup; id = ""; return }
        await finish(store, w: w)
    }

    // MARK: saving and marking

    private func save(_ store: NexusStore) {
        guard !id.isEmpty else { return }
        let text = OralRun.oralYAML(id: id, kind: kind, preset: preset.id, mode: mode, started: started, image: pic?.file ?? "", theme: theme, otherTheme: other,
                                    offered: offered.map(\.file), notes: notes, source: source, segments: segments, device: UIDevice.current.model)
        do {
            try SharedBackend.shared.call("oralWrite", [("id", .string(workstreamId)), ("path", .string("orals/\(id)/oral.yaml")), ("text", .string(text))], folder: store.folder)
        } catch { warn = "oral.yaml could not be saved: \((error as? SharedBackend.Failure)?.description ?? error.localizedDescription)" }
    }

    func finish(_ store: NexusStore, w: Workstream) async {
        guard phase != .marking else { return }
        Speaker.shared.stop()
        phase = .marking
        thinking = nil
        save(store)
        await say("Muchas gracias. Hemos terminado.")
        do {
            let g = try await OralMarkCard.mark(store, workstreamId: workstreamId, oralId: id)
            total = g["total"]?.number
            phase = .marked
        } catch {
            phase = .failed("Your oral is saved, but the marking failed: \((error as? SharedBackend.Failure)?.description ?? error.localizedDescription). Open it from the list to try again.")
        }
        OralLibrary.shared.load(store, w)
    }
}

struct OralPracticePage: View {
    let workstreamId: String
    @Environment(NexusStore.self) private var store
    @State private var run: OralPracticeRun
    var lib: OralLibrary { .shared }

    init(workstreamId: String) {
        self.workstreamId = workstreamId
        _run = State(initialValue: OralPracticeRun.take(workstreamId))
    }

    var body: some View {
        Group {
            if let w = store.workstream(workstreamId) {
                ScrollView { content(w).padding(16).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity) }
                    .background(Color(.systemGroupedBackground))
            } else {
                EmptyNote(title: "This workstream is gone", icon: "questionmark.folder")
            }
        }
        .navigationTitle("Practice oral")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { BackendClaude.install(); if run.phase == .loading { run.load(store) } }
        // a run under way keeps going while you look elsewhere (the sidebar's Running now row brings you back)
        .onDisappear { if run.answering && !run.live { run.mic.cancel() } }
    }

    @ViewBuilder
    private func content(_ w: Workstream) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            switch run.phase {
            case .loading: ProgressView().frame(maxWidth: .infinity)
            case .setup: setup(w)
            case .prep: prep(w)
            case .part(let n): partView(n, w)
            case .marking:
                card {
                    HStack(spacing: 10) { ProgressView(); Text("Claude is marking your oral by the four criteria and your teacher's standard (about a minute)…").font(.nx(.callout)) }
                }
                .accessibilityIdentifier("oral-practice-marking")
            case .marked:
                card {
                    Text("Marked: \(OralRowView.mark(run.total))/\(SpanishOral.maxOf(run.kind))").font(.nx(.title3, .semibold))
                    NavigationLink { OralDetail(workstreamId: workstreamId, oralId: run.id) } label: { Label("See the marks and feedback", systemImage: "doc.text.magnifyingglass") }
                        .accessibilityIdentifier("oral-practice-open")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("oral-practice-marked")
            case .failed(let why):
                card { Text(why).font(.nx(.callout)).foregroundStyle(Theme.late) }
            }
            if let warn = run.warn { Text(warn).font(.nx(.caption)).foregroundStyle(Theme.soon) }
        }
    }

    // MARK: phases

    private func setup(_ w: Workstream) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Kind", selection: Binding(get: { run.kind }, set: { run.kind = $0; run.choose(run.offered.first) })) {
                Text("Full oral").tag("full")
                Text("Conversation").tag("conversation")
            }
            .pickerStyle(.segmented)
            .disabled(run.offered.isEmpty)
            .accessibilityIdentifier("oral-practice-kind")
            if run.kind == "full" {
                Text("As in the oral, two pictures from different themes: pick one. Its label is what the examiner shows you.").font(.nx(.callout)).foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    ForEach(run.offered) { p in
                        Button { run.choose(p) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                OralPicture(url: lib.url(store, w, "images/" + p.file)).frame(height: 150).frame(maxWidth: .infinity).clipped()
                                Text(OralRun.label(p)).font(.nx(.caption, .semibold)).lineLimit(2)
                            }
                            .padding(8)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(run.pic == p ? Theme.accent : .clear, lineWidth: 3))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("oral-practice-pic")
                    }
                }
            } else {
                Text(run.offered.isEmpty ? "No pictures with a theme yet (add and tag them on the laptop's Oral page), so this is a conversation: Part 2 on \(SpanishOral.themeName(run.theme)), Part 3 on \(SpanishOral.themeName(run.other))."
                                         : "Parts 2 and 3 only, no picture: \(SpanishOral.themeName(run.theme)), then \(SpanishOral.themeName(run.other)).")
                    .font(.nx(.callout)).foregroundStyle(.secondary)
            }
            let P = run.preset
            Text("\(P.label): \(run.kind == "full" ? "prep \(P.prep / 60) min, Part 1 \(OralMic.time(Double(P.p1.min)))–\(OralMic.time(Double(P.p1.max))), " : "")Part 2 \(OralMic.time(Double(P.p2.min)))–\(OralMic.time(Double(P.p2.max))), Part 3 \(OralMic.time(Double(P.p3.min)))–\(OralMic.time(Double(P.p3.max))). The examiner speaks Spanish; each answer is recorded, written down here and marked by Claude at the end.")
                .font(.nx(.caption)).foregroundStyle(.secondary)
            Button { run.begin(store) } label: { Label(run.kind == "full" ? "Start the prep" : "Start the conversation", systemImage: "play.fill").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .disabled(!lib.canWrite(store) || (run.kind == "full" && run.pic == nil))
                .accessibilityIdentifier("oral-practice-start")
        }
    }

    private func prep(_ w: Workstream) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let p = run.pic {
                OralPicture(url: lib.url(store, w, "images/" + p.file)).frame(maxWidth: .infinity).frame(height: 260).clipped().clipShape(RoundedRectangle(cornerRadius: 10))
                Text(OralRun.label(p)).font(.nx(.headline))
            }
            TimelineView(.periodic(from: run.t0, by: 1)) { ctx in
                let left = Double(run.preset.prep) - ctx.date.timeIntervalSince(run.t0)
                Text(left > 0 ? "Prep: \(OralMic.time(left)) left" : "Prep time is up").font(.nx(.title3, .semibold)).monospacedDigit()
                    .foregroundStyle(left > 60 ? Theme.accent : Theme.late)
            }
            let bullets = run.notes.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
            Text("Your notes: up to \(OralRun.notesMax) bullet points (\(bullets)/\(OralRun.notesMax))").font(.nx(.caption, .semibold)).foregroundStyle(bullets > OralRun.notesMax ? Theme.late : .secondary)
            TextEditor(text: Binding(get: { run.notes }, set: { run.notes = $0 }))
                .font(.system(.callout, design: .monospaced))
                .frame(minHeight: 160)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityIdentifier("oral-practice-notes")
            if !run.framework.isEmpty {
                DisclosureGroup("The presentation framework") { Text(run.framework).font(.nx(.caption)).frame(maxWidth: .infinity, alignment: .leading) }.font(.nx(.callout))
            }
            Button { Task { await run.toPart(1, store) } } label: { Label("Start Part 1: the presentation", systemImage: "mic.fill").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("oral-practice-part1")
        }
    }

    private func partView(_ n: Int, _ w: Workstream) -> some View {
        let range = run.preset.part(n)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(n == 1 ? "Part 1 · the presentation" : n == 2 ? (run.kind == "full" ? "Part 2 · the picture" : "Part 2 · \(SpanishOral.themeName(run.theme))") : "Part 3 · \(SpanishOral.themeName(run.other))")
                    .font(.nx(.headline))
                Spacer()
                TimelineView(.periodic(from: run.partStart, by: 1)) { ctx in
                    let el = ctx.date.timeIntervalSince(run.partStart)
                    Text("\(OralMic.time(el)) of \(OralMic.time(Double(range.min)))–\(OralMic.time(Double(range.max)))").monospacedDigit().font(.nx(.callout))
                        .foregroundStyle(el > Double(range.max) ? Theme.late : el >= Double(range.min) ? Theme.accent : .secondary)
                }
            }
            if let p = run.pic, n < 3 {
                OralPicture(url: lib.url(store, w, "images/" + p.file)).frame(maxWidth: .infinity).frame(height: 200).clipped().clipShape(RoundedRectangle(cornerRadius: 10))
            }
            if let q = run.q {
                card {
                    Text(run.showText || run.gloss ? q.q : "(listen)").font(.nx(.title3, .semibold)).accessibilityIdentifier("oral-practice-question")
                    if run.gloss && !q.gloss.isEmpty { Text(q.gloss).font(.nx(.callout)).foregroundStyle(.secondary) }
                    if !run.gloss { Button(run.showText ? "English" : "Show it") { run.gloss = true }.font(.nx(.caption)) }
                }
            }
            if let t = run.thinking {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text(t).font(.nx(.callout)).foregroundStyle(.secondary) }
            } else if run.answering {
                Label("Recording your answer · \(OralMic.time(run.mic.seconds))", systemImage: "waveform").foregroundStyle(Theme.late).font(.nx(.callout)).monospacedDigit()
                Button { Task { await run.endAnswer(store, w: w) } } label: { Label("I've finished this answer", systemImage: "stop.fill").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("oral-practice-done")
            }
            HStack {
                Button(n == 3 ? "End the oral" : "Next part") { Task { await run.nextPart(store, w: w) } }
                    .buttonStyle(.bordered)
                    .disabled(run.thinking != nil)
                    .accessibilityIdentifier("oral-practice-next")
                Spacer()
                Button("Stop", role: .destructive) { Task { await run.quit(store, w: w) } }
                    .accessibilityIdentifier("oral-practice-stop")
            }
            let said = run.segments.filter { $0.part == n }
            if !said.isEmpty {
                Text("What you said").font(.nx(.caption, .semibold)).foregroundStyle(.secondary)
                ForEach(Array(said.enumerated()), id: \.offset) { _, s in
                    VStack(alignment: .leading, spacing: 2) {
                        if !s.q.isEmpty { Text(s.q).font(.nx(.caption)).foregroundStyle(Theme.claude) }
                        Text(s.heard.isEmpty ? "(nothing written down)" : s.heard).font(.nx(.callout))
                    }
                }
            }
        }
    }

    private func card<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) { c() }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// On one oral: Claude's marking when it has none yet (what was said is written down, by the laptop's ears or this device's), and
/// the feedback it wrote (feedback.md beside oral.yaml) to read.
struct OralMarkCard: View {
    let workstreamId: String
    let oral: SpanishOral.Oral
    let feedback: URL
    @Environment(NexusStore.self) private var store
    @State private var busy = false
    @State private var problem: String?

    /// `oralMark` (Opus) through the backend: the grade, saved into oral.yaml and feedback.md.
    @MainActor static func mark(_ store: NexusStore, workstreamId: String, oralId: String) async throws -> JSONValue {
        BackendClaude.install()
        let folder = store.folder
        let v = try await Task.detached {
            try await SharedBackend.shared.job("oralMark", [("id", .string(workstreamId)), ("oral", .string(oralId)), ("model", .string("opus"))], folder: folder)
        }.value
        return v["grade"] ?? .null
    }

    var canMark: Bool {
        oral.marks == nil && oral.waiting != "hear" && (oral.segments.contains { !$0.heard.isEmpty } || oral.turns.contains { $0.who == "me" })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if canMark {
                Button {
                    busy = true; problem = nil
                    Task {
                        do { _ = try await Self.mark(store, workstreamId: workstreamId, oralId: oral.id) }
                        catch { problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription }
                        busy = false
                        if let w = store.workstream(workstreamId) { OralLibrary.shared.load(store, w) }
                    }
                } label: {
                    if busy { HStack { ProgressView(); Text("Claude is marking it…") } } else { Label("Mark it with Claude", systemImage: "checkmark.seal") }
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy || !OralLibrary.shared.canWrite(store))
                .accessibilityIdentifier("oral-mark")
            }
            if let problem { Text(problem).font(.nx(.caption)).foregroundStyle(Theme.late) }
            if let text = try? String(contentsOf: feedback, encoding: .utf8), !text.isEmpty {
                NavigationLink { EnglishMdPage(title: "Feedback", text: text) } label: { Label("Claude's feedback", systemImage: "text.bubble") }
                    .accessibilityIdentifier("oral-feedback")
            }
        }
    }
}

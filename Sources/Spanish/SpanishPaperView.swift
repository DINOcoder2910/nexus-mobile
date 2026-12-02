import SwiftUI
import NexusCore

/// A practice Paper 1, as the laptop's Spanish › Writing › Practice paper (nexus desktop/src/screens/study/SpanishPaper.tsx): three
/// prompts for Task A and three for Task B drawn from prompts.yaml (SpanishPaper.draw: personal texts for A, professional and mass
/// media for B, the ones not written yet and the teacher's first), one picked for each, an hour on the clock for both, written in exam
/// conditions (no underlines, no guide, no SpanishDict) unless "Write with help" is on, then both marked at once out of 30: each piece
/// saved to writing/ with the paper's id, its mistakes added to the month's log. The paper in progress is kept on this device.
@MainActor
@Observable
final class SpanishPaperRun {
    struct Sitting: Codable, Equatable {
        var seed: UInt64
        /// the prompt picked for "A" and "B"
        var pick: [String: String] = [:]
        var text: [String: String] = [:]
        /// when the clock started (seconds since 1970), nil while picking
        var started: Double?
        var minutes = 60
        var help = false
    }
    struct Marked: Identifiable {
        var task: String
        var prompt: SpanishGrade.Prompt
        var grade: SpanishGrade.Grade
        var path: String
        var text: String
        var id: String { task }
    }

    let wsId: String
    var sitting: Sitting { didSet { save() } }
    var busy = false
    var asking = false
    var error = ""
    var marked: [Marked] = []
    var markedMinutes = 0

    init(wsId: String) {
        self.wsId = wsId
        // the demo (the UI check) starts each launch with no paper under way
        if !SpanishDemo.active, let d = UserDefaults.standard.data(forKey: Self.key(wsId)), let s = try? JSONDecoder().decode(Sitting.self, from: d) { sitting = s } else { sitting = Self.fresh() }
    }
    static func key(_ ws: String) -> String { "nexus.esPaper." + ws }
    static func fresh() -> Sitting { Sitting(seed: UInt64(Date().timeIntervalSince1970 * 1000) % 1_000_000_007) }
    private func save() {
        if sitting.started == nil && sitting.text.values.allSatisfy({ $0.isEmpty }) && sitting.pick.isEmpty { UserDefaults.standard.removeObject(forKey: Self.key(wsId)); return }
        if let d = try? JSONEncoder().encode(sitting) { UserDefaults.standard.set(d, forKey: Self.key(wsId)) }
    }
    func startOver() { marked = []; error = ""; sitting = Self.fresh() }
    /// seconds left (below 0 when over time), nil before the clock starts
    func left(_ now: Date = Date()) -> Double? { sitting.started.map { Double(sitting.minutes * 60) - (now.timeIntervalSince1970 - $0) } }
    static func clock(_ s: Double) -> String {
        let a = Int(abs(s).rounded())
        return (s < 0 ? "+" : "") + String(format: "%d:%02d", a / 60, a % 60)
    }

    /// Claude writes six practice prompts on the units covered, saved to prompts.yaml as Claude's.
    func askClaude(_ store: NexusStore) {
        guard !asking else { return }
        let lib = SpanishLibrary.shared, d = lib.data(wsId)
        let ask = SpanishPaper.promptsAsk(n: 6, prompts: d.prompts, units: Spanish.units, guides: d.guides, course: SpanishPaper.courseLine(d.status))
        asking = true; error = ""
        Task {
            do {
                let reply = try await SpanishClaude.once(model: SpanishModel.current, system: SpanishPaper.promptsSystem, prompt: ask, maxTokens: 3000, demo: { SpanishDemo.prompts() })
                let n = lib.addClaudePrompts(store, wsId, answer: SpanishCheck.jsonFrom(reply))
                if n == 0 { error = lib.problem ?? "Claude's answer had no prompts." } else { store.toast = .init(message: "Claude wrote \(n) practice prompts, marked as Claude's") }
            } catch { self.error = "Claude couldn't write prompts: " + error.localizedDescription }
            asking = false
        }
    }

    /// Hand it in: both tasks marked side by side, each saved with the paper's id, their mistakes in the month's log.
    func handIn(_ store: NexusStore) {
        let lib = SpanishLibrary.shared, d = lib.data(wsId)
        let tasks: [(String, SpanishGrade.Prompt, String)] = ["A", "B"].compactMap { t in
            guard let id = sitting.pick[t], let p = d.prompts.first(where: { $0.id == id }) else { return nil }
            let text = (sitting.text[t] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : (t, p, text)
        }
        guard !tasks.isEmpty, !busy else { return }
        let course = SpanishPaper.courseLine(d.status)
        let minutes = max(1, Int(((Date().timeIntervalSince1970 - (sitting.started ?? Date().timeIntervalSince1970)) / 60).rounded()))
        let at = SpanishLibrary.stamp()
        let paperId = Days.today() + " " + String(at.dropFirst(11).prefix(5)).replacingOccurrences(of: ":", with: "")
        busy = true; error = ""
        func mark(_ t: (String, SpanishGrade.Prompt, String)) async throws -> SpanishGrade.Grade {
            let count = SpanishGrade.wordCount(t.2)
            let guide = sitting.help ? (lib.guide(wsId, prompt: t.1).map(SpanishTextTypes.conventions) ?? "") : ""
            let ask = SpanishGrade.gradePrompt(prompt: t.1, text: t.2, count: count, samples: d.samples, guide: guide, course: course)
            let reply = try await SpanishClaude.once(model: SpanishModel.current, system: SpanishGrade.system, prompt: ask, maxTokens: 6000, demo: { SpanishDemo.grade() })
            guard let g = SpanishGrade.readGrade(SpanishCheck.jsonFrom(reply), count: count) else { throw ClaudeError("the answer had no marks") }
            return g
        }
        Task {
            do {
                // both marked side by side: each waits on Claude, so the two run at once
                let jobs = tasks.map { t in Task { try await mark(t) } }
                var grades: [SpanishGrade.Grade] = []
                for j in jobs { grades.append(try await j.value) }
                var out: [Marked] = []
                for (t, g) in zip(tasks, grades) {
                    let path = lib.savePiece(store, wsId, prompt: t.1, text: t.2, count: SpanishGrade.wordCount(t.2), grade: g, paper: (id: paperId, task: t.0, minutes: Optional(minutes))) ?? ""
                    lib.addToLog(store, wsId, SpanishCheck.Entry(at: at + t.0, source: "paper", text: t.2, question: t.1.text, mistakes: g.mistakes))
                    out.append(Marked(task: t.0, prompt: t.1, grade: g, path: path, text: t.2))
                }
                marked = out
                markedMinutes = minutes
                sitting = Self.fresh()
            } catch {
                self.error = "Could not mark it: " + error.localizedDescription
            }
            busy = false
        }
    }
}

struct SpanishPaperView: View {
    let workstreamId: String
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @State private var task = "A"
    @State private var binning = false
    var lib: SpanishLibrary { .shared }
    var run: SpanishPaperRun { lib.paper(workstreamId) }

    var body: some View {
        SpanishHost(workstreamId: workstreamId) {
            Group {
                if !run.marked.isEmpty { result }
                else if run.sitting.started != nil { writing }
                else { picking }
            }
            .navigationTitle("Practice paper")
            .navigationBarTitleDisplayMode(.inline)
            .spanishKeyboardDone()
        }
    }

    // MARK: picking

    private var picking: some View {
        let d = lib.data(workstreamId)
        let (a, b) = SpanishPaper.draw(d.prompts, pieces: d.pieces, guides: d.guides, seed: run.sitting.seed)
        let lists = ["A": a, "B": b]
        let ready = ["A", "B"].filter { t in lists[t]!.contains { $0.id == run.sitting.pick[t] } }
        let short = a.count < 3 || b.count < 3
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Paper 1: two tasks in one hour, 70 to 150 words each, 15 marks each. Pick one prompt for each task.")
                    .font(.nx(.callout)).foregroundStyle(.secondary)
                ForEach(["A", "B"], id: \.self) { t in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Task \(t)").font(.nx(.title3, .semibold))
                            Text(t == "A" ? "Personal texts first" : "Professional and mass media texts first").font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                        if lists[t]!.isEmpty { Text("No prompt for this task yet.").font(.nx(.callout)).foregroundStyle(.secondary) }
                        let cols = size == .regular ? [GridItem(.flexible(), spacing: 10, alignment: .top), GridItem(.flexible(), spacing: 10, alignment: .top), GridItem(.flexible(), spacing: 10, alignment: .top)] : [GridItem(.flexible())]
                        LazyVGrid(columns: cols, alignment: .leading, spacing: 10) {
                            ForEach(lists[t]!) { p in option(t, p, written: d.pieces.contains { $0.prompt == p.id }) }
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("spanish-paper-\(t)")
                }
                if short {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("A full paper offers six prompts; \(d.prompts.count < 6 ? "you have \(d.prompts.count)" : "every prompt that fits is in this draw"). Claude can write six more practice prompts on the units you've covered, in the IB's style and marked as Claude's.")
                            .font(.nx(.callout)).foregroundStyle(.secondary)
                        askButton
                    }
                    .padding(12)
                    .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                }
                if !run.error.isEmpty { Label(run.error, systemImage: "exclamationmark.triangle").font(.nx(.callout)).foregroundStyle(Theme.late) }
                Toggle(isOn: Binding(get: { run.sitting.help }, set: { run.sitting.help = $0 })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Write with help").font(.nx(.callout, .semibold))
                        Text("Underlines as you write and the text type guide. Off is exam conditions: no corrections, no guide, no dictionary.").font(.nx(.caption)).foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("spanish-paper-help")
                HStack(spacing: 10) {
                    Picker("Time", selection: Binding(get: { run.sitting.minutes }, set: { run.sitting.minutes = $0 })) {
                        ForEach([60, 75, 90, 45, 30], id: \.self) { m in Text(m == 60 ? "1 hour (the exam)" : "\(m) minutes").tag(m) }
                    }
                    .pickerStyle(.menu)
                    Spacer()
                    Button { run.sitting.seed += 1; run.sitting.pick = [:] } label: { Label("Draw again", systemImage: "arrow.clockwise") }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("spanish-paper-draw")
                    if !short { askButton.buttonStyle(.bordered) }
                }
                Button {
                    run.sitting.pick = run.sitting.pick.filter { ready.contains($0.key) }
                    run.sitting.started = Date().timeIntervalSince1970
                    task = ready.first ?? "A"
                } label: {
                    Label(ready.count == 2 ? "Start the clock" : ready.count == 1 ? "Start with Task \(ready[0]) only" : "Pick a prompt for each task", systemImage: "clock")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(ready.isEmpty)
                .accessibilityIdentifier("spanish-paper-start")
            }
            .padding()
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private var askButton: some View {
        Button { run.askClaude(store) } label: {
            if run.asking { HStack { ProgressView(); Text("Claude is writing prompts…") } } else { Label("Claude writes six prompts", systemImage: "sparkles") }
        }
        .disabled(run.asking)
        .accessibilityIdentifier("spanish-paper-ask")
    }

    private func option(_ t: String, _ p: SpanishGrade.Prompt, written: Bool) -> some View {
        let on = run.sitting.pick[t] == p.id
        return Button {
            run.sitting.pick[t] = on ? nil : p.id
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    Text(p.text).font(.nx(.callout)).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Theme.accent : Color.secondary)
                }
                SpanishPromptFacts(p: p, written: written)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading)
            .background(on ? Theme.accent.opacity(0.12) : Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? Theme.accent : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("spanish-paper-opt-\(p.id)")
        .accessibilityValue(on ? "picked" : "")
    }

    // MARK: writing

    private var picked: [String] {
        let d = lib.data(workstreamId)
        return ["A", "B"].filter { t in run.sitting.pick[t].map { id in d.prompts.contains { $0.id == id } } ?? false }
    }

    private var writing: some View {
        let d = lib.data(workstreamId)
        let tasks = picked
        let cur = tasks.contains(task) ? task : (tasks.first ?? "A")
        let empty = tasks.filter { (run.sitting.text[$0] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        let left = run.left(ctx.date) ?? 0
                        Label { Text(SpanishPaperRun.clock(left)).font(.nx(.title3, .semibold)).monospacedDigit() + Text(left < 0 ? " over time" : " left").font(.nx(.callout)).foregroundColor(.secondary) }
                            icon: { Image(systemName: "clock") }
                            .foregroundStyle(left < 0 ? Theme.late : Color.primary)
                            .accessibilityIdentifier("spanish-paper-clock")
                    }
                    if tasks.count > 1 && size == .regular { taskPicker(tasks).frame(maxWidth: 320) }
                    Spacer(minLength: 0)
                    Text(run.sitting.help ? "With help" : "Exam conditions").font(.nx(.caption)).foregroundStyle(.secondary)
                }
                if tasks.count > 1 && size != .regular { taskPicker(tasks) }
                ForEach(tasks, id: \.self) { t in
                    if t == cur, let p = d.prompts.first(where: { $0.id == run.sitting.pick[t] }) { taskBox(t, p) }
                }
                if !run.error.isEmpty { Label(run.error, systemImage: "exclamationmark.triangle").font(.nx(.callout)).foregroundStyle(Theme.late) }
                Button { SpanishKeyboard.hide(); run.handIn(store) } label: {
                    if run.busy { HStack { ProgressView(); Text("Claude is marking both…") }.frame(maxWidth: .infinity) }
                    else { Label(empty.isEmpty ? "Hand it in" : "Hand it in (Task \(empty.joined(separator: ", ")) is empty)", systemImage: "sparkles").frame(maxWidth: .infinity) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(run.busy || empty.count == tasks.count)
                .accessibilityIdentifier("spanish-paper-hand")
                HStack {
                    Text("Kept on this device until you hand it in.").font(.nx(.caption)).foregroundStyle(.secondary)
                    Spacer()
                    Button(binning ? "Tap again to throw it away" : "Throw this paper away", role: binning ? .destructive : nil) {
                        if binning { run.startOver(); binning = false } else { binning = true; Task { try? await Task.sleep(for: .seconds(4)); binning = false } }
                    }
                    .font(.nx(.caption))
                    .accessibilityIdentifier("spanish-paper-bin")
                }
            }
            .padding()
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private func taskPicker(_ tasks: [String]) -> some View {
        Picker("Task", selection: $task) {
            ForEach(tasks, id: \.self) { t in Text("Task \(t) · \(SpanishGrade.wordCount(run.sitting.text[t] ?? "").counted) words").tag(t) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("spanish-paper-tasks")
    }

    private func taskBox(_ t: String, _ p: SpanishGrade.Prompt) -> some View {
        let text = Binding(get: { run.sitting.text[t] ?? "" }, set: { run.sitting.text[t] = $0 })
        let c = SpanishGrade.wordCount(text.wrappedValue)
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text("TASK \(t)").font(.nx(.caption, .semibold)).foregroundStyle(.secondary)
                Text(p.text).font(.nx(.callout))
                SpanishPromptFacts(p: p, written: false)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            .overlay(alignment: .leading) { Rectangle().fill(Theme.accent).frame(width: 3) }
            if run.sitting.help, let g = lib.guide(workstreamId, prompt: p) {
                DisclosureGroup("Guide: " + g.title) { SpanishGuidePanel(workstreamId: workstreamId, prompt: p, put: { s in text.wrappedValue += (text.wrappedValue.isEmpty || text.wrappedValue.hasSuffix(" ") || text.wrappedValue.hasSuffix("\n") ? "" : " ") + s.replacingOccurrences(of: "…", with: "") + " " }) }
                    .font(.nx(.callout))
            }
            SpanishTextBox(text: text, placeholder: "Write your answer here", wsId: workstreamId, identifier: "spanish-paper-in-\(t)", onSubmit: {},
                           maxLines: size == .regular ? 14 : 10, returnSends: false, fixed: true, checks: run.sitting.help)
                .id("paper-\(t)")
                .overlay(alignment: .topLeading) {
                    if text.wrappedValue.isEmpty { Text("Write your answer here").foregroundStyle(.tertiary).padding(.horizontal, 11).padding(.vertical, 8).allowsHitTesting(false).accessibilityHidden(true) }
                }
            HStack(spacing: 4) {
                Text("\(c.counted) words").bold()
                Text("counted · \(c.paragraphs) \(c.paragraphs == 1 ? "paragraph" : "paragraphs") · " + (c.band == "short" ? "under 70" : c.band == "long" ? "over 150" : "within 70–150"))
            }
            .font(.nx(.callout))
            .foregroundStyle(c.band == "ok" ? Color.primary : Theme.soon)
            .accessibilityIdentifier("spanish-paper-count-\(t)")
        }
    }

    // MARK: marked

    private var result: some View {
        let total = run.marked.reduce(0) { $0 + $1.grade.total }
        var n: [String: Int] = [:]
        for m in run.marked { for x in m.grade.mistakes { n[x.skill, default: 0] += 1 } }
        let top = n.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(4)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 14) {
                    (Text("\(total)").font(.nx(.largeTitle, .bold)) + Text("/\(run.marked.count * 15)").font(.nx(.title3)).foregroundColor(.secondary))
                        .accessibilityIdentifier("spanish-paper-total")
                    VStack(alignment: .leading, spacing: 4) {
                        Text(run.marked.map { "Task \($0.task) \($0.grade.total)/15" }.joined(separator: " · ") + " · \(run.markedMinutes) min").font(.nx(.callout, .medium))
                        if !top.isEmpty {
                            Text("Fix first: " + top.map { Spanish.skillName($0.key) + ($0.value > 1 ? " ×\($0.value)" : "") }.joined(separator: ", "))
                                .font(.nx(.callout)).foregroundStyle(Theme.soon)
                                .accessibilityIdentifier("spanish-paper-fix")
                        }
                        Text("Each piece is saved in Writing, and its language mistakes count in your skills.").font(.nx(.caption)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                Button { run.startOver() } label: { Label("Another paper", systemImage: "arrow.clockwise") }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("spanish-paper-again")
                ForEach(run.marked) { m in
                    Text("Task \(m.task)").font(.nx(.title3, .semibold))
                    Text(m.prompt.text).font(.nx(.callout)).foregroundStyle(.secondary)
                    SpanishGradeView(grade: m.grade, path: m.path, text: m.text)
                }
            }
            .padding()
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }
}

/// Writing's way in to a practice paper: "Start a practice paper", or "Carry on" with the time left when one is under way.
struct SpanishPaperLink: View {
    let workstreamId: String
    var body: some View {
        let run = SpanishLibrary.shared.paper(workstreamId)
        let done = SpanishLibrary.shared.data(workstreamId).pieces.filter { !$0.paper.isEmpty }
        let papers = Set(done.map(\.paper)).count
        NavigationLink {
            SpanishPaperView(workstreamId: workstreamId)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "clock.badge.checkmark").font(.title2).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    if let left = run.left() {
                        Text("Carry on the practice paper").font(.nx(.callout, .semibold))
                        Text(left < 0 ? "Over time: hand it in when you're ready" : SpanishPaperRun.clock(left) + " left").font(.nx(.caption)).foregroundStyle(.secondary)
                    } else {
                        Text("Start a practice paper").font(.nx(.callout, .semibold))
                        Text("Task A and Task B in one hour, marked out of 30" + (papers > 0 ? " · \(papers) done" : "")).font(.nx(.caption)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if !Device.isPhone { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary) }
            }
            .padding(12)
            .background(Kit.accentWash, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("spanish-paper-open")
    }
}

/// A prompt's unit, text types, whose it is (Claude's are marked) and whether it was written before.
struct SpanishPromptFacts: View {
    let p: SpanishGrade.Prompt
    var written = false
    var body: some View {
        HStack(spacing: 6) {
            let unit = p.unit.isEmpty ? "" : (Spanish.units.first { $0.code == p.unit }?.title ?? p.unit)
            Text([unit, p.types.joined(separator: ", ")].filter { !$0.isEmpty }.joined(separator: " · ")).font(.nx(.caption)).foregroundStyle(.secondary)
            if p.by == "claude" {
                Text("Claude's").font(.nx(.caption, .medium)).foregroundStyle(Theme.claude)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Theme.claude.opacity(0.12), in: Capsule())
                    .accessibilityIdentifier("spanish-claudes")
            }
            if written { Text("written before").font(.nx(.caption)).foregroundStyle(.tertiary) }
        }
    }
}

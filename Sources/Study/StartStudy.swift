import SwiftUI
import NexusCore

/// One Start studying (Dec 9 2026, the laptop's StartStudy.tsx; backend nexus studyblock.rs `studyBlock` through SharedBackend):
/// a focus timer on a subject, filled with its practice due, then its weakest units off the Mastery map, then the cards held least
/// well, to the length picked (25, 45, 60 or 90 minutes, kept on this device). The timer is this device's own (TimeTracker, on
/// `study:<subject>` as the laptop's `studyBlockStart` writes it); the block keeps nothing of its own: read again with the minutes
/// left, a done step has dropped off. A core without `studyBlock` says so on the page.
enum StudyBlockLength {
    static let lengths = [25, 45, 60, 90]
    static let key = "study-block-min"
    static var minutes: Int { let n = UserDefaults.standard.integer(forKey: key); return lengths.contains(n) ? n : 45 }
}

/// How long a block runs: the menu beside Start studying
struct StudyBlockLengthMenu: View {
    @AppStorage(StudyBlockLength.key) private var minutes = 45

    var body: some View {
        Menu {
            Picker("How long", selection: $minutes) {
                ForEach(StudyBlockLength.lengths, id: \.self) { n in Text("\(n) minutes").tag(n) }
            }
        } label: {
            Label("\(minutes) min", systemImage: "timer").font(.nx(.footnote)).textCase(nil)
        }
        .accessibilityIdentifier("start-studying-len")
    }
}

/// The block drawn on an hour's dial: the minutes it will take, filled from the top, with play in the middle.
private struct BlockDial: View {
    let minutes: Int
    let running: Bool

    var body: some View {
        let part: CGFloat = min(1, CGFloat(minutes) / 60)
        ZStack {
            Circle().fill(Kit.page)
            ForEach(0..<12, id: \.self) { i in
                Capsule().fill(Kit.faint.opacity(0.7)).frame(width: 1.5, height: i % 3 == 0 ? 5 : 3)
                    .offset(y: -20)
                    .rotationEffect(.degrees(Double(i) * 30))
            }
            Circle().trim(from: 0, to: part).stroke(Theme.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90)).padding(2)
            Image(systemName: running ? "arrow.uturn.backward" : "play.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent)
                .offset(x: running ? 0 : 1)
        }
        .frame(width: 54, height: 54)
        .accessibilityHidden(true)
    }
}

/// The launcher's first row: Start studying (or Back to your block while its timer runs)
struct StartStudyingRow: View {
    /// nil: Nexus picks the subject (the soonest paper not sat, else the most due)
    let workstreamId: String?
    @AppStorage(StudyBlockLength.key) private var minutes = 45

    var body: some View {
        let mine = StudyBlockView.running(workstreamId) != nil
        NavigationLink { StudyBlockView(workstreamId: workstreamId, start: !mine) } label: {
            HStack(spacing: 14) {
                BlockDial(minutes: minutes, running: mine)
                VStack(alignment: .leading, spacing: 3) {
                    Text(mine ? "Back to your block" : "Start studying").font(.nx(.title3, .bold)).foregroundStyle(Kit.ink)
                    Text(mine ? "its steps and the time left" : workstreamId == nil
                         ? "\(minutes) minutes: Nexus picks the subject (the soonest paper, else the most due)"
                         : "\(minutes) minutes on a timer: what's due, your weakest unit, the cards you hold least well")
                        .font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 6)
        }
        .listRowBackground(Kit.accentWash)
        .accessibilityIdentifier(mine ? "start-studying-back" : "start-studying")
    }
}

/// The block's page: the time left and its steps, most pressing first
struct StudyBlockView: View {
    let workstreamId: String?
    /// start the timer when the block is read (Start studying), not when coming back to it
    let start: Bool
    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage

    struct Step: Identifiable, Hashable {
        var kind = "", label = "", sub = "", at = "", unit = "", mark = ""
        /// a weak unit's lesson opens for revision in "quiz" (every lesson read) or "short" (nexus studyblock.rs lesson_view)
        var minutes = 0
        var view = ""
        var id: String { "\(kind)|\(at)|\(unit)" }
    }
    struct Block { var id = "", name = "", why = "", minutes = 0, spare = 0; var steps: [Step] = [] }

    @State private var block: Block?
    @State private var problem: String?
    @State private var started = false

    /// the focus timer running on this subject (any subject when nil)
    static func running(_ id: String?) -> TimeLog.Entry? {
        guard let f = TimeTracker.shared.focus, f.task.hasPrefix(TimeTracker.study) else { return nil }
        return id == nil || f.task == TimeTracker.study + (id ?? "") ? f : nil
    }

    static func read(_ v: JSONValue) -> Block {
        var b = Block(id: v["id"]?.string ?? "", name: v["name"]?.string ?? "", why: v["why"]?.string ?? "",
                      minutes: Int(v["minutes"]?.number ?? 0), spare: Int(v["spare"]?.number ?? 0))
        b.steps = (v["steps"]?.array ?? []).map { s in
            Step(kind: s["kind"]?.string ?? "", label: s["label"]?.string ?? "", sub: s["sub"]?.string ?? "", at: s["at"]?.string ?? "",
                 unit: s["filter"]?["unit"]?.string ?? s["unit"]?.string ?? "", mark: s["filter"]?["mark"]?.string ?? "",
                 minutes: Int(s["minutes"]?.number ?? 0), view: s["view"]?.string ?? "")
        }
        return b
    }

    var body: some View {
        let id = block?.id ?? workstreamId
        let run = Self.running(id)
        List {
            if let b = block {
                Section {
                    if let run, let end = run.goalEnd {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            let left = max(0, Int(end.timeIntervalSince(ctx.date)))
                            Text(String(format: "%d:%02d left", left / 60, left % 60))
                                .font(.nx(.largeTitle, .semibold)).monospacedDigit()
                                .accessibilityIdentifier("block-clock")
                        }
                        HStack(spacing: 12) {
                            Button("15 min more", systemImage: "plus") { TimeTracker.shared.setFocus((run.goal ?? 0) + 15, store: store) }
                                .accessibilityIdentifier("block-more")
                            Button("Stop", systemImage: "stop.fill") { TimeTracker.shared.stop(store: store) }
                                .accessibilityIdentifier("block-stop")
                        }
                        .softButton()
                    } else {
                        Button("Start the timer", systemImage: "play.fill") { startTimer(b) }
                            .mainButton()
                            .accessibilityIdentifier("block-start")
                    }
                    Text(lede(b, running: run != nil)).font(.nx(.callout)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("block-lede")
                }
                Section {
                    ForEach(Array(b.steps.enumerated()), id: \.element.id) { i, s in step(s, i: i, subject: b.id) }
                } header: {
                    SectionTitle(title: "Steps")
                } footer: {
                    if b.spare >= 5 && !b.steps.isEmpty {
                        Text("\(b.spare) minutes to spare: a past paper from the bank, or a tool on Study.")
                    }
                }
            } else if let problem {
                Section { ProblemNote(what: problem, id: "block-problem").bareRow() }
            } else {
                Section { LoadingNote(what: "Putting the steps together") }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(block.map { "\(run != nil ? "Studying" : "Start studying") \($0.name)" } ?? "Start studying")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("study-block")
        .task(id: "\(workstreamId ?? "")|\(run?.goal ?? 0)|\(store.snapshot.loadedAt.timeIntervalSince1970)") { await load() }
    }

    private func lede(_ b: Block, running: Bool) -> String {
        let why = b.why.isEmpty ? "" : "; \(b.why)"
        let head = running ? "\(b.minutes) minutes left\(why). " : "\(b.minutes) minutes would hold this\(why). "
        return head + (b.steps.isEmpty ? "Nothing is due and no unit is weak: pick a tool on Study, or a past paper."
                       : "Most pressing first: what is due, then your weakest unit, then the cards you hold least well. A step you finish drops off.")
    }

    @ViewBuilder private func step(_ s: Step, i: Int, subject: String) -> some View {
        let label = HStack(spacing: 12) {
            Text(i == 0 ? "▶" : "\(i + 1)").font(.nx(.callout, .semibold)).foregroundStyle(i == 0 ? Theme.accent : .secondary).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(s.label).font(.nx(.body, i == 0 ? .semibold : .regular))
                if !s.sub.isEmpty { Text(s.sub).font(.nx(.caption)).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            Text("about \(s.minutes) min").font(.nx(.caption)).foregroundStyle(.secondary)
        }
        Group {
            switch s.at {
            case "bank":
                if pushPage != nil, !Device.isPhone {
                    Button { preset(s, subject); pushPage?(.bank(subject, nil)) } label: { label }
                } else {
                    NavigationLink { BankView(workstreamId: subject).onAppear { preset(s, subject) } } label: { label }
                }
            case "paper1": NavigationLink { ChemPaper1View(workstreamId: subject) } label: { label }
            case let at where at.hasPrefix("physics"): NavigationLink { PhysicsPaper1View(workstreamId: subject) } label: { label }
            case let at where at.hasPrefix("maths"): NavigationLink { MathsPrepHome(workstreamId: subject) } label: { label }
            case let at where at.hasPrefix("learn:"):
                if let w = store.workstream(subject) {
                    // "<lesson id>~quiz" / "~short": the Learn page opens the lesson in that view for this visit (nexus CourseMap.tsx)
                    NavigationLink { LearnView(workstream: w, at: String(at.dropFirst(6)) + (s.view.isEmpty ? "" : "~" + s.view)) } label: { label }
                } else { label }
            default:
                // cards (due, or held least well) and the rest: Cram has the subject's weakest cards and mistakes
                NavigationLink { CramView(workstreamId: subject) } label: { label }
            }
        }
        .accessibilityIdentifier("block-step-\(i)")
    }

    private func preset(_ s: Step, _ subject: String) {
        var f = BankFilter()
        f.unit = s.unit
        f.mark = s.mark
        BankLibrary.shared.filters[subject + "|"] = f
    }

    private func startTimer(_ b: Block) {
        guard !b.id.isEmpty else { return }
        let first = b.steps.first?.label.lowercased() ?? "revision"
        TimeTracker.shared.start(title: "Study block: \(first)", goal: b.minutes, subject: b.id, store: store)
        store.toast = .init(message: "\(b.minutes) minutes of \(b.name)\(b.why.isEmpty ? "" : " (\(b.why))"): \(b.steps.isEmpty ? "nothing due, pick a tool" : "\(b.steps.count) \(b.steps.count == 1 ? "step" : "steps")")")
    }

    private func load() async {
        let folder = store.folder
        // the minutes left on its timer, else the length picked
        let left: Int = Self.running(block?.id ?? workstreamId)?.goalEnd.map { max(5, Int(($0.timeIntervalSinceNow / 60).rounded())) } ?? StudyBlockLength.minutes
        var args: [(String, JSONValue)] = [("minutes", .number(Double(left)))]
        if let id = block?.id ?? workstreamId { args.append(("id", .string(id))) }
        let send = args
        do {
            let v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("studyBlock", send, folder: folder) }.value
            let b = Self.read(v)
            block = b
            problem = nil
            if start && !started && Self.running(b.id) == nil {
                started = true
                startTimer(b)
            }
        } catch {
            let words = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            problem = words.contains("unknown command") ? "Start studying needs the laptop's newer core in this app (Study blocks); it comes with the next update." : words
        }
    }
}

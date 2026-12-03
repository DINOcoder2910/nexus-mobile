import SwiftUI
import NexusCore

/// Write and mark, on the iPad and iPhone as on the laptop (Study › English › Write): a Paper 1 answer on one of the texts (with its
/// plan, which Claude can check on its own first) or a Paper 2 essay on one of the questions, timed against the exam. Marking is the
/// laptop's own (the backend's `englishMark` and `englishPlanCheck`, run here with this app's Claude), so the marks, the notes, the
/// quotations checked against the books and the skills' evidence are the same and saved to the same files (essays/, plans/).
/// What is typed is kept on this device until it is marked, so leaving the page loses nothing.
struct EnglishWriteTask: Hashable {
    let id: String
    let paper: Int
    let title: String
    /// Paper 2's question, or Paper 1's guiding question
    let question: String
    let text: EnglishP1.Text?

    static func p1(_ t: EnglishP1.Text) -> EnglishWriteTask { .init(id: t.id, paper: 1, title: t.title, question: t.guiding, text: t) }
    static func p2(_ q: EnglishP1.Question) -> EnglishWriteTask { .init(id: q.id, paper: 2, title: q.text, question: q.text, text: nil) }
    /// the exam's time, in minutes (Paper 1 SL 1 h 15, Paper 2 1 h 45)
    var examMinutes: Int { paper == 1 ? 75 : 105 }
}

struct EnglishWritePage: View {
    let workstreamId: String
    let task: EnglishWriteTask
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @State private var plan = ""
    @State private var answer = ""
    @State private var part: Part = .answer
    @State private var started = Date()
    @State private var busy: String?
    @State private var problem: String?
    @State private var marked: English.Essay?
    @State private var checked: EnglishP1.Plan?
    @State private var loaded = false
    var lib: EnglishLibrary { .shared }

    enum Part: String, CaseIterable, Identifiable { case plan = "Plan", answer = "Answer"; var id: String { rawValue } }

    var body: some View {
        Group {
            if size == .regular {
                HStack(alignment: .top, spacing: 0) {
                    ScrollView { source.padding(20) }.frame(maxWidth: .infinity)
                    Divider()
                    writing.padding(16).frame(maxWidth: .infinity)
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    DisclosureGroup(task.paper == 1 ? "The text" : "The question") { ScrollView { source }.frame(maxHeight: 260) }
                        .font(.nx(.subheadline, .semibold))
                        .accessibilityIdentifier("english-write-source")
                    writing
                }
                .padding(16)
            }
        }
        .navigationTitle(task.paper == 1 ? "Paper 1" : "Paper 2")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { clock } }
        .onAppear(perform: restore)
        .onChange(of: plan) { keep() }
        .onChange(of: answer) { keep() }
        .sheet(item: $marked) { e in
            NavigationStack {
                EnglishEssayPage(essay: e)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { marked = nil } } }
            }
        }
        .sheet(item: $checked) { p in
            NavigationStack {
                EnglishMdPage(title: p.title, text: p.body)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { checked = nil } } }
            }
        }
        .accessibilityIdentifier("english-write-page")
    }

    // MARK: what is written on

    private var source: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !task.question.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(task.paper == 1 ? "Guiding question" : "The question").font(.nx(.caption, .semibold)).foregroundStyle(.secondary)
                    Text(task.question).font(.nx(.body)).italic()
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.claudeTint, in: RoundedRectangle(cornerRadius: 10))
            }
            if let t = task.text {
                ForEach(t.images, id: \.self) { p in
                    EnglishPicture(path: p).frame(maxWidth: 760).clipShape(RoundedRectangle(cornerRadius: 8))
                }
                ForEach(Array(t.passage.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.enumerated()), id: \.offset) { _, para in
                    Text(para).font(.nx(.body)).lineSpacing(3).textSelection(.enabled)
                }
            } else {
                Text("Compare how the two works you studied answer the question. Plan for about 10 minutes, then write; quotations are checked against your copies of the books when it is marked.")
                    .font(.nx(.caption)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: 760, alignment: .leading)
    }

    // MARK: writing

    private var writing: some View {
        VStack(alignment: .leading, spacing: 10) {
            if task.paper == 1 {
                Picker("Part", selection: $part) { ForEach(Part.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("english-write-part")
            }
            let showPlan = task.paper == 1 && part == .plan
            TextEditor(text: showPlan ? $plan : $answer)
                .font(.nx(.body))
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .topLeading) {
                    if (showPlan ? plan : answer).isEmpty {
                        Text(showPlan ? "Your plan: the line through the guiding question, then the sections, each with the words of the text it looks at." : "Your answer.")
                            .font(.nx(.body)).foregroundStyle(.tertiary).padding(14).allowsHitTesting(false)
                    }
                }
                .frame(minHeight: 220)
                .accessibilityIdentifier(showPlan ? "english-write-plan" : "english-write-answer")
            HStack(spacing: 10) {
                Text("\(words(showPlan ? plan : answer)) words").font(.nx(.caption)).foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                if let busy {
                    ProgressView().controlSize(.small)
                    Text(busy).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(2)
                } else if showPlan {
                    Button { checkPlan() } label: { Label("Check my plan", systemImage: "checklist") }
                        .buttonStyle(.bordered)
                        .disabled(words(plan) < 12 || !canWrite)
                        .accessibilityIdentifier("english-write-check")
                } else {
                    Button { mark() } label: { Label("Mark it", systemImage: "checkmark.seal") }
                        .buttonStyle(.borderedProminent)
                        .disabled(words(answer) < 40 || !canWrite)
                        .accessibilityIdentifier("english-write-mark")
                }
            }
            if let problem {
                Text(problem).font(.nx(.caption)).foregroundStyle(Theme.late).accessibilityIdentifier("english-write-problem")
            } else if busy == nil, !(showPlan ? words(plan) >= 12 : words(answer) >= 40) {
                Text(showPlan ? "Write at least 12 words of plan for Claude to check." : "Write at least 40 words for Claude to mark it, by the four criteria as an examiner would.")
                    .font(.nx(.caption)).foregroundStyle(.secondary)
            }
        }
    }

    /// The time since the page opened against the exam's: tap to start again.
    private var clock: some View {
        TimelineView(.periodic(from: started, by: 1)) { ctx in
            let el = Int(ctx.date.timeIntervalSince(started)), all = task.examMinutes * 60
            Button { started = Date() } label: {
                Text(String(format: "%d:%02d of %d:%02d", el / 60, el % 60, all / 3600, all % 3600 / 60))
                    .monospacedDigit()
                    .foregroundStyle(el < all ? Theme.accent : Theme.late)
            }
            .accessibilityIdentifier("english-write-clock")
        }
    }

    private func words(_ s: String) -> Int { s.split(whereSeparator: { $0.isWhitespace }).count }
    private var canWrite: Bool { lib.canWrite(store) }
    private var minutes: Double { (Date().timeIntervalSince(started) / 60).rounded() }

    // MARK: kept on this device until marked

    private var key: String { "englishDraft.\(workstreamId).\(task.id)" }
    private func restore() {
        guard !loaded else { return }
        loaded = true
        part = task.paper == 1 ? .plan : .answer
        let d = UserDefaults.standard.dictionary(forKey: key) as? [String: Any] ?? [:]
        plan = d["plan"] as? String ?? ""
        answer = d["answer"] as? String ?? ""
        if let t = d["started"] as? Double { started = Date(timeIntervalSince1970: t) }
    }
    private func keep() {
        guard loaded else { return }
        if plan.isEmpty && answer.isEmpty { UserDefaults.standard.removeObject(forKey: key); return }
        UserDefaults.standard.set(["plan": plan, "answer": answer, "started": started.timeIntervalSince1970], forKey: key)
    }

    // MARK: Claude

    private func run(_ cmd: String, _ args: [(String, JSONValue)], busy words: String, done: @escaping @MainActor (JSONValue) -> Void) {
        problem = nil; busy = words
        BackendClaude.install()
        let folder = store.folder
        let all: [(String, JSONValue)] = [("id", .string(workstreamId)), ("task", .string(task.id)), ("minutes", .number(minutes))] + args
        Task {
            do {
                let v = try await Task.detached { try await SharedBackend.shared.job(cmd, all, folder: folder) }.value
                busy = nil
                lib.refreshIfChanged(store)
                done(v)
            } catch {
                busy = nil
                problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            }
        }
    }

    private func checkPlan() {
        run("englishPlanCheck", [("plan", .string(plan))], busy: "Claude is reading your plan…") { v in
            let path = v["path"]?.string ?? ""
            checked = lib.data(workstreamId).plans.first { $0.path == path }
            if checked == nil { problem = "The plan was checked, but its feedback file isn't readable here yet." }
        }
    }

    private func mark() {
        run("englishMark", [("text", .string(answer)), ("plan", .string(plan))], busy: "Claude is marking it by the four criteria (about a minute)…") { v in
            let path = v["path"]?.string ?? ""
            marked = lib.data(workstreamId).essays.first { $0.path == path }
            if marked == nil { problem = "It was marked and saved (\(path)), but it isn't readable here yet." }
            else { plan = ""; answer = ""; started = Date(); UserDefaults.standard.removeObject(forKey: key) }
        }
    }
}

/// Paper 2's questions, each to write on, and one added (to practice.yaml, as the laptop adds them).
struct EnglishQuestionsSection: View {
    let workstreamId: String
    let d: EnglishLibrary.Data
    @Environment(NexusStore.self) private var store
    @State private var adding = ""
    @State private var problem: String?

    var body: some View {
        Section {
            ForEach(d.questions) { q in
                NavigationLink {
                    EnglishWritePage(workstreamId: workstreamId, task: .p2(q))
                } label: {
                    Label(q.text, systemImage: "square.and.pencil").font(.nx(.body)).lineLimit(3)
                }
                .accessibilityIdentifier("english-p2-question")
            }
            HStack {
                TextField("Add a Paper 2 question", text: $adding, axis: .vertical)
                    .font(.nx(.body))
                    .accessibilityIdentifier("english-p2-add")
                Button("Add") { add() }
                    .disabled(adding.trimmingCharacters(in: .whitespacesAndNewlines).count < 10)
            }
            if let problem { Text(problem).font(.nx(.caption)).foregroundStyle(Theme.late) }
        } header: {
            SectionTitle(title: "Write Paper 2")
        }
    }

    private func add() {
        let text = adding.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try SharedBackend.shared.call("englishTask", [("id", .string(workstreamId)), ("paper", .number(2)), ("text", .string(text))], folder: store.folder)
            adding = ""; problem = nil
            EnglishLibrary.shared.refreshIfChanged(store)
        } catch {
            problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
        }
    }
}

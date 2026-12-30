import SwiftUI
import NexusCore

/// The project's part of the overview of a course that keeps a log, and an IA's (`plain`); a side project has a page of its own
/// (ProjectPage). As on the laptop (nexus
/// desktop/src/screens/Project.tsx): where it stands (stage, goal, the next milestone), the questions its own Claude left for
/// you, answered here (the answer goes in the question's note and it is ticked, as the laptop does it), and its log, the dated
/// notes its Claude writes through the Nexus connector (NexusCore Projects). Its link with its own Claude project: ProjectLinkCard.
///
/// On the iPad's wide page (Dec 11 2026, his "only using some of it … no ui … in the wasted empty space on the right") it comes in
/// two parts: `.main` (where it stands and the log) in the left column and `.side` (how it's moving, questions, messages) in the
/// right one, as the laptop's project page has them; the iPhone's one column shows `.all`.
struct ProjectPart: View {
    enum Part { case all, main, side }
    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    @Environment(\.horizontalSizeClass) private var size
    let workstream: Workstream
    var part: Part = .all
    /// an IA's page (the laptop's ProjectGlance `plain`): its questions, and its log once it has one; no stage, pulse or Claude project
    var plain = false

    @State private var standing = Projects.Standing()
    @State private var log: [Projects.LogEntry] = []
    @State private var allLog = false
    /// Project messages (nexus projmsg.rs `projMessages`): what the Claudes of his projects and the Nexus Claude ask each other about
    /// this one; empty while the backend has none (or is older than the command)
    @State private var messages: [JSONValue] = []
    /// it has a page in the Workshop (a `build/` folder of parts, files and steps)
    @State private var hasBuild = false
    /// this device's core writes notebook entries (projLog), and the entry being written
    @State private var canLog = false
    @State private var writing = false
    /// a stopped timer's Notebook entry for this project (NotebookAsk): the sheet opens with it filled in
    @State private var asked: NotebookAsk.Ask?
    /// the people who write to the project's own mailbox, when it has one (Sources/Queries)
    @State private var queries = QueriesModel.shared

    private var questions: [NexusTask] {
        ProjectQuestions.waiting(workstream.id, store)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Device.isPhone && size == .compact ? 10 : 24) {
            if part != .side && !plain { standingCard }
            if part != .side && queries.shows(workstream.id) { QueriesCard(project: workstream.id) }
            if part != .side && !plain && hasBuild {
                Button { pushPage?(.workshop(workstream.id)) } label: { Label("Its Workshop page", systemImage: "cube") }
                    .font(.nx(.subheadline, .medium))
                    .softButton()
                    .accessibilityIdentifier("project-workshop")
            }
            // the side column's top on a wide iPad; under where it stands on the iPhone and a narrow window
            if part != .main && !plain {
                PagePart("How it's moving", page: "subject", id: "moving") { EmptyView() } content: { pulseCard }
            }
            let qs = part == .main ? [] : questions
            if !qs.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    PagePart("Questions for you", page: "subject", id: "questions", count: "\(qs.count)", startsOpen: true) { head("Questions for you", count: qs.count) } content: {
                        ProjectQuestions(workstream: workstream, questions: qs)
                    }
                }
            }
            if !messages.isEmpty && part != .main { ProjectMessages(messages: messages) }
            if part != .side && !plain { ProjectLinkCard(name: workstream.name, claudeProject: standing.claudeProject) }
            if part != .side && !plain { TestLogSection(workstream: workstream) }
            if part != .side && !(plain && log.isEmpty) { logCard }
        }
        .task(id: "\(workstream.id)|\(store.snapshot.loadedAt.timeIntervalSince1970)") { load() }
        .task(id: workstream.id) {
            let folder = store.folder
            // projLog with no project refuses without writing; a core older than the laptop's doesn't know it
            canLog = await Task.detached(priority: .utility) { SharedBackend.shared.knows("projLog", folder: folder) }.value
            takeAsk()
        }
        // asked while the page shows; on a view that is always there, since the answer decides whether the section shows
        .task(id: workstream.id) { if part != .side { await QueriesModel.shared.watch(workstream.id) } }
        .onChange(of: NotebookAsk.shared.pending) { _, _ in takeAsk() }
        .sheet(isPresented: $writing) { NotebookEntrySheet(workstream: workstream, ask: asked).environment(store) }
    }

    /// How it's moving (the laptop's ProjectPulse): its log entries a week over the last 8 weeks, the kinds of entry it has, and its
    /// numbers (open tasks, questions for you, days since its last entry).
    private var pulseCard: some View {
        let weeks = Projects.weeks(log, today: store.today)
        let most = max(1, weeks.max() ?? 1)
        let recent = weeks.suffix(2).reduce(0, +)
        let open = store.planning.openCount(workstream.id)
        let since = daysSinceLastEntry()
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("How it's moving").font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                Spacer(minLength: 8)
                Text(recent == 0 ? "Nothing logged in 2 weeks" : "\(recent) \(recent == 1 ? "entry" : "entries") in the last 2 weeks")
                    .font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1)
            }
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, n in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(n > 0 ? Theme.accent.opacity(0.85) : Kit.line)
                        .frame(maxWidth: .infinity)
                        .frame(height: barHeight(n, most))
                }
            }
            .frame(height: 64, alignment: .bottom)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Log entries a week, the last 8 weeks: \(weeks.map(String.init).joined(separator: ", "))")
            HStack { Text("8 weeks ago"); Spacer(); Text("this week") }.font(.nx(.caption2)).foregroundStyle(Kit.muted)
            let kinds = Projects.kindCounts(log)
            if !kinds.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) { ForEach(kinds, id: \.kind) { k in Chip(text: "\(Projects.kindName(k.kind)) \(k.count)") } }
                }
            }
            HStack(spacing: 8) {
                pulseNumber(String(open), open == 1 ? "open task" : "open tasks")
                pulseNumber(String(questions.count), questions.count == 1 ? "question for you" : "questions for you", warn: !questions.isEmpty)
                pulseNumber(since.map(String.init) ?? "–", since == 1 ? "day since a log" : "days since a log")
            }
            // one height for the three: words on two lines made theirs taller than the one beside it
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .kitSurface()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("project-pulse")
    }

    /// a week's bar: 3 points for none, else its share of the busiest week's 64, at least 8
    private func barHeight(_ n: Int, _ most: Int) -> CGFloat {
        if n == 0 { return 3 }
        let share: CGFloat = CGFloat(n) / CGFloat(most)
        let h: CGFloat = 64 * share
        return max(8, h)
    }

    private func daysSinceLastEntry() -> Int? {
        var last: String?
        for l in log where Days.isIso(l.date) {
            if last == nil || l.date > (last ?? "") { last = l.date }
        }
        guard let d = last else { return nil }
        return max(0, Days.between(d, store.today))
    }

    private func pulseNumber(_ n: String, _ words: String, warn: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(n).font(.nx(.title2, .semibold)).foregroundStyle(warn ? Theme.soon : Kit.ink)
            Text(words).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Kit.page, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func head(_ title: String, count: Int?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
            if let count { Text("\(count)").font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
            Spacer()
        }
    }

    private var standingCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Chip(text: (standing.stage ?? "idea").capitalized, icon: "hammer", strong: true)
                Spacer(minLength: 0)
            }
            if let goal = standing.goal {
                Text(written: goal).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
            }
            if let next = standing.next {
                let due = standing.nextDue.flatMap { Days.isIso($0) ? $0 : nil }
                let late = due.map { Days.between(store.today, $0) < 0 } ?? false
                (Text("Next: ").foregroundStyle(Kit.muted) + Text(written: next).bold().foregroundStyle(Kit.ink)
                    + Text(due.map { ", due " + Days.label($0) } ?? "").foregroundStyle(late ? Theme.soon : Kit.muted))
                    .font(.nx(.callout))
            } else {
                Text("No next milestone yet.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .kitSurface()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("project-standing")
    }

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            PagePart("Log", page: "subject", id: "log", count: log.isEmpty ? nil : "\(log.count)", gap: 8) { head("Log", count: log.isEmpty ? nil : log.count) } content: {
            if canLog && store.snapshot.readOnlyReason == nil {
                Button { asked = nil; writing = true } label: { Label("Engineering notebook entry", systemImage: "book.closed") }
                    .font(.nx(.subheadline, .medium))
                    .softButton()
                    .accessibilityIdentifier("project-notebook-new")
            }
            LogPhotoStrip(log: log)
            VStack(spacing: 0) {
                if log.isEmpty {
                    Text("Nothing logged yet. The project's own Claude logs each step here as you work on it.")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted).frame(maxWidth: .infinity, alignment: .leading).padding(16)
                }
                let shown = allLog ? log : Array(log.prefix(6))
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, l in
                    if i > 0 { Kit.line.frame(height: 1) }
                    ProjectLogRow(entry: l).padding(.horizontal, 14).padding(.vertical, 10)
                }
                if log.count > 6 {
                    Button(allLog ? "Show fewer" : "Show all \(log.count) entries") { withAnimation(Kit.spring) { allLog.toggle() } }
                        .font(.nx(.subheadline, .medium)).padding(12)
                }
            }
            .kitSurface()
            }
        }
    }

    /// A stopped timer asked for a notebook entry on this project: open the sheet with it, once the page has settled.
    private func takeAsk() {
        guard part != .side, canLog, let a = NotebookAsk.shared.pending, a.project == workstream.id else { return }
        NotebookAsk.shared.pending = nil
        asked = a
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            writing = true
        }
    }

    private func load() {
        standing = Projects.standing(DataFolder.text(store.folder, workstream.folder + "/workstream.yaml") ?? "")
        let files = DataFolder.files(store.folder, in: workstream.folder).map { $0.path }
        hasBuild = FileManager.default.fileExists(atPath: store.folder.appendingPathComponent(workstream.folder + "/build/build.yaml").path)
        log = Projects.log(folder: workstream.folder, files: files) { DataFolder.text(store.folder, $0) }
        messages = ProjectMessages.read(workstream.id, folder: store.folder)
    }
}

/// The project page's typed answers and the questions answered on this device (ProjectPart), kept for the app's life.
@MainActor @Observable
final class ProjectAnswerDrafts {
    static let shared = ProjectAnswerDrafts()
    var text: [String: String] = [:]
    var answered: Set<String> = []
}

/// One entry of a project's log: its day, title and kind, and what it says (the project's page, and its build's page in the Workshop).
struct ProjectLogRow: View {
    @Environment(NexusStore.self) private var store
    let entry: Projects.LogEntry

    /// A log entry's kind: a blocker in the soon colour, a notebook entry (FTC engineering notebook) in the accent.
    private func kindChip(_ k: String) -> some View {
        let color: Color = k == "blocker" ? Theme.soon : (k == "notebook" ? Theme.accent : .secondary)
        let icon: String? = k == "notebook" ? "book.closed" : nil
        return Chip(text: Projects.kindName(k), icon: icon, color: color)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            words(entry)
            if !entry.photos.isEmpty { LogThumbs(photos: entry.photos, of: entry.title) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func words(_ l: Projects.LogEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(TimeWords.dayName(l.date, today: store.today)).font(.nx(.caption)).foregroundStyle(Kit.muted)
                Text(l.title.isEmpty ? "Entry" : l.title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                if let k = l.kind { kindChip(k) }
                Spacer(minLength: 0)
            }
            let gist = Projects.written(l.text)
            if !gist.isEmpty || l.by != nil {
                Text(written: [gist, l.by.map { "· \($0)" } ?? ""].filter { !$0.isEmpty }.joined(separator: " "))
                    .font(.nx(.callout)).foregroundStyle(Kit.muted).lineLimit(3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("project-log-entry")
    }
}

/// The questions its Claude left, each answered where it stands (a side project's page and ProjectPart).
struct ProjectQuestions: View {
    @Environment(NexusStore.self) private var store
    let workstream: Workstream
    let questions: [NexusTask]
    /// typed answers and the questions answered here, kept outside the view so a redraw of the page keeps them
    private var drafts: ProjectAnswerDrafts { ProjectAnswerDrafts.shared }

    static func waiting(_ id: String, _ store: NexusStore) -> [NexusTask] {
        let s = store.snapshot, answered = ProjectAnswerDrafts.shared.answered
        return s.order.compactMap { s.tasks[$0] }.filter { $0.workstream == id && Projects.isQuestion($0) && !$0.done && !answered.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(questions.enumerated()), id: \.element.id) { i, q in
                if i > 0 { Kit.line.frame(height: 1) }
                questionRow(q).padding(14)
            }
        }
        .kitSurface()
    }

    private func questionRow(_ q: NexusTask) -> some View {
        let a = Projects.asked(q.note)
        let editable = store.snapshot.readOnlyReason == nil && store.canEdit(q)
        let typed = Binding(get: { drafts.text[q.id] ?? "" }, set: { drafts.text[q.id] = $0 })
        return VStack(alignment: .leading, spacing: 8) {
            Text(q.title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
            if !a.context.isEmpty || a.by != nil {
                Text(written: [a.context, a.by.map { "from \($0)" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            if editable {
                HStack(alignment: .bottom, spacing: 8) {
                    WrittenField(text: typed, placeholder: "Your answer", oneLine: false, minHeight: 24, boxed: true, id: "project-answer-box")
                    Button("Answer") { answer(q) }
                        .mainButton()
                        .disabled(typed.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("project-answer")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    /// The answer into the question's note, then ticked, in one step: the laptop's own projAnswer through the shared core, as
    /// Home's ClaudeAsksCard does (a note edit then a tick as two writes could leave it answered but not ticked).
    private func answer(_ q: NexusTask) {
        let a = (drafts.text[q.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !a.isEmpty else { return }
        do {
            try SharedBackend.shared.call("projAnswer", [("task", .string(q.id)), ("answer", .string(a))], folder: store.folder)
            drafts.text[q.id] = nil
            drafts.answered.insert(q.id) // gone at once, whenever the folder is read again
            store.reload()
            store.didWrite(listChanged: true)
            store.toast = .init(message: "Answered. \(workstream.name)'s Claude sees it next time")
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
    }
}

/// What the Claudes of his projects and the Nexus Claude ask each other about this one.
struct ProjectMessages: View {
    @Environment(NexusStore.self) private var store
    let messages: [JSONValue]

    /// none while the backend has none, or is older than the command
    nonisolated static func read(_ id: String, folder: URL) -> [JSONValue] {
        let got = try? SharedBackend.shared.call("projMessages", [("for", .string(id)), ("limit", .number(12))], folder: folder)
        return got?["messages"]?.array ?? []
    }

    var body: some View { messagesCard }

    private var messagesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Messages").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                Text("between Claudes").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                Spacer()
            }
            VStack(spacing: 0) {
                ForEach(Array(messages.enumerated()), id: \.offset) { i, m in
                    if i > 0 { Kit.line.frame(height: 1) }
                    messageRow(m).padding(14)
                }
            }
            .kitSurface()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("project-messages")
    }

    /// One message: its day where he is (its `at` is UTC), who to whom, waiting / answered / closed, who wrote it and its words.
    private func messageRow(_ m: JSONValue) -> some View {
        let at = m["at"]?.string ?? ""
        let day = ISO8601DateFormatter().date(from: at).map { Days.iso($0) } ?? String(at.prefix(10))
        let to = m["to"]?.string ?? "", status = m["status"]?.string ?? ""
        let reply = m["re"]?.string != nil
        let chip = status == "waiting" ? (reply ? "New for \(to)" : "Waiting on \(to)") : status == "answered" ? "Answered" : "Closed"
        let gist = (m["text"]?.string ?? "").replacingOccurrences(of: #"[#*_`>]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(day.isEmpty ? "" : TimeWords.dayName(day, today: store.today)).font(.nx(.caption)).foregroundStyle(Kit.muted)
                Text("\(m["from"]?.string ?? "") → \(to)").font(.nx(.body, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                Chip(text: chip, color: status == "waiting" ? Theme.claude : .secondary)
                Spacer(minLength: 0)
            }
            Text([gist, (m["by"]?.string).map { "· \($0)" } ?? ""].filter { !$0.isEmpty }.joined(separator: " "))
                .font(.nx(.callout)).foregroundStyle(Kit.muted).lineLimit(3)
        }
        .padding(.leading, reply ? 14 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("project-message")
    }
}

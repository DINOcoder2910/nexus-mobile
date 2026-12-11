import SwiftUI
import NexusCore

/// A side project's part of its subject page's overview (a workstream of kind `project`), as on the laptop (nexus
/// desktop/src/screens/Project.tsx): where it stands (stage, goal, the next milestone), the questions its own Claude left for
/// you, answered here (the answer goes in the question's note and it is ticked, as the laptop does it), and its log, the dated
/// notes its Claude writes through the Nexus connector (NexusCore Projects). Its link with its own Claude project: ProjectLinkCard.
struct ProjectPart: View {
    @Environment(NexusStore.self) private var store
    let workstream: Workstream

    @State private var standing = Projects.Standing()
    @State private var log: [Projects.LogEntry] = []
    /// typed answers and the questions answered here, kept outside the view so a redraw of the page keeps them
    private var drafts: ProjectAnswerDrafts { ProjectAnswerDrafts.shared }
    @State private var allLog = false
    /// Project messages (nexus projmsg.rs `projMessages`): what the Claudes of his projects and the Nexus Claude ask each other about
    /// this one; empty while the backend has none (or is older than the command)
    @State private var messages: [JSONValue] = []
    /// this device's core writes notebook entries (projLog), and the entry being written
    @State private var canLog = false
    @State private var writing = false
    /// a stopped timer's Notebook entry for this project (NotebookAsk): the sheet opens with it filled in
    @State private var asked: NotebookAsk.Ask?

    private var questions: [NexusTask] {
        let s = store.snapshot
        return s.order.compactMap { s.tasks[$0] }.filter { $0.workstream == workstream.id && Projects.isQuestion($0) && !$0.done && !drafts.answered.contains($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            standingCard
            if isMoneyIdeas { MoneyProjectCard() }
            let qs = questions
            if !qs.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    head("Questions for you", count: qs.count)
                    VStack(spacing: 0) {
                        ForEach(Array(qs.enumerated()), id: \.element.id) { i, q in
                            if i > 0 { Kit.line.frame(height: 1) }
                            questionRow(q).padding(14)
                        }
                    }
                    .kitSurface()
                }
            }
            if !messages.isEmpty { messagesCard }
            ProjectLinkCard(name: workstream.name, claudeProject: standing.claudeProject)
            logCard
        }
        .task(id: "\(workstream.id)|\(store.snapshot.loadedAt.timeIntervalSince1970)") { load() }
        .task(id: workstream.id) {
            let folder = store.folder
            // projLog with no project refuses without writing; a core older than the laptop's doesn't know it
            canLog = await Task.detached(priority: .utility) { SharedBackend.shared.knows("projLog", folder: folder) }.value
            takeAsk()
        }
        .onChange(of: NotebookAsk.shared.pending) { _, _ in takeAsk() }
        .sheet(isPresented: $writing) { NotebookEntrySheet(workstream: workstream, ask: asked).environment(store) }
    }

    /// the Money ideas project (nexus money.rs PROJECT, or its name): its page shows What to do now
    private var isMoneyIdeas: Bool {
        workstream.id == "money-ideas" || workstream.name.lowercased() == "money ideas"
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
                Text(goal).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
            }
            if let next = standing.next {
                let due = standing.nextDue.flatMap { Days.isIso($0) ? $0 : nil }
                let late = due.map { Days.between(store.today, $0) < 0 } ?? false
                (Text("Next: ").foregroundStyle(Kit.muted) + Text(next).bold().foregroundStyle(Kit.ink)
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

    private func questionRow(_ q: NexusTask) -> some View {
        let a = Projects.asked(q.note)
        let editable = store.snapshot.readOnlyReason == nil && store.canEdit(q)
        let typed = Binding(get: { drafts.text[q.id] ?? "" }, set: { drafts.text[q.id] = $0 })
        return VStack(alignment: .leading, spacing: 8) {
            Text(q.title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
            if !a.context.isEmpty || a.by != nil {
                Text([a.context, a.by.map { "from \($0)" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            if editable {
                HStack(alignment: .bottom, spacing: 8) {
                    TextField("Your answer", text: typed, axis: .vertical)
                        .lineLimit(1...5)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("project-answer-box")
                    Button("Answer") { answer(q) }
                        .buttonStyle(.borderedProminent)
                        .disabled(typed.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("project-answer")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            head("Log", count: log.isEmpty ? nil : log.count)
            if canLog && store.snapshot.readOnlyReason == nil {
                Button { asked = nil; writing = true } label: { Label("Engineering notebook entry", systemImage: "book.closed") }
                    .font(.nx(.subheadline, .medium))
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("project-notebook-new")
            }
            VStack(spacing: 0) {
                if log.isEmpty {
                    Text("Nothing logged yet. The project's own Claude logs each step here as you work on it.")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted).frame(maxWidth: .infinity, alignment: .leading).padding(16)
                }
                let shown = allLog ? log : Array(log.prefix(6))
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, l in
                    if i > 0 { Kit.line.frame(height: 1) }
                    logRow(l).padding(.horizontal, 14).padding(.vertical, 10)
                }
                if log.count > 6 {
                    Button(allLog ? "Show fewer" : "Show all \(log.count) entries") { withAnimation(Kit.spring) { allLog.toggle() } }
                        .font(.nx(.subheadline, .medium)).padding(12)
                }
            }
            .kitSurface()
        }
    }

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
                Text(day.isEmpty ? "" : Days.relative(day, today: store.today)).font(.nx(.caption)).foregroundStyle(Kit.muted)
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

    /// A log entry's kind: a blocker in the soon colour, a notebook entry (FTC engineering notebook) in the accent.
    private func kindChip(_ k: String) -> some View {
        let color: Color = k == "blocker" ? Theme.soon : (k == "notebook" ? Theme.accent : .secondary)
        let icon: String? = k == "notebook" ? "book.closed" : nil
        return Chip(text: Projects.kindName(k), icon: icon, color: color)
    }

    private func logRow(_ l: Projects.LogEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(Days.relative(l.date, today: store.today)).font(.nx(.caption)).foregroundStyle(Kit.muted)
                Text(l.title.isEmpty ? "Entry" : l.title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                if let k = l.kind { kindChip(k) }
                Spacer(minLength: 0)
            }
            let gist = Projects.gist(l.text)
            if !gist.isEmpty || l.by != nil {
                Text([gist, l.by.map { "· \($0)" } ?? ""].filter { !$0.isEmpty }.joined(separator: " "))
                    .font(.nx(.callout)).foregroundStyle(Kit.muted).lineLimit(3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("project-log-entry")
    }

    /// A stopped timer asked for a notebook entry on this project: open the sheet with it, once the page has settled.
    private func takeAsk() {
        guard canLog, let a = NotebookAsk.shared.pending, a.project == workstream.id else { return }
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
        log = Projects.log(folder: workstream.folder, files: files) { DataFolder.text(store.folder, $0) }
        let got = try? SharedBackend.shared.call("projMessages", [("for", .string(workstream.id)), ("limit", .number(12))], folder: store.folder)
        messages = got?["messages"]?.array ?? []
    }

    /// The answer into the question's note, then ticked, in one step: the laptop's own projAnswer through the shared core, as
    /// Home's ProjectQuestionsCard does (a note edit then a tick as two writes could leave it answered but not ticked).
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

/// The project page's typed answers and the questions answered on this device (ProjectPart), kept for the app's life.
@MainActor @Observable
final class ProjectAnswerDrafts {
    static let shared = ProjectAnswerDrafts()
    var text: [String: String] = [:]
    var answered: Set<String> = []
}

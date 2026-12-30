import SwiftUI
import NexusCore

/// What a side project's page keeps while its parts come and go (SubjectPage holds it): the step being written, and whether this
/// device's core can log one.
@MainActor @Observable
final class ProjectPageModel {
    /// this core has projLog
    var canLog = false
    /// Log a step was pressed: the log's box takes the caret
    var writeStep = false
    var words = ""
    var kind = "progress"
    var photos: [Data] = []
    var saving = false
    /// the iPhone's box stands open (shut it is one line)
    var boxOpen = false
    var boxShows: Bool { boxOpen || writeStep || !words.isEmpty || !photos.isEmpty }
    /// the brief, its own Claude or the milestone's form, asked for from the bar's ⋯
    var ask: ProjectPanel?
}

/// A side project's overview (Dec 28 2026, the laptop's ProjectPage.tsx): one band in its colour with the goal, the next milestone and
/// its stages, then the log as the page, and beside it what waits on him, Next up, how it moves and what it has. On a wide iPad the
/// log and the side scroll on their own under the band; narrower, the side comes under the log. The brief, its own Claude and the
/// milestone's form open in the side, over the page where there is no side, and as a sheet on an iPhone: this page is itself pushed
/// there, so it can't be Panes (whose picked page is a navigationDestination), and it goes by the same widths (PanesPlan).
struct ProjectPage<Lead: View, Extras: View>: View {
    let workstream: Workstream
    let model: ProjectPageModel
    let actions: WorkstreamActions
    let open: (SubjectPage.Tab) -> Void
    /// over the rest: a client's project has the row back to its client there
    @ViewBuilder let lead: Lead
    /// what every subject's overview shows (sources, notebooks, files, sites)
    @ViewBuilder let extras: Extras

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.pushPage) private var pushPage
    @Environment(\.openURL) private var openURL

    @State private var width: CGFloat?
    @State private var panel: ProjectPanel?
    @State private var standing = Projects.Standing()
    @State private var log: [Projects.LogEntry] = []
    @State private var decisions: [WorkstreamText.Decision] = []
    @State private var notes = ""
    @State private var messages: [JSONValue] = []
    @State private var facts = Facts()
    /// a notebook entry's sheet, and the stopped timer's entry it opens with (NotebookAsk)
    @State private var writing = false
    @State private var asked: NotebookAsk.Ask?

    /// what the core says of its build and its prints
    private struct Facts: Equatable, Sendable {
        var cost: String?
        var prints: String?
    }

    private var slim: Bool { Device.isPhone || size == .compact }
    private var phone: Bool { Device.isPhone && size == .compact }
    private var editable: Bool { store.snapshot.readOnlyReason == nil }

    var body: some View {
        Group {
            if let width { arranged(PanesPlan.at(width, slim: slim)) } else { Color.clear }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: "\(workstream.id)|\(store.snapshot.loadedAt.timeIntervalSince1970)") { await load() }
        .onChange(of: model.canLog, initial: true) { _, _ in takeAsk() }
        .onChange(of: model.ask, initial: true) { _, p in
            guard let p else { return }
            model.ask = nil
            panel = p
        }
        // (the box stays open while its camera or photos are over it, when the caret has gone)
        .onChange(of: model.writeStep, initial: true) { _, on in if on { model.boxOpen = true } }
        .onChange(of: NotebookAsk.shared.pending) { _, _ in takeAsk() }
        .sheet(isPresented: $writing) { NotebookEntrySheet(workstream: workstream, ask: asked).environment(store) }
        .sheet(item: Binding(get: { slim ? panel : nil }, set: { if slim { panel = $0 } })) { p in
            panelView(p).background(Kit.page).modifier(SheetUndoBar()).environment(store).presentationDetents([.large])
        }
    }

    // MARK: how it stands in the width it has

    @ViewBuilder
    private func arranged(_ plan: PanesPlan) -> some View {
        switch plan {
        case .columns(_, let side):
            VStack(spacing: 0) {
                band
                HStack(spacing: 0) {
                    toLog { inColumn { stream } }
                    Kit.line.frame(width: 1)
                    Group {
                        if let panel { panelView(panel) } else { ScrollView { inColumn { VStack(alignment: .leading, spacing: space.partGap + 6) { lead; besides } } }.scrollDismissesKeyboard(.interactively) }
                    }
                    .frame(width: side)
                }
            }
        case .over(let w):
            onePage.overlay(alignment: .trailing) {
                ZStack(alignment: .trailing) {
                    if let panel {
                        Color.clear.contentShape(Rectangle()).onTapGesture { self.panel = nil }.accessibilityHidden(true)
                        panelView(panel)
                            .frame(width: w)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .background { Kit.page.shadow(color: .black.opacity(0.18), radius: 18, x: -4).ignoresSafeArea(edges: .bottom) }
                            .overlay(alignment: .leading) { Kit.line.frame(width: 1) }
                            .transition(still ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .animation(Kit.snap, value: panel)
            }
        case .pushed:
            onePage
        }
    }

    private var onePage: some View {
        toLog {
            VStack(alignment: .leading, spacing: 0) {
                band
                VStack(alignment: .leading, spacing: phone ? 8 : space.partGap + 6) {
                    lead
                    stream
                    besides
                }
                .padding(.horizontal, phone ? phoneEdge : space.colPad)
                .padding(.top, phone ? 6 : space.partGap)
                .padding(.bottom, Device.isPhone ? 90 : 64)
            }
        }
    }

    private func inColumn(_ content: () -> some View) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, space.colPad)
            .padding(.top, space.partGap)
            // (the feedback button floats over an iPad page's corner: the last line scrolls clear of it)
            .padding(.bottom, 64)
    }

    /// The scroll view the log is in: Log a step brings its box into sight as it takes the caret.
    private func toLog(@ViewBuilder _ content: () -> some View) -> some View {
        // (made here: the reader keeps its closure, and a builder that isn't @escaping can't go in one)
        let inside = content()
        return ScrollViewReader { reader in
            ScrollView { inside }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: model.writeStep, initial: true) { _, on in
                    if on { withAnimation(Kit.spring) { reader.scrollTo("log", anchor: .top) } }
                }
        }
        .frame(maxWidth: .infinity)
    }

    private var band: some View {
        ProjectBand(workstream: workstream, standing: standing, slim: slim, panel: panel, editable: editable) { p in
            panel = panel == p ? nil : p
        }
    }

    private var stream: some View {
        ProjectLogStream(workstream: workstream, log: log, decisions: decisions, actions: actions, model: model) {
            asked = nil
            writing = true
        }
        .id("log")
    }

    @ViewBuilder
    private func panelView(_ p: ProjectPanel) -> some View {
        ProjectPanelView(panel: p, workstream: workstream, standing: standing, notes: notes, messages: messages) { panel = nil }
            .id(p)
    }

    // MARK: beside the log

    private var besides: some View {
        PartStack(phone: phone, spacing: space.partGap + 6) {
            let qs = ProjectQuestions.waiting(workstream.id, store)
            if !qs.isEmpty {
                VStack(alignment: .leading, spacing: phone ? 0 : 10) {
                    PagePart("Questions for you", page: "project", id: "questions", count: "\(qs.count)", startsOpen: true) {
                        ProjectHead(title: "Questions for you", said: "\(qs.count)")
                    } content: {
                        ProjectQuestions(workstream: workstream, questions: qs)
                    }
                }
            }
            if let n = QueriesModel.shared.pages[workstream.id]?.waiting, n > 0 {
                row("envelope", n == 1 ? "1 person needs an answer" : "\(n) people need an answer", "Queries", id: "project-queries-row") { open(.queries) }
            }
            if workstream.id == "money-ideas" || workstream.name.lowercased() == "money ideas" { MoneyProjectCard() }
            nextUp
            if !log.isEmpty { moving }
            rows
            extras
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("project-side")
    }

    private var tasks: [NexusTask] {
        let open = store.planning.open.filter { $0.shows(in: workstream.id) && !Projects.isQuestion($0) }
        func when(_ t: NexusTask) -> String { ([t.plannedDays.min(), t.due].compactMap { $0 }.min()) ?? "9999" }
        return open.sorted { (when($0), $0.order) < (when($1), $1.order) }
    }

    private var nextUp: some View {
        let all = tasks
        let add = ProjectQuietButton(title: phone ? "Add a task" : "Add", icon: "plus", id: "project-next-add") {
            store.capture = .init(workstream: workstream.id, parent: nil, plan: nil)
        }
        return VStack(alignment: .leading, spacing: phone ? 0 : 4) {
            PagePart("Next up", page: "project", id: "next", count: all.isEmpty ? nil : "\(all.count)", startsOpen: true) {
                HStack(spacing: 8) {
                    ProjectHead(title: "Next up", said: all.isEmpty ? nil : "\(all.count)")
                    if editable { add }
                }
            } content: {
            if all.isEmpty {
                Text("No open tasks.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            ForEach(Array(all.prefix(5).enumerated()), id: \.element.id) { i, t in
                if i > 0 { Kit.line.frame(height: 1).padding(.leading, 38) }
                TaskRow(task: t, showWorkstream: false)
                    .frame(maxWidth: .infinity, minHeight: space.row, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { store.openTaskId = t.id }
            }
            if all.count > 5 {
                ProjectQuietButton(title: "All \(all.count)", icon: "chevron.right", id: "project-next-all") { open(.tasks) }
            }
            if phone && editable { add }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("project-next")
    }

    /// How it's moving: its log entries a week over the last 8 weeks
    @ViewBuilder
    private var moving: some View {
        let weeks = Projects.weeks(log, today: store.today)
        let most = max(1, weeks.max() ?? 1)
        let recent = weeks.suffix(2).reduce(0, +)
        let said = recent == 0 ? "nothing logged in two weeks" : "\(recent) \(recent == 1 ? "step" : "steps") in two weeks"
        let color = store.color(workstream: workstream.id)
        let spoken = "How it’s moving: \(said). Log entries a week, the last 8 weeks: \(weeks.map(String.init).joined(separator: ", "))"
        let bars = HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, n in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(n > 0 ? color.opacity(0.85) : Kit.line)
                        .frame(maxWidth: .infinity)
                        .frame(height: n == 0 ? 3 : max(8, 56 * CGFloat(n) / CGFloat(most)))
                }
            }
            .frame(height: 56, alignment: .bottom)
        if phone {
            VStack(alignment: .leading, spacing: 0) {
                PhoneFold("How it’s moving", page: "project", id: "moving", count: said, startsOpen: false) {
                    bars.padding(.bottom, 14)
                        .accessibilityElement(children: .ignore).accessibilityLabel(spoken).accessibilityIdentifier("project-pulse")
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ProjectHead(title: "How it’s moving", said: said)
                bars
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            .accessibilityIdentifier("project-pulse")
        }
    }

    /// what the iPhone's shut fold holds: "1 waiting, cost, code"
    private func aboutWords(_ waiting: Int) -> String {
        var out: [String] = []
        if !messages.isEmpty { out.append(waiting > 0 ? "\(waiting) waiting" : "messages") }
        if facts.cost != nil { out.append("cost") }
        if facts.prints != nil { out.append("prints") }
        if standing.repo != nil { out.append("code") }
        return out.joined(separator: ", ")
    }

    @ViewBuilder
    private var rows: some View {
        let waiting = messages.filter { $0["status"]?.string == "waiting" }.count
        if !messages.isEmpty || facts != Facts() || standing.repo != nil {
            VStack(alignment: .leading, spacing: 0) {
                PagePart("More about it", page: "project", id: "about", count: aboutWords(waiting), gap: 0) { EmptyView() } content: {
                if !messages.isEmpty {
                    row("bubble.left.and.bubble.right", "Messages between Claudes", waiting > 0 ? "\(waiting) waiting" : "\(messages.count)", id: "project-messages-row") { panel = .claude }
                }
                if let cost = facts.cost {
                    row("banknote", "Cost", cost, id: "project-cost") { pushPage?(.workshop(workstream.id)) }
                }
                if let prints = facts.prints {
                    row("printer", "3D prints", prints, id: "project-prints") { pushPage?(.printer) }
                }
                if let repo = standing.repo {
                    row("chevron.left.forwardslash.chevron.right", "Code", repo, id: "project-code") {
                        if let u = URL(string: "https://github.com/" + repo) { openURL(u) }
                    }
                }
                }
            }
        }
    }

    private func row(_ icon: String, _ name: String, _ fact: String, id: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.nx(.callout)).foregroundStyle(Kit.muted).frame(width: 26)
                Text(name).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1)
                Spacer(minLength: 8)
                Text(fact).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1).truncationMode(.middle)
            }
            .frame(minHeight: max(44, space.row))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    // MARK: reading

    /// A stopped timer asked for a notebook entry on this project: open the sheet with it, once the page has settled.
    private func takeAsk() {
        guard model.canLog, let a = NotebookAsk.shared.pending, a.project == workstream.id else { return }
        NotebookAsk.shared.pending = nil
        asked = a
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            writing = true
        }
    }

    private func load() async {
        let root = store.folder, folder = workstream.folder, id = workstream.id
        standing = Projects.standing(DataFolder.text(root, folder + "/workstream.yaml") ?? "")
        log = Projects.log(folder: folder, files: DataFolder.files(root, in: folder).map { $0.path }) { DataFolder.text(root, $0) }
        notes = DataFolder.text(root, folder + "/notes.md") ?? ""
        decisions = WorkstreamText.decisions(notes)
        let got = await Task.detached(priority: .userInitiated) { () -> ([JSONValue], Facts) in
            (ProjectMessages.read(id, folder: root), Self.facts(id, folder: folder, root: root))
        }.value
        guard !Task.isCancelled else { return }
        messages = got.0
        facts = got.1
    }

    nonisolated private static func facts(_ id: String, folder: String, root: URL) -> Facts {
        var out = Facts()
        if FileManager.default.fileExists(atPath: root.appendingPathComponent(folder + "/build/build.yaml").path),
           let v = try? SharedBackend.shared.call("workshopGet", [("id", .string(id))], folder: root), let sum = Workshop.build(v)?.sum, sum.cost > 0 {
            out.cost = Workshop.money(sum.cost, sum.currency) + (sum.left > 0 ? ", \(Workshop.money(sum.left, sum.currency)) to buy" : "")
        }
        // (a core older than the prints on a project's page says nothing of them)
        if let v = try? SharedBackend.shared.call("projGet", [("id", .string(id))], folder: root), let p = v["prints"] {
            let queued = p["queued"]?.array?.count ?? 0, ended = p["ended"]?.array?.count ?? 0
            var said: [String] = []
            if let now = p["now"]?["words"]?.string { said.append(now) }
            if queued > 0 { said.append("\(queued) queued") }
            if ended > 0 && said.isEmpty { said.append("\(ended) printed") }
            if !said.isEmpty { out.prints = said.joined(separator: ", ") }
        }
        return out
    }
}

/// A part's name on this page, and the quiet words after it ("3", "2 steps in two weeks").
struct ProjectHead: View {
    let title: String
    var said: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.nx(.headline)).foregroundStyle(Kit.ink).fixedSize().accessibilityAddTraits(.isHeader)
            if let said { Text(said).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1) }
            Spacer(minLength: 0)
        }
    }
}

/// A word to press with no shape of its own, with a finger's room round it.
struct ProjectQuietButton: View {
    let title: String
    var icon: String?
    let id: String
    let run: () -> Void

    var body: some View {
        Button(action: run) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).imageScale(.small) }
                Text(title)
            }
            .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

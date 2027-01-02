import SwiftUI
import NexusCore

/// A subject's page in the new look (project files new-look/mockups/ipad-sidebar-light.png, iphone-subjects-light.png): the subject
/// in its colour with where it stands (open tasks, the next key date, cards due), then Overview | Tasks | Notebooks | Study | Files.
/// Overview puts together what is next, the study units, the subject's notebooks (matched by name: NexusCore SubjectNotebooks) and
/// its files; each other tab is that part's own screen (the workstream's task tree, the notebooks, the Study page, the folder).
struct SubjectPage: View {
    let workstreamId: String
    let go: (Screen) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.space) private var space
    @Environment(\.selectScreen) private var selectScreen
    /// the tab this page is in, whose Browser page Sites opens (the iPad's tabs; nil on the iPhone)
    @Environment(\.browserTab) private var browserTab
    /// Which part shows, kept per subject (SubjectNav): the sidebar's parts inside the subject pick it too, and it stays when a
    /// page opened from it closes or a board over it closes.
    private var tab: Binding<Tab> {
        Binding(get: { SubjectNav.shared.tab(workstreamId) }, set: { SubjectNav.shared.tabs[workstreamId] = $0 })
    }
    @State private var notebooks: [String] = []
    @State private var boards: [Notebook.BoardRef] = []
    @State private var actions = NotebookActions()
    @State private var wsActions = WorkstreamActions()
    /// a class's mistakes (the Mistakes stack's, mistakeStack), the Study card's Mistakes fact; nil on a core without it
    @State private var mistakes: MistakeStack.Stack?
    /// a Coursera course's outline (CourseraSection); nil for every other subject, and on a core without it
    @State private var coursera: CourseraOutline?
    /// what its syllabus said, for a course made from one
    @State private var said: CourseSaid?
    /// an IA's Add feedback, open
    @State private var iaSheet: IASheetStart?
    @State private var reviewing = false

    /// a side project's page: how many tests it has (nil: not read, or a core without them), and whether it has a page in the Workshop
    @State private var trials: Int?
    @State private var hasBuild = false
    @State private var projectModel = ProjectPageModel()
    @State private var noteActions = ClassNoteActions()
    /// what decides a class's layout, read off its files; nil until it is (then nothing is drawn: no other layout first)
    @State private var course: CourseKind?

    private struct CourseKind: Equatable {
        let id: String
        /// it keeps a stage or a goal in workstream.yaml
        let log: Bool
        /// it has a Coursera outline
        let outline: Bool
        /// each class's as last read, so coming back to one draws at once
        @MainActor static var kept: [String: CourseKind] = [:]
    }
    private func kind(_ w: Workstream) -> CourseKind? { course?.id == w.id ? course : CourseKind.kept[w.id] }

    /// (Tests and Queries are a side project's, each once it has something)
    enum Tab: String, Hashable { case overview, tasks, tests, queries, notebooks, study, grades, files }

    /// A tab he turned off for this subject (nexus.yaml `sidebar: tabs:`, the laptop's right-click on a tab); Overview never is.
    static func isOff(_ subject: String, _ t: Tab) -> Bool {
        t != .overview && (SidebarLayoutModel.shared.layout.tabs[subject] ?? []).contains(t.rawValue)
    }

    private var lib: StudyLibrary { StudyLibrary.shared }

    /// the iPhone's page (Dec 30 2026): its name in the bar, one row of tabs, and parts that fold
    private var phone: Bool { Device.isPhone && size == .compact }

    var body: some View {
        if let w = store.workstream(workstreamId) {
            page(w)
        } else {
            EmptyNote(title: "This subject is not in the folder", detail: "It may have been renamed or moved on the laptop.", icon: "questionmark.folder")
        }
    }

    private func tabs(_ w: Workstream) -> [(Tab, String)] {
        // a class's first part is its Home (Study first, then what its teachers sent and its Drive), as on the laptop (Dec 9 2026)
        var t: [(Tab, String)] = [(.overview, w.kind == "class" ? "Home" : "Overview")]
        if isProject(w) || isClass(w) {
            let n = store.planning.openCount(w.id)
            t.append((.tasks, n > 0 ? "Tasks \(n)" : "Tasks"))
            if isProject(w), (trials ?? 0) > 0 || tab.wrappedValue == .tests { t.append((.tests, "Tests")) }
            if isProject(w), QueriesModel.shared.shows(w.id) || tab.wrappedValue == .queries { t.append((.queries, "Queries")) }
        } else {
            t.append((.tasks, "Tasks"))
        }
        t.append((.notebooks, "Notebooks"))
        if lib.study(w.id) != nil { t.append((.study, "Study")) }
        if Grades.has(store, w) { t.append((.grades, "Grades")) }
        t.append((.files, "Files"))
        let now = tab.wrappedValue
        return t.filter { $0.0 == now || !Self.isOff(w.id, $0.0) }
    }

    /// a side project: its own head and its own overview (ProjectPage), as on the laptop (Dec 28 2026)
    private func isProject(_ w: Workstream) -> Bool { w.kind == "project" && IA.kind(w) == nil }

    /// a class in its new layout (Dec 28 2026); a course that keeps a log or an outline, and an IA, keep their own pages
    private func isClass(_ w: Workstream) -> Bool { w.kind == "class" && IA.kind(w) == nil && kind(w).map { !$0.log && !$0.outline } == true }

    /// a class whose files aren't read yet
    private func undecided(_ w: Workstream) -> Bool { w.kind == "class" && IA.kind(w) == nil && kind(w) == nil }

    @ViewBuilder
    private func page(_ w: Workstream) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if undecided(w) {
                Color.clear.frame(height: 1)
            } else if phone {
                phoneTop(w)
            } else if isProject(w) || isClass(w) {
                projectHead(w)
            } else {
                header(w)
                    .padding(.horizontal, size == .regular ? 28 : 16)
                    .padding(.top, 4)
            }
            Group { if undecided(w) { Color.clear } else { part(w) } }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity)
        }
        .background(Kit.page)
        .navigationTitle(w.name)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(SubjectName(name: w.name, dot: store.color(workstream: w.id), phone: phone, taken: barRoom(w)))
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if isClass(w) { classBar(w) } else if !undecided(w) { otherBar(w) }
                // the workstream's menu (the laptop's ⋯ on a subject page)
                Menu {
                    if phone && isProject(w) { projectMenu(w) }
                    if isClass(w) { classMenu(w) } else if phone && canLearn(w) {
                        learnAndReview(w)
                        Divider()
                    }
                    WorkstreamMenu(workstream: w, actions: wsActions)
                    if isProject(w) && trials == 0 && store.snapshot.readOnlyReason == nil {
                        Button { withAnimation(Kit.spring) { tab.wrappedValue = .tests } } label: { Label("Start a test log", systemImage: "chart.bar") }
                    }
                } label: { Label("Workstream", systemImage: phone ? "ellipsis" : "ellipsis.circle") }
                    .accessibilityIdentifier("ws-menu")
            }
        }
        .workstreamPrompts(wsActions, store: store)
        .sheet(item: $iaSheet) { IAFeedbackSheet(start: $0) }
        .classReview(w.id, asked: $reviewing)
        .onAppear {
            // a workstream made from here opens in the sidebar (which steps inside it) on the iPad; pushed on the iPhone's tab
            wsActions.made = { id in if let selectScreen { selectScreen(.subject(id)) } else { go(.subject(id)) } }
        }
        .spanishAutoSetup(w.id)
        .notebookPrompts(actions, store: store)
        .oneNoteImport(actions, store: store, go: go)
        .classNotePrompts(noteActions, in: w, store: store)
        .task(id: "\(w.id)|\(store.notebooksVersion)|\(store.snapshot.loadedAt)") { readNotebooks(w) }
        // (on the page, which is always there, never on the section it decides)
        .task(id: "\(w.id)|\(store.snapshot.loadedAt)") {
            await readKind(w)
        }
        .task(id: "\(w.id)|\(store.snapshot.loadedAt)|\(tab.wrappedValue.rawValue)") { if isProject(w) { await readProject(w) } }
        // (Queries is a tab once there is something in it: asked here, on the page that is always there)
        .task(id: w.id) { if isProject(w) { await QueriesModel.shared.watch(w.id) } }
    }

    private func addTask(_ w: Workstream) -> some View {
        Button { store.capture = .init(workstream: w.id, parent: nil, plan: nil) } label: { Label("Task", systemImage: "plus") }
            .disabled(store.snapshot.readOnlyReason != nil)
    }

    // MARK: the iPhone's top

    private func phoneTop(_ w: Workstream) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PhoneTabRow(items: tabs(w), selection: tab) {
                if w.parked { Chip(text: "Parked", icon: "pause.circle", strong: true).padding(.leading, 12).padding(.trailing, 4) }
            }
            // (a project says where it stands on its Overview, a class on its Home)
            if !isProject(w) && !isClass(w) && tab.wrappedValue == .overview {
                Text(summary(w)).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(2)
                    .padding(.horizontal, phoneEdge).padding(.vertical, 10)
            }
        }
    }

    /// What the bar's buttons take of its row (`PhonePage.nameRoom`), with ⋯ always there; Learn and Review are in it on the iPhone.
    private func barRoom(_ w: Workstream) -> CGFloat {
        !isProject(w) && !isClass(w) && IA.kind(w) != nil ? 166 : 112
    }

    /// The first of the iPhone's ⋯: what left the band and the bar.
    @ViewBuilder
    private func projectMenu(_ w: Workstream) -> some View {
        addTask(w)
        Button { ask(.brief) } label: { Label("Brief", systemImage: "note.text") }
            .accessibilityIdentifier("project-menu-brief")
        Button { ask(.claude) } label: { Label("Its own Claude", systemImage: "sparkles") }
            .accessibilityIdentifier("project-menu-claude")
        if store.snapshot.readOnlyReason == nil {
            Button { ask(.details) } label: { Label("Goal and milestone", systemImage: "pencil") }
                .accessibilityIdentifier("project-menu-details")
        }
        if hasBuild {
            Button { go(.workshop(w.id)) } label: { Label("Workshop", systemImage: "cube") }
                .accessibilityIdentifier("project-workshop")
        }
        Divider()
    }

    private func ask(_ p: ProjectPanel) {
        tab.wrappedValue = .overview
        projectModel.ask = p
    }

    /// the bar's buttons on every page but a class's
    @ViewBuilder
    private func otherBar(_ w: Workstream) -> some View {
        if isProject(w) { projectBar(w) }
        if !(phone && isProject(w)) { addTask(w) }
        // the subject's Learn course, all its lessons, from any part of its page (it was Study › its shelf › Learn the course)
        // (with + and Add feedback they don't fit beside the name on the iPhone: there they are in ⋯, as on a class's page)
        if !phone && LearnMap.learnable(w) && !SubjectPage.isOff(w.id, .study) {
            Button { go(.learn(w.id, "")) } label: {
                // its word too on the iPad; the iPhone's bar has room for the mark only
                if Device.isPhone { Label("Learn", systemImage: "graduationcap") } else { Label("Learn", systemImage: "graduationcap").labelStyle(.titleAndIcon) }
            }
            .accessibilityIdentifier("subject-page-learn")
        }
        let due = lib.due(w.id)
        if !phone && due > 0 {
            Button { reviewing = true } label: { Text("Review \(due)") }
                .buttonStyle(.kitPrimary)
                .disabled(!lib.canWrite(store))
                .accessibilityIdentifier("subject-review")
        }
        if IA.kind(w) != nil { IAAddButton { iaSheet = IASheetStart(workstream: w.id) } }
    }

    @ViewBuilder
    private func part(_ w: Workstream) -> some View {
        switch tab.wrappedValue {
        case .overview: home(w)
        case .tasks: if isClass(w) { ClassTasks(workstream: w) } else { WorkstreamView(workstreamId: w.id, inPage: true) }
        case .tests: projectTab("project-tests") { TestLogSection(workstream: w) }
        case .queries: projectTab("project-queries") { QueriesCard(project: w.id) }
        case .notebooks: if isClass(w) { ClassNotebooks(workstream: w, notebooks: notebooks, actions: actions) } else { notebooksTab(w) }
        case .study: StudyPage(workstreamId: w.id, inPage: true)
        case .grades: GradesView(workstreamId: w.id)
        case .files: if isClass(w) { ClassFiles(workstream: w, go: go) } else { FilesView(path: w.folder, go: go, inPage: true) }
        }
    }

    @ViewBuilder
    private func home(_ w: Workstream) -> some View {
        if isClass(w) { classHome(w) } else if IA.kind(w) != nil { iaOverview(w) } else if isProject(w) { projectPage(w) } else { overview(w) }
    }

    // MARK: a class

    private func classHome(_ w: Workstream) -> some View {
        ClassHome(workstream: w, notebooks: notebooks, actions: actions, wsActions: wsActions, noteActions: noteActions, go: go,
                  open: { t in withAnimation(Kit.spring) { tab.wrappedValue = t } }) {
            PageSources(name: w.name, go: go)
            sitesCard(w)
            spanishCard(w)
        } facts: {
            if let said { CourseFactsCard(said: said) }
        }
        .id(w.id)
    }

    private func readKind(_ w: Workstream) async {
        let root = store.folder, file = w.folder + "/workstream.yaml"
        var log = false
        if w.kind == "class" {
            log = await Task.detached(priority: .userInitiated) {
                let s = Projects.standing(DataFolder.text(root, file) ?? "")
                return s.stage != nil || s.goal != nil
            }.value
        }
        // (enough to know its page: the outline can take a moment)
        if log, kind(w) == nil { course = CourseKind(id: w.id, log: true, outline: false) }
        // a busy core never holds the page back for long: without a log it is a class's
        let late = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled, w.kind == "class", kind(w) == nil { course = CourseKind(id: w.id, log: log, outline: false) }
        }
        defer { late.cancel() }
        let o = await CourseraCalls.outline(w.id, folder: root)
        guard !Task.isCancelled else { return }
        if coursera != o { coursera = o }
        guard w.kind == "class" else { return }
        let facts = await CourseFactsCard.read(w.id, folder: root)
        guard !Task.isCancelled else { return }
        if said != facts { said = facts }
        let now = CourseKind(id: w.id, log: log, outline: o != nil)
        CourseKind.kept[w.id] = now
        if course != now { course = now }
    }

    /// A class's bar: Start studying on Home and Study, New task on Tasks (Notebooks and Files bring their own), the rest in ⋯.
    @ViewBuilder
    private func classBar(_ w: Workstream) -> some View {
        if lib.study(w.id) != nil && !Self.isOff(w.id, .study) && (tab.wrappedValue == .overview || tab.wrappedValue == .study) {
            ClassStartButton(workstreamId: w.id)
        }
        if tab.wrappedValue == .tasks && store.snapshot.readOnlyReason == nil {
            Button { store.capture = .init(workstream: w.id, parent: nil, plan: nil) } label: {
                if Device.isPhone { Label("New task", systemImage: "plus") } else { Label("New task", systemImage: "plus").labelStyle(.titleAndIcon) }
            }
            .modifier(BarMain(plain: phone))
            .accessibilityIdentifier("class-new-task")
        }
    }

    @ViewBuilder
    private func classMenu(_ w: Workstream) -> some View {
        Button { store.capture = .init(workstream: w.id, parent: nil, plan: nil) } label: { Label("Add a task", systemImage: "plus") }
            .disabled(store.snapshot.readOnlyReason != nil)
            .accessibilityIdentifier("class-add-task")
        Button { noteActions.ask() } label: { Label("New note", systemImage: "square.and.pencil") }
            .disabled(store.snapshot.readOnlyReason != nil)
            .accessibilityIdentifier("class-new-note")
        Button { actions.oneNote = w } label: { Label("Import from OneNote…", systemImage: "book.closed") }
            .disabled(store.snapshot.readOnlyReason != nil)
            .accessibilityIdentifier("import-onenote")
        learnAndReview(w)
        if Device.isPhone && lib.study(w.id) != nil { ClassStartLength() }
        Divider()
    }

    private func canLearn(_ w: Workstream) -> Bool { (LearnMap.learnable(w) && !Self.isOff(w.id, .study)) || lib.due(w.id) > 0 }

    /// the menu's rows for the subject's course and the cards due
    @ViewBuilder
    private func learnAndReview(_ w: Workstream) -> some View {
        if LearnMap.learnable(w) && !Self.isOff(w.id, .study) {
            Button { go(.learn(w.id, "")) } label: { Label("Learn", systemImage: "graduationcap") }
                .accessibilityIdentifier("subject-page-learn")
        }
        let due = lib.due(w.id)
        if due > 0 {
            Button { reviewing = true } label: { Label("Review \(due)", systemImage: "rectangle.on.rectangle") }
                .disabled(!lib.canWrite(store))
                .accessibilityIdentifier("subject-review")
        }
    }

    // MARK: a side project

    private func readProject(_ w: Workstream) async {
        let folder = store.folder, id = w.id
        hasBuild = FileManager.default.fileExists(atPath: folder.appendingPathComponent(w.folder + "/build/build.yaml").path)
        let n = await Task.detached(priority: .utility) { () -> Int? in
            guard let v = try? SharedBackend.shared.call("trials", [("id", .string(id))], folder: folder) else { return nil }
            return TestLog.summaries(v)?.count
        }.value
        // projLog with no project refuses without writing; a core older than the laptop's doesn't know it
        let can = await Task.detached(priority: .utility) { SharedBackend.shared.knows("projLog", folder: folder) }.value
        guard !Task.isCancelled else { return }
        trials = n
        projectModel.canLog = can
    }

    /// (a side project's and a class's) One row: its dot, its name and the parts; under the name where they don't fit beside it.
    private func projectHead(_ w: Workstream) -> some View {
        let name = HStack(spacing: 10) {
            Circle().fill(store.color(workstream: w.id)).frame(width: 10, height: 10)
            Text(w.name).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            if w.parked { Chip(text: "Parked", icon: "pause.circle", strong: true) }
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) {
                name.fixedSize()
                KitSwitch(items: tabs(w), selection: tab, tall: true).fixedSize()
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 8) {
                name
                ScrollViewReader { reader in
                    ScrollView(.horizontal, showsIndicators: false) { KitSwitch(items: tabs(w), selection: tab, tall: true) }
                        .onAppear { reader.scrollTo(tab.wrappedValue) }
                        .onChange(of: tab.wrappedValue) { _, now in withAnimation(Kit.spring) { reader.scrollTo(now) } }
                }
            }
        }
        .padding(.horizontal, space.colPad)
        .padding(.top, 4)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private func projectBar(_ w: Workstream) -> some View {
        if hasBuild && !phone {
            Button { go(.workshop(w.id)) } label: {
                if Device.isPhone { Label("Workshop", systemImage: "cube") } else { Label("Workshop", systemImage: "cube").labelStyle(.titleAndIcon) }
            }
            .accessibilityIdentifier("project-workshop")
        }
        if projectModel.canLog && store.snapshot.readOnlyReason == nil {
            Button {
                withAnimation(Kit.spring) { tab.wrappedValue = .overview }
                projectModel.writeStep = true
            } label: {
                if Device.isPhone { Label("Log a step", systemImage: "square.and.pencil") } else { Text("Log a step") }
            }
            .modifier(BarMain(plain: phone))
            .accessibilityIdentifier("project-log-step")
        }
    }

    private func projectTab(_ id: String, @ViewBuilder _ content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap) { content() }
                .frame(maxWidth: 900, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, space.colPad)
                .padding(.top, 8)
                .padding(.bottom, Device.isPhone ? 90 : 64)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(id)
        }
    }

    private func projectPage(_ w: Workstream) -> some View {
        ProjectPage(workstream: w, model: projectModel, actions: wsActions, open: { t in withAnimation(Kit.spring) { tab.wrappedValue = t } }, lead: { clientRow(w) }) {
            // what the overview of every subject shows, each only when there is something
            courseraPart(w)
            studyCard(w)
            spanishCard(w)
            PageSources(name: w.name, go: go)
            if !notebooks.isEmpty { notebooksCard(w) }
            filesCard(w)
            sitesCard(w)
        }
    }

    // MARK: the head

    private func header(_ w: Workstream) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Circle().fill(store.color(workstream: w.id)).frame(width: 14, height: 14)
                Text(w.name).font(.nx(size: size == .regular ? 40 : 32, .bold, display: true, relativeTo: .largeTitle)).foregroundStyle(Kit.ink).lineLimit(2)
            }
            HStack(spacing: 8) {
                if w.parked { Chip(text: "Parked", icon: "pause.circle", strong: true) }
                Text(summary(w)).font(.nx(.body)).foregroundStyle(Kit.muted)
            }
            // (six parts don't fit an iPhone's width: the one picked comes into sight, Grades stood cut in half)
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    KitSwitch(items: tabs(w), selection: tab)
                }
                .onAppear { reader.scrollTo(tab.wrappedValue) }
                .onChange(of: tab.wrappedValue) { _, now in withAnimation(Kit.spring) { reader.scrollTo(now) } }
            }
            .padding(.bottom, 12)
        }
    }

    /// "6 open tasks, unit test in 6 days. 12 cards due."
    private func summary(_ w: Workstream) -> String {
        let p = store.planning
        let n = p.openCount(w.id)
        var parts = [n == 1 ? "1 open task" : "\(n) open tasks"]
        // the questions its Claude left stand in its Tasks list too, and aren't counted as tasks ("2 open tasks" stood over three rows)
        let asked = store.snapshot.tasks.values.filter { $0.workstream == w.id && !$0.done && Projects.isQuestion($0) }.count
        if asked > 0 { parts.append(asked == 1 ? "1 question for you" : "\(asked) questions for you") }
        if let key = p.keyDates.first(where: { $0.workstream == w.id && ($0.due ?? "") >= store.today }), let due = key.due {
            let days = Days.between(store.today, due)
            parts.append(key.title + " " + (days == 0 ? "today" : days == 1 ? "tomorrow" : "in \(days) days"))
        }
        var line = parts.joined(separator: ", ") + "."
        let due = lib.due(w.id)
        if due > 0 { line += " \(due) card\(due == 1 ? "" : "s") due." }
        return line
    }

    // MARK: Overview

    /// a client's project: the row back to the client, in Clients' own columns on the iPad, on top of this page on the iPhone
    @ViewBuilder private func clientRow(_ w: Workstream) -> some View {
        if let c = ClientProject.client(of: w, among: ClientsLibrary.shared.clients, in: store.snapshot) {
            Button {
                if size == .regular { ClientsLibrary.shared.ask = .overview(client: c.id); go(.clients) } else { go(.client(c.id)) }
            } label: {
                HStack(spacing: 12) {
                    ClientTile(client: c)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.name).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                        Text("Its people, requests and updates").font(.nx(.caption)).foregroundStyle(Kit.muted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.nx(.caption, .semibold)).foregroundStyle(Kit.faint)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("subject-client")
        }
    }

    private func overview(_ w: Workstream) -> some View {
        ScrollView {
            if w.kind == "person" {
                personPage(w)
            } else if size == .regular {
                // a project's page fills the width (Dec 11 2026): where it stands and its log on the left, how it's moving, its
                // questions and messages on the right, above the notebooks and decisions (the laptop's project page does the same)
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 24) {
                        clientRow(w)
                        courseraPart(w)
                        if let said { CourseFactsCard(said: said) }
                        project(w, .main)
                        if w.kind == "class" { asks(w); studyCard(w); nextUp(w); spanishCard(w); TeachersFeed(workstream: w) } else { asks(w); nextUp(w); studyCard(w); spanishCard(w) }
                    }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    VStack(alignment: .leading, spacing: 24) {
                        project(w, .side); notebooksCard(w); PageSources(name: w.name, go: go)
                        if w.kind == "class" { InDrive(workstream: w) }
                        DecisionsCard(workstream: w, actions: wsActions); filesCard(w); sitesCard(w)
                    }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 28)
            } else {
                PartStack(phone: phone, spacing: 22, close: 2) {
                    clientRow(w)
                    courseraPart(w)
                    if let said { CourseFactsCard(said: said) }
                    project(w)
                    if w.kind == "class" {
                        asks(w); studyCard(w); nextUp(w); spanishCard(w); TeachersFeed(workstream: w); InDrive(workstream: w); PageSources(name: w.name, go: go); notebooksCard(w)
                    } else {
                        asks(w); nextUp(w); PageSources(name: w.name, go: go); notebooksCard(w); studyCard(w); spanishCard(w)
                    }
                    DecisionsCard(workstream: w, actions: wsActions); filesCard(w); sitesCard(w)
                }
                    .padding(.horizontal, phone ? phoneEdge : 16)
                    .padding(.bottom, 90)
            }
        }
    }

    /// Coursera on a course's page: what is next, the outline with his ticks, the bench, the book (CourseraSection)
    @ViewBuilder
    private func courseraPart(_ w: Workstream) -> some View {
        if let o = coursera, o.id == w.id {
            CourseraSection(outline: o, workstream: w, go: go, study: { withAnimation(Kit.spring) { tab.wrappedValue = .study } })
        }
    }

    /// An IA's Overview: its feedback first (IAPage.swift), then what's next, its questions, notebooks and files.
    private func iaOverview(_ w: Workstream) -> some View {
        IAOverview(workstream: w, sheet: $iaSheet) {
            nextUp(w)
            ProjectPart(workstream: w, part: size == .regular ? .main : .all, plain: true)
        } side: {
            PageSources(name: w.name, go: go)
            if size == .regular { ProjectPart(workstream: w, part: .side, plain: true) }
            notebooksCard(w)
            DecisionsCard(workstream: w, actions: wsActions)
            filesCard(w)
            sitesCard(w)
        }
    }

    /// A side project's stage, questions for you and log (the laptop's subject page shows them for a project), and the same for a
    /// course with a goal or a stage (Dec 21: his Coursera courses moved from Projects to Courses, keeping their log; a school
    /// course's dated notes alone don't count, as on the laptop's Screens.tsx courseLog).
    @ViewBuilder
    private func project(_ w: Workstream, _ part: ProjectPart.Part = .all) -> some View {
        if w.kind == "project" || keepsLog(w) { ProjectPart(workstream: w, part: part) }
    }

    /// the questions a Claude left about it (ClaudeAsks); a page with a ProjectPart shows its own there
    @ViewBuilder
    private func asks(_ w: Workstream) -> some View {
        if w.kind != "project" && !keepsLog(w) { ClaudeAsksCard(subject: w.id) }
    }

    private func keepsLog(_ w: Workstream) -> Bool {
        w.kind == "class" && kind(w)?.log == true
    }

    /// A person: where things stand first, then one timeline of all that happened, with the page's other parts beside it (the iPad)
    /// or under it (PersonOverview; Dec 23 2026, the laptop's Person.tsx).
    private func personPage(_ w: Workstream) -> some View {
        PersonOverview(name: w.name, aliases: w.aliases, workstream: w, actions: wsActions, go: go) {
            nextUp(w)
            notebooksCard(w)
            PageSources(name: w.name, go: go)
            DecisionsCard(workstream: w, actions: wsActions)
            filesCard(w)
            sitesCard(w)
        }
        .padding(.horizontal, size == .regular ? 28 : 16)
        .padding(.bottom, size == .regular ? 28 : 90)
    }

    /// A part of an older page: its heading over a card, or on the iPhone a fold with the heading's link under what it holds.
    private func card(_ title: String, _ id: String, count: String? = nil, startsOpen: Bool = false, link: String?, action: (() -> Void)? = nil,
                      @ViewBuilder content: @escaping () -> some View) -> some View {
        VStack(alignment: .leading, spacing: phone ? 0 : 10) {
            PagePart(title, page: "subject", id: id, count: count, startsOpen: startsOpen) { cardHead(title, link: link, action: action) } content: {
                content()
                if phone, let link, let action {
                    ProjectQuietButton(title: link == "Browser" ? "Open Browser" : "\(link) \(title.lowercased())", icon: "chevron.right", id: "part-link-\(id)", run: action)
                }
            }
        }
    }

    private func cardHead(_ title: String, link: String?, action: (() -> Void)? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
            Spacer()
            if let link, let action {
                Button(link, action: action).font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent).buttonStyle(.borderless)
            }
        }
    }

    /// The subject's next tasks: planned soonest, then due soonest, then the file's order.
    private func next(_ w: Workstream) -> [NexusTask] {
        let open = store.planning.open.filter { $0.shows(in: w.id) }
        func when(_ t: NexusTask) -> String { ([t.plannedDays.min(), t.due].compactMap { $0 }.min()) ?? "9999" }
        return Array(open.sorted { (when($0), $0.order) < (when($1), $1.order) }.prefix(3))
    }

    private func nextUp(_ w: Workstream) -> some View {
        card("Next up", "next", startsOpen: true, link: "All") { withAnimation(Kit.spring) { tab.wrappedValue = .tasks } } content: {
            let list = next(w)
            VStack(spacing: 0) {
                if list.isEmpty {
                    Text("Nothing open here.").font(.nx(.callout)).foregroundStyle(Kit.muted).frame(maxWidth: .infinity, alignment: .leading).padding(16)
                }
                ForEach(Array(list.enumerated()), id: \.element.id) { i, t in
                    if i > 0 { Kit.line.frame(height: 1).padding(.leading, 52) }
                    TaskRow(task: t, showWorkstream: false)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                        .onTapGesture { store.openTaskId = t.id }
                }
            }
            .kitSurface()
        }
    }

    @ViewBuilder
    private func studyCard(_ w: Workstream) -> some View {
        if let s = lib.study(w.id) {
            let waits: Int = lib.due(w.id)
            card("Study", "study", count: waits > 0 ? "\(waits) due" : nil, link: "Open") { withAnimation(Kit.spring) { tab.wrappedValue = .study } } content: {
                VStack(alignment: .leading, spacing: 12) {
                    let units = s.units ?? []
                    if units.isEmpty {
                        Text("Units show here once study/units.yaml lists them.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                    } else {
                        let done = units.filter { $0.status == "done" }.count, part = units.filter { $0.status == "partial" }.count
                        HStack(spacing: 14) {
                            UnitRing(done: done, part: part, total: units.count)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Units covered").font(.nx(.headline)).foregroundStyle(Kit.ink)
                                Text("\(done) done\(part > 0 ? ", \(part) partly" : ""), of \(units.count)").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                            }
                        }
                        if let now = StudyUnits.current(units), let u = units.first(where: { $0.code == now }) {
                            HStack(spacing: 8) {
                                UnitChip(code: u.code, status: "now", color: store.color(workstream: w.id))
                                Text(u.title).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1)
                            }
                        }
                    }
                    let due = lib.due(w.id)
                    if due > 0 {
                        Text("\(due) card\(due == 1 ? "" : "s") to review").font(.nx(.subheadline)).foregroundStyle(Theme.accent)
                    }
                    // a class's Home starts with studying it (the laptop's Home tools, Dec 9 2026): a block for this class
                    if w.kind == "class" && !(s.units ?? []).isEmpty {
                        StartStudyingRow(workstreamId: w.id).buttonStyle(.plain)
                    }
                    // a class's mistakes, opening its own stack (the laptop's At a glance › Mistakes)
                    if let m = mistakes, m.total > 0 {
                        NavigationLink { MistakesView(workstreamId: w.id) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "flag").foregroundStyle(Theme.accent)
                                Text(MistakeStack.fact(m)).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.nx(.caption)).foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("facts-mistakes")
                    }
                }
                // on the card's stack, which is always there with the card (never on the row it decides)
                .task(id: "\(w.id)|\(w.kind ?? "")|\(BankLibrary.shared.version)") {
                    mistakes = w.kind == "class" ? await MistakesView.read(w.id, folder: store.folder) : nil
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .kitSurface()
            }
        }
    }

    private func notebooksCard(_ w: Workstream) -> some View {
        card("Notebooks", "notebooks", count: notebooks.isEmpty ? nil : "\(notebooks.count)", link: notebooks.isEmpty ? nil : "All") { withAnimation(Kit.spring) { tab.wrappedValue = .notebooks } } content: {
            if boards.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(notebooks.isEmpty ? "No notebook is named for \(w.name) yet. A notebook called \(w.name.components(separatedBy: " ")[0]) shows here."
                                           : "Its notebooks have no boards yet.")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted)
                    if notebooks.isEmpty {
                        Button("New notebook…") { actions.ask(.notebook, in: BoardFormat.notebooks) }.buttonStyle(.kit)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .kitSurface()
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: size == .regular ? 160 : 140), spacing: 14)], spacing: 14) {
                    ForEach(boards.prefix(4)) { b in BoardCard(b: b, actions: actions, share: {}) }
                }
            }
        }
    }

    /// Spanish study, when the subject has it (a Spanish class sets it up itself: SpanishAutoSetup).
    @ViewBuilder
    private func spanishCard(_ w: Workstream) -> some View {
        if SpanishLibrary.shared.workstream(w.id) != nil {
            card("Spanish", "spanish", link: nil) {
                NavigationLink { SpanishHome(workstreamId: w.id) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "character.bubble").font(.system(size: 18)).foregroundStyle(Kit.muted)
                            .frame(width: 38, height: 38).background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                        Text("Check, tutor, writing, skills").font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                        Spacer()
                        Image(systemName: "chevron.right").font(.nx(.caption, .semibold)).foregroundStyle(Kit.faint)
                    }
                    .padding(12)
                    .kitSurface()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("workstream-spanish")
            }
        }
    }

    private func filesCard(_ w: Workstream) -> some View {
        card("Files", "files", link: "All") { withAnimation(Kit.spring) { tab.wrappedValue = .files } } content: {
            Button { withAnimation(Kit.spring) { tab.wrappedValue = .files } } label: {
                HStack(spacing: 12) {
                    Image(systemName: "folder").font(.system(size: 18)).foregroundStyle(Kit.muted)
                        .frame(width: 38, height: 38).background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(w.folder.components(separatedBy: "/").last ?? w.folder).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                        Text(w.folder).font(.nx(.caption)).foregroundStyle(Kit.muted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.nx(.caption, .semibold)).foregroundStyle(Kit.faint)
                }
                .padding(12)
                .kitSurface()
            }
            .buttonStyle(.plain)
        }
    }

    /// The sites pinned to this class in the Nexus Browser (nexus-bookmarks.yaml, as on the laptop's subject page): a tap opens
    /// one in Browser, Browser opens this class's space there.
    @ViewBuilder
    private func sitesCard(_ w: Workstream) -> some View {
        let sites = WebLists.parseBookmarks(DataFolder.text(store.folder, WebLists.bookmarksFile)).filter { $0.subject == w.id }
        if !sites.isEmpty {
            card("Sites", "sites", count: "\(sites.count)", link: "Browser") { BrowserModel.bringStart(w.id, in: browserTab); go(.browser) } content: {
                VStack(spacing: 0) {
                    ForEach(Array(sites.prefix(6).enumerated()), id: \.element.id) { i, b in
                        if i > 0 { Divider().padding(.leading, 56) }
                        Button {
                            if let u = URL(string: b.url) { BrowserModel.bring(u, in: browserTab); go(.browser) }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "globe").font(.system(size: 16)).foregroundStyle(Kit.muted)
                                    .frame(width: 34, height: 34).background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(b.name).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                                    Text(WebLists.site(b.url)).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1)
                                }
                                Spacer()
                            }
                            .padding(10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("subject-site")
                    }
                }
                .kitSurface()
            }
        }
    }

    // MARK: Notebooks

    @ViewBuilder
    private func notebooksTab(_ w: Workstream) -> some View {
        if notebooks.count == 1 {
            NotebookPage(path: notebooks[0], go: go)
        } else {
            List {
                if notebooks.isEmpty {
                    Text("No notebook is named for \(w.name) yet.").foregroundStyle(.secondary)
                    Button("New notebook…") { actions.ask(.notebook, in: BoardFormat.notebooks) }
                }
                ForEach(notebooks, id: \.self) { p in
                    Button { go(.notebook(p)) } label: {
                        Label((p as NSString).lastPathComponent, systemImage: "book.closed").foregroundStyle(Kit.ink)
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
    }

    /// The notebooks filed under this subject or named for it, and their first boards (one listing per top notebook).
    private func readNotebooks(_ w: Workstream) {
        let root = store.folder
        let tops = Notebook.top(root).map { Notebook.level(root, $0) }
        let filed = Dictionary(tops.compactMap { l in l.subject.map { (l.path, $0) } }, uniquingKeysWith: { a, _ in a })
        notebooks = SubjectNotebooks.match(id: w.id, name: w.name, aliases: w.aliases, candidates: tops.flatMap { [$0.path] + $0.notebooks }, filed: filed)
        boards = Array(notebooks.flatMap { Notebook.level(root, $0).boards }.prefix(8))
    }
}

/// The page's name: in the iPhone's bar, on the page elsewhere.
private struct SubjectName: ViewModifier {
    let name: String
    let dot: Color
    let phone: Bool
    let taken: CGFloat
    func body(content: Content) -> some View {
        if phone { content.phoneHead(name, dot: dot, taken: taken) } else { content.titleOnPage() }
    }
}

/// The bar's main button: filled, or a plain mark like the others in the iPhone's bar.
private struct BarMain: ViewModifier {
    let plain: Bool
    func body(content: Content) -> some View {
        if plain { content } else { content.buttonStyle(.kitPrimary) }
    }
}

/// For the UI tests (-NexusTestNavTrace): what moved the iPad's pages, in order, read from an element "nav-trace". Off otherwise.
@Observable
final class NavTrace {
    static let shared = NavTrace()
    static let on = ProcessInfo.processInfo.arguments.contains("-NexusTestNavTrace")
    var lines: [String] = []
    static func note(_ s: String) {
        guard on else { return }
        let line = s
        DispatchQueue.main.async { shared.lines = Array((shared.lines + [line]).suffix(40)) }
    }
}

/// How much of a subject's units is covered, as a ring: done in the accent, partly in amber.
struct UnitRing: View {
    let done: Int
    let part: Int
    let total: Int

    var body: some View {
        let t = CGFloat(max(total, 1))
        ZStack {
            Circle().stroke(Kit.hover, lineWidth: 5)
            Circle().trim(from: 0, to: CGFloat(done) / t).stroke(Theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
            Circle().trim(from: CGFloat(done) / t, to: CGFloat(done + part) / t).stroke(Theme.soon, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
            Text("\(Int((CGFloat(done) + CGFloat(part) / 2) / t * 100))").font(.nx(size: 13, .semibold, display: true)).foregroundStyle(Kit.ink)
        }
        .frame(width: 46, height: 46)
        .accessibilityLabel("\(done) of \(total) units done")
    }
}

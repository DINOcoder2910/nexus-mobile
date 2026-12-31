import SwiftUI
import NexusCore

/// The sidebar in the new look (picked Nov 20 2026, project files new-look/mockups/sketch-sidebar-combined.png): the places at the
/// top, then the subjects (the workstreams, by group), each holding its own tasks, notebooks, study and files; then Recent and
/// every notebook. A subject's **arrow** opens it like a folder, right where it is (you stay on your page; several can be open);
/// tapping its **name** steps inside: the sidebar becomes just that subject, the places shrink to small icons on top, and the
/// subject's page opens; Back (or Esc) returns to the full list. Claude, Ideas, Time, Files, Settings and the guide sit as icons at
/// the foot. The notebooks are a tree with their boards (NotebooksList).
/// Quick to get around a big notebooks folder (Nov 24 2026: the sidebar had grown too long to scroll): **Find a notebook or board**
/// at the top (every notebook and board by name, from the tree's walk: NexusCore NotebookFind), **Pinned** notebooks and boards
/// (a row's menu › Pin to the top; each device its own), and the Notebooks section folds away like a group. Nov 25 2026 (a tree
/// of arrows still went too many levels deep in a OneNote import): the full list shows only the top notebooks, and tapping a
/// notebook **steps inside** it like a subject: the sidebar becomes that notebook alone (Back, the notebooks it holds, then its
/// boards), one level at a time, going straight through a notebook that only holds one notebook (NotebookTree.stepping).
/// On the iPhone the same list is the More tab (`pushes`: its rows push onto the tab's stack) and, cut to the subjects and the
/// notebooks, the Subjects tab (`subjectsTab`).
struct Sidebar: View {
    @Environment(NexusStore.self) private var store
    /// (Drop's count looks again when a file comes in)
    @Environment(SyncService.self) private var sync
    @Binding var selection: Screen?
    var pushes = false
    /// The iPhone's Subjects tab: the subjects (each opens its page), then every notebook.
    var subjectsTab = false
    var title = "Nexus"
    @AppStorage("closedGroups") private var closedGroups = ""
    /// The notebook last stepped into, or last opened a board in, under each top notebook ("top\tpath" lines, newest first; each
    /// device its own): a top notebook offers it as Where you were (Dec 6 2026, Roadmap n25ips01).
    @AppStorage("notebookPlaces") private var notebookPlaces = ""
    /// The subjects opened with their arrow ("id|id"), and the ones whose Notebooks row is open ("nb:id").
    @AppStorage("openSubjects") private var openSubjects = ""
    /// The subject the sidebar has stepped inside (its name was tapped), or nil for the full list. Per window.
    @State private var inside: String?
    /// The list's pick (see listSelection): not changed by stepping in or out, which would empty the page's stack.
    @State private var listPick: SidebarItem?
    /// The notebook the sidebar has stepped inside (its row was tapped, its page opened), or "" for the list. Per window. It comes
    /// before a subject: Back from a top notebook returns to the subject the sidebar was inside, if any.
    @State private var inNotebook = ""
    /// a finals paper in the next 14 days: Exams gets its own row under Calendar (Dec 10, the View map's suggestion he OK'd)
    @State private var examsSoon = false
    @State private var notebookActions = NotebookActions()
    @State private var wsActions = WorkstreamActions()
    /// The notebook tree's view of the folder, read lazily (NotebookTreeModel).
    @State private var notebookTree = NotebookTreeModel()
    @Environment(\.scenePhase) private var phase
    /// The iPad picks a screen through the window (the screen showing, picked again, goes back to its first page); nil on the iPhone.
    @Environment(\.selectScreen) private var selectScreen
    /// The iPad: the screen's row picked again by the list (closes the board, takes back what a link opened on top).
    @Environment(\.screenAgain) private var screenAgain
    /// What the find field at the top holds; while it holds something, the sidebar lists what it finds.
    @State private var find = ""
    @FocusState private var findFocused: Bool
    /// The pinned notebooks and boards ("a|b", in the order pinned; PinButton).
    @AppStorage(NotebookPins.key) private var pinned = ""

    @Environment(\.horizontalSizeClass) private var size
    /// the iPhone's Subjects as redrawn (Dec 30 2026): its groups are PhoneFolds
    private var phoneTab: Bool { subjectsTab && Device.isPhone && size == .compact }

    var body: some View {
        let s = store.snapshot
        // read here so the body follows it (a Binding's get alone isn't observed, and the sheet never showed: ci-lessons, Dec 4)
        let editing = !subjectsTab && SidebarLayoutModel.shared.editing
        ScrollViewReader { proxy in
            Group {
                if phoneTab {
                    List { Group { sections }.phoneRow() }.phoneList()
                } else if pushes {
                    List { sections }.listStyle(.insetGrouped)
                } else {
                    SwiftUI.List(selection: listSelection) {
                        if !inNotebook.isEmpty, s.isDataFolder, exists(inNotebook) {
                            notebookSections(inNotebook)
                        } else if let w = inside.flatMap({ store.workstream($0) }), s.isDataFolder {
                            insideSections(w)
                        } else {
                            sections
                        }
                    }
                    .listStyle(.sidebar)
                    // shorter rows (Dec 1 2026: the places alone took the whole first screen, the subjects below the fold)
                    .environment(\.defaultMinListRowHeight, 36)
                    // (Dec 18 2026, his "the spacing between Classes, IAs, Projects is too much") the sections sit close: a folded
                    // group took ~54 pt for one line (a tall header plus the gap between sections)
                    .environment(\.defaultMinListHeaderHeight, 26)
                    .listSectionSpacing(0) // (.compact still left 51 pt from one folded group to the next on iOS 26)
                    .animation(Kit.spring, value: inside)
                    .animation(Kit.spring, value: inNotebook)
                }
            }
            .onChange(of: store.openBoard?.path, initial: true) { _, p in
                guard let p else { return }
                RecentBoards.add(p)
                remember((p as NSString).deletingLastPathComponent, force: true)
                // inside a notebook, a board opened from elsewhere (find, a link, the board's own page): the sidebar shows its notebook
                let home = (p as NSString).deletingLastPathComponent
                if !pushes, !inNotebook.isEmpty, home != inNotebook, home.hasPrefix(BoardFormat.notebooks + "/") { inNotebook = home }
                // a board opened from elsewhere (search, Recent, a link): its row comes into view, ready for the next tap
                if !pushes { DispatchQueue.main.async { proxy.scrollTo(p) } }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !pushes { footer }
        }
        .task(id: store.today) { await lookForExams() }
        .notebookPrompts(notebookActions, store: store)
        .workstreamPrompts(wsActions, store: store)
        .onAppear {
            wsActions.made = { id in if !pushes { selection = .subject(id) } }
            // the sidebar shown again over an open board (its Sidebar button): the board's row stays lit, not its notebook's page
            // (Dec 3 2026: SidebarSpeedTests "Page 04's row isn't the selected one")
            if !pushes, let b = store.openBoard { listPick = .board(b.path) } else if !pushes { followScreen() }
        }
        // the subject's page showing another part (its switch, Review): the list lights that part
        .onChange(of: shownPart) { _, _ in if !pushes { followScreen() } }
        .onChange(of: inNotebook) { _, now in if !now.isEmpty { remember(now, force: false) } }
        // a board picked in the list, closed: the list lights the screen again
        .onChange(of: store.openBoard == nil) { _, closed in
            if !pushes, closed, case .board? = listPick { followScreen() }
        }
        // a subject's page opened from elsewhere (a workstream just made, a link) while the sidebar is inside another: it follows
        .onChange(of: selection) { _, new in
            if case .subject(let id)? = new, let i = inside, i != id { withAnimation(Kit.spring) { inside = id } }
            if !pushes { followScreen() }
            if case .subject(_)? = new, !inNotebook.isEmpty { withAnimation(Kit.spring) { inNotebook = "" } }
            // a notebook's page opened (its row, a card on another notebook's page, a found or pinned one): the sidebar steps inside it
            if case .notebook(let p)? = new, !pushes {
                let to = step(into: p)
                if to != p { selection = .notebook(to) }
            }
        }
        .onChange(of: ShortcutCenter.shared.notebookRequest) { _, _ in
            if s.isDataFolder && !pushes { notebookActions.ask(.notebook, in: BoardFormat.notebooks) }
        }
        // the app made, renamed, moved or deleted a notebook or board: the tree reads it all again; another writer (sync, another
        // window) or coming back to the app: it looks for what changed, away from the main thread
        .onChange(of: store.notebooksVersion) { _, _ in notebookTree.dropAll() }
        .onReceive(NotificationCenter.default.publisher(for: NexusStore.readAgain)) { _ in notebookTree.check() }
        .onChange(of: phase) { _, now in if now == .active { notebookTree.check() } }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(phoneTab ? .inline : .automatic)
        .modifier(TabName(name: phoneTab ? title : nil))
        .toolbar {
            // the iPad's one box for touch (⌘K with a keyboard): places, boards, tasks, a day, Capture and Ask Claude
            if !pushes {
                ToolbarItem(placement: .primaryAction) {
                    Button { store.goAnywhere = true } label: { Label("Go anywhere (⌘K)", systemImage: "magnifyingglass") }
                        .accessibilityIdentifier("go-anywhere")
                }
            }
            if !subjectsTab {
                ToolbarItem(placement: .primaryAction) {
                    Button { store.capture = .init(workstream: nil, parent: nil, plan: nil) } label: { Label("New task", systemImage: "square.and.pencil") }
                        .disabled(!s.isDataFolder)
                }
            } else if s.isDataFolder {
                ToolbarItem(placement: .primaryAction) {
                    Button { notebookActions.ask(.notebook, in: BoardFormat.notebooks) } label: { Label("New notebook", systemImage: "folder.badge.plus") }
                }
                // New workstream, in a group (the iPad has it on a hold of a group's name)
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Section("New workstream in…") {
                            ForEach(s.groups) { g in Button(g.label) { wsActions.ask(.create(group: g.id)) } }
                        }
                    } label: { Label("New workstream", systemImage: "plus") }
                    .disabled(s.readOnlyReason != nil)
                    .accessibilityIdentifier("new-workstream")
                }
            }
        }
        .refreshable { store.reload(); notebookTree.dropAll() }
        // the study decks: read with the folder (their due count is the Study row's number)
        .task(id: store.filesRead) { await StudyLibrary.shared.refreshSoon(store) }
        // the Spanish workstreams (the Spanish row), read with the folder too
        .task(id: store.filesRead) { await SpanishLibrary.shared.refreshSoon(store) }
        // the English workstreams (Study's English link), read with the folder too
        .task(id: store.filesRead) { await EnglishLibrary.shared.refreshSoon(store) }
        // the Claude row's count: what today's brief says needs you (Sources/Claude/ClaudeNow.swift)
        .task(id: store.snapshot.loadedAt) { await ClaudeNow.shared.ensure(store) }
        // Clients' row and its count
        .task(id: store.snapshot.loadedAt) { await ClientsLibrary.shared.load(store.folder) }
        // the sidebar's layout in nexus.yaml (the laptop's Edit sidebar and pins, the iPad's own over them), read with the folder
        .task(id: store.filesRead) { SidebarLayoutModel.shared.refresh(store) }
        .sheet(isPresented: Binding(get: { editing }, set: { SidebarLayoutModel.shared.editing = $0 })) {
            let s = store.snapshot
            SidebarEditSheet(rows: placeRows, subjects: s.groups.flatMap { s.workstreams(in: $0) }.filter { !$0.finished && $0.kind != "school" })
        }
    }

    // MARK: the full list

    /// The find field shows on the iPad's sidebar and the iPhone's Subjects tab (where the notebooks are), not in the iPhone's More.
    private var showsFind: Bool { store.snapshot.isDataFolder && (!pushes || subjectsTab) }

    @ViewBuilder
    private var sections: some View {
        if showsFind {
            Section {
                // the iPhone's one box is Go's Find now (Dec 10 2026: two search boxes stood on top of Subjects)
                findField
            }
        }
        if showsFind && !NotebookFind.fold(find).isEmpty {
            findResults
        } else {
            listSections
        }
    }

    /// A folding group's name; in the iPad's sidebar it gives back some of the header's own room above and below.
    private func groupHead(_ words: String) -> some View {
        Text(words).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).padding(.vertical, pushes ? 0 : -3)
    }

    /// A section with a plain heading; on the iPhone's Subjects it folds.
    @ViewBuilder
    private func folding(_ title: String, _ id: String, count: Int, @ViewBuilder _ content: @escaping () -> some View) -> some View {
        if phoneTab {
            PhoneFold(title, page: "subjects", id: "group-\(id)", count: "\(count)") { content() }
        } else {
            Section(title) { content() }
        }
    }

    @ViewBuilder
    private var listSections: some View {
        let s = store.snapshot
        // the iPhone's More: where this phone stands with the hub, on top (the iPad has it at the sidebar's foot)
        if pushes && !subjectsTab && sync.chip.tone != .hidden {
            Section { SyncChipView() }
        }
        if !subjectsTab {
            // the running timer, whichever device started it (TimeViews.swift)
            if s.isDataFolder && TimeTracker.shared.current != nil {
                Section { SidebarTimerRow() }
            }
            // what you started and is still going: a practice oral, a drill round (Common/RunningNow.swift)
            if !RunningNow.shared.runs.isEmpty {
                Section { RunningNowRows(selection: $selection) }
            }
            // after an update: what it brought to this device, until opened or closed (Screens/WhatsNewView.swift)
            WhatsNewRow()
            // the open board's place, near the top so it is in view: one tap steps the sidebar inside its notebook, its row lit
            // (Roadmap n25ips01; train 4 run 13: at the list's foot it was off screen, so never built)
            if !pushes, s.isDataFolder, let open = store.openBoard?.path, (open as NSString).deletingLastPathComponent.hasPrefix(BoardFormat.notebooks + "/") {
                Section {
                    Button { step(into: (open as NSString).deletingLastPathComponent) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "scope").foregroundStyle(Theme.accent).frame(width: 20)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Show where it is").font(.nx(.caption)).foregroundStyle(Kit.muted)
                                Text(HandwritingIndex.nameAndPlace(open).name).foregroundStyle(Kit.ink).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("notebook-here")
                }
            }
            // the places in his order (nexus.yaml's sidebar:, Edit sidebar), each shown, shown while it has something new, or
            // under More (the improvements plan's navigation, Dec 2026)
            Section {
                ForEach(placeRows.filter(isShown), id: \.id) { r in
                    placeRow(r).contextMenu { NewTabItem(screen: r.screen); showMenu(r.id) }
                }
            }
        }

        if s.isDataFolder {
            // the groups and each group's classes and projects in his order (dragged on the laptop, nexus.yaml sidebar: groups,
            // subjects; Dec 21 2026)
            ForEach(SidebarLayout.inOrder(s.groups, by: layoutModel.layout.groups) { $0.id }) { g in
                let list = SidebarLayout.inOrder(s.workstreams(in: g), by: layoutModel.layout.subjects) { $0.id }
                    .filter { !$0.finished && layoutModel.layout.show("s:" + $0.id) != .hidden }
                let firstIA: String? = list.first { IA.kind($0) != nil }?.id
                if !list.isEmpty && phoneTab {
                    PhoneFold(g.label, page: "subjects", id: "group-\(g.id)", count: "\(list.count)", startsOpen: !list.allSatisfy { $0.kind == "school" }) {
                        ForEach(list) { w in
                            if w.id == firstIA { row(.ias, "IAs", "text.book.closed", count: nil) }
                            subject(w)
                        }
                    }
                } else if !list.isEmpty {
                    Section(isExpanded: open(g.id, closedAtFirst: (!pushes || subjectsTab) && list.allSatisfy { $0.kind == "school" })) {
                        ForEach(list) { w in
                            // the group's IAs: all of them side by side, above the first one
                            if w.id == firstIA { row(.ias, "IAs", "text.book.closed", count: nil) }
                            subject(w)
                        }
                    } header: {
                        groupHead(g.label)
                            .accessibilityIdentifier("sidebar-group-\(g.id)")
                            .contextMenu {
                                Button { wsActions.ask(.create(group: g.id)) } label: { Label("New workstream in \(g.label)…", systemImage: "plus") }
                                    .disabled(s.readOnlyReason != nil)
                            }
                    }
                }
            }
        }

        if s.isDataFolder {
            let pins = pinnedPaths
            // the pins in nexus.yaml (pinned on the laptop or here: a subject's bank, a place), then this iPad's pinned notebooks and boards
            let shared = layoutModel.layout.pins.compactMap { p in PinTarget(p.to).map { SharedPin(pin: p, target: $0) } }
            if !pins.isEmpty || !shared.isEmpty {
                folding("Pinned", "pinned", count: pins.count + shared.count) {
                    ForEach(shared) { x in
                        pinRow(x.pin, x.target)
                    }
                    ForEach(pins, id: \.self) { p in
                        entryRow(NotebookFind.Entry(kind: p.lowercased().hasSuffix(".board") ? .board : .notebook, path: p))
                    }
                }
            }
        }

        // the boards opened lately: the iPad's sidebar and the iPhone's Subjects tab (they were at the foot of More's long list)
        if s.isDataFolder {
            let pins = Set(pinnedPaths)
            let recent = RecentBoards.list(store.folder).filter { !pins.contains($0) }
            if !recent.isEmpty {
                folding("Recent", "recent", count: recent.count) {
                    ForEach(recent, id: \.self) { p in
                        Button { store.openBoard = .init(path: p, focus: nil) } label: {
                            Label(HandwritingIndex.nameAndPlace(p).name, systemImage: "scribble").foregroundStyle(.primary)
                        }
                    }
                }
            }
        }

        // folds away like a group (remembered with them)
        if phoneTab {
            PhoneFold("Notebooks", page: "subjects", id: "group-notebooks") {
                if s.isDataFolder { NotebooksList(actions: notebookActions, pushes: pushes, tree: notebookTree) }
                row(.boardSearch, "Search boards", "text.magnifyingglass", count: nil)
            }
        } else {
            Section(isExpanded: open(Self.notebooksSection)) {
                if s.isDataFolder { NotebooksList(actions: notebookActions, pushes: pushes, tree: notebookTree) }
                row(.boardSearch, "Search boards", "text.magnifyingglass", count: nil)
            } header: {
                groupHead("Notebooks").accessibilityIdentifier("sidebar-group-notebooks")
            }
        }

        // More: the rows he moved out of the way (places, subjects), one tap away, and Edit sidebar
        if !subjectsTab, s.isDataFolder {
            let rows = placeRows.filter { !isShown($0) }
            let subs = s.groups.flatMap { s.workstreams(in: $0) }.filter { !$0.finished && layoutModel.layout.show("s:" + $0.id) == .hidden }
            Section(isExpanded: open(Self.moreSection, closedAtFirst: true)) {
                ForEach(rows, id: \.id) { r in placeRow(r).contextMenu { NewTabItem(screen: r.screen); showMenu(r.id) } }
                ForEach(subs) { w in subject(w) }
                Button { layoutModel.editing = true } label: { Label("Edit sidebar…", systemImage: "slider.horizontal.3").foregroundStyle(.primary) }
                    .accessibilityIdentifier("sidebar-edit")
            } header: {
                groupHead(rows.count + subs.count > 0 ? "More \(rows.count + subs.count)" : "More")
            }
        }

        if pushes && !subjectsTab {
            Section {
                if s.isDataFolder { row(.time, "Time", "timer", count: nil) }
                if s.isDataFolder { row(.files(""), "Files", "folder", count: nil) }
                if s.isDataFolder { row(.history, "History", "clock.arrow.circlepath", count: nil) }
                row(.settings, "Settings", "gearshape", count: nil)
                row(.guide, "How Nexus works", "questionmark.circle", count: nil)
            } footer: {
                if s.readOnlyReason != nil { Label("Read-only", systemImage: "lock").font(.nx(.caption)) }
            }
        }
    }

    // MARK: the places, as he arranged them (nexus.yaml's sidebar:)

    private var layoutModel: SidebarLayoutModel { SidebarLayoutModel.shared }

    /// A place's row, by the laptop's id for it (Edit sidebar's order, More, "when new" use these ids).
    /// whether a finals paper is 0 to 14 days away (the shared backend's `finals`, as Today's Finals strip reads it)
    private func lookForExams() async {
        guard !pushes, store.snapshot.isDataFolder else { examsSoon = false; return }
        let folder = store.folder
        let soon: Bool = await Task.detached(priority: .utility) {
            guard let v = try? SharedBackend.shared.call("finals", folder: folder) else { return false }
            for r in v["rows"]?.array ?? [] {
                let d: Double = r["days"]?.number ?? -1
                if d >= 0 && d <= 14 { return true }
            }
            return false
        }.value
        examsSoon = soon
    }

    struct PlaceRow { let id: String; let screen: Screen; let title: String; let icon: String; let count: Int?; var ax: String? = nil }

    /// Every place the sidebar can show, in the iPad's own order; his order (SidebarLayout.ordered) goes over it.
    var placeRows: [PlaceRow] {
        let p = store.planning
        let s = store.snapshot
        var out: [PlaceRow] = [
            .init(id: "home", screen: .home, title: "Home", icon: "house", count: nil),
            .init(id: "today", screen: .today, title: "Today", icon: "sun.max", count: p.todayPlan.count),
            .init(id: "planner", screen: .planner, title: "Planner", icon: "rectangle.split.3x1", count: nil),
            .init(id: "tasks", screen: .tasks, title: "Tasks", icon: "checklist", count: nil),
            .init(id: "calendar", screen: .calendar, title: "Calendar", icon: "calendar", count: nil),
        ]
        if !pushes && examsSoon {
            out.append(.init(id: "exams", screen: .exams, title: "Exams", icon: "graduationcap", count: nil, ax: "sidebar-exams"))
        }
        if s.isDataFolder && s.workstreams.values.contains(where: { $0.kind == "school" }) {
            out.append(.init(id: "applications", screen: .applications, title: "Applications", icon: "graduationcap", count: nil))
        }
        if s.isDataFolder && StudyLibrary.shared.hasStudy {
            out.append(.init(id: "study", screen: .study, title: "Study", icon: "rectangle.on.rectangle.angled", count: StudyLibrary.shared.dueTotal))
        }
        if s.introCourse {
            out.append(.init(id: IntroCourse.id, screen: .learn(IntroCourse.id, ""), title: IntroCourse.name, icon: "atom", count: nil, ax: "sidebar-physics10"))
        }
        if s.isDataFolder && !pushes {
            // the Claude place (Dec 21 2026, was an icon at the foot): its count is what today's brief says needs you
            let needs = ClaudeNow.shared.needsToday(store.today).count
            out.append(.init(id: "claude", screen: .claude, title: "Claude", icon: "sparkles", count: needs > 0 ? needs : nil, ax: "sidebar-claude"))
        }
        if s.isDataFolder {
            out.append(.init(id: "recordings", screen: .recordings, title: "Recordings", icon: "waveform", count: RecordingsCount.review(store), ax: "sidebar-recordings"))
            out.append(.init(id: "drop", screen: .drop, title: "Drop", icon: "paperplane", count: DropCount.new(store, version: sync.dropVersion), ax: "sidebar-drop"))
            out.append(.init(id: "mail", screen: .mail, title: "Mail", icon: "envelope", count: MailService.shared.status.unread > 0 ? MailService.shared.status.unread : nil, ax: "sidebar-mail"))
            out.append(.init(id: "messages", screen: .messages, title: "Messages", icon: "bubble.left.and.bubble.right", count: MessagesService.shared.unread > 0 ? MessagesService.shared.unread : nil, ax: "sidebar-messages"))
            if !ClientsLibrary.shared.clients.isEmpty {
                out.append(.init(id: "clients", screen: .clients, title: "Clients", icon: "briefcase", count: ClientsLibrary.shared.badge, ax: "sidebar-clients"))
            }
            out.append(.init(id: "inbox", screen: .inbox, title: "Inbox", icon: "tray", count: p.openCount(nil)))
            out.append(.init(id: "someday", screen: .someday, title: "Someday", icon: "moon.zzz", count: nil))
        }
        // the iPad has these as icons at the foot; the iPhone's More lists them
        if pushes {
            out.append(.init(id: "ideas", screen: .ideas, title: "Roadmap", icon: "lightbulb", count: nil, ax: "sidebar-Ideas"))
            out.append(.init(id: "youtube", screen: .youtube, title: "YouTube", icon: "play.rectangle", count: nil, ax: "sidebar-youtube"))
            if s.isDataFolder {
                out.append(.init(id: "browser", screen: .browser, title: "Browser", icon: "globe", count: nil, ax: "sidebar-browser"))
            }
            if s.isDataFolder {
                out.append(.init(id: "claude", screen: .claude, title: "Claude", icon: "sparkles", count: ClaudeChatSession.shared.conversation("main").pendingCount, ax: "sidebar-claude"))
                out.append(.init(id: "habits", screen: .habits, title: "Habits", icon: "leaf", count: nil, ax: "sidebar-habits"))
                out.append(.init(id: "stickies", screen: .stickyNotes, title: "Sticky notes", icon: "note.text", count: nil, ax: "sidebar-stickies"))
                out.append(.init(id: "notices", screen: .notices, title: "Notifications", icon: "bell", count: nil, ax: "sidebar-notices"))
                out.append(.init(id: "money", screen: .money, title: "Money", icon: "indianrupeesign.circle", count: nil, ax: "sidebar-money"))
            }
        }
        let order = layoutModel.layout.ordered(out.map(\.id))
        return order.compactMap { id in out.first { $0.id == id } }
    }

    /// Shown in the list: not under More; a "when new" row while it has something new or is the screen showing.
    func isShown(_ r: PlaceRow) -> Bool {
        switch layoutModel.layout.show(r.id) {
        case .shown: return true
        case .quiet: return (r.count ?? 0) > 0 || selection == r.screen
        case .hidden: return false
        }
    }

    private func placeRow(_ r: PlaceRow) -> some View {
        link(r.screen) { Label(r.title, systemImage: r.icon).badge(r.count ?? 0) }
            .accessibilityIdentifier(r.ax ?? "sidebar-" + r.title)
    }

    /// A row's hold menu: how it shows (for the iPad; the laptop keeps its own), and Edit sidebar.
    @ViewBuilder
    private func showMenu(_ id: String) -> some View {
        let now = layoutModel.layout.show(id)
        Button { layoutModel.setShow(store, id, .shown) } label: { Label("Always show", systemImage: now == .shown ? "checkmark" : "eye") }
        Button { layoutModel.setShow(store, id, .quiet) } label: { Label("Show only when it has something new", systemImage: now == .quiet ? "checkmark" : "bell") }
        Button { layoutModel.setShow(store, id, .hidden) } label: { Label("Move under More", systemImage: now == .hidden ? "checkmark" : "eye.slash") }
        Divider()
        // after the hold menu has gone: a sheet asked for while the menu is still closing isn't shown
        Button { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { layoutModel.editing = true } } label: { Label("Edit sidebar…", systemImage: "slider.horizontal.3") }
    }

    /// A pin from nexus.yaml: opens its place (a subject on its tab, the question bank on top of the page, a board).
    @ViewBuilder
    private func pinRow(_ pin: SidebarLayout.Pin, _ t: PinTarget) -> some View {
        Group {
            if pushes, case .screen(let s, let tab) = t {
                NavigationLink(value: s) { Label(pin.title, systemImage: "pin") }
                    .simultaneousGesture(TapGesture().onEnded { if let tab, case .subject(let id) = s { SubjectNav.shared.tabs[id] = tab } })
            } else if pushes, case .onTop(let s) = t {
                NavigationLink(value: s) { Label(pin.title, systemImage: "pin") }
            } else {
                Button { openPin(t) } label: { Label(pin.title, systemImage: "pin").foregroundStyle(.primary) }
            }
        }
        .accessibilityIdentifier("pin-" + pin.to)
        .contextMenu {
            Button(role: .destructive) { layoutModel.unpin(store, pin.to) } label: { Label("Unpin", systemImage: "pin.slash") }
        }
    }

    private func openPin(_ t: PinTarget) {
        switch t {
        case .screen(let s, let tab):
            if let tab, case .subject(let id) = s { SubjectNav.shared.tabs[id] = tab }
            go(s)
        case .onTop(let s):
            PagePushes.ask(s)
        case .board(let p):
            store.openBoard = .init(path: p, focus: nil)
        }
    }

    // MARK: find, pinned

    /// The closed-groups key the Notebooks section folds with (no group id starts with "_").
    static let notebooksSection = "_notebooks"
    /// More's key (it starts folded).
    static let moreSection = "_more"

    /// The pinned paths that are still there.
    private var pinnedPaths: [String] {
        PathList.parse(pinned).filter { FileManager.default.fileExists(atPath: store.folder.appendingPathComponent($0).path) }
    }

    /// "Find a notebook or board": every notebook and board by its name (and where it sits), as you type.
    private var findField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            TextField("Find a board", text: $find)
                .font(.nx(.body))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($findFocused)
                .onSubmit { if let first = findHits.first { openEntry(first) } }
                .accessibilityIdentifier("notebook-find")
            if !find.isEmpty {
                Button {
                    find = ""
                    findFocused = false
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Kit.muted)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Clear the find field")
                .accessibilityIdentifier("notebook-find-clear")
            }
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 36)
        .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
        .listRowBackground(Color.clear)
    }

    /// The most the find field lists.
    private static let findLimit = 40

    private var findHits: [NotebookFind.Entry] {
        NotebookFind.search(find, in: notebookTree.findEntries, recent: RecentBoards.list(store.folder) + pinnedPaths, limit: Self.findLimit)
    }

    /// What the find field found: boards and notebooks with where each sits, best first.
    @ViewBuilder
    private var findResults: some View {
        let hits = findHits
        Section {
            if hits.isEmpty {
                Text(notebookTree.scanned ? "No notebook or board called “\(find.trimmingCharacters(in: .whitespaces))”" : "Reading the notebooks…")
                    .font(.nx(.subheadline))
                    .foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("notebook-find-none")
            }
            ForEach(hits) { h in entryRow(h) }
        } header: {
            if !hits.isEmpty {
                Text(hits.count >= Self.findLimit ? "The first \(Self.findLimit): type more to narrow it" : hits.count == 1 ? "1 found" : "\(hits.count) found")
            }
        }
    }

    /// Opens a found or pinned board or notebook (on the iPad a notebook's page shows in place of the open board).
    private func openEntry(_ e: NotebookFind.Entry) {
        findFocused = false
        if e.kind == .board {
            store.openBoard = .init(path: e.path, focus: nil)
        } else if !pushes {
            NavTrace.note("openEntry closes the board")
            store.openBoard = nil
            selection = .notebook(e.path)
        }
    }

    /// A found or pinned board or notebook: its name, and where it sits under it. Its menu is the tree row's (Pin, Move to…).
    @ViewBuilder
    private func entryRow(_ e: NotebookFind.Entry) -> some View {
        let showing = e.kind == .board && store.openBoard?.path == e.path
        let label = HStack(spacing: 10) {
            // Color's grey, not .secondary: in a button that is the tint's (green) secondary
            Image(systemName: e.kind == .board ? "scribble" : "book.closed")
                .font(.nx(.footnote)).foregroundStyle(Color.secondary).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(e.name).lineLimit(1).foregroundStyle(showing ? Theme.accent : Kit.ink)
                if !e.place.isEmpty {
                    Text(e.place).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1).truncationMode(.head)
                }
            }
            Spacer(minLength: 4)
        }
        .contentShape(Rectangle())
        if e.kind == .notebook {
            Group {
                if pushes {
                    NavigationLink(value: Screen.notebook(e.path)) { label }
                } else {
                    Button { openEntry(e) } label: { label }
                }
            }
            .notebookRowMenu(notebookTree.notebook(e.path), actions: notebookActions, store: store)
        } else {
            Button { openEntry(e) } label: { label }
                .boardRowMenu(Notebook.BoardRef(name: e.name, path: e.path), actions: notebookActions)
        }
    }

    // MARK: a subject

    private func isOpen(_ key: String) -> Bool { openSubjects.split(separator: "|").contains(Substring(key)) }

    private func setOpen(_ key: String, _ on: Bool) {
        var set = openSubjects.split(separator: "|").map(String.init)
        set.removeAll { $0 == key }
        if on { set.append(key) }
        withAnimation(Kit.spring) { openSubjects = set.joined(separator: "|") }
    }

    /// A subject's row: its arrow (opens it as a folder, on the iPad), its colour and name (steps inside on the iPad, opens its page
    /// on the iPhone) and its open tasks; when open, its Tasks, Notebooks, Study and Files under it.
    @ViewBuilder
    private func subject(_ w: Workstream) -> some View {
        let school = w.kind == "school"
        let open = !pushes && !school && isOpen(w.id)
        let label = HStack(spacing: 10) {
            Circle().fill(store.color(workstream: w.id)).frame(width: 9, height: 9)
            Text(w.name).lineLimit(1).foregroundStyle(w.parked ? Kit.muted : Kit.ink)
            Spacer(minLength: 4)
            let n = store.planning.openCount(w.id)
            if n > 0 && !w.parked { Text("\(n)").font(.nx(.caption)).foregroundStyle(.secondary).monospacedDigit() }
        }
        .contentShape(Rectangle())
        if pushes {
            NavigationLink(value: school ? Screen.school(w.id) : Screen.subject(w.id)) { label }
                .contextMenu { NewTabItem(screen: school ? .school(w.id) : .subject(w.id)); WorkstreamMenu(workstream: w, actions: wsActions) }
                .accessibilityIdentifier("subject-" + w.id)
        } else {
            // The row isn't one of the list's picks: in a picked row the list took taps meant for the arrow too, so opening the folder
            // also stepped inside the subject (Dec 1 2026: "the dropdown works like I pressed on the chip"). The arrow and the name
            // each answer their own taps; the row is lit by hand while its page shows.
            let tab = SubjectNav.shared.tab(w.id)
            let lit = store.openBoard == nil && (school ? selection == .school(w.id) : selection == .subject(w.id) && (!open || tab == .overview))
            HStack(spacing: 2) {
                if school {
                    Color.clear.frame(width: Self.arrowWidth, height: 1)
                } else {
                    arrow(open, name: w.name) { setOpen(w.id, !open) }
                }
                // no id on the iPad's row: on the row its arrow took the id too (a tap "on the row" opened it), and on the name it
                // would hide the name from tests that find the row by it; tests tap the name
                label
                    .frame(minHeight: 22)
                    .onTapGesture { openSubject(w) }
            }
            .contextMenu { NewTabItem(screen: school ? .school(w.id) : .subject(w.id)); WorkstreamMenu(workstream: w, actions: wsActions) }
            .listRowBackground(rowLight(lit))
            if open { subjectParts(w, indent: 1) }
        }
    }

    /// The arrow before a subject or its Notebooks row: turns as it opens. Wide enough to hit with a finger (it was 22 points).
    static let arrowWidth: CGFloat = 32

    private func arrow(_ open: Bool, name: String, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            Image(systemName: "chevron.right")
                .font(.nx(.caption, .semibold))
                .foregroundStyle(Color.secondary)
                .rotationEffect(.degrees(open ? 90 : 0))
                .frame(width: Self.arrowWidth, height: 22)
                // still a finger's height to hit: the shape reaches past the short frame (Dec 10: 36-point arrows spaced the classes out)
                .contentShape(Rectangle().inset(by: -7))
        }
        .buttonStyle(.borderless)
        .accessibilityLabel((open ? "Collapse " : "Expand ") + name)
    }

    /// What a subject holds: its tasks, its notebooks (a tree, by name: NexusCore SubjectNotebooks), its study and its files.
    @ViewBuilder
    private func subjectParts(_ w: Workstream, indent: Int) -> some View {
        let pad = CGFloat(indent) * 18
        let lib = StudyLibrary.shared
        if !SubjectPage.isOff(w.id, .tasks) {
            part(w.id, .tasks, "Tasks", "checklist", count: store.planning.openCount(w.id).nonZero, pad: pad)
        }
        let nbs = subjectNotebooks(w)
        let nbOpen = isOpen("nb:" + w.id)
        if !SubjectPage.isOff(w.id, .notebooks) {
        HStack(spacing: 2) {
            Color.clear.frame(width: pad, height: 1)
            arrow(nbOpen, name: "Notebooks of " + w.name) { setOpen("nb:" + w.id, !nbOpen) }
            HStack(spacing: 10) {
                Image(systemName: "book.closed").foregroundStyle(.secondary).frame(width: 20)
                Text("Notebooks")
                Spacer(minLength: 4)
                let n = nbs.reduce(0) { $0 + (notebookTree.counts[$1] ?? 0) }
                if n > 0 { Text("\(n)").font(.nx(.caption)).foregroundStyle(.secondary).monospacedDigit() }
            }
            .contentShape(Rectangle())
            .onTapGesture { setOpen("nb:" + w.id, !nbOpen) }
        }
        if nbOpen {
            if nbs.isEmpty {
                HStack(spacing: 2) {
                    Color.clear.frame(width: pad + Self.arrowWidth + 30, height: 1)
                    Button { notebookActions.ask(.notebook, in: BoardFormat.notebooks) } label: {
                        Text("New notebook…").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }
            } else {
                // the subject's notebooks; tapping one steps inside it
                ForEach(notebookTree.rows(store.folder, top: nbs, open: [])) { r in
                    NotebookTreeLine(row: r, nb: notebookTree.notebook(r.path), pushes: false, actions: notebookActions)
                        .padding(.leading, pad + Self.arrowWidth + 2)
                        .tag(SidebarItem.screen(.notebook(r.path)))
                }
            }
        }
        }
        if lib.study(w.id) != nil, !SubjectPage.isOff(w.id, .study) {
            let due = lib.due(w.id)
            HStack(spacing: 2) {
                Color.clear.frame(width: pad + Self.arrowWidth, height: 1)
                HStack(spacing: 10) {
                    Image(systemName: "rectangle.on.rectangle.angled").foregroundStyle(.secondary).frame(width: 20)
                    Text("Study")
                    Spacer(minLength: 4)
                    if due > 0 { Text("\(due) due").font(.nx(.caption, .medium)).foregroundStyle(Theme.accent).monospacedDigit() }
                }
                .contentShape(Rectangle())
            }
            .tag(SidebarItem.part(w.id, .study))
            .accessibilityIdentifier("subject-study-" + w.id)
        }
        // straight to the subject's Learn course (every unit's lessons) and its question bank, one tap from the subject: they sat
        // behind Study › its shelf (Dec 9 2026: "like 7 buttons to navigate to all the lessons in Learn on iPad")
        if LearnMap.learnable(w), !SubjectPage.isOff(w.id, .study) {
            screenPart(.learn(w.id, ""), "Learn", "graduationcap", count: learnCount(w.id), pad: pad)
                .accessibilityIdentifier("subject-learn-" + w.id)
                .readsLearn(w, store: store)
        }
        if BankLibrary.shared.bank(w.id) != nil, !SubjectPage.isOff(w.id, .study) {
            screenPart(.bank(w.id, nil), "Question bank", "list.number", count: nil, pad: pad)
                .accessibilityIdentifier("subject-bank-" + w.id)
        }
        if !SubjectPage.isOff(w.id, .files) {
            part(w.id, .files, "Files", "folder", count: nil, pad: pad)
        }
    }

    /// One of a subject's parts: it shows that part on the subject's own page (the page's switch says the same), so the sidebar and
    /// the page are one set of buttons, and Back on the page stays within the subject.
    private func part(_ id: String, _ tab: SubjectPage.Tab, _ title: String, _ icon: String, count: Int?, pad: CGFloat) -> some View {
        HStack(spacing: 2) {
            Color.clear.frame(width: pad + Self.arrowWidth, height: 1)
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(.secondary).frame(width: 20)
                Text(title)
                Spacer(minLength: 4)
                if let count { Text("\(count)").font(.nx(.caption)).foregroundStyle(.secondary).monospacedDigit() }
            }
            .contentShape(Rectangle())
        }
        .tag(SidebarItem.part(id, tab))
    }

    /// "3/12": the course's lessons done of all, once LearnMap has read it
    private func learnCount(_ id: String) -> String? {
        guard let c: LearnMap.Course = LearnMap.shared.courses[id], c.total > 0 else { return nil }
        return "\(c.done)/\(c.total)"
    }

    /// A screen of a subject's own under it (its Learn course, its question bank): shown in the detail as a screen of its own.
    private func screenPart(_ s: Screen, _ title: String, _ icon: String, count: String?, pad: CGFloat) -> some View {
        HStack(spacing: 2) {
            Color.clear.frame(width: pad + Self.arrowWidth, height: 1)
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(.secondary).frame(width: 20)
                Text(title)
                Spacer(minLength: 4)
                if let count { Text(count).font(.nx(.caption)).foregroundStyle(.secondary).monospacedDigit() }
            }
            .contentShape(Rectangle())
        }
        .tag(SidebarItem.screen(s))
    }

    /// The notebooks a subject holds, filed under it or by their names (NexusCore SubjectNotebooks).
    private func subjectNotebooks(_ w: Workstream) -> [String] {
        SubjectNotebooks.match(id: w.id, name: w.name, aliases: w.aliases, candidates: notebookTree.candidates(store.folder), filed: notebookTree.filed(store.folder))
    }

    // MARK: inside a subject

    /// The sidebar stepped inside a subject: the places as small icons, Back with the subject's name, then what it holds.
    @ViewBuilder
    private func insideSections(_ w: Workstream) -> some View {
        Section {
            placeIcons
        }
        Section {
            Button {
                NavTrace.note("step out")
                withAnimation(Kit.spring) { inside = nil }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.backward").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted)
                    Circle().fill(store.color(workstream: w.id)).frame(width: 10, height: 10)
                    Text(w.name).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Back to every subject")
            .accessibilityValue(w.name)
            .accessibilityIdentifier("subject-back")
            HStack(spacing: 2) {
                Color.clear.frame(width: Self.arrowWidth, height: 1)
                Label("Overview", systemImage: "square.grid.2x2")
            }
            .tag(SidebarItem.part(w.id, .overview))
            subjectParts(w, indent: 0)
        }
    }

    // MARK: inside a notebook

    private func exists(_ path: String) -> Bool {
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: store.folder.appendingPathComponent(path).path, isDirectory: &dir) && dir.boolValue
    }

    /// Steps the sidebar inside the notebook `path` (straight through notebooks that only hold one): the notebook it shows, whose
    /// page should show too.
    @discardableResult
    private func step(into path: String) -> String {
        guard path.hasPrefix(BoardFormat.notebooks + "/") else { return path }
        let to = notebookTree.stepping(into: path, store.folder)
        // (a moment later, never while the list is still picking the row: UIKit moves its focus to the row right then, and a list that
        // changed under it closed the app, "_focusEnvironmentWillDisappear", Dec 29 2026)
        DispatchQueue.main.async {
            if !find.isEmpty { find = ""; findFocused = false }
            if to != inNotebook { withAnimation(Kit.spring) { inNotebook = to } }
        }
        return to
    }

    /// Where you were under the notebook `path`: the notebook remembered for its top notebook, when it is deeper than `path`.
    private func lastPlace(under path: String) -> String? {
        let top = NotebookTree.crumbs(path).first?.path ?? path
        for line in notebookPlaces.split(separator: "\n") {
            let f = line.split(separator: "\t", maxSplits: 1).map(String.init)
            if f.count == 2, f[0] == top, f[1].hasPrefix(path + "/"), exists(f[1]) { return f[1] }
        }
        return nil
    }

    /// Remembers `path` as the place under its top notebook. Stepping back up (`force` false) keeps the deeper place it came from;
    /// a board opened there (`force`) is always the place.
    private func remember(_ path: String, force: Bool) {
        let crumbs = NotebookTree.crumbs(path)
        guard crumbs.count > 1, let top = crumbs.first?.path, path.hasPrefix(BoardFormat.notebooks + "/") else { return }
        if !force, let was = lastPlace(under: path), was != path { return }
        var keep: [String] = []
        for line in notebookPlaces.split(separator: "\n") where !line.hasPrefix(top + "\t") { keep.append(String(line)) }
        keep.insert(top + "\t" + path, at: 0)
        notebookPlaces = keep.prefix(40).joined(separator: "\n")
    }

    /// Boards opened lately that sit deeper inside `path` (its own boards are listed under it anyway), at most four.
    private func recentDeeper(in path: String) -> [String] {
        var out: [String] = []
        for p in RecentBoards.list(store.folder) where p.hasPrefix(path + "/") && (p as NSString).deletingLastPathComponent != path {
            out.append(p)
            if out.count == 4 { break }
        }
        return out
    }

    /// The notebooks between `path` and `deeper`, as "Mechanics › A Kinematics".
    private func placeBelow(_ path: String, _ deeper: String) -> String {
        var names: [String] = []
        for c in NotebookTree.crumbs(deeper) where c.path.count > path.count { names.append(c.name) }
        return names.joined(separator: " › ")
    }

    private func stepBack(from path: String) {
        let to = notebookTree.back(from: path, store.folder) ?? ""
        withAnimation(Kit.spring) { inNotebook = to }
    }

    /// The sidebar inside a notebook: the find field, the places as small icons, Back with the notebook's name and where it sits,
    /// its page, then the notebooks it holds and its boards. Nothing opens in place: a notebook steps further in, a board opens.
    @ViewBuilder
    private func notebookSections(_ path: String) -> some View {
        let l = notebookTree.shown(store.folder, path)
        let crumbs = NotebookTree.crumbs(path)
        let top = crumbs.first.map { notebookTree.shown(store.folder, $0.path) }
        Section { findField }
        if !NotebookFind.fold(find).isEmpty {
            findResults
        } else {
            Section { placeIcons }
            Section {
                Button { stepBack(from: path) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.backward").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted)
                        if let c = top?.color {
                            Circle().fill(Color(uiColor: InkConvert.color(c))).frame(width: 10, height: 10)
                        } else {
                            Image(systemName: "book.closed").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                        }
                        Text(l.name).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).lineLimit(2)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Back")
                .accessibilityValue(l.name)
                .accessibilityIdentifier("notebook-back")
                if crumbs.count > 1 { crumbRow(crumbs.dropLast()) }
                HStack(spacing: 10) {
                    Image(systemName: "square.grid.2x2").foregroundStyle(.secondary).frame(width: 20)
                    Text("Notebook page")
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
                .tag(SidebarItem.screen(.notebook(path)))
            }
            // fewer taps into a deep notebook (Roadmap n25ips01): back where you were, and the boards opened lately further in
            if let was = lastPlace(under: path) {
                Section {
                    Button { selection = .notebook(was) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.uturn.forward").foregroundStyle(Theme.accent).frame(width: 20)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Where you were").font(.nx(.caption)).foregroundStyle(Kit.muted)
                                Text(placeBelow(path, was)).foregroundStyle(Kit.ink).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("notebook-resume")
                }
            }
            let deeper = recentDeeper(in: path)
            if !deeper.isEmpty {
                Section("Lately in \(l.name)") {
                    ForEach(deeper, id: \.self) { p in
                        Button { store.openBoard = .init(path: p, focus: nil) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "scribble").foregroundStyle(.secondary).frame(width: 20)
                                Text(HandwritingIndex.nameAndPlace(p).name).foregroundStyle(Kit.ink).lineLimit(1)
                                Text(placeBelow(path, (p as NSString).deletingLastPathComponent)).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            if !l.notebooks.isEmpty {
                Section("Notebooks") {
                    ForEach(notebookTree.rows(store.folder, top: l.notebooks, open: [])) { r in
                        NotebookTreeLine(row: r, nb: notebookTree.notebook(r.path), pushes: false, actions: notebookActions)
                            .tag(SidebarItem.screen(.notebook(r.path)))
                    }
                }
            }
            Section {
                ForEach(l.boards) { b in
                    NotebookTreeLine(row: NotebookTreeRow(kind: .board, name: b.name, path: b.path, depth: 0), nb: nil, pushes: false, actions: notebookActions)
                        .tag(SidebarItem.board(b.path))
                        .id(b.path)
                }
                if l.isEmpty {
                    Text("Nothing in this notebook yet").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                }
                Button { notebookActions.ask(.notebook, in: path) } label: {
                    Label("New notebook in \(l.name)…", systemImage: "plus").foregroundStyle(.secondary)
                }
            } header: {
                if !l.boards.isEmpty { Text(l.boards.count == 1 ? "1 board" : "\(l.boards.count) boards") }
            }
        }
    }

    /// Where the notebook sits, above it: Notebooks › Tutor › Physics (as the page says it), each a tap back to it (a notebook that only holds one
    /// notebook is gone through, so it is named but not a stop).
    private func crumbRow(_ above: ArraySlice<NotebookCrumb>) -> some View {
        // on one line when it fits; else it scrolls, showing its end (the notebook just above), its start faded where it is cut
        ViewThatFits(in: .horizontal) {
            crumbLine(above)
            ScrollView(.horizontal, showsIndicators: false) { crumbLine(above) }
                .defaultScrollAnchor(.trailing)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                                             .init(color: .black, location: 1)], startPoint: .leading, endPoint: .trailing))
        }
        .listRowBackground(Color.clear)
    }

    private func crumbLine(_ above: ArraySlice<NotebookCrumb>) -> some View {
        HStack(spacing: 4) {
            Button("Notebooks") { withAnimation(Kit.spring) { inNotebook = "" } }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("notebook-crumb-all")
            ForEach(above) { c in
                Image(systemName: "chevron.right").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted)
                if NotebookTree.passesThrough(notebookTree.shown(store.folder, c.path)) {
                    Text(c.name).foregroundStyle(Kit.muted)
                } else {
                    Button(c.name) { withAnimation(Kit.spring) { inNotebook = c.path } }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("notebook-crumb-" + c.name)
                }
            }
        }
        .font(.nx(.footnote))
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }

    /// Home, Today, Planner, Tasks, Calendar and Inbox as small icons, so they stay one tap away inside a subject.
    private var placeIcons: some View {
        HStack(spacing: 4) {
            ForEach(Self.places) { place in
                let on = selection == place.screen && store.openBoard == nil
                Button { go(place.screen) } label: {
                    Image(systemName: place.icon)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(on ? Theme.accent : Kit.muted)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(on ? Kit.accentWash : Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(place.title)
            }
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
        .listRowBackground(Color.clear)
    }

    private static let places: [SidebarIcon] = [
        .init(screen: .home, title: "Home", icon: "house"), .init(screen: .today, title: "Today", icon: "sun.max"),
        .init(screen: .planner, title: "Planner", icon: "rectangle.split.3x1"), .init(screen: .tasks, title: "Tasks", icon: "checklist"),
        .init(screen: .calendar, title: "Calendar", icon: "calendar"), .init(screen: .inbox, title: "Inbox", icon: "tray"),
    ]

    // MARK: the foot

    /// Claude, Ideas, Time, Files, Settings and How Nexus works, as icons along the sidebar's foot (the iPad).
    private var footer: some View {
        let s = store.snapshot
        var items: [SidebarIcon] = []
        if s.isDataFolder { items.append(.init(screen: .notices, title: "Notifications", icon: "bell", id: "sidebar-notices")) }
        items.append(.init(screen: .ideas, title: "Roadmap", icon: "lightbulb", id: "sidebar-Ideas"))
        items.append(.init(screen: .youtube, title: "YouTube", icon: "play.rectangle", id: "sidebar-youtube"))
        if s.isDataFolder { items.append(.init(screen: .browser, title: "Browser", icon: "globe", id: "sidebar-browser")) }
        if s.isDataFolder {
            items.append(.init(screen: .time, title: "Time", icon: "timer"))
            items.append(.init(screen: .habits, title: "Habits", icon: "leaf", id: "sidebar-habits"))
            items.append(.init(screen: .stickyNotes, title: "Sticky notes", icon: "note.text", id: "sidebar-stickies"))
            items.append(.init(screen: .money, title: "Money", icon: "indianrupeesign.circle", id: "sidebar-money"))
            items.append(.init(screen: .files(""), title: "Files", icon: "folder"))
        }
        if s.isDataFolder { items.append(.init(screen: .history, title: "History", icon: "clock.arrow.circlepath", id: "sidebar-history")) }
        items.append(.init(screen: .settings, title: "Settings", icon: "gearshape"))
        items.append(.init(screen: .guide, title: "How Nexus works", icon: "questionmark.circle"))
        let pending = s.isDataFolder ? ClaudeChatSession.shared.conversation("main").pendingCount : 0
        return VStack(spacing: 0) {
            if s.readOnlyReason != nil {
                Label("Read-only", systemImage: "lock").font(.nx(.caption)).foregroundStyle(.secondary).padding(.bottom, 6)
            }
            // where this iPad stands with the hub (hidden while sync is off)
            if sync.chip.tone != .hidden {
                HStack {
                    SyncChipView { go(.settings) }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 6)
            }
            // two rows once there are more than seven: in one, twelve icons had 18 points each and ran into one another
            let perRow = items.count > 7 ? (items.count + 1) / 2 : max(items.count, 1)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: perRow), spacing: 0) {
                ForEach(items) { item in
                    let screen = item.screen
                    let on = selection == screen && store.openBoard == nil
                    Button { go(screen) } label: {
                        Image(systemName: item.icon)
                            .font(.system(size: 17, weight: .regular))
                            .foregroundStyle(on ? Theme.accent : (screen == .claude ? Theme.claude : Kit.muted))
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(on ? Kit.accentWash : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                            .overlay(alignment: .topTrailing) {
                                if screen == .claude && pending > 0 {
                                    Circle().fill(Theme.claude).frame(width: 7, height: 7).offset(x: -10, y: 7)
                                }
                            }
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(item.title)
                    .accessibilityIdentifier(item.id)
                    .hoverEffect(.highlight)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(alignment: .top) {
            Kit.line.frame(height: 1)
        }
        .background(.bar)
    }

    // MARK: rows and selection

    private func go(_ s: Screen) {
        if let selectScreen { selectScreen(s) } else if selection == s { NavTrace.note("go closes the board"); store.openBoard = nil } else { selection = s }
    }

    /// A subject's name on the iPad: the sidebar steps inside it and its page opens at its Overview (a school's page opens).
    private func openSubject(_ w: Workstream) {
        if w.kind == "school" { go(.school(w.id)); return }
        if inside != w.id { withAnimation(Kit.spring) { inside = w.id } }
        SubjectNav.shared.tabs[w.id] = .overview
        listPick = .part(w.id, .overview)
        go(.subject(w.id))
    }

    /// A row lit as the list lights its picked one, for the rows that aren't the list's picks (a subject's).
    @ViewBuilder
    private func rowLight(_ on: Bool) -> some View {
        if on {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Kit.selected).padding(.horizontal, 10).padding(.vertical, 1)
        }
    }

    private func row(_ screen: Screen, _ title: String, _ icon: String, count: Int?) -> some View {
        link(screen) {
            Label(title, systemImage: icon)
                .badge(count ?? 0)
        }
        .contextMenu { NewTabItem(screen: screen) }
        .accessibilityIdentifier("sidebar-" + title)
    }

    /// A row that goes to a screen: on the iPad it selects it (the split view shows it), on the iPhone it pushes it.
    @ViewBuilder
    private func link<L: View>(_ screen: Screen, @ViewBuilder _ label: () -> L) -> some View {
        if pushes {
            NavigationLink(value: screen, label: label)
        } else {
            // (Dec 15 2026) dragged onto the tab row: a new tab there
            NavigationLink(value: SidebarItem.screen(screen), label: label)
                .tabDraggable(screen)
        }
    }

    /// The iPad's selection. The split view takes any change of the list's pick for a new screen and empties the page's stack
    /// (Dec 1 2026: Back "went all the way back", stepping out of Chemistry or closing a board took the page off a Study unit). So
    /// the list's pick changes only when a row is picked, or when the screen or the subject's part changes; stepping in or out
    /// of a subject, or a board opened elsewhere, leaves it (the subject's row is lit by hand). Picking a board opens it; picking a
    /// screen shows it (and closes the board); a subject's part shows that tab of its page.
    private var listSelection: Binding<SidebarItem?> {
        Binding<SidebarItem?>(get: { listPick }, set: { new in
            NavTrace.note("list set \(String(describing: new)) pick \(String(describing: listPick))")
            // The list also sets the pick it already has (the row picked again): that only closes the board, and takes back the
            // screens a link opened on top; a part or a screen picked anew starts from its first page.
            if new != nil, new == listPick { again(); return }
            switch new {
            case .board(let p)?:
                listPick = new
                if store.openBoard?.path != p { store.openBoard = .init(path: p, focus: nil) }
            case .part(let id, let tab)?:
                listPick = new
                if selection == .subject(id) && SubjectNav.shared.tab(id) == tab { again(); return }
                SubjectNav.shared.tabs[id] = tab
                go(.subject(id))
            case .screen(var s)?:
                if case .subject(let id) = s, inside != id { withAnimation(Kit.spring) { inside = id } }
                // a notebook's row steps inside it, also when its page is the one already showing
                if case .notebook(let p) = s { s = .notebook(step(into: p)) }
                listPick = .screen(s)
                if s == selection { again() } else { go(s) }
            case nil:
                // the collapsed split view (a narrow window) going back to the sidebar
                listPick = nil
                selection = nil
                if store.openBoard != nil { NavTrace.note("list nil closes the board"); store.openBoard = nil }
            }
        })
    }

    private func again() {
        if let screenAgain { screenAgain() } else { NavTrace.note("again closes the board"); store.openBoard = nil }
    }

    /// The pick for the screen showing: a subject's part where the sidebar shows the subject's parts, else the screen's row.
    private var picked: SidebarItem? {
        if case .subject(let id)? = selection, inside == id || isOpen(id) { return .part(id, SubjectNav.shared.tab(id)) }
        return selection.map { SidebarItem.screen($0) }
    }

    /// The part a subject's page shows, while one shows (the page's own switch changes it too).
    private var shownPart: SubjectPage.Tab? {
        if case .subject(let id)? = selection { return SubjectNav.shared.tab(id) }
        return nil
    }

    /// The list's pick follows the screen when it changes (a new screen starts at its first page anyway).
    private func followScreen() {
        if listPick != picked { listPick = picked }
    }

    /// Groups are open unless closed; the closed ones are remembered. A group of schools only (Applications lists them) starts
    /// closed on the iPad, until it is opened ("+id" remembers that).
    private func open(_ id: String, closedAtFirst: Bool = false) -> Binding<Bool> {
        Binding(get: {
                    let set = closedGroups.split(separator: "|")
                    if set.contains(Substring(id)) { return false }
                    return !closedAtFirst || set.contains(Substring("+" + id))
                },
                set: { isOpen in
                    var set = Set(closedGroups.split(separator: "|").map(String.init))
                    set.remove(id)
                    set.remove("+" + id)
                    if !isOpen && !closedAtFirst { set.insert(id) }
                    if isOpen && closedAtFirst { set.insert("+" + id) }
                    closedGroups = set.sorted().joined(separator: "|")
                })
    }
}

/// A place as a small icon (inside a subject, and the sidebar's foot).
struct SidebarIcon: Identifiable {
    var screen: Screen
    var title: String
    var icon: String
    var id: String

    init(screen: Screen, title: String, icon: String, id: String? = nil) {
        self.screen = screen
        self.title = title
        self.icon = icon
        self.id = id ?? "sidebar-" + title
    }
}

private extension Int {
    /// nil for 0, so a count of nothing shows nothing.
    var nonZero: Int? { self == 0 ? nil : self }
}

/// What a row of the iPad's sidebar stands for: a screen, or a board (its row is the selected one while it is open).
enum SidebarItem: Hashable {
    case screen(Screen)
    case board(String)
    /// A part of a subject (its Overview, Tasks, Study, Files): the subject's page, showing that part.
    case part(String, SubjectPage.Tab)
}

/// The iPhone's tab has its name in the bar.
private struct TabName: ViewModifier {
    let name: String?
    func body(content: Content) -> some View {
        if let name { content.phoneHead(name) } else { content }
    }
}

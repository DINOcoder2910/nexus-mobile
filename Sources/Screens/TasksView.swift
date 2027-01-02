import SwiftUI
import NexusCore

/// Tasks (redrawn Dec 28 2026; nexus `desktop/src/screens/Tasks.tsx`): every task, one lens at a time (All, Deadlines, Waiting on, No
/// date, Slipped, Done, and in More the ones looked at now and then), as a list, cards or a table, narrowed by subject, tag and words.
///
/// One bar (the tabs, Find, View, New task, ⋯), the line of days (TaskDays), then quiet groups of calm rows (TaskRow `calm`). A row
/// opens the task in the screen's own side column, or over the list on a narrow iPad (Panes), where Open as says the side; its circle
/// ticks it; its steps open in place from its menu. How the tasks look, what they are grouped by, the filters and the saved views are
/// one panel, View, with what is in use as chips over the list. The lenses are NexusCore TaskLenses, the laptop's. The view, the
/// grouping and what is hidden are remembered on this device.
///
/// The iPhone has a page of its own over the same list (Dec 30 2026, `phoneTop` and `phoneGroups`): the name, Find, View and ⋯ in the
/// bar's own row, the tabs and one quiet line that go with the page, and groups that fold.
///
/// `init(subject:)` is a class's Tasks (ClassTasks): the same list of that one subject, under the class's own bar. No title, tabs or line
/// of days: Find, the lens as a menu, and View in one line. It keeps a lens, a look and an order of its own (the laptop's SUBJ_KEY, one
/// for every class), and what he hid on the big screen hides nothing here.
struct TasksView: View {
    @Environment(NexusStore.self) private var store
    /// the one subject it is locked to; nil: the Tasks screen
    private let subject: String?
    /// what stands after a subject's list (ClassTasksEnd)
    private var end: AnyView? = nil
    /// a subject's Done: all it ever ticked, not only the last two weeks
    @State private var everyDone = false
    @State private var lens: Planning.Lens
    @AppStorage private var view: String
    @AppStorage private var group: String
    @AppStorage private var shortFirst: Bool
    @State private var find = ""
    /// what is pressed on the line of days: for this visit, never kept (a kept day would open on yesterday's)
    @State private var spot: TaskSpot?
    /// the Filter panel is open
    @State private var filtering = false
    /// Tidy up (TidyView): the review of the lists, as a sheet
    @State private var tidy = false
    @State private var subjects: Set<String> = []
    @State private var tags: Set<String> = []
    /// Hidden, not only "show these" (his ask, Dec 21 2026: "let me hide certain projects or filters or views instead of only showing
    /// some"; the laptop's Tasks.tsx hideWs/hideTags/hideLenses): places whose own tasks, tags whose tasks, and lens tabs he doesn't
    /// use, kept on this device ("|"-joined)
    @AppStorage("tasksHideWs") private var hideWsRaw = ""
    @AppStorage("tasksHideTags") private var hideTagsRaw = ""
    @AppStorage("tasksHideLenses") private var hideLensesRaw = ""
    /// Cards whose subtasks are open.
    @State private var open: Set<String> = []
    /// The card whose add-a-subtask line has the focus.
    @State private var adding: String?
    @FocusState private var findFocused: Bool
    /// Find is open in a bar with no room for it beside the tabs
    @State private var finding = false
    @State private var barWidth: CGFloat = 0
    /// how wide the list is: from TaskRow.Calm.columns its facts stand in columns (nil before it is laid out)
    @State private var listWidth: CGFloat?
    /// this screen, as one that takes the opened task into its side column
    @State private var me = UUID()
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across

    /// in More even with tasks in them: looked at now and then (the laptop's NOW_AND_THEN)
    private static let nowAndThen: [Planning.Lens] = [.quiet, .sometime, .someday]
    /// pairs of look-alikes he said aren't the same, for the iPhone's line
    @State private var notSame: Set<String> = []
    /// the iPhone's own page (a class's list keeps the class's bar)
    private var phone: Bool { Device.isPhone && across == .compact && subject == nil }
    private var slim: Bool { Device.isPhone || across == .compact }
    private var wide: Bool { !slim && (listWidth ?? 1000) >= TaskRow.Calm.columns }

    init(lens: Planning.Lens = .all) {
        // once: the cards of before become the list, which says the same calmly (the laptop does so too)
        let d = UserDefaults.standard
        if !d.bool(forKey: "tasksCalm") {
            d.set(true, forKey: "tasksCalm")
            if d.string(forKey: "tasksView") == "cards" { d.set("list", forKey: "tasksView") }
        }
        subject = nil
        _lens = State(initialValue: lens)
        _view = AppStorage(wrappedValue: "list", "tasksView")
        _group = AppStorage(wrappedValue: "when", "tasksGroup")
        _shortFirst = AppStorage(wrappedValue: false, "tasksShort")
    }

    private static let subjectLens = "classTasksLens"
    init(subject: String, end: AnyView) {
        self.subject = subject
        self.end = end
        let kept = UserDefaults.standard.string(forKey: Self.subjectLens) ?? ""
        _lens = State(initialValue: Planning.Lens(laptopId: kept) ?? .all)
        _view = AppStorage(wrappedValue: "list", "classTasksView")
        // in the list's own order, as on the laptop: nothing here changes it
        _group = AppStorage(wrappedValue: "none", "classTasksGroup")
        _shortFirst = AppStorage(wrappedValue: false, "classTasksShort")
    }

    static func kicker(_ l: Planning.Lens) -> String {
        switch l {
        case .all: return "Open tasks"
        case .deadlines: return "Deadlines, key ones first"
        case .waiting: return "Waiting on someone, the longest wait first"
        case .asks: return "What to ask someone when you next see them"
        case .noDate: return "No deadline, not waiting, not repeating"
        case .slipped: return "Past their deadline or planned day, with no day ahead"
        case .quiet: return "Added 3 weeks ago or more, nothing planned and no deadline close: do it, plan it, or let it go"
        case .done: return "Ticked in the last 14 days, newest first"
        case .sometime: return "Planned for a week or a month, no day yet: the soonest first"
        case .someday: return "Parked for someday"
        }
    }

    static func empty(_ l: Planning.Lens) -> String {
        switch l {
        case .all: return "No open tasks. Add one with New task."
        case .deadlines: return "No open task has a deadline. Add one with \"by fri\", or in a task's panel."
        case .waiting: return "Not waiting on anyone. Set Waiting on in a task's panel when the next move is someone else's."
        case .asks: return "Nothing to ask anyone. Type \"ask Papa about the visa\" when you add a task and it waits here, and with them, until you next meet."
        case .noDate: return "Every open task has a date or a reason."
        case .slipped: return "Nothing slipped."
        case .quiet: return "Nothing has gone quiet."
        case .done: return "Nothing ticked in the last 14 days."
        case .sometime: return "Nothing planned for a week or a month. Pick This week or This month on a task's page, or type \"this week\" when you add one."
        case .someday: return "Nothing parked. Switch on Someday in a task's panel to park it here."
        }
    }

    private var wsKey: (NexusTask) -> String { { $0.workstream ?? "inbox" } }

    private static func split(_ raw: String) -> [String] { raw.split(separator: "|").map(String.init).filter { !$0.isEmpty } }
    private var hideWs: [String] { subject != nil ? [] : Self.split(hideWsRaw) }
    private var hideTags: [String] { subject != nil ? [] : Self.split(hideTagsRaw) }
    private var hideLenses: [String] { Self.split(hideLensesRaw) }
    /// left out by what he hid: a hidden place hides the tasks that live there, a hidden tag every task carrying it
    private func shown(_ t: NexusTask) -> Bool { !TaskView.hides(t, ws: hideWs, tags: hideTags) }
    /// a lens's count, of what it shows
    private func count(_ p: Planning, _ l: Planning.Lens) -> Int {
        hideWs.isEmpty && hideTags.isEmpty ? TaskLenses.count(p, l, in: subject) : TaskLenses.rows(p, l).filter(shown).count
    }
    private func hide(ws k: String) { withAnimation(Kit.snap) { subjects.remove(k); hideWsRaw = (hideWs.filter { $0 != k } + [k]).joined(separator: "|") } }
    private func hide(tag t: String) { withAnimation(Kit.snap) { tags.remove(t); hideTagsRaw = (hideTags.filter { $0 != t } + [t]).joined(separator: "|") } }
    private func hide(lens l: Planning.Lens) {
        withAnimation(Kit.snap) {
            hideLensesRaw = (hideLenses.filter { $0 != l.laptopId } + [l.laptopId]).joined(separator: "|")
            if lens == l { lens = .all }
        }
    }

    /// what the picked places, the tags and the words in Find keep
    private func keeps(_ t: NexusTask, _ words: [String]) -> Bool {
        let placed: Bool = subjects.isEmpty || subjects.contains(wsKey(t)) || t.also.contains { subjects.contains($0) }
        guard placed, tags.isEmpty || t.tags.contains(where: { tags.contains($0) }) else { return false }
        if words.isEmpty { return true }
        let said: String = [t.text, store.workstreamName(t), t.tags.joined(separator: " "), store.task(t.parent)?.text ?? "", t.waitingOn ?? "", t.ask ?? ""]
            .joined(separator: " ").lowercased()
        return words.allSatisfy { said.contains($0) }
    }

    /// a part or a day pressed on the line; where the tab has none of its tasks, All shows them
    private func pick(_ s: TaskSpot?, _ pool: [NexusTask], _ words: [String], _ today: String) {
        spot = s
        if let s, !pool.contains(where: { keeps($0, words) && s.holds(TaskSpot.of($0, today: today)) }) { lens = .all }
    }

    var body: some View {
        let p = store.planning
        let raw = TaskLenses.rows(p, lens, in: subject, everyDone: everyDone)
        let pool = raw.filter(shown)
        let words = find.lowercased().split(separator: " ").map(String.init)
        // the line has every open task the filters keep, wherever the tab is (Someday is a place of its own, without one)
        let line: [NexusTask] = subject != nil || lens == .someday ? [] : (lens == .all ? pool : TaskLenses.rows(p, .all).filter(shown)).filter { keeps($0, words) }
        let on: TaskSpot? = line.isEmpty ? nil : spot?.onLine(today: p.today)
        let kept = pool.filter { t in keeps(t, words) && (on?.holds(TaskSpot.of(t, today: p.today)) ?? true) }
        let rows = shortFirst ? TaskLenses.shortestFirst(kept, estimate: { p.estimate($0) }) : kept
        let now = Listed(raw: raw, pool: pool, line: line, rows: rows, on: on, words: words)
        VStack(spacing: 0) {
            if phone { phoneFind } else if subject == nil { bar(p, now) } else { subjectBar(p, now) }
            // (on the iPhone it scrolls with the list, which needs the height)
            if !Device.isPhone && !line.isEmpty { dayLine(p, now) }
            Panes(picked: picked) {
                Group { if view == "table" { table(p, now) } else { page(p, now) } }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { listWidth = $0 }
            } side: { id in
                TaskDetailView(taskId: id, onClose: { store.openTaskId = nil }, place: .side)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("task-side")
            }
        }
        .modifier(PhoneHeadWhere(on: phone, title: title, wordsId: "tasks-title"))
        .toolbar { if phone { phoneBar } }
        .sheet(isPresented: Binding(get: { phone && filtering }, set: { filtering = $0 })) { viewPanel(now.pool, now.raw) }
        .background(Kit.page)
        .modifier(TakesTaskColumn(me: me))
        // who answered a waiting task (WaitReplies): its card says "… replied"
        .task { await WaitReplies.shared.look() }
        .task(id: ShortcutCenter.shared.searchPending) {
            // Search tasks (a key, Settings › Shortcuts): into Find once the screen is up
            guard subject == nil, ShortcutCenter.shared.searchPending else { return }
            ShortcutCenter.shared.searchPending = false
            finding = true
            try? await Task.sleep(for: .milliseconds(250))
            findFocused = true
        }
        .refreshable { store.reload() }
        .sheet(isPresented: $tidy) { NavigationStack { TidyView(list: "tasks") } }
        .onChange(of: lens) { _, l in
            everyDone = false
            if subject != nil { UserDefaults.standard.set(l.laptopId, forKey: Self.subjectLens) }
        }
        .navigationTitle(title)
        .titleOnPage()
        .navigationBarTitleDisplayMode(.inline)
    }

    private var title: String { subject.map(placeName) ?? (lens == .someday ? "Someday" : "Tasks") }

    /// the task open in this screen's own column
    private var picked: Binding<String?> {
        Binding(get: { store.taskInColumn(me) }, set: { if store.taskInColumn(me) != nil { store.openTaskId = $0 } })
    }

    /// what the tab, the filters and Find leave now
    private struct Listed { let raw: [NexusTask], pool: [NexusTask], line: [NexusTask], rows: [NexusTask]; let on: TaskSpot?; let words: [String] }

    private func dayLine(_ p: Planning, _ l: Listed) -> some View {
        TaskDays(rows: l.line, lit: Set(l.pool.map(\.id)), today: p.today, spot: l.on) { pick($0, l.pool, l.words, p.today) }
    }
    private func empty(_ l: Listed) -> some View { nothing(l.on, l.pool, l.raw, elsewhere: l.pool.contains { keeps($0, l.words) }) }

    /// the list or the cards
    private func page(_ p: Planning, _ l: Listed) -> some View {
        let on = l.on, rows = l.rows
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if phone { phoneTop(p, l) } else if Device.isPhone && !l.line.isEmpty { dayLine(p, l) }
                about(l)
                used(on, l.pool, l.raw, rows.count).padding(.horizontal, space.colPad)
                if !phone && subject == nil && lens == .all && subjects.isEmpty && on == nil { LookAlikesCard(planning: p).padding(.horizontal, space.colPad).padding(.top, 10) }
                if !phone { adder }
                if rows.isEmpty {
                    empty(l)
                } else if phone {
                    phoneGroups(p, l)
                } else {
                    let all = groups(rows, p, on)
                    ForEach(all, id: \.key) { g in
                        VStack(alignment: .leading, spacing: 0) {
                            if !g.name.isEmpty {
                                TaskSectionHead(name: g.name, count: g.rows.count, key: g.key, workstream: g.workstream, tone: g.tone, calm: true)
                                    .padding(.horizontal, space.colPad)
                                    .padding(.top, g.key == all.first?.key ? 6 : space.partGap).padding(.bottom, view == "cards" ? 10 : 4)
                            }
                            items(g, p)
                        }
                    }
                }
                if phone { adder.padding(.top, 6) }
                subjectEnd(p)
            }
            .padding(.bottom, max(90, PhonePlus.room))
            .frame(maxWidth: .infinity)
        }
        .background(Kit.page)
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("tasks")
    }

    /// the one place picked, which a new task goes to
    private var into: String? { subject ?? (subjects.count == 1 && !subjects.contains("inbox") ? subjects.first : nil) }
    private func addTask() { store.capture = .init(workstream: into, parent: nil, plan: nil) }

    private var adder: some View {
        Button(action: addTask) {
            HStack(spacing: FramedLine.gap) {
                Image(systemName: "plus").font(.nx(.subheadline)).frame(width: FramedLine.mark)
                Text("Add a task" + (into.map { " to " + placeName($0) } ?? "")).font(.nx(.subheadline))
            }
            .foregroundStyle(Kit.muted)
            .padding(.horizontal, space.colPad)
            .frame(maxWidth: .infinity, minHeight: space.row, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tasks-add")
    }

    /// what a tab of More holds
    @ViewBuilder
    private func about(_ l: Listed) -> some View {
        if Self.nowAndThen.contains(lens) && !l.rows.isEmpty {
            Text(Self.kicker(lens)).font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, space.colPad).padding(.top, 12)
                .accessibilityIdentifier("tasks-about")
        }
    }

    // MARK: the Table look

    /// Table (the laptop's TaskTable.tsx, Dec 26 2026): the tasks the tab, the filters and Find leave, in the one table (DataTable) with
    /// its own views, filter, order and groups. A narrow screen has them as rows. Its saved views are Tasks' own (views/tasks.json).
    private func table(_ p: Planning, _ l: Listed) -> some View {
        let s = store.snapshot
        let spent = TimeTracker.shared.byTask()
        let list = l.rows.map { TaskTable.Row($0, in: s, today: p.today, spent: spent) }
        return DataTable(tableSpec(list, p.today), rows: list) {
            // (a row's own corners are round and cut what stands in them: the space keeps the head clear of them)
            SwiftUI.Section { tableHead(p, l).padding(.vertical, 10).bareRow() }
        } lead: {
            tableHead(p, l)
        } menu: { r in
            TaskMenu(task: r.task)
        } row: { r in
            TaskListRow(task: r.task, lens: lens, open: $open, adding: $adding, calm: calm(r.id, byDay: false, inset: 6))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tasks")
    }

    private func tableHead(_ p: Planning, _ l: Listed) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if phone { phoneTop(p, l) } else if Device.isPhone && !l.line.isEmpty { dayLine(p, l) }
            used(l.on, l.pool, l.raw, l.rows.count)
            if l.rows.isEmpty { empty(l) }
        }
    }

    private func tableSpec(_ rows: [TaskTable.Row], _ today: String) -> TableSpec<TaskTable.Row> {
        let places = store.snapshot.groups.flatMap(\.workstreams).compactMap { store.workstream($0) }
        let columns = TaskTable.columns(rows, places: places, today: today)
        let kinds = Dictionary(columns.map { ($0.id, $0.kind) }, uniquingKeysWith: { $1 })
        let views = TaskTable.views.map { TablePageView(id: $0.id, name: $0.name, look: $0.look) }
        let keeping = TableKeeping(
            path: TaskViewsFile.path, blank: TaskViewsFile.blank,
            list: { TaskViewsFile.tables(TaskViewsFile.list($0)) },
            saveNew: { text, name, look in try TaskViewsFile.saveTable(text, asView(name), look: look) },
            update: { text, id, look in try TaskViewsFile.updateTable(text, id: id, asView(""), look: look, known: kinds).text },
            rename: { text, id, name in try TaskViewsFile.rename(text, id: id, name: name) },
            drop: { text, id in try TaskViewsFile.drop(text, id: id) },
            pressed: { pressed($0) })
        var spec = TableSpec(page: "tasks", one: "task", many: "tasks", columns: columns, views: views, open: { opening(); store.open($0.task) }, ownHead: true, keeping: keeping)
        spec.tick = { r in AnyView(TickRing(task: r.task, size: 18, testId: "table-tick-\(r.id)", said: r.task.text, reach: 10)) }
        return spec
    }

    /// one of his views pressed over the table: what it lists comes with it, and a view of the Cards or the List goes back to those
    private func pressed(_ id: String) {
        let url = store.folder.appendingPathComponent(TaskViewsFile.path)
        if let v = TaskViewsFile.list(try? FolderAccess.read(url)).first(where: { $0.id == id }) { apply(v) }
    }

    // MARK: the one bar

    /// The title, the tabs, Find, View, New task and ⋯. On the iPhone and in a slim window the tabs are a line of their own under it.
    private func bar(_ p: Planning, _ l: Listed) -> some View {
        let roomy = barWidth >= 1060
        let open = finding || !find.isEmpty
        return VStack(spacing: 0) {
            HStack(spacing: slim ? 4 : 10) {
                Text(lens == .someday ? "Someday" : "Tasks").font(.nx(size: slim ? 26 : 20, .bold, display: true)).foregroundStyle(Kit.ink)
                    .lineLimit(1).fixedSize()
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("tasks-title")
                if slim { Spacer(minLength: 8) } else if open && !roomy { findField } else { lensTabs(p) }
                if roomy { findField.frame(width: 210) } else if slim || !open {
                    Button(action: openFind) { sign("magnifyingglass") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Find a task")
                        .accessibilityIdentifier("tasks-find-open")
                }
                viewButton(l)
                // (the iPhone has its floating + for this, and the Add a task line for the place that is picked)
                if !Device.isPhone {
                    Button(action: addTask) {
                        if slim || barWidth < 640 { Image(systemName: "plus").accessibilityLabel("New task") } else { Label("New task", systemImage: "plus") }
                    }
                    .buttonStyle(.kitPrimary).fixedSize()
                    .accessibilityIdentifier("new-task")
                }
                moreMenu
            }
            .padding(.leading, space.colPad).padding(.trailing, slim ? space.colPad - 8 : space.colPad - 4)
            .frame(minHeight: slim ? 48 : 54)
            if slim {
                Group { if open { findField.padding(.vertical, 4) } else { lensTabs(p) } }
                    .padding(.horizontal, space.colPad)
            }
            Kit.line.frame(height: 1)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { barWidth = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tasks-bar")
    }

    // MARK: the iPhone's page

    @ToolbarContentBuilder
    private var phoneBar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button(action: openFind) { Label("Find a task", systemImage: "magnifyingglass") }
                .accessibilityIdentifier("tasks-find-open")
        }
        ToolbarItem(placement: .topBarTrailing) {
            let n = usedCount
            Button { filtering = true } label: { Label(n > 0 ? "View, \(n) filter\(n == 1 ? "" : "s") in use" : "View", systemImage: "slider.horizontal.3") }
                .tint(n > 0 ? Theme.accent : Kit.ink)
                .accessibilityIdentifier("tasks-filter")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu { moreChoices } label: { Label("More", systemImage: "ellipsis") }
                .accessibilityIdentifier("tasks-more")
        }
    }

    /// Find's field stays over the list while it is open
    @ViewBuilder
    private var phoneFind: some View {
        if finding || !find.isEmpty {
            findField.padding(.horizontal, space.colPad).padding(.vertical, 6)
        }
    }

    /// The tabs and the one quiet line, which go with the page: its days ("1 late, 2 today, 2 this week"), opening to the strip of
    /// days, and what looks like the same task, opening to the card that merges them.
    @ViewBuilder
    private func phoneTop(_ p: Planning, _ l: Listed) -> some View {
        if !finding && find.isEmpty { lensTabs(p).padding(.horizontal, space.colPad) }
        let at: [TaskSpot] = l.line.map { TaskSpot.of($0, today: p.today) }
        let days: String? = PhoneToday.days(late: at.filter { $0 == .late }.count, today: at.filter { $0 == .today }.count,
                                            week: at.filter { TaskSpot.ahead.holds($0) }.count)
        let asks: Bool = lens == .all && subjects.isEmpty && l.on == nil && l.words.isEmpty
        let pairs: Int = asks ? LookAlikesCard.pairs(p).filter { !notSame.contains($0.id) }.count : 0
        Group {
            if let words = PhoneToday.line(days: days ?? (l.line.isEmpty ? nil : "Later and no day"), pairs: pairs) {
                PhoneLine(page: "tasks", id: "days") {
                    Text(words).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1).minimumScaleFactor(0.85)
                } content: {
                    VStack(alignment: .leading, spacing: 10) {
                        if !l.line.isEmpty { dayLine(p, l) }
                        if pairs > 0 { LookAlikesCard(planning: p, answered: { notSame = $0 }).padding(.horizontal, 12) }
                    }
                    .padding(.bottom, 10)
                }
            }
        }
        .task(id: store.snapshot.loadedAt) { notSame = LookAlikesCard.readSkipped(store.folder) }
    }

    /// The groups, each folding by its heading. What Find or a filter leaves is open, and remembered apart.
    private func phoneGroups(_ p: Planning, _ l: Listed) -> some View {
        let all = groups(l.rows, p, l.on)
        let narrowed: Bool = l.on != nil || !l.words.isEmpty || !subjects.isEmpty || !tags.isEmpty
        let whole: Bool = lens == .all && !narrowed
        return VStack(alignment: .leading, spacing: space.partGap / 2) {
            ForEach(all, id: \.key) { g in
                VStack(alignment: .leading, spacing: 0) {
                    if g.name.isEmpty { phoneItems(g) } else {
                        PhoneFold(g.name, page: narrowed ? "tasks.found" : "tasks.\(lens.laptopId)", id: g.key, count: "\(g.rows.count)",
                                  tint: g.tone == nil ? store.color(workstream: g.workstream) : nil,
                                  ink: g.tone == Theme.late ? Theme.late : g.tone == Theme.accent ? Theme.accent : Kit.ink,
                                  startsOpen: PhoneToday.startsOpen(group: g.key, all: whole, alone: all.count == 1)) { phoneItems(g) }
                    }
                }
            }
        }
        .padding(.horizontal, space.colPad)
        .padding(.top, 4)
    }

    private func phoneItems(_ g: TaskGroup) -> some View {
        var c = calm("", byDay: ["when-late", "when-today", "when-tomorrow"].contains(g.key), inset: 0)
        c.ends = true
        return VStack(spacing: view == "cards" ? 10 : 0) {
            ForEach(g.rows) { t in
                if view == "cards" {
                    TaskCard(task: t, lens: lens, open: $open, adding: $adding, calm: c)
                } else {
                    TaskListRow(task: t, lens: lens, open: $open, adding: $adding, calm: c)
                }
            }
        }
        .padding(.bottom, view == "cards" ? 8 : 0)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("task-items")
    }

    // MARK: a class's own list

    /// Under the class's bar: Find, the lens, View (New task is in the class's bar). A phone and a slim window have Find behind its glass.
    private func subjectBar(_ p: Planning, _ l: Listed) -> some View {
        let open = finding || !find.isEmpty
        return HStack(spacing: slim ? 4 : 10) {
            if slim {
                if open { findField } else {
                    lensPick(p)
                    Spacer(minLength: 8)
                    Button(action: openFind) { sign("magnifyingglass") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Find a task")
                        .accessibilityIdentifier("tasks-find-open")
                }
            } else {
                findField.frame(maxWidth: 260)
                lensPick(p)
                Spacer(minLength: 8)
            }
            viewButton(l)
        }
        .padding(.leading, space.colPad).padding(.trailing, space.colPad - 6)
        .frame(minHeight: 48)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("class-tasks-bar")
    }

    /// which of its tasks: every lens with its count
    private func lensPick(_ p: Planning) -> some View {
        Menu {
            ForEach(Planning.Lens.allCases) { l in
                let words = "\(l.rawValue)  \(count(p, l))"
                Button { withAnimation(Kit.snap) { lens = l } } label: {
                    if l == lens { Label(words, systemImage: "checkmark") } else { Text(words) }
                }
                .accessibilityIdentifier("lens-more-\(l.laptopId)")
            }
        } label: {
            HStack(spacing: 5) {
                Text(lens.rawValue).foregroundStyle(Kit.ink)
                Text("\(count(p, lens))").monospacedDigit().foregroundStyle(Kit.faint)
                Image(systemName: "chevron.down").font(.nx(size: 10, .semibold)).foregroundStyle(Kit.muted)
            }
            .font(.nx(.subheadline, .medium))
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .fixedSize()
        .accessibilityLabel("\(lens.rawValue), \(count(p, lens))")
        .accessibilityHint("Which of its tasks")
        .accessibilityIdentifier("lens-pick")
    }

    /// after a class's list: the rest of what it ticked, then its notes
    @ViewBuilder
    private func subjectEnd(_ p: Planning) -> some View {
        if let subject, lens == .done { doneMore(p, subject) }
        if let end { end }
    }

    @ViewBuilder
    private func doneMore(_ p: Planning, _ id: String) -> some View {
        let all = TaskLenses.rows(p, .done, in: id, everyDone: true).count
        if all > count(p, .done) {
            quiet(everyDone ? "Show the last 14 days" : "Show all \(all)") { everyDone.toggle() }
                .padding(.horizontal, space.colPad)
                .accessibilityIdentifier("class-done-all")
        }
    }

    private func openFind() {
        withAnimation(Kit.snap) { finding = true }
        // (the field has to stand before it can have the keyboard)
        Task { try? await Task.sleep(for: .milliseconds(60)); findFocused = true }
    }

    private func sign(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 15, weight: .medium)).foregroundStyle(Kit.ink)
            .frame(width: max(36, space.tap), height: max(36, space.tap)).contentShape(Rectangle())
    }

    private func lensTabs(_ p: Planning) -> some View {
        let counts: [Planning.Lens: Int] = Dictionary(uniqueKeysWithValues: Planning.Lens.allCases.map { ($0, count(p, $0)) })
        // the tabs he hid are gone (the one he's on stays until he leaves it); one with nothing in it, and those looked at now and then,
        // wait in More. Press and hold a tab to hide it, ⋯ › Tabs to show brings it back
        let usable = Planning.Lens.allCases.filter { $0 == lens || !hideLenses.contains($0.laptopId) }
        let tabs = usable.filter { $0 == lens || $0 == .all || ((counts[$0] ?? 0) > 0 && !Self.nowAndThen.contains($0)) }
        let more = usable.filter { !tabs.contains($0) }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(tabs) { l in
                    let on = l == lens
                    Button { withAnimation(Kit.snap) { lens = l } } label: {
                        HStack(spacing: 5) {
                            Text(l.rawValue).foregroundStyle(on ? Kit.ink : Kit.muted)
                            Text("\(counts[l] ?? 0)").monospacedDigit().foregroundStyle(Kit.faint)
                        }
                        .font(.nx(.subheadline, on ? .medium : .regular))
                        .padding(.horizontal, 10).frame(minHeight: 34)
                        .background(on ? Kit.selected : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("lens-\(l.rawValue)")
                    .contextMenu {
                        if l != .all { Button { hide(lens: l) } label: { Label("Hide the \(l.rawValue) tab", systemImage: "eye.slash") }.accessibilityIdentifier("lens-hide") }
                    }
                }
                if !more.isEmpty {
                    Menu {
                        ForEach(more) { l in
                            Button("\(l.rawValue)  \(counts[l] ?? 0)") { withAnimation(Kit.snap) { lens = l } }.accessibilityIdentifier("lens-more-\(l.laptopId)")
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("More")
                            Image(systemName: "chevron.down").font(.nx(size: 10, .semibold))
                        }
                        .font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(.horizontal, 10).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .fixedSize()
                    .accessibilityLabel("More tabs")
                    .accessibilityIdentifier("lens-tabs")
                }
            }
        }
        // (the first tab's words stand level with what is under them, its light a little out)
        .padding(.leading, slim ? -10 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// ⋯: what is pressed now and then
    private var moreMenu: some View {
        Menu { moreChoices } label: { sign("ellipsis") }
            .accessibilityLabel("More")
            .accessibilityIdentifier("tasks-more")
    }

    @ViewBuilder
    private var moreChoices: some View {
        Button { tidy = true } label: { Label("Tidy up", systemImage: "sparkles") }.accessibilityIdentifier("tasks-tidy")
        Menu {
            ForEach(Planning.Lens.allCases) { l in
                let on = !hideLenses.contains(l.laptopId)
                Button {
                    if on { hide(lens: l) } else { withAnimation(Kit.snap) { hideLensesRaw = hideLenses.filter { $0 != l.laptopId }.joined(separator: "|") } }
                } label: { if on { Label(l.rawValue, systemImage: "checkmark") } else { Text(l.rawValue) } }
                .disabled(l == .all)
                .accessibilityIdentifier("lens-shown-\(l.laptopId)")
            }
            if !hideLenses.isEmpty { Button("Show every tab") { withAnimation(Kit.snap) { hideLensesRaw = "" } }.accessibilityIdentifier("lens-show-all") }
        } label: { Label(hideLenses.isEmpty ? "Tabs to show" : "Tabs to show (\(hideLenses.count) hidden)", systemImage: "eye") }
            .accessibilityIdentifier("tasks-tabs-shown")
    }

    // MARK: how it looks

    private func seg(_ on: Bool, _ title: String, action: @escaping () -> Void) -> some View {
        Button { withAnimation(Kit.snap) { action() } } label: {
            Text(title).font(.nx(.subheadline, on ? .medium : .regular)).foregroundStyle(on ? Kit.ink : Kit.muted).lineLimit(1)
                .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 38)
                .background(on ? Kit.page : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .shadow(color: .black.opacity(on ? 0.06 : 0), radius: 2, y: 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var grouping: some View {
        HStack(spacing: 0) {
            seg(group == "when", "By day") { group = "when" }.accessibilityIdentifier("group-when")
            seg(group == "subject", "By subject") { group = "subject" }.accessibilityIdentifier("group-subject")
            seg(group == "none", "In order") { group = "none" }.accessibilityIdentifier("group-none")
        }
        .padding(3).background(Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var looks: some View {
        HStack(spacing: 0) {
            seg(view == "list", "List") { view = "list" }.accessibilityIdentifier("view-list")
            seg(view == "cards", "Cards") { view = "cards" }.accessibilityIdentifier("view-cards")
            if subject == nil { seg(view == "table", "Table") { view = "table" }.accessibilityIdentifier("view-table") }
        }
        .padding(3).background(Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var findField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(Kit.faint)
            TextField("Find a task", text: $find).font(.nx(.subheadline)).focused($findFocused).autocorrectionDisabled()
                .accessibilityIdentifier("tasks-find")
            if finding || !find.isEmpty {
                Button { find = ""; findFocused = false; withAnimation(Kit.snap) { finding = false } } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Kit.muted)
                        .frame(width: 32, height: 38).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -10)
                .accessibilityLabel("Close Find")
                .accessibilityIdentifier("tasks-find-close")
            }
        }
        .padding(.horizontal, 10).frame(minHeight: 38)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// Views: this lens, these filters and this look under a name, shared with the laptop (TaskViewsMenu, views/tasks.json)
    private var viewsMenu: some View {
        TaskViewsMenu(current: { asView($0) }, apply: { v in withAnimation(Kit.snap) { apply(v) } })
    }

    private func asView(_ name: String) -> TaskView {
        TaskView(name: name, lens: lens, view: view, group: group, ws: subjects.sorted(), tags: tags.sorted(), short: shortFirst, hideWs: hideWs, hideTags: hideTags)
    }

    private func apply(_ v: TaskView) {
        spot = nil
        lens = v.lens
        view = v.view
        // (By day and By subject are the Cards' and the List's: a view of the Table leaves them as he had them)
        if v.view != "table" { group = v.group }
        TableState.of("tasks").go(v.view == "table" ? v.id : TaskTable.views[0].id)
        subjects = Set(v.ws)
        tags = Set(v.tags)
        shortFirst = v.short
        hideWsRaw = v.hideWs.joined(separator: "|")
        hideTagsRaw = v.hideTags.joined(separator: "|")
        hideLensesRaw = hideLenses.filter { $0 != v.lens.laptopId }.joined(separator: "|")
    }

    /// how many filters are in use
    private var usedCount: Int { subjects.count + tags.count + hideWs.count + hideTags.count + (shortFirst ? 1 : 0) }

    private func viewButton(_ l: Listed) -> some View {
        let n = usedCount
        return Button { filtering = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "slider.horizontal.3").font(.system(size: 15, weight: .medium))
                if !slim { Text("View").font(.nx(.subheadline, .medium)) }
                if n > 0 { Text("\(n)").font(.nx(.footnote, .semibold)).monospacedDigit() }
            }
            .foregroundStyle(n > 0 ? Theme.accent : Kit.ink)
            .padding(.horizontal, 6)
            .frame(minWidth: 36, minHeight: max(36, space.tap))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel(n > 0 ? "View, \(n) filter\(n == 1 ? "" : "s") in use" : "View")
        .accessibilityIdentifier("tasks-filter")
        .popover(isPresented: Binding(get: { !phone && filtering }, set: { filtering = $0 }), arrowEdge: .top) { viewPanel(l.pool, l.raw) }
    }

    // MARK: the filters

    /// View: how the tasks look and are grouped, the places and the tags of this tab (a press keeps only its tasks, press and hold hides
    /// them), the order, and the saved views.
    private func viewPanel(_ pool: [NexusTask], _ raw: [NexusTask]) -> some View {
        let c = chipCounts(pool)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Text("View").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                Spacer(minLength: 8)
                if !subjects.isEmpty || !tags.isEmpty || shortFirst {
                    quiet("Clear") { clearFilters() }.accessibilityIdentifier("filter-clear")
                }
                Button("Done") { filtering = false }.font(.nx(.body, .medium)).tint(Theme.accent).frame(minHeight: 44)
                    .accessibilityIdentifier("filter-done")
            }
            .padding(.horizontal, 18).padding(.top, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        panelTitle("Show as")
                        looks
                    }
                    if view != "table" && subject == nil {
                        VStack(alignment: .leading, spacing: 8) {
                            panelTitle("Group")
                            grouping
                        }
                    }
                    if subject == nil { placeChips(c, raw) }
                    tagChips(c, raw)
                    VStack(alignment: .leading, spacing: 8) {
                        panelTitle("Order")
                        chip(on: shortFirst, dot: nil, title: "Shortest first", count: nil) { shortFirst.toggle() }
                            .accessibilityIdentifier("tasks-short")
                    }
                    // (the table's own strip has them)
                    if view != "table" && subject == nil {
                        VStack(alignment: .leading, spacing: 8) {
                            panelTitle("Saved views")
                            viewsMenu
                        }
                    }
                    if subject == nil { Text("Press and hold a place or a tag to hide it.").font(.nx(.footnote)).foregroundStyle(Kit.faint) }
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 320, idealWidth: 400, maxWidth: .infinity, minHeight: 300, idealHeight: 620, maxHeight: .infinity)
        .background(Kit.page)
        .presentationDetents([.medium, .large])
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("filter-panel")
    }

    private func panelTitle(_ s: String) -> some View { Text(s).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted) }

    private func clearFilters() {
        subjects = []
        tags = []
        shortFirst = false
    }

    private func placeName(_ k: String) -> String { k == "inbox" ? "Inbox" : store.workstream(k)?.name ?? k }
    private func placeTone(_ k: String) -> Color { store.color(workstream: k == "inbox" ? nil : k) }

    @ViewBuilder
    private func placeChips(_ c: ChipCounts, _ raw: [NexusTask]) -> some View {
        if c.order.count > 1 || !subjects.isEmpty || !hideWs.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    panelTitle("Places")
                    Spacer()
                    if c.order.count > 1 { hideMenu(c) }
                }
                FlowRow(spacing: 8) {
                    ForEach(c.order, id: \.self) { k in
                        let on = subjects.contains(k)
                        chip(on: on, dot: placeTone(k), title: placeName(k), count: c.counts[k] ?? 0) {
                            if on { subjects.remove(k) } else { subjects.insert(k) }
                        }
                        .contextMenu { chipMenu(only: { subjects = [k] }, hide: { hide(ws: k) }, name: placeName(k)) }
                        .accessibilityIdentifier("filter-ws-\(k)")
                    }
                    ForEach(hideWs, id: \.self) { k in hiddenPlace(k, raw).accessibilityIdentifier("filter-hidden-ws-\(k)") }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("subject-chips")
            }
        }
    }

    @ViewBuilder
    private func tagChips(_ c: ChipCounts, _ raw: [NexusTask]) -> some View {
        if !c.tags.isEmpty || !hideTags.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                panelTitle("Tags")
                FlowRow(spacing: 8) {
                    ForEach(c.tags.keys.sorted(), id: \.self) { t in
                        let on = tags.contains(t)
                        chip(on: on, dot: nil, title: "#" + t, count: c.tags[t] ?? 0) { if on { tags.remove(t) } else { tags.insert(t) } }
                            .contextMenu { chipMenu(only: { tags = [t] }, hide: { hide(tag: t) }, name: "#" + t) }
                            .accessibilityIdentifier("filter-tag-\(t)")
                    }
                    ForEach(hideTags, id: \.self) { t in hiddenTag(t, raw).accessibilityIdentifier("filter-hidden-tag-\(t)") }
                }
            }
        }
    }

    /// Hide…: a place to leave out (also: press and hold a chip)
    private func hideMenu(_ c: ChipCounts) -> some View {
        Menu {
            ForEach(c.order, id: \.self) { k in Button(placeName(k)) { hide(ws: k) }.accessibilityIdentifier("hide-ws-\(k)") }
        } label: {
            Label("Hide…", systemImage: "eye.slash").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                .frame(minHeight: 36).contentShape(Rectangle())
        }
        .accessibilityIdentifier("hide-ws")
    }

    private func hiddenPlace(_ k: String, _ raw: [NexusTask]) -> some View {
        hiddenChip(dot: placeTone(k), title: placeName(k), count: raw.filter { wsKey($0) == k }.count) {
            hideWsRaw = hideWs.filter { $0 != k }.joined(separator: "|")
        }
    }

    private func hiddenTag(_ t: String, _ raw: [NexusTask]) -> some View {
        hiddenChip(dot: nil, title: "#" + t, count: raw.filter { $0.tags.contains(t) }.count) {
            hideTagsRaw = hideTags.filter { $0 != t }.joined(separator: "|")
        }
    }

    /// What narrows the list now, each a chip that takes it off, with how many are left: a line that slides on the iPhone. Nothing in
    /// use, no line.
    @ViewBuilder
    private func used(_ on: TaskSpot?, _ pool: [NexusTask], _ raw: [NexusTask], _ left: Int) -> some View {
        let hidden = raw.count - pool.count
        if on != nil || usedCount > 0 || left != pool.count {
            Group {
                if Device.isPhone {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) { usedChips(on, raw, left: left, of: pool.count, hidden: hidden) }.padding(.horizontal, space.colPad)
                    }
                    .padding(.horizontal, -space.colPad)
                } else {
                    FlowRow(spacing: 8) { usedChips(on, raw, left: left, of: pool.count, hidden: hidden) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("tasks-used")
        }
    }

    @ViewBuilder
    private func usedChips(_ on: TaskSpot?, _ raw: [NexusTask], left: Int, of all: Int, hidden: Int) -> some View {
        if let on {
            usedChip(dot: nil, title: on.name(today: store.today)) { spot = nil }.accessibilityIdentifier("used-day")
        }
        ForEach(subjects.sorted(), id: \.self) { k in
            usedChip(dot: placeTone(k), title: placeName(k)) { subjects.remove(k) }.accessibilityIdentifier("used-ws-\(k)")
        }
        ForEach(tags.sorted(), id: \.self) { t in
            usedChip(dot: nil, title: "#" + t) { tags.remove(t) }.accessibilityIdentifier("used-tag-\(t)")
        }
        if shortFirst { usedChip(dot: nil, title: "Shortest first") { shortFirst = false }.accessibilityIdentifier("used-short") }
        ForEach(hideWs, id: \.self) { k in hiddenPlace(k, raw).accessibilityIdentifier("chip-hidden-ws-\(k)") }
        ForEach(hideTags, id: \.self) { t in hiddenTag(t, raw).accessibilityIdentifier("chip-hidden-tag-\(t)") }
        Text((left == all ? "\(all) task\(all == 1 ? "" : "s")" : "\(left) of \(all)") + (hidden > 0 ? " · \(hidden) hidden" : ""))
            .font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize().frame(minHeight: 44)
            .accessibilityIdentifier("tasks-count")
        if subjects.count + tags.count > 1 { quiet("Clear") { clearFilters() }.accessibilityIdentifier("chips-clear") }
        if hideWs.count + hideTags.count > 1 {
            quiet("Show all") {
                hideWsRaw = ""
                hideTagsRaw = ""
            }
            .accessibilityIdentifier("chips-show-all")
        }
    }

    /// a filter in use: a tap takes it off
    private func usedChip(dot: Color?, title: String, _ off: @escaping () -> Void) -> some View {
        let tone: Color = dot ?? Theme.accent
        return Button { withAnimation(Kit.snap) { off() } } label: {
            HStack(spacing: 6) {
                if let dot { SubjectDot(color: dot, size: 6) }
                Text(title).foregroundStyle(Kit.ink).lineLimit(1)
                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(Kit.muted)
            }
            .font(.nx(.footnote))
            .padding(.horizontal, 10).frame(minHeight: 32)
            .background(tone.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title). Take this filter off")
    }

    /// Nothing to show: why, and the one thing to press.
    private func nothing(_ on: TaskSpot?, _ pool: [NexusTask], _ raw: [NexusTask], elsewhere: Bool) -> some View {
        let words: String
        var act: (title: String, run: () -> Void)?
        if pool.isEmpty && !raw.isEmpty {
            words = "Only tasks you hid are here (\(raw.count))."
            act = ("Show them", { hideWsRaw = ""; hideTagsRaw = "" })
        } else if let on, elsewhere {
            words = "Nothing here for \(on.name(today: store.today))."
            act = ("Show every day", { spot = nil })
        } else if !pool.isEmpty {
            words = "Nothing matches the filters."
            act = ("Clear filters", { clearFilters(); spot = nil; find = "" })
        } else {
            words = Self.empty(lens)
        }
        return VStack(spacing: 4) {
            Text(words).font(.nx(.callout)).foregroundStyle(Kit.muted).multilineTextAlignment(.center)
                .accessibilityIdentifier("tasks-empty")
            if let act {
                Button(act.title) { withAnimation(Kit.snap) { act.run() } }.font(.nx(.callout, .medium)).tint(Theme.accent).frame(minHeight: 44)
                    .accessibilityIdentifier("tasks-empty-act")
            }
        }
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity)
    }

    private typealias ChipCounts = (order: [String], counts: [String: Int], tags: [String: Int])

    /// The subjects in the lens (in the order they come, with any picked one that has none now), and the tags with their counts.
    private func chipCounts(_ pool: [NexusTask]) -> ChipCounts {
        var counts: [String: Int] = [:], order: [String] = [], tagCounts: [String: Int] = [:]
        for t in pool {
            let k = wsKey(t)
            if counts[k] == nil { order.append(k) }
            counts[k, default: 0] += 1
            for g in Set(t.tags) { tagCounts[g, default: 0] += 1 }
        }
        for k in subjects.sorted() where counts[k] == nil { order.append(k); counts[k] = 0 }
        for g in tags where tagCounts[g] == nil { tagCounts[g] = 0 }
        order.removeAll { hideWs.contains($0) }
        for g in hideTags { tagCounts[g] = nil }
        return (order, counts, tagCounts)
    }

    /// a word to press at the end of the chips
    private func quiet(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(title) { withAnimation(Kit.snap) { action() } }
            .font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted).buttonStyle(.plain).frame(minHeight: 44)
    }

    /// a chip's press-and-hold menu: only this, or hide it
    @ViewBuilder
    private func chipMenu(only: @escaping () -> Void, hide: @escaping () -> Void, name: String) -> some View {
        Button { withAnimation(Kit.snap) { only() } } label: { Label("Show only \(name)", systemImage: "checkmark") }
        if subject == nil { Button { hide() } label: { Label("Hide \(name)", systemImage: "eye.slash") }.accessibilityIdentifier("chip-hide") }
    }

    /// a hidden place or tag: struck through, with how many it hides; a tap shows it again
    private func hiddenChip(dot: Color?, title: String, count: Int, show: @escaping () -> Void) -> some View {
        Button { withAnimation(Kit.snap) { show() } } label: {
            HStack(spacing: 6) {
                Image(systemName: "eye.slash").font(.system(size: 10))
                if let dot { SubjectDot(color: dot, size: 6).opacity(0.5) }
                Text(title).strikethrough()
                Text("\(count)")
            }
            .font(.nx(.footnote)).foregroundStyle(Kit.faint)
            .padding(.horizontal, 10).frame(minHeight: 32)
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Kit.line))
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), hidden. Show it")
    }

    private func chip(on: Bool, dot: Color?, title: String, count: Int?, action: @escaping () -> Void) -> some View {
        Button { withAnimation(Kit.snap) { action() } } label: {
            HStack(spacing: 6) {
                if let dot { SubjectDot(color: dot, size: 6) }
                Text(title).foregroundStyle(Kit.ink)
                if let count { Text("\(count)").foregroundStyle(Kit.faint) }
            }
            .font(.nx(.footnote))
            .padding(.horizontal, 10).frame(minHeight: 36)
            .background(on ? (dot ?? Theme.accent).opacity(0.16) : Kit.rests, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(on ? (dot ?? Theme.accent).opacity(0.6) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: the cards and the list

    private struct TaskGroup { var key: String; var name: String; var workstream: String?; var rows: [NexusTask]; var tone: Color? = nil }

    /// the tabs By day sorts: the others have an order of their own (the longest wait first, the newest tick first)
    private static let byDay: [Planning.Lens] = [.all, .deadlines, .noDate, .slipped]

    private func groups(_ rows: [NexusTask], _ p: Planning, _ on: TaskSpot?) -> [TaskGroup] {
        if let on {
            // pressed on the line: one group, under its name
            let key: String = on == .late ? "when-late" : on == .today ? "when-today" : on == TaskSpot.none ? "when-none" : "when-day"
            let mark: Color = on == .late ? Theme.late : on == .today ? Theme.accent : Kit.faint
            return [TaskGroup(key: key, name: on.name(today: p.today), workstream: nil, rows: rows, tone: mark)]
        }
        if lens == .asks {
            // by person, as they come (TaskLenses sorts them so)
            var out: [TaskGroup] = []
            for t in rows {
                let who: String = t.ask ?? ""
                if let last = out.last, last.name.lowercased() == who.lowercased() { out[out.count - 1].rows.append(t) } else {
                    out.append(TaskGroup(key: "ask-" + who.lowercased(), name: who, workstream: nil, rows: [t], tone: Kit.faint))
                }
            }
            return out
        }
        // the sections are NexusCore's (TaskViewRows.swift), the same as the Second screen's for a saved view; By day only for the tabs it sorts
        let by = group == "when" && !Self.byDay.contains(lens) ? "" : group
        return TaskView.sections(rows, group: by, p, name: { store.workstreamName($0) }).map { s in
            TaskGroup(key: s.key, name: s.name, workstream: s.workstream, rows: s.rows, tone: s.when.map(TaskSectionHead.tone))
        }
    }

    private func opening() { if !Device.isPhone { store.takeTaskColumn(me) } }

    private func calm(_ id: String, byDay: Bool, inset: CGFloat? = nil) -> TaskRow.Calm {
        TaskRow.Calm(byDay: byDay, waits: lens == .waiting, wide: wide && inset == nil, picked: store.taskInColumn(me) == id, inset: inset, opening: opening)
    }

    @ViewBuilder
    private func items(_ g: TaskGroup, _ p: Planning) -> some View {
        // (the heading says the day: the row needn't)
        let byDay = spot.map { s in if case .day = s { return true } else { return s == .late || s == .today } }
            ?? ["when-late", "when-today", "when-tomorrow"].contains(g.key)
        if view == "cards" {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                ForEach(g.rows) { t in TaskCard(task: t, lens: lens, open: $open, adding: $adding, calm: calm(t.id, byDay: byDay), here: subject) }
            }
            .padding(.horizontal, space.colPad)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("task-items")
        } else {
            VStack(spacing: 0) {
                ForEach(g.rows) { t in
                    TaskListRow(task: t, lens: lens, open: $open, adding: $adding, calm: calm(t.id, byDay: byDay), here: subject)
                    if t.id != g.rows.last?.id { CalmHairline() }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("task-items")
        }
    }
}

// MARK: a card and a row: the one task row (TaskRow) with its subtasks opened in place

/// A task as a card: the one task row at card size; its "3/5" opens its subtasks under it, add a step opens them with the line to
/// type one.
private struct TaskCard: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask
    let lens: Planning.Lens
    @Binding var open: Set<String>
    @Binding var adding: String?
    let calm: TaskRow.Calm
    var here: String? = nil

    var body: some View {
        let shown = open.contains(task.id) || adding == task.id
        TaskRow(task: task, calm: calm, showWorkstream: here == nil || task.workstream != here, size: .card, doneLens: lens == .done,
                below: shown ? AnyView(SubtaskList(task: task, adding: $adding).padding(.leading, 28)) : nil,
                onSteps: { toggle(open: $open, adding: $adding, task.id) }, stepsOpen: shown,
                onAddStep: lens == .done ? nil : { open.insert(task.id); adding = task.id },
                testId: "task-card", stepsId: "card-subcount")
    }
}

/// A task as a list row: the one task row, its "3/5" opening its subtasks under it.
struct TaskListRow: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask
    let lens: Planning.Lens
    @Binding var open: Set<String>
    @Binding var adding: String?
    var menu = true
    /// the calm row, where the place is redrawn
    var calm: TaskRow.Calm? = nil
    /// the subject whose own list it is in: only a task that lives elsewhere says where
    var here: String? = nil
    @Environment(\.space) private var space

    var body: some View {
        let shown = open.contains(task.id) || adding == task.id
        TaskRow(task: task, calm: calm, showWorkstream: here == nil || task.workstream != here, doneLens: lens == .done,
                below: shown ? AnyView(SubtaskList(task: task, adding: $adding).padding(.leading, 32 + inset).padding(.trailing, inset)) : nil,
                onSteps: { toggle(open: $open, adding: $adding, task.id) }, stepsOpen: shown,
                onAddStep: calm == nil || lens == .done ? nil : { open.insert(task.id); adding = task.id },
                testId: "task-row", stepsId: "row-subcount", menu: menu)
            .padding(.horizontal, calm == nil ? 6 : 0).padding(.vertical, calm != nil ? 0 : Device.isPhone ? 4 : 1)
    }
    private var inset: CGFloat { calm.map { $0.inset ?? space.colPad } ?? 0 }
}

/// a task's subtasks open, or fold (and stop adding to them)
private func toggle(open: Binding<Set<String>>, adding: Binding<String?>, _ id: String) {
    if open.wrappedValue.contains(id) || adding.wrappedValue == id {
        open.wrappedValue.remove(id)
        if adding.wrappedValue == id { adding.wrappedValue = nil }
    } else {
        open.wrappedValue.insert(id)
    }
}

/// A task's subtasks in place: tick them, open one, and add one on the line below, read as capture reads a line ("q1-5 by thu 30m").
struct SubtaskList: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask
    @Binding var adding: String?
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(store.snapshot.children(of: task)) { s in
                HStack(spacing: 8) {
                    TickRing(task: s).scaleEffect(0.8).frame(width: 18, height: 18)
                    Text(s.text).font(.nx(.subheadline)).foregroundStyle(s.done ? Kit.faint : Kit.ink).strikethrough(s.done, color: Kit.faint).lineLimit(2)
                    Spacer(minLength: 4)
                    if let d = s.due, !s.done {
                        let w = TimeWords.due(d, today: store.today)
                        Text(w.text).font(.nx(.caption)).foregroundStyle(w.late ? Theme.late : Kit.faint)
                    }
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
                .onTapGesture { store.open(s) }
            }
            if store.canEdit(task) {
                HStack(spacing: 8) {
                    Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(Kit.faint).frame(width: 18)
                    TextField("Add a subtask", text: $text)
                        .font(.nx(.subheadline)).focused($focused).autocorrectionDisabled().submitLabel(.next)
                        .onSubmit(add)
                        .accessibilityIdentifier("subtask-add")
                }
                .padding(.vertical, 4)
                if focused, let chips = preview, !chips.isEmpty {
                    Text(chips).font(.nx(.caption)).foregroundStyle(Theme.accent).padding(.leading, 26)
                }
            }
        }
        .onAppear { if adding == task.id { focused = true } }
        .onChange(of: focused) { if !focused && adding == task.id { adding = nil } }
    }

    /// What the line will set, said as the capture preview says it.
    private var preview: String? {
        let p = CaptureParse.parseLine(text, in: store.snapshot, today: store.today, commands: false)
        guard p.kind == .task, p.ok else { return nil }
        return CaptureParse.chips(p, landing: nil, today: store.today).map(\.text).joined(separator: " · ")
    }

    private func add() {
        let p = CaptureParse.parseLine(text, in: store.snapshot, today: store.today, commands: false)
        guard p.kind == .task, p.ok else { return }
        _ = store.add(title: p.title, workstream: task.workstream, parent: task, due: p.facts.due, plan: p.facts.planEntries, key: p.facts.key,
                      est: p.facts.est, extras: p.facts)
        text = ""
        focused = true
    }
}

// MARK: a task with its subtasks, as indented rows (shared with WorkstreamView)

enum TaskTree {
    /// One row of a tree: the task, how deep it sits under the row's root, and whether it has subtasks to fold.
    struct Row: Identifiable {
        var task: NexusTask
        var level: Int
        var hasKids: Bool
        var id: String { task.id }
    }

    /// The roots, each followed by the subtasks `keep` lets through (depth first, file order), skipping folded ones' subtasks.
    static func rows(_ roots: [NexusTask], in s: Snapshot, folded: Set<String>, keep: @escaping (NexusTask) -> Bool) -> [Row] {
        var out: [Row] = []
        func walk(_ t: NexusTask, _ level: Int) {
            let kids = s.children(of: t).filter(keep)
            out.append(Row(task: t, level: level, hasKids: !kids.isEmpty))
            if folded.contains(t.id) { return }
            for k in kids { walk(k, level + 1) }
        }
        for r in roots { walk(r, 0) }
        return out
    }
}

/// A tree row: indented by its level, with a chevron that folds its subtasks.
struct TaskTreeRow: View {
    let row: TaskTree.Row
    @Binding var folded: Set<String>
    /// whether any row of its list folds: with none, the words begin at the edge (the chevrons' column stood empty)
    var folds = true
    var showWorkstream = false

    var body: some View {
        let isFolded = folded.contains(row.task.id)
        HStack(alignment: .top, spacing: 2) {
            if row.hasKids {
                Button {
                    // Adds the id when open, takes it out when folded.
                    withAnimation(.snappy) { folded.formSymmetricDifference([row.task.id]) }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.nx(.caption, .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isFolded ? 0 : 90))
                        .frame(width: 22, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(isFolded ? "Show subtasks" : "Hide subtasks")
            } else if folds {
                Color.clear.frame(width: 22, height: 30)
            }
            // A root shows its crumb (a subtask whose parent is done); indented rows sit under their parent already.
            // in a List: its swipes are the List's own (taskSwipes)
            TaskRow(task: row.task, showWorkstream: showWorkstream, showCrumb: row.level == 0, compact: row.level > 0, swipes: .none)
        }
        .padding(.leading, CGFloat(row.level) * 22)
    }
}

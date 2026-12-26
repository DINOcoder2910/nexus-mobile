import SwiftUI
import NexusCore

/// Tasks, as the new laptop app has it (switch-over step 4b, Nov 21 2026; nexus `desktop/src/screens/Tasks.tsx`): every task, one lens
/// at a time (All, Deadlines, Waiting on, No date, Slipped, Done, Someday), as cards or a list, narrowed by subject, tag and words.
/// Since Dec 26 2026 also as a table (`table`).
/// A card opens the task; its circle ticks it; its subtasks open in place (the count, or the checklist button to add one). The lenses
/// are NexusCore TaskLenses, the same as the laptop's. The view, the grouping and the lens are remembered. On top stands the line of
/// days (TaskDays, Dec 23 2026); a tab with nothing in it waits in More, and the filters are one panel with what is in use as chips.
struct TasksView: View {
    @Environment(NexusStore.self) private var store
    @State private var lens: Planning.Lens
    @AppStorage("tasksView") private var view = "cards"
    @AppStorage("tasksGroup") private var group = "when"
    @AppStorage("tasksShort") private var shortFirst = false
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

    init(lens: Planning.Lens = .all) {
        _lens = State(initialValue: lens)
    }

    static func kicker(_ l: Planning.Lens) -> String {
        switch l {
        case .all: return "Open tasks"
        case .deadlines: return "Deadlines, key ones first"
        case .waiting: return "Waiting on someone, the longest wait first"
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
    private var hideWs: [String] { Self.split(hideWsRaw) }
    private var hideTags: [String] { Self.split(hideTagsRaw) }
    private var hideLenses: [String] { Self.split(hideLensesRaw) }
    /// left out by what he hid: a hidden place hides the tasks that live there, a hidden tag every task carrying it
    private func shown(_ t: NexusTask) -> Bool { !hideWs.contains(wsKey(t)) && !t.tags.contains { hideTags.contains($0) } }
    /// a lens's count, of what it shows
    private func count(_ p: Planning, _ l: Planning.Lens) -> Int {
        hideWs.isEmpty && hideTags.isEmpty ? TaskLenses.count(p, l) : TaskLenses.rows(p, l).filter(shown).count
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
        let said: String = [t.text, store.workstreamName(t), t.tags.joined(separator: " "), store.task(t.parent)?.text ?? "", t.waitingOn ?? ""]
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
        let raw = TaskLenses.rows(p, lens)
        let pool = raw.filter(shown)
        let words = find.lowercased().split(separator: " ").map(String.init)
        // the line has every open task the filters keep, wherever the tab is (Someday is a place of its own, without one)
        let line: [NexusTask] = lens == .someday ? [] : (lens == .all ? pool : TaskLenses.rows(p, .all).filter(shown)).filter { keeps($0, words) }
        let on: TaskSpot? = line.isEmpty ? nil : spot?.onLine(today: p.today)
        let kept = pool.filter { t in keeps(t, words) && (on?.holds(TaskSpot.of(t, today: p.today)) ?? true) }
        let rows = shortFirst ? TaskLenses.shortestFirst(kept, estimate: { p.estimate($0) }) : kept
        let now = Listed(raw: raw, pool: pool, line: line, rows: rows, on: on, words: words)
        Group {
            if view == "table" { table(p, now) } else { page(p, now) }
        }
        // who answered a waiting task (WaitReplies): its card says "… replied"
        .task { await WaitReplies.shared.look() }
        .task(id: ShortcutCenter.shared.searchPending) {
            // Search tasks (a key, Settings › Shortcuts): into Find once the screen is up
            guard ShortcutCenter.shared.searchPending else { return }
            ShortcutCenter.shared.searchPending = false
            try? await Task.sleep(for: .milliseconds(250))
            findFocused = true
        }
        .refreshable { store.reload() }
        .sheet(isPresented: $tidy) { NavigationStack { TidyView(list: "tasks") } }
        .navigationTitle(lens == .someday ? "Someday" : "Tasks")
        .titleOnScroll(lens == .someday ? "Someday" : "Tasks")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// what the tab, the filters and Find leave now
    private struct Listed { let raw: [NexusTask], pool: [NexusTask], line: [NexusTask], rows: [NexusTask]; let on: TaskSpot?; let words: [String] }

    private func dayLine(_ p: Planning, _ l: Listed) -> some View {
        TaskDays(rows: l.line, lit: Set(l.pool.map(\.id)), today: p.today, spot: l.on) { pick($0, l.pool, l.words, p.today) }
    }
    private func empty(_ l: Listed) -> some View { nothing(l.on, l.pool, l.raw, elsewhere: l.pool.contains { keeps($0, l.words) }) }

    /// the cards or the list, under the line of days
    private func page(_ p: Planning, _ l: Listed) -> some View {
        let on = l.on, rows = l.rows
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header(p)
                if !l.line.isEmpty { dayLine(p, l).padding(.horizontal, Device.isPhone ? -16 : 0) }
                lensTabs(p)
                toolbar(l.pool, l.raw)
                used(on, l.pool, l.raw, rows.count)
                if lens == .all && subjects.isEmpty && on == nil { LookAlikesCard(planning: p) }
                if rows.isEmpty {
                    empty(l)
                } else {
                    ForEach(groups(rows, p, on), id: \.key) { g in
                        VStack(alignment: .leading, spacing: 10) {
                            if !g.name.isEmpty {
                                HStack(spacing: 7) {
                                    if let tone = g.tone {
                                        Circle().fill(tone).frame(width: 8, height: 8)
                                    } else {
                                        SubjectDot(color: store.color(workstream: g.workstream))
                                    }
                                    Text(g.name).font(.nx(.subheadline, .semibold)).foregroundStyle(g.tone == Theme.late ? Theme.late : Kit.ink)
                                        .accessibilityIdentifier(g.key.hasPrefix("when-") ? g.key : "")
                                    Text("\(g.rows.count)").font(.nx(.subheadline)).foregroundStyle(Kit.faint)
                                }
                                .padding(.top, 8)
                            }
                            items(g.rows, p)
                        }
                    }
                }
                Button { store.capture = .init(workstream: subjects.count == 1 && !subjects.contains("inbox") ? subjects.first : nil, parent: nil, plan: nil) } label: {
                    Label("Add a task", systemImage: "plus").font(.nx(.body)).foregroundStyle(Kit.muted)
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tasks-add")
            }
            .padding(.horizontal, Device.isPhone ? 16 : 32)
            .padding(.top, 8).padding(.bottom, 90)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
        .background(Kit.page)
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("tasks")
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
            SwiftUI.Section { tableHead(p, l, days: true).padding(.vertical, 18).bareRow() }
        } lead: {
            // (without the line of days: the rows need the height, and a day pressed on it is still among the chips)
            tableHead(p, l, days: false)
        } menu: { r in
            TaskMenu(task: r.task)
        } row: { r in
            TaskListRow(task: r.task, lens: lens, open: $open, adding: $adding)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tasks")
    }

    private func tableHead(_ p: Planning, _ l: Listed, days: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            header(p)
            if days && !l.line.isEmpty { dayLine(p, l) }
            lensTabs(p)
            toolbar(l.pool, l.raw)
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
        var spec = TableSpec(page: "tasks", one: "task", many: "tasks", columns: columns, views: views, open: { store.open($0.task) }, ownHead: true, keeping: keeping)
        spec.tick = { r in AnyView(TickRing(task: r.task, size: 18, testId: "table-tick-\(r.id)", said: r.task.text, reach: 10)) }
        return spec
    }

    /// one of his views pressed over the table: what it lists comes with it, and a view of the Cards or the List goes back to those
    private func pressed(_ id: String) {
        let url = store.folder.appendingPathComponent(TaskViewsFile.path)
        if let v = TaskViewsFile.list(try? FolderAccess.read(url)).first(where: { $0.id == id }) { apply(v) }
    }

    // MARK: the header

    /// what the tab holds; under the title on the iPhone, where it would stand alone below the back button
    @ViewBuilder
    private var lensWords: some View {
        if lens != .all && lens != .someday { Text(Self.kicker(lens)).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
    }

    private func header(_ p: Planning) -> some View {
        let all = count(p, .all), dl = count(p, .deadlines), sl = count(p, .slipped), wt = count(p, .waiting)
        let hiddenAll = TaskLenses.count(p, .all) - all
        return VStack(alignment: .leading, spacing: 4) {
            // (on All it would say "Open tasks" over "Tasks" over "20 open tasks")
            if !Device.isPhone { lensWords }
            HStack(alignment: .firstTextBaseline) {
                Text(lens == .someday ? "Someday" : "Tasks").font(.nx(size: Device.isPhone ? 30 : 36, .bold, display: true)).foregroundStyle(Kit.ink)
                Spacer()
                if !Device.isPhone {
                    Button { tidy = true } label: { Label("Tidy up", systemImage: "sparkles") }
                        .softButton().tint(Theme.accent).fixedSize()
                        .accessibilityIdentifier("tasks-tidy")
                }
                Button { store.capture = .init(workstream: subjects.count == 1 && !subjects.contains("inbox") ? subjects.first : nil, parent: nil, plan: nil) } label: {
                    Label("New task", systemImage: "plus")
                }
                .buttonStyle(.kitPrimary)
                .accessibilityIdentifier("new-task")
            }
            if lens == .someday {
                Text("Parked until you want them, and out of the other lists.")
                    .font(.nx(.body)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("tasks-sum")
            } else {
            (Text("\(all) open task\(all == 1 ? "" : "s")").fontWeight(.semibold).foregroundColor(Kit.ink)
                + Text(", \(dl) with a deadline, \(sl) slipped, \(wt) waiting on someone.")
                + Text(hideWs.isEmpty && hideTags.isEmpty ? "" : " \(hiddenAll) more in what you hid.").foregroundColor(Kit.faint))
                .font(.nx(.body)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("tasks-sum")
            }
            if Device.isPhone { lensWords }
        }
    }

    private func lensTabs(_ p: Planning) -> some View {
        let counts: [Planning.Lens: Int] = Dictionary(uniqueKeysWithValues: Planning.Lens.allCases.map { ($0, count(p, $0)) })
        // the tabs he hid are gone (the one he's on stays until he leaves it), and one with nothing in it waits in More; press and
        // hold a tab to hide it, More brings them back
        let usable = Planning.Lens.allCases.filter { $0 == lens || !hideLenses.contains($0.laptopId) }
        let tabs = usable.filter { $0 == lens || $0 == .all || (counts[$0] ?? 0) > 0 }
        return VStack(spacing: 0) {
            HStack(spacing: 14) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 22) {
                        ForEach(tabs) { l in
                            let on = l == lens
                            Button { withAnimation(Kit.snap) { lens = l } } label: {
                                HStack(spacing: 5) {
                                    Text(l.rawValue).foregroundStyle(on ? Kit.ink : Kit.muted)
                                    Text("\(counts[l] ?? 0)").foregroundStyle(Kit.faint)
                                }
                                .font(.nx(.body, on ? .medium : .regular))
                                .padding(.vertical, 8)
                                .overlay(alignment: .bottom) { if on { Rectangle().fill(Kit.ink).frame(height: 2) } }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                            .accessibilityIdentifier("lens-\(l.rawValue)")
                            .contextMenu {
                                if l != .all { Button { hide(lens: l) } label: { Label("Hide the \(l.rawValue) tab", systemImage: "eye.slash") }.accessibilityIdentifier("lens-hide") }
                            }
                        }
                    }
                }
                tabsMenu(empty: usable.filter { !tabs.contains($0) })
            }
            Rectangle().fill(Kit.line).frame(height: 1)
        }
    }

    /// More: the tabs with nothing in them, and which tabs show (each a toggle, All always)
    private func tabsMenu(empty: [Planning.Lens]) -> some View {
        Menu {
            if !empty.isEmpty {
                Section("Nothing in them now") {
                    ForEach(empty) { l in
                        Button("\(l.rawValue)  0") { withAnimation(Kit.snap) { lens = l } }.accessibilityIdentifier("lens-more-\(l.laptopId)")
                    }
                }
            }
            Section("Tabs shown") {
                ForEach(Planning.Lens.allCases) { l in
                    let on = !hideLenses.contains(l.laptopId)
                    Button {
                        if on { hide(lens: l) } else { withAnimation(Kit.snap) { hideLensesRaw = hideLenses.filter { $0 != l.laptopId }.joined(separator: "|") } }
                    } label: { if on { Label(l.rawValue, systemImage: "checkmark") } else { Text(l.rawValue) } }
                    .disabled(l == .all)
                    .accessibilityIdentifier("lens-shown-\(l.laptopId)")
                }
            }
            if !hideLenses.isEmpty { Button("Show every tab") { withAnimation(Kit.snap) { hideLensesRaw = "" } }.accessibilityIdentifier("lens-show-all") }
        } label: {
            HStack(spacing: 4) {
                if !hideLenses.isEmpty { Image(systemName: "eye.slash") }
                Text(hideLenses.isEmpty ? "More" : "\(hideLenses.count) hidden")
                Image(systemName: "chevron.down").font(.nx(size: 10, .semibold))
            }
            .font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(minHeight: 40).contentShape(Rectangle())
        }
        .fixedSize()
        .accessibilityLabel("More tabs, and which ones show")
        .accessibilityIdentifier("lens-tabs")
    }

    // MARK: the one row of controls

    private func seg(_ on: Bool, _ title: String, action: @escaping () -> Void) -> some View {
        Button { withAnimation(Kit.snap) { action() } } label: {
            Text(title).font(.nx(.subheadline, on ? .medium : .regular)).foregroundStyle(on ? Kit.ink : Kit.muted)
                .padding(.horizontal, 12).frame(height: 32)
                .background(on ? Kit.page : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .shadow(color: .black.opacity(on ? 0.06 : 0), radius: 2, y: 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var grouping: some View {
        HStack(spacing: 0) {
            seg(group == "when", "By day") { group = "when" }.accessibilityIdentifier("group-when")
            seg(group == "subject", "By subject") { group = "subject" }.accessibilityIdentifier("group-subject")
            seg(group == "none", "In order") { group = "none" }
        }
        .padding(3).background(Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous)).fixedSize()
    }

    private var looks: some View {
        HStack(spacing: 0) {
            seg(view == "cards", "Cards") { view = "cards" }
            seg(view == "list", "List") { view = "list" }.accessibilityIdentifier("view-list")
            seg(view == "table", "Table") { view = "table" }.accessibilityIdentifier("view-table")
        }
        .padding(3).background(Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous)).fixedSize()
    }

    private var findField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(Kit.faint)
            TextField("Find a task", text: $find).font(.nx(.subheadline)).focused($findFocused).autocorrectionDisabled()
                .accessibilityIdentifier("tasks-find")
        }
        .padding(.horizontal, 10).frame(height: 38)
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

    /// Find, Filter, Views, how the tasks are grouped and drawn: one row everywhere. The two switches go into one menu on the iPhone
    /// and in a narrow window.
    private func toolbar(_ pool: [NexusTask], _ raw: [NexusTask]) -> some View {
        Group {
            if Device.isPhone {
                HStack(spacing: 8) {
                    findField
                    filterButton(words: false)
                    lookMenu
                    if view != "table" { viewsMenu.labelStyle(.iconOnly) } // (the table's own strip has them)
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        findField.frame(minWidth: 150, idealWidth: 150, maxWidth: 280)
                        filterButton(words: true)
                        if view != "table" { viewsMenu }
                        Spacer(minLength: 4)
                        if view != "table" { grouping }
                        looks
                    }
                    HStack(spacing: 8) {
                        findField
                        filterButton(words: true)
                        lookMenu
                        if view != "table" { viewsMenu }
                    }
                }
            }
        }
        // (on the row, not on the button: ViewThatFits draws the button twice, and each would open its own)
        .popover(isPresented: $filtering, attachmentAnchor: .point(UnitPoint(x: Device.isPhone ? 0.5 : 0.35, y: 1)), arrowEdge: .top) { filterPanel(pool, raw) }
    }

    /// how many filters are in use
    private var usedCount: Int { subjects.count + tags.count + hideWs.count + hideTags.count + (shortFirst ? 1 : 0) }

    private func filterButton(words: Bool) -> some View {
        let n = usedCount
        return Button { filtering = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal.decrease").font(.system(size: 15, weight: .medium))
                if words { Text("Filter").font(.nx(.subheadline)) }
                if n > 0 { Text("\(n)").font(.nx(.footnote, .semibold)).monospacedDigit() }
            }
            .foregroundStyle(n > 0 ? Theme.accent : Kit.ink)
            .padding(.horizontal, words ? 12 : 8)
            .frame(minWidth: 44).frame(height: 38)
            .background(n > 0 ? Kit.accentWash : Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel(n > 0 ? "Filter, \(n) in use" : "Filter")
        .accessibilityIdentifier("tasks-filter")
    }

    /// How the list looks, on the iPhone and in a narrow window: cards or a list, grouped how, and (iPhone) Tidy up
    private var lookMenu: some View {
        Menu {
            if view != "table" {
                Picker("Group", selection: $group) {
                    Label("By day", systemImage: "calendar").tag("when")
                    Label("By subject", systemImage: "circle.grid.2x1").tag("subject")
                    Label("In order", systemImage: "arrow.down").tag("none")
                }
            }
            Picker("Show as", selection: $view) {
                Label("Cards", systemImage: "rectangle.grid.1x2").tag("cards")
                Label("List", systemImage: "list.bullet").tag("list")
                Label("Table", systemImage: "tablecells").tag("table")
            }
            if Device.isPhone {
                Divider()
                Button { tidy = true } label: { Label("Tidy up", systemImage: "sparkles") }.accessibilityIdentifier("tasks-tidy")
            }
        } label: {
            Image(systemName: view == "list" ? "list.bullet" : view == "table" ? "tablecells" : "rectangle.grid.1x2")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Kit.ink)
                .frame(width: 44, height: 38)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        }
        .accessibilityLabel("How the list looks")
        .accessibilityIdentifier("tasks-look")
    }

    // MARK: the filters

    /// The Filter panel: the places and the tags of this tab (a press keeps only its tasks, press and hold hides them), and the order.
    private func filterPanel(_ pool: [NexusTask], _ raw: [NexusTask]) -> some View {
        let c = chipCounts(pool)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Text("Filter").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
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
                    placeChips(c, raw)
                    tagChips(c, raw)
                    VStack(alignment: .leading, spacing: 8) {
                        panelTitle("Order")
                        chip(on: shortFirst, dot: nil, title: "Shortest first", count: nil) { shortFirst.toggle() }
                            .accessibilityIdentifier("tasks-short")
                    }
                    Text("Press and hold a place or a tag to hide it.").font(.nx(.footnote)).foregroundStyle(Kit.faint)
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 320, idealWidth: 400, maxWidth: .infinity, minHeight: 300, idealHeight: 460, maxHeight: .infinity)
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
                        HStack(spacing: 8) { usedChips(on, raw, left: left, of: pool.count, hidden: hidden) }.padding(.horizontal, 16)
                    }
                    .padding(.horizontal, -16)
                } else {
                    FlowRow(spacing: 8) { usedChips(on, raw, left: left, of: pool.count, hidden: hidden) }
                }
            }
            .padding(.vertical, -4)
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
        Button { hide() } label: { Label("Hide \(name)", systemImage: "eye.slash") }.accessibilityIdentifier("chip-hide")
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
        if group == "when" && Self.byDay.contains(lens) {
            // By day (Dec 20 2026, "organising"; the laptop's whenOf): late first, then today, tomorrow, the next 7 days, later and
            // no day, each in the list's order
            return TaskWhen.groups(rows, today: p.today).map { g in
                TaskGroup(key: "when-\(g.when.rawValue)", name: g.when.label, workstream: nil, rows: g.rows, tone: tone(g.when))
            }
        }
        guard group == "subject" else { return [TaskGroup(key: "all", name: "", workstream: nil, rows: rows)] }
        var out: [TaskGroup] = [], at: [String: Int] = [:]
        for t in rows {
            let k = wsKey(t)
            if let i = at[k] { out[i].rows.append(t) } else { at[k] = out.count; out.append(TaskGroup(key: k, name: store.workstreamName(t), workstream: t.workstream, rows: [t])) }
        }
        return out
    }

    /// By day's dot: Late in the late colour, Today in the accent, the rest quiet
    private func tone(_ w: TaskWhen) -> Color {
        switch w {
        case .late: return Theme.late
        case .today: return Theme.accent
        case .none: return Kit.line
        default: return Kit.faint
        }
    }

    @ViewBuilder
    private func items(_ rows: [NexusTask], _ p: Planning) -> some View {
        if view == "list" {
            VStack(spacing: 0) {
                ForEach(rows) { t in
                    TaskListRow(task: t, lens: lens, open: $open, adding: $adding)
                    Rectangle().fill(Kit.line).frame(height: 1)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("task-items")
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Device.isPhone ? 280 : 300), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                ForEach(rows) { t in TaskCard(task: t, lens: lens, open: $open, adding: $adding) }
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

    var body: some View {
        let shown = open.contains(task.id) || adding == task.id
        TaskRow(task: task, size: .card, doneLens: lens == .done,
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

    var body: some View {
        let shown = open.contains(task.id) || adding == task.id
        TaskRow(task: task, doneLens: lens == .done,
                below: shown ? AnyView(SubtaskList(task: task, adding: $adding).padding(.leading, 32)) : nil,
                onSteps: { toggle(open: $open, adding: $adding, task.id) }, stepsOpen: shown,
                testId: "task-row", stepsId: "row-subcount", menu: menu)
            .padding(.horizontal, 6).padding(.vertical, 7)
    }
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

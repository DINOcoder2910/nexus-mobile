import SwiftUI
import NexusCore

/// Tasks, as the new laptop app has it (switch-over step 4b, Nov 21 2026; nexus `desktop/src/screens/Tasks.tsx`): every task, one lens
/// at a time (All, Deadlines, Waiting on, No date, Slipped, Done, Someday), as cards or a list, narrowed by subject, tag and words.
/// A card opens the task; its circle ticks it; its subtasks open in place (the count, or the checklist button to add one). The lenses
/// are NexusCore TaskLenses, the same as the laptop's. The view, the grouping and the lens are remembered.
struct TasksView: View {
    @Environment(NexusStore.self) private var store
    @State private var lens: Planning.Lens
    @AppStorage("tasksView") private var view = "cards"
    @AppStorage("tasksGroup") private var group = "none"
    @AppStorage("tasksShort") private var shortFirst = false
    @State private var find = ""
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
        case .slipped: return "Past their deadline with no day planned"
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

    var body: some View {
        let p = store.planning
        let raw = TaskLenses.rows(p, lens)
        let pool = raw.filter(shown)
        let words = find.lowercased().split(separator: " ").map(String.init)
        let kept = pool.filter { t in
            (subjects.isEmpty || subjects.contains(wsKey(t)) || t.also.contains { subjects.contains($0) }) && (tags.isEmpty || t.tags.contains { tags.contains($0) })
                && words.allSatisfy { w in
                    [t.text, store.workstreamName(t), t.tags.joined(separator: " "), store.task(t.parent)?.text ?? "", t.waitingOn ?? ""]
                        .joined(separator: " ").lowercased().contains(w)
                }
        }
        let rows = shortFirst ? TaskLenses.shortestFirst(kept, estimate: { p.estimate($0) }) : kept
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header(p)
                lensTabs(p)
                toolbar(pool.count, rows.count, hidden: raw.count - pool.count)
                chips(pool, raw)
                if lens == .all && subjects.isEmpty { LookAlikesCard(planning: p) }
                if rows.isEmpty {
                    Text(!pool.isEmpty ? "Nothing matches. Clear the filters to see every task here." : raw.isEmpty ? Self.empty(lens) : "Only tasks you hid are here (\(raw.count)). Tap a struck-through chip to show them.")
                        .font(.nx(.callout)).foregroundStyle(Kit.faint).padding(.vertical, 24)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("tasks-empty")
                } else {
                    ForEach(groups(rows, p), id: \.key) { g in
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
        .accessibilityIdentifier("tasks")
    }

    // MARK: the header

    private func header(_ p: Planning) -> some View {
        let all = count(p, .all), dl = count(p, .deadlines), sl = count(p, .slipped), wt = count(p, .waiting)
        let hiddenAll = TaskLenses.count(p, .all) - all
        return VStack(alignment: .leading, spacing: 4) {
            // (on All it would say "Open tasks" over "Tasks" over "20 open tasks")
            if lens != .all && lens != .someday { Text(Self.kicker(lens)).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
            HStack(alignment: .firstTextBaseline) {
                Text(lens == .someday ? "Someday" : "Tasks").font(.nx(size: Device.isPhone ? 30 : 36, .bold, display: true)).foregroundStyle(Kit.ink)
                Spacer()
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
        }
    }

    private func lensTabs(_ p: Planning) -> some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    // the tabs he hid are gone (the one he's on stays until he leaves it); press and hold a tab to hide it, the
                    // tabs button at the end brings them back
                    ForEach(Planning.Lens.allCases.filter { $0 == lens || !hideLenses.contains($0.laptopId) }) { l in
                        let on = l == lens
                        Button { withAnimation(Kit.snap) { lens = l } } label: {
                            HStack(spacing: 5) {
                                Text(l.rawValue).foregroundStyle(on ? Kit.ink : Kit.muted)
                                Text("\(count(p, l))").foregroundStyle(Kit.faint)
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
                    tabsMenu
                }
            }
            Rectangle().fill(Kit.line).frame(height: 1)
        }
    }

    /// which lens tabs show: each a toggle, All always
    private var tabsMenu: some View {
        Menu {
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
                Image(systemName: hideLenses.isEmpty ? "slider.horizontal.3" : "eye.slash")
                if !hideLenses.isEmpty { Text("\(hideLenses.count) hidden") }
            }
            .font(.nx(.footnote)).foregroundStyle(hideLenses.isEmpty ? Kit.faint : Kit.muted).padding(.vertical, 8)
        }
        .accessibilityLabel("Choose which tabs show")
        .accessibilityIdentifier("lens-tabs")
    }

    private func toolbar(_ total: Int, _ shown: Int, hidden: Int) -> some View {
        let seg = { (on: Bool, title: String, action: @escaping () -> Void) in
            Button(action: { withAnimation(Kit.snap) { action() } }) {
                Text(title).font(.nx(.subheadline, on ? .medium : .regular)).foregroundStyle(on ? Kit.ink : Kit.muted)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(on ? Kit.page : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .shadow(color: .black.opacity(on ? 0.06 : 0), radius: 2, y: 1)
            }
            .buttonStyle(.plain)
        }
        let looks = HStack(spacing: 0) {
            seg(view == "cards", "Cards") { view = "cards" }
            seg(view == "list", "List") { view = "list" }.accessibilityIdentifier("view-list")
        }
        .padding(3).background(Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        let grouping = HStack(spacing: 0) {
            seg(group == "none", "In order") { group = "none" }
            seg(group == "subject", "By subject") { group = "subject" }.accessibilityIdentifier("group-subject")
            seg(group == "when", "By day") { group = "when" }.accessibilityIdentifier("group-when")
        }
        .padding(3).background(Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        let short = HStack(spacing: 0) {
            seg(shortFirst, "Shortest first") { shortFirst = !shortFirst }.accessibilityIdentifier("tasks-short")
        }
        .padding(3).background(Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        // on one line where they fit; on the iPhone the grouping (three now, with By day) gets a line of its own
        let segs = ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { looks; grouping; short }
            VStack(alignment: .leading, spacing: 8) { grouping; HStack(spacing: 10) { looks; short } }
        }
        let findField = HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(Kit.faint)
            TextField("Find…", text: $find).font(.nx(.subheadline)).focused($findFocused).autocorrectionDisabled()
                .accessibilityIdentifier("tasks-find")
        }
        .padding(.horizontal, 10).frame(height: 34)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        let count = Text((shown == total ? "\(total) task\(total == 1 ? "" : "s")" : "\(shown) of \(total)") + (hidden > 0 ? " · \(hidden) hidden" : ""))
            .font(.nx(.footnote)).foregroundStyle(Kit.faint).fixedSize()
        // Tidy up sits with Find, not in the switches: there it made the row too wide for a portrait iPad, the switches spilled
        // past the left edge and a tap on List missed (train 12 run 3, TasksLookTests)
        let tidyButton = Button { tidy = true } label: { Label("Tidy up", systemImage: "sparkles").font(.nx(.subheadline)) }
            .softButton().tint(Theme.accent).fixedSize()
            .accessibilityIdentifier("tasks-tidy")
        // Views: this lens, these filters and this look under a name, shared with the laptop (TaskViewsMenu, views/tasks.json)
        let viewsMenu = TaskViewsMenu(current: { name in
            TaskView(name: name, lens: lens, view: view, group: group, ws: subjects.sorted(), tags: tags.sorted(), short: shortFirst, hideWs: hideWs, hideTags: hideTags)
        }, apply: { v in
            withAnimation(Kit.snap) {
                lens = v.lens
                view = v.view
                group = v.group
                subjects = Set(v.ws)
                tags = Set(v.tags)
                shortFirst = v.short
                hideWsRaw = v.hideWs.joined(separator: "|")
                hideTagsRaw = v.hideTags.joined(separator: "|")
                hideLensesRaw = hideLenses.filter { $0 != v.lens.laptopId }.joined(separator: "|")
            }
        })
        return Group {
            if Device.isPhone {
                // one line on the iPhone (Dec 22 2026): Find, how the list looks, saved views. The switches took three rows and the chips
                // five more, so no task was on the first screen
                HStack(spacing: 8) {
                    findField
                    lookMenu
                    viewsMenu.labelStyle(.iconOnly)
                    if shown != total || hidden > 0 { count }
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { segs; Spacer(minLength: 8); viewsMenu; tidyButton; findField.frame(width: 240); count }
                    VStack(alignment: .leading, spacing: 10) { segs; HStack(spacing: 10) { findField; viewsMenu; tidyButton; count } }
                }
            }
        }
    }

    /// How the list looks, on the iPhone: cards or a list, grouped how, the shortest first, and Tidy up (switches on the iPad)
    private var lookMenu: some View {
        Menu {
            Picker("Show as", selection: $view) {
                Label("Cards", systemImage: "rectangle.grid.1x2").tag("cards")
                Label("List", systemImage: "list.bullet").tag("list")
            }
            Picker("Group", selection: $group) {
                Label("In order", systemImage: "arrow.down").tag("none")
                Label("By subject", systemImage: "circle.grid.2x1").tag("subject")
                Label("By day", systemImage: "calendar").tag("when")
            }
            Toggle(isOn: $shortFirst) { Label("Shortest first", systemImage: "hourglass") }
            Divider()
            Button { tidy = true } label: { Label("Tidy up", systemImage: "sparkles") }.accessibilityIdentifier("tasks-tidy")
        } label: {
            let changed = group != "none" || shortFirst
            Image(systemName: "line.3.horizontal.decrease")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(changed ? Theme.accent : Kit.ink)
                .frame(width: 38, height: 34)
                .background(changed ? Kit.accentWash : Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        }
        .accessibilityLabel("How the list looks")
        .accessibilityIdentifier("tasks-look")
    }

    // MARK: the subject and tag chips

    /// The subjects in the lens (in the order they come, with any picked one that has none now), and the tags with their counts.
    private func chipCounts(_ pool: [NexusTask]) -> (order: [String], counts: [String: Int], tags: [String: Int]) {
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

    /// The subjects then the tags, to narrow the list by: on the iPad they wrap, on the iPhone they are one line that slides.
    @ViewBuilder
    private func chips(_ pool: [NexusTask], _ raw: [NexusTask]) -> some View {
        let c = chipCounts(pool)
        let hasSubjects = c.order.count > 1 || !subjects.isEmpty || !hideWs.isEmpty
        if hasSubjects || !c.tags.isEmpty || !hideTags.isEmpty {
            Group {
                if Device.isPhone {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) { chipRow(c, raw, subjects: hasSubjects) }.padding(.horizontal, 16)
                    }
                    .accessibilityElement(children: .contain)
                    .padding(.horizontal, -16)
                } else {
                    FlowRow(spacing: 8) { chipRow(c, raw, subjects: hasSubjects) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("subject-chips")
        }
    }

    @ViewBuilder
    private func chipRow(_ c: (order: [String], counts: [String: Int], tags: [String: Int]), _ raw: [NexusTask], subjects hasSubjects: Bool) -> some View {
        let wsName = { (k: String) -> String in k == "inbox" ? "Inbox" : store.workstream(k)?.name ?? k }
        // Hide…: a place to leave out (also: press and hold a chip); first on the iPhone's line, where the end is off screen
        let hideMenu = Menu {
            ForEach(c.order, id: \.self) { k in Button(wsName(k)) { hide(ws: k) }.accessibilityIdentifier("hide-ws-\(k)") }
        } label: {
            Group {
                if Device.isPhone { Image(systemName: "eye.slash").accessibilityLabel("Hide…") } else { Label("Hide…", systemImage: "eye.slash") }
            }
            .font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(height: 28).padding(.trailing, 2)
        }
        .accessibilityIdentifier("hide-ws")
        if hasSubjects {
            if Device.isPhone && c.order.count > 1 { hideMenu }
            ForEach(c.order, id: \.self) { k in
                let on = subjects.contains(k)
                chip(on: on, dot: store.color(workstream: k == "inbox" ? nil : k), title: wsName(k), count: c.counts[k] ?? 0) {
                    if on { subjects.remove(k) } else { subjects.insert(k) }
                }
                .contextMenu { chipMenu(only: { subjects = [k] }, hide: { hide(ws: k) }, name: wsName(k)) }
            }
            ForEach(hideWs, id: \.self) { k in
                hiddenChip(dot: store.color(workstream: k == "inbox" ? nil : k), title: wsName(k), count: raw.filter { wsKey($0) == k }.count) {
                    hideWsRaw = hideWs.filter { $0 != k }.joined(separator: "|")
                }
                .accessibilityIdentifier("chip-hidden-ws-\(k)")
            }
        }
        ForEach(c.tags.keys.sorted(), id: \.self) { t in
            let on = tags.contains(t)
            chip(on: on, dot: nil, title: "#" + t, count: c.tags[t] ?? 0) { if on { tags.remove(t) } else { tags.insert(t) } }
                .contextMenu { chipMenu(only: { tags = [t] }, hide: { hide(tag: t) }, name: "#" + t) }
        }
        ForEach(hideTags, id: \.self) { t in
            hiddenChip(dot: nil, title: "#" + t, count: raw.filter { $0.tags.contains(t) }.count) {
                hideTagsRaw = hideTags.filter { $0 != t }.joined(separator: "|")
            }
            .accessibilityIdentifier("chip-hidden-tag-\(t)")
        }
        if !subjects.isEmpty || !tags.isEmpty { quiet("Clear") { subjects = []; tags = [] }.accessibilityIdentifier("chips-clear") }
        if hideWs.count + hideTags.count > 1 { quiet("Show all") { hideWsRaw = ""; hideTagsRaw = "" }.accessibilityIdentifier("chips-show-all") }
        if hasSubjects && !Device.isPhone && c.order.count > 1 { hideMenu }
    }

    /// a word to press at the end of the chips
    private func quiet(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(title) { withAnimation(Kit.snap) { action() } }
            .font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted).buttonStyle(.plain).frame(height: 28)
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
            .padding(.horizontal, 10).frame(height: 28)
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Kit.line))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), hidden. Show it")
    }

    private func chip(on: Bool, dot: Color?, title: String, count: Int, action: @escaping () -> Void) -> some View {
        Button { withAnimation(Kit.snap) { action() } } label: {
            HStack(spacing: 6) {
                if let dot { SubjectDot(color: dot, size: 6) }
                Text(title).foregroundStyle(Kit.ink)
                Text("\(count)").foregroundStyle(Kit.faint)
            }
            .font(.nx(.footnote))
            .padding(.horizontal, 10).frame(height: 28)
            .background(on ? (dot ?? Theme.accent).opacity(0.16) : Kit.rests, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(on ? (dot ?? Theme.accent).opacity(0.6) : .clear))
        }
        .buttonStyle(.plain)
    }

    // MARK: the cards and the list

    private struct TaskGroup { var key: String; var name: String; var workstream: String?; var rows: [NexusTask]; var tone: Color? = nil }

    private func groups(_ rows: [NexusTask], _ p: Planning) -> [TaskGroup] {
        if group == "when" {
            // By day (Dec 20 2026, "organising"; the laptop's whenOf): late first, then today, tomorrow, the next 7 days, later and
            // no day, each in the list's order
            let slipped = Set(TodayPlan.slipped(p).map(\.task.id))
            return TaskWhen.groups(rows, today: p.today, slipped: slipped).map { g in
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
private struct TaskListRow: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask
    let lens: Planning.Lens
    @Binding var open: Set<String>
    @Binding var adding: String?

    var body: some View {
        let shown = open.contains(task.id) || adding == task.id
        TaskRow(task: task, doneLens: lens == .done,
                below: shown ? AnyView(SubtaskList(task: task, adding: $adding).padding(.leading, 32)) : nil,
                onSteps: { toggle(open: $open, adding: $adding, task.id) }, stepsOpen: shown,
                testId: "task-row", stepsId: "row-subcount")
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

import SwiftUI
import EventKit
import NexusCore

/// The Inbox (the laptop's desktop/src/screens/inbox, redrawn Dec 28 2026): what came in and waits on him to decide, one list by kind
/// (tasks to place, dates to confirm, recordings to review, new files), with the picked thing at the side, so he sorts one after the
/// other: choose, File it, the next one opens. Beside the list the first is picked by itself; closed, the side says where everything is
/// heading. On the iPhone, and over the list of a narrower iPad, the side comes when he presses a row, and goes on to the next too.
/// The rules (the quiet line, what comes next, what the main button does) are NexusCore InboxQueue.
struct InboxView: View {
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(CalendarStore.self) private var calendar
    @Environment(\.pushPage) private var push
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.space) private var space

    @State private var radar = RadarModel.shared
    @State private var drops = ToSortDrops.shared
    @State private var guesses = InboxGuesses.shared
    @State private var dropDesk = DropDesk()
    @State private var memo = InboxMemo()
    @State private var recordings: [InboxRecording] = []

    @State private var tab: InboxItem.Kind?
    @State private var oldest = false
    @State private var several: [String]?
    /// the iPhone's parts, kept as he left them
    private let folds = PhoneFolds("inbox")
    @State private var showLater = false
    @State private var showSomeday = false
    @State private var showDone = false
    @State private var allDone = false

    @State private var picked: String?
    /// he picked it himself (beside the list the first one is picked by itself)
    @State private var pressed = false
    /// he closed the side: it stays with where they are heading until he picks again
    @State private var closed = false
    /// everything has been gone through
    @State private var ended = false
    @State private var skipped: [String] = []
    /// planned for today it stays in the list (its day is here), so the side moves on by itself
    @State private var handled: [String] = []
    /// the one just dealt with: Undo brings it back to the side
    @State private var last: (key: String, at: Date)?
    /// Pick a place was pressed: whose search opens
    @State private var find = (key: "", n: 0)
    @State private var goTo: String?

    @State private var panes = PanesState()
    @State private var width: CGFloat = 0
    @State private var listWidth: CGFloat = 0

    private var today: String { store.today }
    private var slim: Bool { Device.isPhone || across == .compact }
    private var phone: Bool { Device.isPhonePage(across) }
    /// the side stands beside the list
    private var wide: Bool { !slim && width >= PanesPlan.wide }
    private var narrow: Bool { Device.isPhone || listWidth < 700 }
    private var readOnly: Bool { store.snapshot.readOnlyReason != nil }
    private var lineFrom: CGFloat { space.colPad + FramedLine.mark + FramedLine.gap }

    // MARK: the queue

    private struct Queue {
        var rows: [InboxTask], later: [InboxTask]
        /// everything, and what the open tab shows
        var all: [InboxItem], items: [InboxItem]
        var tabs: [(kind: InboxItem.Kind, n: Int)]
        var kind: InboxItem.Kind?
        var keys: [String] { items.map(\.id) }
        func shows(_ k: InboxItem.Kind) -> Bool { kind == nil || kind == k }
    }

    private var queue: Queue {
        let read = memo.read(store)
        // (the ones with no date it was added last)
        let rows = !oldest ? read.now : read.now.enumerated().sorted { (-($0.element.row.age ?? -1), $0.offset) < (-($1.element.row.age ?? -1), $1.offset) }.map(\.element)
        var all: [InboxItem] = rows.map { .task($0) }
        all += radar.items.map { .date($0) }
        all += recordings.map { .recording($0) }
        all += drops.rows.map { .file($0) }
        let tabs = InboxItem.Kind.allCases.compactMap { k -> (kind: InboxItem.Kind, n: Int)? in
            let n = all.filter { $0.kind == k }.count
            return n > 0 ? (kind: k, n: n) : nil
        }
        // (its last thing sorted, a tab goes: the list is everything again)
        let kind = tab.flatMap { t in tabs.contains { $0.kind == t } ? t : nil }
        return Queue(rows: rows, later: read.later, all: all, items: kind == nil ? all : all.filter { $0.kind == kind }, tabs: tabs, kind: kind)
    }

    private var passed: Set<String> { Set(skipped + handled) }

    var body: some View {
        let q = queue
        panesOf(q)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
            .navigationTitle("Inbox")
            .navigationBarTitleDisplayMode(.inline)
            .phoneName(q.all.isEmpty ? "Inbox" : "Inbox \(q.all.count)", taken: 112)
            .toolbar { bar(q) }
            .task(id: store.snapshot.loadedAt) { await load() }
            .onChange(of: RecordingService.shared.version) { _, _ in readRecordings() }
            .onChange(of: q.keys) { was, now in moved(from: was, to: now, q) }
            .onChange(of: store.snapshot.loadedAt) { _, _ in unplanned() }
            .onChange(of: wide, initial: true) { _, now in
                // (picked by itself, it doesn't come over the list or push a page as the window narrows)
                if !now && !pressed { picked = nil }
                pickFirst(q)
            }
    }

    private var pickedAlone: Binding<String?> {
        Binding(get: { several == nil ? picked : nil }, set: { if let k = $0 { pick(k) } else { close() } })
    }

    private func panesOf(_ q: Queue) -> some View {
        Panes(picked: pickedAlone, state: $panes) {
            scrolled(q)
        } side: { key in
            // (on the iPhone the list is under this page, and what it watches doesn't run there: Undo left the next one open)
            side(key, q)
                .onChange(of: slim ? q.keys : []) { was, now in moved(from: was, to: now, q) }
                .onChange(of: slim ? store.snapshot.loadedAt : nil) { _, _ in unplanned() }
        } rest: {
            InboxAside(rows: q.rows, sorted: guesses.sorted, through: ended && !q.all.isEmpty ? through(q) : nil) { key in
                panes.showRest = false
                pick(key)
            }
        }
    }

    private func scrolled(_ q: Queue) -> some View {
        ScrollViewReader { proxy in
            list(q)
                .task(id: goTo) {
                    guard let key = goTo else { return }
                    try? await Task.sleep(for: .milliseconds(150))
                    guard !Task.isCancelled else { return }
                    withAnimation(Kit.snap) { proxy.scrollTo(key) }
                    goTo = nil
                }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { listWidth = $0 }
    }

    private func load() async {
        drops.reload(store)
        readRecordings()
        await radar.load(store)
        await guesses.load(store)
    }

    private func readRecordings() {
        let found = InboxRecording.waiting(store.folder)
        if found != recordings { recordings = found }
    }

    // MARK: what is picked, and what comes next

    private func pick(_ key: String) {
        // (the task's own panel stands where the side is)
        if store.openTaskId != nil { store.openTaskId = nil }
        find.key = ""
        picked = key; pressed = true; closed = false; ended = false
    }

    private func close() { picked = nil; pressed = false; closed = true }

    /// beside the list the first one that waits is picked by itself
    private func pickFirst(_ q: Queue) {
        guard wide, picked == nil, !closed, !ended, several == nil else { return }
        picked = InboxQueue.next(q.keys, from: 0, passed: passed)
        pressed = false
    }

    /// `key` is dealt with: the next one opens when it was the one at the side
    private func past(_ key: String, _ q: Queue, passing: String? = nil) {
        guard picked == key else { return }
        let n = InboxQueue.after(key, in: q.keys, passed: passing.map { passed.union([$0]) } ?? passed)
        find.key = ""
        picked = n
        if let n { goTo = n } else { ended = true; pressed = false }
    }

    /// `run` changes `key`, which leaves the list or is seen to; the side goes on, and Undo comes back to it
    private func act(_ key: String, _ q: Queue, _ run: () -> Void) {
        if picked == key { last = (key, Date()) }
        past(key, q)
        run()
    }

    private func skip(_ key: String, _ q: Queue) {
        skipped = skipped.filter { $0 != key } + [key]
        past(key, q, passing: key)
    }

    private func comeBack(_ key: String) {
        last = nil
        skipped.removeAll { $0 == key }
        // (he closed the side since, or is back at the iPhone's list: it only stands in the list again)
        guard picked != nil || (wide && !closed) else { return }
        find.key = ""
        ended = false; picked = key; goTo = key
    }

    private func moved(from was: [String], to now: [String], _ q: Queue) {
        if let l = last, now.contains(l.key), !was.contains(l.key), Date().timeIntervalSince(l.at) < 120 { comeBack(l.key) }
        else if let p = picked, !now.contains(p), !q.later.contains(where: { $0.id == p }) {
            // ticked in its row, filed on another device: what stands in its place now
            last = (p, Date())
            picked = InboxQueue.next(now, from: was.firstIndex(of: p) ?? 0, passed: passed)
            if picked == nil { ended = true; pressed = false }
        }
        pickFirst(q)
    }

    /// taken off today again (Undo), it waits once more
    private func unplanned() {
        let off = handled.filter { key in store.task(key).map { !$0.plannedDays.contains(today) } ?? false }
        guard !off.isEmpty else { return }
        handled.removeAll { off.contains($0) }
        if let l = last, off.contains(l.key) { comeBack(l.key) }
    }

    private func through(_ q: Queue) -> InboxThrough {
        let left = q.items.map(\.id).filter { skipped.contains($0) }
        return InboxThrough(skipped: left.count) {
            skipped = []
            panes.showRest = false
            if let first = left.first { pick(first) }
        }
    }

    // MARK: the bar

    private func show(_ k: InboxItem.Kind?, _ q: Queue) {
        tab = k
        picked = nil; pressed = false; closed = false; ended = false
        // (the tab's own first one, once the list has changed: `moved`)
    }

    private func name(_ k: InboxItem.Kind?, _ q: Queue) -> String {
        "\(k?.name ?? "All")  \(k.map { kind in q.tabs.first { $0.kind == kind }?.n ?? 0 } ?? q.all.count)"
    }

    private func tabPicker(_ q: Queue) -> some View {
        Picker("Show", selection: Binding(get: { q.kind }, set: { show($0, q) })) {
            Text(name(nil, q)).tag(InboxItem.Kind?.none)
            ForEach(q.tabs, id: \.kind) { t in Text(name(t.kind, q)).tag(InboxItem.Kind?.some(t.kind)) }
        }
    }

    @ToolbarContentBuilder private func bar(_ q: Queue) -> some ToolbarContent {
        if q.tabs.count > 1 {
            ToolbarItem(placement: .principal) {
                if !slim && width >= 860 {
                    HStack(spacing: 14) {
                        if width >= 1000 { Text("Inbox").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink) }
                        tabPicker(q).pickerStyle(.segmented).frame(width: min(width * 0.52, CGFloat(q.tabs.count + 1) * 116))
                            .accessibilityIdentifier("inbox-tabs")
                    }
                } else {
                    Menu { tabPicker(q) } label: {
                        HStack(spacing: 5) {
                            Text(q.kind?.name ?? "Inbox").font(.nx(.headline, .semibold))
                            Image(systemName: "chevron.down").font(.nx(.caption2, .semibold))
                        }
                        .foregroundStyle(Kit.ink)
                    }
                    .accessibilityLabel("Show: \(q.kind?.name ?? "Everything")")
                    .accessibilityIdentifier("inbox-tabs")
                }
            }
        }
        if !q.rows.isEmpty {
            ToolbarItem(placement: .topBarTrailing) {
                if width >= 1000 { FileInboxButton().labelStyle(.titleAndIcon).tint(Theme.claude) } else { FileInboxButton().tint(Theme.claude) }
            }
        }
        ToolbarItem(placement: .topBarTrailing) { more(q) }
    }

    private func more(_ q: Queue) -> some View {
        let guessed = q.rows.filter { $0.guess != nil && store.canEdit($0.task) }
        let old = q.rows.filter { ($0.row.age ?? 0) >= 14 && store.canEdit($0.task) }
        return Menu {
            if q.rows.count > 1 {
                Toggle(isOn: $oldest) { Label("Oldest first", systemImage: "clock.arrow.circlepath") }.accessibilityIdentifier("inbox-oldest")
                Button { several == nil ? pickSeveral() : stopPicking() } label: { Label(several == nil ? "Pick several" : "Stop picking", systemImage: "checkmark.circle") }
                    .disabled(readOnly).accessibilityIdentifier("inbox-pick-mode")
            }
            if guessed.count > 1 {
                Button { InboxDo.fileAll(guessed, store) } label: { Label("File \(guessed.count) where they point", systemImage: "tray.and.arrow.up") }
                    .accessibilityIdentifier("inbox-file-all")
            }
            if !old.isEmpty {
                Button { InboxDo.someday(old, store) } label: { Label("Someday the \(old.count) older than 2 weeks", systemImage: "moon.zzz") }
                    .accessibilityIdentifier("inbox-park-old")
            }
            ForEach(guesses.senders, id: \.name) { x in
                Button { guesses.stop(x, store) } label: { Label("Remove \(x.n) from \(x.name)'s emails and stop them", systemImage: "nosign") }
                    .accessibilityIdentifier("tosort-sender-stop-\(x.name)")
            }
            Divider()
            if panes.restHidden && !q.rows.isEmpty {
                Button { panes.showRest = true } label: { Label("Where they are heading", systemImage: "arrow.triangle.branch") }.accessibilityIdentifier("inbox-where")
            }
            if !drops.rows.isEmpty {
                Button { drops.leave() } label: { Label("Leave the new \(drops.rows.count == 1 ? "file" : "files") in Drop", systemImage: "checkmark.circle") }
                    .accessibilityIdentifier("inbox-leave-drop")
            }
            Button { go(.drop) } label: { Label("Open Drop", systemImage: "tray.and.arrow.down") }.accessibilityIdentifier("inbox-open-drop")
            Button { ClaudeChatSession.open(looking: "the Inbox (inbox.yaml)") } label: { Label("Ask Claude about this", systemImage: "sparkles") }
                .accessibilityIdentifier("inbox-ask")
        } label: { Image(systemName: "ellipsis") }
            .accessibilityLabel("More")
            .accessibilityIdentifier("inbox-more")
    }

    private func go(_ s: Screen) { if let push { push(s) } else { PagePushes.ask(s) } }
    private func pickSeveral() { close(); tab = tab == .tasks ? .tasks : nil; several = [] }
    private func stopPicking() { several = nil; closed = false; pickFirst(queue) }

    // MARK: the list

    private func list(_ q: Queue) -> some View {
        // (SwiftUI's own List: the app's keeps rows at a reading width and draws groups as cards)
        SwiftUI.List {
            if q.all.isEmpty { empty(q).framedRow(line: false) }
            if ended && !wide && !q.all.isEmpty {
                through(q).padding(.horizontal, space.colPad).padding(.vertical, 12).framedRow(line: false)
            }
            if q.shows(.tasks) { tasks(q) }
            if q.shows(.dates) && !radar.items.isEmpty { dates(q) }
            if q.shows(.recs) && !recordings.isEmpty { recs(q) }
            if q.shows(.files) && !drops.rows.isEmpty { files(q) }
            if q.shows(.tasks) && several == nil { put }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
        .environment(\.defaultMinListHeaderHeight, 1)
        .background(Kit.page)
        .refreshable { store.reload() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let several { InboxPickBar(taken: q.rows.filter { several.contains($0.id) }, clear: stopPicking) }
        }
        .accessibilityIdentifier("inbox-list")
    }

    private func empty(_ q: Queue) -> some View {
        EmptyNote(title: q.later.isEmpty ? "Nothing to sort." : "Nothing to sort now.",
                  detail: (guesses.sorted > 0 ? "\(guesses.sorted) sorted today. " : "") + "What Nexus can place goes straight there; the rest waits here for you.", icon: "tray")
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("inbox-empty")
    }

    private func tasks(_ q: Queue) -> some View {
        InboxPart(phone: phone) {
            if phone && !q.rows.isEmpty { part("Tasks to place", "tasks", q.rows.count) }
            // (picking several needs them in sight)
            ForEach(several != nil || open("tasks") ? q.rows : []) { t in
                if let several {
                    InboxPickLine(t: t, today: today, taken: several.contains(t.id)) {
                        self.several = several.contains(t.id) ? several.filter { $0 != t.id } : several + [t.id]
                    }
                    .framedRow(from: lineFrom)
                } else { taskLine(t, q) }
            }
            if several == nil {
                Button { store.capture = .init(workstream: nil, parent: nil, plan: nil) } label: {
                    HStack(spacing: FramedLine.gap) {
                        Image(systemName: "plus").font(.nx(.subheadline)).frame(width: FramedLine.mark)
                        Text("Add a task").font(.nx(.subheadline))
                    }
                    .foregroundStyle(Kit.muted)
                    .frame(maxWidth: .infinity, minHeight: space.row, alignment: .leading)
                    .padding(.horizontal, space.colPad)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(readOnly)
                .accessibilityIdentifier("inbox-add")
                .framedRow(line: false)
                if !q.later.isEmpty {
                    fold("Set for later", "\(q.later.count) set for later", q.later.count, "inbox-later-fold", $showLater)
                    if phone ? away("inbox-later-fold").wrappedValue : showLater { ForEach(q.later) { taskLine($0, q) } }
                }
            }
        } header: { if !q.rows.isEmpty { InboxHeading(title: "Tasks to place", count: q.rows.count) } }
        .listSectionSeparator(.hidden)
    }

    private func taskLine(_ t: InboxTask, _ q: Queue) -> some View {
        InboxTaskLine(t: t, today: today, narrow: narrow, said: skipped.contains(t.id) ? "Skipped for now" : handled.contains(t.id) ? "On today" : nil,
                      more: AnyView(held(t, q)), pick: { pick(t.id) },
                      file: { if let w = t.guess { act(t.id, q) { InboxDo.file([t], in: w, store) } } },
                      place: { pick(t.id); find = (t.id, find.n + 1) })
            .taskSwipes(t.task, store: store)
            .framedRow(from: lineFrom, picked: !slim && picked == t.id)
            .id(t.id)
    }

    /// what a held row offers beside the task's own menu (which files, ticks, plans, parks and deletes it)
    @ViewBuilder private func held(_ t: InboxTask, _ q: Queue) -> some View {
        if store.canEdit(t.task) {
            InboxLaterItems(today: today) { day in act(t.id, q) { InboxDo.later([t], day, store) } }
            if let stop = stop(t, q) { Button(action: stop) { Label("Stop tasks from \(t.row.sender ?? "them")", systemImage: "nosign") } }
        }
    }

    private func dates(_ q: Queue) -> some View {
        InboxPart(phone: phone) {
            if phone { part("Dates to confirm", "dates", radar.items.count) }
            ForEach(open("dates") ? radar.items : []) { i in
                let key = InboxItem.date(i).id
                InboxThingLine(icon: "calendar", name: i.title, quiet: [InboxQueue.dateWhen(i.due, time: i.time, today: today), InboxQueue.dateFrom(i.label)].filter { !$0.isEmpty }.joined(separator: ", "),
                               narrow: narrow, picked: picked == key, testId: "tosort-confirm-\(i.id)", pick: { pick(key) }) {
                    Button { act(key, q) { radar.settle(i, add: true, store) } } label: { Text("Add").inboxTap(space) }
                        .softButton()
                        .accessibilityLabel("Add “\(i.title)”")
                        .accessibilityIdentifier("tosort-confirm-add-\(i.id)")
                }
                .framedRow(from: lineFrom, picked: !slim && picked == key)
                .id(key)
            }
        } header: { InboxHeading(title: "Dates to confirm", count: radar.items.count) }
        .listSectionSeparator(.hidden)
    }

    private func recs(_ q: Queue) -> some View {
        InboxPart(phone: phone) {
            if phone { part("Recordings to review", "recs", recordings.count) }
            ForEach(open("recs") ? recordings : []) { r in
                let key = InboxItem.recording(r).id
                InboxThingLine(icon: r.kind.icon, name: r.title, quiet: r.quiet, place: store.workstream(r.subject), narrow: narrow, picked: picked == key,
                               testId: "inbox-rec-\(r.title)", pick: { pick(key) }) {
                    Button { review(r) } label: { Text("Review").inboxTap(space) }
                        .softButton()
                        .accessibilityLabel("Review “\(r.title)”")
                        .accessibilityIdentifier("inbox-rec-open")
                }
                .framedRow(from: lineFrom, picked: !slim && picked == key)
                .id(key)
            }
        } header: { InboxHeading(title: "Recordings to review", count: recordings.count) }
        .listSectionSeparator(.hidden)
    }

    private func files(_ q: Queue) -> some View {
        InboxPart(phone: phone) {
            if phone { part("New files", "files", drops.rows.count) }
            ForEach(open("files") ? drops.rows : []) { f in
                let key = InboxItem.file(f).id
                InboxThingLine(icon: f.entry.symbol, name: f.entry.display, quiet: "\(f.who), \(DropRowView.ago(f.at))", narrow: narrow, picked: picked == key,
                               testId: "tosort-drop-\(f.name)", pick: { pick(key) }) {
                    Menu { DropPlaces(row: f, acts: dropActs) } label: { Text("File").inboxTap(space) }
                        .softButton()
                        .disabled(readOnly)
                        .accessibilityLabel("Keep “\(f.entry.display)” in a folder")
                        .accessibilityIdentifier("tosort-drop-file")
                }
                .framedRow(from: lineFrom, picked: !slim && picked == key)
                .id(key)
            }
        } header: { InboxHeading(title: "New files", count: drops.rows.count) }
        .listSectionSeparator(.hidden)
    }

    private var dropActs: DropActs { DropActs(store: store, sync: sync, desk: dropDesk, after: { drops.reload(store) }) }

    private func review(_ r: InboxRecording) {
        store.recordingOpen = r.path
        go(.recordings)
    }

    // MARK: what he put away here: Someday, and what he ticked

    @ViewBuilder private var put: some View {
        let s = store.snapshot
        let all = s.order.compactMap { s.tasks[$0] }.filter { $0.shows(in: nil) }
        // its own Someday tasks, not the ones already under a Someday parent
        let someday = all.filter { t in t.ownSomeday && !t.done && !(t.parent.flatMap { s.tasks[$0]?.someday } ?? false) }
        let done = all.filter(\.done).sorted { ($0.doneOn ?? "", -$0.order) > ($1.doneOn ?? "", -$1.order) }
        let recent = done.filter { ($0.doneOn ?? "") >= Days.add(today, -14) }
        if !someday.isEmpty || !done.isEmpty {
            SwiftUI.Section {
                if !someday.isEmpty {
                    fold("Someday", "Someday  \(someday.count)", someday.count, "inbox-someday-fold", $showSomeday)
                    if phone ? away("inbox-someday-fold").wrappedValue : showSomeday { ForEach(someday) { away($0) } }
                }
                if !done.isEmpty {
                    fold(allDone ? "Done" : "Done in the last 14 days", allDone ? "Done  \(done.count)" : "Done in the last 14 days  \(recent.count)",
                         allDone ? done.count : recent.count, "inbox-done-fold", $showDone)
                    if phone ? away("inbox-done-fold").wrappedValue : showDone {
                        ForEach(allDone ? done : recent) { away($0) }
                        if done.count > recent.count {
                            Button(allDone ? "Show the last 14 days" : "Show all \(done.count)") { withAnimation(Kit.snap) { allDone.toggle() } }
                                .font(.nx(.subheadline)).frame(minHeight: space.row).padding(.leading, lineFrom)
                                .framedRow(line: false)
                        }
                    }
                }
            }
            .listSectionSeparator(.hidden)
        }
    }

    private func away(_ t: NexusTask) -> some View {
        TaskRow(task: t, showWorkstream: false, showCrumb: true, compact: true, swipes: .none)
            .padding(.horizontal, space.colPad)
            .frame(minHeight: space.row)
            .taskSwipes(t, store: store)
            .framedRow(from: lineFrom)
    }

    /// a part of the iPhone's list: its rows follow, unless he shut it
    private func part(_ name: String, _ id: String, _ count: Int) -> some View {
        FoldHead(name, count: "\(count)", id: "fold-" + id, held: folds(id))
            .padding(.horizontal, space.colPad)
            .framedRow(line: false)
    }
    private func open(_ id: String) -> Bool { folds.shows(id, across) }
    /// what he put away starts shut
    private func away(_ id: String) -> Binding<Bool> { folds(id, startsOpen: false) }

    @ViewBuilder private func fold(_ name: String, _ words: String, _ count: Int, _ id: String, _ open: Binding<Bool>) -> some View {
        if phone {
            FoldHead(name, count: "\(count)", id: id, held: away(id))
                .padding(.horizontal, space.colPad)
                .framedRow(line: false)
        } else { quietFold(words, id, open) }
    }

    private func quietFold(_ words: String, _ id: String, _ open: Binding<Bool>) -> some View {
        Button { withAnimation(Kit.snap) { open.wrappedValue.toggle() } } label: {
            HStack(spacing: FramedLine.gap) {
                Image(systemName: "chevron.right").font(.nx(.caption, .semibold)).rotationEffect(.degrees(open.wrappedValue ? 90 : 0)).frame(width: FramedLine.mark)
                Text(words).font(.nx(.subheadline))
            }
            .foregroundStyle(Kit.muted)
            .frame(maxWidth: .infinity, minHeight: space.row, alignment: .leading)
            .padding(.horizontal, space.colPad)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(open.wrappedValue ? "Open" : "Folded")
        .accessibilityIdentifier(id)
        .framedRow(line: false)
    }

    // MARK: the side

    @ViewBuilder private func side(_ key: String, _ q: Queue) -> some View {
        let at = q.keys.firstIndex(of: key)
        let base = InboxSideBase(at: at.map { "\($0 + 1) of \(q.items.count)" } ?? "Set for later",
                                 keys: store.capture == nil && store.openTaskId == nil && store.taskMenuId == nil && !panes.showRest,
                                 close: close, skip: { skip(key, q) })
        if let t = q.later.first(where: { $0.id == key }) {
            taskSide(t, base, q)
        } else if let item = q.items.first(where: { $0.id == key }) {
            switch item {
            case .task(let t): taskSide(t, base, q)
            case .date(let i):
                InboxDateSide(i: i, base: base, settle: { add in act(key, q) { radar.settle(i, add: add, store) } }, link: { act(key, q) { radar.link(i, store) } })
            case .recording(let r): InboxRecordingSide(r: r, base: base) { review(r) }
            case .file(let f): InboxFileSide(i: f, base: base, acts: dropActs, leave: { drops.leave() }, openDrop: { go(.drop) })
            }
        }
    }

    private func taskSide(_ t: InboxTask, _ base: InboxSideBase, _ q: Queue) -> some View {
        InboxTaskSide(t: t, base: base, others: q.rows.compactMap { $0.guess?.id }, find: find.key == t.id ? find.n : 0,
                      done: { act(t.id, q) { InboxDo.done([t], store) } },
                      apply: { apply(t, $0, q) },
                      delete: { act(t.id, q) { store.delete(t.task) } },
                      later: { day in act(t.id, q) { InboxDo.later([t], day, store) } },
                      stop: stop(t, q),
                      made: { made(t, $0, q) })
    }

    private func apply(_ t: InboxTask, _ d: InboxQueue.Draft, _ q: Queue) {
        guard let does = InboxQueue.does(t.row, d, today: today) else { return }
        // only a length, or its day taken off: it still waits for its place
        guard InboxQueue.moves(on: does) else { InboxDo.apply(t, d, store); return }
        act(t.id, q) {
            InboxDo.apply(t, d, store)
            if does == .plan && d.day == today { handled.append(t.id) }
        }
    }

    private func stop(_ t: InboxTask, _ q: Queue) -> (() -> Void)? {
        guard let who = t.row.sender else { return nil }
        let n = q.rows.filter { $0.row.sender == who }.count
        return { act(t.id, q) { guesses.stop(.init(name: who, n: n, task: t.id), store) } }
    }

    /// It became an event: the task goes, and one Undo takes the event off and brings the task back.
    private func made(_ t: InboxTask, _ e: EKEvent, _ q: Queue) {
        let ek = calendar.ek
        act(t.id, q) { store.delete(t.task) }
        guard var deleted = store.toast, deleted.change != nil else { return }
        let day = e.startDate.map { InboxQueue.dayName(Days.iso($0), today: today) } ?? "its day"
        let words = "“\(InboxQueue.short(t.task.text))” is an event \(["today", "tomorrow"].contains(day) ? day : "on \(day)")"
        let was = deleted
        deleted.message = words
        store.toast = .init(message: words, action: .init(label: "Undo", testId: "inbox-event-undo") {
            do { try ek.remove(e, span: .thisEvent) } catch { store.problem = "Couldn’t take the event off again: \(error.localizedDescription)" }
            store.toast = was
            store.undo()
            calendar.reloadCalendars()
        })
    }
}

/// A part of the list under its heading. The iPhone's has its heading as a row that folds, and no section: a plain list keeps a strip
/// free over every section's header, an empty one too.
private struct InboxPart<Rows: View, Head: View>: View {
    let phone: Bool
    @ViewBuilder let rows: Rows
    @ViewBuilder let header: Head

    var body: some View {
        if phone { rows } else { SwiftUI.Section { rows } header: { header } }
    }
}

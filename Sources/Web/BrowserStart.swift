import SwiftUI
import NexusCore

// The Browser's new tab (Dec 23 2026, the laptop's nexus desktop/src/web/Start.tsx): it carries on. The date, one search box, his
// sites as tiles, the pages he already has for the subject on now with why each is there (NexusCore WebCarry), today in one line; then,
// under quiet headings and only when there is something in them, the rest of what he keeps here. Everything on the first screen is
// drawn from memory, and the search box stands above all that can come later, so it never moves. The library is BrowserLibrary.swift.
extension BrowserPage {
    var start: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 14) {
                    Text(Self.dateWords(store.today)).font(.nx(.title, .semibold)).foregroundStyle(Kit.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("browser-date")
                    // (on the iPhone the bar at the foot is the search box)
                    if !Device.isPhone { StartSearch { model.go($0) } }
                    spaceRow
                }
                sites
                carryOn
                continueWatching
                dayLine
                startRest
                startFoot
            }
            .padding(.horizontal, 16).padding(.top, size == .regular ? 44 : 20).padding(.bottom, 24)
            .frame(maxWidth: 752, alignment: .leading)
            .frame(maxWidth: .infinity)
            // (the class card reads the school day Today and Home keep; read once here when neither has yet)
            .task(id: pieces.contains("next")) { if pieces.contains("next"), DayLibrary.shared.school == nil { await DayLibrary.shared.load(store) } }
        }
        .scrollDismissesKeyboard(.interactively)
        .background(wallBackground.ignoresSafeArea())
    }

    /// "Wednesday 23 December"
    static func dateWords(_ iso: String) -> String {
        guard let d = Days.date(iso) else { return "New tab" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "EEEE d MMMM"
        return f.string(from: d)
    }

    /// a quiet heading: what the part is, and what he can do with it at its end
    func startHead(_ title: String) -> some View {
        Text(title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted).accessibilityAddTraits(.isHeader)
    }

    // MARK: carry on

    /// what he may be on, in order (WebCarry.whatsOn), from the timer, the timetable and today's plan as the app holds them
    func whatsOn(at now: Date) -> [WebCarry.On] {
        let today = store.today
        let known = subjects.map { (id: $0.id, name: $0.name) }
        func task(_ t: NexusTask) -> WebCarry.Task? {
            guard let id = t.workstream, let w = store.workstream(id) else { return nil }
            return WebCarry.Task(id: t.id, title: t.text, subject: id, name: w.name)
        }
        let tt = AppServices.calendar.timetable
        func lessons(_ from: String, _ through: String) -> [(day: String, lesson: WebCarry.Lesson)] {
            (tt?.periods(from: from, through: through) ?? []).compactMap { p in
                guard let id = WebLists.subjectOf(p.slot.title, known), let w = store.workstream(id) else { return nil }
                return (day: p.day, lesson: WebCarry.Lesson(subject: id, name: w.name, start: p.slot.start, end: p.slot.end))
            }
        }
        let ahead = lessons(Days.add(today, 1), Days.add(today, 7))
        let first = ahead.first?.day
        let next: (day: String, lessons: [WebCarry.Lesson])? = first.map { d in (day: d, lessons: ahead.filter { $0.day == d }.map(\.lesson)) }
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        return WebCarry.whatsOn(timer: TimeTracker.shared.current.flatMap { store.task($0.task) }.flatMap(task),
                                today: lessons(today, today).map(\.lesson), now: String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0),
                                tasks: store.planning.todayPlan.filter { !$0.done }.compactMap(task), today: today, nextDay: next)
    }

    /// The subject on now with his pages for it. In a space he picked it is that subject; its pins are the tiles above, so they
    /// aren't said again. Nothing on now has a page: the last pages he was on.
    private func carried(at now: Date) -> (on: WebCarry.On?, rows: [WebCarry.Row]) {
        let shown = model.space ?? "", history = BrowserHistory.shared
        // (the newest few hundred: a page from months ago isn't one to carry on with)
        let seen = Array(history.visits.prefix(300)), today = store.today
        var list = whatsOn(at: now)
        if history.picked(model), !shown.isEmpty {
            list = [list.first { $0.id == shown } ?? WebCarry.On(id: shown, name: name(shown), when: "")]
        }
        for on in list {
            let rows = WebCarry.pages(of: on.id, name: on.name, tabs: history.openTabs, quotes: lists.highlights, marks: lists.bookmarks, seen: seen,
                                      today: today, pins: on.id != shown)
            if !rows.isEmpty { return (on, rows) }
        }
        return (nil, WebCarry.last(seen, today: today))
    }

    private var carryOn: some View {
        // (once a minute: "in 45 min" stays true while the page is open)
        TimelineView(.everyMinute) { t in
            let got = carried(at: t.date)
            if !got.rows.isEmpty { carryBlock(got.on, got.rows) }
        }
    }

    private func carryBlock(_ on: WebCarry.On?, _ rows: [WebCarry.Row]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let on {
                Button { openOn(on) } label: { carryHead(on) }
                    .buttonStyle(.plain)
                    .accessibilityHint(on.task == nil ? "Opens the subject" : "Opens the task")
                    .accessibilityIdentifier("browser-carry-on")
            } else {
                Text("Carry on where you left off").font(.nx(.headline, .semibold)).frame(minHeight: 44)
                    .accessibilityIdentifier("browser-carry-on")
            }
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                    if i > 0 { rowLine }
                    WebRow(url: r.url, title: r.title, end: r.why) {
                        if model.address == r.url, model.showStart { model.showStart = false } else { open(r.url) }
                    }
                    .accessibilityIdentifier("browser-carry-\(i)")
                }
            }
            .kitSurface()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("browser-carry")
    }

    private func carryHead(_ on: WebCarry.On) -> some View {
        let words = HStack(spacing: 8) {
            Circle().fill(store.color(workstream: on.id)).frame(width: 9, height: 9)
            Text("Carry on with \(on.name)").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
        }
        let when = Text(on.when).font(.nx(.footnote)).foregroundStyle(Kit.muted).multilineTextAlignment(.leading)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) { words.fixedSize(); if !on.when.isEmpty { when.lineLimit(1).fixedSize() } }
            VStack(alignment: .leading, spacing: 2) { words; if !on.when.isEmpty { when.padding(.leading, 17) } }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func openOn(_ on: WebCarry.On) {
        if let t = on.task, store.task(t) != nil { store.openTaskId = t } else if store.workstream(on.id) != nil { show(.workstream(on.id)) }
    }

    /// another place of Nexus from here: in the iPad's sidebar, on top on the iPhone
    private func show(_ s: Screen) {
        if let selectScreen { selectScreen(s) } else if let pushPage { pushPage(s) } else { PagePushes.ask(s) }
    }

    /// today as one quiet line: how many are left and the next of them; a tap opens Today
    private var dayLine: some View {
        let left = store.planning.todayPlan.filter { !$0.done }
        let count = Text(left.isEmpty ? "Nothing left today" : "\(left.count) left today").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
        let next = left.first.map { t -> String in
            let at = t.time(on: store.today).map { ", " + AppsResults.clockAp($0) } ?? ""
            return "Next: \(t.text)\(at)"
        }
        return Button { show(.today) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "sun.max").font(.nx(.subheadline)).foregroundStyle(Kit.muted).accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) { count.fixedSize(); if let next { Text(next).lineLimit(1).fixedSize() } }
                    VStack(alignment: .leading, spacing: 2) { count; if let next { Text(next).lineLimit(2).multilineTextAlignment(.leading) } }
                }
                .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("browser-day")
    }

    // MARK: Continue watching (Dec 24 2026)

    @ViewBuilder private var continueWatching: some View {
        if !lists.watching.isEmpty {
            WatchRow(shows: Array(lists.watching.prefix(8)), open: { s in
                if let u = URL(string: Watching.card(s).url) { model.watch(u, store) }
            }, remove: removeShow)
        }
    }

    private func removeShow(_ s: Watching.Show) {
        if let r = store.snapshot.readOnlyReason { store.toast = .init(message: r); return }
        guard saveShows({ $0.filter { $0.id != s.id } }) else { return }
        store.toast = .init(message: "\(s.show) removed from Continue watching")
        store.toast?.action = NexusStore.ToastAction(label: "Undo", testId: "toast-undo-action") { saveShows { Watching.back($0, s) } }
    }

    /// the list changed as the file has it now (another tab, or the laptop, may have written since)
    @discardableResult private func saveShows(_ change: ([Watching.Show]) -> [Watching.Show]) -> Bool {
        let items = change(Watching.parse(DataFolder.text(store.folder, Watching.file)))
        do {
            try FolderAccess.write(store.folder.appendingPathComponent(Watching.file), Watching.text(items))
            store.didWrite(touched: [Watching.file])
            lists.watching = items
            return true
        } catch {
            store.toast = .init(message: "Couldn't change the list: \(error.localizedDescription)")
            return false
        }
    }

    // MARK: below the first screen

    @ViewBuilder private var startRest: some View {
        if !pinGroups.folders.isEmpty { pinFolderList }
        // (Dec 17 2026) his day from Nexus, read from what the app already holds: no extra reads, nothing on a timer
        if pieces.contains("next") { ClassCard(whereShown: "browser") }
        if pieces.contains("tasks") { tasksPiece }
        if pieces.contains("deadlines") { deadlinesPiece }
        if pieces.contains("laptop"), !away.rows.filter({ !closing.contains($0.url) }).isEmpty { onLaptop }
        if pieces.contains("later"), !lists.kept.isEmpty { readLater }
        if lists.bookmarks.isEmpty && lists.kept.isEmpty && BrowserHistory.shared.visits.isEmpty {
            Text("Bookmarks, the sites pinned to each class and pages kept to read later show here, the same as in the laptop's Nexus Browser.")
                .font(.nx(.callout)).foregroundStyle(Kit.muted)
        }
    }

    /// the library's doors, only those with something behind them, then what the page itself can do
    private var startFoot: some View {
        let doors = libraryPages
        return VStack(alignment: .leading, spacing: 10) {
            if !doors.isEmpty {
                Kit.line.frame(height: 1)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 20) { ForEach(doors) { door($0).fixedSize() } }
                    LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 4) { ForEach(doors) { door($0) } }
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) { goAnywhereButton.fixedSize(); addMenu.fixedSize() }
                VStack(alignment: .leading, spacing: 4) { goAnywhereButton; addMenu }
            }
        }
    }

    private func door(_ p: BrowserLibrary.Page) -> some View {
        Button { library = p } label: { footLabel(p.title, p.icon, Kit.ink) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("browser-door-" + p.rawValue)
    }

    /// a new tab is for any place, not only the web (the iPad's tabs): the one box for Nexus (⌘K)
    private var goAnywhereButton: some View {
        Button { store.goAnywhere = true } label: { footLabel("Open a place in Nexus…", "square.grid.2x2", Kit.muted) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("browser-go-anywhere")
    }

    private func footLabel(_ words: String, _ icon: String, _ ink: Color) -> some View {
        Label(words, systemImage: icon).font(.nx(.subheadline, .medium)).foregroundStyle(ink)
            .frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
    }

    /// the library's pages with something in them
    var libraryPages: [BrowserLibrary.Page] {
        BrowserLibrary.Page.allCases.filter { p in
            switch p {
            case .history: return !BrowserHistory.shared.visits.isEmpty
            case .bookmarks: return !lists.bookmarks.isEmpty
            case .highlights: return !lists.highlights.isEmpty
            case .later: return !lists.kept.isEmpty
            case .alerts: return !PageAlertsModel.shared.items.isEmpty
            }
        }
    }

    func libraryPage(_ page: BrowserLibrary.Page) -> some View {
        BrowserLibrary(page: page, pages: libraryPages, lists: lists, go: { library = $0 }, open: { open($0) }, read: { openKept($0) },
                       close: { library = nil })
            .background(Kit.page)
    }

    private func openKept(_ k: WebLists.Kept) { reading = ReaderDoc(title: k.title, url: k.url, text: k.text, kept: k) }

    // MARK: Add to this page

    struct Piece: Hashable { let id: String; let name: String; let nexus: Bool }
    static let pieceNames: [Piece] = [
        Piece(id: "next", name: "Class now or next", nexus: true), Piece(id: "tasks", name: "Today's tasks", nexus: true),
        Piece(id: "deadlines", name: "Deadlines coming up", nexus: true),
        Piece(id: "laptop", name: "On your laptop", nexus: false), Piece(id: "later", name: "Read later", nexus: false),
    ]
    var pieces: Set<String> { Set(piecesRaw.split(separator: ",").map(String.init)) }
    func setPiece(_ id: String, _ on: Bool) {
        var l = pieces
        if on { l.insert(id) } else { l.remove(id) }
        piecesRaw = l.sorted().joined(separator: ",")
    }

    /// "Add to this page": each piece with a tick; the space's background is set in the laptop's Edit spaces (it syncs here)
    var addMenu: some View {
        Menu {
            Section("From Nexus") {
                ForEach(Self.pieceNames.filter { $0.nexus }, id: \.id) { p in
                    Toggle(p.name, isOn: Binding(get: { pieces.contains(p.id) }, set: { setPiece(p.id, $0) }))
                }
            }
            Section("From the browser") {
                ForEach(Self.pieceNames.filter { !$0.nexus }, id: \.id) { p in
                    Toggle(p.name, isOn: Binding(get: { pieces.contains(p.id) }, set: { setPiece(p.id, $0) }))
                }
            }
        } label: { Label("Add to this page", systemImage: "plus") }
            .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
            .frame(minHeight: 44).contentShape(Rectangle())
            .accessibilityIdentifier("browser-add-piece")
    }

    func pieceHead(_ title: String, _ id: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            startHead(title)
            Spacer()
            Button { setPiece(id, false) } label: { Image(systemName: "xmark").font(.nx(.caption)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(Kit.muted)
                .accessibilityLabel("Take off this page")
                .accessibilityIdentifier("browser-piece-off-" + id)
        }
    }

    /// today's plan with the real task rows (tick, open, the menu), as Today shows them
    var tasksPiece: some View {
        let left = store.planning.todayPlan.filter { !$0.done }
        return VStack(alignment: .leading, spacing: 6) {
            pieceHead("Today · \(left.count) left", "tasks")
            if left.isEmpty { Text("Nothing left today.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
            ForEach(left.prefix(5)) { t in TaskRow(task: t, day: store.today, compact: true) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("browser-piece-tasks")
    }

    var deadlinesPiece: some View {
        let p = store.planning
        let keys = p.keyDates.filter { ($0.due ?? "") >= p.today }
        return VStack(alignment: .leading, spacing: 6) {
            pieceHead("Deadlines coming up", "deadlines")
            if keys.isEmpty { Text("No deadlines coming up.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
            ForEach(keys.prefix(4)) { t in TaskRow(task: t, compact: true) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("browser-piece-deadlines")
    }

    /// his settings for a space (icon, new tab background) from the laptop's Edit spaces
    func pref(_ id: String) -> WebLists.SpacePref? { lists.spacePrefs.first { $0.id == id } }

    /// (Dec 16 2026) the space's new tab background, the laptop's web.css .wall-<id>: plain gradients drawn once, nothing to load
    @ViewBuilder var wallBackground: some View {
        switch pref(model.space ?? "")?.wall ?? "" {
        case "tint": LinearGradient(colors: [Color.accentColor.opacity(0.2), .clear, Color.accentColor.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case "dusk": LinearGradient(colors: [hex(0xf59e0b).opacity(0.2), hex(0xec4899).opacity(0.16), hex(0x6366f1).opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case "sea": LinearGradient(colors: [hex(0x06b6d4).opacity(0.18), hex(0x3b82f6).opacity(0.16), hex(0x1e3a8a).opacity(0.14)], startPoint: .top, endPoint: .bottom)
        case "forest": LinearGradient(colors: [hex(0x84cc16).opacity(0.14), hex(0x10b981).opacity(0.16), hex(0x065f46).opacity(0.16)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case "sand": LinearGradient(colors: [hex(0xfde68a).opacity(0.3), hex(0xf5d0a9).opacity(0.24), hex(0xd6b48a).opacity(0.18)], startPoint: .top, endPoint: .bottom)
        // (no background of his: the space's own colour, barely there, falls from the top)
        default:
            let tint: Color = store.workstream(model.space ?? "") == nil ? .clear : store.color(workstream: model.space)
            LinearGradient(colors: [tint.opacity(0.07), .clear], startPoint: .top, endPoint: .center)
        }
    }
    func hex(_ v: UInt32) -> Color {
        let r: Double = Double((v >> 16) & 255) / 255
        let g: Double = Double((v >> 8) & 255) / 255
        let b: Double = Double(v & 255) / 255
        return Color(red: r, green: g, blue: b)
    }

    var spaceRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(spaces + [""], id: \.self) { id in
                    let on = (model.space ?? "") == id
                    Button { BrowserHistory.shared.pick(model); model.space = id; allPins = false } label: {
                        HStack(spacing: 6) {
                            if id == nowSpace { Circle().fill(Theme.accent).frame(width: 7, height: 7) }
                            if let ic = pref(id)?.icon, !ic.isEmpty { Text(ic).font(.nx(.subheadline)) }
                            Text(name(id)).font(.nx(.subheadline, on ? .semibold : .regular))
                        }
                        .padding(.horizontal, 12).frame(minHeight: 34)
                        .foregroundStyle(on ? Kit.ink : Kit.muted)
                        .background(on ? Kit.selected : .clear, in: Capsule())
                        .overlay(Capsule().stroke(Color.accentColor, lineWidth: spaceDrop == id ? 2 : 0))
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // (Dec 17 2026, the laptop's pin dropped on a space's dot) a pinned site dragged onto another class's chip is pinned there
                    .dropDestination(for: String.self) { items, _ in
                        guard !id.isEmpty, id != (model.space ?? ""), let u = items.compactMap(Self.draggedPin).first else { return false }
                        movePin(u, to: id)
                        return true
                    } isTargeted: { on in spaceDrop = on ? id : (spaceDrop == id ? nil : spaceDrop) }
                    .accessibilityIdentifier("browser-space-" + (id.isEmpty ? "else" : id))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    var pinnedHere: [WebLists.Bookmark] {
        let sp = model.space ?? ""
        return sp.isEmpty ? lists.bookmarks.filter { $0.subject.isEmpty || !spaces.contains($0.subject) }.prefix(12).map { $0 }
            : lists.bookmarks.filter { $0.subject == sp }
    }

    /// this space's pins: the loose ones (the tiles) and the laptop's folders of them (Dec 14 2026)
    var pinGroups: (loose: [WebLists.Bookmark], folders: [WebLists.PinFolder]) {
        (model.space ?? "").isEmpty ? (loose: pinnedHere, folders: []) : WebLists.pinFolders(pinnedHere)
    }

    /// his sites as tiles, eight until he asks for the rest, under whose they are and the class's own books
    var sites: some View {
        let loose = pinGroups.loose
        let shown = allPins ? loose : Array(loose.prefix(8))
        return VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { sitesHead.fixedSize(); Spacer(minLength: 8); classTools.fixedSize() }
                VStack(alignment: .leading, spacing: 2) { sitesHead; classTools }
            }
            .frame(minHeight: 34)
            if pinnedHere.isEmpty {
                Text("Nothing pinned here yet: open a page, then ⋯ › Pin to a class.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            } else if !loose.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76, maximum: 120), spacing: 8, alignment: .top)], alignment: .leading, spacing: 14) {
                    ForEach(Array(shown.enumerated()), id: \.element.url) { i, b in
                        pinTile(b).accessibilityIdentifier("browser-pinned-\(i)")
                    }
                }
                if loose.count > 8 {
                    Button { allPins.toggle() } label: { Text(allPins ? "Fewer" : "All \(loose.count) sites").font(.nx(.subheadline)).frame(minHeight: 44) }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("browser-all-pins")
                }
            }
        }
    }

    private var sitesHead: some View {
        startHead((model.space ?? "").isEmpty ? "Sites" : "Pinned to \(name(model.space ?? ""))")
            .accessibilityIdentifier("browser-start-page")
            .modifier(TakesFolderOut(take: takeFolderOut))
    }

    /// (Dec 17 2026) a pin folder dropped on a heading comes out of the folder it was in, first among the pins
    private func takeFolderOut(_ items: [String]) -> Bool {
        guard let f = items.compactMap(Self.draggedFolder).first, !(model.space ?? "").isEmpty else { return false }
        moveFolder(f, to: "", before: pinnedHere.first(where: { !Self.isIn($0, f) })?.url)
        return true
    }

    /// the space's folders of sites, each folded until tapped open
    var pinFolderList: some View {
        let folders = pinGroups.folders
        return VStack(alignment: .leading, spacing: 4) {
            startHead("Folders").modifier(TakesFolderOut(take: takeFolderOut))
            ForEach(folders) { f in folderBlock(f, all: folders) }
        }
    }

    @ViewBuilder private var classTools: some View {
        if !textbook.isEmpty || !guides.isEmpty {
            HStack(spacing: 8) {
            // the class's coursebook, any chapter opening in Nexus's PDF viewer (the laptop's Textbook in a class space)
            if !textbook.isEmpty {
                Menu {
                    Section("Open the coursebook at") {
                        ForEach(textbook, id: \.ch) { c in
                            Button(c.label) { pdf = PdfOpen(path: c.path) }
                        }
                    }
                } label: { classTool("Textbook", "book") }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("browser-textbook")
            }
            // the teacher's unit guides, by unit, each opening in this tab (the laptop's Unit guides beside Textbook)
            if !guides.isEmpty {
                Menu {
                    Section("Open a unit guide") {
                        ForEach(guides, id: \.link) { g in
                            Button(g.label) { open(g.link) }
                        }
                    }
                } label: { classTool("Unit guides", "list.bullet") }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("browser-unit-guides")
            }
            }
        }
    }

    func classTool(_ words: String, _ icon: String) -> some View {
        Label(words, systemImage: icon).labelStyle(.titleAndIcon).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
            .padding(.horizontal, 8).frame(minHeight: 44)
            .contentShape(Rectangle())
    }

    /// a folder of pinned sites: its name (tap: open or fold), ⋯ with what it can do (the same in its hold menu), its sites when open.
    /// (Dec 17 2026: a DisclosureGroup's label took no hold menu, so the head is drawn here; his "I can't drag around folders within
    /// pin or move them out of pin": the name drags onto another folder, before it, or onto the heading, out of its folder)
    func folderBlock(_ f: WebLists.PinFolder, all: [WebLists.PinFolder]) -> some View {
        let isOpen = openFolders.contains(f.name)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Button { if isOpen { openFolders.remove(f.name) } else { openFolders.insert(f.name) } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isOpen ? "chevron.down" : "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Kit.muted).frame(width: 14)
                        Image(systemName: "folder").foregroundStyle(Kit.muted)
                        Text(f.name).font(.nx(.subheadline, .semibold))
                        Text("\(f.items.count)").font(.nx(.caption)).foregroundStyle(Kit.muted)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("browser-pinf-head-\(f.name)")
                Menu { folderMenu(f, all: all) } label: {
                    Image(systemName: "ellipsis.circle").foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("More for \(f.name)")
                .accessibilityIdentifier("browser-pinf-menu-\(f.name)")
            }
            .background(folderDrop == f.name ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .draggable(Self.folderDrag + f.name)
            .dropDestination(for: String.self) { items, _ in
                guard let from = items.compactMap(Self.draggedFolder).first, from != f.name else { return false }
                moveFolder(from, to: "", before: firstOf(f.name))
                return true
            } isTargeted: { on in folderDrop = on ? f.name : (folderDrop == f.name ? nil : folderDrop) }
            .contextMenu { folderMenu(f, all: all) }
            if isOpen {
                let paths = f.items.reduce(into: [String]()) { o, x in if !o.contains(x.path) { o.append(x.path) } }
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(paths, id: \.self) { p in
                        if !p.isEmpty {
                            let full = f.name + WebLists.folderSep + p
                            HStack(spacing: 4) { Image(systemName: "folder"); Text(p) }.font(.nx(.caption)).foregroundStyle(Kit.muted)
                                .draggable(Self.folderDrag + full)
                                .contextMenu {
                                    Button { moveFolder(full, to: "", before: nil) } label: { Label("Take out of \(f.name)", systemImage: "folder.badge.minus") }
                                }
                                .accessibilityIdentifier("browser-pin-subfolder-\(full)")
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 76, maximum: 120), spacing: 8, alignment: .top)], alignment: .leading, spacing: 14) {
                            ForEach(f.items.filter { $0.path == p }.map(\.bookmark)) { b in pinTile(b) }
                        }
                    }
                }
                .padding(.top, 6)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("browser-pin-folder-\(f.name)")
    }

    // MARK: pin folders moved, closed, unpinned (Dec 17 2026, the laptop's BrowserSide does the same by dragging)

    static let folderDrag = "nexus-pinfolder:"
    static func draggedFolder(_ s: String) -> String? { s.hasPrefix(folderDrag) ? String(s.dropFirst(folderDrag.count)) : nil }
    static func isIn(_ b: WebLists.Bookmark, _ f: String) -> Bool { b.folder == f || b.folder.hasPrefix(f + WebLists.folderSep) }

    @ViewBuilder
    func folderMenu(_ f: WebLists.PinFolder, all: [WebLists.PinFolder]) -> some View {
        let sites = Set(pinnedHere.filter { Self.isIn($0, f.name) }.map { WebLists.site($0.url) })
        let live = BrowserModel.openTabs(sites: sites)
        if live > 0 {
            Button(role: .destructive) { NotificationCenter.default.post(name: NavTabs.closeSites, object: nil, userInfo: ["sites": sites]) } label: {
                Label("Close its \(live) open tab\(live == 1 ? "" : "s")", systemImage: "xmark")
            }
            .accessibilityIdentifier("browser-pinf-closetabs")
        }
        let i = all.firstIndex { $0.name == f.name } ?? 0
        if i > 0 {
            Button { moveFolder(f.name, to: "", before: firstOf(all[i - 1].name)) } label: { Label("Move up", systemImage: "arrow.up") }
                .accessibilityIdentifier("browser-pinf-up")
        }
        if i + 1 < all.count {
            Button { moveFolder(f.name, to: "", before: afterNext(i, all)) } label: { Label("Move down", systemImage: "arrow.down") }
                .accessibilityIdentifier("browser-pinf-down")
        }
        if all.count > 1 {
            Menu {
                ForEach(all.filter { $0.name != f.name }) { o in
                    Button(o.name) { moveFolder(f.name, to: o.name, before: nil) }
                        .accessibilityIdentifier("browser-pinf-into-\(o.name)")
                }
            } label: { Label("Put inside…", systemImage: "folder.badge.plus") }
            .accessibilityIdentifier("browser-pinf-inside")
        }
        // (Dec 21 2026, his "close all tabs in folder and remove", as the laptop's folder menu) its open tabs close and its sites
        // come off the pins (still bookmarks); Undo pins them back
        Button(role: .destructive) {
            if live > 0 { NotificationCenter.default.post(name: NavTabs.closeSites, object: nil, userInfo: ["sites": sites]) }
            unpinFolder(f.name)
        } label: { Label(live > 0 ? "Remove the folder and close its tabs" : "Remove the folder", systemImage: "folder.badge.minus") }
            .accessibilityIdentifier("browser-pinf-unpin")
    }

    /// where a folder moved down one goes: before the folder after the next (the end when there is none)
    func afterNext(_ i: Int, _ all: [WebLists.PinFolder]) -> String? {
        let k: Int = i + 2
        return k < all.count ? firstOf(all[k].name) : nil
    }

    /// the first of this space's pins in folder `f` (the bookmarks file's order)
    func firstOf(_ f: String) -> String? { pinnedHere.first(where: { Self.isIn($0, f) })?.url }

    func moveFolder(_ f: String, to: String, before: String?) {
        let sp = model.space ?? ""
        guard !sp.isEmpty else { return }
        let items = WebLists.movedFolder(lists.bookmarks, subject: sp, folder: f, to: to, before: before)
        guard items != lists.bookmarks else { return }
        let name = f.components(separatedBy: WebLists.folderSep).last ?? f
        saveBookmarks(items, to.isEmpty ? "Moved \(name)" : "Moved \(name) into \(to)")
        if !to.isEmpty { openFolders.insert(to.components(separatedBy: WebLists.folderSep)[0]) }
    }

    /// the folder's sites off the pins (they stay bookmarks, in their folder); Undo pins them back
    func unpinFolder(_ f: String) {
        let sp = model.space ?? ""
        guard !sp.isEmpty else { return }
        let was = lists.bookmarks
        saveBookmarks(WebLists.unpinnedFolder(was, subject: sp, folder: f), "\(f) taken off the pins")
        guard store.snapshot.readOnlyReason == nil else { return }
        store.toast?.action = NexusStore.ToastAction(label: "Undo", testId: "toast-undo-action") { saveBookmarks(was, "Pinned again") }
    }

    func pinTile(_ b: WebLists.Bookmark) -> some View {
        Button { open(b.url) } label: {
            VStack(spacing: 7) {
                SiteMark(url: b.url, size: 52)
                VStack(spacing: 2) {
                    Text(b.name).font(.nx(.caption)).foregroundStyle(Kit.ink).lineLimit(2)
                    // (Dec 21 2026) his note on the pin
                    if let n = note(for: b.url) {
                        Text(n.note).font(.nx(.caption2)).foregroundStyle(Kit.muted).lineLimit(2)
                            .accessibilityIdentifier("browser-pin-note")
                    }
                }
                .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .draggable(Self.pinDrag + b.url)
        // (Dec 16 2026, the laptop's × on a pin with no tab open) hold a pinned site to take it off the pins; Undo puts it back.
        // (Dec 17 2026, the polish pass: the laptop pin's right-click) also Copy link, Rename… and Move to another class's space
        .contextMenu {
            Button { open(b.url) } label: { Label("Open", systemImage: "globe") }
            Button { UIPasteboard.general.string = WebLists.cleanURL(b.url); store.toast = .init(message: "Link copied") } label: { Label("Copy link", systemImage: "link") }
                .accessibilityIdentifier("browser-pin-copy")
            Button { newName = b.name; renaming = b } label: { Label("Rename…", systemImage: "pencil") }
                .accessibilityIdentifier("browser-pin-rename")
            Button { noteWords = note(for: b.url)?.note ?? ""; noting = b } label: { Label(note(for: b.url) == nil ? "Add a note…" : "Edit the note…", systemImage: "note.text") }
                .accessibilityIdentifier("browser-pin-add-note")
            if note(for: b.url) != nil {
                Button { setNote(b, "") } label: { Label("Remove the note", systemImage: "note.text.badge.plus") }.accessibilityIdentifier("browser-pin-remove-note")
            }
            let others = spaces.filter { !$0.isEmpty && $0 != (model.space ?? "") && $0 != b.subject }
            if !others.isEmpty && !b.subject.isEmpty {
                Menu {
                    ForEach(others, id: \.self) { sp in Button(name(sp)) { movePin(b.url, to: sp) } }
                } label: { Label("Move to", systemImage: "arrow.right.square") }
            }
            Divider()
            Button(role: .destructive) { unpinTile(b) } label: { Label("Take off the pins", systemImage: "pin.slash") }
        }
    }

    static let pinDrag = "nexus-pin:"
    static func draggedPin(_ s: String) -> String? { s.hasPrefix(pinDrag) ? String(s.dropFirst(pinDrag.count)) : nil }

    /// a pin to another class's space (dropped on its chip, or its hold menu's Move to); Undo puts it back
    func movePin(_ url: String, to sp: String) {
        let was = lists.bookmarks
        guard let b = was.first(where: { $0.url == url }) else { return }
        saveBookmarks(WebLists.pinned(was, url: url, title: b.title, subject: sp, now: nowMs), "Pinned to \(name(sp)) now")
        guard store.snapshot.readOnlyReason == nil else { return }
        store.toast?.action = NexusStore.ToastAction(label: "Undo", testId: "toast-undo-action") { saveBookmarks(was, "Back where it was") }
    }

    /// a pin's note (by its address)
    func note(for url: String) -> WebLists.TabNote? { lists.notes.first { $0.url == url } }

    func saveNote() {
        guard let b = noting else { return }
        noting = nil
        setNote(b, noteWords)
    }

    /// a pin's note kept, changed or taken away (Undo puts the old one back)
    func setNote(_ b: WebLists.Bookmark, _ words: String) {
        if let r = store.snapshot.readOnlyReason { store.toast = .init(message: r); return }
        let was = lists.notes
        let items = WebLists.noted(was, url: b.url, note: words, title: b.name, now: nowMs)
        guard items != was else { return }
        do {
            try FolderAccess.write(store.folder.appendingPathComponent(WebLists.tabNotesFile), WebLists.tabNotesText(items))
            store.didWrite(touched: [WebLists.tabNotesFile])
            lists.notes = items
            store.toast = .init(message: items.contains { $0.url == b.url } ? "Note kept" : "Note removed")
            store.toast?.action = NexusStore.ToastAction(label: "Undo", testId: "toast-undo-action") {
                if (try? FolderAccess.write(store.folder.appendingPathComponent(WebLists.tabNotesFile), WebLists.tabNotesText(was))) != nil { store.didWrite(touched: [WebLists.tabNotesFile]); lists.notes = was }
            }
        } catch { store.toast = .init(message: "Couldn't keep the note: \(error.localizedDescription)") }
    }

    func renamePin() {
        guard let b = renaming else { return }
        renaming = nil
        let items = WebLists.renamed(lists.bookmarks, url: b.url, title: newName)
        if items != lists.bookmarks { saveBookmarks(items, "Renamed") }
    }

    /// his place in a Read later page, on its bookmark line (quietly: no toast for a place)
    func savePlace(_ url: String, _ read: Double, _ left: Int) {
        guard store.snapshot.readOnlyReason == nil else { return }
        let items = WebLists.placed(lists.bookmarks, url: url, read: read, left: left)
        guard items != lists.bookmarks else { return }
        do {
            try FolderAccess.write(store.folder.appendingPathComponent(WebLists.bookmarksFile), WebLists.bookmarksText(items))
            store.didWrite(touched: [WebLists.bookmarksFile])
            lists.bookmarks = items
        } catch {}
    }

    func unpinTile(_ b: WebLists.Bookmark) {
        let was = lists.bookmarks
        saveBookmarks(WebLists.pinned(was, url: b.url, title: b.name, subject: "", now: nowMs), "Taken off the pins")
        guard store.snapshot.readOnlyReason == nil else { return }
        store.toast?.action = NexusStore.ToastAction(label: "Undo", testId: "toast-undo-action") { saveBookmarks(was, "Pinned again") }
    }

    /// "On your laptop" (browser round 9, the laptop shows the same as "On your iPad"): a page it sent here first, then the
    /// tabs open there, three at a time with how many more
    var onLaptop: some View {
        let rows = away.rows.filter { !closing.contains($0.url) }
        let shown = allAway ? rows : Array(rows.prefix(3))
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                startHead("On your laptop")
                if let at = away.laptop?.tabsAt {
                    Text(DeviceLink.ago(at)).font(.nx(.caption)).foregroundStyle(Kit.muted)
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.offset) { i, r in
                    if i > 0 { rowLine }
                    awayRow(r, id: r.from == nil ? "browser-laptop-tab-\(i)" : "browser-sent-tab")
                }
            }
            .kitSurface()
            if rows.count > 3 {
                Button(allAway ? "Fewer" : "\(rows.count - 3) more open on your laptop") { allAway.toggle() }
                    .font(.nx(.subheadline)).buttonStyle(.borderless)
                    .accessibilityIdentifier("browser-laptop-more")
            }
        }
    }

    /// the hairline between two rows of one surface
    var rowLine: some View { Kit.line.frame(height: 1).padding(.leading, 12) }

    /// the newest pages kept to read later, with where he stopped; the rest are in the library
    var readLater: some View {
        VStack(alignment: .leading, spacing: 8) {
            startHead("Read later")
            VStack(spacing: 0) {
                ForEach(Array(lists.kept.prefix(4).enumerated()), id: \.element.id) { i, k in
                    if i > 0 { rowLine }
                    WebRow(url: k.url, title: k.title, end: lists.laterWords(k)) { openKept(k) }
                        .accessibilityIdentifier("browser-later-row")
                }
            }
            .kitSurface()
            if lists.kept.count > 4 {
                Button { library = .later } label: { Text("All \(lists.kept.count) to read later").font(.nx(.subheadline)).frame(minHeight: 44) }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("browser-later-all")
            }
        }
    }
}

/// The new tab's search box, with its own words: typing in it redraws nothing else.
private struct StartSearch: View {
    let go: (String) -> Void
    @State private var words = ""
    @FocusState private var on: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.nx(.body)).foregroundStyle(Kit.muted).accessibilityHidden(true)
            TextField("Search, or type an address", text: $words)
                .textFieldStyle(.plain).font(.nx(.body)).submitLabel(.go).autocorrectionDisabled().textInputAutocapitalization(.never).keyboardType(.webSearch)
                .focused($on)
                .onSubmit {
                    let t = words.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { go(t); words = "" }
                }
                .accessibilityIdentifier("browser-big-search")
        }
        .padding(.horizontal, 16).frame(minHeight: 54)
        .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous).strokeBorder(on ? Theme.accent : Kit.line, lineWidth: on ? 2 : 1).allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onTapGesture { on = true }
    }
}

/// a heading a dragged pin folder can be dropped on
private struct TakesFolderOut: ViewModifier {
    let take: ([String]) -> Bool
    func body(content: Content) -> some View { content.dropDestination(for: String.self) { items, _ in take(items) } }
}

/// A site's sign: its first letter on a soft tone of its own, the same wherever the site shows (nothing is fetched for it).
struct SiteMark: View {
    let url: String
    var size: CGFloat = 28
    private static let tones: [(wash: (light: String, dark: String), ink: (light: String, dark: String))] = [
        (("#E1E4F6", "#2A2F4A"), ("#3B4694", "#B7C0F2")), (("#F1E6D6", "#40331F"), ("#7D571E", "#E6C48E")), (("#F3DFDC", "#452A27"), ("#8F3F34", "#EFB3AA")),
        (("#DDEFE5", "#1F3B2E"), ("#22694A", "#9ED9BC")), (("#EADFF2", "#372A45"), ("#693F8A", "#D3B5EA")), (("#DCECF2", "#1F3742"), ("#25607A", "#A2D3E8")),
    ]

    var body: some View {
        let site = WebLists.site(url)
        let n = site.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        let tone = Self.tones[n % Self.tones.count]
        Text(String(site.prefix(1)).uppercased())
            .font(.nx(size: size * 0.44, .semibold)).foregroundStyle(Theme.dynamic(tone.ink))
            .frame(width: size, height: size)
            .background(Theme.dynamic(tone.wash), in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// One page in a list: its site's sign, its title over its site, and at the end why it is there or when he was on it.
struct WebRow: View {
    let url: String
    let title: String
    var end = ""
    /// under its site's own heading the row is the title alone, in line with that heading's words
    var under = false
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                if under { Color.clear.frame(width: 28, height: 1) } else { SiteMark(url: url) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title.isEmpty ? WebLists.site(url) : title).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                    if !under { Text(WebLists.site(url)).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1) }
                }
                Spacer(minLength: 8)
                if !end.isEmpty { Text(end).font(.nx(.caption)).monospacedDigit().foregroundStyle(Kit.muted).fixedSize() }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(minHeight: under ? 44 : 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension BrowserLists {
    /// where he is in a kept page ("6 min left"), else how long it is
    func laterWords(_ k: WebLists.Kept) -> String {
        if let w = bookmarks.first(where: { $0.url == k.url })?.placeWords { return w }
        return "\(max(1, k.text.split(whereSeparator: \.isWhitespace).count / 230)) min read"
    }
}

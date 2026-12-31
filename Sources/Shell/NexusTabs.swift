import SwiftUI
import WebKit
import UIKit
import NexusCore

// Tabs for all of Nexus on the iPad (Dec 15 2026, his pick "F" in "Improve the iPad browser and tabs"): like the laptop's tabs, one
// slim row above whatever is open (a place, the pages opened on it, a board, a web page), folding away to a small handle. A tab is
// where its window was: the sidebar's place, the pages on top of it and the board, so the sidebar follows the tab you're on. A web
// page is a tab like any other, each with its own page (BrowserModel.page), the oldest asleep past four. Hold or drag a sidebar
// row for a new tab; ⋯ on a tab shows it beside the one you're on or opens it in a window of its own. The iPhone has none of this.
// Dec 18 2026: folded, the row takes no room (its handle sits in the status bar's strip); a tab held and dragged onto the page goes
// beside it on either side, floats over it or docks at the right edge (TabDropZones, DockStrip), as the laptop's tabs do.

/// One tab: the screen picked in the sidebar, the pages opened on it and a board open over them.
struct NavTab: Identifiable, Equatable, Codable {
    var id = UUID()
    var screen: Screen
    var path: [Screen] = []
    var board: String? = nil
    /// a web tab's address, kept with the tabs while the app is away (Dec 17 2026)
    var web: String? = nil
    /// the page the tab shows on top
    var top: Screen { path.last ?? screen }
}

/// A window's tabs.
@MainActor @Observable
final class NavTabs {
    var list: [NavTab]
    var active: UUID {
        didSet { used.removeAll { $0 == active }; used.insert(active, at: 0); if hands != nil { Self.front = self } }
    }
    /// (Dec 23 2026) what the Claude conversation may do with a window's tabs (ClaudeHands), the same as a tap on them; set by the
    /// window as it shows. `front`: the window whose tabs were used last.
    struct Hands {
        /// a page in a new tab: in front, or behind when the conversation itself is the tab he is on
        let open: (URL) -> UUID
        let show: (UUID) -> Void
        let close: (UUID) -> Void
        /// a closed page back, behind
        let reopen: (URL) -> Void
        /// the tab he is on as it is now
        let live: () -> NavTab
    }
    @ObservationIgnored var hands: Hands?
    static weak var front: NavTabs?
    private static var numbers: [UUID: Int] = [:]
    /// a tab's number for Claude: it stays the tab's own while others open and close
    static func number(_ id: UUID) -> Int {
        if let n = numbers[id] { return n }
        let n = numbers.count + 1
        numbers[id] = n
        return n
    }
    /// the tabs that show a web page (not a start page), in the row's order
    func webPages() -> [(id: UUID, page: BrowserModel)] {
        list.compactMap { t in
            let now = t.id == active ? hands?.live() ?? t : t
            guard now.board == nil, now.top == .browser, let m = BrowserModel.peek(t.id), !m.showStart, !m.address.isEmpty else { return nil }
            return (id: t.id, page: m)
        }
    }
    /// (Dec 17 2026, his "closing a tab doesnt take me to the last open one") the tabs in the order he last looked at them
    @ObservationIgnored var used: [UUID] = []
    /// a second tab shown beside the one you're on (split), and its share of the width
    var beside: UUID?
    var besideShare: CGFloat = 0.5
    /// the tab shown beside sits on the left of the one you're on, not the right (a tab dragged to the page's left side)
    var besideLeft = false
    /// the row shown for now over a board, where it folds by itself (Dec 17 2026: it took room from writing)
    var peek = false
    /// (Dec 18 2026, his "dragging tabs to split and dock and overlay doesnt work") a tab held and dragged: the page shows where it
    /// can go (TabDropZones): beside on the left or right (split), floating over the page, or docked at the right edge
    var dragging: UUID?
    /// the part of the page the dragged tab is over
    var over: TabPlace?
    /// what the view that catches a dragged tab (TabCatch) asks for: the page, the row and its tabs in the window, and what a tab
    /// let go on the page does
    @ObservationIgnored weak var page: UIView?
    @ObservationIgnored var row: CGRect = .zero
    @ObservationIgnored var chips: [UUID: CGRect] = [:]
    @ObservationIgnored var place: ((TabPlace, UUID) -> Void)?
    @ObservationIgnored var catching: TabCatch?
    /// tabs docked at the right edge, out of the row: icons on a strip there (DockStrip), as the laptop's side docks
    var docked: [NavTab] = []
    /// the docked tab floating over the page now (tap its icon again, or fold it, and it goes back to its icon)
    var floating: UUID?
    /// the row shown, or folded to its handle (kept on this iPad)
    var shown: Bool {
        didSet { UserDefaults.standard.set(shown, forKey: Self.shownKey) }
    }
    static let shownKey = "nexusTabs.shown"
    /// a link on a web page that opens a new window, or its hold menu's Open in new tab (WebTabsDelegate)
    static let openWeb = Notification.Name("NexusOpenWebTab")
    /// the Browser's voice (WebVoice) changes tabs: `show` or `close` one, or `new`, a new tab in the window that has the tab given
    static let steer = Notification.Name("NexusSteerTabs")
    /// (Dec 17 2026, his "close folder and all of the tabs inside the folder close") a pin folder's hold menu: the web tabs on its
    /// sites (userInfo "sites": Set<String>) close
    static let closeSites = Notification.Name("NexusCloseWebSites")

    init(first: Screen = .today) {
        let t = NavTab(screen: first)
        list = [t]
        active = t.id
        shown = UserDefaults.standard.object(forKey: Self.shownKey) as? Bool ?? true
        Self.windows.add(self)
    }

    private static let windows = NSHashTable<NavTabs>.weakObjects()
    /// the tabs of the window a tab is in
    static func holding(_ id: UUID) -> NavTabs? { windows.allObjects.first { $0.index(id) != nil } }

    // MARK: kept while iPadOS has the app away (Dec 17 2026)
    // Written as the window goes away (already as it goes inactive: a slow iPad may be closed before the background), taken back
    // at the next launch, dropped as the app comes back on its own: so the tabs come back after iPadOS closes the app (or he swipes it away), and a launch from a running app (UI tests) starts
    // fresh. One tab is nothing to bring back (the app starts on Today anyway).

    struct Kept: Codable { var list: [NavTab]; var active: UUID; var docked: [NavTab]? = nil }
    static let keptKey = "nexusTabs.kept"
    /// what the last run left, read once as the app starts (before the window's first phase change drops it)
    static let atLaunch: Kept? = {
        let d = UserDefaults.standard.data(forKey: keptKey)
        UserDefaults.standard.removeObject(forKey: keptKey)
        guard let d, let k = try? JSONDecoder().decode(Kept.self, from: d), k.list.count + (k.docked?.count ?? 0) > 1, k.list.contains(where: { $0.id == k.active }) else { return nil }
        return k
    }()
    private static var claimed = false
    /// the kept tabs, for the first window that asks
    static func claimKept() -> Kept? {
        guard !claimed else { return nil }
        claimed = true
        return atLaunch
    }
    /// the tabs as they are (the one you're on as it is now), with each web tab's address
    func keep(_ live: NavTab) {
        var l = list.map { $0.id == live.id ? live : $0 }
        func web(_ some: inout [NavTab]) {
            for i in some.indices where some[i].top == .browser {
                if let m = BrowserModel.peek(some[i].id), !m.showStart, !m.address.isEmpty { some[i].web = m.address } else { some[i].web = nil }
            }
        }
        _ = Self.atLaunch
        var parked = docked
        web(&l)
        web(&parked)
        guard l.count + parked.count > 1, let d = try? JSONEncoder().encode(Kept(list: l, active: active, docked: parked.isEmpty ? nil : parked)) else { Self.forget(); return }
        UserDefaults.standard.set(d, forKey: Self.keptKey)
    }
    static func forget() {
        _ = atLaunch
        UserDefaults.standard.removeObject(forKey: keptKey)
    }

    func index(_ id: UUID) -> Int? { list.firstIndex { $0.id == id } }
    /// a tab in the row or docked
    func tab(_ id: UUID?) -> NavTab? { id.flatMap { i in list.first { $0.id == i } ?? docked.first { $0.id == i } } }
    /// a tab's pages, in the row or docked (the pane beside or floating changes them as links open there)
    func setPath(_ id: UUID, _ p: [Screen]) {
        if let i = index(id) { list[i].path = p } else if let i = docked.firstIndex(where: { $0.id == id }) { docked[i].path = p }
    }

    // MARK: dragged tabs (Dec 18 2026): the row's order, the page's sides, the dock

    /// what a dragged tab is to the system: a type nothing else takes (as text, Today's list and hours swallowed it)
    static let dragType = "app.nexus.tab"
    /// a tab lifted to be dragged: TabCatch knows which one
    func lift(_ id: UUID) -> NSItemProvider {
        TestTrace.note("TABDRAG held")
        TabCatch.up(id, self)
        let words = id.uuidString
        let p = NSItemProvider()
        p.registerDataRepresentation(forTypeIdentifier: Self.dragType, visibility: .ownProcess) { give in
            give(Data(words.utf8), nil)
            return nil
        }
        return p
    }
    /// a tab dropped on another in the row: it goes just before it (a docked one comes back into the row there)
    func move(_ id: UUID, before: UUID) {
        guard id != before else { return }
        let t: NavTab
        if let i = index(id) { t = list.remove(at: i) } else if let i = docked.firstIndex(where: { $0.id == id }) { t = docked.remove(at: i); if floating == id { floating = nil } } else { return }
        let at = index(before) ?? list.count
        list.insert(t, at: at)
    }
    /// a docked tab back in the row, after the one you're on
    func undock(_ id: UUID) {
        guard let i = docked.firstIndex(where: { $0.id == id }) else { return }
        let t = docked.remove(at: i)
        if floating == id { floating = nil }
        list.insert(t, at: index(active).map { $0 + 1 } ?? list.count)
    }
    /// a tab out of the row onto the dock (not the one you're on: RootView shows another first), floating over the page if `open`
    func dock(_ id: UUID, open: Bool) {
        if let i = index(id), id != active {
            docked.append(list.remove(at: i))
            if beside == id { beside = nil }
        }
        guard docked.contains(where: { $0.id == id }) else { return }
        floating = open ? id : (floating == id ? nil : floating)
    }

    /// a new tab after the one you're on (not shown yet)
    @discardableResult
    func add(_ screen: Screen, after: UUID? = nil) -> NavTab {
        let t = NavTab(screen: screen)
        let at = index(after ?? active).map { $0 + 1 } ?? list.count
        list.insert(t, at: at)
        return t
    }

    /// web tabs showing a page another web tab already shows (`keep`, then the others in order, stay first)
    func repeats(keep: UUID) -> [UUID] {
        let web = (list.filter { $0.id == keep } + list.filter { $0.id != keep }).compactMap { t -> (UUID, String)? in
            guard t.board == nil, t.top == .browser, let m = BrowserModel.peek(t.id), !m.showStart, !m.address.isEmpty else { return nil }
            return (t.id, m.address)
        }
        return WebLists.repeats(web.map(\.1)).map { web[$0].0 }
    }

    /// the tab to show when `id` closes: the one after it, else the one before
    /// the tab to show when `id` closes: the one he was on before it, else the next one (the one before at the end)
    func neighbour(_ id: UUID) -> UUID? {
        guard let i = index(id), list.count > 1 else { return nil }
        if let last = used.first(where: { u in u != id && list.contains { $0.id == u } }) { return last }
        return i + 1 < list.count ? list[i + 1].id : list[i - 1].id
    }

    static func icon(_ t: NavTab) -> String {
        if t.board != nil { return "scribble.variable" }
        switch t.top {
        case .browser, .youtube: return "globe"
        case .today, .home: return "sun.max"
        case .tasks, .someday, .inbox: return "checklist"
        case .calendar, .planner: return "calendar"
        case .subject, .workstream, .studyPage, .studyTheme, .studyUnit, .bank, .bankQuestion, .bankSet, .bankPaper, .bankTest, .learn: return "book"
        case .notebook, .boards, .boardSearch, .books: return "books.vertical"
        case .book: return "book"
        case .cards: return "square.stack"
        case .card: return "note.text"
        case .dayPage: return "calendar"
        case .mail: return "envelope"
        case .files: return "folder"
        case .studio: return "film"
        case .settings: return "gearshape"
        default: return "square.on.square"
        }
    }

    static func title(_ t: NavTab, _ store: NexusStore) -> String {
        if let b = t.board { return ((b as NSString).lastPathComponent as NSString).deletingPathExtension }
        if t.top == .browser {
            guard let m = BrowserModel.peek(t.id), !m.showStart, !m.address.isEmpty else { return "New tab" }
            return m.title.isEmpty ? WebLists.site(m.address) : m.title
        }
        return t.top.feedbackName(store)
    }

    // MARK: a sidebar row dragged onto the row: its place, as text

    static let dragPrefix = "nexus-tab:"
    static func dragText(_ s: Screen) -> String {
        let data = (try? JSONEncoder().encode(s)) ?? Data()
        return dragPrefix + data.base64EncodedString()
    }
    static func dropped(_ text: String) -> Screen? {
        guard text.hasPrefix(dragPrefix), let data = Data(base64Encoded: String(text.dropFirst(dragPrefix.count))) else { return nil }
        return try? JSONDecoder().decode(Screen.self, from: data)
    }
}

/// The row of tabs above the screen (folded: a small handle with how many there are).
struct TabRow: View {
    let tabs: NavTabs
    /// the tab you're on as it is now (its saved copy is from when you last left it)
    let current: NavTab
    let pick: (UUID) -> Void
    let close: (UUID) -> Void
    let add: () -> Void
    /// the tab again, right after it, in front
    let duplicate: (UUID) -> Void
    let besideIt: (UUID?) -> Void
    let window: (NavTab) -> Void
    let open: (Screen) -> Void
    /// a board is open: the row folds to its handle by itself (tabs.peek shows it until the board closes)
    var writing = false
    /// a tab put beside, floating or on the dock (its hold menu; a drag onto the page does the same through TabDropZones)
    var place: ((TabPlace, UUID) -> Void)? = nil
    @Environment(NexusStore.self) private var store
    @Environment(\.supportsMultipleWindows) private var multiple
    /// (Dec 16 2026, his "select tabs and delete and move them together"; the laptop Browser's Ctrl/Shift pick) Select mode, from
    /// a tab's hold menu: tapping a tab picks it, and Close closes the picked ones at once (one tab always stays)
    @State private var picking = false
    @State private var picked: Set<UUID> = []

    var body: some View {
        // folded, the row takes no room at all (Dec 18 2026: his "it doesnt collapse fully, even when collapsed it still takes up
        // screen space"); its keys stay. The button that brings it back is in the screen's own bar, left of Claude's, and on a
        // board in the board's bar and menu: iPadOS keeps every tap in the status bar's strip, where a handle stood (Dec 24 2026)
        Group {
            if writing ? tabs.peek : tabs.shown {
                row
                    // a sidebar row dropped here opens as a tab (a dragged tab: TabCatch)
                    .dropDestination(for: String.self) { items, _ in
                        let screens = items.compactMap(NavTabs.dropped)
                        for s in screens { open(s) }
                        return !screens.isEmpty
                    }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { tabs.row = $0 }
                    .onDisappear { tabs.row = .zero }
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .background { keys }
        .onReceive(NotificationCenter.default.publisher(for: NavTabs.closeSites)) { n in closeSites(n) }
        .onReceive(NotificationCenter.default.publisher(for: NavTabs.steer)) { n in steer(n) }
    }

    /// a pin folder's web tabs (its hold menu's Close its open tabs), closed at once; one tab always stays
    private func closeSites(_ n: Notification) {
        guard let sites = n.userInfo?["sites"] as? Set<String> else { return }
        var ids: [UUID] = []
        for t in tabs.list where t.board == nil && t.top == .browser {
            guard let m = BrowserModel.peek(t.id), !m.showStart, !m.address.isEmpty, sites.contains(WebLists.site(m.address)) else { continue }
            ids.append(t.id)
        }
        for id in ids where tabs.list.count > 1 { close(id) }
        if !ids.isEmpty { store.toast = .init(message: "Closed \(ids.count) tab\(ids.count == 1 ? "" : "s")") }
    }

    /// the Browser's voice shows, closes or opens a tab (NavTabs.steer)
    private func steer(_ n: Notification) {
        if let id = n.userInfo?["show"] as? UUID, tabs.index(id) != nil { pick(id) }
        if let id = n.userInfo?["close"] as? UUID, tabs.index(id) != nil, tabs.list.count > 1 { close(id) }
        if let from = n.userInfo?["new"] as? UUID, tabs.index(from) != nil { add() }
    }

    /// ⌘T a new tab, ⌘⇧] and ⌘⇧[ the next and the one before (as in Safari); ⌘D on a web tab the same page in a new tab beside it
    /// (Dec 22 2026, the laptop Browser's Ctrl D)
    private var keys: some View {
        ZStack {
            Button("New tab", action: add).keyboardShortcut("t")
            Button("Duplicate tab") { duplicate(tabs.active) }.keyboardShortcut("d").disabled(current.board != nil || current.top != .browser)
            Button("Next tab") { step(1) }.keyboardShortcut("]", modifiers: [.command, .shift])
            Button("Tab before") { step(-1) }.keyboardShortcut("[", modifiers: [.command, .shift])
        }
        .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
    }

    private func step(_ by: Int) {
        guard let i = tabs.index(tabs.active), tabs.list.count > 1 else { return }
        let n = tabs.list.count
        pick(tabs.list[((i + by) % n + n) % n].id)
    }

    private var row: some View {
        HStack(spacing: 6) {
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(tabs.list.enumerated()), id: \.element.id) { i, t in
                            chip(t.id == tabs.active ? current : t, index: i).id(t.id)
                        }
                    }
                    .padding(.horizontal, 2)
                }
                // its own id: UI tests that scroll "the page" (app.scrollViews) skip this row, the first scroll view on every screen
                .accessibilityIdentifier("tabs-row")
                .onChange(of: tabs.active) { _, now in reader.scrollTo(now) }
            }
            if picking { pickBar } else {
                Button(action: add) { Image(systemName: "plus").frame(width: 32, height: 30).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(Theme.accent)
                    .accessibilityLabel("New tab").accessibilityIdentifier("tabs-add")
                LiveButton()
                Button { withAnimation(.snappy) { if writing { tabs.peek = false } else { tabs.shown = false } } } label: { Image(systemName: "chevron.up").frame(width: 30, height: 30).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(Kit.muted)
                    .accessibilityLabel("Hide the tabs").accessibilityIdentifier("tabs-fold")
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Kit.rests)
    }

    /// Select mode's end of the row: how many are picked, Close them, Done
    private var pickBar: some View {
        let canClose = !picked.isEmpty && picked.count < tabs.list.count
        return HStack(spacing: 10) {
            Text("\(picked.count) picked").font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted).lineLimit(1)
                .accessibilityIdentifier("tabs-picked-count")
            Button { closePicked() } label: {
                Label("Close", systemImage: "xmark").font(.nx(.footnote, .semibold)).frame(height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(canClose ? Kit.ink : Kit.faint).disabled(!canClose)
            .accessibilityIdentifier("tabs-close-picked")
            Button { picking = false; picked = [] } label: {
                Text("Done").font(.nx(.footnote, .semibold)).frame(height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(Theme.accent).keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("tabs-select-done")
        }
    }

    private func closePicked() {
        let ids = tabs.list.map(\.id).filter { picked.contains($0) }
        picking = false
        picked = []
        guard ids.count < tabs.list.count else { return }
        for id in ids { close(id) }
    }

    private func toggle(_ id: UUID) {
        if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
    }

    private func chip(_ t: NavTab, index: Int) -> some View {
        let on = t.id == tabs.active
        let next = t.id == tabs.beside
        let mark = picked.contains(t.id)
        return HStack(spacing: 0) {
            Button { if picking { toggle(t.id) } else { pick(t.id) } } label: {
                HStack(spacing: 6) {
                    if picking {
                        Image(systemName: mark ? "checkmark.circle.fill" : "circle").font(.caption).foregroundStyle(mark ? Theme.accent : Kit.faint)
                    } else {
                        Image(systemName: NavTabs.icon(t)).font(.caption).foregroundStyle(on ? Theme.accent : Kit.muted)
                    }
                    Text(NavTabs.title(t, store)).font(.nx(.footnote, on ? .semibold : .regular)).lineLimit(1)
                        .foregroundStyle(on ? Kit.ink : Kit.muted)
                    if next { Image(systemName: "rectangle.split.2x1").font(.caption2).foregroundStyle(Kit.muted) }
                }
                .padding(.leading, 10).padding(.trailing, tabs.list.count > 1 ? 2 : 10).padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tab-\(index)")
            .accessibilityAddTraits(on ? .isSelected : [])
            // on the name alone, not the whole tab: a tab's ✕ did nothing just after its menu had been used (Dec 23 2026, PR 185)
            .contextMenu { menu(t, on: on, next: next) }
            // (Dec 18 2026) hold a tab and drag it: onto the page (TabDropZones: beside on either side, floating over it, docked at the
            // edge), or onto another tab (it goes before that one): TabCatch
            .onDrag { tabs.lift(t.id) }
            if tabs.list.count > 1 && !picking {
                Button { close(t.id) } label: {
                    Image(systemName: "xmark").font(.caption2.weight(.semibold)).foregroundStyle(Kit.faint)
                        .frame(width: 26, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close tab").accessibilityIdentifier("tab-\(index)-close")
            }
        }
        .frame(maxWidth: 230)
        .background(on ? Kit.page : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .shadow(color: on ? .black.opacity(0.08) : .clear, radius: 2, y: 1)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { tabs.chips[t.id] = $0 }
        .onDisappear { tabs.chips[t.id] = nil }
    }

    /// a tab's hold menu
    @ViewBuilder
    private func menu(_ t: NavTab, on: Bool, next: Bool) -> some View {
        if !on {
            if next {
                Button { besideIt(nil) } label: { Label("Stop showing beside", systemImage: "rectangle") }
            } else if t.board == nil {
                Button { besideIt(t.id) } label: { Label("Show beside this tab", systemImage: "rectangle.split.2x1") }
            }
        }
        Button { duplicate(t.id) } label: { Label("Duplicate tab", systemImage: "plus.square.on.square") }
        if multiple {
            Button { window(t) } label: { Label("Open in a new window", systemImage: "macwindow.badge.plus") }
        }
        if tabs.list.count > 1 {
            Button { picking = true; picked = [t.id] } label: { Label("Select tabs", systemImage: "checkmark.circle") }
            Button(role: .destructive) { close(t.id) } label: { Label("Close tab", systemImage: "xmark") }
            Button(role: .destructive) { for o in tabs.list where o.id != t.id { close(o.id) } } label: { Label("Close the other tabs", systemImage: "xmark.square") }
            // (Dec 17 2026, his "so many duplicate tabs"; the laptop Browser's Close repeat tabs) web tabs on a page another
            // tab already shows close, the one you're on staying
            let dupes = tabs.repeats(keep: tabs.active)
            if !dupes.isEmpty {
                Button(role: .destructive) { for id in dupes { close(id) } } label: { Label("Close \(dupes.count) repeat tab\(dupes.count == 1 ? "" : "s")", systemImage: "square.on.square.dashed") }
                    .accessibilityIdentifier("tabs-close-repeats")
            }
            // the places a drag puts it, from the menu too (a board stays a tab: its pens need the whole column)
            if tabs.list.count > 1, t.board == nil, let place {
                Button { place(.float, t.id) } label: { Label("Float over the page", systemImage: "rectangle.on.rectangle") }
                Button { place(.dock, t.id) } label: { Label("Dock at the side", systemImage: "sidebar.right") }
            }
        }
    }
}

/// Where a tab dragged onto the page goes.
enum TabPlace { case left, right, float, dock }

/// The page under the tab row: its place in the window (TabCatch lies over it while a tab is dragged) and the signs over it.
struct TabDropPage: ViewModifier {
    let tabs: NavTabs
    let place: (TabPlace, UUID) -> Void

    func body(content: Content) -> some View {
        content
            .background { PageMark(tabs: tabs, place: place) }
            .overlay {
                ZStack { if tabs.dragging != nil { TabDropZones(hover: tabs.over) } }
                    .animation(.snappy, value: tabs.dragging)
                    .allowsHitTesting(false)
            }
    }

    private struct PageMark: UIViewRepresentable {
        let tabs: NavTabs
        let place: (TabPlace, UUID) -> Void
        func makeUIView(context: Context) -> UIView {
            let v = UIView()
            v.isUserInteractionEnabled = false
            return v
        }
        func updateUIView(_ v: UIView, context: Context) {
            tabs.page = v
            tabs.place = place
        }
    }
}

/// What a dragged tab is let go on: a clear view laid over the window while a tab is held, so nothing on the page takes the drag
/// first (a page of its own under the row, a web page, a PDF: SwiftUI's onDrop around the page never heard of a tab, Dec 24 2026).
/// Fingers go through it. Over the row it goes before the tab under it (a docked one comes back into the row).
///
/// It stays when the tab was only held for its menu: a finger that goes on to drag comes as a new touch once the menu is open, so a
/// touch says nothing about whether the tab is still held. The first drag of anything else takes it away.
final class TabCatch: UIView, UIDropInteractionDelegate {
    private weak var tabs: NavTabs?
    private weak var ground: UIWindow?
    private let id: UUID

    /// As a tab is held.
    static func up(_ id: UUID, _ tabs: NavTabs) {
        tabs.catching?.down()
        guard let window = tabs.page?.window else { return }
        let v = TabCatch(id, tabs, window)
        window.addSubview(v)
        tabs.catching = v
    }

    private init(_ id: UUID, _ tabs: NavTabs, _ window: UIWindow) {
        self.id = id
        self.tabs = tabs
        ground = window
        super.init(frame: window.bounds)
        backgroundColor = .clear
        isAccessibilityElement = false
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addInteraction(UIDropInteraction(delegate: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    private func down() {
        tabs?.dragging = nil
        tabs?.over = nil
        if tabs?.catching === self { tabs?.catching = nil }
        removeFromSuperview()
    }

    /// Only a drag's own event lands here (of a kind UIKit doesn't name); fingers, the pointer and the pencil go to what is under this.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let event, spot(point) != nil else { return nil }
        switch event.type {
        case .touches, .hover, .scroll, .transform, .motion, .presses, .remoteControl: return nil
        default: return self
        }
    }

    private enum Spot { case row(UUID?), page(TabPlace) }

    /// The row (and the tab there), or a part of the page; nil elsewhere (the sidebar). `p`: in the window.
    private func spot(_ p: CGPoint) -> Spot? {
        guard let tabs else { return nil }
        if tabs.row.contains(p) { return .row(tabs.chips.first { $0.value.contains(p) }?.key) }
        guard let page = tabs.page, page.window != nil else { return nil }
        let box: CGRect = page.convert(page.bounds, to: nil)
        return box.contains(p) ? .page(TabDropZones.zone(p.x - box.minX, box.width)) : nil
    }

    private func spot(_ session: UIDropSession) -> Spot? { ground.flatMap { spot(session.location(in: $0)) } }

    private func see(_ s: Spot?) {
        guard let tabs else { return }
        if case .page(let z)? = s {
            if tabs.dragging != id { tabs.dragging = id }
            if tabs.over != z { tabs.over = z }
        } else if tabs.dragging != nil {
            tabs.dragging = nil
            tabs.over = nil
        }
    }

    // MARK: the drag

    func dropInteraction(_ i: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        let ours: Bool = session.items.contains { $0.itemProvider.registeredTypeIdentifiers.contains(NavTabs.dragType) }
        TestTrace.note("TABDRAG \(ours ? "a tab" : "something else")")
        // a sidebar row or a task: the page's own places take it, from its next move
        if !ours { DispatchQueue.main.async { [weak self] in self?.down() } }
        return ours
    }
    func dropInteraction(_ i: UIDropInteraction, sessionDidEnter session: UIDropSession) {
        TestTrace.note("TABDRAG in")
        see(spot(session))
    }
    func dropInteraction(_ i: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
        let s: Spot? = spot(session)
        see(s)
        return UIDropProposal(operation: s == nil ? .cancel : session.allowsMoveOperation ? .move : .copy)
    }
    func dropInteraction(_ i: UIDropInteraction, sessionDidExit session: UIDropSession) {
        TestTrace.note("TABDRAG out")
        tabs?.dragging = nil
        tabs?.over = nil
    }
    func dropInteraction(_ i: UIDropInteraction, performDrop session: UIDropSession) {
        guard let tabs, let to = spot(session) else { return }
        TestTrace.note("TABDRAG let go on \(to)")
        switch to {
        case .page(let z): tabs.place?(z, id)
        case .row(let before):
            withAnimation(.snappy) { if let before { tabs.move(id, before: before) } else { tabs.undock(id) } }
        }
    }
    func dropInteraction(_ i: UIDropInteraction, sessionDidEnd session: UIDropSession) { down() }
}

/// While a tab is dragged: the page shows where it can go, under the finger as it moves (left part: beside on the left; middle:
/// floating over the page; right part: beside on the right; the right edge: docked).
struct TabDropZones: View {
    let hover: TabPlace?

    /// each of the three big parts' width (the dock's edge takes the last tenth)
    static func third(_ width: CGFloat) -> CGFloat {
        let w: CGFloat = width * 0.3
        return w - 8
    }

    static func zone(_ x: CGFloat, _ width: CGFloat) -> TabPlace {
        let f = width > 0 ? x / width : 0.5
        if f > 0.9 { return .dock }
        if f < 0.3 { return .left }
        if f > 0.6 { return .right }
        return .float
    }

    var body: some View {
        GeometryReader { g in
            let third: CGFloat = TabDropZones.third(g.size.width)
            HStack(spacing: 8) {
                card(.left, "Beside, on the left", "rectangle.lefthalf.inset.filled").frame(width: third)
                card(.float, "Float over the page", "rectangle.on.rectangle").frame(width: third)
                card(.right, "Beside, on the right", "rectangle.righthalf.inset.filled").frame(width: third)
                card(.dock, "Dock", "sidebar.right")
            }
            .padding(8)
            .frame(width: g.size.width, height: g.size.height)
            .background(Color.black.opacity(0.18))
        }
        .transition(.opacity)
        // (contain: the zones keep their own ids)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tabs-drop-zones")
    }

    private func card(_ z: TabPlace, _ words: String, _ icon: String) -> some View {
        let on = hover == z
        return VStack(spacing: 8) {
            Image(systemName: icon).font(.title2)
            if z != .dock { Text(words).font(.nx(.subheadline, .semibold)).multilineTextAlignment(.center) }
            else { Text(words).font(.nx(.caption, .semibold)) }
        }
        .foregroundStyle(on ? Color.white : Kit.ink)
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(on ? Theme.accent.opacity(0.85) : Kit.page.opacity(0.82), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(on ? Theme.accent : Kit.faint.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: on ? [] : [6, 4])))
        .accessibilityIdentifier("tabs-zone-\(z)")
    }
}

/// The dock at the page's right edge: a slim strip of the docked tabs' icons. A tap floats that tab over the page (a tap again
/// folds it back); hold one for Back to the tabs, Show beside, Close; drag one back onto the row or onto the page.
struct DockStrip: View {
    let tabs: NavTabs
    let place: (TabPlace, UUID) -> Void
    let close: (UUID) -> Void
    @Environment(NexusStore.self) private var store

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Array(tabs.docked.enumerated()), id: \.element.id) { i, t in
                let on = tabs.floating == t.id
                Button { withAnimation(.snappy) { tabs.floating = on ? nil : t.id } } label: {
                    Image(systemName: NavTabs.icon(t)).font(.body)
                        .foregroundStyle(on ? Color.white : Kit.ink)
                        .frame(width: 36, height: 36)
                        .background(on ? Theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(NavTabs.title(t, store))
                .accessibilityIdentifier("tabs-dock-\(i)")
                .contextMenu {
                    Button { withAnimation(.snappy) { tabs.undock(t.id) } } label: { Label("Back to the tabs", systemImage: "arrow.up.square") }
                    Button { place(.right, t.id) } label: { Label("Show beside", systemImage: "rectangle.split.2x1") }
                    Button(role: .destructive) { close(t.id) } label: { Label("Close tab", systemImage: "xmark") }
                }
                .onDrag { tabs.lift(t.id) }
            }
        }
        .padding(4)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Kit.faint.opacity(0.35), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tabs-dock")
    }
}

/// A web page's links that open a new window, and a link's hold menu (Open in new tab first, then the system's own lines). An email
/// link (mailto:) on a page writes in Mail (MailLinks, Dec 22 2026). A link to an app (a sign-in going back to it) opens it once he
/// says so.
final class WebTabsDelegate: NSObject, WKUIDelegate, WKNavigationDelegate {
    let tab: UUID?
    init(tab: UUID?) { self.tab = tab }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        guard let u = action.request.url, let scheme = u.scheme?.lowercased() else { decisionHandler(.allow); return }
        // Cmd+click on a link: a new tab behind the page, as in Safari and the laptop's Browser (Dec 22 2026), where there are tabs
        if action.navigationType == .linkActivated, scheme == "http" || scheme == "https", let tab {
            var held = CmdClickWatch.take()
            if #available(iOS 18.4, *), action.modifierFlags.contains(.command) { held = true }
            if held {
                decisionHandler(.cancel)
                NotificationCenter.default.post(name: NavTabs.openWeb, object: nil, userInfo: ["url": u, "from": tab, "front": false])
                return
            }
        }
        if WebLists.opensApp(u) {
            decisionHandler(.cancel)
            // (a frame inside the page, an ad, asks only when he pressed its link)
            if action.targetFrame?.isMainFrame != false || action.navigationType == .linkActivated { askApp(u, on: webView) }
            return
        }
        guard EmailLink.isOne(u.absoluteString) else { decisionHandler(.allow); return }
        decisionHandler(.cancel)
        MailLinks.follow(u)
    }

    private static func front(_ c: UIViewController) -> UIViewController { c.presentedViewController.map(front) ?? c }

    /// "This site wants to open another app" (Dec 22 2026, his sign-ins that never got back to the app): iOS itself doesn't ask when
    /// one app opens another, so a page could do it without a word
    private func askApp(_ url: URL, on webView: WKWebView) {
        guard let root = webView.window?.rootViewController else { return }
        let top = Self.front(root)
        // (a page that asks again while the question is up)
        if top is UIAlertController { return }
        let site = WebLists.site(webView.url?.absoluteString ?? "")
        let ask = UIAlertController(title: "Open another app?", message: "\(site.isEmpty ? "This page" : site) wants to open an app with a \(url.scheme ?? ""): link.", preferredStyle: .alert)
        ask.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        let open = UIAlertAction(title: "Open", style: .default) { _ in
            UIApplication.shared.open(url) { ok in
                if ok { return }
                let none = UIAlertController(title: "No app opened", message: "No app on this device opens \(url.scheme ?? ""): links.", preferredStyle: .alert)
                none.addAction(UIAlertAction(title: "OK", style: .default))
                top.present(none, animated: true)
            }
        }
        ask.addAction(open)
        ask.preferredAction = open
        top.present(ask, animated: true)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // (Dec 24 2026) Watching mode: the show's own page opens in this tab, an advert is stopped, and no window opens
        if let w = BrowserModel.page(tab).watching {
            w.window(navigationAction.request.url?.absoluteString ?? "")
            return nil
        }
        guard let u = navigationAction.request.url else { return nil }
        if EmailLink.isOne(u.absoluteString) { MailLinks.follow(u); return nil }
        if WebLists.opensApp(u) { askApp(u, on: webView); return nil }
        if let tab {
            NotificationCenter.default.post(name: NavTabs.openWeb, object: nil, userInfo: ["url": u, "from": tab, "front": true])
        } else {
            // no tabs here (the iPhone): the page opens in place
            webView.load(URLRequest(url: u))
        }
        return nil
    }

    func webView(_ webView: WKWebView, contextMenuConfigurationForElement elementInfo: WKContextMenuElementInfo, completionHandler: @escaping (UIContextMenuConfiguration?) -> Void) {
        let tab = self.tab
        let link = elementInfo.linkURL
        completionHandler(UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { suggested in
            guard let tab, let link else { return UIMenu(children: suggested) }
            let newTab = UIAction(title: "Open in new tab", image: UIImage(systemName: "plus.square.on.square")) { _ in
                NotificationCenter.default.post(name: NavTabs.openWeb, object: nil, userInfo: ["url": link, "from": tab, "front": false])
            }
            return UIMenu(children: [newTab] + suggested)
        })
    }
}

/// The tab a Browser screen shows in (its own page), and how a sidebar row or a page opens a place in a new tab; nil without tabs.
private struct BrowserTabKey: EnvironmentKey { static let defaultValue: UUID? = nil }
private struct OpenInNewTabKey: EnvironmentKey { static let defaultValue: ((Screen) -> Void)? = nil }
extension EnvironmentValues {
    var browserTab: UUID? {
        get { self[BrowserTabKey.self] }
        set { self[BrowserTabKey.self] = newValue }
    }
    var openInNewTab: ((Screen) -> Void)? {
        get { self[OpenInNewTabKey.self] }
        set { self[OpenInNewTabKey.self] = newValue }
    }
}

/// A sidebar row: hold it for Open in new tab, or drag it onto the tab row (only where there are tabs).
struct NewTabItem: View {
    let screen: Screen
    @Environment(\.openInNewTab) private var openInNewTab
    var body: some View {
        if let openInNewTab {
            Button { openInNewTab(screen) } label: { Label("Open in new tab", systemImage: "plus.square.on.square") }
            Divider()
        }
    }
}

extension View {
    /// a sidebar row that can be dragged onto the tab row for a new tab (the iPad)
    func tabDraggable(_ screen: Screen) -> some View {
        draggable(NavTabs.dragText(screen))
    }
}

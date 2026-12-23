import SwiftUI
import WebKit
import NexusCore

// Tabs for all of Nexus on the iPad (Dec 15 2026, his pick "F" in "Improve the iPad browser and tabs"): like the laptop's tabs, one
// slim row above whatever is open (a place, the pages opened on it, a board, a web page), folding away to a small handle. A tab is
// where its window was: the sidebar's place, the pages on top of it and the board, so the sidebar follows the tab you're on. A web
// page is a tab like any other, each with its own page (BrowserModel.page), the oldest asleep past four. Hold or drag a sidebar
// row for a new tab; ⋯ on a tab shows it beside the one you're on or opens it in a window of its own. The iPhone has none of this.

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
    /// the row shown for now over a board, where it folds by itself (Dec 17 2026: it took room from writing)
    var peek = false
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
    // Written as the window goes to the background, taken back at the next launch, dropped as the app comes back on its own: so
    // the tabs come back after iPadOS closes the app (or he swipes it away), and a launch from a running app (UI tests) starts
    // fresh. One tab is nothing to bring back (the app starts on Today anyway).

    struct Kept: Codable { var list: [NavTab]; var active: UUID }
    static let keptKey = "nexusTabs.kept"
    /// what the last run left, read once as the app starts (before the window's first phase change drops it)
    static let atLaunch: Kept? = {
        let d = UserDefaults.standard.data(forKey: keptKey)
        UserDefaults.standard.removeObject(forKey: keptKey)
        guard let d, let k = try? JSONDecoder().decode(Kept.self, from: d), k.list.count > 1, k.list.contains(where: { $0.id == k.active }) else { return nil }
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
        for i in l.indices where l[i].top == .browser {
            if let m = BrowserModel.peek(l[i].id), !m.showStart, !m.address.isEmpty { l[i].web = m.address } else { l[i].web = nil }
        }
        guard l.count > 1, let d = try? JSONEncoder().encode(Kept(list: l, active: active)) else { Self.forget(); return }
        UserDefaults.standard.set(d, forKey: Self.keptKey)
    }
    static func forget() {
        _ = atLaunch
        UserDefaults.standard.removeObject(forKey: keptKey)
    }

    func index(_ id: UUID) -> Int? { list.firstIndex { $0.id == id } }
    func tab(_ id: UUID?) -> NavTab? { id.flatMap { i in list.first { $0.id == i } } }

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
        case .subject, .workstream, .studyPage, .studyTheme, .studyUnit, .bank, .bankQuestion, .learn: return "book"
        case .notebook, .boards, .boardSearch: return "books.vertical"
        case .mail: return "envelope"
        case .files: return "folder"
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
    let besideIt: (UUID?) -> Void
    let window: (NavTab) -> Void
    let open: (Screen) -> Void
    /// a board is open: the row folds to its handle by itself (tabs.peek shows it until the board closes)
    var writing = false
    @Environment(NexusStore.self) private var store
    @Environment(\.supportsMultipleWindows) private var multiple
    /// (Dec 16 2026, his "select tabs and delete and move them together"; the laptop Browser's Ctrl/Shift pick) Select mode, from
    /// a tab's hold menu: tapping a tab picks it, and Close closes the picked ones at once (one tab always stays)
    @State private var picking = false
    @State private var picked: Set<UUID> = []

    var body: some View {
        Group {
            if writing ? tabs.peek : tabs.shown { row } else { handle }
        }
        .background { keys }
        .dropDestination(for: String.self) { items, _ in
            let screens = items.compactMap(NavTabs.dropped)
            for s in screens { open(s) }
            return !screens.isEmpty
        }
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

    /// ⌘T a new tab, ⌘⇧] and ⌘⇧[ the next and the one before (as in Safari)
    private var keys: some View {
        ZStack {
            Button("New tab", action: add).keyboardShortcut("t")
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

    private var handle: some View {
        Button { if writing { tabs.peek = true } else { tabs.shown = true } } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.down")
                Text(tabs.list.count == 1 ? "1 tab" : "\(tabs.list.count) tabs")
            }
            .font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted)
            .padding(.horizontal, 10).padding(.vertical, 2)
            .background(Kit.rests, in: Capsule())
            // the whole strip, one fixed height (the board under it moves by exactly this: UITests/RichTextTests onBoard)
            .frame(maxWidth: .infinity, minHeight: 22, maxHeight: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show the tabs")
        .accessibilityIdentifier("tabs-unfold")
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
                Button { if writing { tabs.peek = false } else { tabs.shown = false } } label: { Image(systemName: "chevron.up").frame(width: 30, height: 30).contentShape(Rectangle()) }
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
        .contextMenu {
            if !on {
                if next {
                    Button { besideIt(nil) } label: { Label("Stop showing beside", systemImage: "rectangle") }
                } else if t.board == nil {
                    Button { besideIt(t.id) } label: { Label("Show beside this tab", systemImage: "rectangle.split.2x1") }
                }
            }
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
            }
        }
    }
}

/// A web page's links that open a new window, and a link's hold menu (Open in new tab first, then the system's own lines).
final class WebTabsDelegate: NSObject, WKUIDelegate, WKNavigationDelegate {
    let tab: UUID?
    init(tab: UUID?) { self.tab = tab }

    /// Cmd+click on a link: a new tab behind the page, as in Safari and the laptop's Browser (Dec 22 2026). Only a page with tabs asks
    /// this (BrowserModel.web). A link of another app (mailto:, tel:) goes to it, as it does with no one asked.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        guard let u = action.request.url, let scheme = u.scheme?.lowercased() else { decisionHandler(.allow); return }
        if action.navigationType == .linkActivated, scheme == "http" || scheme == "https", let tab {
            var held = CmdClickWatch.take()
            if #available(iOS 18.4, *), action.modifierFlags.contains(.command) { held = true }
            if held {
                decisionHandler(.cancel)
                NotificationCenter.default.post(name: NavTabs.openWeb, object: nil, userInfo: ["url": u, "from": tab, "front": false])
                return
            }
        }
        if !Self.own.contains(scheme) {
            decisionHandler(.cancel)
            if action.navigationType == .linkActivated || action.targetFrame?.isMainFrame == true { UIApplication.shared.open(u) }
            return
        }
        decisionHandler(.allow)
    }
    /// what a web page loads itself
    private static let own: Set<String> = ["http", "https", "about", "data", "blob", "file", "javascript"]

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let u = navigationAction.request.url else { return nil }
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

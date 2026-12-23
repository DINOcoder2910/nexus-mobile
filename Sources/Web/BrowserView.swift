import SwiftUI
import WebKit
import NexusCore

/// The Browser on the iPad and iPhone: the laptop's Nexus Browser lists (nexus desktop/src/web/, docs/guide.md "Web tabs"), on
/// the same files (NexusCore WebLists): his class spaces with the sites pinned to each (the class on now first), bookmarks by
/// folder, Read later (the words kept, readable offline) and his highlights. A page opens in the web view here; the star
/// bookmarks it, ⋯ keeps it to read later or pins it to a class's space. What he browses (history) stays on each device.
/// `-NexusTestBrowser` opens a small page for any address instead of the web (TestHooks.browserFiles).
@MainActor @Observable
final class BrowserModel {
    /// the page of a window without tabs (the iPhone)
    static let shared = BrowserModel()
    static let test = ProcessInfo.processInfo.arguments.contains("-NexusTestBrowser")

    // MARK: one page per tab (the iPad's tabs, NexusTabs.swift, Dec 15 2026)

    private static var byTab: [UUID: BrowserModel] = [:]
    /// the tabs whose page is loaded, the one used last at the end: past `awakeMax` the oldest sleeps (its page goes and loads
    /// again when its tab is looked at), so many web tabs don't slow the iPad
    private static var awake: [UUID] = []
    static let awakeMax = 4
    /// a tab's page (nil: the window has no tabs, `shared`)
    static func page(_ tab: UUID?) -> BrowserModel {
        guard let tab else { return shared }
        if let m = byTab[tab] { return m }
        let m = BrowserModel()
        m.tab = tab
        byTab[tab] = m
        return m
    }
    /// the page of a tab if it has one (its title for the tab row)
    static func peek(_ tab: UUID) -> BrowserModel? { byTab[tab] }
    /// a closed tab's page goes
    static func drop(_ tab: UUID) {
        byTab[tab]?.sleep()
        byTab[tab] = nil
        awake.removeAll { $0 == tab }
        DeviceLinkService.shared.shareTabs(openPages())
    }
    /// how many tabs show a page of one of `sites` (a pin folder's, to close them at once)
    static func openTabs(sites: Set<String>) -> Int {
        byTab.values.filter { !$0.showStart && !$0.address.isEmpty && sites.contains(WebLists.site($0.address)) }.count
    }
    /// every tab's page, for the laptop's "On your iPad" (pages, not start pages)
    static func openPages() -> [DeviceTab] {
        ([shared] + byTab.values).filter { !$0.showStart && !$0.address.isEmpty }.map { DeviceTab(url: $0.address, title: $0.title) }
    }
    /// this page was used: it is the newest awake one, and the oldest past awakeMax sleeps
    private func touch() {
        guard let tab else { return }
        if Self.awake.last == tab { return }
        Self.awake.removeAll { $0 == tab }
        Self.awake.append(tab)
        // (a show playing in Watching mode stays awake)
        while Self.awake.count > Self.awakeMax, let i = Self.awake.firstIndex(where: { $0 != tab && Self.byTab[$0]?.watching?.playing != true }) {
            let old = Self.awake.remove(at: i)
            Self.byTab[old]?.sleep()
        }
    }
    /// the page goes from memory; its address stays, and it loads again when it is shown
    func sleep() {
        guard let w = webView else { return }
        watching?.slept()
        resumeURL = w.url ?? URL(string: address)
        letGo(w)
    }
    private func letGo(_ w: WKWebView) {
        w.stopLoading()
        w.removeFromSuperview()
        obs = []
        webView = nil
        Self.awake.removeAll { $0 == tab }
    }
    @ObservationIgnored var tab: UUID?
    @ObservationIgnored private var resumeURL: URL?
    @ObservationIgnored private var ui: WebTabsDelegate?

    var showStart = true
    var address = ""
    var title = ""
    var canBack = false
    var canForward = false
    var progress = 1.0
    /// the space the start page shows (a workstream id; "" = Everything else)
    var space: String?
    /// a YouTube video open in the Browser: it shows with its transcript and description beside it (YouTubeView, Dec 12 2026)
    var video: String?
    /// (Dec 24 2026) Watching mode, on in this tab (WatchTab.swift): off by default, and never remembered for a site
    private(set) var watching: WatchTab?
    @ObservationIgnored private var obs: [NSKeyValueObservation] = []
    @ObservationIgnored private var webView: WKWebView?

    var web: WKWebView {
        if let webView { touch(); return webView }
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        watching?.configure(config)
        let w = WKWebView(frame: .zero, configuration: config)
        w.allowsBackForwardNavigationGestures = true
        w.isInspectable = Self.test
        // (Dec 15 2026) ⌘F and ⋯ › Find on page: the system's own find bar
        w.isFindInteractionEnabled = true
        // pull the page down to reload it, as Safari does
        let pull = UIRefreshControl()
        pull.addAction(UIAction { [weak w, weak pull] _ in w?.reload(); pull?.endRefreshing() }, for: .valueChanged)
        w.scrollView.refreshControl = pull
        // a link that opens a new window, and a link's hold menu: a new tab (where there are tabs)
        let ui = WebTabsDelegate(tab: tab)
        self.ui = ui
        w.uiDelegate = ui
        if let watching { w.navigationDelegate = watching }
        let key = tab
        obs = [
            w.observe(\.url, options: [.new]) { w, _ in MainActor.assumeIsolated { BrowserModel.page(key).address = w.url?.absoluteString ?? "" } },
            w.observe(\.title, options: [.new]) { w, _ in MainActor.assumeIsolated { BrowserModel.page(key).title = w.title ?? "" } },
            w.observe(\.canGoBack, options: [.new]) { w, _ in MainActor.assumeIsolated { BrowserModel.page(key).canBack = w.canGoBack } },
            w.observe(\.canGoForward, options: [.new]) { w, _ in MainActor.assumeIsolated { BrowserModel.page(key).canForward = w.canGoForward } },
            w.observe(\.estimatedProgress, options: [.new]) { w, _ in MainActor.assumeIsolated { BrowserModel.page(key).progress = w.estimatedProgress } },
        ]
        webView = w
        touch()
        // a page that slept loads again where it was
        if let u = resumeURL {
            resumeURL = nil
            // (after this view update: loading changes what the bar shows)
            if !showStart { DispatchQueue.main.async { [weak self] in self?.open(u) } }
        }
        return w
    }

    /// a tab's page brought back after the app was closed (NavTabs.Kept): it loads when the tab is shown
    func restore(_ url: URL) {
        showStart = false
        address = url.absoluteString
        if webView == nil { resumeURL = url } else { open(url) }
    }

    func open(_ url: URL) {
        // another site is opened here: Watching mode was for the show
        if let w = watching, !w.isHome(url.absoluteString) {
            setWeb(nil)
        }
        load(url)
    }

    // MARK: Watching mode (Dec 24 2026)

    /// The mode goes on for the page that is open: the page loads again in a web view of the mode's own, with where he has been.
    func startWatching(_ store: NexusStore) {
        guard watching == nil, Watching.isWeb(address), let u = URL(string: address) else { return }
        remake(WatchTab(model: self, store: store, page: address), u)
    }
    /// The mode goes off: the page stays, in an ordinary web view.
    func endWatching() {
        guard watching != nil, let u = URL(string: address) else { return }
        remake(nil, u)
    }
    /// A show from Continue watching: its page, with the mode on.
    func watch(_ url: URL, _ store: NexusStore) {
        setWeb(WatchTab(model: self, store: store, page: url.absoluteString))
        load(url, adopt: true)
    }
    /// Back from the first page of a show opened from the start page: the start page, the mode off
    func leaveWatching() {
        setWeb(nil)
        showStart = true
        address = ""
        title = ""
    }

    private func remake(_ to: WatchTab?, _ url: URL) {
        let been: Any? = Self.test ? nil : webView?.interactionState
        setWeb(to)
        if let been {
            to?.starting(adopt: true)
            web.interactionState = been
        } else {
            load(url, adopt: true)
        }
    }
    /// the tab's web view goes, and the next one is made for `to` (nil: an ordinary page)
    private func setWeb(_ to: WatchTab?) {
        watching?.stop()
        if let w = webView { letGo(w) }
        resumeURL = nil
        canBack = false
        canForward = false
        progress = 1
        watching = to
    }

    /// `his`: Nexus starts this load for him, so it goes wherever its site sends it (else Watching mode decides on each step)
    func load(_ url: URL, adopt: Bool = false, his: Bool = true) {
        // (made first: a page that slept would load its old address over this one)
        resumeURL = nil
        if his || Self.test { watching?.starting(adopt: adopt) }
        showStart = false
        address = url.absoluteString
        if Self.test, let page = WatchTestSite.page(url) {
            web.loadHTMLString(page, baseURL: url)
        } else if Self.test && Quizlet.isSet(url.absoluteString) {
            web.loadHTMLString(Self.testQuizlet, baseURL: url)
        } else if Self.test {
            let name = url.host ?? "page"
            web.loadHTMLString("<html><head><title>Test page on \(name)</title><meta name=viewport content='width=device-width'></head><body style='font:20px -apple-system;padding:24px'><h1>A page on \(name)</h1><p>Le Chatelier's principle: a system at equilibrium shifts to undo a change.</p>\(Self.testArticle)</body></html>", baseURL: url)
        } else {
            web.load(URLRequest(url: url))
        }
    }

    func go(_ typed: String) { if let u = WebLists.target(typed) { open(u) } }

    /// the page's words, for Reader and Read later: its main column as the laptop's Reader keeps it (headings, list items, quotes,
    /// pictures; ReaderText.articleJS), else its text as the page shows it
    func pageWords() async -> String {
        let v = try? await web.evaluateJavaScript(ReaderText.articleJS)
        return String((v as? String ?? "").prefix(200_000))
    }

    /// (Dec 21 2026) a Quizlet set's page as Quizlet serves it: the set in the page's own data (each item's cardSides), one term
    /// there twice, and the terms list a person sees, for Copy to flashcards (UITests/BrowserTests testQuizletCopy)
    static let testQuizlet: String = {
        let items: [(String, String)] = [("Brønsted–Lowry acid", "a proton (H⁺) donor"), ("Brønsted–Lowry base", "a proton (H⁺) acceptor"),
                                         ("conjugate base", "what is left of an acid once it has given its proton away"), ("amphiprotic", "can donate or accept a proton, like H₂O"),
                                         ("Brønsted–Lowry acid", "a proton (H⁺) donor")]
        let side = { (label: String, text: String) in "{\"label\":\"\(label)\",\"media\":[{\"type\":1,\"plainText\":\(WebLists.json(text))}]}" }
        let data = items.map { "{\"cardSides\":[\(side("word", $0.0)),\(side("definition", $0.1))]}" }.joined(separator: ",")
        let list = items.prefix(4).map { "<div data-testid='set-page-term-card'><span>\($0.0)</span> <span>\($0.1)</span></div>" }.joined()
        return "<html><head><title>Acids and bases Flashcards | Quizlet</title><meta name=viewport content='width=device-width'></head><body style='font:20px -apple-system;padding:24px'>"
            + "<h1>Acids and bases</h1><p>Terms in this set (4)</p>\(list)"
            + "<script id='__NEXT_DATA__' type='application/json'>{\"props\":{\"pageProps\":{\"studiableItems\":[\(data)]}}}</script></body></html>"
    }()

    /// the test page's sections (Reader's Contents, where he stopped, Listen)
    static let testArticle = "<h2>Statement</h2>" + (1...4).map { "<p>When a system at equilibrium is disturbed (part \($0)), the position of equilibrium shifts to counteract the change, so that a new equilibrium is reached.</p>" }.joined()
        + "<ul><li>Concentration</li><li>Pressure</li></ul><blockquote>If a system at equilibrium is disturbed, it adjusts.</blockquote><h2>Effect of pressure</h2>"
        + (1...10).map { "<p>Raising the pressure (part \($0)) shifts the equilibrium towards the side with fewer moles of gas, so the system lowers the pressure again; lowering it does the opposite.</p>" }.joined()
}

/// The lists as the data folder has them now.
struct BrowserLists {
    var bookmarks: [WebLists.Bookmark] = []
    var kept: [WebLists.Kept] = []
    var highlights: [WebLists.Highlight] = []
    /// the spaces as he arranged them on the laptop (nexus-spaces.yaml)
    var spacePrefs: [WebLists.SpacePref] = []
    /// (Dec 21 2026) his short notes on tabs and pins, by address (nexus-tab-notes.yaml, as the laptop keeps them)
    var notes: [WebLists.TabNote] = []
    /// (Dec 24 2026) what he is watching, newest first (nexus-watching.yaml, Watching mode)
    var watching: [Watching.Show] = []

    static func read(_ root: URL) -> BrowserLists {
        var l = BrowserLists()
        l.bookmarks = WebLists.parseBookmarks(DataFolder.text(root, WebLists.bookmarksFile))
        l.spacePrefs = WebLists.parseSpaces(DataFolder.text(root, WebLists.spacesFile))
        l.notes = WebLists.parseTabNotes(DataFolder.text(root, WebLists.tabNotesFile))
        l.watching = Watching.parse(DataFolder.text(root, Watching.file))
        for (dir, isKept) in [(WebLists.readLaterDir, true), (WebLists.highlightsDir, false)] {
            let names = ((try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(dir).path)) ?? []).filter { $0.hasSuffix(".md") }.sorted()
            for n in names {
                let rel = dir + "/" + n
                guard let t = DataFolder.text(root, rel) else { continue }
                if isKept { if let k = WebLists.parseKept(t, file: rel) { l.kept.append(k) } } else { l.highlights += WebLists.parseHighlights(t, file: rel) }
            }
        }
        l.kept.sort { $0.at > $1.at }
        l.highlights.sort { $0.at > $1.at }
        return l
    }
}

private struct BrowserWeb: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WebBox { WebBox(web) }
    func updateUIView(_ box: WebBox, context: Context) { box.show(web) }
}

/// Where a page's web view stands. The page is one view, but two of these can live for a moment: the Browser's column starts again and
/// the old one is updated once more on its way out. That one used to take the page back and leave with it, so the Browser stayed blank
/// (train 20, Dec 23 2026). So a box holds the page only while it is on screen: the one that comes on screen takes it, and one that
/// goes with it hands it to the box still there.
final class WebBox: UIView {
    private static let all = NSHashTable<WebBox>.weakObjects()
    /// (weak: a page that sleeps goes from memory)
    private weak var web: WKWebView?

    init(_ web: WKWebView) {
        self.web = web
        super.init(frame: .zero)
        Self.all.add(self)
        if web.superview?.window == nil { take() }
    }
    required init?(coder: NSCoder) { fatalError("WebBox is made in code") }

    /// the page this box shows (a new one after the old slept)
    func show(_ web: WKWebView) {
        self.web = web
        if web.superview !== self, web.superview?.window == nil { take() }
    }

    private func take() {
        guard let web, web.superview !== self else { return }
        web.removeFromSuperview()
        web.frame = bounds
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(web)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            take()
        } else if let web, web.superview === self, let there = Self.all.allObjects.first(where: { $0 !== self && $0.web === web && $0.window != nil }) {
            there.take()
        }
    }
}

/// The Browser screen: the page of the tab it shows in (each of the iPad's tabs has its own; `model` for a tab shown beside)
struct BrowserView: View {
    var model: BrowserModel? = nil
    @Environment(\.browserTab) private var tab
    var body: some View {
        let m = model ?? BrowserModel.page(tab)
        BrowserPage(model: m).id(ObjectIdentifier(m))
    }
}

struct BrowserPage: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    let model: BrowserModel
    @State private var lists = BrowserLists()
    @State private var typed = ""
    @State private var reading: ReaderDoc?
    /// the folders of pinned sites he opened (Dec 14 2026)
    @State private var openFolders: Set<String> = []
    /// the pin folder a dragged folder is over
    @State private var folderDrop: String?
    /// (Dec 17 2026, the polish pass) a pin being renamed (its hold menu's Rename…), the name typed, and the space chip a pin is over
    @State private var renaming: WebLists.Bookmark?
    @State private var newName = ""
    /// (Dec 21 2026) a pin whose note is being written (its hold menu's Add a note…), and the words typed
    @State private var noting: WebLists.Bookmark?
    @State private var noteWords = ""
    @State private var spaceDrop: String?
    /// browser round 9: the laptop's open tabs and pages sent here (devices/<slug>.device), read when the folder changes
    @State private var away = AwayTabs()
    @State private var allAway = false
    /// (Dec 15 2026) laptop tabs closed from here: gone from the lists at once, until the laptop's own list comes back without them
    @State private var closing: Set<String> = []
    @State private var laptopList = false
    /// (Dec 21 2026) a Quizlet set being copied into flashcards
    @State private var copying = false
    /// what the last close said, in the list itself (the toast sits behind the popover)
    @State private var closedNote: String?
    /// the coursebook's chapters in the space's class (EconBooks: Economics), and the chapter PDF opened from Textbook
    @State private var textbook: [EconBooks.Chapter] = []
    @State private var pdf: PdfOpen?
    /// the class's unit guides from his school Drive (the G14's drive.rs driveGuides through the hub), each opening here
    @State private var guides: [UnitGuide] = []
    /// (Dec 17 2026, the laptop's Add to this page) the pieces he put on the start page: Nexus's (the class now or next,
    /// today's tasks, deadlines) and the browser's (the laptop's tabs, Read later); kept on this device
    @AppStorage("browser-start-pieces") private var piecesRaw = "laptop,later"
    @FocusState private var barFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if let w = model.watching, !model.showStart { WatchBar(watch: w, model: model).background { keys } } else { bar }
            if model.progress < 1 && !model.showStart {
                ProgressView(value: model.progress).progressViewStyle(.linear).frame(height: 2).tint(.accentColor)
            } else { Divider() }
            ZStack {
                BrowserWeb(web: model.web)
                if model.video != nil && !model.showStart { videoPane }
                if let w = model.watching, w.countdown != nil, !model.showStart { NextEpisodeCard(watch: w) }
                if model.showStart {
                    // (Dec 17 2026, his "speed beats polish": no fade, the start page is there at once, as on the laptop)
                    start.background(Kit.page)
                }
            }
        }
        .navigationTitle("Browser")
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
        .task(id: store.snapshot.loadedAt) { reload() }
        .onChange(of: model.address) { _, a in
            if !barFocused { typed = a }
            watch(a)
        }
        .onAppear { if !barFocused { typed = model.address } }
        // (his place in a show may have moved while its page was open)
        .onChange(of: model.showStart) { _, on in if on { lists.watching = Watching.parse(DataFolder.text(store.folder, Watching.file)) } }
        // the page open here, for the laptop's "On your iPad" (a moment after it settles; written only when it changes)
        .task(id: model.address + "|" + model.title) {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            DeviceLinkService.shared.shareTabs(BrowserModel.openPages())
        }
        .fullScreenCover(item: $reading) { d in
            let openIt: (() -> Void)? = d.kept == nil ? nil : { reading = nil; open(d.url) }
            let done: (() -> Void)? = d.kept.map { k -> () -> Void in { doneReading(k); reading = nil } }
            let mark = lists.bookmarks.first { $0.url == d.url && $0.folder == WebLists.readLaterDir }
            ReaderView(doc: d, onOpen: openIt, onDone: done, onClose: { reading = nil }, place: mark?.read,
                       onPlace: mark == nil ? nil : { read, left in savePlace(d.url, read, left) })
        }
        .pdfPage($pdf)
        .task(id: "\(model.space ?? "")|\(store.snapshot.loadedAt)") { readTextbook() }
        .alert("Rename the pin", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName).accessibilityIdentifier("browser-pin-name")
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Rename") { renamePin() }.accessibilityIdentifier("browser-pin-rename-ok")
        }
        .alert(noting.map { note(for: $0.url) == nil ? "Add a note" : "Edit the note" } ?? "Note", isPresented: Binding(get: { noting != nil }, set: { if !$0 { noting = nil } })) {
            TextField("A short note", text: $noteWords).accessibilityIdentifier("browser-pin-note-words")
            Button("Cancel", role: .cancel) { noting = nil }
            Button("Save") { saveNote() }.accessibilityIdentifier("browser-pin-note-ok")
        } message: { Text("It shows under the pin, on the laptop too.") }
    }

    /// the space's coursebook chapters, read off the main thread
    private func readTextbook() {
        let sp = model.space ?? ""
        guard !sp.isEmpty, let w = store.workstream(sp) else { textbook = []; guides = []; return }
        let root = store.folder, folder = w.folder
        Task {
            let chs = await Task.detached(priority: .utility) { EconBooks.chapters(EconBooks.books(root: root, folder: folder)) }.value
            if (model.space ?? "") == sp { textbook = chs }
        }
        // the laptop's Unit guides in a class space (Dec 13 2026): one menu instead of a pinned page per unit
        Task {
            let v = try? await MailService.shared.call("driveGuides", [("id", .string(sp))])
            let got = UnitGuide.list(v)
            if (model.space ?? "") == sp { guides = got }
        }
    }

    private func reload() {
        lists = BrowserLists.read(store.folder)
        if model.space == nil { model.space = nowSpace ?? spaces.first ?? "" }
        let link = DeviceLinkService.shared
        let next = AwayTabs(laptop: link.laptop(), sent: link.sentHere())
        if next.laptop?.tabsAt != away.laptop?.tabsAt { closing = [] }
        away = next
        // a page sent here in the last ten minutes opens once, saying where it came from
        if let s = link.takeFreshSend() {
            open(s.send.url)
            store.toast = .init(message: "A tab from your \(s.from.device)")
        }
    }

    // MARK: spaces

    private var subjects: [Workstream] { store.snapshot.workstreams.values.filter { !$0.parked && !$0.finished }.sorted { $0.name < $1.name } }
    /// the timetable's classes as he arranged them on the laptop (renamed, moved, hidden; projects and his own spaces added)
    private var arranged: [(id: String, name: String)] {
        let base: [String] = WebLists.spaces(AppServices.calendar.timetable, subjects.map { (id: $0.id, name: $0.name, isClass: $0.folder.hasPrefix("classes/")) })
        return WebLists.arrange(base, lists.spacePrefs, subjects: Set(subjects.map(\.id)))
    }
    private var spaces: [String] { arranged.map(\.id) }
    /// the class on now, by the timetable
    private var nowSpace: String? {
        guard let tt = AppServices.calendar.timetable else { return nil }
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let now = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        guard let p = tt.periods(from: store.today, through: store.today).first(where: { $0.slot.start <= now && now < $0.slot.end }) else { return nil }
        return WebLists.subjectOf(p.slot.title, subjects.map { (id: $0.id, name: $0.name) }).flatMap { spaces.contains($0) ? $0 : nil }
    }
    private func name(_ id: String) -> String {
        if id.isEmpty { return "Everything else" }
        if let n = arranged.first(where: { $0.id == id })?.name, !n.isEmpty { return n }
        return store.workstream(id)?.name ?? id
    }

    // MARK: the bar

    private var bookmarked: Bool { lists.bookmarks.contains { $0.url == model.address } }

    private var bar: some View {
        HStack(spacing: 10) {
            Button { model.web.goBack(); model.showStart = false } label: { Image(systemName: "chevron.left") }
                .disabled(!model.canBack).accessibilityLabel("Back")
            Button { model.web.goForward(); model.showStart = false } label: { Image(systemName: "chevron.right") }
                .disabled(!model.canForward).accessibilityLabel("Forward")
            Button { model.showStart.toggle() } label: { Image(systemName: model.showStart ? "square.grid.2x2.fill" : "square.grid.2x2") }
                .disabled(model.address.isEmpty).accessibilityLabel("Start page").accessibilityIdentifier("browser-start")
            // (on the iPhone only beside the start page: the address needs the room while a page is open)
            if !laptopTabs.isEmpty && (size == .regular || model.showStart) { laptopButton }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search Google or type an address", text: $typed)
                    .textFieldStyle(.plain).submitLabel(.go).autocorrectionDisabled().textInputAutocapitalization(.never).keyboardType(.webSearch)
                    .focused($barFocused)
                    .onSubmit { model.go(typed) }
                    .accessibilityIdentifier("browser-address")
                if !model.showStart && model.progress < 1 {
                    Button { model.web.stopLoading() } label: { Image(systemName: "xmark") }.accessibilityLabel("Stop")
                } else if !model.showStart {
                    Button { model.web.reload() } label: { Image(systemName: "arrow.clockwise") }.accessibilityLabel("Reload")
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            if !model.showStart && !model.address.isEmpty {
                if Quizlet.isSet(model.address) { quizletMenu }
                // Reader: the page's words alone (an open book, as on the laptop; flashcards are the stacked cards)
                Button { Task { await openReader() } } label: { Image(systemName: "book") }
                    .accessibilityLabel("Reader").accessibilityIdentifier("browser-reader-btn")
                Button { setBookmark(!bookmarked) } label: { Image(systemName: bookmarked ? "star.fill" : "star").foregroundStyle(bookmarked ? Theme.key : Kit.ink) }
                    .accessibilityLabel(bookmarked ? "Remove bookmark" : "Bookmark").accessibilityIdentifier("browser-star")
                if size == .regular, Watching.isWeb(model.address) {
                    Button { model.startWatching(store) } label: { Image(systemName: "play.tv") }
                        .accessibilityLabel("Watching mode").accessibilityIdentifier("browser-watch")
                }
                pageMenu
            }
        }
        // the bar's signs are ink; colour is for what is on (the star)
        .tint(Kit.ink)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background { keys }
    }

    /// (Dec 15 2026) the keys a browser has: ⌘L the address, ⌘R reload, ⌘[ and ⌘] back and forward (⌘F is the find bar's own)
    private var keys: some View {
        ZStack {
            Button("Address") { barFocused = true }.keyboardShortcut("l")
            Button("Reload") { if !model.showStart { model.web.reload() } }.keyboardShortcut("r")
            Button("Back") { if model.canBack { model.web.goBack(); model.showStart = false } }.keyboardShortcut("[")
            Button("Forward") { if model.canForward { model.web.goForward(); model.showStart = false } }.keyboardShortcut("]")
        }
        .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
    }

    /// (Dec 15 2026) the laptop's open tabs from any page, not only the start page: open one here or close it there
    private var laptopButton: some View {
        Button { closedNote = nil; laptopList = true } label: {
            HStack(spacing: 3) {
                Image(systemName: "laptopcomputer")
                Text("\(laptopTabs.count)").font(.caption.weight(.semibold)).monospacedDigit()
            }
        }
        .accessibilityLabel("Tabs on your laptop").accessibilityIdentifier("browser-laptop-tabs")
        .popover(isPresented: $laptopList) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Open on your \(away.laptop?.device ?? "laptop")").font(.headline)
                        if let at = away.laptop?.tabsAt { Text(DeviceLink.ago(at)).font(.caption).foregroundStyle(.secondary) }
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(laptopTabs.enumerated()), id: \.element.url) { i, r in
                            if i > 0 { rowLine }
                            awayRow(r, id: "browser-laptop-list-\(i)") { laptopList = false }
                        }
                    }
                    .kitSurface()
                    if laptopTabs.isEmpty { Text("Nothing open there now.").font(.callout).foregroundStyle(.secondary) }
                    if let n = closedNote { Text(n).font(.footnote).foregroundStyle(.secondary) }
                }
                .padding(14)
            }
            // as tall as its list, to 440 (a short one was half empty)
            .frame(minWidth: 360, idealWidth: 420, minHeight: 120, idealHeight: min(440, 74 + 55 * CGFloat(max(1, laptopTabs.count)) + (closedNote == nil ? 0 : 28)))
            .presentationCompactAdaptation(.sheet)
            .presentationDetents([.medium, .large])
        }
    }

    /// the laptop's tabs, less the ones closed from here a moment ago
    private var laptopTabs: [AwayTabs.Row] { away.rows.filter { $0.from == nil && !closing.contains($0.url) } }

    private func closeOnLaptop(_ url: String) {
        closing.insert(url)
        Task {
            let words = await DeviceLinkService.shared.closeLaptopTab(url: url)
            if laptopList { closedNote = words } else { store.toast = .init(message: words) }
        }
    }

    /// one page open on the laptop or sent from it: tap opens it here; ✕ closes the laptop's tab there
    private func awayRow(_ r: AwayTabs.Row, id: String, opened: @escaping () -> Void = {}) -> some View {
        HStack(spacing: 0) {
            Button { opened(); open(r.url) } label: {
                HStack(spacing: 10) {
                    Image(systemName: r.from == nil ? "laptopcomputer" : "paperplane").foregroundStyle(r.from == nil ? Kit.muted : Theme.accent).frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.title.isEmpty ? WebLists.site(r.url) : r.title).font(.subheadline).lineLimit(1)
                        Text(r.from.map { "Sent from your \($0) · \(WebLists.site(r.url))" } ?? WebLists.site(r.url))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(id)
            if r.from == nil {
                Button { closeOnLaptop(r.url) } label: {
                    Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(width: 40, height: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close on your laptop")
                .accessibilityIdentifier(id + "-close")
            }
        }
        .contextMenu {
            Button { opened(); open(r.url) } label: { Label("Open here", systemImage: "arrow.up.forward.square") }
            if r.from == nil { Button(role: .destructive) { closeOnLaptop(r.url) } label: { Label("Close on your laptop", systemImage: "xmark") } }
        }
    }

    private var pageMenu: some View {
        Menu {
            Button { Task { await keep() } } label: { Label("Read later", systemImage: "text.badge.plus") }
            Button { model.web.findInteraction?.presentFindNavigator(showingReplace: false) } label: { Label("Find on page", systemImage: "text.magnifyingglass") }
                .accessibilityIdentifier("browser-find")
            if Watching.isWeb(model.address) {
                Button { model.startWatching(store) } label: { Label("Watching mode", systemImage: "play.tv") }
                    .accessibilityIdentifier("browser-watch-menu")
            }
            Menu {
                ForEach(spaces, id: \.self) { id in
                    Button(name(id)) { pin(id) }
                }
                if lists.bookmarks.first(where: { $0.url == model.address })?.subject.isEmpty == false {
                    Button("Unpin", role: .destructive) { pin("") }
                }
            } label: { Label("Pin to a class", systemImage: "pin") }
            // translate in place, as the laptop's ⋯ does (Google's copy of the page at its own address; links stay translated)
            if WebLists.isTranslated(model.address) {
                Button { open(WebLists.originalURL(model.address)) } label: { Label("Show original", systemImage: "character.bubble") }
                    .accessibilityIdentifier("browser-original")
            }
            Menu {
                ForEach(WebLists.translateTo.indices, id: \.self) { i in
                    let lang: (String, String) = WebLists.translateTo[i]
                    Button(lang.1) { open(WebLists.translateURL(model.address, to: lang.0)) }
                }
            } label: { Label("Translate", systemImage: "character.bubble") }
                .accessibilityIdentifier("browser-translate")
            Button {
                let url = model.address, title = model.title
                Task { store.toast = .init(message: await DeviceLinkService.shared.sendTab(url: url, title: title)) }
            } label: { Label("Send to your laptop", systemImage: "laptopcomputer.and.arrow.down") }
                .accessibilityIdentifier("browser-send-laptop")
            // (Dec 16 2026, the laptop's Copy link and Copy as Markdown link) trackers taken off
            if !model.address.isEmpty {
                Button {
                    UIPasteboard.general.string = WebLists.cleanURL(model.address)
                    store.toast = .init(message: "Link copied, trackers taken off")
                } label: { Label("Copy link", systemImage: "link") }
                    .accessibilityIdentifier("browser-copy-link")
                Button {
                    UIPasteboard.general.string = WebLists.markdownLink(title: model.title, url: model.address)
                    store.toast = .init(message: "Markdown link copied")
                } label: { Label("Copy as Markdown link", systemImage: "text.badge.checkmark") }
                    .accessibilityIdentifier("browser-copy-md")
            }
            if let u = URL(string: WebLists.cleanURL(model.address)) {
                Button { PdfShare.present(u) } label: { Label("Share", systemImage: "square.and.arrow.up") }
                Button { UIApplication.shared.open(u) } label: { Label("Open in Safari", systemImage: "safari") }
            }
        } label: { Image(systemName: "ellipsis.circle") }
            .accessibilityLabel("Page actions").accessibilityIdentifier("browser-menu")
    }

    // MARK: a Quizlet set into flashcards (Dec 21 2026, the laptop's Copy to flashcards, nexus Web.tsx + webstudy.rs webQuizlet)

    private static let quizletLast = "browser.quizletSubject"

    /// the subjects a set can go into: the space shown first, then the one used last, then the rest by name (classes, if he has any)
    private var quizletOrder: [Workstream] {
        let classes = subjects.filter { $0.folder.hasPrefix("classes/") }
        let all = classes.isEmpty ? subjects : classes
        let first = model.space ?? "", last = UserDefaults.standard.string(forKey: Self.quizletLast) ?? ""
        func rank(_ w: Workstream) -> Int { w.id == first ? 0 : (w.id == last ? 1 : 2) }
        return all.sorted { (rank($0), $0.name) < (rank($1), $1.name) }
    }

    /// Copy to flashcards, on a Quizlet set's page: which subject's deck the set goes into (no Claude, no tokens)
    private var quizletMenu: some View {
        Menu {
            Section("Copy this set, word for word, into") {
                ForEach(quizletOrder, id: \.id) { w in
                    Button(w.name) { Task { await copySet(w.id) } }
                        .accessibilityIdentifier("browser-quizlet-to-\(w.id)")
                }
            }
        } label: {
            if size == .regular {
                Label("Copy to flashcards", systemImage: "rectangle.on.rectangle.angled")
            } else {
                Image(systemName: "rectangle.on.rectangle.angled")
            }
        }
        .disabled(copying)
        .accessibilityLabel("Copy to flashcards").accessibilityIdentifier("browser-quizlet")
    }

    /// The set's terms, as the page holds them, into `<subject>/study/decks/quizlet-<set id>.yaml`; the same set again adds only its
    /// new terms. The bar says how many went in, with Undo (the deck as it was, or gone when this copy made it).
    private func copySet(_ id: String) async {
        if copying { return }
        if let r = store.snapshot.readOnlyReason { store.toast = .init(message: r); return }
        guard let ws = store.workstream(id) else { return }
        copying = true
        defer { copying = false }
        let raw = (try? await model.web.evaluateJavaScript(Quizlet.termsJS)) as? String ?? ""
        let page = Quizlet.page(raw)
        if let e = page.error { store.toast = .init(message: "The set wasn't copied: the set couldn't be read: \(e)"); return }
        let url = page.url.isEmpty ? model.address : page.url
        let title = page.title.isEmpty ? model.title : page.title
        let root = store.folder, folder = ws.folder, day = store.today, sub = ws.name
        let rel = Quizlet.deckPath(folder: folder, key: Quizlet.setKey(url: url, title: Quizlet.setTitle(title)))
        let file = root.appendingPathComponent(rel)
        let before = (try? FolderAccess.read(file)) ?? ""
        do {
            let c = try await Task.detached(priority: .userInitiated) {
                try Quizlet.copy(page.terms, url: url, title: title, folder: folder, before: before, day: day)
            }.value
            UserDefaults.standard.set(id, forKey: Self.quizletLast)
            guard let text = c.text else {
                store.toast = .init(message: "\(sub) › \(c.deck) already has every term of this set")
                return
            }
            try FolderAccess.write(file, text)
            store.didWrite(touched: [rel])
            let s = c.added == 1 ? "" : "s"
            let had = c.skipped > 0 ? " (\(c.skipped) already there)" : ""
            store.toast = .init(message: "Copied \(c.added) term\(s) to \(sub) › \(c.deck)\(had)", action: .init(label: "Undo", testId: "browser-quizlet-undo") {
                undoCopy(rel, before: before, after: text)
            })
        } catch {
            store.toast = .init(message: "The set wasn't copied: \(error.localizedDescription)")
        }
    }

    /// A copy taken back: the deck as it was before (gone when the copy made it), unless it changed since
    private func undoCopy(_ rel: String, before: String, after: String) {
        let file = store.folder.appendingPathComponent(rel)
        guard (try? FolderAccess.read(file)) == after else { store.toast = .init(message: "The deck changed since, so the copy stays"); return }
        do {
            if before.isEmpty { try FileManager.default.removeItem(at: file) } else { try FolderAccess.write(file, before) }
            store.didWrite(touched: [rel])
            store.toast = .init(message: "Took the copied cards out again")
        } catch { store.toast = .init(message: "Couldn't take them out: \(error.localizedDescription)") }
    }

    // MARK: changes (the data folder's files, as the laptop writes them)

    private var nowMs: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    private func saveBookmarks(_ items: [WebLists.Bookmark], _ words: String) {
        if let r = store.snapshot.readOnlyReason { store.toast = .init(message: r); return }
        do {
            try FolderAccess.write(store.folder.appendingPathComponent(WebLists.bookmarksFile), WebLists.bookmarksText(items))
            store.didWrite(touched: [WebLists.bookmarksFile])
            lists.bookmarks = items
            store.toast = .init(message: words)
        } catch { store.toast = .init(message: "Couldn't save the bookmark: \(error.localizedDescription)") }
    }

    private func setBookmark(_ on: Bool) {
        let items = WebLists.toggled(lists.bookmarks, url: model.address, title: model.title, on: on, now: nowMs)
        saveBookmarks(items, on ? "Bookmarked" : "Bookmark removed")
    }

    private func pin(_ id: String) {
        let items = WebLists.pinned(lists.bookmarks, url: model.address, title: model.title, subject: id, now: nowMs)
        saveBookmarks(items, id.isEmpty ? "Unpinned" : "Pinned to \(name(id))")
    }

    private func keep() async {
        if let r = store.snapshot.readOnlyReason { store.toast = .init(message: r); return }
        let words = await model.pageWords()
        let url = model.address, title = model.title
        let root = store.folder
        let rel = lists.kept.first(where: { $0.url == url })?.file
            ?? WebLists.freeName(folder: WebLists.readLaterDir, title: title, url: url) { FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path) }
        do {
            try FolderAccess.write(root.appendingPathComponent(rel), WebLists.keptText(url: url, title: title, at: nowMs, text: words))
            store.didWrite(touched: [rel])
            lists = BrowserLists.read(root)
            store.toast = .init(message: "Kept to read later, words and all")
        } catch { store.toast = .init(message: "Couldn't keep it: \(error.localizedDescription)") }
    }

    private func openReader() async {
        let words = await model.pageWords()
        reading = ReaderDoc(title: model.title, url: model.address, text: words)
    }

    private func doneReading(_ k: WebLists.Kept) {
        try? FileManager.default.removeItem(at: store.folder.appendingPathComponent(k.file))
        store.didWrite(touched: [k.file])
        lists.kept.removeAll { $0.file == k.file }
    }

    /// minutes to read words, at 230 a minute (at least 1)
    private func minutes(_ text: String) -> Int {
        let n: Int = text.split(whereSeparator: { $0.isWhitespace }).count
        return max(1, n / 230)
    }

    private func open(_ url: String) { if let u = URL(string: url) { typed = url; model.open(u) } }

    // MARK: a YouTube video, with its pane (the laptop's Web tab does the same, so YouTube needn't be a screen of its own)

    private func watch(_ address: String) {
        // (in Watching mode the page itself is the player)
        if model.watching != nil { model.video = nil; return }
        guard YouTube.isVideo(address), model.video != address else {
            if !YouTube.isVideo(address) { model.video = nil }
            return
        }
        model.video = address
        // the page's own player stops: the video plays in the pane's player
        model.web.evaluateJavaScript("document.querySelectorAll('video').forEach(function(v){v.pause()})", completionHandler: nil)
        YouTubeModel.shared.start()
        YouTubeModel.shared.go(address)
    }

    private var videoPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Label("Video with its transcript", systemImage: "play.rectangle").font(.nx(.footnote, .semibold)).foregroundStyle(.secondary)
                Spacer()
                Button("Back to the page") { model.video = nil }
                    .font(.nx(.footnote, .semibold))
                    .accessibilityIdentifier("browser-video-close")
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            Divider()
            YouTubeView(embedded: true)
        }
        .background(Kit.page)
    }

    // MARK: the start page

    private var start: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // a new tab is for any place, not only the web (the iPad's tabs): the one box for Nexus (⌘K)
                Button { store.goAnywhere = true } label: {
                    Label("Open a place in Nexus…", systemImage: "square.grid.2x2")
                        .font(.nx(.subheadline)).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("browser-go-anywhere")
                spaceRow
                // (Dec 24 2026) shows come first in Everything else, and after his day and his pins in a class's space
                if (model.space ?? "").isEmpty { continueWatching }
                // (Dec 17 2026) his day from Nexus, read from what the app already holds: no extra reads, nothing on a timer
                if pieces.contains("next") { ClassCard(whereShown: "browser") }
                if pieces.contains("tasks") { tasksPiece }
                if pieces.contains("deadlines") { deadlinesPiece }
                pinnedGrid
                if model.space?.isEmpty == false { continueWatching }
                if pieces.contains("laptop"), !away.rows.filter({ !closing.contains($0.url) }).isEmpty { onLaptop }
                if pieces.contains("later"), !lists.kept.isEmpty { readLater }
                if !lists.bookmarks.isEmpty { bookmarkFolders }
                if !lists.highlights.isEmpty { highlightList }
                if lists.bookmarks.isEmpty && lists.kept.isEmpty {
                    Text("Bookmarks, the sites pinned to each class and pages kept to read later show here, the same as in the laptop's Nexus Browser.")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted)
                }
                addMenu
            }
            .padding(16)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
            // (the class card reads the school day Today and Home keep; read once here when neither has yet)
            .task(id: pieces.contains("next")) { if pieces.contains("next"), DayLibrary.shared.school == nil { await DayLibrary.shared.load(store) } }
        }
        .background(wallBackground.ignoresSafeArea())
    }

    private struct Piece: Hashable { let id: String; let name: String; let nexus: Bool }
    private static let pieceNames: [Piece] = [
        Piece(id: "next", name: "Class now or next", nexus: true), Piece(id: "tasks", name: "Today's tasks", nexus: true),
        Piece(id: "deadlines", name: "Deadlines coming up", nexus: true),
        Piece(id: "laptop", name: "On your laptop", nexus: false), Piece(id: "later", name: "Read later", nexus: false),
    ]
    private var pieces: Set<String> { Set(piecesRaw.split(separator: ",").map(String.init)) }
    private func setPiece(_ id: String, _ on: Bool) {
        var l = pieces
        if on { l.insert(id) } else { l.remove(id) }
        piecesRaw = l.sorted().joined(separator: ",")
    }

    /// "Add to this page": each piece with a tick; the space's background is set in the laptop's Edit spaces (it syncs here)
    private var addMenu: some View {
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
            .font(.nx(.subheadline))
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("browser-add-piece")
    }

    private func pieceHead(_ title: String, _ id: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.nx(.headline, .semibold))
            Spacer()
            Button { setPiece(id, false) } label: { Image(systemName: "xmark").font(.nx(.caption)) }
                .buttonStyle(.plain).foregroundStyle(Kit.muted)
                .accessibilityLabel("Take off this page")
                .accessibilityIdentifier("browser-piece-off-" + id)
        }
    }

    /// today's plan with the real task rows (tick, open, the menu), as Today shows them
    private var tasksPiece: some View {
        let left = store.planning.todayPlan.filter { !$0.done }
        return VStack(alignment: .leading, spacing: 6) {
            pieceHead("Today · \(left.count) left", "tasks")
            if left.isEmpty { Text("Nothing left today.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
            ForEach(left.prefix(5)) { t in TaskRow(task: t, day: store.today, compact: true) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("browser-piece-tasks")
    }

    private var deadlinesPiece: some View {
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
    private func pref(_ id: String) -> WebLists.SpacePref? { lists.spacePrefs.first { $0.id == id } }

    /// (Dec 16 2026) the space's new tab background, the laptop's web.css .wall-<id>: plain gradients drawn once, nothing to load
    @ViewBuilder private var wallBackground: some View {
        switch pref(model.space ?? "")?.wall ?? "" {
        case "tint": LinearGradient(colors: [Color.accentColor.opacity(0.2), .clear, Color.accentColor.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case "dusk": LinearGradient(colors: [hex(0xf59e0b).opacity(0.2), hex(0xec4899).opacity(0.16), hex(0x6366f1).opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case "sea": LinearGradient(colors: [hex(0x06b6d4).opacity(0.18), hex(0x3b82f6).opacity(0.16), hex(0x1e3a8a).opacity(0.14)], startPoint: .top, endPoint: .bottom)
        case "forest": LinearGradient(colors: [hex(0x84cc16).opacity(0.14), hex(0x10b981).opacity(0.16), hex(0x065f46).opacity(0.16)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case "sand": LinearGradient(colors: [hex(0xfde68a).opacity(0.3), hex(0xf5d0a9).opacity(0.24), hex(0xd6b48a).opacity(0.18)], startPoint: .top, endPoint: .bottom)
        default: Color.clear
        }
    }
    private func hex(_ v: UInt32) -> Color {
        let r: Double = Double((v >> 16) & 255) / 255
        let g: Double = Double((v >> 8) & 255) / 255
        let b: Double = Double(v & 255) / 255
        return Color(red: r, green: g, blue: b)
    }

    private var spaceRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(spaces + [""], id: \.self) { id in
                    let on = (model.space ?? "") == id
                    Button { model.space = id } label: {
                        HStack(spacing: 6) {
                            if id == nowSpace { Circle().fill(Theme.accent).frame(width: 7, height: 7) }
                            if let ic = pref(id)?.icon, !ic.isEmpty { Text(ic).font(.nx(.subheadline)) }
                            Text(name(id)).font(.nx(.subheadline, on ? .semibold : .regular))
                        }
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .foregroundStyle(on ? Kit.ink : Kit.muted)
                        .background(on ? Kit.selected : Kit.rests, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    // (Dec 17 2026, the laptop's pin dropped on a space's dot) a pinned site dragged onto another class's chip is pinned there
                    .overlay(Capsule().stroke(Color.accentColor, lineWidth: spaceDrop == id ? 2 : 0))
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

    private var pinnedHere: [WebLists.Bookmark] {
        let sp = model.space ?? ""
        return sp.isEmpty ? lists.bookmarks.filter { $0.subject.isEmpty || !spaces.contains($0.subject) }.prefix(12).map { $0 }
            : lists.bookmarks.filter { $0.subject == sp }
    }

    private var pinnedGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text((model.space ?? "").isEmpty ? "Sites" : "Pinned to \(name(model.space ?? ""))").font(.nx(.headline, .semibold))
                    .accessibilityIdentifier("browser-start-page")
                    // (Dec 17 2026) a pin folder dropped here comes out of the folder it was in, first among the pins
                    .dropDestination(for: String.self) { items, _ in
                        guard let f = items.compactMap(Self.draggedFolder).first, !(model.space ?? "").isEmpty else { return false }
                        moveFolder(f, to: "", before: pinnedHere.first(where: { !Self.isIn($0, f) })?.url)
                        return true
                    }
                Spacer(minLength: 0)
            }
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
            if pinnedHere.isEmpty {
                Text("Nothing pinned here yet: open a page, then ⋯ › Pin to a class.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            } else {
                // (Dec 14 2026) the laptop's folders of pinned sites: loose ones as tiles, each folder folded until tapped open
                let groups = (model.space ?? "").isEmpty ? (loose: pinnedHere, folders: [WebLists.PinFolder]()) : WebLists.pinFolders(pinnedHere)
                if !groups.loose.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        ForEach(Array(groups.loose.enumerated()), id: \.element.url) { i, b in
                            pinTile(b).accessibilityIdentifier("browser-pinned-\(i)")
                        }
                    }
                }
                ForEach(groups.folders) { f in
                    folderBlock(f, all: groups.folders)
                }
            }
        }
    }

    private func classTool(_ words: String, _ icon: String) -> some View {
        Label(words, systemImage: icon).labelStyle(.titleAndIcon).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
            .padding(.horizontal, 12).frame(minHeight: 34)
            .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
    }

    /// a folder of pinned sites: its name (tap: open or fold), ⋯ with what it can do (the same in its hold menu), its sites when open.
    /// (Dec 17 2026: a DisclosureGroup's label took no hold menu, so the head is drawn here; his "I can't drag around folders within
    /// pin or move them out of pin": the name drags onto another folder, before it, or onto the heading, out of its folder)
    private func folderBlock(_ f: WebLists.PinFolder, all: [WebLists.PinFolder]) -> some View {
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
                    Image(systemName: "ellipsis.circle").foregroundStyle(Kit.muted).frame(width: 32, height: 32).contentShape(Rectangle())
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
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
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
    private func folderMenu(_ f: WebLists.PinFolder, all: [WebLists.PinFolder]) -> some View {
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
    private func afterNext(_ i: Int, _ all: [WebLists.PinFolder]) -> String? {
        let k: Int = i + 2
        return k < all.count ? firstOf(all[k].name) : nil
    }

    /// the first of this space's pins in folder `f` (the bookmarks file's order)
    private func firstOf(_ f: String) -> String? { pinnedHere.first(where: { Self.isIn($0, f) })?.url }

    private func moveFolder(_ f: String, to: String, before: String?) {
        let sp = model.space ?? ""
        guard !sp.isEmpty else { return }
        let items = WebLists.movedFolder(lists.bookmarks, subject: sp, folder: f, to: to, before: before)
        guard items != lists.bookmarks else { return }
        let name = f.components(separatedBy: WebLists.folderSep).last ?? f
        saveBookmarks(items, to.isEmpty ? "Moved \(name)" : "Moved \(name) into \(to)")
        if !to.isEmpty { openFolders.insert(to.components(separatedBy: WebLists.folderSep)[0]) }
    }

    /// the folder's sites off the pins (they stay bookmarks, in their folder); Undo pins them back
    private func unpinFolder(_ f: String) {
        let sp = model.space ?? ""
        guard !sp.isEmpty else { return }
        let was = lists.bookmarks
        saveBookmarks(WebLists.unpinnedFolder(was, subject: sp, folder: f), "\(f) taken off the pins")
        guard store.snapshot.readOnlyReason == nil else { return }
        store.toast?.action = NexusStore.ToastAction(label: "Undo", testId: "toast-undo-action") { saveBookmarks(was, "Pinned again") }
    }

    private func pinTile(_ b: WebLists.Bookmark) -> some View {
        Button { open(b.url) } label: {
            HStack(spacing: 8) {
                Text(String(WebLists.site(b.url).prefix(1)).uppercased())
                    .font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).frame(width: 32, height: 32)
                    .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(b.name).font(.nx(.subheadline)).lineLimit(1)
                    // (Dec 21 2026) his note on the pin, in place of its site
                    if let n = note(for: b.url) {
                        Label(n.note, systemImage: "pencil.line").labelStyle(.titleAndIcon).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2)
                            .accessibilityIdentifier("browser-pin-note")
                    } else {
                        Text(WebLists.site(b.url)).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            // tiles of one row are one height (a note takes two lines)
            .frame(maxWidth: .infinity, minHeight: 60, maxHeight: .infinity, alignment: .leading)
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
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
    private func movePin(_ url: String, to sp: String) {
        let was = lists.bookmarks
        guard let b = was.first(where: { $0.url == url }) else { return }
        saveBookmarks(WebLists.pinned(was, url: url, title: b.title, subject: sp, now: nowMs), "Pinned to \(name(sp)) now")
        guard store.snapshot.readOnlyReason == nil else { return }
        store.toast?.action = NexusStore.ToastAction(label: "Undo", testId: "toast-undo-action") { saveBookmarks(was, "Back where it was") }
    }

    /// a pin's note (by its address)
    private func note(for url: String) -> WebLists.TabNote? { lists.notes.first { $0.url == url } }

    private func saveNote() {
        guard let b = noting else { return }
        noting = nil
        setNote(b, noteWords)
    }

    /// a pin's note kept, changed or taken away (Undo puts the old one back)
    private func setNote(_ b: WebLists.Bookmark, _ words: String) {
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

    private func renamePin() {
        guard let b = renaming else { return }
        renaming = nil
        let items = WebLists.renamed(lists.bookmarks, url: b.url, title: newName)
        if items != lists.bookmarks { saveBookmarks(items, "Renamed") }
    }

    /// his place in a Read later page, on its bookmark line (quietly: no toast for a place)
    private func savePlace(_ url: String, _ read: Double, _ left: Int) {
        guard store.snapshot.readOnlyReason == nil else { return }
        let items = WebLists.placed(lists.bookmarks, url: url, read: read, left: left)
        guard items != lists.bookmarks else { return }
        do {
            try FolderAccess.write(store.folder.appendingPathComponent(WebLists.bookmarksFile), WebLists.bookmarksText(items))
            store.didWrite(touched: [WebLists.bookmarksFile])
            lists.bookmarks = items
        } catch {}
    }

    private func unpinTile(_ b: WebLists.Bookmark) {
        let was = lists.bookmarks
        saveBookmarks(WebLists.pinned(was, url: b.url, title: b.name, subject: "", now: nowMs), "Taken off the pins")
        guard store.snapshot.readOnlyReason == nil else { return }
        store.toast?.action = NexusStore.ToastAction(label: "Undo", testId: "toast-undo-action") { saveBookmarks(was, "Pinned again") }
    }

    /// "On your laptop" (browser round 9, the laptop shows the same as "On your iPad"): a page it sent here first, then the
    /// tabs open there, three at a time with how many more
    private var onLaptop: some View {
        let rows = away.rows.filter { !closing.contains($0.url) }
        let shown = allAway ? rows : Array(rows.prefix(3))
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("On your laptop").font(.nx(.headline, .semibold))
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

    /// the hairline between two rows of one surface
    private var rowLine: some View { Kit.line.frame(height: 1).padding(.leading, 12) }

    private var readLater: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Read later").font(.nx(.headline, .semibold))
            VStack(spacing: 0) {
            ForEach(Array(lists.kept.prefix(8).enumerated()), id: \.element.id) { i, k in
                if i > 0 { rowLine }
                Button { reading = ReaderDoc(title: k.title, url: k.url, text: k.text, kept: k) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(k.title.isEmpty ? WebLists.site(k.url) : k.title).font(.nx(.subheadline)).lineLimit(1)
                        Text("\(WebLists.site(k.url)) · \(lists.bookmarks.first { $0.url == k.url }?.placeWords ?? "\(minutes(k.text)) min read")")
                            .font(.nx(.caption)).foregroundStyle(Kit.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("browser-later-row")
            }
            }
            .kitSurface()
        }
    }

    private var bookmarkFolders: some View {
        let folders = Dictionary(grouping: lists.bookmarks, by: { $0.folder.isEmpty ? "Bookmarks" : $0.folder })
        let names = folders.keys.sorted { a, b in a == "Bookmarks" ? true : b == "Bookmarks" ? false : a < b }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Bookmarks").font(.nx(.headline, .semibold))
            ForEach(names, id: \.self) { f in
                DisclosureGroup {
                    ForEach(folders[f] ?? []) { b in
                        Button { open(b.url) } label: {
                            HStack {
                                Text(b.name).lineLimit(1)
                                Spacer()
                                Text(WebLists.site(b.url)).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.vertical, 3)
                    }
                } label: {
                    Text("\(f)  \(folders[f]?.count ?? 0)").font(.nx(.subheadline))
                        .accessibilityIdentifier("browser-folder-\(f)")
                }
            }
        }
        .tint(Kit.muted)
        .padding(14)
        .kitSurface()
    }

    private var highlightList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Highlights").font(.nx(.headline, .semibold))
            ForEach(lists.highlights.prefix(6)) { h in
                Button { open(h.url) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("“\(h.text)”").font(.nx(.subheadline)).lineLimit(3).multilineTextAlignment(.leading)
                        Text(h.title.isEmpty ? WebLists.site(h.url) : h.title).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Kit.warnWash, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// What other devices have open or sent here, for the Browser's start page (NexusCore DeviceFile, browser round 9).
struct AwayTabs {
    var laptop: DeviceInfo?
    var sent: [(from: DeviceInfo, send: DeviceSend)] = []
    struct Row { var url: String; var title: String; var from: String? }
    /// the pages sent here first (by whom), then the laptop's tabs not already among them
    var rows: [Row] {
        var out: [Row] = sent.map { Row(url: $0.send.url, title: $0.send.title, from: $0.from.device) }
        for t in laptop?.tabs ?? [] where !out.contains(where: { $0.url == t.url }) { out.append(Row(url: t.url, title: t.title, from: nil)) }
        return out
    }
    var isEmpty: Bool { sent.isEmpty && (laptop?.tabs.isEmpty ?? true) }
}

/// One of a class's unit guides as the laptop's drive.rs `driveGuides` lists them ({guides: [{unit, name, title, link}]}),
/// by unit: "Unit 9 · Employment and Inflation"
struct UnitGuide: Equatable {
    let unit: Int
    let title: String
    let link: String
    var label: String { title.isEmpty ? "Unit \(unit)" : "Unit \(unit) · \(title)" }
    static func list(_ v: JSONValue?) -> [UnitGuide] {
        (v?["guides"]?.array ?? []).compactMap { g in
            guard let link = g["link"]?.string, !link.isEmpty, let u = g["unit"]?.number else { return nil }
            return UnitGuide(unit: Int(u), title: g["title"]?.string ?? "", link: link)
        }
    }
}

import SwiftUI
import WebKit
import NexusCore

/// The Browser on the iPad and iPhone: the laptop's Nexus Browser lists (nexus desktop/src/web/, docs/guide.md "Web tabs"), on
/// the same files (NexusCore WebLists): his class spaces with the sites pinned to each (the class on now first), bookmarks by
/// folder, Read later (the words kept, readable offline) and his highlights. A page opens in the web view here; the star
/// bookmarks it, ⋯ keeps it to read later or pins it to a class's space. What he browses (history) stays on each device.
/// The new tab is BrowserStart.swift, the library BrowserLibrary.swift, this device's history BrowserHistory.swift.
/// `-NexusTestBrowser` opens a small page for any address instead of the web (TestHooks.browserFiles).
@MainActor @Observable
final class BrowserModel {
    /// the page of a window without tabs; on the iPhone the tab in front (PhoneWebTabs, Dec 29 2026)
    static var shared: BrowserModel { Device.isPhone ? PhoneWebTabs.shared.page : lone }
    private static let lone = BrowserModel()
    static let test = ProcessInfo.processInfo.arguments.contains("-NexusTestBrowser")
    /// a page of the library to open on (a notice about several pages: Page alerts)
    var wantLibrary: BrowserLibrary.Page?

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
        let all = Device.isPhone ? PhoneWebTabs.shared.ids.compactMap { byTab[$0] } : [lone] + byTab.values
        return all.filter { !$0.showStart && !$0.address.isEmpty }.map { DeviceTab(url: $0.address, title: $0.title) }
    }
    /// A page asked for from elsewhere in Nexus: in the tab he is in, and on the iPhone never over the page he is on.
    static func bring(_ url: URL, in tab: UUID?) {
        if Device.isPhone { PhoneWebTabs.shared.open(url) } else { page(tab).open(url) }
    }
    /// The start page on a subject's sites, asked for from its page
    static func bringStart(_ space: String, in tab: UUID?) {
        if Device.isPhone { PhoneWebTabs.shared.start(space: space); return }
        page(tab).space = space
        page(tab).showStart = true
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
        if Device.isPhone && !Self.test && !address.isEmpty { resumeState = w.interactionState }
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
    /// the iPhone: a sleeping page with the pages before it (Back on a tab's first page leaves the Browser there)
    @ObservationIgnored private var resumeState: Any?
    @ObservationIgnored private var ui: WebTabsDelegate?

    var showStart = true
    var address = ""
    var title = ""
    var canBack = false
    var canForward = false
    var progress = 1.0
    /// the page's own colour, for the strip behind the iPhone's clock
    private(set) var tone: UIColor?
    /// the space the start page shows (a workstream id; "" = Everything else)
    var space: String?
    /// a YouTube video open in the Browser: it shows with its transcript and description beside it (YouTubeView, Dec 12 2026)
    var video: String?
    /// (Dec 24 2026) Watching mode, on in this tab (WatchTab.swift): off by default, and never remembered for a site
    private(set) var watching: WatchTab?
    /// what this page is of a Coursera course he has (CourseraWatch keeps it), and how long its item has been in front of him
    var coursera: CourseraHere?
    @ObservationIgnored var stay = CourseraStay()
    @ObservationIgnored private var obs: [NSKeyValueObservation] = []
    @ObservationIgnored private var webView: WKWebView?

    /// the page if it is loaded; asking doesn't wake it
    var awakeWeb: WKWebView? { webView }
    /// the pages before this one in the tab, the nearest first
    var earlier: [WKBackForwardListItem] { (webView?.backForwardList.backList.suffix(12)).map { $0.reversed() } ?? [] }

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
        if let watching { w.navigationDelegate = watching } else { w.navigationDelegate = ui }
        let key = tab
        obs = [
            w.observe(\.url, options: [.new]) { w, _ in MainActor.assumeIsolated { BrowserModel.page(key).address = w.url?.absoluteString ?? "" } },
            w.observe(\.title, options: [.new]) { w, _ in MainActor.assumeIsolated { BrowserModel.page(key).title = w.title ?? "" } },
            w.observe(\.canGoBack, options: [.new]) { w, _ in MainActor.assumeIsolated { BrowserModel.page(key).canBack = w.canGoBack } },
            w.observe(\.canGoForward, options: [.new]) { w, _ in MainActor.assumeIsolated { BrowserModel.page(key).canForward = w.canGoForward } },
            w.observe(\.estimatedProgress, options: [.new]) { w, _ in MainActor.assumeIsolated { BrowserModel.page(key).progress = w.estimatedProgress } },
        ]
        if Device.isPhone {
            obs.append(w.observe(\.themeColor, options: [.new]) { w, _ in MainActor.assumeIsolated { BrowserModel.page(key).toned(w) } })
            obs.append(w.observe(\.underPageBackgroundColor, options: [.new]) { w, _ in MainActor.assumeIsolated { BrowserModel.page(key).toned(w) } })
        }
        webView = w
        touch()
        // a page that slept loads again where it was
        if let been = resumeState {
            resumeState = nil
            resumeURL = nil
            DispatchQueue.main.async { [weak w] in w?.interactionState = been }
        } else if let u = resumeURL {
            resumeURL = nil
            // (after this view update: loading changes what the bar shows)
            if !showStart { DispatchQueue.main.async { [weak self] in self?.open(u) } }
        }
        return w
    }

    private func toned(_ w: WKWebView) {
        let c: UIColor? = w.themeColor ?? w.underPageBackgroundColor
        if c != tone { tone = c }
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
        resumeState = nil
        canBack = false
        canForward = false
        progress = 1
        watching = to
    }

    /// `his`: Nexus starts this load for him, so it goes wherever its site sends it (else Watching mode decides on each step)
    func load(_ url: URL, adopt: Bool = false, his: Bool = true) {
        // (made first: a page that slept would load its old address over this one)
        resumeURL = nil
        resumeState = nil
        if his || Self.test { watching?.starting(adopt: adopt) }
        showStart = false
        address = url.absoluteString
        if Self.test && url.host == PagePassword.testHost {
            web.loadHTMLString(PagePassword.testPage, baseURL: url)
        } else if Self.test, let page = WatchTestSite.page(url) {
            web.loadHTMLString(page, baseURL: url)
        } else if Self.test && Quizlet.isSet(url.absoluteString) {
            web.loadHTMLString(Self.testQuizlet, baseURL: url)
        } else if Self.test && WebVoiceDemo.active {
            web.loadHTMLString(WebVoiceDemo.html, baseURL: url)
        } else if Self.test {
            let name = url.host ?? "page"
            web.loadHTMLString("<html><head><title>Test page on \(name)</title><meta name=viewport content='width=device-width'></head><body style='font:20px -apple-system;padding:24px'><h1>A page on \(name)</h1><p>Le Chatelier's principle: a system at equilibrium shifts to undo a change.</p><p><a href='nexustestapp://signin?code=1'>Back to the app</a></p>\(Self.testWords(name))<p style='position:absolute;top:0;right:24px'><a href='https://example.org/next'>Another page</a></p></body></html>", baseURL: url)
        } else {
            web.load(URLRequest(url: url))
        }
    }

    func go(_ typed: String) { if let u = WebLists.target(typed) { open(u) } }

    /// the page's words, for Reader and Read later: its main column as the laptop's Reader keeps it (headings, list items, quotes,
    /// pictures; ReaderText.articleJS), else its text as the page shows it
    func pageWords() async -> String {
        // a Coursera course's page is never read (NexusCore CourseraAddress)
        guard CourseraAddress.mayReadPage((web.url?.absoluteString) ?? address), CourseraAddress.mayReadPage(address) else { return "" }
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

    /// a test page's words; on long.… several screens of them, with a link that asks for a window of its own
    private static func testWords(_ host: String) -> String {
        guard host.hasPrefix("long") else { return testArticle }
        return "<p><a target='_blank' href='https://window.example/'>In a new window</a></p>" + String(repeating: testArticle, count: 6)
    }
    /// the test page's sections (Reader's Contents, where he stopped, Listen)
    static let testArticle = "<h2>Statement</h2>" + (1...4).map { "<p>When a system at equilibrium is disturbed (part \($0)), the position of equilibrium shifts to counteract the change, so that a new equilibrium is reached.</p>" }.joined()
        + "<ul><li>Concentration</li><li>Pressure</li></ul><blockquote>If a system at equilibrium is disturbed, it adjusts.</blockquote><h2>Effect of pressure</h2>"
        + (1...10).map { "<p>Raising the pressure (part \($0)) shifts the equilibrium towards the side with fewer moles of gas, so the system lowers the pressure again; lowering it does the opposite.</p>" }.joined()
}

/// The lists as the data folder has them now.
struct BrowserLists {
    /// as last read, for a new tab's first frame (each page still reads the files when it shows)
    @MainActor static var last = BrowserLists()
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

struct BrowserWeb: UIViewRepresentable {
    let web: WKWebView
    /// the iPhone: how much of the page's foot the bar covers (nil: nothing stands over it)
    var foot: CGFloat? = nil
    func makeUIView(context: Context) -> WebBox {
        let box = WebBox(web)
        box.foot = foot
        return box
    }
    func updateUIView(_ box: WebBox, context: Context) {
        box.foot = foot
        box.show(web)
        if foot != nil { PhoneWebTabs.shared.bar.follow(web) }
    }
}

/// Where a page's web view stands. The page is one view, but two of these can live for a moment: the Browser's column starts again and
/// the old one is updated once more on its way out. That one used to take the page back and leave with it, so the Browser stayed blank
/// (train 20, Dec 23 2026). So a box holds the page only while it is on screen: the one that comes on screen takes it, and one that
/// goes with it hands it to the box still there.
final class WebBox: UIView {
    private static let all = NSHashTable<WebBox>.weakObjects()
    /// (weak: a page that sleeps goes from memory)
    private weak var web: WKWebView?
    var foot: CGFloat? { didSet { if foot != oldValue { clearFoot() } } }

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
        clearFoot()
    }

    /// The page runs on under the iPhone's bar: its last lines scroll clear of it, and what a site fixes to its own foot stands above it.
    private func clearFoot() {
        guard let foot, let web, web.superview === self, let window else { return }
        let below = max(0, window.convert(bounds, from: self).maxY - (window.bounds.height - window.safeAreaInsets.bottom))
        let s = web.scrollView
        // (the scroll view adds the home bar's strip itself)
        let own = s.adjustedContentInset.bottom - s.contentInset.bottom
        let more = max(0, foot + below - own)
        if abs(s.contentInset.bottom - more) > 0.5 {
            s.contentInset.bottom = more
            s.verticalScrollIndicatorInsets.bottom = more
        }
        if #available(iOS 26.0, *) {
            let all = UIEdgeInsets(top: 0, left: 0, bottom: foot + below, right: 0)
            if web.obscuredContentInsets != all { web.obscuredContentInsets = all }
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        clearFoot()
    }

    private func take() {
        guard let web, web.superview !== self else { return }
        web.removeFromSuperview()
        web.frame = bounds
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(web)
        clearFoot()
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
        if Device.isPhone && model == nil {
            PhoneBrowser()
        } else {
            let m = model ?? BrowserModel.page(tab)
            BrowserPage(model: m).id(ObjectIdentifier(m))
        }
    }
}

struct BrowserPage: View {
    @Environment(NexusStore.self) var store
    @Environment(\.horizontalSizeClass) var size
    let model: BrowserModel
    @State var lists = BrowserLists.last
    @State var typed = ""
    @State var reading: ReaderDoc?
    /// the folders of pinned sites he opened (Dec 14 2026)
    @State var openFolders: Set<String> = []
    /// the pin folder a dragged folder is over
    @State var folderDrop: String?
    /// (Dec 17 2026, the polish pass) a pin being renamed (its hold menu's Rename…), the name typed, and the space chip a pin is over
    @State var renaming: WebLists.Bookmark?
    @State var newName = ""
    /// (Dec 21 2026) a pin whose note is being written (its hold menu's Add a note…), and the words typed
    @State var noting: WebLists.Bookmark?
    @State var noteWords = ""
    @State var spaceDrop: String?
    /// browser round 9: the laptop's open tabs and pages sent here (devices/<slug>.device), read when the folder changes
    @State var away = AwayTabs()
    @State var allAway = false
    /// (Dec 15 2026) laptop tabs closed from here: gone from the lists at once, until the laptop's own list comes back without them
    @State var closing: Set<String> = []
    @State private var laptopList = false
    /// the iPhone: the address is being typed (PhoneAddress)
    @State var editing = false
    /// the iPhone: how tall the voice strip stands over its bar
    @State var stripHeight: CGFloat = 0
    @Environment(\.dismiss) var dismiss
    /// (Dec 21 2026) a Quizlet set being copied into flashcards
    @State private var copying = false
    /// what the last close said, in the list itself (the toast sits behind the popover)
    @State private var closedNote: String?
    /// the coursebook's chapters in the space's class (EconBooks: Economics), and the chapter PDF opened from Textbook
    @State var textbook: [EconBooks.Chapter] = []
    @State var pdf: PdfOpen?
    /// the class's unit guides from his school Drive (the G14's drive.rs driveGuides through the hub), each opening here
    @State var guides: [UnitGuide] = []
    /// (Dec 17 2026, the laptop's Add to this page) the pieces he put on the start page: Nexus's (the class now or next,
    /// today's tasks, deadlines) and the browser's (the laptop's tabs, Read later); kept on this device
    @AppStorage("browser-start-pieces") var piecesRaw = "laptop,later"
    /// (Dec 23 2026) the library over the start page (History, Bookmarks, Highlights, Read later), on one of its pages
    @State var library: BrowserLibrary.Page?
    /// the start page's sites past the first two rows
    @State var allPins = false
    @Environment(\.selectScreen) var selectScreen
    @Environment(\.pushPage) var pushPage
    /// ⋯ › Strong password… (StrongPasswordSheet)
    @State private var makingPassword = false
    /// (Dec 27 2026) Tell me when this changes…: the page it is about
    @State private var alerting: PageAlertAsk?
    @FocusState private var barFocused: Bool

    private var padPage: some View {
        VStack(spacing: 0) {
            if let w = model.watching, !model.showStart { WatchBar(watch: w, model: model).background { keys } } else { bar }
            if model.progress < 1 && !model.showStart {
                ProgressView(value: model.progress).progressViewStyle(.linear).frame(height: 2).tint(.accentColor)
            } else { Divider() }
            if let c = model.coursera, !model.showStart {
                CourseraBar(model: model, here: c, open: { open($0) }, book: { b, page in if let p = b.path { pdf = PdfOpen(path: p, page: page) } })
                Divider()
            }
            ZStack {
                BrowserWeb(web: model.web)
                if model.video != nil && !model.showStart { videoPane }
                if let w = model.watching, w.countdown != nil, !model.showStart { NextEpisodeCard(watch: w) }
                if model.showStart {
                    // (Dec 17 2026, his "speed beats polish": no fade, the start page is there at once, as on the laptop)
                    start.background(Kit.page)
                }
                if let page = library { libraryPage(page) }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { WebVoiceStrip(model: model) }
        }
    }

    var body: some View {
        Group { if Device.isPhone { phonePage } else { padPage } }
        .modifier(RecordsVisits(model: model))
        .onChange(of: model.showStart) { _, start in if !start { library = nil } }
        // the list a notice's tap asks for
        .onChange(of: model.wantLibrary, initial: true) { _, want in
            guard let want else { return }
            model.wantLibrary = nil
            model.showStart = true
            library = want
        }
        .task(id: store.snapshot.loadedAt) { await PageAlertsModel.shared.load(store) }
        .sheet(item: $alerting) { PageAlertSheet(ask: $0) }
        .onAppear { WebVoice.shared.shown(model) }
        .onDisappear { WebVoice.shared.hidden(model) }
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
        .strongPassword(isPresented: $makingPassword, model: model)
        .modifier(CourseraWatch(model: model, covered: pdf != nil || reading != nil))
        .task(id: "\(model.space ?? "")|\(store.snapshot.loadedAt)") { readTextbook() }
        .alert("Rename the pin", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName).accessibilityIdentifier("browser-pin-name")
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Rename") { renamePin() }.accessibilityIdentifier("browser-pin-rename-ok")
        }
        .writtenAsk(noting.map { note(for: $0.url) == nil ? "Add a note" : "Edit the note" } ?? "Note",
                    isPresented: Binding(get: { noting != nil }, set: { if !$0 { noting = nil } }), text: $noteWords,
                    placeholder: "A short note", id: "browser-pin-note-words", message: "It shows under the pin, on the laptop too.",
                    save: "Save", saveId: "browser-pin-note-ok") { saveNote() }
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
        BrowserLists.last = lists
        if model.space == nil { model.space = nowSpace ?? whatsOn(at: Date()).map(\.id).first { spaces.contains($0) } ?? spaces.first ?? "" }
        let link = DeviceLinkService.shared
        let next = AwayTabs(laptop: link.laptop(), sent: link.sentHere())
        if next.laptop?.tabsAt != away.laptop?.tabsAt { closing = [] }
        away = next
        // a page sent here in the last ten minutes opens once, saying where it came from
        if let s = link.takeFreshSend() {
            if Device.isPhone, let u = URL(string: s.send.url) { PhoneWebTabs.shared.open(u) } else { open(s.send.url) }
            store.toast = .init(message: "A tab from your \(s.from.device)")
        }
    }

    // MARK: spaces

    var subjects: [Workstream] { store.snapshot.workstreams.values.filter { !$0.parked && !$0.finished }.sorted { $0.name < $1.name } }
    /// the timetable's classes as he arranged them on the laptop (renamed, moved, hidden; projects and his own spaces added)
    private var arranged: [(id: String, name: String)] {
        let base: [String] = WebLists.spaces(AppServices.calendar.timetable, subjects.map { (id: $0.id, name: $0.name, isClass: $0.folder.hasPrefix("classes/")) })
        return WebLists.arrange(base, lists.spacePrefs, subjects: Set(subjects.map(\.id)))
    }
    var spaces: [String] { arranged.map(\.id) }
    /// the class on now, by the timetable
    var nowSpace: String? {
        guard let tt = AppServices.calendar.timetable else { return nil }
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let now = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        guard let p = tt.periods(from: store.today, through: store.today).first(where: { $0.slot.start <= now && now < $0.slot.end }) else { return nil }
        return WebLists.subjectOf(p.slot.title, subjects.map { (id: $0.id, name: $0.name) }).flatMap { spaces.contains($0) ? $0 : nil }
    }
    func name(_ id: String) -> String {
        if id.isEmpty { return "Everything else" }
        if let n = arranged.first(where: { $0.id == id })?.name, !n.isEmpty { return n }
        return store.workstream(id)?.name ?? id
    }

    // MARK: the bar

    var bookmarked: Bool { lists.bookmarks.contains { $0.url == model.address } }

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
                // (not on a Coursera course's page: Nexus never reads those)
                if CourseraAddress.mayReadPage(model.address) {
                    Button { Task { await openReader() } } label: { Image(systemName: "book") }
                        .accessibilityLabel("Reader").accessibilityIdentifier("browser-reader-btn")
                }
                Button { setBookmark(!bookmarked) } label: { Image(systemName: bookmarked ? "star.fill" : "star").foregroundStyle(bookmarked ? Theme.key : Kit.ink) }
                    .accessibilityLabel(bookmarked ? "Remove bookmark" : "Bookmark").accessibilityIdentifier("browser-star")
                if size == .regular, Watching.isWeb(model.address) {
                    Button { model.startWatching(store) } label: { Image(systemName: "play.tv") }
                        .accessibilityLabel("Watching mode").accessibilityIdentifier("browser-watch")
                }
            }
            // (on the iPhone with a page open it is the first thing in ⋯: the address needs the room)
            if size == .regular || model.showStart { voiceButton }
            if !model.showStart && !model.address.isEmpty { pageMenu }
        }
        // the bar's signs are ink; colour is for what is on (the star)
        .tint(Kit.ink)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background { keys }
    }

    /// (Dec 15 2026) the keys a browser has: ⌘L the address, ⌘R reload, ⌘[ and ⌘] back and forward (⌘F is the find bar's own)
    var keys: some View {
        ZStack {
            Button("Address") { if Device.isPhone { editing = true } else { barFocused = true } }.keyboardShortcut("l")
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
    func awayRow(_ r: AwayTabs.Row, id: String, opened: @escaping () -> Void = {}) -> some View {
        AwayRow(row: r, id: id, open: { opened(); open(r.url) }, close: { closeOnLaptop(r.url) })
    }

    /// (Dec 23 2026) voice that acts while he is still speaking (WebVoice)
    private var voiceButton: some View {
        let on = WebVoice.shared.on
        return Button { WebVoice.shared.toggle(model) } label: { Image(systemName: on ? "mic.fill" : "mic") }
            .tint(on ? Color.red : Color.accentColor)
            .accessibilityLabel(on ? "Stop listening" : "Use the Browser by voice").accessibilityIdentifier("browser-voice")
    }

    private var pageMenu: some View {
        Menu { pageItems } label: { Image(systemName: "ellipsis.circle") }
            .accessibilityLabel("Page actions").accessibilityIdentifier("browser-menu")
    }

    /// what ⋯ holds for a page; the iPhone's ⋯ has the same in an order of its own (PhoneBrowserBar)
    @ViewBuilder var pageItems: some View {
        voiceItem
        keepItems
        passwordItem
        watchItem
        pinItem
        translateItems
        sendItem
        linkItems
    }
    @ViewBuilder var voiceItem: some View {
        if size != .regular || Device.isPhone {
            Button { WebVoice.shared.toggle(model) } label: {
                Label(WebVoice.shared.on ? "Stop listening" : "Use by voice", systemImage: WebVoice.shared.on ? "mic.slash" : "mic")
            }
            .accessibilityIdentifier("browser-voice-menu")
        }
    }
    @ViewBuilder var keepItems: some View {
        Button { Task { await keep() } } label: { Label("Read later", systemImage: "text.badge.plus") }
            if PageAlertsModel.shared.able {
                Button { alerting = PageAlertAsk(url: WebLists.originalURL(model.address), title: model.title) } label: { Label("Tell me when this changes…", systemImage: "bell") }
                    .accessibilityIdentifier("browser-page-alert")
            }
        Button { model.web.findInteraction?.presentFindNavigator(showingReplace: false) } label: { Label("Find on page", systemImage: "text.magnifyingglass") }
            .accessibilityIdentifier("browser-find")
    }
    @ViewBuilder var passwordItem: some View {
        Button { makingPassword = true } label: { Label("Strong password…", systemImage: "key") }
            .accessibilityIdentifier("browser-strong-password")
    }
    @ViewBuilder var watchItem: some View {
        if Watching.isWeb(model.address) {
            Button { model.startWatching(store) } label: { Label("Watching mode", systemImage: "play.tv") }
                .accessibilityIdentifier("browser-watch-menu")
        }
    }
    @ViewBuilder var pinItem: some View {
        Menu {
            ForEach(spaces, id: \.self) { id in
                Button(name(id)) { pin(id) }
            }
            if lists.bookmarks.first(where: { $0.url == model.address })?.subject.isEmpty == false {
                Button("Unpin", role: .destructive) { pin("") }
            }
        } label: { Label("Pin to a class", systemImage: "pin") }
    }
    @ViewBuilder var translateItems: some View {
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
    }
    @ViewBuilder var sendItem: some View {
        Button {
            let url = model.address, title = model.title
            Task { store.toast = .init(message: await DeviceLinkService.shared.sendTab(url: url, title: title)) }
        } label: { Label("Send to your laptop", systemImage: "laptopcomputer.and.arrow.down") }
            .accessibilityIdentifier("browser-send-laptop")
    }
    @ViewBuilder var linkItems: some View {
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
            // (on the iPhone Share is in the menu's top row)
            if !Device.isPhone { Button { PdfShare.present(u) } label: { Label("Share", systemImage: "square.and.arrow.up") } }
            Button { UIApplication.shared.open(u) } label: { Label("Open in Safari", systemImage: "safari") }
        }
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
    var quizletMenu: some View {
        Menu {
            Section("Copy this set, word for word, into") {
                ForEach(quizletOrder, id: \.id) { w in
                    Button(w.name) { Task { await copySet(w.id) } }
                        .accessibilityIdentifier("browser-quizlet-to-\(w.id)")
                }
            }
        } label: {
            if size == .regular || Device.isPhone {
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

    var nowMs: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    func saveBookmarks(_ items: [WebLists.Bookmark], _ words: String) {
        if let r = store.snapshot.readOnlyReason { store.toast = .init(message: r); return }
        do {
            try FolderAccess.write(store.folder.appendingPathComponent(WebLists.bookmarksFile), WebLists.bookmarksText(items))
            store.didWrite(touched: [WebLists.bookmarksFile])
            lists.bookmarks = items
            store.toast = .init(message: words)
        } catch { store.toast = .init(message: "Couldn't save the bookmark: \(error.localizedDescription)") }
    }

    func setBookmark(_ on: Bool) {
        let items = WebLists.toggled(lists.bookmarks, url: model.address, title: model.title, on: on, now: nowMs)
        saveBookmarks(items, on ? "Bookmarked" : "Bookmark removed")
    }

    private func pin(_ id: String) {
        let items = WebLists.pinned(lists.bookmarks, url: model.address, title: model.title, subject: id, now: nowMs)
        saveBookmarks(items, id.isEmpty ? "Unpinned" : "Pinned to \(name(id))")
    }

    private func keep() async {
        if let r = store.snapshot.readOnlyReason { store.toast = .init(message: r); return }
        let may = CourseraAddress.mayReadPage(model.address)
        let words = await model.pageWords()
        let url = model.address, title = model.title
        let root = store.folder
        let rel = lists.kept.first(where: { $0.url == url })?.file
            ?? WebLists.freeName(folder: WebLists.readLaterDir, title: title, url: url) { FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path) }
        do {
            try FolderAccess.write(root.appendingPathComponent(rel), WebLists.keptText(url: url, title: title, at: nowMs, text: words))
            store.didWrite(touched: [rel])
            lists = BrowserLists.read(root)
            store.toast = .init(message: may ? "Kept to read later, words and all" : "Kept to read later, its address only")
        } catch { store.toast = .init(message: "Couldn't keep it: \(error.localizedDescription)") }
    }

    func openReader() async {
        guard CourseraAddress.mayReadPage(model.address) else { store.toast = .init(message: CourseraAddress.wholeWords); return }
        let words = await model.pageWords()
        reading = ReaderDoc(title: model.title, url: model.address, text: words)
    }

    private func doneReading(_ k: WebLists.Kept) {
        try? FileManager.default.removeItem(at: store.folder.appendingPathComponent(k.file))
        store.didWrite(touched: [k.file])
        lists.kept.removeAll { $0.file == k.file }
    }

    func open(_ url: String) { if let u = URL(string: url) { typed = url; model.open(u) } }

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

    var videoPane: some View {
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
}

/// One page open on the laptop or sent from it (the start page, the laptop's list, the iPhone's tabs page): tap opens it here; ✕
/// closes the laptop's tab there.
struct AwayRow: View {
    let row: AwayTabs.Row
    let id: String
    let open: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: open) {
                HStack(spacing: 10) {
                    Image(systemName: row.from == nil ? "laptopcomputer" : "paperplane").foregroundStyle(row.from == nil ? Kit.muted : Theme.accent).frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title.isEmpty ? WebLists.site(row.url) : row.title).font(.subheadline).lineLimit(1)
                        Text(row.from.map { "Sent from your \($0) · \(WebLists.site(row.url))" } ?? WebLists.site(row.url))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(id)
            if row.from == nil {
                Button(action: close) {
                    Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(width: 40, height: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close on your laptop")
                .accessibilityIdentifier(id + "-close")
            }
        }
        .contextMenu {
            Button(action: open) { Label("Open here", systemImage: "arrow.up.forward.square") }
            if row.from == nil { Button(role: .destructive, action: close) { Label("Close on your laptop", systemImage: "xmark") } }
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

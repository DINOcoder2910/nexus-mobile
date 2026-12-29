import SwiftUI
import WebKit
import NexusCore

/// The iPhone Browser's tabs (Dec 29 2026, his "no way to quickly switch between tabs"; the iPad's are the window's own, NexusTabs).
/// Each is a page of BrowserModel, asleep past awakeMax; this keeps their order, the one in front, and their pictures. They come back
/// after the app was closed: one small file in the app's support folder on this iPhone, never in the data folder. A tab's Watching
/// mode is not kept.
@MainActor @Observable
final class PhoneWebTabs {
    static let shared = PhoneWebTabs()

    private(set) var ids: [UUID]
    private(set) var active: UUID
    /// the tabs page is open
    var listing = false
    /// the tabs page shows the laptop's side
    var laptopSide = false
    private(set) var pictures: [UUID: UIImage] = [:]
    /// the bar at the foot, small while he reads down
    let bar = PhoneBarState()

    @ObservationIgnored private var used: [UUID]
    @ObservationIgnored private var written: PhoneTabs.Kept?
    @ObservationIgnored private var writing: Task<Void, Never>?
    @ObservationIgnored private let file: URL

    private init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("browser", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        file = dir.appendingPathComponent(BrowserModel.test ? "phone-tabs-test.json" : "phone-tabs.json")
        // (a UI test starts with one start page, unless it looks at what comes back)
        if BrowserModel.test, !ProcessInfo.processInfo.arguments.contains("-NexusTestKeepTabs") { try? FileManager.default.removeItem(at: file) }
        let kept = PhoneTabs.kept(try? Data(contentsOf: file)) ?? {
            let t = PhoneTabs.Tab(id: UUID())
            return PhoneTabs.Kept(tabs: [t], active: t.id)
        }()
        ids = kept.tabs.map(\.id)
        active = kept.active
        used = [kept.active]
        written = kept
        // (a page loads when its tab is shown)
        for t in kept.tabs {
            guard let u = URL(string: t.url), !t.url.isEmpty else { continue }
            let m = BrowserModel.page(t.id)
            m.restore(u)
            m.title = t.title
        }
        PhoneTabPictures.tidy(keeping: ids)
    }

    /// the page in front
    var page: BrowserModel { BrowserModel.page(active) }
    /// every tab as it is now
    var tabs: [PhoneTabs.Tab] {
        ids.map { id in
            guard let m = BrowserModel.peek(id) else { return PhoneTabs.Tab(id: id) }
            return PhoneTabs.Tab(id: id, url: m.address, title: m.title)
        }
    }
    var now: PhoneTabs.Kept { PhoneTabs.Kept(tabs: tabs, active: active) }

    // MARK: changing tabs

    func show(_ id: UUID) {
        guard ids.contains(id) else { return }
        if id != active {
            photograph()
            active = id
        }
        used.removeAll { $0 == id }
        used.insert(id, at: 0)
        bar.whole()
    }

    /// a new tab at the end, or after `from`; behind the page unless `front`
    @discardableResult
    func add(after from: UUID? = nil, front: Bool = true) -> UUID {
        let id = UUID()
        if let from, let i = ids.firstIndex(of: from) { ids.insert(id, at: i + 1) } else { ids.append(id) }
        if front { show(id) }
        return id
    }

    /// The + and the swipe past the last tab: a start page, the one there already if nothing is on it.
    func new() {
        if case .fill(let id) = PhoneTabs.place(for: "", tabs: tabs, active: active) { show(id) } else { add() }
    }

    func close(_ id: UUID) {
        guard ids.contains(id) else { return }
        let next = PhoneTabs.afterClose(id, ids: ids, used: used, active: active)
        ids.removeAll { $0 == id }
        used.removeAll { $0 == id }
        // (the last one leaves a start page)
        let front = next ?? UUID()
        if next == nil { ids = [front] }
        if front != active {
            active = front
            used.removeAll { $0 == front }
            used.insert(front, at: 0)
            bar.whole()
        }
        BrowserModel.drop(id)
        pictures[id] = nil
        PhoneTabPictures.remove(id)
    }

    /// Every tab closed; what was open, for Undo.
    func closeAll() -> PhoneTabs.Kept {
        let was = now
        for id in ids { close(id) }
        return was
    }
    /// The closed tabs back in front of what was opened since.
    func putBack(_ was: PhoneTabs.Kept) {
        let back = was.tabs.filter { !$0.url.isEmpty }
        guard !back.isEmpty else { return }
        for t in back {
            guard let u = URL(string: t.url) else { continue }
            let m = BrowserModel.page(t.id)
            m.restore(u)
            m.title = t.title
        }
        let blank = tabs.filter { $0.url.isEmpty }.map(\.id)
        ids = back.map(\.id) + ids.filter { !blank.contains($0) }
        for id in blank { BrowserModel.drop(id) }
        used.removeAll { blank.contains($0) }
        show(back.contains { $0.id == was.active } ? was.active : back[back.count - 1].id)
    }

    /// A page opened from elsewhere in Nexus, or the laptop's: the tab that has it, an empty one, or a new one in front.
    func open(_ url: URL) {
        switch PhoneTabs.place(for: url.absoluteString, tabs: tabs, active: active) {
        case .show(let id):
            show(id)
            page.showStart = false
        case .fill(let id):
            show(id)
            page.open(url)
        case .new:
            add()
            page.open(url)
        }
        listing = false
    }
    /// The start page on a subject's sites, never in place of the page he is on.
    func start(space: String) {
        new()
        page.space = space
        listing = false
    }

    // MARK: asked for by a page or by voice (NavTabs' notices, as the iPad's window takes them)

    func openWeb(_ n: Notification) {
        guard let u = n.userInfo?["url"] as? URL, let from = n.userInfo?["from"] as? UUID, ids.contains(from) else { return }
        let front = n.userInfo?["front"] as? Bool ?? true
        let id = add(after: from, front: front)
        // (one behind loads when he looks at it)
        if front { BrowserModel.page(id).open(u) } else { BrowserModel.page(id).restore(u) }
    }
    func steer(_ n: Notification) {
        if let id = n.userInfo?["show"] as? UUID { show(id) }
        if let id = n.userInfo?["close"] as? UUID { close(id) }
        if let from = n.userInfo?["new"] as? UUID, ids.contains(from) { add(after: from) }
    }
    /// how many went
    func closeSites(_ n: Notification) -> Int {
        guard let sites = n.userInfo?["sites"] as? Set<String> else { return 0 }
        let gone = tabs.filter { !$0.url.isEmpty && BrowserModel.peek($0.id)?.showStart == false && sites.contains(WebLists.site($0.url)) }
        for t in gone { close(t.id) }
        return gone.count
    }

    // MARK: kept on this iPhone

    func keep() {
        let k = now
        guard k != written else { return }
        written = k
        let to = file, before = writing
        writing = Task.detached(priority: .utility) {
            // (one after the other, so an older list never lands last)
            await before?.value
            guard let d = try? JSONEncoder().encode(k) else { return }
            try? d.write(to: to, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var u = to
            var r = URLResourceValues()
            r.isExcludedFromBackup = true
            try? u.setResourceValues(r)
        }
    }

    // MARK: pictures

    /// The page in front as it looks now, for its card: taken as he leaves it or opens the tabs page.
    func photograph() {
        let id = active
        guard let m = BrowserModel.peek(id), !m.showStart, let web = m.awakeWeb, web.window != nil, web.bounds.width > 0 else { return }
        let c = WKSnapshotConfiguration()
        c.afterScreenUpdates = false
        c.snapshotWidth = 220
        web.takeSnapshot(with: c) { [weak self] image, _ in
            MainActor.assumeIsolated {
                guard let self, let image, self.ids.contains(id) else { return }
                self.pictures[id] = image
                PhoneTabPictures.save(image, id)
            }
        }
    }
    /// a card's picture from the last run
    func fetchPicture(_ id: UUID) async {
        guard pictures[id] == nil, let image = await PhoneTabPictures.load(id), pictures[id] == nil, ids.contains(id) else { return }
        pictures[id] = image
    }
}

/// The cards' pictures, small, in Caches: the system may take them, and each goes with its tab.
enum PhoneTabPictures {
    private static let dir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("browser-tabs", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    private static func file(_ id: UUID) -> URL { dir.appendingPathComponent(id.uuidString + ".jpg") }

    static func save(_ image: UIImage, _ id: UUID) {
        let to = file(id)
        Task.detached(priority: .utility) { try? image.jpegData(compressionQuality: 0.7)?.write(to: to, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    }
    static func load(_ id: UUID) async -> UIImage? {
        let from = file(id)
        return await Task.detached(priority: .userInitiated) { (try? Data(contentsOf: from)).flatMap { UIImage(data: $0) } }.value
    }
    static func remove(_ id: UUID) { try? FileManager.default.removeItem(at: file(id)) }
    static func tidy(keeping ids: [UUID]) {
        let names = Set(ids.map { $0.uuidString + ".jpg" }), at = dir
        Task.detached(priority: .background) {
            for f in (try? FileManager.default.contentsOfDirectory(at: at, includingPropertiesForKeys: nil)) ?? [] where !names.contains(f.lastPathComponent) {
                try? FileManager.default.removeItem(at: f)
            }
        }
    }
}

/// Whether the bar at the foot is whole or small. It watches the page's scroll view itself and changes only when the reading turns,
/// so scrolling draws nothing again.
@MainActor @Observable
final class PhoneBarState {
    private(set) var small = false
    @ObservationIgnored private var rule = BarShrink()
    @ObservationIgnored private weak var scroll: UIScrollView?
    @ObservationIgnored private var watch: NSKeyValueObservation?

    func follow(_ web: WKWebView) {
        let s = web.scrollView
        guard scroll !== s else { return }
        scroll = s
        rule.whole(at: Self.y(s))
        // (after this view update)
        if small { DispatchQueue.main.async { [weak self] in self?.whole() } }
        watch = s.observe(\.contentOffset) { [weak self] s, _ in MainActor.assumeIsolated { self?.scrolled(s) } }
    }
    func whole() {
        rule.whole(at: scroll.map(Self.y) ?? 0)
        if small { small = false }
    }

    private static func y(_ s: UIScrollView) -> Double { Double(s.contentOffset.y + s.adjustedContentInset.top) }
    private func scrolled(_ s: UIScrollView) {
        guard s === scroll else { return }
        let end = Double(s.contentSize.height + s.adjustedContentInset.top + s.adjustedContentInset.bottom - s.bounds.height)
        if rule.moved(to: Self.y(s), end: end, his: s.isTracking || s.isDragging || s.isDecelerating) { small = rule.small }
    }
}

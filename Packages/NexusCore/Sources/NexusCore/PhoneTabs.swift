import Foundation

/// The iPhone Browser's tabs (Dec 29 2026): the rules without the screen (Sources/Web/PhoneWebTabs.swift holds the pages).
public enum PhoneTabs {
    /// A tab as it is kept while the app is away: "" is a start page.
    public struct Tab: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID
        public var url: String
        public var title: String
        public init(id: UUID, url: String = "", title: String = "") {
            self.id = id
            self.url = url
            self.title = title
        }
    }
    public struct Kept: Codable, Equatable, Sendable {
        public var tabs: [Tab]
        public var active: UUID
        public init(tabs: [Tab], active: UUID) {
            self.tabs = tabs
            self.active = active
        }
    }

    /// What the last run left; nil when there is nothing usable. Start pages other than the one he was on aren't worth bringing back.
    public static func kept(_ data: Data?) -> Kept? {
        guard let data, let k = try? JSONDecoder().decode(Kept.self, from: data) else { return nil }
        var seen = Set<UUID>()
        let tabs = k.tabs.filter { (!$0.url.isEmpty || $0.id == k.active) && seen.insert($0.id).inserted }
        guard let last = tabs.last else { return nil }
        return Kept(tabs: tabs, active: tabs.contains { $0.id == k.active } ? k.active : last.id)
    }

    /// The tab in front once `gone` closes: the one he looked at last before it, else the one beside it; nil when none is left.
    /// `used`: the tabs as he last looked at them, the newest first.
    public static func afterClose(_ gone: UUID, ids: [UUID], used: [UUID], active: UUID) -> UUID? {
        if gone != active, ids.contains(active) { return active }
        let left = ids.filter { $0 != gone }
        if let last = used.first(where: { left.contains($0) }) { return last }
        guard let i = ids.firstIndex(of: gone), !left.isEmpty else { return left.last }
        return left[max(0, i - 1)]
    }

    public enum Swipe: Equatable, Sendable { case show(UUID), new, stay }
    /// A swipe on the address: `next` (the finger goes left) is the tab after, past the last one a new tab, unless he is on a start
    /// page there already.
    public static func swipe(next: Bool, tabs: [Tab], active: UUID) -> Swipe {
        guard let i = tabs.firstIndex(where: { $0.id == active }) else { return .stay }
        if next { return i + 1 < tabs.count ? .show(tabs[i + 1].id) : (tabs[i].url.isEmpty ? .stay : .new) }
        return i > 0 ? .show(tabs[i - 1].id) : .stay
    }

    public enum Place: Equatable, Sendable {
        /// a tab that has the page already
        case show(UUID)
        /// a start page nothing is on
        case fill(UUID)
        case new
    }
    /// Where a page opened from elsewhere in Nexus goes: never over the page he is on.
    public static func place(for url: String, tabs: [Tab], active: UUID) -> Place {
        let key = WebLists.sameAddress(url)
        // (the tab in front first)
        let order = tabs.filter { $0.id == active } + tabs.filter { $0.id != active }
        if !url.isEmpty, let t = order.first(where: { !$0.url.isEmpty && WebLists.sameAddress($0.url) == key }) { return .show(t.id) }
        if let t = order.first(where: { $0.url.isEmpty }) { return .fill(t.id) }
        return .new
    }

    public struct Page: Equatable, Sendable, Identifiable {
        public var url: String
        public var title: String
        public var id: String { url }
        public init(url: String, title: String) {
            self.url = url
            self.title = title
        }
    }
    /// What the address offers as he types: the other tabs that match, then pages he was on or kept (`before`, in the order to offer
    /// them), each page once and none that is open already. Nothing typed: the other tabs and the last pages.
    public static func suggest(_ typed: String, tabs: [Tab], active: UUID, before: [Page], most: Int = 6) -> (open: [Tab], before: [Page]) {
        let open = tabs.filter { $0.id != active && !$0.url.isEmpty && WebHistory.matches(typed, [$0.title, WebLists.site($0.url), $0.url]) }
        var seen = Set(tabs.map { WebLists.sameAddress($0.url) })
        var pages: [Page] = []
        for p in before where pages.count < most {
            guard !p.url.isEmpty, WebHistory.matches(typed, [p.title, p.url]), seen.insert(WebLists.sameAddress(p.url)).inserted else { continue }
            pages.append(p)
        }
        return (Array(open.prefix(most)), pages)
    }
}

/// When the iPhone Browser's bar shrinks to the site alone: reading down past a threshold; reading up, or the top, brings it back.
public struct BarShrink: Equatable, Sendable {
    /// how far one way before the bar answers
    public static let far: Double = 24
    /// a page that hardly scrolls keeps its bar
    public static let least: Double = 120
    public private(set) var small = false
    /// the furthest the page went against the way that would change the bar
    private var turn = 0.0

    public init() {}

    /// The page's scroll: `y` from its top (0), `end` the furthest it goes; `his`: his finger moves it (a page that lays itself out
    /// again must not flick the bar). True when the bar changed.
    @discardableResult
    public mutating func moved(to y: Double, end: Double, his: Bool) -> Bool {
        let was = small
        // (the bounce past either end is not a direction)
        let at = min(max(y, 0), max(end, 0))
        if at <= 1 || end < Self.least {
            small = false
            turn = at
        } else if !his {
            turn = at
        } else if small {
            turn = max(turn, at)
            if turn - at > Self.far { small = false; turn = at }
        } else {
            turn = min(turn, at)
            if at - turn > Self.far { small = true; turn = at }
        }
        return small != was
    }

    /// The whole bar again (a tap on it, another page), from where the page is.
    public mutating func whole(at y: Double) {
        small = false
        turn = max(y, 0)
    }
}

/// The strip behind the clock takes the page's colour only where the clock can be read on it: its ink follows the app's own look.
public enum PageStripColour {
    public static func suits(red: Double, green: Double, blue: Double, dark: Bool) -> Bool {
        let l = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        return dark ? l < 0.4 : l > 0.5
    }
}

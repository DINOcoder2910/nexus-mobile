import Foundation

/// A feature of Nexus, from the laptop's docs/features.json (the app's copy: Resources/Tools/guide/features.json).
public struct NexusFeature: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let area: String
    /// the heading of the laptop's guide that tells about it
    public let guide: String
    public let what: String
    public let place: String
    public let tryIt: String
    public let devices: [String]
    /// the day it first shipped
    public let added: String
    public let star: Bool
    /// the place it opens, by its `nexus://` name, where the iPad and iPhone have that place (`GuideFeatures.place`)
    public let opens: String?
    /// what it does in a few words
    public let short: String
    /// every word a find looks through
    let hay: String

    public init(id: String, name: String, area: String, guide: String = "", what: String = "", place: String = "", tryIt: String = "",
                devices: [String] = [], added: String = "", star: Bool = false, opens: String? = nil) {
        (self.id, self.name, self.area, self.guide, self.what, self.place, self.tryIt) = (id, name, area, guide, what, place, tryIt)
        (self.devices, self.added, self.star, self.opens) = (devices, added, star, opens)
        short = GuideFeatures.firstSentence(what)
        hay = "\(name) \(what) \(place) \(tryIt) \(area)".lowercased()
    }
}

/// How Nexus works › Features (the laptop's desktop/src/screens/Features.tsx, the same rules): what the left column narrows to and its
/// counts, the groups of the list, what is worth trying next, and which chapter of the guide a feature belongs to.
public enum GuideFeatures {
    /// a feature counts as new for this many days after it first shipped
    public static let newDays = 7

    public static func parse(_ text: String) -> [NexusFeature] {
        guard let v = try? JSONValue.parse(text) else { return [] }
        return (v["features"]?.array ?? []).compactMap { f in
            guard let id = f["id"]?.string, let name = f["name"]?.string else { return nil }
            let open = f["open"]
            return NexusFeature(id: id, name: name, area: f["area"]?.string ?? "", guide: f["guide"]?.string ?? "", what: f["what"]?.string ?? "",
                                place: f["where"]?.string ?? "", tryIt: f["try"]?.string ?? "",
                                devices: (f["devices"]?.array ?? []).compactMap(\.string), added: f["added"]?.string ?? "",
                                star: f["star"]?.bool == true,
                                opens: place(kind: open?["kind"]?.string, place: open?["place"]?.string, at: open?["at"]?.string))
        }
    }

    /// Its first sentence, without the full stop or colon that ends it.
    public static func firstSentence(_ text: String) -> String {
        var i = text.startIndex
        while i < text.endIndex {
            let next = text.index(after: i)
            if i > text.startIndex, text[i] == "." || text[i] == ":", next == text.endIndex || text[next].isWhitespace {
                return String(text[..<i])
            }
            i = next
        }
        return text
    }

    /// Where a laptop route goes here: the name of a place these apps have (Launcher), or nil. A route to one part of a place (a
    /// section of Settings, a tab of the Roadmap) has no way here, and the place alone would be the wrong page.
    static func place(kind: String?, place: String?, at: String?) -> String? {
        guard at == nil, let kind else { return nil }
        let name: String
        switch kind {
        case "place": name = place ?? ""
        case "web": name = "browser"
        case "actions": name = "history"
        case "exams", "habits", "printer", "mytools", "courses": name = kind
        default: return nil
        }
        return Launcher.places.contains(name) && name != "guide" && name != "learn" ? name : nil
    }

    // MARK: the left column

    public enum Scope: Hashable, Sendable {
        case new, all, star, untried, area(String)

        public var name: String {
            switch self {
            case .new: return "New this week"
            case .all: return "Everything"
            case .star: return "Worth trying"
            case .untried: return "Not tried yet"
            case .area(let a): return a
            }
        }
        /// for a row's identifier
        public var key: String {
            switch self {
            case .new: return "new"
            case .all: return "all"
            case .star: return "star"
            case .untried: return "untried"
            case .area(let a): return "area-" + a
            }
        }
    }

    public struct Count: Identifiable, Equatable, Sendable {
        public let scope: Scope
        public let count: Int
        public var id: Scope { scope }
    }

    public struct Group: Identifiable, Equatable, Sendable {
        public let name: String
        public var list: [NexusFeature]
        public var id: String { name }
        public init(name: String, list: [NexusFeature]) { (self.name, self.list) = (name, list) }
    }

    /// What he looks at, and what is known of this device.
    public struct Ask: Equatable, Sendable {
        public var find = ""
        /// "" is any
        public var device = ""
        /// what he picked in the left column; nil opens on what is new, or on everything while he finds or nothing is new
        public var asked: Scope?
        public var tried: Set<String> = []
        public var today = ""
        /// the day he last looked, "" when never
        public var seen = ""
        public init() {}
    }

    /// The page for an ask, worked out once for each change of it.
    public struct Page: Equatable, Sendable {
        public var scope = Scope.all
        public var kinds: [Count] = []
        public var areas: [Count] = []
        public var groups: [Group] = []
        public var fresh: Set<String> = []
        public init() {}
    }

    public static func isNew(_ f: NexusFeature, today: String) -> Bool { !today.isEmpty && f.added > Days.add(today, -newDays) }

    static func words(_ find: String) -> [String] { find.lowercased().split(whereSeparator: \.isWhitespace).map(String.init) }

    /// `day` says a day in the app's words ("Sat 21 Nov").
    public static func page(_ all: [NexusFeature], _ ask: Ask, day: (String) -> String) -> Page {
        var page = Page()
        let since = ask.today.isEmpty ? "9999" : Days.add(ask.today, -newDays)
        page.fresh = Set(all.filter { $0.added > since }.map(\.id))
        let words = words(ask.find)
        let found = all.filter { f in
            (ask.device.isEmpty || f.devices.contains(ask.device)) && words.allSatisfy { f.hay.contains($0) }
        }
        page.scope = ask.asked ?? (!words.isEmpty || page.fresh.isEmpty ? .all : .new)
        func holds(_ f: NexusFeature, _ s: Scope) -> Bool {
            switch s {
            case .all: return true
            case .new: return page.fresh.contains(f.id)
            case .star: return f.star
            case .untried: return !ask.tried.contains(f.id)
            case .area(let a): return f.area == a
            }
        }
        for s in [Scope.new, .all, .star, .untried] where s != .new || !page.fresh.isEmpty {
            page.kinds.append(Count(scope: s, count: found.reduce(0) { $0 + (holds($1, s) ? 1 : 0) }))
        }
        page.areas = tally(found).map { Count(scope: .area($0.0), count: $0.1) }

        // New: what shipped since he last looked, then by the day it shipped; otherwise the guide's order, area by area
        let byDay = page.scope == .new
        var list = found.filter { holds($0, page.scope) }
        if byDay { list = stable(list) { $0.added > $1.added } }
        var at: [String: Int] = [:]
        for f in list {
            let name = !byDay ? f.area : !ask.seen.isEmpty && ask.seen < ask.today && f.added > ask.seen ? "Since you last looked" : "Shipped \(day(f.added))"
            if let i = at[name] { page.groups[i].list.append(f) } else { at[name] = page.groups.count; page.groups.append(Group(name: name, list: [f])) }
        }
        // one asked for by its whole name comes first
        let whole = ask.find.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !whole.isEmpty, list.contains(where: { $0.name.lowercased() == whole }) {
            func named(_ f: NexusFeature) -> Bool { f.name.lowercased() == whole }
            for i in page.groups.indices { page.groups[i].list = stable(page.groups[i].list) { named($0) && !named($1) } }
            page.groups = stable(page.groups) { a, b in a.list.first.map(named) == true && b.list.first.map(named) != true }
        }
        return page
    }

    /// Worth trying next: the newest starred ones on this device he hasn't tried.
    public static func suggested(_ all: [NexusFeature], tried: Set<String>, device: String, max: Int = 5) -> [NexusFeature] {
        Array(stable(all.filter { $0.star && !tried.contains($0.id) && $0.devices.contains(device) }) { $0.added > $1.added }.prefix(max))
    }

    private static func tally(_ list: [NexusFeature]) -> [(String, Int)] {
        var out: [(String, Int)] = []
        var at: [String: Int] = [:]
        for f in list { if let i = at[f.area] { out[i].1 += 1 } else { at[f.area] = out.count; out.append((f.area, 1)) } }
        return out
    }

    /// sorted, equals in the order they came
    private static func stable<T>(_ list: [T], _ before: (T, T) -> Bool) -> [T] {
        list.enumerated().sorted { a, b in before(a.element, b.element) || (!before(b.element, a.element) && a.offset < b.offset) }.map(\.element)
    }

    // MARK: the guide's chapters

    /// These apps' guide has fewer chapters than the laptop's: which of the laptop's headings each one tells about.
    static let headings: [(chapter: String, of: [String])] = [
        ("files", ["Backup", "Storage clean-up"]),
        ("around", ["Finding your way", "Tabs and the path bar", "Side by side: tab groups", "Keyboard shortcuts", "Web and the browser", "Your own tools", "Smart home", "3D printer", "Studio", "Clients", "Live reports"]),
        ("home", ["Do: work from Today", "Capture, plan, do", "Habits"]),
        ("tasks", ["Capture: type it the way you would say it", "Deadline, plan and key", "Opening a task", "Subtasks", "History and Undo"]),
        ("plan", ["Plan: put tasks on days", "Calendars", "Track your time"]),
        ("workstreams", ["Applications", "Community version"]),
        ("boards", ["Notebooks and boards"]),
        ("claude", ["Claude", "Voice and dictation"]),
        ("study", ["Study", "The tutor", "Spanish", "English", "Economics", "Study with friends", "Study music"]),
        ("fileslist", ["Files and notes"]),
        ("share", ["Mail", "Messages"]),
        ("laptop", ["Customize", "The island and the edge drawer", "The Second screen", "The tray menu", "Nexus on the web", "Android"]),
    ]

    /// The chapter that tells about a feature, by its heading in the laptop's guide or else by its area; nil when none does.
    public static func chapter(of f: NexusFeature) -> String? {
        (headings.first { $0.of.contains(f.guide) } ?? headings.first { $0.of.contains(f.area) })?.chapter
    }

    /// A chapter's features, those on this device first.
    public static func features(of chapter: String, in all: [NexusFeature], device: String) -> [NexusFeature] {
        let list = all.filter { self.chapter(of: $0) == chapter }
        return list.filter { $0.devices.contains(device) } + list.filter { !$0.devices.contains(device) }
    }

    /// The area most of them are in, with how many features that area has: what "All N" opens.
    public static func area(of list: [NexusFeature], in all: [NexusFeature]) -> Count? {
        guard let most = stable(tally(list), { $0.1 > $1.1 }).first?.0 else { return nil }
        return Count(scope: .area(most), count: all.filter { $0.area == most }.count)
    }
}

/// A chapter of the iPad's and iPhone's guide: markdown paragraphs between blank lines, with `### ` lines as its sub-headings.
public struct GuideChapter: Identifiable, Equatable, Sendable {
    public struct Section: Identifiable, Equatable, Sendable {
        /// nil before the first sub-heading
        public let title: String?
        public var paragraphs: [String]
        public var id: String { title ?? "" }
    }
    public let id: String
    public let title: String
    public let icon: String
    public let sections: [Section]

    public init(id: String, title: String, icon: String, text: String) {
        (self.id, self.title, self.icon) = (id, title, icon)
        var out = [Section(title: nil, paragraphs: [])]
        for p in text.components(separatedBy: "\n\n") {
            let t = p.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { continue }
            if t.hasPrefix("### ") { out.append(Section(title: String(t.dropFirst(4)), paragraphs: [])) } else { out[out.count - 1].paragraphs.append(t) }
        }
        sections = out.filter { $0.title != nil || !$0.paragraphs.isEmpty }
    }
    private init(_ c: GuideChapter, _ sections: [Section]) { (id, title, icon, self.sections) = (c.id, c.title, c.icon, sections) }

    /// its sub-headings
    public var heads: [String] { sections.compactMap(\.title) }
    /// its words without the headings
    public var text: String { sections.flatMap(\.paragraphs).joined(separator: "\n\n") }

    /// The paragraphs that hold every word of a find, under their headings; nil when none does. A blank find keeps it all.
    public func narrowed(_ find: String) -> GuideChapter? {
        let words = GuideFeatures.words(find)
        if words.isEmpty { return self }
        let kept = sections.compactMap { s -> Section? in
            let p = s.paragraphs.filter { p in let low = p.lowercased(); return words.allSatisfy { low.contains($0) } }
            return p.isEmpty ? nil : Section(title: s.title, paragraphs: p)
        }
        return kept.isEmpty ? nil : GuideChapter(self, kept)
    }
}

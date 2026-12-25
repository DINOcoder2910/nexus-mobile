import Foundation

// Coursera on a course's page and in the browser (the laptop's coursera.rs, desktop/src/screens/study/Coursera.tsx). Nexus never
// reads or automates Coursera's pages: it knows the outline that ships with it (answered by the shared Rust backend) and the
// address of a page he opened himself. What is here: the backend's answers as values, the rule for which pages Claude and
// Reader stay off (his course's honor code), and when leaving a lecture or a reading ticks it.

/// A coursera.org address inside a course: `/learn/<course>/<word>/<item>`; nil for any other address.
public struct CourseraAddress: Equatable, Sendable {
    public let course: String
    /// what comes after the course: `lecture`, `supplement`, `home`, `assignment-submission`, …; nil on the course's own page
    public let word: String?
    /// an item's id (nil on a page that isn't one item's: the course's home and its weeks)
    public let item: String?

    public init?(_ url: String) {
        guard let u = URLComponents(string: url.trimmingCharacters(in: .whitespacesAndNewlines)), let scheme = u.scheme?.lowercased(), scheme == "https" || scheme == "http",
              var host = u.host?.lowercased() else { return nil }
        if host.hasSuffix(".") { host.removeLast() }
        guard host == "coursera.org" || host.hasSuffix(".coursera.org") else { return nil }
        let parts = u.path.split(separator: "/").map(String.init)
        // (a course opened through a programme or a degree has its address inside that one's)
        guard let at = parts.firstIndex(where: { $0.lowercased() == "learn" }), parts.count > at + 1 else { return nil }
        course = parts[at + 1]
        word = parts.count > at + 2 ? parts[at + 2].lowercased() : nil
        item = parts.count > at + 3 && word != "home" ? parts[at + 3] : nil
    }

    /// Nothing in Nexus takes a whole page of a course (Reader, Read later's words, Claude).
    public var wholePageAllowed: Bool { false }
    /// Words he selected may go to Claude on a lecture, a reading and the course's home; every other kind counts as graded.
    public var selectionAllowed: Bool { word == nil || ["home", "lecture", "supplement"].contains(word!) }

    public static let gradedWords = "Nexus's Claude stays off Coursera's graded pages, for its honor code"
    public static let wholeWords = "Nexus doesn't read Coursera's pages"

    /// Whether the whole page at `url` may be read: any page but a Coursera course's.
    public static func mayReadPage(_ url: String) -> Bool { CourseraAddress(url)?.wholePageAllowed ?? true }
    /// Whether words selected on the page at `url` may go to Claude.
    public static func mayReadSelection(_ url: String) -> Bool { CourseraAddress(url)?.selectionAllowed ?? true }
}

public struct CourseraItem: Equatable, Identifiable, Sendable {
    public enum Kind: String, Sendable { case video, reading, practice, quiz, discussion, peer, other }
    public let id: String
    public let kind: Kind
    public let minutes: Int?
    public let title: String
    /// the same lecture on the professor's YouTube (its video id)
    public let youtube: String?
    /// the PDF's page where the textbook covers it (from 1)
    public let page: Int?
    /// the day he ticked it
    public let done: String?
    public let url: String

    public init(id: String, kind: Kind, minutes: Int? = nil, title: String, youtube: String? = nil, page: Int? = nil, done: String? = nil, url: String = "") {
        self.id = id; self.kind = kind; self.minutes = minutes; self.title = title; self.youtube = youtube; self.page = page; self.done = done; self.url = url
    }
    public init?(_ v: JSONValue?) {
        guard let v, let id = v["id"]?.string, let title = v["title"]?.string else { return nil }
        self.init(id: id, kind: Kind(rawValue: v["kind"]?.string ?? "") ?? .other, minutes: v["min"].whole, title: title, youtube: v["yt"]?.string,
                  page: v["page"].whole, done: v["done"]?.string, url: v["url"]?.string ?? "")
    }
    /// Claude's help is offered here: a lecture or a reading, never a practice, quiz, discussion or peer item.
    public var help: Bool { kind == .video || kind == .reading }
    /// the button that opens it
    public var go: String { kind == .video ? "Watch" : kind == .reading ? "Read" : "Open" }
    public var youtubeURL: String? { youtube.map { "https://www.youtube.com/watch?v=\($0)" } }
}

/// How much of something is done: items, and minutes left.
public struct CourseraCount: Equatable, Sendable {
    public let done: Int
    public let count: Int
    public let left: Int
    init(_ v: JSONValue) { done = v["done"].whole ?? 0; count = v["count"].whole ?? 0; left = v["left"].whole ?? 0 }
    public var share: Double { count > 0 ? Double(done) / Double(count) : 0 }
    public var all: Bool { count > 0 && done == count }
    /// "3 of 12 · 1 h 5 min left", "Done"
    public var words: String { all ? "Done" : "\(done) of \(count) · \(Coursera.time(left)) left" }
    /// "3 of 12 done, 1 h 5 min left"
    public var line: String { "\(done) of \(count) done" + (left > 0 ? ", \(Coursera.time(left)) left" : "") }
}

public struct CourseraModule: Equatable, Identifiable, Sendable {
    public let code: String
    public let title: String
    public let items: [CourseraItem]
    public let count: CourseraCount
    public var id: String { code }
}

public struct CourseraCourse: Equatable, Identifiable, Sendable {
    public let slug: String
    public let name: String
    public let modules: [CourseraModule]
    public let count: CourseraCount
    public var id: String { slug }
}

public struct CourseraBook: Equatable, Sendable {
    public let title: String
    public let url: String
    public let pages: Int
    /// pages before the book's own page 1
    public let front: Int
    /// where it is in the data folder, once saved
    public let path: String?
    init?(_ v: JSONValue?) {
        guard let v, let title = v["title"]?.string else { return nil }
        self.title = title; url = v["url"]?.string ?? ""; pages = v["pages"].whole ?? 0; front = v["front"].whole ?? 0; path = v["path"]?.string
    }
    /// the PDF's page as the book prints it
    public func printed(_ page: Int) -> Int { page - front }
}

public struct CourseraLink: Equatable, Identifiable, Sendable {
    public let title: String
    public let url: String
    public var id: String { url }
}

/// `coursera {id}`: a course's outline with his ticks.
public struct CourseraOutline: Equatable, Sendable {
    public let id: String
    public let set: String
    public let name: String
    public let by: String
    public let url: String
    public let setup: Bool
    public let courses: [CourseraCourse]
    public let count: CourseraCount
    public let next: CourseraItem?
    public let nextModule: String?
    public let book: CourseraBook?
    public let links: [CourseraLink]

    public init?(_ v: JSONValue) {
        guard let id = v["id"]?.string, let list = v["courses"]?.array else { return nil }
        self.id = id
        set = v["set"]?.string ?? ""; name = v["name"]?.string ?? ""; by = v["by"]?.string ?? ""; url = v["url"]?.string ?? ""
        setup = v["setup"]?.bool ?? false
        courses = list.map { c in
            CourseraCourse(slug: c["slug"]?.string ?? "", name: c["name"]?.string ?? "", modules: (c["modules"]?.array ?? []).map { m in
                CourseraModule(code: m["code"]?.string ?? "", title: m["title"]?.string ?? "", items: (m["items"]?.array ?? []).compactMap { CourseraItem($0) }, count: CourseraCount(m))
            }, count: CourseraCount(c))
        }
        count = CourseraCount(v)
        next = CourseraItem(v["next"]?["item"])
        nextModule = v["next"]?["module"]?.string
        book = CourseraBook(v["book"])
        links = (v["links"]?.array ?? []).compactMap { l in
            guard let t = l["title"]?.string, let u = l["url"]?.string else { return nil }
            return CourseraLink(title: t, url: u)
        }
    }
    public var modules: [CourseraModule] { courses.flatMap(\.modules) }
}

/// `courseraAt {url}`: what the page he is on is, for the browser's bar.
public struct CourseraHere: Equatable, Sendable {
    public let ws: String
    public let slug: String
    public let course: String
    public let module: String?
    public let item: CourseraItem?
    public let next: CourseraItem?
    public let progress: CourseraCount
    public let book: CourseraBook?

    public init(ws: String, slug: String, course: String = "", item: CourseraItem?, next: CourseraItem? = nil) {
        self.ws = ws; self.slug = slug; self.course = course; module = nil; self.item = item; self.next = next; progress = CourseraCount(.null); book = nil
    }
    public init?(_ v: JSONValue) {
        guard let ws = v["ws"]?.string, let slug = v["course"]?["slug"]?.string else { return nil }
        self.ws = ws; self.slug = slug
        course = v["course"]?["name"]?.string ?? ""
        module = v["module"]?["title"]?.string
        item = CourseraItem(v["item"]); next = CourseraItem(v["next"])
        progress = CourseraCount(v["progress"] ?? .null)
        book = CourseraBook(v["book"])
    }
}

/// How long an item's page has been in front of him, and whether leaving it ticks it: a lecture or a reading in front for at least
/// 60% of its minutes, left for another item of the same course. Never a practice, quiz, discussion or peer item, nor one whose
/// tick he has set or taken back himself. Time counts only while the page shows (`front`) and stops while he is on another
/// page (the course's home, YouTube), to go on when he comes back to it. Times are seconds of any steady clock.
public struct CourseraStay: Equatable, Sendable {
    public static let share = 0.6
    public private(set) var page: CourseraHere?
    public private(set) var seconds = 0.0
    private var since: Double?
    private var shows = false
    private var onIt = false
    /// the items whose tick he set himself, or took back
    private var his: Set<String> = []

    public init() {}

    private mutating func count(_ now: Double) {
        if let s = since { seconds += max(0, now - s) }
        since = shows && onIt ? now : nil
    }

    /// The page came in front of him, or left it (another tab or screen, the app put away).
    public mutating func front(_ on: Bool, at now: Double) {
        shows = on
        count(now)
    }

    /// He ticked or unticked an item himself, or took back its tick: from then on this one is his to say.
    public mutating func setByHand(_ item: String) {
        his.insert(item)
    }

    /// The address is now `next`'s (nil: not a page of a course he has). Answers the page whose item to tick, if leaving it does.
    public mutating func move(to next: CourseraHere?, at now: Double) -> CourseraHere? {
        count(now)
        let same = next?.item != nil && next?.item?.id == page?.item?.id && next?.slug == page?.slug
        guard let next, next.item != nil, !same else {
            onIt = same
            since = shows && onIt ? now : nil
            return nil
        }
        let left = page, long = seconds
        page = next; seconds = 0; onIt = true
        since = shows ? now : nil
        guard let left, let item = left.item, left.slug == next.slug, left.ws == next.ws, !his.contains(item.id), item.help, item.done == nil,
              let m = item.minutes, m > 0, long >= Double(m) * 60 * Self.share else { return nil }
        return left
    }
}

public enum Coursera {
    /// 95 -> "1 h 35 min"
    public static func time(_ min: Int) -> String {
        min < 60 ? "\(min) min" : "\(min / 60) h" + (min % 60 > 0 ? " \(min % 60) min" : "")
    }

    /// Claude's words about a lecture or a reading: the topic and the textbook, never Coursera's page. Nil for any other item.
    public static func ask(_ o: CourseraOutline, _ m: CourseraModule, _ i: CourseraItem, practice: Bool) -> String? {
        guard i.help else { return nil }
        var book = ""
        if let b = o.book {
            let place = b.path.map { p in " (\(p)" + (i.page.map { ", around PDF page \($0)" } ?? "") + ")" } ?? ""
            book = " The textbook is \(b.title)\(place)."
        }
        let topic = "“\(i.title)” (\(o.name), \(m.title))"
        return practice
            ? "Set me 3 practice problems of your own on \(topic), easiest first.\(book) Give me one at a time and check my working before the next."
            : "Be my tutor and explain \(topic).\(book) Start with the idea in plain words, then one small worked example, then ask me a question to check I have it."
    }

    /// the workbench a course has: where it opens in the page (coursebench.html), its name and what is in it
    public static func bench(_ set: String) -> (at: String, name: String, sub: String)? {
        switch set {
        case "modern-robotics-1": return ("robot", "Robot workbench", "joints, frames and rotations to try")
        case "six-sigma-green-belt": return ("sixsigma", "Six Sigma workbench", "capability, charts and tests to try")
        default: return nil
        }
    }
}

private extension Optional where Wrapped == JSONValue {
    var whole: Int? { self?.number.flatMap { Int(exactly: $0.rounded()) } }
}

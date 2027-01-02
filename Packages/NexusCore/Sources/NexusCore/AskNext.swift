import Foundation

/// "Ask next time" (the laptop's core asknext.rs and backend asknext.rs, nexus docs/data-format.md `ask:`): an ordinary task that
/// waits on a person until you next meet them. `NexusTask.isQuietAsk` keeps it out of every ordinary list; here is what it says
/// without "Ask <name>", whose it is, and which event is the next one with them.
public enum AskNext {
    /// What Capture's chip and a bar call it.
    public static func chip(_ who: String) -> String { "Waits for next time with \(who)" }

    // MARK: the words

    /// Its words where the person is named above it: "Ask Papa about the visa" is "About the visa".
    public static func line(_ title: String, who: String) -> String {
        let t: String = title.trimmingCharacters(in: .whitespacesAndNewlines)
        func after(_ s: Substring, _ p: String) -> Substring? {
            guard let r = s.range(of: p, options: [.caseInsensitive, .anchored]) else { return nil }
            var left = s[r.upperBound...]
            if let c = left.first, c == "," || c == ":" { left = left.dropFirst() }
            guard let c = left.first, c.isWhitespace else { return nil }
            return left.drop { $0.isWhitespace }
        }
        guard var rest = after(t[...], "ask") else { return t }
        rest = after(rest, "my") ?? after(rest, "our") ?? rest
        let called: [String] = [who.trimmingCharacters(in: .whitespacesAndNewlines), "him", "her", "them"].filter { !$0.isEmpty }
        for w in called {
            if let r = after(rest, w) { return r.isEmpty ? t : capital(String(r)) }
        }
        return after(rest, "about") == nil ? t : capital(String(rest))
    }

    public static func capital(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    // MARK: whose it is

    /// Everyone with a page, each by all they go by: People pages first, then the Brain's.
    public struct Book: Equatable, Sendable {
        struct Page: Equatable, Sendable { var ws: String; var name: String; var goesBy: [String] }
        struct Topic: Equatable, Sendable { var name: String; var aliases: [String] }
        var pages: [Page] = []
        var topics: [Topic] = []
        public init() {}

        /// `brain`: the pages in brain/topics, each by its name (the file's, without .md).
        public init(people: [PeopleDates.Page], brain: [(name: String, text: String)]) {
            pages = people.map { p in
                let all: [String] = [p.name] + p.aliases + p.people.filter { !$0.hasPrefix("@") }
                return Page(ws: p.id, name: p.name, goesBy: all.map { $0.trimmingCharacters(in: .whitespaces) })
            }
            for b in brain.sorted(by: { $0.name < $1.name }) {
                topics.append(Topic(name: b.name, aliases: PersonPage.brain(b.text, name: b.name).aliases))
            }
        }

        /// the People page `who` names
        func page(of who: String) -> Page? { PeopleDates.whose(who, pages.map(\.goesBy)).map { pages[$0] } }

        /// every name and address they go by
        func names(_ who: String, _ page: Page?) -> [String] {
            var all: [String] = [who] + (page?.goesBy ?? [])
            let low = Set(all.map { $0.lowercased() })
            let mine: Topic? = topics.first { low.contains($0.name.lowercased()) } ?? topics.first { $0.aliases.contains { low.contains($0.lowercased()) } }
            if let mine { all += [mine.name] + mine.aliases }
            return all
        }
    }

    /// One person with something waiting for them.
    public struct Waits: Equatable, Identifiable {
        /// what they are called: their page's name, else the name written
        public var who: String
        public var ws: String?
        /// every name they go by
        public var names: [String]
        /// the longest waiting first
        public var tasks: [NexusTask]
        public var id: String { ws ?? who.lowercased() }
        public init(who: String, ws: String? = nil, names: [String], tasks: [NexusTask]) {
            self.who = who; self.ws = ws; self.names = names; self.tasks = tasks
        }
    }

    /// Every open one, a parked page's too (one in Someday waits there), the longest waiting first.
    static func open(_ s: Snapshot) -> [NexusTask] {
        let all: [NexusTask] = s.order.compactMap { s.tasks[$0] }.filter { $0.ask != nil && $0.hasId && !$0.done && !$0.someday }
        return all.sorted { a, b in
            let x: String = a.added ?? "", y: String = b.added ?? ""
            return x == y ? a.order < b.order : x < y
        }
    }

    /// Everyone with something waiting.
    public static func waiting(_ s: Snapshot, _ book: Book) -> [Waits] {
        var out: [Waits] = []
        for t in open(s) {
            guard let who = t.ask else { continue }
            let page = book.page(of: who)
            let key: String = page?.ws ?? who.lowercased()
            if let i = out.firstIndex(where: { $0.id == key && ($0.ws == nil) == (page == nil) }) { out[i].tasks.append(t); continue }
            out.append(Waits(who: page?.name ?? who, ws: page?.ws, names: book.names(who, page), tasks: [t]))
        }
        return out
    }

    /// What waits for the person a page is about: `ws` their People page, `names` all they go by.
    public static func waiting(_ s: Snapshot, _ book: Book, ws: String?, names: [String]) -> [NexusTask] {
        open(s).filter { t in
            guard let who = t.ask else { return false }
            if let page = book.page(of: who) { return page.ws == ws }
            return PersonPage.matches(names, who)
        }
    }

    // MARK: the next event with them

    /// An event as this reads it: who is in it, its day and its start (nil all day).
    public struct Event: Equatable, Sendable {
        public var title: String
        public var people: [String]
        public var day: String
        public var minute: Int?
        public init(title: String, people: [String], day: String, minute: Int?) {
            self.title = title; self.people = people; self.day = day; self.minute = minute
        }
        func with(_ names: [String]) -> Bool { PersonPage.matches(names, title) || people.contains { PersonPage.matches(names, $0) } }
    }

    /// Of `waits`, those `e` is with, when it is today or the next one with them. `all`: the events from today up to its day.
    public static func at(_ e: Event, among all: [Event], _ waits: [Waits], today: String, nowMinute: Int) -> [Waits] {
        guard e.day >= today else { return [] }
        return waits.filter { w in
            guard e.with(w.names) else { return false }
            if e.day == today { return true }
            return !all.contains { x in
                let sooner: Bool = x.day < e.day || (x.day == e.day && (x.minute ?? -1) < (e.minute ?? -1))
                // (one that has begun today was this time, not next time)
                let begun: Bool = x.day < today || (x.day == today && (x.minute.map { $0 <= nowMinute } ?? false))
                return sooner && !begun && x.with(w.names)
            }
        }
    }

    /// The line a meeting's notice ends with: "Ask Papa: The visa", "3 things to ask Papa".
    public static func notice(_ waits: [Waits]) -> String? {
        let n: Int = waits.reduce(0) { $0 + $1.tasks.count }
        guard let w = waits.first(where: { !$0.tasks.isEmpty }), let t = w.tasks.first else { return nil }
        if n > 1 { return waits.count == 1 ? "\(n) things to ask \(w.who)" : "\(n) things to ask" }
        let title: String = t.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let words: String = line(title, who: t.ask ?? w.who)
        let named: Bool = words != title && title.lowercased().hasPrefix("ask \(w.who.lowercased()) ")
        let said: String = named ? capital(title) : "Ask \(w.who): \(words)"
        return said.count > 90 ? String(said.prefix(89)).trimmingCharacters(in: .whitespaces) + "…" : said
    }
}

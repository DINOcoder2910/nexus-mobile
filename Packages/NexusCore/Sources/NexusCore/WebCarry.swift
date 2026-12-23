import Foundation

/// "Carry on" on the Browser's new tab (Dec 23 2026): the pages he already has for what is on now, from what this device knows.
/// A port of the laptop's rule (nexus desktop/src/web/carry.ts). Nothing is asked of the internet and nothing is guessed: a page
/// belongs to a subject because it is open in its space, he highlighted it for the subject, he pinned it there, it is on a site only
/// that subject uses, or its title says the subject's name.
public enum WebCarry {
    public struct Row: Equatable, Sendable, Identifiable {
        public var url: String
        public var title: String
        /// why it is there: "2 highlights", "9:31am", "Pinned"
        public var why: String
        public var id: String { WebCarry.pageKey(url) }
        public init(url: String, title: String, why: String) { self.url = url; self.title = title; self.why = why }
    }
    /// a page open now, with the space he opened it in
    public struct Tab: Equatable, Sendable {
        public var url: String
        public var title: String
        public var space: String
        public init(url: String, title: String, space: String) { self.url = url; self.title = title; self.space = space }
    }
    /// a subject he may be on, and why it comes first
    public struct On: Equatable, Sendable {
        public var id: String
        public var name: String
        /// "Class at 11am, in 45 min"
        public var when: String
        /// the task it is about, for a timer or a task
        public var task: String?
        public init(id: String, name: String, when: String, task: String? = nil) { self.id = id; self.name = name; self.when = when; self.task = task }
    }
    /// a lesson of the timetable whose subject is known ("HH:MM")
    public struct Lesson: Equatable, Sendable {
        public var subject: String
        public var name: String
        public var start: String
        public var end: String
        public init(subject: String, name: String, start: String, end: String) { self.subject = subject; self.name = name; self.start = start; self.end = end }
    }
    /// what he times or has on today's plan
    public struct Task: Equatable, Sendable {
        public var id: String
        public var title: String
        public var subject: String
        public var name: String
        public init(id: String, title: String, subject: String, name: String) { self.id = id; self.title = title; self.subject = subject; self.name = name }
    }

    /// one page, however it was reached: no #part, no closing slash
    public static func pageKey(_ url: String) -> String {
        var u = url
        if let h = u.firstIndex(of: "#") { u = String(u[..<h]) }
        if u.hasSuffix("/") { u.removeLast() }
        return u
    }

    /// sites every subject uses: a page pinned there says nothing about the others on it
    static let sharedNames: Set<String> = ["google", "youtube", "wikipedia", "github", "notion", "office", "sharepoint", "microsoft", "claude", "chatgpt",
                                           "openai", "schoology", "managebac", "instructure", "dropbox", "icloud", "reddit"]
    public static func isShared(_ site: String) -> Bool {
        site.lowercased().split(separator: ".").dropLast().contains { sharedNames.contains(String($0)) }
    }

    /// the day a time belongs to, by the app's own day (it starts at 4 am unless he set another hour)
    public static func day(_ ms: Int64) -> String { Days.today(now: Date(timeIntervalSince1970: Double(ms) / 1000)) }

    /// "3:40pm"
    public static func clock(_ ms: Int64) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: Double(ms) / 1000))
        return AppsResults.clockAp(String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0))
    }

    /// "3:40pm" for today, "yesterday", "Mon 14 Dec"; nothing for a time that isn't known
    public static func seenWhen(_ ms: Int64, today: String) -> String {
        guard ms > 0 else { return "" }
        let d = day(ms)
        if d == today { return clock(ms) }
        return Days.between(d, today) == 1 ? "yesterday" : Days.label(d)
    }

    /// the word is in the title on its own, whatever its case
    static func says(_ title: String, _ word: String) -> Bool {
        var from = title.startIndex
        while let r = title.range(of: word, options: .caseInsensitive, range: from..<title.endIndex) {
            let before = r.lowerBound == title.startIndex ? nil : title[title.index(before: r.lowerBound)]
            let after = r.upperBound == title.endIndex ? nil : title[r.upperBound]
            let inWord = { (c: Character?) -> Bool in c.map { $0.isLetter || $0.isNumber || $0 == "_" } ?? false }
            if !inWord(before) && !inWord(after) { return true }
            from = r.upperBound
        }
        return false
    }

    /// The pages of one subject, the surest first: open now, highlighted, half read, been to on its own sites, pinned.
    /// `pins: false` where its pins are on the page already.
    public static func pages(of id: String, name: String, tabs: [Tab], quotes: [WebLists.Highlight], marks: [WebLists.Bookmark], seen: [WebHistory.Visit],
                             today: String, pins: Bool = true, max: Int = 4) -> [Row] {
        var out: [Row] = []
        var keys: Set<String> = []
        func add(_ url: String, _ title: String, _ why: String) {
            if !url.isEmpty, keys.insert(pageKey(url)).inserted { out.append(Row(url: url, title: title, why: why)) }
        }
        for t in tabs where t.space == id { add(t.url, t.title, "Open in a tab") }
        let own = quotes.filter { $0.subject == id }
        var count: [String: Int] = [:]
        for q in own { count[pageKey(q.url), default: 0] += 1 }
        for q in own {
            let n = count[pageKey(q.url)] ?? 1
            add(q.url, q.title, "\(n) highlight\(n == 1 ? "" : "s")")
        }
        let mine = marks.filter { $0.subject == id }
        for m in mine { if let w = m.placeWords { add(m.url, m.title, w) } }
        var sites = Set(mine.map { WebLists.site($0.url) }.filter { !$0.isEmpty && !isShared($0) })
        for m in marks where !m.subject.isEmpty && m.subject != id { sites.remove(WebLists.site(m.url)) }
        // (its name's first word in a page's title: "Chemistry | Khan Academy" for Chemistry HL)
        let word = name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        for s in seen where sites.contains(WebLists.site(s.url)) || (word.count > 4 && says(s.title, word)) { add(s.url, s.title, seenWhen(s.at, today: today)) }
        if pins { for m in mine { add(m.url, m.title, "Pinned") } }
        return Array(out.prefix(max))
    }

    /// the last pages he was on, whatever they are about: for when nothing on now has a page
    public static func last(_ seen: [WebHistory.Visit], today: String, max: Int = 4) -> [Row] {
        var keys: Set<String> = []
        var out: [Row] = []
        for s in seen where out.count < max {
            if keys.insert(pageKey(s.url)).inserted { out.append(Row(url: s.url, title: s.title, why: seenWhen(s.at, today: today))) }
        }
        return out
    }

    /// "45 min", "1h 5m"
    public static func inMin(_ m: Int) -> String { m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m) min" }

    /// What he may be on, in order: the timer's subject, the class on now, the next class today, the next tasks', then the next school
    /// day's classes. `now` is "HH:MM"; `tasks` are today's still to do, in their order.
    public static func whatsOn(timer: Task?, today lessons: [Lesson], now: String, tasks: [Task], today: String,
                               nextDay: (day: String, lessons: [Lesson])?) -> [On] {
        var out: [On] = []
        func add(_ id: String, _ name: String, _ when: String, _ task: String? = nil) {
            if !id.isEmpty, !out.contains(where: { $0.id == id }) { out.append(On(id: id, name: name, when: when, task: task)) }
        }
        if let t = timer { add(t.subject, t.name, "Timer on: \(t.title)", t.id.isEmpty ? nil : t.id) }
        let sorted = lessons.sorted { $0.start < $1.start }
        if let l = sorted.first(where: { $0.start <= now && now < $0.end }) { add(l.subject, l.name, "Class now, until \(AppsResults.clockAp(l.end))") }
        if let l = sorted.first(where: { $0.start > now }), let at = DayOrder.minutes(l.start), let n = DayOrder.minutes(now) {
            add(l.subject, l.name, "Class at \(AppsResults.clockAp(l.start)), in \(inMin(at - n))")
        }
        for t in tasks { add(t.subject, t.name, t.title, t.id.isEmpty ? nil : t.id) }
        if let next = nextDay {
            let day = Days.between(today, next.day) == 1 ? "tomorrow" : Days.label(next.day)
            for l in next.lessons.sorted(by: { $0.start < $1.start }) { add(l.subject, l.name, "Class \(day) at \(AppsResults.clockAp(l.start))") }
        }
        return out
    }
}

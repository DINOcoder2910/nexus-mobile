import Foundation
import NexusRust

/// A person's yearly dates (birthday, anniversary, name day, anything typed), the laptop's (nexus docs/data-format.md "A person's
/// dates"). Every rule is the shared core's (`peopledates.rs`): this gathers who has dates from the files, as the laptop's
/// `people_dates` (persondates.rs) does, and hands them over. Writing is the backend's `personDate`, which also answers its undo.
public enum PeopleDates {
    /// Someone with dates: `names` are the other names they go by, `dates` the rows as written (the People page's first).
    public struct Person: Equatable {
        public var name: String
        public var ws: String?
        public var names: [String]
        public var dates: [JSONValue]
        /// a parked People page's dates rest: on the page only, not in the Calendar, no reminder
        public var parked: Bool

        public init(name: String, ws: String? = nil, names: [String] = [], dates: [JSONValue], parked: Bool = false) {
            self.name = name; self.ws = ws; self.names = names; self.dates = dates; self.parked = parked
        }
        /// as the core takes it
        public var json: JSONValue {
            .object([("name", .string(name)), ("ws", ws.map { .string($0) } ?? .null), ("names", .array(names.map { .string($0) })), ("dates", .array(dates))])
        }
    }

    /// One date's next time round.
    public struct Coming: Equatable, Sendable, Identifiable {
        public var title: String
        public var what: String
        public var day: String
        public var days: Int
        /// "turns 18", nil when the year isn't known
        public var detail: String?
        /// as it is kept: YYYY-MM-DD, or MM-DD with no year
        public var date: String
        /// days before, nil when off
        public var remind: Int?
        public var id: String { what + "|" + date }

        public init(title: String, what: String, day: String, days: Int, detail: String?, date: String, remind: Int?) {
            self.title = title; self.what = what; self.day = day; self.days = days; self.detail = detail; self.date = date; self.remind = remind
        }
        /// "in 12 days, turns 18"
        public var soon: String {
            let when: String = days == 0 ? "today" : days == 1 ? "tomorrow" : "in \(days) days"
            return detail.map { when + ", " + $0 } ?? when
        }
    }

    /// One day it falls on, for the Calendar.
    public struct Event: Equatable, Sendable {
        public var person: String
        public var ws: String?
        public var what: String
        public var day: String
        public var title: String
        public var detail: String?
        public var key: String
    }

    /// The Calendar's colour for them, the laptop's (cal/mod.rs DATE_COLOR), and the name they stand under there.
    public static let color = "#c76b98"
    public static let calendarName = "Birthdays and dates"
    /// how many days ahead a date stands among the page's facts
    public static let near = 60

    // MARK: who has dates

    /// A People page's workstream.yaml, as `gather` reads it.
    public struct Page {
        var id: String, name: String, aliases: [String], parked: Bool, yaml: String
        public init(id: String, name: String, aliases: [String], parked: Bool, yaml: String) {
            self.id = id; self.name = name; self.aliases = aliases; self.parked = parked; self.yaml = yaml
        }
        /// its `people:`, WhatsApp names and addresses
        var people: [String] { (try? TaskFile.settings(yaml)).map { TaskFile.list($0["people"]) } ?? [] }
    }

    /// Everyone with a date, from their People page and their Brain page, which are one person when the Brain page's name or another
    /// name on it is theirs. `brain`: the pages in brain/topics, each by its name (the file's, without .md).
    public static func gather(people: [Page], brain: [(name: String, text: String)]) -> [Person] {
        struct Known { var person: Person, goesBy: [String] }
        var all: [Known] = people.map { p in
            let more: [String] = p.people
            let person = Person(name: p.name, ws: p.id, names: p.aliases + more.filter { !$0.contains("@") }, dates: read(p.yaml), parked: p.parked)
            return Known(person: person, goesBy: ([p.name] + p.aliases + more.filter { !$0.hasPrefix("@") }).map { $0.trimmingCharacters(in: .whitespaces) })
        }
        let known: [[String]] = all.map(\.goesBy)
        func whose(_ name: String) -> Int? { Self.whose(name, known) }
        for (name, text) in brain.sorted(by: { $0.name < $1.name }) {
            guard let front = frontText(text) else { continue }
            let dates = read(front)
            if dates.isEmpty { continue }
            let page = Brain.parsePage(name: name, text: text)
            if page.kind != "person" { continue }
            let i: Int? = whose(name) ?? page.aliases.lazy.filter { !$0.contains("@") }.compactMap { whose($0) }.first
            if let i {
                all[i].person.dates += dates
                all[i].person.names += [name] + page.aliases
            } else {
                all.append(Known(person: Person(name: name, names: page.aliases, dates: dates), goesBy: []))
            }
        }
        return all.map(\.person).filter { !$0.dates.isEmpty }
    }

    /// Which of these people `name` is, each by all they go by: exactly that name first, then the same person in other words
    /// ("Lopez" is "Mr Lopez").
    static func whose(_ name: String, _ known: [[String]]) -> Int? {
        let n = name.trimmingCharacters(in: .whitespaces)
        if n.isEmpty { return nil }
        let low = n.lowercased()
        return known.firstIndex { $0.contains { $0.lowercased() == low } }
            ?? known.firstIndex { $0.contains { !$0.contains("@") && sameName($0, n) } }
    }

    /// Whose page this is: their People page's id, else one of the names.
    public static func find(_ all: [Person], ws: String?, name: String) -> Person? {
        if let ws { return all.first { $0.ws == ws } }
        let low = name.lowercased()
        return all.first { $0.name.lowercased() == low } ?? all.first { $0.names.contains { $0.lowercased() == low } }
    }

    /// The YAML between the two `---` of a page, nil when it has none.
    static func frontText(_ text: String) -> String? {
        var t = text
        if t.hasPrefix("\u{feff}") { t.removeFirst() }
        t = t.replacingOccurrences(of: "\r\n", with: "\n")
        guard t.hasPrefix("---\n") else { return nil }
        let rest = t.dropFirst(3)
        guard let end = rest.range(of: "\n---") else { return nil }
        return String(rest[rest.startIndex..<end.lowerBound]) + "\n"
    }

    /// The same person in other words (the laptop's mailside.rs same_name): the same name words, and a title or an initial counts
    /// only when both have one.
    static func sameName(_ a: String, _ b: String) -> Bool {
        func parts(_ s: String) -> (titles: Set<String>, initials: Set<String>, names: Set<String>) {
            var out: (titles: Set<String>, initials: Set<String>, names: Set<String>) = ([], [], [])
            for w in PersonPage.words(s) {
                if PersonPage.titles.contains(w) { out.titles.insert(w == "professor" ? "prof" : w) }
                else if w.count == 1 { out.initials.insert(w) }
                else { out.names.insert(w) }
            }
            return out
        }
        let x = parts(a), y = parts(b)
        return !x.names.isEmpty && x.names == y.names
            && (x.titles.isEmpty || y.titles.isEmpty || x.titles == y.titles)
            && (x.initials.isEmpty || y.initials.isEmpty || x.initials == y.initials)
    }

    // MARK: the core's rules

    /// The rows under `dates:` in some YAML.
    public static func read(_ yaml: String) -> [JSONValue] {
        // (most pages have none: the core isn't asked)
        yaml.contains("dates") ? RustCore.json(peopleDatesRead(yaml: yaml))?.array ?? [] : []
    }

    /// Someone's dates, the soonest first.
    public static func coming(_ p: Person, today: String) -> [Coming] {
        (RustCore.json(peopleDatesComing(person: p.json.text, today: today))?.array ?? []).map { v in
            Coming(title: word(v, "title"), what: word(v, "what"), day: word(v, "day"), days: Int(v["in"]?.number ?? 0), detail: v["detail"]?.string,
                   date: word(v, "date"), remind: v["remind"]?.number.map { Int($0) })
        }
    }

    /// Every day a date falls on, from…through, for the Calendar. Not one that an all-day event of a calendar already says that day
    /// (`told`: those events' days and titles), and none of a parked page.
    public static func events(_ people: [Person], from: String, through: String, told: [(day: String, title: String)]) -> [Event] {
        var out: [Event] = []
        for p in people where !p.parked {
            let who = p.json.text
            for v in RustCore.json(peopleDatesBetween(people: "[" + who + "]", from: from, to: through))?.array ?? [] {
                let day = word(v, "day"), what = word(v, "what")
                if told.contains(where: { $0.day == day && peopleDatesTold(person: who, what: what, title: $0.title) }) { continue }
                out.append(Event(person: word(v, "person"), ws: v["ws"]?.string, what: what, day: day, title: word(v, "title"),
                                 detail: v["detail"]?.string, key: word(v, "key")))
            }
        }
        return out
    }

    /// at most this many of them wait in iOS at once (it keeps 64 for the whole app)
    public static let most = 10
    /// a date's key is remembered this long once told (a reminder comes at most 60 days before its day)
    public static let toldDays = 70

    /// Each date's one reminder ahead as this device's notices, at `minute` (the daily notice's time): one whose time went by untold
    /// in a minute from now, up to the day itself, and never one whose key was `told`. The key is one a date a year.
    public static func notices(_ people: [Person], today: String, nowMinute: Int, minute: Int, told: Set<String>, days: Int = 45) -> [Reminder] {
        let text = JSONValue.array(people.filter { !$0.parked }.map(\.json)).text
        let last = Days.add(today, days)
        var out: [Reminder] = []
        for r in RustCore.json(peopleDatesReminders(people: text, today: today))?.array ?? [] {
            let key = word(r, "key"), fire = word(r, "fire")
            guard !key.isEmpty, Days.isIso(fire), fire <= last, !told.contains(key) else { continue }
            var day = fire, at = minute
            if day < today || (day == today && at <= nowMinute) {
                day = today
                at = nowMinute + 1
                // (the last minute of the day: the next look tells it, in that day's words)
                if at >= 24 * 60 { continue }
                // before the daily notice's time it waits for it
                at = max(at, minute)
            }
            var n = Reminder(id: key, kind: .date, day: day, minute: at, title: word(r, "title"), body: word(r, "words"), taskIds: [], keys: [key])
            n.link = link(ws: r["ws"]?.string, name: word(r, "person"))
            out.append(n)
        }
        out.sort { ($0.day, $0.minute, $0.id) < ($1.day, $1.minute, $1.id) }
        return Array(out.prefix(most))
    }

    // MARK: their page

    /// The link to someone's page: their People page's id, else their name (`NexusLinkTarget.person`).
    public static func link(ws: String?, name: String) -> String {
        let who = ws ?? name
        return "nexus://person/" + (who.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? who)
    }

    // MARK: the list and its form, in the laptop's words (PersonDates.tsx)

    public static let kinds = ["Birthday", "Anniversary", "Name day"]
    public static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    /// days before, nil is Off; one he wrote himself stands among them
    public static func leads(_ now: Int?) -> [Int?] {
        let usual = [0, 1, 3, 7, 14]
        guard let now, !usual.contains(now) else { return usual + [nil] }
        return (usual + [now]).sorted() + [nil]
    }
    public static func leadWord(_ n: Int?) -> String {
        guard let n else { return "Off" }
        return n == 0 ? "On the day" : n == 1 ? "1 day before" : "\(n) days before"
    }
    /// "14 March 2008 · reminder 3 days before"
    public static func line(_ d: Coming) -> String {
        let r: String = d.remind.map { $0 == 0 ? "reminder on the day" : "reminder " + leadWord($0) } ?? "no reminder"
        return dayWords(d.date) + " · " + r
    }
    static func dayWords(_ date: String) -> String {
        let f = Form.split(date)
        return "\(f.day) \(months[max(0, min(11, f.month - 1))])" + (f.year.isEmpty ? "" : " " + f.year)
    }

    public struct Form: Equatable {
        public var what: String
        public var day: Int
        public var month: Int
        /// empty when it isn't known
        public var year: String
        public var remind: Int? = 3

        /// a new one (`first`: they have no birthday yet, so it starts as one); its day and month are 0 until he picks them
        public init(first: Bool) {
            what = first ? "Birthday" : ""
            (day, month, year) = (0, 0, "")
        }
        public init(_ d: Coming) {
            what = d.what
            (day, month, year) = Self.split(d.date)
            remind = d.remind
        }
        static func split(_ date: String) -> (day: Int, month: Int, year: String) {
            let p = date.split(separator: "-").map(String.init)
            guard p.count >= 2 else { return (1, 1, "") }
            return (Int(p[p.count - 1]) ?? 1, Int(p[p.count - 2]) ?? 1, p.count == 3 ? p[0] : "")
        }
        /// how many days the month has (29 in February: a leap year's birthday is the 28th in the others)
        public static func length(_ month: Int) -> Int { month == 0 ? 31 : [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][max(0, min(11, month - 1))] }
        public var ready: Bool {
            !what.trimmingCharacters(in: .whitespaces).isEmpty && day > 0 && month > 0 && (year.isEmpty || year.count == 4) && problem == nil
        }
        /// a day the year didn't have
        public var problem: String? {
            guard month == 2, day == 29, year.count == 4, let y = Int(year), !(y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)) else { return nil }
            return "There was no 29 February in \(year)."
        }
        /// what `personDate` takes
        public var args: [(String, JSONValue)] {
            let md = String(format: "%02d-%02d", month, min(day, Self.length(month)))
            return [("what", .string(what.trimmingCharacters(in: .whitespaces))), ("day", .string(year.isEmpty ? md : year + "-" + md)),
                    ("remind", remind.map { .number(Double($0)) } ?? .string("off"))]
        }
    }

    /// `was` for a change or a removal of that date.
    public static func was(_ d: Coming) -> (String, JSONValue) { ("was", .object([("what", .string(d.what)), ("day", .string(d.date))])) }

    private static func word(_ v: JSONValue, _ k: String) -> String { v[k]?.string ?? "" }
}

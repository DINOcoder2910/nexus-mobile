import Foundation

/// One thing this device told him (Sources/Notices/NoticeBook.swift keeps them). `at` is milliseconds, as on the laptop.
public struct NoticeEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    /// the notification's own id in iOS, the same for a notice planned again at another time
    public var nid: String
    public var at: Double
    public var kind: String
    public var title: String
    public var body: String
    /// open, done, snooze: the buttons it has
    public var actions: [String]
    public var tasks: [String]
    /// waits for a press (an event, a reminder, a message, a call)
    public var sticky: Bool
    /// the focus mode that held it
    public var held: String?
    /// what he pressed: Done, Snoozed 10 min, Dismissed
    public var acted: String?
    /// who planned it, so planning again replaces only its own: plan, timer, snooze, once
    public var source: String
    /// what pressing it opens, when its kind alone doesn't say (a page alert's page)
    public var link: String?

    public init(nid: String, at: Double, kind: String, title: String, body: String = "", tasks: [String] = [], held: String? = nil,
                source: String = "once", actions: [String]? = nil, sticky: Bool? = nil, acted: String? = nil,
                link: String? = nil) {
        self.id = "\(nid)@\(Int(at / 1000))"
        self.nid = nid
        self.at = at
        self.kind = kind
        self.title = title
        self.body = body
        self.tasks = tasks
        self.held = (held ?? "").isEmpty ? nil : held
        self.source = source
        self.actions = actions ?? Self.actions(kind: kind, tasks: tasks.count)
        self.sticky = sticky ?? ["event", "remind", "message", "call"].contains(kind)
        self.acted = acted
        self.link = link
    }

    /// The laptop's buttons for each kind (notices.rs `actions`), for the kinds this device tells.
    public static func actions(kind: String, tasks: Int) -> [String] {
        switch kind {
        case "plan", "deadline", "remind": return tasks == 1 ? ["done", "snooze", "open"] : ["open", "snooze"]
        case "event": return ["open", "snooze"]
        case "nexus": return []
        default: return ["open"]
        }
    }

    /// the one task it is about
    public var task: String? { tasks.count == 1 ? tasks[0] : nil }

    /// The same notice again later (Snooze). Its iOS id ends ":snooze", so planning the list again leaves it alone.
    public func again(at: Double) -> NoticeEntry {
        let base: String = nid.replacingOccurrences(of: ":snooze", with: "")
        return NoticeEntry(nid: base + ":snooze", at: at, kind: kind, title: title, body: body, tasks: tasks, held: held, source: "snooze",
                           actions: actions, sticky: sticky, link: link)
    }
}

/// What this device told him and what it will: a planned one counts as come once its time has passed.
public struct NoticeLog: Codable, Equatable, Sendable {
    public static let most = 300
    public static let days = 14
    public var entries: [NoticeEntry]

    public init(entries: [NoticeEntry] = []) { self.entries = entries }

    /// The list handed to iOS: `source`'s entries still to come are replaced by it, what came stays.
    public mutating func plan(_ next: [NoticeEntry], source: String, now: Double) {
        entries.removeAll { $0.source == source && $0.at > now }
        for n in next where n.at > now { add(n) }
    }

    public mutating func add(_ n: NoticeEntry) {
        if !entries.contains(where: { $0.id == n.id }) { entries.append(n) }
    }

    public mutating func act(_ id: String, _ word: String?) {
        if let i = entries.firstIndex(where: { $0.id == id }) { entries[i].acted = word }
    }

    /// The one that came last under a notification's id: what a press on the notification itself is about.
    public func latest(nid: String, now: Double) -> NoticeEntry? {
        entries.filter { $0.nid == nid && $0.at <= now }.max { $0.at < $1.at }
    }

    public func came(_ now: Double) -> [NoticeEntry] { entries.filter { $0.at <= now }.sorted { $0.at > $1.at } }

    /// Takes away what came and hands it back, for Undo; what is still to come stays.
    public mutating func clear(_ now: Double) -> [NoticeEntry] {
        let gone: [NoticeEntry] = came(now)
        entries.removeAll { $0.at <= now }
        return gone
    }

    public mutating func trim(_ now: Double) {
        let since: Double = now - Double(Self.days) * 86_400_000
        let kept: [NoticeEntry] = came(now).filter { $0.at >= since }
        entries = Array(kept.prefix(Self.most)) + entries.filter { $0.at > now }.sorted { $0.at > $1.at }
    }
}

/// How Notifications sorts what came: nexus desktop/src/notices/groups.ts, rule for rule (NoticeGroupsTests has the laptop's cases).
/// What still needs a press is on top, then the day as it came: a focus mode's held notices together, the rest by part of the day
/// (older ones by day). What is over (pressed, a class that has started, a task done elsewhere) is counted apart.
public enum NoticeGroups {
    static let minute: Double = 60_000
    static let hour: Double = 3_600_000
    /// an unanswered one stops asking after a day (it stays in its group)
    static let asksFor: Double = 24 * hour
    /// notices held under one mode's name further apart than this were two times of it, when no end card says so
    static let apart: Double = 6 * hour
    /// a WhatsApp reply on its way can be stopped for a short while only
    static let sending: Double = 10 * minute

    public enum Kind: Sendable { case focus, part, day }

    public struct Group: Identifiable, Equatable, Sendable {
        public var id: String
        public var kind: Kind
        public var title: String
        /// a focus group of another day says which
        public var day: String
        /// the focus mode's name
        public var mode: String
        /// still there to read, newest first
        public var rows: [NoticeEntry] = []
        public var over: [NoticeEntry] = []
        /// everything that came in, the ones that need him included
        public var came = 0
        public var needs = 0
        public var from: Double
        public var to: Double
        /// when the focus ended, when its end card says so
        public var ended: Double?
        /// the day of its last notice: which tab it is read under
        public var on: String
    }

    /// The days Notifications is read by, one at a time.
    public enum Tab: String, CaseIterable, Sendable {
        case today, yesterday, earlier
        public var name: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    }

    public static func dayBefore(_ now: Double) -> String {
        guard let y = calendar.date(byAdding: .day, value: -1, to: date(now)) else { return "" }
        return dayOf(y.timeIntervalSince1970 * 1000)
    }

    public static func tabOf(_ day: String, now: Double) -> Tab {
        day == dayOf(now) ? .today : day == dayBefore(now) ? .yesterday : .earlier
    }

    /// What came in on a tab's days; a focus's end card is no notice of its own.
    public static func came(_ list: [NoticeEntry], in tab: Tab, now: Double) -> [NoticeEntry] {
        list.filter { endOf($0) == nil && tabOf(dayOf($0.at), now: now) == tab }
    }

    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }
    private static func date(_ ms: Double) -> Date { Date(timeIntervalSince1970: ms / 1000) }
    private static func parts(_ ms: Double) -> DateComponents {
        calendar.dateComponents([.year, .month, .day, .weekday, .hour, .minute], from: date(ms))
    }

    public static func dayOf(_ ms: Double) -> String {
        let p = parts(ms)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    /// 9:05am, 4pm
    public static func timeOf(_ ms: Double) -> String {
        let p = parts(ms)
        let h: Int = p.hour ?? 0
        let m: Int = p.minute ?? 0
        let clock: Int = h % 12 == 0 ? 12 : h % 12
        let minutes: String = m == 0 ? "" : String(format: ":%02d", m)
        return "\(clock)\(minutes)\(h < 12 ? "am" : "pm")"
    }

    /// what a pattern's groups hold in `s`
    private static func match(_ pattern: String, _ s: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (1..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } ?? "" }
    }

    /// when the class or event a notice announces starts ("in 10 min"); a quarter of an hour when it doesn't say
    public static func startsAt(_ n: NoticeEntry) -> Double {
        guard let m = match(#"\bin (\d+) ?(min|h)"#, "\(n.title) \(n.body)"), let k = Double(m[0]) else { return n.at + 15 * minute }
        return n.at + k * (m[1] == "h" ? hour : minute)
    }

    /// the mode whose end this card tells ("Study is off: 3 things waited")
    public static func endOf(_ n: NoticeEntry) -> String? {
        n.kind == "focus" ? match("^(.+) is off(?::|$)", n.title)?[0] : nil
    }

    public static func isOver(_ n: NoticeEntry, now: Double, done: (NoticeEntry) -> Bool) -> Bool {
        if n.acted != nil || endOf(n) != nil { return true }
        if n.kind == "event" && startsAt(n) <= now { return true }
        return n.task != nil && done(n)
    }

    public static func needsHim(_ n: NoticeEntry, now: Double, done: (NoticeEntry) -> Bool) -> Bool {
        if isOver(n, now: now, done: done) { return false }
        let age: Double = now - n.at
        if n.actions.contains("waCancel") { return age < sending }
        return age < asksFor && (n.sticky || (n.kind == "deadline" && n.actions.contains("done")))
    }

    /// "2 done, 1 started": what became of the ones that are over
    public static func overWords(_ list: [NoticeEntry]) -> String {
        var order: [String] = []
        var count: [String: Int] = [:]
        for n in list {
            let w: String
            if endOf(n) != nil { w = "focus ended" } else if let a = n.acted { w = actedWord(a) } else { w = n.kind == "event" ? "started" : "done" }
            if count[w] == nil { order.append(w) }
            count[w, default: 0] += 1
        }
        return order.map { w in w == "focus ended" && count[w] == 1 ? w : "\(count[w] ?? 0) \(w)" }.joined(separator: ", ")
    }

    public static func actedWord(_ acted: String) -> String {
        if acted == "Dismissed" { return "seen" }
        return acted.hasPrefix("Snoozed") ? "snoozed" : acted.lowercased()
    }

    private static func part(_ ms: Double) -> (String, String) {
        let h: Int = parts(ms).hour ?? 0
        if h < 5 { return ("night", "In the night") }
        if h < 12 { return ("morning", "This morning") }
        return h < 17 ? ("afternoon", "This afternoon") : ("evening", "This evening")
    }

    private static let week = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    private static func dayTitle(_ ms: Double, _ now: Double) -> String {
        let tab: Tab = tabOf(dayOf(ms), now: now)
        if tab != .earlier { return tab == .today ? "" : "Yesterday" }
        let p = parts(ms)
        return "\(week[(p.weekday ?? 1) - 1]) \(p.day ?? 0) \(months[(p.month ?? 1) - 1])"
    }

    private final class Making {
        var g: Group
        var all: [NoticeEntry] = []
        init(_ g: Group) { self.g = g }
    }

    /// The list sorted for reading: what needs him (newest first) and the groups (the one with the newest notice still in it first).
    /// `done`: the notice's task was ticked somewhere else. `modeOn`: the focus mode on now.
    public static func catchUp(_ list: [NoticeEntry], now: Double, modeOn: String? = nil,
                               done: (NoticeEntry) -> Bool = { _ in false }) -> (needs: [NoticeEntry], groups: [Group]) {
        var made: [Making] = []
        var byKey: [String: Making] = [:]
        var running: [String: Making] = [:]
        func into(_ key: String, _ n: NoticeEntry, _ make: () -> Group) -> Making {
            let m: Making = byKey[key] ?? {
                let x = Making(make())
                byKey[key] = x
                made.append(x)
                return x
            }()
            m.all.append(n)
            return m
        }
        for n in list.sorted(by: { $0.at < $1.at }) {
            let end: String? = endOf(n)
            if let held = n.held {
                let run: Making? = running[held].flatMap { n.at - $0.g.to < apart ? $0 : nil }
                let m = into(run?.g.id ?? "focus:\(held):\(n.id)", n) {
                    Group(id: "focus:\(held):\(n.id)", kind: .focus, title: "While \(held) was on", day: dayTitle(n.at, now), mode: held, from: n.at, to: n.at, on: dayOf(n.at))
                }
                m.g.to = n.at
                running[held] = m
            } else if let end, let run = running[end] {
                run.all.append(n)
                run.g.ended = n.at
                running[end] = nil
            } else {
                let tab: Tab = tabOf(dayOf(n.at), now: now)
                let old: Bool = tab == .earlier
                let p = part(n.at)
                // yesterday's are "Morning", "Evening"; the night's words fit both days
                let name: String = tab == .today || p.0 == "night" ? p.1 : p.0.prefix(1).uppercased() + p.0.dropFirst()
                let key: String = old ? "day:\(dayOf(n.at))" : "part:\(tab.rawValue):\(p.0)"
                let m = into(key, n) {
                    Group(id: key, kind: old ? .day : .part, title: old ? dayTitle(n.at, now) : name, day: "", mode: "", from: n.at, to: n.at, on: dayOf(n.at))
                }
                m.g.to = n.at
            }
        }
        // the mode on now is still going: its latest group says so
        if let modeOn, let on = running[modeOn], now - on.g.to < apart { on.g.title = "While \(modeOn) is on" }
        var needs: [NoticeEntry] = []
        var out: [Group] = []
        for m in made {
            var g: Group = m.g
            if let last = m.all.last { g.on = dayOf(last.at) }
            for n in m.all.reversed() {
                if endOf(n) == nil { g.came += 1 }
                if needsHim(n, now: now, done: done) { needs.append(n); g.needs += 1 }
                else if isOver(n, now: now, done: done) { g.over.append(n) }
                else { g.rows.append(n) }
            }
            if !g.rows.isEmpty || !g.over.isEmpty { out.append(g) }
        }
        return (needs.sorted { $0.at > $1.at }, out.sorted { newest($0) > newest($1) })
    }

    private static func newest(_ g: Group) -> Double { max(g.rows.first?.at ?? 0, g.over.first?.at ?? 0) }

    /// A day drawn along one line: each notice in a column by its time (a column holds what came close together), the hours under it and
    /// the times a focus held notices. Today ends now, another day on the hour after its last notice; it is at least four hours long.
    /// Places are parts of the width, 0 to 1.
    public struct DayLine: Equatable, Sendable {
        public struct Column: Equatable, Sendable { public var x: Double; public var list: [NoticeEntry] }
        public struct Hour: Equatable, Sendable { public var x: Double; public var label: String }
        public struct Span: Equatable, Sendable { public var x: Double; public var w: Double; public var name: String; public var n: Int }
        public var start: Double
        public var end: Double
        public var cols: [Column]
        public var hours: [Hour]
        public var spans: [Span]
        /// where now is on it: 1, or less just after midnight; nil on another day
        public var nowAt: Double?

        public var list: [NoticeEntry] { cols.flatMap(\.list) }

        /// "15 came in since 8:10am"
        public var said: String {
            let all: [NoticeEntry] = list
            let first: Double = all.map(\.at).min() ?? start
            return "\(all.count) came in \(all.count > 1 ? "since" : "at") \(NoticeGroups.timeOf(first))"
        }
    }

    /// `day`: which one, today when nil. `hours`: how many of them fit under the line; `clear`: the part kept free before "now", or at
    /// another day's right end (a phone's is wider).
    public static func dayLine(_ list: [NoticeEntry], now: Double, columns: Int, groups: [Group] = [], day: String? = nil, hours most: Int = 9,
                               clear: Double = 1.0 / 24) -> DayLine? {
        let which: String = day ?? dayOf(now)
        let isToday: Bool = which == dayOf(now)
        let came: [NoticeEntry] = list.filter { dayOf($0.at) == which && $0.at <= now && endOf($0) == nil }.sorted { $0.at < $1.at }
        guard let oldest = came.first, let newest = came.last, columns > 0 else { return nil }
        func hourOf(_ ms: Double) -> Double { calendar.dateInterval(of: .hour, for: date(ms)).map { $0.start.timeIntervalSince1970 * 1000 } ?? ms }
        let midnight: Date = calendar.startOfDay(for: date(oldest.at))
        let next: Double = (calendar.date(byAdding: .day, value: 1, to: midnight) ?? midnight).timeIntervalSince1970 * 1000
        let last: Double = isToday ? now : min(next, hourOf(newest.at + hour))
        let start: Double = max(midnight.timeIntervalSince1970 * 1000, hourOf(min(oldest.at, last - 4 * hour)))
        let end: Double = max(last, start + 4 * hour)
        let long: Double = end - start
        func col(_ ms: Double) -> Int { min(columns - 1, Int(((ms - start) / long * Double(columns)).rounded(.down))) }
        var by: [Int: [NoticeEntry]] = [:]
        for n in came { by[col(n.at), default: []].append(n) }
        let cols: [DayLine.Column] = by.keys.sorted().map { .init(x: (Double($0) + 0.5) / Double(columns), list: by[$0] ?? []) }
        let nowAt: Double? = isToday ? (now - start) / long : nil
        let step: Double = [1, 2, 3, 4, 6, 8].first { long / hour / $0 <= Double(most) } ?? 12
        var marks: [DayLine.Hour] = []
        var t: Double = start
        while (t - start) / long < (nowAt ?? 1) - clear {
            marks.append(.init(x: (t - start) / long, label: timeOf(t)))
            t += step * hour
        }
        let spans: [DayLine.Span] = groups.filter { $0.kind == .focus && $0.to >= start && $0.from <= end }.map { g in
            let a: Double = Double(col(max(start, g.from))) / Double(columns)
            let b: Double = Double(col(min(end, g.ended ?? g.to)) + 1) / Double(columns)
            return .init(x: a, w: b - a, name: g.mode, n: g.came)
        }
        return DayLine(start: start, end: end, cols: cols, hours: marks, spans: spans, nowAt: nowAt)
    }

    private static let numbers = ["no", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]

    /// "Today Claude added two tasks and drafted one reply." (the laptop's notices/Brief.tsx `didWords`); empty when it did nothing.
    /// `did`: what each thing was, "task", "reply" or another word.
    public static func didWords(_ did: [String]) -> String {
        func many(_ n: Int, _ one: String, _ more: String) -> String { "\(n < numbers.count ? numbers[n] : String(n)) \(n == 1 ? one : more)" }
        let tasks: Int = did.filter { $0 == "task" }.count
        let replies: Int = did.filter { $0 == "reply" }.count
        let rest: Int = did.count - tasks - replies
        var l: [String] = []
        if tasks > 0 { l.append("added " + many(tasks, "task", "tasks")) }
        if replies > 0 { l.append("drafted " + many(replies, "reply", "replies")) }
        if rest > 0 { l.append("did " + (l.isEmpty ? many(rest, "thing", "things") : many(rest, "other thing", "other things"))) }
        guard let end = l.last else { return "" }
        return "Today Claude " + (l.count > 1 ? l.dropLast().joined(separator: ", ") + " and " + end : end) + "."
    }
}

/// What a focus mode lets through, in words (nexus desktop/src/notices/Focus.tsx `throughWords`); on this device the rest comes
/// without a sound, so it says so.
public enum FocusWords {
    public static func through(kinds: [String], people: [String], chats: Bool) -> String {
        var all: [String] = kinds.map { $0 == "My reminders" ? "your reminders" : $0 } + people
        if chats { all.append("the chats you follow") }
        guard !all.isEmpty else { return "Everything comes quietly." }
        let shown: [String] = all.count > 5 ? Array(all.prefix(4)) + ["\(all.count - 4) more"] : all
        // names and brands keep their capital; the rest reads as a sentence
        let plain: [String] = ["Calendar", "Calls", "Deadlines", "Planned", "Mail", "Messages", "What", "Phone", "Everything"]
        let words: [String] = shown.map { w in plain.contains { w.hasPrefix($0) } && kinds.contains(w) ? w.prefix(1).lowercased() + w.dropFirst() : w }
        let said: String = words.count > 1 ? words.dropLast().joined(separator: ", ") + " and " + (words.last ?? "") : words[0]
        let come: String = all.count > 1 || said.hasSuffix("s") ? "come" : "comes"
        return "\(said.prefix(1).uppercased())\(said.dropFirst()) \(come) through, the rest comes quietly."
    }
}

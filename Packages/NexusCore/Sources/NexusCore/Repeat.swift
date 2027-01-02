import Foundation

/// A task's repeat (`every:`) as the file has it: `day`, `weekdays` or `week` (on its days), or one longer than a week: `N weeks` (2-52),
/// `month` or `N months` (2-24), `year` or `N years` (2-10), counted from `from` (the first day it can fall on), else from the task's
/// added or first planned day. A month's `on` is a day number (a short month uses its last day), `last`, `2 tue` or `last fri`; a
/// year's is `MM-DD`; with none, the day of `from`. Each has an optional `until`, its last day.
///
/// The rule is the laptop's core repeat.rs, in Swift (so the built library need not know the longer ones); the shared cases in
/// `Fixtures/shared/repeat` hold both to the same answers.
public struct Repeat: Hashable {
    public var freq: String
    public var on: [String]
    public var until: String?
    public var from: String?

    public init(freq: String, on: [String] = [], until: String? = nil, from: String? = nil) {
        self.freq = freq; self.on = on; self.until = until; self.from = from
    }

    public enum Unit: String { case weeks, months, years }

    /// "2 weeks", "month", "3 months", "year" as how many of what; nil for a repeat of a week or less, or none.
    public static func long(_ freq: String) -> (n: Int, unit: Unit)? {
        let w = freq.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        if w == ["month"] { return (1, .months) }
        if w == ["year"] { return (1, .years) }
        guard w.count == 2, w[0].utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }), let n = Int(w[0]), let u = Unit(rawValue: w[1]) else { return nil }
        let most = switch u { case .weeks: 52; case .months: 24; case .years: 10 }
        return n >= 2 && n <= most ? (n, u) : nil
    }
    public static func isLong(_ freq: String) -> Bool { long(freq) != nil }
    public var isLong: Bool { Self.isLong(freq) }
    public var unit: Unit? { Self.long(freq)?.unit }

    /// `on` as one line of words, as the laptop keeps it
    var onWords: String { on.joined(separator: ", ").lowercased().trimmingCharacters(in: .whitespaces) }

    // MARK: the rule

    /// Which day of its month or year a longer repeat falls on (`weeks`: on `Rule.days`).
    enum On: Hashable { case weeks, day(Int), last, nth(Int, Int), lastOf(Int), date(Int, Int) }

    /// Every `n` weeks, months or years, counted from `start` (nil: a hand-written one with no day to count from, which never has a missed day).
    public struct Long: Hashable {
        var n: Int
        var on: On
        var start: String?
    }

    /// A repeat read: the weekdays it falls on (0 = Sunday; nil = every day), its last day, and `long` for one longer than a week.
    public struct Rule: Hashable {
        public var freq: String
        public var days: [Int]?
        public var until: String?
        public var long: Long?
    }

    static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
    static let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    /// "fri", "thurs", "monday" as 0 = Sunday; fewer than three letters are none
    static func weekday(_ w: some StringProtocol) -> Int? { w.count < 3 ? nil : weekdays.firstIndex { $0.hasPrefix(w) } }

    /// "mon, wed" or "mon wed" as their numbers; nil when one isn't a day
    private static func weekdayList(_ s: String) -> [Int]? {
        var out: [Int] = []
        for w in s.split(whereSeparator: { $0 == "," || $0.isWhitespace }) {
            guard let d = weekday(w) else { return nil }
            out.append(d)
        }
        return out
    }

    /// The rule (`anchor`: the task's added day, else its first planned day), nil when it isn't one.
    public func rule(anchor: String?) -> Rule? {
        let until = self.until.flatMap { $0.isEmpty ? nil : $0 }
        if let until, !Days.isIso(until) { return nil }
        switch freq.lowercased() {
        case "day": return Rule(freq: "day", days: nil, until: until, long: nil)
        case "weekdays": return Rule(freq: "weekdays", days: [1, 2, 3, 4, 5], until: until, long: nil)
        case "week":
            guard var ds = Self.weekdayList(onWords) else { return nil }
            if ds.isEmpty, let anchor, Days.isIso(anchor) { ds = [Days.weekday(anchor)] }
            return Rule(freq: "week", days: ds.isEmpty ? nil : ds, until: until, long: nil)
        default: return longRule(until: until, anchor: anchor)
        }
    }

    private func longRule(until: String?, anchor: String?) -> Rule? {
        guard let (n, unit) = Self.long(freq) else { return nil }
        var start: String?
        if let from, !from.isEmpty {
            guard Days.parts(from) != nil else { return nil }
            start = from
        } else if let anchor, Days.parts(anchor) != nil {
            start = anchor
        }
        if n > 1 && start == nil { return nil }
        let words = freq.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if unit == .weeks {
            guard let start, var ds = Self.weekdayList(onWords) else { return nil }
            if ds.isEmpty { ds = [Days.weekday(start)] }
            return Rule(freq: words, days: ds, until: until, long: Long(n: n, on: .weeks, start: start))
        }
        guard let on = Self.longOn(unit, onWords, start: start) else { return nil }
        return Rule(freq: words, days: nil, until: until, long: Long(n: n, on: on, start: start))
    }

    private static func longOn(_ unit: Unit, _ on: String, start: String?) -> On? {
        let w = on.split(whereSeparator: \.isWhitespace).map(String.init)
        if unit == .years {
            if w.isEmpty { return start.flatMap(Days.parts).map { .date($0.1, $0.2) } }
            guard w.count == 1, let d = Days.parts("2000-" + w[0]) else { return nil }
            return .date(d.1, d.2)
        }
        switch w.count {
        case 0: return start.flatMap(Days.parts).map { .day($0.2) }
        case 1:
            if w[0] == "last" { return .last }
            guard let n = Int(w[0]), n >= 1, n <= 31 else { return nil }
            return .day(n)
        case 2:
            guard let d = weekday(w[1]) else { return nil }
            if w[0] == "last" { return .lastOf(d) }
            guard let n = Int(w[0]), n >= 1, n <= 4 else { return nil }
            return .nth(n, d)
        default: return nil
        }
    }

    /// The next day from `today` it falls on, or nil when it is no rule. `live` is false once that is after `until`.
    public func next(today: String, anchor: String?) -> (day: String, live: Bool)? { rule(anchor: anchor)?.next(today) }
    /// Whether it falls on `day`, not after `until` (false when it is no rule).
    public func falls(on day: String, anchor: String?) -> Bool { rule(anchor: anchor)?.falls(on: day) ?? false }

    // MARK: setting one

    /// The first day on or after `base` a longer repeat falls on, counting from `base`: what its `from` is when it is made. Nil for
    /// the short ones and for no rule.
    public static func first(freq: String, on: [String], base: String) -> String? {
        guard let (_, unit) = long(freq) else { return nil }
        // "every 3 months on the 1st", said on the 20th, starts on the coming 1st: as every month would, then counted from there
        let one = switch unit { case .weeks: freq; case .months: "month"; case .years: "year" }
        guard let r = Repeat(freq: one, on: on, from: base).rule(anchor: nil) else { return nil }
        if unit != .weeks { return r.next(base)?.day }
        // (the first of its weekdays, though the week after: that one is its first week)
        return (0..<7).map { Days.add(base, $0) }.first { r.days?.contains(Days.weekday($0)) ?? false }
    }

    /// The `from` of a longer repeat `r` about to be set on `t`, when none is given (the laptop's tasks.rs `repeat_from`): the one it has
    /// while how often stays the same (the same day too: as it is; another day: the next of the new ones, in step with the old), else
    /// the first it falls on from the task's own coming day, or from today. So setting one never makes an old day missed.
    public static func starting(_ t: NexusTask, _ r: Repeat, today: String) -> String? {
        if let had = t.every, had.freq == r.freq {
            if had.onWords == r.onWords { return had.from }
            return Repeat(freq: r.freq, on: r.on, from: had.from ?? t.repeatAnchor).rule(anchor: nil)?.next(today)?.day
        }
        return first(freq: r.freq, on: r.on, base: t.comingDay(today) ?? today)
    }

    // MARK: ticks

    /// Days more than this before today drop off a repeat's `ticked:` list when it is written.
    public static let keepTickedDays = 14

    /// The `ticked:` list after a tick (`done`) or untick of `day`: sorted, each day once, days before `today` - 14 dropped. `long` (a
    /// repeat longer than a week): its newest tick up to today stays however old, or that day would come back as missed.
    public static func ticked(_ list: [String], day: String, done: Bool, today: String, long: Bool = false) -> [String] {
        let from = Days.isIso(today) ? Days.add(today, -keepTickedDays) : ""
        var all = Set(list.filter { Days.isIso($0) && $0 != day })
        if done, Days.isIso(day) { all.insert(day) }
        let newest = long ? all.filter { $0 <= today }.max() : nil
        return all.filter { $0 >= from || $0 == day || $0 == newest }.sorted()
    }
}

extension NexusTask {
    /// The task's own day a new repeat starts from: its planned day or deadline still to come.
    public func comingDay(_ today: String) -> String? {
        (plannedDays + (due.map { [$0] } ?? [])).filter { Days.isIso($0) && $0 >= today }.min()
    }
}

// MARK: - which days

/// The remainder that is never negative.
private func mod(_ a: Int, _ n: Int) -> Int { ((a % n) + n) % n }

extension Repeat.Long {
    /// The day it falls on in the month counted `k` from year 0 (a yearly one: in that month's year), in phase or not.
    private func day(in k: Int) -> String {
        let y = (k - mod(k, 12)) / 12, m = mod(k, 12) + 1
        let len = Days.length(y, m)
        func at(_ d: Int) -> String { Days.text(y, m, d) }
        switch on {
        case .date(let m, let d): return Days.text(y, m, min(d, Days.length(y, m)))
        case .day(let d): return at(min(d, len))
        case .nth(let n, let wd): return at(1 + mod(wd - Days.weekday(at(1)), 7) + (n - 1) * 7)
        case .lastOf(let wd): return at(len - mod(Days.weekday(at(len)) - wd, 7))
        case .last, .weeks: return at(len)
        }
    }

    /// Its day nearest to `day`: the first from it on (`dir` 1) or the last up to it (-1), not before `start`.
    fileprivate func seek(_ days: [Int], _ day: String, _ dir: Int) -> String? {
        var from = day
        if let start, from < start {
            if dir < 0 { return nil }
            from = start
        }
        guard let (y, m, d) = Days.parts(from) else { return nil }
        let found = on == .weeks ? week(days, Days.number(y, m, d), dir) : month(y, m, from, dir)
        return found.flatMap { f in start.map { f >= $0 } ?? true ? f : nil }
    }

    private func week(_ days: [Int], _ from: Int, _ dir: Int) -> String? {
        guard let (y, m, d) = start.flatMap(Days.parts) else { return nil }
        // 1970-01-01, day 0, was a Thursday; weeks start on Monday
        func week(_ n: Int) -> Int { (n + 3 - mod(n + 3, 7)) / 7 }
        let first = week(Days.number(y, m, d))
        for i in 0...(n * 7 + 7) {
            let at = from + i * dir
            if mod(week(at) - first, n) == 0, days.contains(mod(at + 4, 7)) {
                let c = Days.civil(at)
                return Days.text(c.0, c.1, c.2)
            }
        }
        return nil
    }

    private func month(_ y: Int, _ m: Int, _ from: String, _ dir: Int) -> String? {
        var yearly = false
        if case .date = on { yearly = true }
        let step = yearly ? 12 : 1
        let at = yearly ? y * 12 : y * 12 + m - 1
        var first = 0
        if let s = start.flatMap(Days.parts) { first = yearly ? s.0 : s.0 * 12 + s.1 - 1 }
        for i in 0...(n * 2) {
            let k = at + i * step * dir
            guard mod(k / step - first, n) == 0 else { continue }
            let d = day(in: k)
            if dir > 0 ? d >= from : d <= from { return d }
        }
        return nil
    }
}

extension Repeat.Rule {
    private func live(_ day: String) -> Bool { until.map { day <= $0 } ?? true }

    /// Whether it falls on `day` (one of its days, not after `until`).
    public func falls(on day: String) -> Bool {
        if long != nil { return Days.isIso(day) && live(day) && next(day)?.day == day }
        return live(day) && (days?.contains(Days.weekday(day)) ?? true)
    }

    /// The first of its days from `day` on, and whether that is still live (not after `until`).
    public func next(_ day: String) -> (day: String, live: Bool)? {
        if let long { return long.seek(days ?? [], day, 1).map { ($0, live($0)) } }
        for i in 0..<7 {
            let d = Days.add(day, i)
            if days?.contains(Days.weekday(d)) ?? true { return (d, live(d)) }
        }
        return nil
    }

    private func liveNext(_ day: String) -> String? { next(day).flatMap { $0.live ? $0.day : nil } }

    /// A longer repeat's last day up to `day` (itself when it falls then).
    private func last(_ day: String) -> String? { long?.seek(days ?? [], day, -1) }

    /// The missed day a longer repeat still waits on, on `today`: its last day before today, unless that day or a later one is ticked,
    /// today is one of its days, or it is over. A repeat of a week or less never has one: it comes back anyway.
    public func missed(_ ticked: [String], today: String) -> String? {
        guard long?.start != nil, live(today), let d = last(today), d != today else { return nil }
        return ticked.contains { $0 >= d } ? nil : d
    }

    /// The day a tick on `day` records: a missed day still waiting first, else its next day from `day`; nil once it is over.
    public func tickDay(_ ticked: [String], day: String) -> String? { missed(ticked, today: day) ?? liveNext(day) }

    /// The ticked day an untick on `day` takes out: `day`, else the day a tick on `day` records, when ticked; for a longer repeat else
    /// the newest tick from its last day on.
    public func untickDay(_ ticked: [String], day: String) -> String? {
        if ticked.contains(day) { return day }
        if let d = liveNext(day), ticked.contains(d) { return d }
        guard let last = last(day) else { return nil }
        return ticked.filter { $0 >= last }.max()
    }

    /// Whether its row on `day` is done with: that day is ticked, or, for a longer one only planned then, the day of its nearest to it
    /// (the 31st's rent planned for the 5th goes when the 31st is ticked; planned for the 20th it is the next one's).
    public func rowDone(_ ticked: [String], day: String) -> Bool {
        if ticked.contains(day) { return true }
        guard long != nil, !ticked.isEmpty else { return false }
        let a = last(day), b = next(Days.add(day, 1))?.day
        if let a, let b { return ticked.contains(Days.between(a, day) <= Days.between(day, b) ? a : b) }
        return (a ?? b).map { ticked.contains($0) } ?? false
    }

    // MARK: words

    private static func nth(_ n: Int) -> String {
        if (11...13).contains(n % 100) { return "\(n)th" }
        switch n % 10 { case 1: return "\(n)st"; case 2: return "\(n)nd"; case 3: return "\(n)rd"; default: return "\(n)th" }
    }
    private static func name(_ d: Int) -> String { Repeat.weekdays[mod(d, 7)].capitalized }

    /// " on Monday, Wednesday and Friday"
    private var onDays: String {
        let names = Set(days ?? []).sorted { mod($0 + 6, 7) < mod($1 + 6, 7) }.map(Self.name)
        guard let last = names.last else { return "" }
        return names.count == 1 ? " on " + last : " on " + names.dropLast().joined(separator: ", ") + " and " + last
    }

    /// In plain words, the same on both apps: "Daily", "Weekly on Monday and Friday", "Every 2 weeks on Friday", "Monthly on the 1st",
    /// "Yearly on 14 March", each with its "until 19 Dec 2026".
    public var words: String {
        var s: String
        if let long {
            s = freq == "month" ? "Monthly" : freq == "year" ? "Yearly" : "Every " + freq
            switch long.on {
            case .weeks: s += onDays
            case .day(let d): s += " on the " + Self.nth(d)
            case .last: s += " on the last day"
            case .nth(let n, let d): s += " on the \(Self.nth(n)) \(Self.name(d))"
            case .lastOf(let d): s += " on the last " + Self.name(d)
            case .date(let m, let d): s += " on \(d) \(Repeat.monthNames[m - 1])"
            }
        } else {
            s = freq == "day" ? "Daily" : freq == "weekdays" ? "Weekdays" : "Weekly" + onDays
        }
        if let until, let (y, m, d) = Days.parts(until) { s += " until \(d) \(Days.months[m - 1]) \(y)" }
        return s
    }
}

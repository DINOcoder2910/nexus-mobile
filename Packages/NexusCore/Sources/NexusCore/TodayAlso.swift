import Foundation

/// Also today (Dec 28 2026, the laptop's TodayAlso.tsx with its words): what the other places want from him today, as one line of
/// small buttons, only those that have something, in this order.
public enum TodayAlso {
    public enum Key: String, CaseIterable, Sendable { case learn, cards, study, replies, mail, tabs, habits, wins, others, sometime, working, since }

    public struct Thing: Equatable, Identifiable, Sendable {
        public let key: Key
        public let say: String
        public var id: Key { key }
        public init(_ key: Key, _ say: String) { self.key = key; self.say = say }
    }

    /// what each place has
    public struct Facts: Equatable, Sendable {
        /// the lessons to carry on, by title, and Learn's checks to try again
        public var lessons: [String] = [], checks = 0
        public var cards = 0
        /// the other practice due, and whether that is Oral practice alone
        public var practice = 0, oralOnly = false
        public var replies: [Reply] = []
        public var mail = 0, tabs = 0
        public var habitsKept = 0, habits = 0
        public var wins = 0, others = 0
        /// with no day yet, and how many of them say a week
        public var sometime = 0, weeks = 0
        public var working: [String] = []
        public var since = false
        public init() {}
    }

    public struct Reply: Equatable, Sendable {
        public var from: String, call: Bool
        public init(from: String, call: Bool) { self.from = from; self.call = call }
    }

    static func many(_ n: Int, _ one: String, _ more: String? = nil) -> String { "\(n) \(n == 1 ? one : more ?? one + "s")" }

    public static func things(_ f: Facts) -> [Thing] {
        var out: [Thing] = []
        let learn = f.lessons.count + f.checks
        if learn > 0 { out.append(Thing(.learn, learn == 1 && f.checks == 0 ? "Carry on: \(f.lessons[0])" : "\(learn) from Learn")) }
        if f.cards > 0 { out.append(Thing(.cards, many(f.cards, "card") + " due")) }
        if f.practice > 0 { out.append(Thing(.study, f.practice == 1 && f.oralOnly ? "Oral practice" : "From study, \(f.practice)")) }
        if let r = f.replies.first { out.append(Thing(.replies, f.replies.count == 1 ? "\(r.call ? "Call" : "Reply to") \(r.from)" : many(f.replies.count, "reply", "replies"))) }
        if f.mail > 0 { out.append(Thing(.mail, "\(f.mail) mail back today")) }
        if f.tabs > 0 { out.append(Thing(.tabs, many(f.tabs, "tab") + " back today")) }
        if f.habits > 0 { out.append(Thing(.habits, "Habits, \(f.habitsKept) of \(f.habits)")) }
        if f.wins > 0 { out.append(Thing(.wins, many(f.wins, "quick win"))) }
        if f.others > 0 { out.append(Thing(.others, "\(f.others) due from others")) }
        if f.sometime > 0 {
            let span = f.weeks == f.sometime ? "This week" : f.weeks > 0 ? "This week and month" : "This month"
            out.append(Thing(.sometime, "\(span), \(f.sometime) with no day"))
        }
        if !f.working.isEmpty { out.append(Thing(.working, f.working.count == 1 ? "Working on: \(f.working[0])" : "Working on \(f.working.count)")) }
        if f.since { out.append(Thing(.since, "Since yesterday")) }
        return out
    }
}

/// The day's hours drawn down a column (the laptop's TodayDay.tsx): 8am to 10pm, stretched to whatever starts earlier or ends later,
/// each hour as tall as makes those fill the height it has, never under `least`. The night after them, to the end of the app's day,
/// follows below at the same scale.
public struct DayScale: Equatable, Sendable {
    /// whole hours past midnight: the first drawn, the last of those fitted, and the last drawn
    public let first: Int, fitted: Int, last: Int
    /// how tall an hour is
    public let hour: Double

    /// an hour is never drawn shorter than this
    public static let least: Double = 30
    /// how tall it is where nothing says how much room there is
    public static let usual: Double = 40
    /// the first hour's words stand half over its line, the last one's half under it
    public static let inset: Double = 9

    /// `spans`: what stands on the day. `now`: minutes past midnight, over 24 h late at night. `night`: the hour the app's day ends (28).
    /// `height`: the room the column has.
    public init(_ spans: [TodayPlan.Span], now: Int? = nil, night: Int, height: Double? = nil) {
        let from = spans.map(\.start).min() ?? 8 * 60
        let to = max(spans.map(\.end).max() ?? 0, now ?? 0)
        first = max(0, min(8, from / 60))
        fitted = min(night, max(22, (to + 59) / 60))
        last = max(night, fitted)
        let n = Double(fitted - first)
        if let height {
            let each: Double = (height - 2 * Self.inset) / n
            hour = max(Self.least, (each * 100).rounded(.down) / 100)
        } else {
            hour = Self.usual
        }
    }

    /// the whole of it, the night too
    public var height: Double { Double(last - first) * hour + 2 * Self.inset }
    public func y(_ minute: Int) -> Double { Self.inset + Double(minute - first * 60) / 60 * hour }
    public func tall(_ minutes: Int) -> Double { max(18, Double(minutes) / 60 * hour - 2) }
    /// The time at `y`, to the quarter hour. A task's time is a clock time on its day, so it lands before midnight.
    public func minute(at y: Double) -> Int {
        let m = Double(first * 60) + (y - Self.inset) / hour * 60
        return min(max(Int((m / 15).rounded()) * 15, first * 60), min(last, 24) * 60 - 15)
    }
}

extension TodayPlan.Day {
    /// The list as Today reads it: by time, a time Claude suggests counting as one, then what has none in his own order.
    public var byTime: [NexusTask] {
        let suggested = Dictionary(suggestions.map { ($0.id, $0.span.start) }, uniquingKeysWith: { a, _ in a })
        let at = { (t: NexusTask) -> Int in DayOrder.minutes(self.time(t), dayStart: Days.dayStartHour) ?? suggested[t.id] ?? .max }
        let rows: [(i: Int, at: Int, t: NexusTask)] = list.enumerated().map { ($0.offset, at($0.element), $0.element) }
        return rows.sorted { $0.at == $1.at ? $0.i < $1.i : $0.at < $1.at }.map { $0.t }
    }

    /// the untimed ones of it but `id`, as the order he drags is kept
    public func order(without id: String) -> [String] { byTime.filter { time($0) == nil && $0.id != id }.map(\.id) }
}

extension WeekPlan {
    /// Spread them out: each slipped task on its roomiest day before its deadline, one after the other so each counts what the last one
    /// took (the backend's `planFit`, nexus improve.rs, asked for each in turn on the laptop). `days`: today and the 13 after it.
    public static func spread(_ tasks: [NexusTask], days: [Day], off: Set<String>, today: String) -> [(task: NexusTask, to: String)] {
        var room: [(day: String, left: Int)] = days.filter { $0.date >= today && !off.contains($0.date) }.map { ($0.date, $0.free - $0.load) }
        return tasks.map { t in
            let est = TodayPlan.minutes(t), need = max(30, est)
            let to: String
            if let due = t.due, due <= today {
                to = room.first { $0.left >= need }?.day ?? today
            } else {
                let fits = room.filter { d in d.left >= need && (t.due.map { d.day < $0 } ?? true) }
                var best = fits.first
                for d in fits where d.left > (best?.left ?? 0) { best = d }
                to = best?.day ?? room.first { $0.day == t.due && $0.left >= need }?.day ?? today
            }
            if let i = room.firstIndex(where: { $0.day == to }) { room[i].left -= est }
            return (t, to)
        }
    }
}

import Foundation

/// The room of Study with friends (the laptop's friends/StudyFriends.tsx): a lamp a person, its ring today's time against the group's
/// goal, lit while they study; how many lamps stand in a row; and how many days in a row someone has studied.
public enum StudyRoom {
    /// a day counts toward days in a row from this much study
    public static let rowDayMs: Double = 30 * 60_000

    /// how many days in a row, and the last of them (YYYY-MM-DD)
    public struct Row: Equatable, Sendable {
        public var days: Int
        public var last: String
        public init(days: Int, last: String) { self.days = days; self.last = last }
    }

    /// Each person's days in a row with at least half an hour studied, from the totals kept in the group (the laptop's `in_a_row`).
    public static func inARow(_ lines: [JSONValue]) -> [String: Row] {
        var days: [String: Set<String>] = [:]
        for l in lines {
            guard let m = l["m"], m["t"]?.string == "tally", (m["ms"]?.number ?? 0) >= rowDayMs else { continue }
            guard let day = m["day"]?.string, Days.isIso(day) else { continue }
            days[l["from"]?.string ?? "", default: []].insert(day)
        }
        var out: [String: Row] = [:]
        for (who, set) in days {
            guard let last = set.max() else { continue }
            var n = 1
            while set.contains(Days.add(last, -n)) { n += 1 }
            out[who] = Row(days: n, last: last)
        }
        return out
    }

    /// The days to show: only while the last is today or yesterday, and from two on; else nil.
    public static func daysInARow(_ r: Row?, today: String) -> Int? {
        guard let r, r.days > 1, r.last >= Days.add(today, -1) else { return nil }
        return r.days
    }

    /// The ring's share, 0 to 1: against the group's goal, or without one against whoever did most today.
    public static func ring(ms: Double, goalMs: Double, most: Double) -> Double {
        let full: Double = goalMs > 0 ? goalMs : most
        guard ms > 0, full > 0 else { return 0 }
        return min(1, ms / full)
    }

    /// A friend's time in a range ("day", "week", "month") with what their running timer added since their last total.
    public static func time(_ t: StudyFold.Tally?, live: StudyFold.Live?, range: String, today: String, now: Double) -> Double {
        let base: Double = StudyFold.spent(t, range: range, today: today)
        guard let live, live.brk == nil else { return base }
        return base + max(0, now - max(live.since, t?.at ?? 0))
    }

    /// Lamps in a row: everyone up to six people, two rows for more; where that many don't fit (`least` points each, `gap` between)
    /// as many as do, the rows as even as they go: four people where three fit stand two and two.
    public static func perRow(people: Int, width: Double, least: Double, gap: Double) -> Int {
        guard people > 0 else { return 1 }
        let wanted: Int = people <= 6 ? people : (people + 1) / 2
        let fits: Int = max(1, min(6, Int((width + gap) / (least + gap))))
        if wanted <= fits { return wanted }
        let rows: Int = (people + fits - 1) / fits
        return (people + rows - 1) / rows
    }

    /// The people of each row, by their place.
    public static func rows(people: Int, perRow: Int) -> [Range<Int>] {
        stride(from: 0, to: people, by: max(1, perRow)).map { $0..<min(people, $0 + max(1, perRow)) }
    }

    /// How long, in a lamp's words: "just started", "18 min", "1h 5m".
    public static func spell(_ ms: Double) -> String {
        if ms < 60_000 { return "just started" }
        return ms < 3_600_000 ? "\(Int(ms / 60_000)) min" : TimeLog.spent(ms / 1000)
    }

    /// Each friend's own colour in a group, the same on their lamp and their bar, by their ids in order (mine is the app's accent).
    public static func colours(_ friends: [String]) -> [String: String] {
        let names = ["blue", "amber", "violet", "coral", "teal", "rose", "olive", "pink", "slate"]
        var out: [String: String] = [:]
        for (i, id) in friends.sorted().enumerated() { out[id] = names[i % names.count] }
        return out
    }

    /// "Everyone's goal is 3 hours a day" (minutes)
    public static func goalWords(_ minutes: Int) -> String {
        guard minutes > 0 else { return "No daily goal" }
        let much: String = minutes % 60 != 0 ? TimeLog.spent(Double(minutes) * 60) : minutes == 60 ? "1 hour" : "\(minutes / 60) hours"
        return "Everyone's goal is \(much) a day"
    }

    /// "Kyra started 50 minutes, 2 are in: Kyra, Dev"
    public static func sessionWords(by: String, mins: Int, going: [String]) -> String {
        let count: String = "\(going.count) \(going.count == 1 ? "is" : "are") in"
        return "\(by) started \(mins) minutes, \(count)" + (going.count > 1 ? ": " + going.joined(separator: ", ") : "")
    }
}

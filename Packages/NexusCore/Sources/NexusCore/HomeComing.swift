import Foundation

/// Home's Coming up (the laptop's ComingUp and KeyDates in Home.tsx, Dec 28 2026): the next seven days, a day a row, what is due that
/// day and then what is on the calendar, only the days with something.
public enum HomeComing {
    public static let ahead = 7

    public struct Event: Equatable, Sendable {
        public var id: String
        public var title: String
        /// minutes after midnight; nil for all day
        public var start: Int?
        public init(id: String, title: String, start: Int?) { self.id = id; self.title = title; self.start = start }
        var at: String { start.map(HomeSky.clock) ?? "all day" }
    }

    /// One thing of a day: a task due (with the time of the calendar event of the same name, when there is one), or an event.
    public struct Thing: Equatable, Identifiable, Sendable {
        public var id: String
        public var task: String?
        public var title: String
        public var star = false
        /// who it waits on; "" when nobody is named
        public var wait: String?
        public var at = ""
        /// what stands after its name
        public var after: String { wait.map { $0.isEmpty ? "waiting" : "waiting on \($0)" } ?? at }
    }

    public struct Day: Equatable, Identifiable, Sendable {
        public var date: String
        /// days from today
        public var days: Int
        public var things: [Thing]
        public var id: String { date }
        /// "Tomorrow", else "Tue" with "29 Dec" beside it
        public var name: String { days == 1 ? "Tomorrow" : Days.shortDay(date) }
        public var short: String { days == 1 ? "" : String(Days.label(date).dropFirst(4)) }
    }

    public static func days(today: String, due: (String) -> [NexusTask], events: (String) -> [Event]) -> [Day] {
        var out: [Day] = []
        for n in 1...ahead {
            let date: String = Days.add(today, n)
            let tasks: [NexusTask] = due(date), own: [Event] = events(date)
            // the starred first, the rest as they come
            let list: [NexusTask] = tasks.filter(\.key) + tasks.filter { !$0.key }
            var things: [Thing] = list.map { t in
                let on: Event? = own.first { same($0.title, t.text) }
                return Thing(id: "task-" + t.id, task: t.id, title: t.text, star: t.key, wait: t.waitingOn, at: on?.at ?? "")
            }
            // a task and an event of the same name that day are one thing
            for e in own where !list.contains(where: { same($0.text, e.title) }) {
                things.append(Thing(id: "event-" + e.id, title: e.title, at: e.at))
            }
            if !things.isEmpty { out.append(Day(date: date, days: n, things: things)) }
        }
        return out
    }

    /// How many of a day's things stand on one line `width` wide without being cut short: one to three.
    public static func onLine(_ things: [Thing], width: Double) -> Int {
        var used = 0.0, n = 0
        for t in things.prefix(3) {
            let name: Int = min(t.title.count + (t.star ? 2 : 0), 30)
            used += Double(name) * 6.9 + Double(t.after.count) * 6.5 + 46
            // a little over: the longest is cut by a word
            if n > 0, used > width * 1.12 { break }
            n += 1
        }
        return n
    }

    static func same(_ a: String, _ b: String) -> Bool { plain(a) == plain(b) }
    private static func plain(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased() }

    // MARK: the key dates

    /// how many of them stand before "n more"
    public static let keys = 3

    public static func inDays(_ n: Int) -> String {
        if n < 0 { return n == -1 ? "1 day late" : "\(-n) days late" }
        return n == 0 ? "today" : n == 1 ? "tomorrow" : "in \(n) days"
    }

    /// The next application while it is over a week off; nearer, it is a row of Needs you.
    public static func later(_ home: JSONValue?) -> (name: String, days: Int)? {
        guard let next = home?["apps"]?["next"], let n = next["days"]?.number, n > 7 else { return nil }
        return (next["name"]?.string ?? "Application", Int(n))
    }
}

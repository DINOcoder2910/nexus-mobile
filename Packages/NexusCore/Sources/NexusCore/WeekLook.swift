import Foundation

/// The Weekly review's rules without its drawing (Dec 28 2026, the laptop's WeeklyReview.tsx and Names.tsx): the arrows to weeks gone
/// by, a week in words, "a, b, 3 more", next week's day lines, what is not planned yet, and All to tomorrow.
public enum WeekLook {
    // MARK: the arrows

    /// "21 to 27 December", "28 December to 3 January"
    public static func words(from: String, to: String) -> String {
        let a = from.split(separator: "-").compactMap { Int($0) }, b = to.split(separator: "-").compactMap { Int($0) }
        guard a.count == 3, b.count == 3, (1...12).contains(a[1]), (1...12).contains(b[1]) else { return "\(from) to \(to)" }
        let last = "\(b[2]) \(months[b[1] - 1])"
        return a[1] == b[1] ? "\(a[2]) to \(last)" : "\(a[2]) \(months[a[1] - 1]) to \(last)"
    }

    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    /// the Monday of a day's week
    public static func monday(_ day: String) -> String { Days.add(day, -((Days.weekday(day) + 6) % 7)) }

    /// The week the arrows ask for next, as its Monday; nil is this week. `asked` is the week asked for now (nil: this one).
    public static func step(_ asked: String?, by weeks: Int, today: String) -> String? {
        let now = monday(today)
        let to = Days.add(monday(asked ?? today), 7 * weeks)
        return to < now ? to : nil
    }

    /// Whether an answer is the week asked for: an older backend doesn't know `week` and answers with this one.
    public static func answers(from: String?, asked: String?) -> Bool { asked == nil || from == asked }

    // MARK: names in a line

    /// The names said and how many wait behind "3 more"; one more than fits is said, not hidden behind "1 more".
    public static func names<T>(_ all: [T], max: Int = 2, whole: Bool = false) -> (shown: [T], more: Int) {
        if whole || all.count <= max + 1 { return (all, 0) }
        return (Array(all.prefix(max)), all.count - max)
    }

    // MARK: next week

    /// A deadline to come, as `weekReview` gives it.
    public struct Due: Equatable, Identifiable, Sendable {
        public let id: String
        public let title: String
        public let day: String
        public let workstream: String?
        /// it is worth a time of its own (an hour or more, or a key one) and has none
        public let bare: Bool

        public init(id: String, title: String, day: String, workstream: String? = nil, key: Bool = false, exam: Bool = false, planned: Bool = true, minutes: Double = 0) {
            self.id = id
            self.title = (exam ? "Exam: " : "") + title + (key ? " ★" : "")
            self.day = day
            self.workstream = workstream
            bare = !planned && (minutes >= 60 || key)
        }
    }

    /// One day of next week on one line.
    public struct Line: Equatable, Identifiable, Sendable {
        public let day: String
        public let load: Int
        public let free: Int
        /// more planned than it has room for
        public let over: Bool
        /// how long its bar is, 0 to 1
        public let share: Double
        /// what is due that day: the first is said, the others are the "+1"
        public let due: [Due]
        public var id: String { day }
        public var more: Int { max(0, due.count - 1) }
    }

    public static func lines(_ days: [(day: String, load: Int, free: Int)], due: [Due]) -> [Line] {
        let top = max(1, days.map { max($0.load, $0.free) }.max() ?? 1)
        return days.map { d in
            Line(day: d.day, load: d.load, free: d.free, over: d.load > d.free && d.load > 0,
                 share: min(1, Double(d.load) / Double(top)), due: due.filter { $0.day == d.day })
        }
    }

    /// "11 deadlines", with what is planned beside it
    public static func nextWords(deadlines: Int, planned: String) -> String {
        let a = deadlines == 0 ? "no deadlines" : deadlines == 1 ? "1 deadline" : "\(deadlines) deadlines"
        return planned.isEmpty ? a : "\(a), \(planned) planned"
    }

    // MARK: what slipped

    /// Every slipped task's plan with tomorrow in it, in place of the day it missed. Left where they are: one that repeats (it comes
    /// back on its own), one due today, and one that is on tomorrow already.
    public static func toTomorrow(_ rows: [(task: NexusTask, was: String?, late: Bool)], today: String) -> [(task: NexusTask, plan: [PlanEntry])] {
        let tomorrow = Days.add(today, 1)
        return rows.compactMap { r in
            let t = r.task
            guard t.every == nil, t.everyRaw == nil, t.due != today, !t.plannedDays.contains(tomorrow) else { return nil }
            // (a late one was due then, not planned then: nothing to take off)
            let from = r.late ? nil : r.was
            return (t, t.plan.filter { $0.day != from } + [PlanEntry(day: tomorrow, time: from.flatMap { t.time(on: $0) })])
        }
    }
}

/// The week's own note as the page holds it: which week's file it is, the words typed and the words in the file. A read never takes
/// the place of words being typed, nor of words saved after the read began.
public struct WeekNote: Equatable, Sendable {
    public private(set) var path = ""
    public private(set) var text = ""
    public private(set) var kept = ""
    /// how often it was saved, so a read can say how old it is
    public private(set) var saves = 0

    public init() {}

    public var unsaved: Bool { !path.isEmpty && text != kept }

    /// Words typed in the box of `path`; those of a week he already left change nothing here.
    public mutating func type(_ words: String, in path: String) { if path == self.path { text = words } }

    public mutating func saved(_ words: String) { kept = words; saves += 1 }

    /// What a read found. False: another week's, while this one still has words to save, so nothing was taken.
    public mutating func take(path: String, text: String, asOf: Int) -> Bool {
        if path == self.path {
            if !unsaved && asOf == saves { self.text = text; kept = text }
            return true
        }
        guard !unsaved else { return false }
        self.path = path
        self.text = text
        kept = text
        return true
    }
}

import Foundation

/// The Time screen's two pictures of where the time went (Dec 24 2026, redrawn Dec 28 as the laptop's time/Overview.tsx): a day as a line with
/// each session on it, and the school year so far as squares, darker the more was tracked.
public enum TimeMap {
    /// One session's place on its day's line, 0 (the day's start) to 1 (the next day's).
    public struct Stretch: Equatable, Identifiable {
        public var entry: TimeLog.Entry
        public var from: Double
        public var to: Double
        /// its time inside the day
        public var seconds: TimeInterval
        public var id: String { entry.start + entry.task }
    }

    /// The day's sessions along its line, oldest first; one across the day's start or end is cut there, a running one ends now.
    public static func line(_ all: [TimeLog.Entry], day: String, startHour: Int = Days.dayStartHour, now: Date = Date()) -> [Stretch] {
        guard let (a, b) = TimeLog.dayRange(day, startHour: startHour) else { return [] }
        var out: [Stretch] = []
        for e in TimeLog.sessions(on: day, all, startHour: startHour, now: now) {
            guard let s = e.startDate else { continue }
            let end: Date = e.running ? now : (e.endDate ?? s)
            out.append(Stretch(entry: e, from: part(max(s, a), a, b), to: part(min(end, b), a, b), seconds: TimeLog.overlap(e, a, b, now: now)))
        }
        return out
    }

    /// Where a moment is on the day's line, 0 to 1; nil outside the day.
    public static func place(_ now: Date, day: String, startHour: Int = Days.dayStartHour) -> Double? {
        guard let (a, b) = TimeLog.dayRange(day, startHour: startHour), now >= a, now < b else { return nil }
        return part(now, a, b)
    }

    private static func part(_ x: Date, _ a: Date, _ b: Date) -> Double {
        x.timeIntervalSince(a) / b.timeIntervalSince(a)
    }

    // MARK: the band: the day from 7 am to 11 pm, wider when the day was

    /// Something planned at a time: minutes since the day's start.
    public struct Outline: Equatable, Identifiable {
        public var id: String
        public var title: String
        public var workstream: String?
        public var from: Double
        public var to: Double
    }

    /// The part of the day the band shows, in minutes since the day's start.
    public struct Band: Equatable {
        public var from: Double
        public var to: Double
        /// a minute's place on it, 0 to 1
        public func place(_ minute: Double) -> Double { min(1, max(0, (minute - from) / (to - from))) }
    }

    static let dayMinutes: Double = 24 * 60

    /// The tasks planned at a time on a day, as long as their estimates (one without an estimate has no length to draw).
    public static func outlines(_ p: Planning, on day: String, startHour: Int = Days.dayStartHour) -> [Outline] {
        var out: [Outline] = []
        for t in p.dayRows(on: day) {
            guard let time = t.time(on: day), let at = DayOrder.minutes(time, dayStart: startHour), let hours = p.estimate(t), hours > 0 else { continue }
            let from: Double = Double(at - startHour * 60)
            guard from >= 0, from < dayMinutes else { continue }
            out.append(Outline(id: t.id, title: t.text, workstream: t.workstream, from: from, to: min(dayMinutes, from + hours * 60)))
        }
        return out
    }

    public static func band(_ line: [Stretch], _ planned: [Outline], startHour: Int = Days.dayStartHour) -> Band {
        var from: Double = Double(max(0, 7 - startHour)) * 60
        var to: Double = Double(23 - startHour) * 60
        for (a, b) in line.map({ ($0.from * dayMinutes, $0.to * dayMinutes) }) + planned.map({ ($0.from, $0.to) }) {
            from = min(from, (a / 60).rounded(.down) * 60)
            to = max(to, (b / 60).rounded(.up) * 60)
        }
        return Band(from: from, to: min(dayMinutes, to))
    }

    /// The hours said under the band, at most `most` of them: "8am", "10am"… with where each stands, 0 to 1.
    public static func hours(_ b: Band, most: Int, startHour: Int = Days.dayStartHour) -> [(at: Double, words: String)] {
        let step: Int = [2, 3, 4, 6].first { (b.to - b.from) / Double($0 * 60) <= Double(max(1, most)) } ?? 6
        var out: [(at: Double, words: String)] = []
        for h in 0...24 {
            let m: Double = Double(h * 60)
            guard (h + startHour) % step == 0, m > b.from, m < b.to else { continue }
            out.append((b.place(m), AppsResults.clockAp("\((h + startHour) % 24):00")))
        }
        return out
    }

    /// The session a finger at `x` (0 to 1) means: the one under it, else the nearest within `slack` (a five-minute one is a sliver).
    public static func touched(_ x: Double, _ line: [Stretch], _ b: Band, slack: Double) -> Stretch? {
        var best: (away: Double, it: Stretch)?
        for s in line {
            let a: Double = b.place(s.from * dayMinutes), z: Double = b.place(s.to * dayMinutes)
            let away: Double = x < a ? a - x : x > z ? x - z : 0
            if away <= slack, away < (best?.away ?? .infinity) { best = (away, s) }
        }
        return best?.it
    }

    // MARK: the squares

    public struct Square: Equatable, Identifiable {
        public var day: String
        public var seconds: TimeInterval
        /// how dark, 0 to 1
        public var shade: Double
        public var met: Bool
        /// a day of this week still to come
        public var ahead: Bool
        public var id: String { day }
    }

    /// The Monday the squares begin on: the week of 1 September, when the school year does, and never fewer than five weeks.
    public static func firstSquare(_ today: String) -> (day: String, september: Bool) {
        let year: Int = (Int(today.prefix(4)) ?? 2000) - (today.dropFirst(5) < "09-01" ? 1 : 0)
        let school: String = Days.weekStart("\(year)-09-01")
        let five: String = Days.add(Days.weekStart(today), -28)
        return school <= five ? (school, true) : (five, false)
    }

    /// A square a day from `first` (a Monday) to this week's Sunday. The darkest is the longest day, or the goal (four hours without
    /// one) when no day reached it.
    public static func squares(_ all: [TimeLog.Entry], from first: String, today: String, goal: TimeInterval?, startHour: Int = Days.dayStartHour, now: Date = Date()) -> [Square] {
        let last: String = Days.add(Days.weekStart(today), 6)
        var days: [String] = []
        var ranges: [(Date, Date)] = []
        var d: String = first
        while d <= last, days.count < 400 {
            guard let r = TimeLog.dayRange(d, startHour: startHour) else { return [] }
            days.append(d)
            ranges.append(r)
            d = Days.add(d, 1)
        }
        guard let begins = ranges.first?.0 else { return [] }
        var spent: [TimeInterval] = Array(repeating: 0, count: days.count)
        // one pass over the log, which is years long: each session's times are read once and laid on the day or two they touch
        for e in all {
            guard let a = e.startDate else { continue }
            let b: Date = e.end == nil ? now : (e.endDate ?? a)
            guard b > begins else { continue }
            // (a day early: the days the clocks change are not 24 hours)
            var i: Int = max(0, Int(a.timeIntervalSince(begins) / 86400) - 1)
            while i < ranges.count, ranges[i].0 < b {
                spent[i] += max(0, min(b, ranges[i].1).timeIntervalSince(max(a, ranges[i].0)))
                i += 1
            }
        }
        let bar: TimeInterval = goal ?? 0
        let top: TimeInterval = max(bar > 0 ? bar : 4 * 3600, spent.max() ?? 0)
        var out: [Square] = []
        for (i, d) in days.enumerated() {
            out.append(Square(day: d, seconds: spent[i], shade: spent[i] / top, met: bar > 0 && spent[i] >= bar, ahead: d > today))
        }
        return out
    }

    /// The days' focus sessions: how many, and how long together.
    public static func focuses(_ all: [TimeLog.Entry], days: [String], startHour: Int = Days.dayStartHour, now: Date = Date()) -> (count: Int, seconds: TimeInterval) {
        guard let a = days.first.flatMap({ TimeLog.dayRange($0, startHour: startHour)?.0 }),
              let b = days.last.flatMap({ TimeLog.dayRange($0, startHour: startHour)?.1 }) else { return (0, 0) }
        let parts: [TimeInterval] = all.filter { $0.goal != nil }.map { TimeLog.overlap($0, a, b, now: now) }.filter { $0 > 0 }
        return (parts.count, parts.reduce(0, +))
    }

    /// The week's goals in one line: how many are met, and the class furthest short of its own. nil without a goal.
    public static func goalsLine(_ goals: [(name: String, spent: TimeInterval, goal: TimeInterval)]) -> String? {
        guard !goals.isEmpty else { return nil }
        let met: Int = goals.filter { $0.spent >= $0.goal }.count
        let line: String = "\(met) of \(goals.count) weekly goal\(goals.count == 1 ? "" : "s") met"
        guard let short = goals.filter({ $0.spent < $0.goal }).max(by: { $0.goal - $0.spent < $1.goal - $1.spent }) else { return line }
        return line + "; \(short.name) has \(TimeLog.spent(short.goal - short.spent)) to go"
    }
}

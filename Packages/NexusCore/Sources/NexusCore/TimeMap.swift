import Foundation

/// The Time screen's two pictures of where the time went (Dec 24 2026, the laptop's TimeExtras.tsx DayStats): a day as a line with
/// each session on it, and the last five weeks as squares, darker the more was tracked.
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

    /// The hours under the line: the day's start, then every six hours to the next day's.
    public static func hours(startHour: Int = Days.dayStartHour) -> [String] {
        [0, 6, 12, 18, 24].map { "\((startHour + $0) % 24):00" }
    }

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

    /// The last five weeks as whole weeks, Monday first, ending with this one. The darkest is the longest day, or the goal
    /// (four hours without one) when no day reached it.
    public static func fiveWeeks(_ all: [TimeLog.Entry], today: String, goal: TimeInterval?, startHour: Int = Days.dayStartHour, now: Date = Date()) -> [Square] {
        let first: String = Days.add(Days.weekStart(today), -28)
        let days: [String] = (0..<35).map { Days.add(first, $0) }
        let ranges: [(Date, Date)] = days.compactMap { TimeLog.dayRange($0, startHour: startHour) }
        guard ranges.count == 35 else { return [] }
        var spent: [TimeInterval] = Array(repeating: 0, count: 35)
        // one pass over the log, which is years long: only a session inside the five weeks is laid on their days
        for e in all where TimeLog.overlap(e, ranges[0].0, ranges[34].1, now: now) > 0 {
            for (i, r) in ranges.enumerated() { spent[i] += TimeLog.overlap(e, r.0, r.1, now: now) }
        }
        let bar: TimeInterval = goal ?? 0
        let top: TimeInterval = max(bar > 0 ? bar : 4 * 3600, spent.max() ?? 0)
        var out: [Square] = []
        for (i, d) in days.enumerated() {
            out.append(Square(day: d, seconds: spent[i], shade: spent[i] / top, met: bar > 0 && spent[i] >= bar, ahead: d > today))
        }
        return out
    }
}

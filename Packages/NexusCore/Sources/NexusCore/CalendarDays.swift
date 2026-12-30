import Foundation

/// The days the Calendar's Week shows, the number it gives them, and what its foot says about their room (Dec 28 2026, the laptop's
/// new layout: nexus desktop/src/screens/Calendar.tsx and PlanTools.tsx `WeekRoom`).
public enum CalendarDays {
    /// The week `day` is in, from its Monday; with the weekends switched off its five school days.
    public static func week(of day: String, weekends: Bool) -> [String] {
        let first = Days.weekStart(day)
        return (0..<(weekends ? 7 : 5)).map { Days.add(first, $0) }
    }

    /// The week's number as calendars print it (ISO: week 1 has the year's first Thursday).
    public static func weekNumber(_ day: String) -> Int {
        let thursday = Days.add(Days.weekStart(day), 3)
        return Days.between(String(thursday.prefix(4)) + "-01-01", thursday) / 7 + 1
    }

    /// The room left on the days shown: free time less the work planned, from today on.
    public struct Room: Equatable, Sendable {
        public var minutes: Int
        /// The day with the most of it, when that is an hour or more.
        public var most: String?
        public var mostMinutes: Int

        /// "About " + "10h" + " unplanned this week, most on Sat (4h).": in three parts, since the middle one is drawn stronger.
        public func words(today: String) -> (lead: String, much: String, rest: String) {
            guard minutes > 0 else { return ("The week's free time is all planned.", "", "") }
            let end: String = most.map { ", most \($0 == today ? "today" : "on " + Days.shortDay($0)) (\(HomeSky.about(mostMinutes)))" } ?? ""
            return ("About ", HomeSky.about(minutes), " unplanned this week\(end).")
        }
    }

    /// Nil when every day shown is over (or none is known).
    public static func room(_ days: [WeekPlan.Day]) -> Room? {
        let ahead = days.filter { !$0.past }.map { (day: $0.date, left: max(0, $0.free - $0.load)) }
        guard var best = ahead.first else { return nil }
        for d in ahead where d.left > best.left { best = d }
        return Room(minutes: ahead.reduce(0) { $0 + $1.left }, most: best.left >= 60 ? best.day : nil, mostMinutes: best.left)
    }
}

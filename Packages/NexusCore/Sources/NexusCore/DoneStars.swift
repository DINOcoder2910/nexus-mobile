import Foundation

/// Things done, drawn as stars on a day's path over the sky (Dec 23 2026): the evening shutdown's sky and the seven small ones of
/// the weekly review. The laptop's rules (nexus `desktop/src/screens/SkyStars.tsx`, `HomeSky.tsx` `onPath`, `WeeklyReview.tsx`).
/// They stand in the order given, evenly along the path: Nexus knows the day a thing was done, not the minute, so no star claims a
/// time. The views are Sources/Screens/DoneSky.swift, ShutdownSheet.swift and WeeklyReviewSheet.swift.
public enum DoneStars {
    public struct Star: Equatable, Identifiable, Sendable {
        public var id: String
        public var title: String
        public var workstream: String?
        public init(id: String, title: String, workstream: String?) { self.id = id; self.title = title; self.workstream = workstream }
    }

    /// Where the sun stands at the day's end, and the moon after it.
    public static let sun = 0.9
    /// How far the evening's stars go: short of the sun.
    public static let eveningTo = 0.85
    /// More than this many stars are drawn small.
    public static let manyFrom = 17

    // MARK: places on the path

    /// A place on the day's path, 0 (its first hour) to 1 (its last), in parts of the sky's width and of the path's height (0 is its top).
    public static func onPath(_ f: Double) -> (x: Double, y: Double) {
        let d = 2 * f - 1
        return (f, d * d)
    }

    /// How far along the path star `i` of `n` stands.
    public static func along(_ i: Int, of n: Int, from: Double = 0.03, to: Double = 0.97) -> Double {
        from + (Double(i + 1) / Double(n + 1)) * (to - from)
    }

    // MARK: the evening

    /// Everything ticked off on `day`: the day's plan first (`plan`), then whatever else he did, once each.
    public static func done(plan: [NexusTask], all: [NexusTask], day: String) -> [Star] {
        var out: [Star] = []
        var seen = Set<String>()
        let more = all.filter { $0.done && ($0.doneOn ?? "").hasPrefix(day) }
        for t in plan + more where seen.insert(t.id).inserted { out.append(Star(id: t.id, title: t.text, workstream: t.workstream)) }
        return out
    }

    public static func things(_ n: Int) -> String { n == 1 ? "1 thing" : "\(n) things" }

    /// The line under the evening's title: what was done, then what is still open, or once the day is closed how tomorrow starts.
    public static func sentence(done: Int, open: Int, closed: Bool, tomorrow: String) -> [HomeSky.Bit] {
        var out: [HomeSky.Bit] = []
        if done > 0 { out.append(.init("\(things(done)) done today.", bold: true)); out.append(.init(" ")) }
        if closed {
            out.append(.init(tomorrow))
        } else if open > 0 {
            out.append(.init("\(things(open)) still open", bold: true))
            out.append(.init(" from today's plan."))
        } else {
            out.append(.init(done > 0 ? "Nothing left open from today." : "Nothing was planned today."))
        }
        return out
    }

    /// How tomorrow starts: its first event with its time, else the first thing planned.
    public static func starts(event: String?, at: String?, first: String?) -> String {
        if let event, let at { return "Tomorrow starts with \(event) at \(at)." }
        if let first { return "Tomorrow starts with \(first)." }
        return "Nothing is planned for tomorrow yet."
    }

    /// The day nothing was ticked off, said kindly.
    public static func nothing(week: Int) -> String {
        week > 0 ? "Nothing ticked off today. Some days are like that, and the week still has \(things(week)) done."
            : "Nothing ticked off today. Some days are like that. Tomorrow is a fresh one."
    }

    // MARK: the week

    public enum When: Equatable, Sendable { case gone, today, ahead }

    public struct Day: Equatable, Identifiable, Sendable {
        public var date: String
        public var when: When
        public var stars: [Star]
        public var id: String { date }
        public init(date: String, when: When, stars: [Star]) { self.date = date; self.when = when; self.stars = stars }
    }

    /// The seven days from `from` (a Monday), each with what was done on it in the order given (`on` may carry a time).
    public static func week(from: String, today: String, done: [(star: Star, on: String)]) -> [Day] {
        (0..<7).map { i in
            let date = Days.add(from, i)
            let when: When = date < today ? .gone : date == today ? .today : .ahead
            return Day(date: date, when: when, stars: done.filter { $0.on.hasPrefix(date) }.map(\.star))
        }
    }

    /// The one day more was done on than any other: none when two share it, or it was a single thing.
    public static func most(_ days: [Day]) -> String? {
        let top = days.map(\.stars.count).max() ?? 0
        let at = days.filter { $0.stars.count == top }
        return top > 1 && at.count == 1 ? at[0].date : nil
    }

    /// The hour's sky of a day in the week: a day gone is a night, today is still light (it isn't over until he shuts it down, so in
    /// the evening its sky is the shutdown's), a day to come is pale.
    public static func hour(_ when: When, now: Int) -> HomeSky.Hour {
        switch when {
        case .gone: return .night
        case .ahead: return .morning
        case .today:
            let h = HomeSky.hour(now)
            return h == .night ? (now < 330 ? .dawn : .dusk) : h
        }
    }

    /// Today's sun in the week, from 7 am to 11 pm, never at the very edge.
    public static func weekSun(_ now: Int) -> Double { min(0.9, max(0.08, Double(now - 420) / 960)) }

    /// Where the light stands in a day of the week and how far its stars go; `orb` false: no sun or moon over it.
    public static func air(_ when: When, best: Bool, now: Int) -> (at: Double, orb: Bool, to: Double) {
        switch when {
        case .gone: return best ? (0.86, true, 0.82) : (1, false, 0.97)
        case .today:
            let s = weekSun(now)
            return (s, true, s > 0.6 ? s - 0.04 : 0.97)
        case .ahead: return (0, false, 0.97)
        }
    }
}

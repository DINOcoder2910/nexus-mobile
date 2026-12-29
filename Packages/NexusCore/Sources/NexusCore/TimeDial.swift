import Foundation

/// The Time screen's dial (Dec 22 2026, the laptop's desktop/src/time/Dial.tsx): an hour's face set by hand, in 5-minute steps up to
/// two hours (the second lap on a thinner ring inside); a length makes a focus, no length a plain timer. Only the arithmetic and the
/// words are here; the views are Sources/Time/TimeDial.swift and TimeStarter.swift.
public enum TimeDial {
    public static let step = 5
    public static let most = 120
    /// The lengths under the dial; 0 is "No end".
    public static let lengths = [25, 50, 90, 0]

    /// A kept length made one the dial can show (25 when it isn't).
    public static func kept(_ minutes: Int) -> Int { minutes >= 0 && minutes <= most ? minutes : 25 }

    /// Where on the hour's face a point is, from the centre (x to the right, y down): 0 at the top, 15 at the right.
    public static func face(x: Double, y: Double) -> Double {
        var a: Double = atan2(y, x) + Double.pi / 2
        if a < 0 { a += 2 * Double.pi }
        return a / (2 * Double.pi) * 60
    }

    /// Whether a touch this far from the centre (as a part of the dial's width) takes hold of the ring: the middle is for its button.
    public static func holds(_ far: Double) -> Bool { far >= 0.29 && far <= 0.5 }

    /// Where a minute sits from the centre, for a radius (x to the right, y down).
    public static func spot(_ minutes: Double, radius: Double) -> (x: Double, y: Double) {
        let a: Double = minutes / 60 * 2 * Double.pi - Double.pi / 2
        return (radius * cos(a), radius * sin(a))
    }

    /// The part of the first lap and of the second that `minutes` fills (0 to 1 each).
    public static func laps(_ minutes: Double) -> (first: Double, second: Double) {
        let first: Double = min(1, max(0, minutes / 60))
        let second: Double = min(1, max(0, (minutes - 60) / 60))
        return (first, second)
    }

    /// One drag round the ring: taking hold of the knob keeps the length it has, anywhere else on the ring sets it there; going past
    /// the top runs on into the second lap, or back to no end.
    public struct Drag: Equatable {
        var last: Double
        var sum: Double

        public init(at face: Double, minutes: Int) {
            let gap: Double = abs(face - Double(minutes % TimeDial.lap))
            let near: Bool = min(gap, 60 - gap) < 4
            last = face
            sum = near ? Double(minutes) : max(Double(TimeDial.step), face)
        }

        public mutating func move(to face: Double) {
            var d: Double = face - last
            if d > 30 { d -= 60 } else if d < -30 { d += 60 }
            last = face
            sum = min(Double(TimeDial.most), max(0, sum + d))
        }

        /// The length it says now, in whole steps.
        public var minutes: Int { min(TimeDial.most, Int((sum / Double(TimeDial.step)).rounded()) * TimeDial.step) }
    }
    static let lap = 60

    /// One step more or less (VoiceOver's swipe up and down).
    public static func stepped(_ minutes: Int, up: Bool) -> Int { min(most, max(0, minutes + (up ? step : -step))) }

    /// What a timer's ring shows: a focus runs down to nothing, a plain timer fills the hour and starts again.
    public static func ring(_ e: TimeLog.Entry, now: Date) -> Double {
        if let end = e.goalEnd { return max(0, end.timeIntervalSince(now) / 60) }
        return (e.seconds(now: now) / 60).truncatingRemainder(dividingBy: 60)
    }

    // MARK: words

    /// A time of day as the laptop says it: "10:40am", "7pm".
    public static func clockAp(_ d: Date) -> String {
        let c = Days.calendar.dateComponents([.hour, .minute], from: d)
        return AppsResults.clockAp("\(c.hour ?? 0):\(c.minute ?? 0)")
    }

    /// Under the number: "min, until 10:40am", or "until you stop it".
    public static func under(_ minutes: Int, now: Date) -> String {
        guard minutes > 0 else { return "until you stop it" }
        return "min, until \(clockAp(now.addingTimeInterval(TimeInterval(minutes * 60))))"
    }

    /// A length as its button says it: "25 min", "No end".
    public static func length(_ minutes: Int) -> String { minutes > 0 ? "\(minutes) min" : "No end" }

    /// A length as VoiceOver says it.
    public static func spoken(_ minutes: Int) -> String { minutes > 0 ? "\(minutes) minutes" : "No end" }

    /// The clock in the dial: a focus counts down ("24:59", then "+0:12" over), a plain timer up.
    public static func clock(_ e: TimeLog.Entry, now: Date) -> String {
        guard let end = e.goalEnd else { return TimeLog.clock(e.seconds(now: now)) }
        let left: TimeInterval = end.timeIntervalSince(now)
        return left >= 0 ? TimeLog.clock(left + 0.999) : "+" + TimeLog.clock(-left)
    }

    /// Under a running timer's clock: "left of 50 minutes", "over 50 minutes", or when a plain one began.
    public static func underRunning(_ e: TimeLog.Entry, now: Date) -> String {
        if let goal = e.goal, let end = e.goalEnd { return "\(now <= end ? "left of" : "over") \(goal) minute\(goal == 1 ? "" : "s")" }
        return e.startDate.map { "since \(clockAp($0))" } ?? ""
    }

    /// Ten minutes more on a focus: from the length it was set to, or from now once that is over.
    public static func tenMore(_ e: TimeLog.Entry, now: Date) -> Int {
        max(e.goal ?? 0, Int((e.seconds(now: now) / 60).rounded(.up))) + 10
    }

    /// A break's length: "12 min", "1h 5m" (never less than a minute).
    public static func mins(_ seconds: TimeInterval) -> String {
        let m: Int = max(1, Int((seconds / 60).rounded()))
        return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m) min"
    }

    // MARK: the week, what was tracked filling what was planned

    public struct Bar: Equatable, Identifiable {
        public var day: String
        /// seconds
        public var planned: TimeInterval
        public var spent: TimeInterval
        /// of the tallest day's height, 0 to 1
        public var outline: Double
        public var fill: Double
        public var id: String { day }
    }

    /// The week's bars: `planned` and `spent` in seconds, one for each day; an hour is the least the tallest stands for.
    public static func week(_ days: [String], planned: [TimeInterval], spent: [TimeInterval]) -> [Bar] {
        var top: TimeInterval = 3600
        for x in planned + spent { top = max(top, x) }
        var out: [Bar] = []
        for (i, d) in days.enumerated() {
            let p: TimeInterval = i < planned.count ? planned[i] : 0
            let s: TimeInterval = i < spent.count ? spent[i] : 0
            out.append(Bar(day: d, planned: p, spent: s, outline: p / top, fill: s / top))
        }
        return out
    }

    /// Under a week with nothing tracked (nil once there is).
    public static func emptyWeek(_ bars: [Bar], thisWeek: Bool) -> String? {
        var planned: TimeInterval = 0
        for b in bars {
            if b.spent > 0 { return nil }
            planned += b.planned
        }
        if !thisWeek { return "Nothing was tracked that week." }
        if planned >= 60 { return "\(TimeLog.spent(planned)) planned this week. The outlines fill as you work." }
        return "Start a timer, or Add time for an hour spent without one, and each day fills in here."
    }

    /// The hours the Planner has on a day, in seconds (its rows' estimates).
    public static func planned(_ p: Planning, on day: String) -> TimeInterval {
        var hours: Double = 0
        for t in p.dayRows(on: day) { hours += p.estimate(t) ?? 0 }
        return hours * 3600
    }

    // MARK: the day's figures

    public struct Figures: Equatable {
        public var started: Date?
        public var last: Date?
        public var running = false
        public var longest: TimeInterval = 0
        public var sessions = 0
        public var today: TimeInterval = 0
    }

    /// The day in numbers, as the laptop's `timeStats`: a session across the day's start counts from there.
    public static func figures(_ all: [TimeLog.Entry], day: String, startHour: Int = Days.dayStartHour, now: Date = Date()) -> Figures {
        var f = Figures()
        guard let (a, b) = TimeLog.dayRange(day, startHour: startHour) else { return f }
        for e in all {
            let part: TimeInterval = TimeLog.overlap(e, a, b, now: now)
            guard part > 0, let s = e.startDate else { continue }
            let from: Date = max(s, a)
            let to: Date = min(e.running ? now : (e.endDate ?? s), b)
            f.started = min(f.started ?? from, from)
            f.last = max(f.last ?? to, to)
            f.running = f.running || e.running
            f.longest = max(f.longest, part)
            f.sessions += 1
            f.today += part
        }
        return f
    }

    /// The day in one line: "1h 55m of 3h, 3 sessions since 8am, longest 1h 5m".
    public static func dayWords(_ f: Figures, goal: TimeInterval?, today: Bool) -> String {
        let of: String = today ? goal.map { " of \(TimeLog.spent($0))" } ?? "" : ""
        guard f.sessions > 0 else { return today ? "Nothing yet" + of : "Nothing tracked" }
        var parts: [String] = [TimeLog.spentOrZero(f.today) + of]
        let since: String = f.started.map { " since \(clockAp($0))" } ?? ""
        parts.append("\(f.sessions) session\(f.sessions == 1 ? "" : "s")" + since)
        if f.sessions > 1, f.longest >= 60 { parts.append("longest \(TimeLog.spent(f.longest))") }
        return parts.joined(separator: ", ")
    }

    /// The session stopped last: what Continue goes on with.
    public static func lastStopped(_ all: [TimeLog.Entry]) -> TimeLog.Entry? {
        var best: Date?
        var out: TimeLog.Entry?
        for e in all {
            guard let end = e.endDate else { continue }
            if let b = best, end <= b { continue }
            best = end
            out = e
        }
        return out
    }
}

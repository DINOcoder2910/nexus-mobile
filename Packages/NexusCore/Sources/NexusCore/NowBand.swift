import Foundation

/// Today's band for now and next (the laptop's `.nowband`, nexus desktop/src/screens/Today.tsx and today.css, Dec 23 2026): the
/// class that is on, just over or coming, and the next task, as two halves of one surface with a line along the top. What stands
/// first, which half's line is solid, and whether the clock sits where the halves meet; and Today's two smaller sums beside it.
public enum NowBand {
    public enum ClassPhase: String, Equatable, Sendable { case now, ended, next }
    public enum Part: Equatable, Sendable { case lesson, task }

    public struct Half: Equatable, Sendable {
        public var part: Part
        /// it is on, or just over: its stretch of the line is solid, the rest is faint
        public var solid: Bool
        public init(_ part: Part, solid: Bool) { self.part = part; self.solid = solid }
    }

    public struct Look: Equatable, Sendable {
        /// in order: left then right, or top then bottom; empty when there is neither a class nor a task
        public var halves: [Half]
        /// the clock stands where the halves meet: between a class that is on or over and the task after it
        public var clock: Bool
        public init(halves: [Half], clock: Bool) { self.halves = halves; self.clock = clock }
    }

    /// `taskStart`: the next task's time in minutes after midnight, nil when it has none.
    public static func look(lesson: ClassPhase?, task: Bool, taskStart: Int?, now: Int) -> Look {
        guard let lesson else { return Look(halves: task ? [Half(.task, solid: false)] : [], clock: false) }
        let first = Half(.lesson, solid: lesson != .next)
        guard task else { return Look(halves: [first], clock: false) }
        // a task already under way comes before a class still to come
        if lesson == .next, let s = taskStart, s <= now {
            return Look(halves: [Half(.task, solid: true), first], clock: false)
        }
        return Look(halves: [first, Half(.task, solid: false)], clock: lesson != .next)
    }

    /// How much of a key date's line is filled: it fills over the last two weeks, in whole percents; late is full.
    public static func gone(days: Int) -> Double {
        let left = Double(min(max(days, 0), 14))
        return ((14 - left) / 14 * 100).rounded() / 100
    }

    /// From Study goes under the shorter column: under the day when the list and what slipped (four at most show) outgrow it.
    public static func studyUnderDay(rows: Int, slipped: Int, dayHeight: Double) -> Bool {
        Double((rows + min(4, slipped)) * 62 + 200) > dayHeight
    }
}

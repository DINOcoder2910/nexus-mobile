import Foundation

/// Tasks' "By day" grouping and the planning views' "each thing once" rules (his ask Dec 20 2026: "clarity, no duplicates,
/// organising"; the laptop's twin is nexus `desktop/src/screens/taskWhen.ts` `whenOf`; the shared cases are its dev/shared/task-when, and Planner/Calendar `onItsDay`).
public enum TaskWhen: String, CaseIterable {
    case late, today, tomorrow, week, later, none

    /// The section's heading, in the laptop's words.
    public var label: String {
        switch self {
        case .late: return "Late"
        case .today: return "Today"
        case .tomorrow: return "Tomorrow"
        case .week: return "Next 7 days"
        case .later: return "Later"
        case .none: return "No day"
        }
    }

    /// What the rule reads of a task.
    public struct Facts: Equatable, Sendable {
        public var done: Bool, due: String?, plans: [String], repeats: Bool, waiting: Bool

        /// `plans`: its planned days, each a date or a date and a time
        public init(done: Bool = false, due: String? = nil, plans: [String] = [], repeats: Bool = false, waiting: Bool = false) {
            self.done = done
            self.due = due
            self.plans = plans.map { String($0.prefix(10)) }.filter { Days.isIso($0) }
            self.repeats = repeats
            self.waiting = waiting
        }

        public init(_ t: NexusTask) {
            self.init(done: t.done, due: t.due, plans: t.plannedDays, repeats: t.isRepeat, waiting: t.waitingOn != nil)
        }

        /// Its planned day went by with no day ahead: not a repeat or a wait.
        public func missedPlan(_ today: String) -> Bool {
            !done && !repeats && !waiting && !plans.contains { $0 >= today } && plans.contains { $0 < today }
        }

        /// Its next day, planned or due, whichever comes first (a deadline gone by counts).
        public func next(_ today: String) -> String? { [plans.filter { $0 >= today }.min(), due].compactMap { $0 }.min() }

        /// Past its deadline, or its planned day went by.
        public func late(_ today: String) -> Bool { !done && ((due.map { $0 < today } ?? false) || missedPlan(today)) }
    }

    /// A task's section: late (past its deadline, or its planned day went by), else its next day, planned or due, whichever comes first.
    public static func of(_ f: Facts, today: String) -> TaskWhen {
        if f.late(today) { return .late }
        guard let d = f.next(today) else { return TaskWhen.none }
        let n = Days.between(today, d)
        return n <= 0 ? .today : n == 1 ? .tomorrow : n <= 7 ? .week : .later
    }

    public static func of(_ t: NexusTask, today: String) -> TaskWhen { of(Facts(t), today: today) }

    /// `rows` in sections, in order, each keeping the list's own order; empty sections left out.
    public static func groups(_ rows: [NexusTask], today: String) -> [(when: TaskWhen, rows: [NexusTask])] {
        var by: [TaskWhen: [NexusTask]] = [:]
        for t in rows { by[of(t, today: today), default: []].append(t) }
        return allCases.compactMap { w in by[w].map { (when: w, rows: $0) } }
    }

    /// Planned on the very day of its deadline (with no time, or with one): its deadline chip says that day already, so the row
    /// leaves out the plan chip ("today" beside "due today" read twice).
    public static func plannedOnItsDeadline(next: String?, due: String?) -> Bool {
        guard let next, let due else { return false }
        return next == due
    }
}

extension WeekPlan.Day {
    /// The day's deadlines without those whose task is planned (and shown) that same day: its card in the lane carries the deadline,
    /// so the Deadlines row leaves it out (Dec 20 2026, "no duplicates"). Hide planned work (Show) and the deadline is back.
    public var loneDeadlines: [NexusTask] {
        let here = Set(planned.map(\.id))
        return deadlines.filter { !here.contains($0.id) }
    }
}

extension NexusTask {
    /// Comes back every day or week (a repeat): the Planner and the Calendar draw it quiet, on one line, so the day's one-offs stand out.
    public var isRepeat: Bool { every != nil || everyRaw != nil }
}

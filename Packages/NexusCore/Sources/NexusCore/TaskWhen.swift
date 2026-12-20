import Foundation

/// Tasks' "By day" grouping and the planning views' "each thing once" rules (his ask Dec 20 2026: "clarity, no duplicates,
/// organising"; the laptop's twin is nexus `desktop/src/screens/Tasks.tsx` `whenOf` and Planner/Calendar `onItsDay`).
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

    /// A task's section: late (past its deadline, or slipped), else its next day, planned or due, whichever comes first.
    /// `slipped`: TodayPlan.slipped's ids, so a plan left behind on a past day counts as late, as on Today.
    public static func of(_ t: NexusTask, today: String, slipped: Set<String> = []) -> TaskWhen {
        if !t.done && ((t.due.map { $0 < today } ?? false) || slipped.contains(t.id)) { return .late }
        let next = t.plannedDays.filter { Days.isIso($0) && $0 >= today }.min()
        guard let d = [next, t.due].compactMap({ $0 }).min() else { return TaskWhen.none }
        let n = Days.between(today, d)
        return n <= 0 ? .today : n == 1 ? .tomorrow : n <= 7 ? .week : .later
    }

    /// `rows` in sections, in order, each keeping the list's own order; empty sections left out.
    public static func groups(_ rows: [NexusTask], today: String, slipped: Set<String> = []) -> [(when: TaskWhen, rows: [NexusTask])] {
        var by: [TaskWhen: [NexusTask]] = [:]
        for t in rows { by[of(t, today: today, slipped: slipped), default: []].append(t) }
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

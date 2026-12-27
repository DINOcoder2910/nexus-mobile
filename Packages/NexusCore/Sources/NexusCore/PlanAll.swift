import Foundation

/// The Planner's All (his yes, Dec 23 2026: "every task you haven't finished in one long list"; the laptop's twin is nexus
/// `desktop/src/screens/PlanAll.tsx`): every open task once, late ones first, then by date, then no day, and what repeats at the end.
public enum PlanAll {
    public struct Section: Identifiable, Equatable {
        public let id: String
        public let label: String
        public var rows: [NexusTask]
        public static func == (a: Section, b: Section) -> Bool { a.id == b.id && a.rows.map(\.id) == b.rows.map(\.id) }
    }

    /// Tasks' All, and the steps that are late or have a deadline of their own (All keeps those under their task, where a late one
    /// would not show); By day's sections (TaskWhen), each by date, the repeats in one of their own.
    public static func sections(_ p: Planning) -> [Section] {
        let late = TodayPlan.slipped(p).map(\.task)
        var seen = Set<String>()
        let every = (p.tasks(.all) + p.tasks(.deadlines) + late).filter { seen.insert($0.id).inserted }
        // sorted by date, a tie as the lists had it
        let rows = every.enumerated().map { (at: $0.offset, date: date($0.element, today: p.today), task: $0.element) }
            .sorted { ($0.date, $0.at) < ($1.date, $1.at) }.map(\.task)
        var out = TaskWhen.groups(rows.filter { !$0.isRepeat }, today: p.today)
            .map { Section(id: $0.when.rawValue, label: $0.when.label, rows: $0.rows) }
        let repeats = rows.filter(\.isRepeat)
        if !repeats.isEmpty { out.append(Section(id: "repeats", label: "Repeats", rows: repeats)) }
        return out
    }

    /// What the line at the top says is in it: the tasks (the number Tasks shows), then the steps it lists on their own.
    public static func count(_ p: Planning) -> String {
        let tasks = p.tasks(.all).count, steps = sections(p).reduce(0) { $0 + $1.rows.count } - tasks
        let first = "\(tasks) \(tasks == 1 ? "task" : "tasks") to do"
        if steps <= 0 { return first }
        return first + " and \(steps) \(steps == 1 ? "step with its own deadline" : "steps with their own deadlines")"
    }

    /// The day a drop moves it from: its next planned day, else the last one that went by (a slipped task moves, it isn't planned
    /// twice); none for a repeat.
    public static func movesFrom(_ t: NexusTask, today: String) -> String? {
        if t.isRepeat { return nil }
        let days = t.plannedDays.filter { Days.isIso($0) }
        return days.filter { $0 >= today }.min() ?? days.max()
    }

    /// Where it stands in the list: its deadline or its planned day, whichever comes first.
    static func date(_ t: NexusTask, today: String) -> String { [t.due, movesFrom(t, today: today)].compactMap { $0 }.min() ?? "" }
}

import Foundation

/// What Today, the Planner and the Tasks lenses show, worked out from a snapshot (the iPad's half of the laptop's `planner.js`).
public struct Planning {
    public let s: Snapshot
    public let today: String

    /// The hour the day starts (a time before it is that night's, so it comes last in a day's order).
    public let dayStart: Int

    public init(_ s: Snapshot, today: String = Days.today(), dayStart: Int = Days.dayStartHour) { self.s = s; self.today = today; self.dayStart = dayStart }

    /// Every task that counts (not done, not Someday, not in a parked workstream, not a project Claude's question, nor only waiting to ask someone: `isQuietAsk`), in file order. Worked out once for this Planning
    /// (the snapshot never changes under it): Today, the Planner and the lenses each ask for it several times a redraw, a walk of every
    /// task each time (his iPhone's freeze report, Dec 18 2026: `open` in TodayPlan.day for 3.9 s).
    public var open: [NexusTask] {
        memo.lock.lock(); defer { memo.lock.unlock() }
        if let o = memo.open { return o }
        let o = s.order.compactMap { s.tasks[$0] }.filter { !$0.done && s.counts($0) && !$0.isQuestion && !$0.isQuietAsk }
        memo.open = o
        return o
    }
    private let memo = Memo()
    final class Memo: @unchecked Sendable {
        let lock = NSLock()
        var open: [NexusTask]?
        var counts: (inbox: Int, of: [String: Int])?
        var plans: [String: [NexusTask]] = [:]
        var rows: [String: [NexusTask]] = [:]
        var slips: [TodayPlan.Slip]?
        var done: [NexusTask]?
    }

    /// Worked out once for this Planning, like `open`: a day's list is asked for by Today, the sidebar's number, the Live Activity and
    /// the widget at each redraw, and each asking filtered every task and put the day in order again.
    func once<T>(_ at: ReferenceWritableKeyPath<Memo, T?>, _ make: () -> T) -> T {
        memo.lock.lock()
        let was = memo[keyPath: at]
        memo.lock.unlock()
        if let was { return was }
        let made = make()
        memo.lock.lock(); defer { memo.lock.unlock() }
        memo[keyPath: at] = made
        return made
    }

    /// Every task ticked for good that has the day it was done, in file order.
    var doneTasks: [NexusTask] { once(\.done) { s.order.compactMap { s.tasks[$0] }.filter { $0.done && $0.doneOn != nil } } }

    func sorted(_ ts: [NexusTask]) -> [NexusTask] { ts.sorted { $0.order < $1.order } }

    // MARK: days

    /// What the one order (DayOrder.swift) needs of a task on `day`.
    func facts(_ t: NexusTask, on day: String) -> DayOrder.Facts {
        DayOrder.Facts(id: t.id, time: t.time(on: day), due: t.due, file: t.file, pos: t.order)
    }

    /// Open tasks planned on `day`, in the one order: with a time by time, then your order of that day (`nexus-day-order.yaml`),
    /// then deadline, then file order. Never by name.
    public func planned(on day: String) -> [NexusTask] {
        DayOrder.sorted(open.filter { $0.plannedDays.contains(day) && !$0.rowDone(on: day) }, keys: s.dayOrder[day] ?? [], dayStart: dayStart) { facts($0, on: day) }
    }

    // MARK: the Calendar's dates

    /// The date a planned time is on: one before the day start is the night after its planned day (the laptop's `cal_tasks`).
    public func date(of e: PlanEntry) -> String {
        (DayOrder.minutes(e.time, dayStart: dayStart) ?? 0) >= 24 * 60 ? Days.add(e.day, 1) : e.day
    }

    /// The planned day of a time on a date: the small hours belong to the day before.
    public func planDay(date: String, minute: Int) -> String { minute < dayStart * 60 ? Days.add(date, -1) : date }

    /// The open tasks planned at a time on a date, with the minute of it: the night of the day before first, then the day's own.
    public func timed(onDate date: String) -> [(task: NexusTask, minute: Int)] {
        [Days.add(date, -1), date].flatMap { day in
            planned(on: day).compactMap { t in
                guard let time = t.time(on: day), let m = DayLayout.minutes(time), planDay(date: date, minute: m) == day else { return nil }
                return (t, m)
            }
        }
    }

    /// A day's tasks as the Planner's days have them (the laptop's `planned_days`): planned that day, and from today on the repeats
    /// that fall that day; a repeat ticked that day is left out, and a longer one's missed day is on today. In the one order.
    public func dayRows(on day: String) -> [NexusTask] {
        once(\.rows[at: day]) { workRows(on: day) }
    }

    private func workRows(on day: String) -> [NexusTask] {
        let rows = open.filter { t in
            if t.every == nil { return t.plannedDays.contains(day) }
            if day == today && t.missedDay(day) != nil { return true }
            return (t.plannedDays.contains(day) || (day >= today && t.repeats(on: day))) && !t.rowDone(on: day)
        }
        return DayOrder.sorted(rows, keys: s.dayOrder[day] ?? [], dayStart: dayStart) { facts($0, on: day) }
    }

    /// Today's plan, as the laptop's: what is planned for today, what is due today without being planned for it (not a repeat) and
    /// the repeats that fall today (not ticked today), in the one order.
    public var todayPlan: [NexusTask] { dayPlan(on: today) }

    /// Open tasks whose deadline is `day`.
    public func due(on day: String) -> [NexusTask] { open.filter { $0.due == day } }

    /// What slipped, the one list every place counts (TodayPlan.slipped).
    public var slipped: [NexusTask] { TodayPlan.slipped(self).map(\.task) }

    /// Deadlines today or already passed that are not on today's plan, latest first.
    public var dueNow: [NexusTask] {
        open.filter { t in t.due.map { $0 <= today } ?? false && !t.plannedDays.contains(today) && t.every == nil }
            .sorted { ($0.due ?? "", $0.file, $0.order) < ($1.due ?? "", $1.file, $1.order) }
    }

    /// Repeating tasks that fall today.
    public var repeatsToday: [NexusTask] {
        open.filter { t in
            t.every != nil && !t.plannedDays.contains(today) && !t.rowDone(on: today) && t.repeats(on: today)
        }
    }

    /// Key tasks with a deadline, soonest first (late ones included).
    public var keyDates: [NexusTask] {
        open.filter { $0.key && $0.due != nil }.sorted { ($0.due!, $0.file, $0.order) < ($1.due!, $1.file, $1.order) }
    }

    /// Hours planned on a day (a task's own estimate, else its open subtasks' total).
    public func load(on day: String) -> Double {
        planned(on: day).reduce(0) { $0 + (estimate($1) ?? 0) }
    }

    public func estimate(_ t: NexusTask) -> Double? {
        if let h = t.estHours { return h }
        let kids = s.children(of: t).filter { !$0.done }
        let sum = kids.compactMap { estimate($0) }.reduce(0, +)
        return sum > 0 ? sum : nil
    }

    /// Open tasks not planned for today or later: the Planner's task bank (tasks first, their subtasks after them).
    public var bank: [NexusTask] {
        open.filter { t in !t.plannedDays.contains { $0 >= today } && t.every == nil }
    }

    // MARK: a task's facts

    /// "3/7" of everything under it, or nil without subtasks.
    public func progress(_ t: NexusTask) -> (done: Int, total: Int)? {
        let all = s.descendants(of: t).filter { !$0.someday || t.someday }
        return all.isEmpty ? nil : (all.filter(\.done).count, all.count)
    }

    /// "Physics HW sheet › Q1–5": the titles above a subtask.
    public func crumb(_ t: NexusTask) -> String? {
        let a = s.ancestors(of: t)
        return a.isEmpty ? nil : a.map(\.text).joined(separator: " › ")
    }

    /// The nearest deadline: its own, else the one above it.
    public func deadline(_ t: NexusTask) -> String? {
        t.due ?? s.ancestors(of: t).reversed().compactMap(\.due).first
    }

    // MARK: Tasks lenses

    public enum Lens: String, CaseIterable, Identifiable {
        case all = "All", deadlines = "Deadlines", waiting = "Waiting on", asks = "Next time", noDate = "No date", slipped = "Slipped", quiet = "Untouched", done = "Done", sometime = "Sometime", someday = "Someday"
        public var id: String { rawValue }
    }

    public func tasks(_ lens: Lens) -> [NexusTask] {
        switch lens {
        case .all: return open.filter { $0.parent == nil || (s.tasks[$0.parent!]?.done ?? true) }
        case .deadlines: return open.filter { $0.due != nil }.sorted { ($0.key ? 0 : 1, $0.due!, $0.order) < ($1.key ? 0 : 1, $1.due!, $1.order) }
        case .waiting: return open.filter { $0.waitingOn != nil }.sorted { ($0.waitingSince ?? "9", $0.order) < ($1.waitingSince ?? "9", $1.order) }
        case .asks: return TaskLenses.rows(self, .asks)
        case .noDate: return open.filter { $0.due == nil && $0.plan.isEmpty && $0.every == nil && $0.waitingOn == nil && $0.children.isEmpty && $0.sometime == nil }
        case .sometime: return TaskLenses.rows(self, .sometime)
        case .slipped: return slipped
        case .quiet: return TaskLenses.rows(self, .quiet)
        case .done:
            let from = Days.add(today, -14)
            return doneTasks.filter { $0.doneOn.map { $0 >= from } ?? false }
                .sorted { ($0.doneOn ?? "", -$0.order) > ($1.doneOn ?? "", -$1.order) }
        case .someday: return s.order.compactMap { s.tasks[$0] }.filter { $0.ownSomeday && !$0.done }
        }
    }

    /// Tasks of a workstream (or the Inbox for nil), top level, in file order, without those only waiting to ask someone.
    public func top(of workstream: String?) -> [NexusTask] {
        let file = workstream.flatMap { s.workstreams[$0]?.tasksFile } ?? "inbox.yaml"
        return (s.top[file] ?? []).compactMap { s.tasks[$0] }.filter { !$0.isQuietAsk }
    }

    /// Open tasks in a workstream (not Someday), counting every level.
    public func openCount(_ workstream: String?) -> Int {
        let c = openCounts
        return workstream.map { c.of[$0] ?? 0 } ?? c.inbox
    }

    /// Every workstream's count in one walk of the open tasks, kept: the sidebar asks for each subject's on every redraw, and a walk
    /// for each stopped his iPad for 4.5 s (freeze report, Dec 22 2026).
    private var openCounts: (inbox: Int, of: [String: Int]) {
        let all = open
        memo.lock.lock(); defer { memo.lock.unlock() }
        if let c = memo.counts { return c }
        var inbox = 0, of: [String: Int] = [:]
        for t in all {
            // its own and those its `also:` names (one task, several places), each once: NexusTask.shows(in:)
            if let w = t.workstream { of[w, default: 0] += 1 } else { inbox += 1 }
            if !t.also.isEmpty { for w in Set(t.also) where w != t.workstream { of[w, default: 0] += 1 } }
        }
        memo.counts = (inbox, of)
        return (inbox, of)
    }
}

extension Dictionary {
    /// The value under a key as a property of the dictionary, for a key path to it (`Planning.once`).
    subscript(at key: Key) -> Value? {
        get { self[key] }
        set { self[key] = newValue }
    }
}

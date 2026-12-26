import Foundation
import NexusRust

/// What Today, the Planner and the Tasks lenses show of a snapshot. The rules are the laptop's own, in the shared Rust core
/// (PlanCore.swift); here are the plain filters and the counts beside them.
public struct Planning {
    public let s: Snapshot
    public let today: String

    /// The hour the day starts (a time before it is that night's, so it comes last in a day's order).
    public let dayStart: Int

    public init(_ s: Snapshot, today: String = Days.today(), dayStart: Int = Days.dayStartHour) { self.s = s; self.today = today; self.dayStart = dayStart }

    /// Every task that counts (not done, not Someday, not in a parked workstream, not a project Claude's question), in file order. Worked out once for this Planning
    /// (the snapshot never changes under it): Today, the Planner and the lenses each ask for it several times a redraw, a walk of every
    /// task each time (his iPhone's freeze report, Dec 18 2026: `open` in TodayPlan.day for 3.9 s).
    public var open: [NexusTask] {
        memo.lock.lock(); defer { memo.lock.unlock() }
        if let o = memo.open { return o }
        let o = s.order.compactMap { s.tasks[$0] }.filter { !$0.done && s.counts($0) && !$0.isQuestion }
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
        var planned: [String: [NexusTask]] = [:]
        var lenses: [String: [NexusTask]] = [:]
        var keys: [NexusTask]?
        var bank: [NexusTask]?
        var core: PlanCore?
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

    // MARK: the core's answers (PlanCore.swift): which tasks and in what order is worked out there, each once for this Planning

    /// The snapshot's index, or one made of its tasks when it was made in code.
    var core: PlanCore { s.plan ?? once(\.core) { PlanCore(madeFrom: s) } }

    /// What the core needs to know of now. `now`: minutes since midnight.
    func clock(_ now: Int) -> PlanClock {
        PlanClock(today: today, now: UInt32(clamping: now), order: s.dayOrder, dayStart: UInt32(clamping: dayStart),
                  from: UInt32(TodayPlan.dayFrom), to: UInt32(TodayPlan.dayTo))
    }

    // MARK: days

    /// Open tasks planned on `day`, in the one order: with a time by time, then your order of that day (`nexus-day-order.yaml`),
    /// then deadline, then file order. Never by name.
    public func planned(on day: String) -> [NexusTask] { planned(on: day, repeats: false) }

    /// A day's tasks as the Planner's days have them (the laptop's `planned_days`): planned that day, and from today on the repeats
    /// that fall that day; a repeat ticked that day is left out. In the one order.
    public func dayRows(on day: String) -> [NexusTask] { planned(on: day, repeats: day >= today) }

    private func planned(on day: String, repeats: Bool) -> [NexusTask] {
        once(repeats ? \.rows[at: day] : \.planned[at: day]) {
            core.tasks(core.index.plannedOn(day: day, repeats: repeats, order: s.dayOrder, dayStart: UInt32(clamping: dayStart)), in: s)
        }
    }

    /// A day's list as Today has it: planned that day, due that day without being planned for it (not a repeat, not a promise someone
    /// else owes him: a task waiting on someone stays theirs), and the repeats that fall that day; open, a repeat ticked that day left
    /// out; in the one order.
    public func dayPlan(on day: String) -> [NexusTask] {
        once(\.plans[at: day]) { core.tasks(core.index.dayPlan(day: day, order: s.dayOrder, dayStart: UInt32(clamping: dayStart)), in: s) }
    }

    /// Today's plan, as the laptop's.
    public var todayPlan: [NexusTask] { dayPlan(on: today) }

    /// Open tasks whose deadline is `day`.
    public func due(on day: String) -> [NexusTask] { open.filter { $0.due == day } }

    /// Promises due `day` that someone else owes him (an open task waiting on them, not a repeat): theirs, not his to-do, so Today
    /// shows them as one quiet "Due from others" line.
    public func dueFromOthers(on day: String) -> [NexusTask] { core.tasks(core.index.dueFromOthers(day: day), in: s) }

    /// What slipped, the one list every place counts (TodayPlan.slipped).
    public var slipped: [NexusTask] { TodayPlan.slipped(self).map(\.task) }

    /// Key tasks with a deadline, soonest first (late ones included).
    public var keyDates: [NexusTask] { once(\.keys) { core.tasks(core.index.keyDates(today: today).map(\.at), in: s) } }

    public func estimate(_ t: NexusTask) -> Double? {
        if let h = t.estHours { return h }
        let kids = s.children(of: t).filter { !$0.done }
        let sum = kids.compactMap { estimate($0) }.reduce(0, +)
        return sum > 0 ? sum : nil
    }

    /// Open tasks not planned for today or later, repeats and waits left out: the Planner's task bank.
    public var bank: [NexusTask] { once(\.bank) { core.tasks(core.index.week(clock: clock(0), start: today, events: [], most: nil).bank, in: s) } }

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
        case all = "All", deadlines = "Deadlines", waiting = "Waiting on", noDate = "No date", slipped = "Slipped", quiet = "Untouched", done = "Done", sometime = "Sometime", someday = "Someday"
        public var id: String { rawValue }
    }

    public func tasks(_ lens: Lens) -> [NexusTask] { TaskLenses.rows(self, lens) }

    /// Open tasks of a workstream (or the Inbox for nil), top level, in file order.
    public func top(of workstream: String?) -> [NexusTask] {
        let file = workstream.flatMap { s.workstreams[$0]?.tasksFile } ?? "inbox.yaml"
        return (s.top[file] ?? []).compactMap { s.tasks[$0] }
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

import Foundation

/// Even out (nexus `desktop/backend/src/improve.rs` `even_out`): which untimed tasks to move off a day that is over its free time, and
/// where: the day with the most room before each one's deadline, within two weeks. Here with this device's calendars, as the
/// Planner's own sums (WeekPlan).
extension WeekPlan {
    public struct Move: Equatable {
        public var task: NexusTask
        public var from: String
        public var to: String
        public var minutes: Int
    }

    /// How far past a day its work may go.
    public static let evenHorizon = 13

    /// The first and the last day to know the room of, to even out these days; nil when there are none.
    public static func evenSpan(_ days: [String]) -> (start: String, count: Int)? {
        guard let a = days.min(), let b = days.max() else { return nil }
        return (a, Days.between(a, b) + evenHorizon + 1)
    }

    /// Each of `days` over its free time in turn, soonest first, with what the days before it already sent counted in. `w` holds
    /// `evenSpan(days)`; `off` are the days he took off, which take nothing.
    public static func evenOut(_ w: Week, days: [String], off: Set<String> = []) -> [Move] {
        var rows: [String: [NexusTask]] = [:]
        var load: [String: Int] = [:]
        var free: [String: Int] = [:]
        for d in w.days where !d.past { rows[d.date] = d.planned; load[d.date] = d.load; free[d.date] = d.free }
        var out: [Move] = []
        for day in Set(days).sorted() {
            guard var over = load[day].map({ $0 - (free[day] ?? 0) }), over > 0 else { continue }
            let last = Days.add(day, evenHorizon)
            // what can move: untimed work with an estimate, not a repeat; no deadline first, then the latest deadline
            let can = (rows[day] ?? []).filter { t in
                t.hasId && !t.done && t.every == nil && t.everyRaw == nil && t.time(on: day) == nil && TodayPlan.minutes(t) > 0
            }
            let order = can.enumerated().sorted { a, b in
                switch (a.element.due, b.element.due) {
                case (nil, nil): return a.offset < b.offset
                case (nil, _): return true
                case (_, nil): return false
                case let (x?, y?): return x != y ? x > y : a.offset < b.offset
                }
            }.map(\.element)
            for t in order {
                if over <= 0 { break }
                let est = TodayPlan.minutes(t)
                let end = min(t.due.map { Days.add($0, -1) } ?? last, last)
                var best: (left: Int, day: String)?
                var d = Days.add(day, 1)
                while d <= end {
                    // a day that has it already isn't a place for it: two sittings would become one
                    if let l = load[d], let f = free[d], !off.contains(d), f - l >= est, f - l > (best?.left ?? -1),
                       !(rows[d] ?? []).contains(where: { $0.id == t.id }) { best = (f - l, d) }
                    d = Days.add(d, 1)
                }
                guard let to = best?.day else { continue }
                load[day, default: 0] -= est
                load[to, default: 0] += est
                rows[day]?.removeAll { $0.id == t.id }
                rows[to, default: []].append(t)
                over -= est
                out.append(Move(task: t, from: day, to: to, minutes: est))
            }
        }
        return out
    }

    /// Every moved task once, with the plan it ends up with (one can move on from the day it first went to).
    public static func plans(after moves: [Move]) -> [(task: NexusTask, plan: [PlanEntry])] {
        var order: [NexusTask] = []
        var plan: [String: [PlanEntry]] = [:]
        for m in moves {
            if plan[m.task.id] == nil { order.append(m.task); plan[m.task.id] = m.task.plan }
            plan[m.task.id]?.removeAll { $0.day == m.from || $0.day == m.to }
            plan[m.task.id]?.append(PlanEntry(day: m.to, time: nil))
        }
        return order.map { ($0, plan[$0.id] ?? []) }
    }
}

extension TaskEditor {
    /// Several tasks' plans as one step (Even out the week), so one Undo puts every file back. One that can't be written puts the
    /// ones before it back too.
    public func setPlans(_ plans: [(task: NexusTask, plan: [PlanEntry])], in s: Snapshot, message: String) throws -> Change {
        var done: [Change] = []
        do {
            for p in plans { done.append(try setPlan(p.task, p.plan, in: s)) }
        } catch {
            if !done.isEmpty { try? undo(Self.joined(done, message: message)) }
            throw error
        }
        return Self.joined(done, message: message)
    }

    /// Changes made one after another as one: each file's text from before the first and after the last.
    static func joined(_ changes: [Change], message: String) -> Change {
        var order: [String] = []
        var first: [String: Change] = [:]
        var last: [String: String] = [:]
        for c in changes {
            var head = c
            head.also = []
            for x in [head] + c.also where x.before != x.after {
                if first[x.file] == nil { first[x.file] = x; order.append(x.file) }
                last[x.file] = x.after
            }
        }
        var parts: [Change] = order.compactMap { f in
            guard let x = first[f] else { return nil }
            var y = Change(file: f, before: x.before, after: last[f] ?? x.after, message: "")
            y.created = x.created
            return y
        }
        guard !parts.isEmpty else { return Change(file: "inbox.yaml", before: "", after: "", message: message) }
        var c = parts.removeFirst()
        c.message = message
        c.also = parts
        return c
    }
}

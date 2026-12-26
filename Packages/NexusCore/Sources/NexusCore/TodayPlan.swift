import Foundation
import NexusRust

/// Today as the new laptop app has it (nexus `desktop/backend/src/plan.rs today_view`, Nov 20 2026): your list in the one day order,
/// the day's free gaps between events and timed tasks, suggested times for the first untimed tasks, Next up, Key dates, what
/// slipped, and tomorrow's shape. Pure: the screen hands in the events' times and the minute it is now.
public enum TodayPlan {
    /// The hours the day card shows and free time counts in: 8 am to 10 pm.
    public static let dayFrom = 8 * 60
    public static let dayTo = 22 * 60
    /// A timed task with no estimate takes this long on the day.
    public static let defaultBlock = 30

    /// A stretch of the day in minutes from midnight, [start, end).
    public struct Span: Equatable, Hashable {
        public var start: Int
        public var end: Int
        public init(_ start: Int, _ end: Int) { self.start = start; self.end = end }
        public var minutes: Int { end - start }
    }

    /// A suggested time for an untimed task (Plan my day, the dashed blocks on the day card).
    public struct Suggestion: Equatable {
        public var id: String
        public var title: String
        public var span: Span
    }

    /// A task that slipped: its deadline passed (`late`) or it was planned on a day before today and not done.
    public struct Slip: Equatable {
        public var task: NexusTask
        /// The day it was due or planned.
        public var was: String
        public var late: Bool
    }

    public struct KeyDate: Equatable {
        public var task: NexusTask
        /// Days from today to the deadline (negative: late).
        public var days: Int
    }

    public struct Tomorrow: Equatable {
        public var date: String
        public var list: [NexusTask]
        /// Minutes planned (the tasks' own estimates).
        public var planned: Int
        /// Minutes free between 8 am and 10 pm.
        public var free: Int
        /// The longest free stretch.
        public var longest: Span?
    }

    public struct Day: Equatable {
        public var today: String
        public var now: Int
        /// Your list: planned today or due today, open, in the one order.
        public var list: [NexusTask]
        /// Ticked today (planned or due today).
        public var done: [NexusTask]
        /// Minutes the open list's estimates add up to.
        public var estLeft: Int
        /// Minutes free from now to 10 pm.
        public var freeLeft: Int
        /// The day's free gaps from 8 am (the day card's hatched blocks).
        public var gaps: [Span]
        public var suggestions: [Suggestion]
        public var next: NexusTask?
        public var keyDates: [KeyDate]
        public var slipped: [Slip]
        public var tomorrow: Tomorrow
        /// Promises due today that someone else owes him (Planning.dueFromOthers): never on the list, one quiet line under it.
        public var dueFromOthers: [NexusTask] = []
        /// Planned for this week or this month with no day yet, and a passed week's or month's still open (Sometime.due; the
        /// laptop's plan.rs sometime_now): the quiet This week fold under the list, the oldest span first, a week before a month.
        public var sometime: [NexusTask] = []

        /// The time a task has today ("HH:MM"), if any.
        public func time(_ t: NexusTask) -> String? { t.time(on: today) }
    }

    /// A task's own estimate in minutes (0 without one).
    public static func minutes(_ t: NexusTask) -> Int { t.est == nil ? 0 : Int(planEstMin(est: t.est)) }

    /// "HH:MM" as minutes from midnight.
    public static func clock(_ hm: String?) -> Int? { DayOrder.minutes(hm) }

    /// The free gaps in [from, to) between busy stretches (a gap under 15 minutes doesn't count).
    public static func gaps(_ busy: [Span], from: Int, to: Int) -> [Span] {
        planGaps(busy: PlanCore.spans(busy), from: UInt32(clamping: from), to: UInt32(clamping: to)).map(PlanCore.span)
    }

    /// A timed task's stretch on `day`.
    public static func span(_ t: NexusTask, on day: String) -> Span? {
        guard let s = clock(t.time(on: day)) else { return nil }
        let e = minutes(t)
        return Span(s, s + (e > 0 ? e : defaultBlock))
    }

    /// Everything Today shows, as the laptop's core works it out (planview.rs `today`). `events(day)`: the timed events of a day as
    /// spans; `now`: minutes since midnight.
    public static func day(_ p: Planning, now: Int, events: (String) -> [Span]) -> Day {
        let c = p.core, s = p.s
        let v = c.index.today(clock: p.clock(now), events: PlanCore.spans(events(p.today)), eventsTomorrow: PlanCore.spans(events(Days.add(p.today, 1))))
        let tomorrow = Tomorrow(date: v.tomorrow.date, list: c.tasks(v.tomorrow.list, in: s), planned: Int(v.tomorrow.planned),
                                free: Int(v.tomorrow.free), longest: v.tomorrow.longest.map(PlanCore.span))
        var out = Day(today: p.today, now: now, list: c.tasks(v.list, in: s), done: c.tasks(v.done, in: s), estLeft: Int(v.estLeft),
                      freeLeft: Int(v.freeLeft), gaps: v.gaps.map(PlanCore.span),
                      suggestions: v.suggestions.compactMap { x in c.task(x.at, in: s).map { Suggestion(id: $0.id, title: $0.text, span: PlanCore.span(x.span)) } },
                      next: c.task(v.next, in: s),
                      keyDates: v.keyDates.compactMap { x in c.task(x.at, in: s).map { KeyDate(task: $0, days: Int(x.days)) } },
                      slipped: slips(v.slipped, p), tomorrow: tomorrow)
        out.dueFromOthers = c.tasks(v.dueFromOthers, in: s)
        out.sometime = c.tasks(v.sometime, in: s)
        return out
    }

    /// One promise on Today's "Due from others" line, as the laptop's Today.tsx says it: "Ms K: Send the outline" (just the title
    /// when the wait names no one).
    public static func otherWords(_ t: NexusTask) -> String {
        let who = (t.waitingOn ?? "").trimmingCharacters(in: .whitespaces)
        return who.isEmpty ? t.text : who + ": " + t.text
    }

    /// What slipped (planview.rs `slipped`; both apps run the shared slipped.json): a deadline passed with no plan from today on, then
    /// every task planned on a day before today that was not done and is not planned again (`was`: the latest such day). Repeats and
    /// waits are left out. Least late first. Today, Home's count, the Planner's bank and Tasks' Slipped all use this.
    public static func slipped(_ p: Planning) -> [Slip] { p.once(\.slips) { slips(p.core.index.slipped(today: p.today), p) } }

    private static func slips(_ l: [PlanSlip], _ p: Planning) -> [Slip] {
        l.compactMap { x in p.core.task(x.at, in: p.s).map { Slip(task: $0, was: x.was, late: x.late) } }
    }
}

/// The Planner's week, as the new laptop app has it (nexus `desktop/backend/src/plan.rs` `week_view`): each day's load against its free
/// time, its events' and deadlines' rows, a lane per subject across the week, and the task bank.
public enum WeekPlan {
    public struct Day: Equatable {
        public var date: String
        /// Planned that day (from today on), in the one order.
        public var planned: [NexusTask]
        /// Open tasks whose deadline is that day.
        public var deadlines: [NexusTask]
        /// Minutes planned (the tasks' own estimates).
        public var load: Int
        /// Minutes free between 8 am and 10 pm (from now, today).
        public var free: Int
        public var past: Bool
        /// Over its free time (not a past day).
        public var over: Bool { !past && load > free && load > 0 }
    }

    /// One subject's row across the week (nil: the Inbox).
    public struct Lane: Equatable {
        public var workstream: String?
        public var days: [[NexusTask]]
        public var count: Int { days.reduce(0) { $0 + $1.count } }
        public var minutes: Int { days.reduce(0) { $0 + $1.reduce(0) { $0 + TodayPlan.minutes($1) } } }
    }

    public struct Week: Equatable {
        public var today: String
        public var start: String
        public var days: [Day]
        public var lanes: [Lane]
        /// Open tasks with no plan from today on (not repeats, not waits), in file order.
        public var bank: [NexusTask]
        /// The bank's tasks that slipped (TodayPlan.slipped).
        public var slipped: Set<String>
        public var load: Int { days.reduce(0) { $0 + $1.load } }
        public var overDays: [Day] { days.filter(\.over) }
    }

    /// One free stretch Find time offers: its day and its minutes from midnight.
    public struct Slot: Equatable {
        public var day: String
        public var span: TodayPlan.Span
    }

    private static func busy(_ start: String, _ count: Int, _ events: (String) -> [TodayPlan.Span]) -> [[PlanSpan]] {
        (0..<max(1, count)).map { PlanCore.spans(events(Days.add(start, $0))) }
    }

    /// Find time (planview.rs `find_time`): the free stretches of at least `minutes` in the `days` from `start`, between the day's
    /// events and timed tasks, from 8 am (from now, today) to 10 pm, none on a day he took off; here with this device's calendars.
    public static func findTime(_ p: Planning, start: String, now: Int, minutes: Int, days: Int = 7, events: (String) -> [TodayPlan.Span]) -> [Slot] {
        p.core.index.findTime(clock: p.clock(now), start: start, events: busy(start, days, events), off: Array(p.s.daysOff), minutes: UInt32(clamping: minutes))
            .map { Slot(day: $0.day, span: PlanCore.span($0.span)) }
    }

    /// `days`: how many days from `start` (the Planner's 2 days, 3 days, Week, or Month: 35).
    public static func week(_ p: Planning, start: String, now: Int, days count: Int = 7, events: (String) -> [TodayPlan.Span]) -> Week {
        let c = p.core, s = p.s
        let v = c.index.week(clock: p.clock(now), start: start, events: busy(start, count, events), most: nil)
        return Week(today: p.today, start: start,
                    days: v.days.map { Day(date: $0.date, planned: c.tasks($0.planned, in: s), deadlines: c.tasks($0.deadlines, in: s), load: Int($0.load),
                                           free: Int($0.free), past: $0.past) },
                    lanes: v.lanes.map { l in Lane(workstream: l.workstream, days: l.days.map { c.tasks($0, in: s) }) },
                    bank: c.tasks(v.bank, in: s), slipped: Set(c.tasks(v.slipped, in: s).map(\.id)))
    }
}

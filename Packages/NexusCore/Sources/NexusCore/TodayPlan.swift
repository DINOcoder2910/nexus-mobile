import Foundation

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
    public static func minutes(_ t: NexusTask) -> Int { Int(((t.estHours ?? 0) * 60).rounded()) }

    /// "HH:MM" as minutes from midnight.
    public static func clock(_ hm: String?) -> Int? { DayOrder.minutes(hm) }

    /// The free gaps in [from, to) between busy stretches (a gap under 15 minutes doesn't count).
    public static func gaps(_ busy: [Span], from: Int, to: Int) -> [Span] {
        var out: [Span] = []
        var at = from
        for b in busy.sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) }) {
            if b.end <= at { continue }
            if b.start >= to { break }
            if b.start > at && b.start - at >= 15 { out.append(Span(at, min(b.start, to))) }
            at = max(at, b.end)
        }
        if to > at && to - at >= 15 { out.append(Span(at, to)) }
        return out
    }

    /// A timed task's stretch on `day`.
    public static func span(_ t: NexusTask, on day: String) -> Span? {
        guard let s = clock(t.time(on: day)) else { return nil }
        let e = minutes(t)
        return Span(s, s + (e > 0 ? e : defaultBlock))
    }

    /// The busy stretches of a day: its timed events and its open timed tasks.
    static func busy(_ rows: [NexusTask], on day: String, events: [Span]) -> [Span] {
        events + rows.filter { !$0.done }.compactMap { span($0, on: day) }
    }

    /// Everything Today shows. `events(day)`: the timed events of a day as spans; `now`: minutes since midnight.
    public static func day(_ p: Planning, now: Int, events: (String) -> [Span]) -> Day {
        let today = p.today
        let list = p.dayPlan(on: today)
        let evs = events(today)
        let busyToday = busy(list, on: today, events: evs)
        let gapsNow = gaps(busyToday, from: max(now, dayFrom), to: dayTo)
        let gapsAll = gaps(busyToday, from: dayFrom, to: dayTo)

        let listIds = Set(list.map(\.id))
        var done = p.doneTasks
            .filter { $0.doneOn.map { $0.hasPrefix(today) } == true && !listIds.contains($0.id) && ($0.plannedDays.contains(today) || $0.due == today) }
            .sorted { ($0.doneOn ?? "") < ($1.doneOn ?? "") }
        // and a repeat whose today is ticked (it stays open, so after the ones ticked for good)
        done += p.open.filter { $0.ticked(on: today) && !listIds.contains($0.id) }

        // Next up: a timed task going on or next; else the first in your list
        let timedNext = list.compactMap { t -> (Int, NexusTask)? in
            guard let s = span(t, on: today) else { return nil }
            let e = s.start + max(minutes(t), defaultBlock)
            return e > now ? (s.start, t) : nil
        }.min { $0.0 < $1.0 }?.1
        let next = timedNext ?? list.first { $0.time(on: today) == nil }

        // suggestions: the first two untimed tasks with an estimate, in your order, into the free gaps from now (first fit, on the
        // quarter hour)
        var sugg: [Suggestion] = []
        var free = gapsNow.map { Span(($0.start + 14) / 15 * 15, $0.end) }
        for t in list where t.time(on: today) == nil && t.hasId {
            if sugg.count >= 2 { break }
            let need = minutes(t)
            if need == 0 { continue }
            if let i = free.firstIndex(where: { $0.end - $0.start >= need }) {
                sugg.append(Suggestion(id: t.id, title: t.text, span: Span(free[i].start, free[i].start + need)))
                free[i].start = (free[i].start + need + 14) / 15 * 15
            }
        }

        let keys = p.keyDates.map { KeyDate(task: $0, days: Days.between(today, $0.due!)) }

        let tomorrowDay = Days.add(today, 1)
        let tlist = p.dayPlan(on: tomorrowDay)
        let tg = gaps(busy(tlist, on: tomorrowDay, events: events(tomorrowDay)), from: dayFrom, to: dayTo)
        let tomorrow = Tomorrow(date: tomorrowDay, list: tlist, planned: tlist.reduce(0) { $0 + minutes($1) },
                                free: tg.reduce(0) { $0 + $1.minutes }, longest: tg.max { $0.minutes < $1.minutes })

        var out = Day(today: today, now: now, list: list, done: done, estLeft: list.reduce(0) { $0 + minutes($1) },
                      freeLeft: gapsNow.reduce(0) { $0 + $1.minutes }, gaps: gapsAll, suggestions: sugg, next: next,
                      keyDates: keys, slipped: slipped(p), tomorrow: tomorrow)
        out.dueFromOthers = p.dueFromOthers(on: today)
        let onList = Set(list.map(\.id))
        out.sometime = p.open.filter { t in
            guard t.every == nil, t.everyRaw == nil, !onList.contains(t.id), let v = t.sometime else { return false }
            return Sometime.due(v, today: today, plan: t.plannedDays)
        }.sorted { a, b in
            let x = Sometime.read(a.sometime ?? ""), y = Sometime.read(b.sometime ?? "")
            if x?.from != y?.from { return (x?.from ?? "") < (y?.from ?? "") }
            if x?.week != y?.week { return x?.week == true }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
        return out
    }

    /// One promise on Today's "Due from others" line, as the laptop's Today.tsx says it: "Ms K: Send the outline" (just the title
    /// when the wait names no one).
    public static func otherWords(_ t: NexusTask) -> String {
        let who = (t.waitingOn ?? "").trimmingCharacters(in: .whitespaces)
        return who.isEmpty ? t.text : who + ": " + t.text
    }

    public static func slipped(_ p: Planning) -> [Slip] { p.once(\.slips) { workSlipped(p) } }

    /// What slipped, as the laptop has it (nexus `plan.rs slipped`, both run the shared slipped.json): a deadline passed with no plan
    /// from today on, then every task planned on a day before today that was not done and is not planned again (`was`: the latest such
    /// day). Repeats and waits are left out. Least late first. Today, Home's count, the Planner's bank and Tasks' Slipped all use this.
    private static func workSlipped(_ p: Planning) -> [Slip] {
        let today = p.today
        let open = p.open.filter { $0.every == nil && $0.everyRaw == nil && $0.waitingOn == nil }
        func ahead(_ t: NexusTask) -> Bool { t.plannedDays.contains { Days.isIso($0) && $0 >= today } }
        var out: [(Int, Slip)] = []
        var seen = Set<String>()
        for t in open where !ahead(t) {
            if let h = t.due, h < today {
                seen.insert(t.id)
                out.append((Days.between(today, h), Slip(task: t, was: h, late: true)))
            }
        }
        // every missed plan, not only the last planned day's
        for t in open where !ahead(t) && !seen.contains(t.id) {
            guard let cd = t.plannedDays.filter({ Days.isIso($0) && $0 < today }).max() else { continue }
            out.append((Days.between(today, cd), Slip(task: t, was: cd, late: false)))
        }
        // least late first; the same lateness keeps file order
        return out.enumerated().sorted { a, b in a.element.0 != b.element.0 ? a.element.0 > b.element.0 : a.offset < b.offset }
            .map(\.element.1)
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
        public init(workstream: String?, days: [[NexusTask]]) { self.workstream = workstream; self.days = days }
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

    /// Find time (the laptop's improve.rs `findTime`): the free stretches of at least `minutes` in the `days` from `start`, between the
    /// day's events and timed tasks, from 8 am (from now, today) to 10 pm; here with this device's calendars.
    public static func findTime(_ p: Planning, start: String, now: Int, minutes: Int, days: Int = 7, events: (String) -> [TodayPlan.Span]) -> [Slot] {
        var out: [Slot] = []
        for i in 0..<max(1, days) {
            let d = Days.add(start, i)
            guard d >= p.today else { continue }
            let busy = TodayPlan.busy(p.dayRows(on: d), on: d, events: events(d))
            let from = d == p.today ? max(now, TodayPlan.dayFrom) : TodayPlan.dayFrom
            for g in TodayPlan.gaps(busy, from: from, to: TodayPlan.dayTo) where g.minutes >= minutes { out.append(Slot(day: d, span: g)) }
        }
        return out
    }

    /// `days`: how many days from `start` (the Planner's 2 days, 3 days, Week, or Month: 35).
    public static func week(_ p: Planning, start: String, now: Int, days count: Int = 7, events: (String) -> [TodayPlan.Span]) -> Week {
        let today = p.today
        var days: [Day] = []
        var lanes: [String: Lane] = [:]
        var laneOrder: [String] = []
        let count = max(1, count)
        for i in 0..<count {
            let d = Days.add(start, i)
            let rows = d >= today ? p.dayRows(on: d) : []
            let busy = TodayPlan.busy(rows, on: d, events: events(d))
            let free = TodayPlan.gaps(busy, from: d == today ? max(now, TodayPlan.dayFrom) : TodayPlan.dayFrom, to: TodayPlan.dayTo)
            days.append(Day(date: d, planned: rows, deadlines: p.open.filter { $0.due == d }, load: rows.reduce(0) { $0 + TodayPlan.minutes($1) },
                            free: free.reduce(0) { $0 + $1.minutes }, past: d < today))
            for t in rows {
                let k = t.workstream ?? ""
                if lanes[k] == nil { laneOrder.append(k); lanes[k] = Lane(workstream: t.workstream, days: Array(repeating: [], count: count)) }
                lanes[k]!.days[i].append(t)
            }
        }
        // lanes in the sidebar's order (groups, then their subjects), the Inbox last
        var rank: [String: Int] = [:]
        for (n, w) in p.s.groups.flatMap({ p.s.workstreams(in: $0) }).enumerated() where rank[w.id] == nil { rank[w.id] = n }
        let order = laneOrder.enumerated().sorted { a, b in
            let ra = a.element.isEmpty ? Int.max : rank[a.element] ?? Int.max - 1
            let rb = b.element.isEmpty ? Int.max : rank[b.element] ?? Int.max - 1
            return ra != rb ? ra < rb : a.offset < b.offset
        }.map(\.element)
        let slipped = Set(TodayPlan.slipped(p).map(\.task.id))
        let bank = p.open.filter { t in t.every == nil && t.everyRaw == nil && t.waitingOn == nil && !t.plannedDays.contains { $0 >= today } }
        return Week(today: today, start: start, days: days, lanes: order.compactMap { lanes[$0] }, bank: bank, slipped: slipped.intersection(bank.map(\.id)))
    }
}

extension Planning {
    /// A day's list as Today has it (the laptop's core `day_plan`): planned that day, due that day without being planned for it (not
    /// a repeat, not a promise someone else owes him: a task waiting on someone stays theirs), and the repeats that fall that day;
    /// open, a repeat ticked that day left out, and (on today only) a longer one whose last day was missed; in the one order.
    public func dayPlan(on day: String) -> [NexusTask] { once(\.plans[at: day]) { workPlan(on: day) } }

    private func workPlan(on day: String) -> [NexusTask] {
        let missed = Set(day == today ? open.filter { $0.every != nil && $0.missedDay(day) != nil }.map(\.id) : [])
        let all = open.filter { missed.contains($0.id) || !$0.rowDone(on: day) }
        let planned = all.filter { $0.plannedDays.contains(day) }
        let due = all.filter { $0.due == day && !$0.plannedDays.contains(day) && $0.every == nil && $0.everyRaw == nil && $0.waitingOn == nil }
        let repeats = all.filter { (missed.contains($0.id) || $0.repeats(on: day)) && !$0.plannedDays.contains(day) }
        return DayOrder.sorted(planned + due + repeats, keys: s.dayOrder[day] ?? [], dayStart: dayStart) { DayOrder.Facts(id: $0.id, time: $0.time(on: day), due: $0.due, file: $0.file, pos: $0.order) }
    }

    /// Promises due `day` that someone else owes him (an open task waiting on them, not a repeat), in file order: theirs, not his
    /// to-do, so Today shows them as one quiet "Due from others" line (the laptop's plan.rs `due_from_others`, round 6).
    public func dueFromOthers(on day: String) -> [NexusTask] {
        open.filter { $0.due == day && $0.waitingOn != nil && $0.every == nil && $0.everyRaw == nil }
    }
}

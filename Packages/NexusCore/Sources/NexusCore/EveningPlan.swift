import Foundation

/// The evening shutdown's choices (the laptop's Shutdown.tsx, Dec 28 2026): where each open task goes when the day closes, already set
/// to a good guess, what the buttons on the parts change, what closing writes, the way back, and tomorrow in its order. Nothing
/// moves until the day is closed. The app's Sources/Screens/ShutdownSheet.swift draws it.
public enum EveningPlan {
    /// from this many minutes a task left from an earlier day goes to a day with room for it (the backend's `planFit`)
    public static let longFrom = 45
    /// how much of tomorrow shows before "more"
    public static let shown = 9

    /// One task still open: today's, or one left from an earlier day (`was`).
    public struct Row: Equatable, Identifiable {
        public let task: NexusTask
        /// the day it was planned or due, when that has passed
        public let was: String?
        /// its deadline passed (else it was planned that day)
        public let late: Bool
        /// the day on its plan a move takes it from
        public let from: String?
        /// it can be written here
        public let canEdit: Bool
        public var id: String { task.id }

        public init(_ task: NexusTask, today: String, was: String? = nil, late: Bool = false, canEdit: Bool = true) {
            self.task = task
            self.was = was
            self.late = late
            self.canEdit = canEdit
            if let was { from = late ? nil : was } else { from = task.plannedDays.contains(today) ? today : nil }
        }

        /// it comes back on its own, so it has no choice
        public var repeats: Bool { task.every != nil || task.everyRaw != nil }
        public var movable: Bool { canEdit && !repeats }
        /// it asks the backend for a day with room
        public var wantsFit: Bool { was != nil && movable && TodayPlan.minutes(task) >= EveningPlan.longFrom }
    }

    // MARK: the choices

    /// What he chose tonight, and the days with room found for long old work. A day found never replaces a choice he made.
    public struct Choices: Equatable {
        public var made: [String: DayPut] = [:]
        public var fits: [String: String] = [:]
        public init() {}

        /// Due today stays today, the rest goes to tomorrow, long old work to a day with room when that is later than tomorrow.
        public func put(_ r: Row, today: String) -> DayPut {
            if let m = made[r.id] { return m }
            if r.task.due == today { return .day(today) }
            let tomorrow = Days.add(today, 1)
            if r.wantsFit, let f = fits[r.id], f > tomorrow { return .day(f) }
            return .day(tomorrow)
        }

        public mutating func set(_ rows: [Row], _ put: DayPut) { for r in rows { made[r.id] = put } }
    }

    /// A part's one button: its words, the tasks it changes and where they go.
    public struct Bulk: Equatable {
        public let words: String
        public let rows: [Row]
        public let put: DayPut
    }

    /// Still open: "All to tomorrow", or once they are "Keep them on today". Earlier days: "Let them wait", or once they do "All to
    /// tomorrow". What is due today is left alone; nil when fewer than two can move.
    public static func bulk(_ rows: [Row], earlier: Bool, choices: Choices, today: String) -> Bulk? {
        let free: [Row] = rows.filter { $0.movable && $0.task.due != today }
        guard free.count > 1 else { return nil }
        let tomorrow: DayPut = .day(Days.add(today, 1))
        if earlier {
            let wait: Bool = free.allSatisfy { choices.put($0, today: today) == .stay }
            return wait ? Bulk(words: "All to tomorrow", rows: free, put: tomorrow) : Bulk(words: "Let them wait", rows: free, put: .stay)
        }
        let gone: Bool = free.allSatisfy { choices.put($0, today: today) == tomorrow }
        return gone ? Bulk(words: "Keep them on today", rows: free, put: .day(today)) : Bulk(words: "All to tomorrow", rows: free, put: tomorrow)
    }

    // MARK: closing the day

    /// One task's plan as it was and as closing the day leaves it.
    public struct Move: Equatable {
        public let id: String
        public let before: [PlanEntry]
        public let after: [PlanEntry]
        public let put: DayPut
    }

    static func same(_ a: [PlanEntry], _ b: [PlanEntry]) -> Bool { a.map(\.raw).sorted() == b.map(\.raw).sorted() }

    /// What putting `r` there writes, or nil when it is there already. Its other days stay; a time goes along to the new day, unless
    /// that day already has one of its own.
    public static func move(_ r: Row, to put: DayPut, today: String) -> Move? {
        guard r.movable else { return nil }
        let plan = r.task.plan
        var after: [PlanEntry]
        switch put {
        case .stay: return nil
        case .none:
            guard let from = r.from else { return nil }
            after = plan.filter { $0.day != from }
        case .day(let d):
            // (due today and not planned: it is on today's list as it is)
            if d == r.from || (d == today && r.was == nil) { return nil }
            let time: String? = r.task.time(on: d) ?? r.from.flatMap { r.task.time(on: $0) }
            after = plan.filter { $0.day != d && $0.day != r.from }
            after.append(PlanEntry(day: d, time: time))
        }
        after.sort { $0.raw < $1.raw }
        return same(plan, after) ? nil : Move(id: r.id, before: plan, after: after, put: put)
    }

    public static func closing(_ rows: [Row], choices: Choices, today: String) -> [Move] {
        rows.compactMap { move($0, to: choices.put($0, today: today), today: today) }
    }

    /// "3 tasks moved to tomorrow", or "3 tasks put where you chose" when not all went there; nil when none moved.
    public static func said(_ puts: [DayPut], today: String) -> String? {
        guard !puts.isEmpty else { return nil }
        let tomorrow: DayPut = .day(Days.add(today, 1))
        let tasks: String = puts.count == 1 ? "1 task" : "\(puts.count) tasks"
        return tasks + (puts.allSatisfy { $0 == tomorrow } ? " moved to tomorrow" : " put where you chose")
    }

    /// What the evening has moved, for its one Undo.
    public struct Record: Equatable {
        struct Item: Equatable {
            let id: String
            let before: [PlanEntry]
            /// every plan the evening gave it: closing the day's, and a choice changed after it
            var given: [[PlanEntry]]
            var put: DayPut
        }
        private(set) var items: [Item] = []
        public init() {}

        public var isEmpty: Bool { items.isEmpty }
        public func said(today: String) -> String? { EveningPlan.said(items.map(\.put), today: today) }

        public mutating func add(_ moves: [Move]) {
            for m in moves {
                if let i = items.firstIndex(where: { $0.id == m.id }) {
                    items[i].given.append(m.after)
                    items[i].put = m.put
                } else {
                    items.append(Item(id: m.id, before: m.before, given: [m.after], put: m.put))
                }
            }
        }

        /// The plans to write so each is as it was before the evening. A task whose plan was changed somewhere else since is left alone.
        public func back(_ now: (String) -> [PlanEntry]?) -> [(id: String, plan: [PlanEntry])] {
            items.compactMap { it in
                guard let plan = now(it.id), !EveningPlan.same(plan, it.before) else { return nil }
                guard it.given.contains(where: { EveningPlan.same($0, plan) }) else { return nil }
                return (it.id, it.before)
            }
        }
    }

    // MARK: tomorrow

    public struct Lesson: Equatable {
        public let workstream: String, name: String, start: Int, homework: [String]
        public init(workstream: String, name: String, start: Int, homework: [String]) {
            self.workstream = workstream; self.name = name; self.start = start; self.homework = homework
        }
    }

    public struct Event: Equatable {
        public let title: String, start: Int, end: Int
        public init(title: String, start: Int, end: Int) { self.title = title; self.start = start; self.end = end }
    }

    /// One line of tomorrow.
    public struct Slot: Equatable, Identifiable {
        public enum What: Equatable { case lesson(String), event(Int), task(String) }
        public let id: String
        public let what: What
        /// minutes from midnight; nil: any time
        public let start: Int?
        public let title: String
        /// "2h", "due", "until 5pm", "from today"
        public let says: String
        /// something is due: said in amber
        public let due: Bool
    }

    /// The tasks tonight's choices send to tomorrow that aren't there already.
    public static func coming(_ rows: [Row], choices: Choices, there: [NexusTask], due: [NexusTask], today: String) -> [Row] {
        let known = Set((there + due).map(\.id))
        let tomorrow: DayPut = .day(Days.add(today, 1))
        return rows.filter { $0.movable && !known.contains($0.id) && choices.put($0, today: today) == tomorrow }
    }

    /// Tomorrow by the clock (at the same minute classes, events, then tasks), then what has no time: the plan, what else is due, and
    /// what tonight sends there.
    public static func slots(date: String, lessons: [Lesson], events: [Event], list: [NexusTask], due: [NexusTask], coming: [Row]) -> [Slot] {
        let dueIds = Set(due.map(\.id)), listed = Set(list.map(\.id))
        var all: [Slot] = []
        for (i, l) in lessons.enumerated() {
            let hw: String = l.homework.isEmpty ? "class" : "due: " + l.homework.joined(separator: ", ")
            all.append(Slot(id: "c\(i)", what: .lesson(l.workstream), start: l.start, title: l.name, says: hw, due: !l.homework.isEmpty))
        }
        for (i, e) in events.enumerated() where !lessons.contains(where: { $0.start == e.start && $0.name == e.title }) {
            all.append(Slot(id: "e\(i)", what: .event(i), start: e.start, title: e.title, says: "until " + HomeSky.clock(e.end), due: false))
        }
        for t in list {
            let mins: Int = TodayPlan.minutes(t), isDue: Bool = dueIds.contains(t.id)
            all.append(Slot(id: t.id, what: .task(t.id), start: TodayPlan.clock(t.time(on: date)), title: t.text,
                            says: isDue ? "due" : mins > 0 ? HomeSky.dur(mins) : "", due: isDue))
        }
        for t in due where !listed.contains(t.id) {
            all.append(Slot(id: t.id, what: .task(t.id), start: nil, title: (t.key ? "★ " : "") + t.text, says: "due", due: true))
        }
        for r in coming {
            // (its time goes along with it)
            let time: String? = r.from.flatMap { r.task.time(on: $0) }
            all.append(Slot(id: r.id, what: .task(r.id), start: TodayPlan.clock(time), title: r.task.text,
                            says: r.was == nil ? "from today" : "from earlier", due: false))
        }
        let order = all.enumerated().sorted { a, b in
            let x: Int = a.element.start ?? Int.max, y: Int = b.element.start ?? Int.max
            return x == y ? a.offset < b.offset : x < y
        }
        return order.map(\.element)
    }

    /// The lines shown before "7 more" (one line over the limit just shows).
    public static func first(_ slots: [Slot]) -> [Slot] { slots.count <= shown + 1 ? slots : Array(slots.prefix(shown)) }

    /// "starts at 9am, 10h planned of 9h free"
    public static func head(_ slots: [Slot], planned: Int, coming: [Row], free: Int) -> String {
        let load: Int = coming.reduce(planned) { $0 + TodayPlan.minutes($1.task) }
        var out: [String] = []
        if let s = slots.first?.start { out.append("starts at " + HomeSky.clock(s)) }
        if load > 0 { out.append(HomeSky.dur(load) + " planned" + (free > 0 ? " of \(HomeSky.dur(free)) free" : "")) }
        return out.joined(separator: ", ")
    }
}

import Foundation

/// A day as the Calendar sees it: what takes its time (events, and work planned at a time), the open time between, the hours worth
/// showing, and the ribbon that draws the whole day in one line. The laptop's sums (nexus `desktop/src/screens/calDay.tsx` and
/// `Calendar.tsx`, Dec 23 2026), in minutes from midnight.
public enum OpenDay {
    /// The hours the day has.
    public struct Waking: Equatable, Sendable {
        public var from: Int
        public var to: Int
        /// In hours, as the setting has them.
        public init(from: Int = 8, to: Int = 22) {
            self.from = max(0, from) * 60
            self.to = min(24, max(to, from + 1)) * 60
        }
    }

    /// One thing that takes time on a day.
    public struct Seg: Equatable, Identifiable, Sendable {
        public var id: String
        public var start: Int
        public var end: Int
        /// Planned work (else an event).
        public var task: Bool
        public var done: Bool
        public init(id: String, start: Int, end: Int, task: Bool = false, done: Bool = false) {
            self.id = id; self.start = start; self.end = end; self.task = task; self.done = done
        }
    }

    /// An open stretch.
    public struct Open: Equatable, Sendable {
        public var start: Int
        public var end: Int
        public var minutes: Int { end - start }
        public init(_ start: Int, _ end: Int) { self.start = start; self.end = end }
    }

    /// As the day runs, the longer first at the same start.
    public static func sorted(_ segs: [Seg]) -> [Seg] {
        segs.enumerated().sorted { a, b in
            if a.element.start != b.element.start { return a.element.start < b.element.start }
            return a.element.end != b.element.end ? a.element.end > b.element.end : a.offset < b.offset
        }.map(\.element)
    }

    /// The open stretches of at least `least` minutes inside the day's hours; `after`: only what is still ahead today, from the next
    /// quarter hour. Work already done takes no time.
    public static func open(_ segs: [Seg], _ w: Waking = Waking(), least: Int = 30, after: Int = 0) -> [Open] {
        var out: [Open] = []
        var at = max(w.from, (after + 14) / 15 * 15)
        for s in sorted(segs) where !s.done {
            let stop = min(s.start, w.to)
            if stop - at >= least { out.append(Open(at, stop)) }
            at = max(at, s.end)
        }
        if w.to - at >= least { out.append(Open(at, w.to)) }
        return out
    }

    /// The hours a grid shows, from `from` to `to`; `foldFrom` and `foldTo` are where they are folded when nobody opened them.
    public struct Hours: Equatable, Sendable {
        public var from: Int
        public var to: Int
        public var foldFrom: Int
        public var foldTo: Int
        public init(from: Int, to: Int, foldFrom: Int, foldTo: Int) { self.from = from; self.to = to; self.foldFrom = foldFrom; self.foldTo = foldTo }
    }

    /// The hours outside the day fold away at each end, until they are opened (`early`, `late`) or something shown is in them: whole
    /// hours round it. `now`: the time now when today is among the days.
    public static func hours(_ segs: [Seg], _ w: Waking = Waking(), now: Int? = nil, early: Bool = false, late: Bool = false) -> Hours {
        var lo = w.from, hi = w.to
        func use(_ a: Int, _ b: Int) {
            lo = min(lo, max(0, a / 60 * 60))
            hi = max(hi, min(24 * 60, (b + 59) / 60 * 60))
        }
        for s in segs { use(s.start, s.end) }
        if let now, now < 24 * 60 { use(now, now + 1) }
        return Hours(from: early ? 0 : lo, to: late ? 24 * 60 : hi, foldFrom: lo, foldTo: hi)
    }

    /// Where the ribbon's bits stand, 0 to 1 across it. It is the day's hours, wider when something runs outside them.
    public struct Ribbon: Equatable, Sendable {
        public struct Bit: Equatable, Sendable {
            public var id: String
            public var at: Double
            public var width: Double
            public var task: Bool
            public var done: Bool
        }
        public var bits: [Bit]
        /// The time gone today.
        public var gone: Double
        /// The time now, while it is on the ribbon.
        public var now: Double?
    }

    public static func ribbon(_ segs: [Seg], _ w: Waking = Waking(), now: Int? = nil) -> Ribbon {
        let from = min(w.from, segs.map(\.start).min() ?? w.from), to = max(w.to, segs.map(\.end).max() ?? w.to)
        let whole = Double(to - from)
        func at(_ m: Int) -> Double { Double(m - from) / whole }
        let bits = sorted(segs).map { Ribbon.Bit(id: $0.id, at: at($0.start), width: Double($0.end - $0.start) / whole, task: $0.task, done: $0.done) }
        guard let now else { return Ribbon(bits: bits, gone: 0, now: nil) }
        return Ribbon(bits: bits, gone: now > from ? at(min(now, to)) : 0, now: now >= from && now <= to ? at(now) : nil)
    }

    /// An all-day event and the days it covers.
    public struct Span: Equatable, Sendable {
        public var id: String
        public var from: String
        public var to: String
        public init(id: String, from: String, to: String) { self.id = id; self.from = from; self.to = to }
    }

    /// The all-day band: an event keeps one line across its days, and a day's own rows (its deadlines) fill the lines left. Nil is an
    /// empty line, kept so the next stands level with its other days.
    public static func band(_ days: [String], events: [Span], rows: (String) -> [String]) -> [String: [String?]] {
        var seen = Set<String>()
        let spans = events.filter { e in days.contains { e.from <= $0 && e.to >= $0 } && seen.insert(e.id).inserted }
            .enumerated().sorted { a, b in
                if a.element.from != b.element.from { return a.element.from < b.element.from }
                return a.element.to != b.element.to ? a.element.to > b.element.to : a.offset < b.offset
            }.map(\.element)
        var lines: [(span: Span, line: Int)] = []
        for e in spans {
            var n = 0
            while lines.contains(where: { $0.line == n && $0.span.from <= e.to && $0.span.to >= e.from }) { n += 1 }
            lines.append((e, n))
        }
        var out: [String: [String?]] = [:]
        for d in days {
            var row: [String?] = []
            for (e, n) in lines where e.from <= d && e.to >= d {
                while row.count <= n { row.append(nil) }
                row[n] = e.id
            }
            for id in rows(d) {
                if let n = row.firstIndex(where: { $0 == nil }) { row[n] = id } else { row.append(id) }
            }
            out[d] = row
        }
        return out
    }

    /// How many of a day's lines the band shows (three at most: a day with more shows two and "n more"), and how many wait.
    public static func shown(_ lines: [String?], most: Int = 3) -> (lines: Int, more: Int) {
        guard lines.count > most else { return (lines.count, 0) }
        return (most - 1, lines.dropFirst(most - 1).filter { $0 != nil }.count)
    }

    /// The same where a day has others beside it: two lines, and how many wait ("+1" at the end of the second).
    public static func firstLines(_ lines: [String?], most: Int = 2) -> (lines: Int, more: Int) {
        (min(most, lines.count), lines.dropFirst(most).filter { $0 != nil }.count)
    }

    /// Minutes a task takes, 30 with no estimate.
    public static func minutes(_ t: NexusTask) -> Int { let m = TodayPlan.minutes(t); return m > 0 ? m : 30 }

    /// One task that fits an open stretch; `planned`: already that day's, with no time yet.
    public struct Fit: Equatable, Identifiable {
        public var task: NexusTask
        public var planned: Bool
        public var id: String { task.id }
        public init(task: NexusTask, planned: Bool) { self.task = task; self.planned = planned }
    }

    /// What may go in an open stretch: the day's own untimed work first, then work on no day yet that isn't due before it, five at
    /// most with room kept for two on no day. Key tasks first, then the longest that fits.
    public static func fits(_ minutes: Int, on day: String, rows: [NexusTask], bank: [NexusTask]) -> [Fit] {
        func fit(_ list: [NexusTask]) -> [NexusTask] {
            list.filter { !$0.done && $0.time(on: day) == nil && Self.minutes($0) <= minutes }
                .enumerated().sorted { a, b in
                    if a.element.key != b.element.key { return a.element.key }
                    let x = Self.minutes(a.element), y = Self.minutes(b.element)
                    return x != y ? x > y : a.offset < b.offset
                }
                .prefix(5).map(\.element)
        }
        let own = Set(rows.map(\.id))
        let p = fit(rows), b = fit(bank.filter { t in !own.contains(t.id) && (t.due.map { $0 >= day } ?? true) })
        let nb = min(b.count, max(2, 5 - p.count))
        return p.prefix(5 - nb).map { Fit(task: $0, planned: true) } + b.prefix(nb).map { Fit(task: $0, planned: false) }
    }
}

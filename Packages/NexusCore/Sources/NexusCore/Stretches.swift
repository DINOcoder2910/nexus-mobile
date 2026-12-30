import Foundation

/// What he is working on over a span of days ("Math IA, 28 Dec to 5 Jan"; "Working on" in the app), as the laptop has it (nexus
/// `desktop/src/screens/Stretches.tsx`, the backend's `stretches.rs`, Dec 22 2026): one bar across the days in the Planner and the
/// Calendar, a line on Today while it is on. This is the part without a screen: a row as the backend answers it, each bar's line
/// among the days shown, where a drag leaves the days, and the words. He plans the days; nothing here picks any.
public struct StretchSpan: Equatable, Sendable {
    public var from: String
    public var to: String
    public init(from: String, to: String) { self.from = from; self.to = to }

    public func holds(_ day: String) -> Bool { day >= from && day <= to }
    /// how many days, both ends counted
    public var days: Int { Days.between(from, to) + 1 }
}

public struct Stretch: Identifiable, Equatable, Sendable {
    /// Its class or project.
    public struct Place: Equatable, Sendable {
        public var id: String
        public var name: String
        public init(id: String, name: String) { self.id = id; self.name = name }
    }
    /// The soonest due of its place's open tasks.
    public struct Next: Equatable, Sendable {
        public var title: String
        public var due: String
        public init(title: String, due: String) { self.title = title; self.due = due }
    }
    public enum State: String, Sendable { case ahead, now, over }

    public var id: String
    public var title: String
    public var place: Place?
    public var from: String
    public var to: String
    public var done: Bool
    public var next: Next?

    public init(id: String, title: String, place: Place? = nil, from: String, to: String, done: Bool = false, next: Next? = nil) {
        self.id = id; self.title = title; self.place = place; self.from = from; self.to = to; self.done = done; self.next = next
    }

    /// One row of the backend's `stretches`; nil when it has no id or no days.
    public init?(_ v: JSONValue) {
        guard let id = v["id"]?.string, let from = v["from"]?.string, let to = v["to"]?.string else { return nil }
        guard Days.isIso(from), Days.isIso(to) else { return nil }
        self.init(id: id, title: v["title"]?.string ?? "", place: Stretches.place(v["ws"]), from: from, to: to,
                  done: v["done"]?.string != nil, next: Stretches.next(v["next"]))
    }

    public var span: StretchSpan { StretchSpan(from: from, to: to) }

    public func state(today: String) -> State {
        if today < from { return .ahead }
        return today > to ? .over : .now
    }

    /// "Math IA, 21 Dec to 25 Dec": what a bar is called out loud.
    public var spoken: String { "\(title), \(Stretches.words(span))" }
}

/// What the words of a new one say (`stretchRead`): its name, its place, its days when they hold any, and what is due there.
public struct StretchRead: Equatable, Sendable {
    public var title: String
    public var place: Stretch.Place?
    public var span: StretchSpan?
    public var next: Stretch.Next?

    public init(_ v: JSONValue) {
        title = v["title"]?.string ?? ""
        place = Stretches.place(v["ws"])
        next = Stretches.next(v["next"])
        if let from = v["from"]?.string, let to = v["to"]?.string { span = StretchSpan(from: from, to: to) } else { span = nil }
    }
}

/// A typed line that plans days ("work on math ia next week"), as `captureAim` reads it; nil for any other line.
public struct StretchLine: Equatable, Sendable {
    public var title: String
    public var span: StretchSpan
    public static let target = "Working on"

    public init?(aim v: JSONValue?) {
        guard let v, v["target"]?.string == Self.target else { return nil }
        guard let from = v["from"]?.string, let to = v["to"]?.string else { return nil }
        title = v["rest"]?.string ?? ""
        span = StretchSpan(from: from, to: to)
    }

    /// "Working on: Math IA, 28 Dec to 3 Jan"
    public var words: String { "Working on: \(title), \(Stretches.words(span))" }
}

public enum Stretches {
    public static let file = "planner/stretches.yaml"

    /// The rows of the backend's `stretches` answer.
    public static func rows(_ v: JSONValue) -> [Stretch] { (v["rows"]?.array ?? []).compactMap { Stretch($0) } }

    static func place(_ v: JSONValue?) -> Stretch.Place? {
        guard let id = v?["id"]?.string else { return nil }
        return Stretch.Place(id: id, name: v?["name"]?.string ?? id)
    }

    static func next(_ v: JSONValue?) -> Stretch.Next? {
        guard let title = v?["title"]?.string, let due = v?["due"]?.string else { return nil }
        return Stretch.Next(title: title, due: due)
    }

    // MARK: lanes

    public struct Laned: Identifiable, Equatable, Sendable {
        public var row: Stretch
        public var lane: Int
        public var id: String { row.id }
    }

    /// Each bar's line among the days shown, the earliest and longest first, so a bar keeps its line across them.
    public static func lanes(_ rows: [Stretch], from: String, to: String) -> [Laned] {
        let on: [Stretch] = rows.filter { $0.from <= to && $0.to >= from }.sorted(by: before)
        var ends: [String] = []
        var out: [Laned] = []
        for row in on {
            let free: Int? = ends.firstIndex { $0 < row.from }
            let lane: Int = free ?? ends.count
            if lane < ends.count { ends[lane] = row.to } else { ends.append(row.to) }
            out.append(Laned(row: row, lane: lane))
        }
        return out
    }

    private static func before(_ a: Stretch, _ b: Stretch) -> Bool {
        if a.from != b.from { return a.from < b.from }
        if a.to != b.to { return a.to > b.to }
        return a.id < b.id
    }

    /// How many lines the bars take.
    public static func depth(_ bars: [Laned]) -> Int { (bars.map(\.lane).max() ?? -1) + 1 }

    /// How many lines of bars stand in this much room, and how many bars are left for a "+3".
    public static func fitting(_ bars: [Laned], room: Double, bar: Double, gap: Double) -> (lanes: Int, more: Int) {
        let lanes = min(depth(bars), max(0, Int((room + gap) / (bar + gap))))
        return (lanes, bars.filter { $0.lane >= lanes }.count)
    }

    /// The heights of a month's weeks: even, but a week that needs more takes it from the ones that have it to spare (none under `least`).
    public static func weekHeights(needs: [Double], total: Double, least: Double) -> [Double] {
        guard !needs.isEmpty, total > 0 else { return needs.map { _ in 0 } }
        let even = total / Double(needs.count)
        var want: Double = 0, spare: Double = 0
        for need in needs {
            want += max(0, need - even)
            spare += max(0, even - max(least, need))
        }
        guard want > 0, spare > 0 else { return needs.map { _ in even } }
        let moved: Double = min(want, spare)
        var out: [Double] = []
        for need in needs {
            let more: Double = max(0, need - even) * moved / want
            let less: Double = max(0, even - max(least, need)) * moved / spare
            out.append(even + more - less)
        }
        return out
    }

    /// The columns a bar covers among the days shown (0 is the first day), cut at both ends.
    public static func columns(_ row: Stretch, from: String, count: Int) -> ClosedRange<Int> {
        let last = max(0, count - 1)
        let a: Int = min(last, max(0, Days.between(from, row.from)))
        let b: Int = min(last, max(0, Days.between(from, row.to)))
        return a...max(a, b)
    }

    // MARK: dragging

    public enum Drag: Sendable { case new, move, from, to }

    /// Where a drag that began on the day `at` and is over the day `over` leaves the days.
    public static func dragged(_ drag: Drag, _ span: StretchSpan?, at: String, over: String) -> StretchSpan {
        guard drag != .new, let span else { return StretchSpan(from: min(at, over), to: max(at, over)) }
        switch drag {
        case .from: return StretchSpan(from: min(over, span.to), to: span.to)
        case .to: return StretchSpan(from: span.from, to: max(over, span.from))
        default:
            let by: Int = Days.between(at, over)
            return StretchSpan(from: Days.add(span.from, by), to: Days.add(span.to, by))
        }
    }

    // MARK: days he can pick

    /// The Sunday that ends a day's week.
    static func sunday(_ day: String) -> String { Days.add(Days.weekStart(day), 6) }

    /// A new one from a day pressed: from it to the end of its week (the week after, from a Sunday).
    public static func fresh(from day: String) -> StretchSpan {
        let end = sunday(day)
        return StretchSpan(from: day, to: end == day ? Days.add(day, 6) : end)
    }

    public struct Quick: Identifiable, Equatable, Sendable {
        public var name: String
        public var span: StretchSpan
        public var id: String { name }
    }

    /// This week, Next week and Next two weeks.
    public static func quick(today: String) -> [Quick] {
        let end = sunday(today)
        let next = Days.add(end, 1)
        return [
            Quick(name: "This week", span: StretchSpan(from: today, to: end)),
            Quick(name: "Next week", span: StretchSpan(from: next, to: Days.add(next, 6))),
            Quick(name: "Next two weeks", span: StretchSpan(from: next, to: Days.add(next, 13))),
        ]
    }

    /// The days after From is changed: To stays, or moves with it when From would pass it (the same number of days).
    public static func startingOn(_ day: String, _ span: StretchSpan) -> StretchSpan {
        let to: String = day > span.to ? Days.add(day, span.days - 1) : span.to
        return StretchSpan(from: day, to: to)
    }

    // MARK: words

    /// "28 Dec"
    public static func day(_ iso: String) -> String {
        let words: [Substring] = Days.label(iso).split(separator: " ")
        return words.count == 3 ? words.dropFirst().joined(separator: " ") : iso
    }

    /// "28 Dec to 5 Jan"
    public static func words(_ s: StretchSpan) -> String { "\(day(s.from)) to \(day(s.to))" }

    public static func count(_ s: StretchSpan) -> String { s.days == 1 ? "1 day" : "\(s.days) days" }

    /// How it stands: "day 2 of 5, until Fri 25 Dec", "day 5 of 5, the last one", "ended Fri 25 Dec", its days while it is ahead, "done".
    public static func standing(_ r: Stretch, today: String) -> String {
        if r.done { return "done" }
        switch r.state(today: today) {
        case .ahead: return words(r.span)
        case .over: return "ended \(Days.label(r.to))"
        case .now:
            let n: Int = Days.between(r.from, today) + 1
            let end: String = r.to == today ? "the last one" : "until \(Days.label(r.to))"
            return "day \(n) of \(r.span.days), \(end)"
        }
    }

    /// "Lab report is due Wed 23 Dec, before this ends"; `soon`: it is due before the last day.
    public static func due(_ n: Stretch.Next, ending to: String) -> (words: String, soon: Bool) {
        let soon = n.due < to
        return ("\(n.title) is due \(Days.label(n.due))\(soon ? ", before this ends" : "")", soon)
    }

    /// The ones Today shows: on today, or ended in the last three days and not marked done.
    public static func onToday(_ rows: [Stretch], today: String) -> [Stretch] {
        let since = Days.add(today, -3)
        return rows.filter { !$0.done && $0.from <= today && $0.to >= since }
    }
}

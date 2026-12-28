import Foundation

/// Home's sky, the laptop's rules (nexus `desktop/src/screens/HomeSky.tsx`): the hour's own sky, the hours the ground runs over, what
/// stands on it (events and the tasks that have a time), the tasks with none (Any time today, in his order, never given a time he
/// didn't set) and the one line of what is on, next or first. The view is Sources/Screens/HomeSky.swift.
public enum HomeSky {
    /// What the sky looks like at an hour; night, dawn and dusk are dark, so what stands on them takes the dark theme's colours.
    public enum Hour: String, CaseIterable, Sendable {
        case night, dawn, morning, noon, late, dusk
        public var dark: Bool { self == .night || self == .dawn || self == .dusk }
    }

    public static func hour(_ m: Int) -> Hour {
        if m < 330 || m >= 1200 { return .night }
        if m < 450 { return .dawn }
        if m < 660 { return .morning }
        if m < 930 { return .noon }
        return m < 1080 ? .late : .dusk
    }

    public static func greeting(_ m: Int) -> String {
        m < 300 ? "Still up" : m < 720 ? "Good morning" : m < 1080 ? "Good afternoon" : "Good evening"
    }

    // MARK: the ground

    /// An event of the day, in minutes from midnight (the app reads them from the calendars and the timetable).
    public struct Event: Equatable, Sendable {
        public var id: String
        public var title: String
        public var start: Int
        public var end: Int
        public init(id: String, title: String, start: Int, end: Int) { self.id = id; self.title = title; self.start = start; self.end = end }
    }

    /// One thing on the ground, at its time.
    public struct Item: Equatable, Identifiable, Sendable {
        public var id: String
        /// the task it is (nil: an event)
        public var task: String?
        public var title: String
        public var from: Int
        public var to: Int
        public var done: Bool
        /// 0, or 1 when it starts while the one before still stands: two rows at most
        public var row: Int = 0
        public init(id: String, task: String?, title: String, from: Int, to: Int, done: Bool, row: Int = 0) {
            self.id = id; self.task = task; self.title = title; self.from = from; self.to = to; self.done = done; self.row = row
        }
        public func past(_ now: Int) -> Bool { done || to <= now }
        public func on(_ now: Int) -> Bool { !done && from <= now && to > now }
    }

    /// The day's timed events and tasks, in order, each on its row. A task stands as long as it takes (30 minutes without a length).
    public static func items(events: [Event], list: [NexusTask], done: [NexusTask], day: String) -> [Item] {
        var out: [Item] = events.map { Item(id: "event-" + $0.id, task: nil, title: $0.title, from: $0.start, to: max($0.start + 15, $0.end), done: false) }
        func add(_ ts: [NexusTask], done: Bool) {
            for t in ts {
                guard let s = TodayPlan.clock(t.time(on: day)) else { continue }
                let est = TodayPlan.minutes(t)
                out.append(Item(id: "task-" + t.id, task: t.id, title: t.text, from: s, to: s + max(15, est > 0 ? est : 30), done: done))
            }
        }
        add(list, done: false)
        add(done, done: true)
        out.sort { ($0.from, -$0.to, $0.id) < ($1.from, -$1.to, $1.id) }
        var ends = [-1, -1]
        for i in out.indices {
            let r = out[i].from >= ends[0] ? 0 : 1
            out[i].row = r
            ends[r] = out[i].to
        }
        return out
    }

    /// The hours the ground runs over: the day's own (7 am to 11 pm), widened to hold what is planned.
    public static func span(_ items: [Item], from: Int = 7 * 60, to: Int = 23 * 60) -> ClosedRange<Int> {
        let a = min(from, items.map { $0.from / 60 * 60 }.min() ?? from)
        let b = max(to, items.map { ($0.to + 59) / 60 * 60 }.max() ?? to)
        return a...min(24 * 60, max(a + 120, b))
    }

    /// Where a minute stands on the line, 0 to 1.
    public static func place(_ m: Int, in span: ClosedRange<Int>) -> Double {
        let f = Double(m - span.lowerBound) / Double(max(1, span.upperBound - span.lowerBound))
        return min(1, max(0, f))
    }

    /// The hours written on the line: every 3 (2 on a short day), every 4 on the iPhone; none at the very ends.
    public static func marks(_ span: ClosedRange<Int>, narrow: Bool = false) -> [Int] {
        let length = span.upperBound - span.lowerBound
        let step = narrow ? 240 : length > 720 ? 180 : 120
        let edge = narrow ? 0.05 : 0.02
        let first = (span.lowerBound + step - 1) / step * step
        return stride(from: first, through: span.upperBound, by: step).filter { m in
            let f = place(m, in: span)
            return f > edge && f < 1 - edge
        }
    }

    /// The room an item has before the next one on its row (or the end of the day), in minutes.
    public static func room(_ i: Int, _ items: [Item], in span: ClosedRange<Int>) -> Int {
        let it = items[i]
        let next = items[(i + 1)...].first { $0.row == it.row }
        return max(0, (next?.from ?? span.upperBound) - it.from)
    }

    /// What an item can say in the room it has: its name whole or at least a good part of it, and its time where that fits too.
    /// With less, only its bar shows (a tap opens it).
    public enum Words: Equatable, Sendable { case none, name, nameAndTime }
    public static func words(room: Double, name: Double, time: Double, least: Double = 64) -> Words {
        let need = min(name, least)
        if room < need { return .none }
        return room >= need + 7 + time ? .nameAndTime : .name
    }

    /// A name cut to the room it has at the end of a word: "Chemistry" for "Chemistry HL", not "Chemistr…". A cut that would leave
    /// more than half the room empty isn't worth it: then the whole name is given and the line ends it with its dots.
    public static func short(_ name: String, room: Double, wide: (String) -> Double) -> String {
        if wide(name) <= room { return name }
        let joins: Set<String> = ["a", "an", "the", "of", "on", "in", "to", "for", "and", "with", "at", "&", "-", "–", "·"]
        var parts = name.split(separator: " ")
        while parts.count > 1 {
            parts.removeLast()
            while parts.count > 1, let last = parts.last, joins.contains(last.lowercased()) { parts.removeLast() }
            let cut = parts.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ",:;"))
            let w = wide(cut)
            if w <= room { return w >= room / 2 ? cut : name }
        }
        return name
    }

    /// The quarter hour under a point on the line (`x` of `width`), kept in the day.
    public static func minute(x: Double, width: Double, in span: ClosedRange<Int>) -> Int {
        guard width > 0 else { return span.lowerBound }
        let m = Double(span.lowerBound) + x / width * Double(span.upperBound - span.lowerBound)
        let q = Int((m / 15).rounded()) * 15
        // the last quarter hour that is still today: a time is never 24:00
        return max(span.lowerBound, min(span.upperBound - 15, q))
    }

    // MARK: any time today

    /// The day's tasks with no time, in his order.
    public static func anyTime(_ list: [NexusTask], day: String) -> [NexusTask] {
        list.filter { $0.time(on: day) == nil && !$0.done }
    }

    /// "7 to do, about 5h 30m. 9h 15m free"
    public static func anyWords(count: Int, minutes: Int, free: Int) -> String {
        var s = "\(count) to do"
        if minutes > 0 { s += ", about " + about(minutes) }
        if free > 0 { s += ". " + about(free) + " free" }
        return s
    }

    /// Said on the ground when nothing stands on it.
    public static func nothing(free: Int) -> String {
        free > 0 ? "Nothing has a set time today. Take them in any order." : "Nothing has a time today: the day is open."
    }

    // MARK: words

    /// The line under the sentence, its name apart so it can be bold: "Redox problem set 6" + " is next, in 15 minutes."
    public struct Line: Equatable, Sendable {
        public var before: String
        public var name: String
        public var after: String
        public init(_ before: String, _ name: String, _ after: String) { self.before = before; self.name = name; self.after = after }
    }

    /// The laptop's `nextWords`: what is on, else what is next, else the first on his list.
    public static func line(_ items: [Item], first: String?, now: Int) -> Line? {
        if let on = items.first(where: { $0.on(now) }) { return Line("", on.title, " is on now, until " + clock(on.to) + ".") }
        if let next = items.first(where: { !$0.done && $0.from > now }) {
            let m = next.from - now
            let wait: String = m < 60 ? "\(m) minute\(m == 1 ? "" : "s")" : dur(m)
            return Line("", next.title, " is next, in " + wait + ".")
        }
        return first.map { Line("", $0, " is first on your list.") }
    }

    /// The evening's second line: how tomorrow starts. `first`: its first event with a time.
    public static func tomorrow(first: Event?, due: String?) -> Line {
        if let e = first { return Line("Tomorrow starts at \(clock(e.start)) with ", e.title, ".") }
        if let due { return Line("", due, " is due tomorrow.") }
        return Line("Nothing on the calendar tomorrow.", "", "")
    }

    /// A piece of the sentence, bold or not.
    public struct Bit: Equatable, Sendable {
        public var text: String
        public var bold: Bool
        public init(_ text: String, bold: Bool = false) { self.text = text; self.bold = bold }
    }

    /// "8 things planned, about 7h, and one is due today." The key dates stand under Coming up.
    public static func sentence(planned: Int, minutes: Int, due: Int) -> [Bit] {
        let last: String = due > 0 ? ", and " + (due == 1 ? "one is" : "\(due) are") + " due today." : "."
        guard planned > 0 else { return [Bit("Nothing planned today" + last)] }
        return [Bit("\(planned) \(planned == 1 ? "thing" : "things") planned", bold: true), Bit((minutes > 0 ? ", about " + about(minutes) : "") + last)]
    }

    /// The same in the evening: "2 of 5 done. Call Grandma and 2 more are left, about 1h." `left`: their names, in his order.
    public static func evening(left: [String], minutes: Int, done: Int) -> [Bit] {
        let all: Int = left.count + done
        guard all > 0 else { return [Bit("Nothing was planned today.")] }
        guard let first = left.first else { return [Bit(all == 1 ? "The one thing planned is done." : "All \(all) done.", bold: true)] }
        let more: String = left.count > 1 ? " and \(left.count - 1) more are" : " is"
        return [Bit("\(done) of \(all) done.", bold: true), Bit(" " + first + more + " left" + (minutes > 0 ? ", about " + about(minutes) : "") + ".")]
    }

    /// 90 as "1h 30m", 45 as "45m".
    static func dur(_ m: Int) -> String {
        if m < 60 { return "\(m)m" }
        return m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m"
    }

    /// To the quarter hour (5 minutes of work says 5m, never 0m).
    static func about(_ m: Int) -> String {
        let q = (m + 7) / 15 * 15
        return dur(q > 0 ? q : m)
    }

    /// 1050 as "5:30pm", 1440 as "12am".
    public static func clock(_ m: Int) -> String {
        let h24 = (m / 60) % 24, rest = m % 60, h = h24 % 12
        let minutes = rest > 0 ? ":" + String(format: "%02d", rest) : ""
        return "\(h == 0 ? 12 : h)" + minutes + (h24 < 12 ? "am" : "pm")
    }
}

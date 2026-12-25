import Foundation

/// The week's shape: every day's load bar drawn on one scale, so the days compare at a glance (the laptop's `planHead.tsx`
/// `loadScale` and `DayLoad`, Dec 23 2026). A bar's track is the time that day has free, its fill what is planned, and what doesn't
/// fit runs on past the track's end in amber.
public enum DayShape {
    /// The longest day of these, planned or free, in minutes (an hour at least): what every bar is drawn against.
    public static func scale(_ days: [(load: Int, free: Int)]) -> Int {
        days.reduce(60) { max($0, $1.load, $1.free) }
    }

    /// One bar, in parts of the room it has (0 to 1).
    public struct Bar: Equatable {
        /// How far the track goes.
        public var track: Double
        /// How much of the track is filled.
        public var fill: Double
        /// What doesn't fit, after the track.
        public var extra: Double
        public init(track: Double, fill: Double, extra: Double) { self.track = track; self.fill = fill; self.extra = extra }
    }

    /// `over`: more is planned than fits (never a day gone by, whose track is then as long as what was planned).
    public static func bar(load: Int, free: Int, over: Bool, scale: Int) -> Bar {
        func part(_ minutes: Int) -> Double { min(1, Double(minutes) / Double(max(1, scale))) }
        let longest = max(free, load)
        let fill: Double = load <= 0 ? 0 : over || free <= 0 ? 1 : Double(load) / Double(longest)
        return Bar(track: part(over ? free : longest), fill: fill, extra: over ? part(load - free) : 0)
    }
}

/// What is fixed on a day, in one band: due first (★ ones before the rest), then the events in time order, kept to about five lines
/// so the work starts high on the screen (the laptop's `DayBands`).
public enum DayBand {
    /// The laptop's measures: a line, the space between two items, the band's whole height, and what "2 more" takes of it.
    static let line = 15, space = 3, room = 82, more = 17

    /// How many of a day's items show, by how many lines each takes; fewer than all of them leaves the rest behind "n more".
    public static func fit(lines: [Int]) -> Int {
        var y = 0
        let ends = lines.enumerated().map { i, n -> Int in y += (i > 0 ? space : 0) + n * line; return y }
        guard let last = ends.last, last > room else { return lines.count }
        return max(1, ends.filter { $0 <= room - more }.count)
    }

    /// The key ones first; both halves keep their order.
    public static func keyFirst<T>(_ rows: [T], key: (T) -> Bool) -> [T] { rows.filter(key) + rows.filter { !key($0) } }
}

/// A repeating task over some days: one line, its name where it starts and a tick a day, instead of a card in every column.
public struct RepeatLine: Equatable, Identifiable {
    public var id: String
    /// The days it falls on, by their place in the span.
    public var days: [Bool]
    public init(id: String, days: [Bool]) { self.id = id; self.days = days }

    public var first: Int { days.firstIndex(of: true) ?? 0 }
    public var last: Int { days.lastIndex(of: true) ?? 0 }
    /// The line runs on from this day to a later tick.
    public func runs(after i: Int) -> Bool { i >= first && i < last }

    /// `days`: the repeats' ids on each day. The lines come in the order they are first met, day by day.
    public static func lines(_ days: [[String]]) -> [RepeatLine] {
        var out: [RepeatLine] = [], at: [String: Int] = [:]
        for (i, ids) in days.enumerated() {
            for id in ids {
                if at[id] == nil { at[id] = out.count; out.append(RepeatLine(id: id, days: Array(repeating: false, count: days.count))) }
                out[at[id]!].days[i] = true
            }
        }
        return out
    }
}

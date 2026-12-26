import Foundation

/// The calendar's time grid, the pure part: where a timed thing falls on a day, and how things that overlap share the width
/// (side by side, as the laptop's Calendar draws them). Minutes count from midnight; a day on the grid runs midnight to midnight.
public enum DayLayout {
    /// Something with a start and an end on one day, in minutes from midnight.
    public struct Span: Equatable {
        public var id: String
        public var start: Int
        public var end: Int
        public init(id: String, start: Int, end: Int) { self.id = id; self.start = start; self.end = end }
    }

    /// A span with its place: column `column` of `columns` side by side.
    public struct Placed: Equatable, Identifiable {
        public var id: String
        public var start: Int
        public var end: Int
        public var column: Int
        public var columns: Int
        public init(id: String, start: Int, end: Int, column: Int, columns: Int) {
            self.id = id; self.start = start; self.end = end; self.column = column; self.columns = columns
        }
    }

    /// Side-by-side columns for overlapping spans. A cluster of spans that overlap (directly or through each other) shares one
    /// width; each span takes the first column that is free at its start. Short spans count as `minLength` long, so a 5-minute
    /// event doesn't hide under the next one. Earlier first, longer first at the same start.
    public static func place(_ spans: [Span], minLength: Int = 20) -> [Placed] {
        let sorted = spans.sorted { a, b in
            a.start != b.start ? a.start < b.start : (a.end - a.start) != (b.end - b.start) ? (a.end - a.start) > (b.end - b.start) : a.id < b.id
        }
        var out: [Placed] = []
        var cluster: [Int] = []          // indexes into out
        var columnEnds: [Int] = []       // where each column of the cluster is free again
        var clusterEnd = Int.min

        func close() {
            for i in cluster { out[i].columns = columnEnds.count }
            cluster = []; columnEnds = []
        }

        for s in sorted {
            let end = max(s.end, s.start + minLength)
            if s.start >= clusterEnd { close(); clusterEnd = Int.min }
            let col = columnEnds.firstIndex { $0 <= s.start } ?? columnEnds.count
            if col == columnEnds.count { columnEnds.append(end) } else { columnEnds[col] = end }
            out.append(Placed(id: s.id, start: s.start, end: s.end, column: col, columns: 1))
            cluster.append(out.count - 1)
            clusterEnd = max(clusterEnd, end)
        }
        close()
        return out
    }

    /// A span's place on the Calendar's grid, where a later block may lie over an earlier one: column `column` of `columns`, `span`
    /// of them wide, `depth` steps in from the day's edge (0: on the day itself).
    public struct Stacked: Equatable, Identifiable {
        public var id: String
        public var start: Int
        public var end: Int
        public var column: Int
        public var columns: Int
        public var span: Int
        public var depth: Int
        /// Minutes from its start until something lies over it (its whole length when nothing does): the room its words have.
        public var bare: Int
        /// Leaves `moreWidth` free at the right, for the "+2" beside it.
        public var beside = false
        /// What is drawn over what: the higher one on top.
        public var level: Int { depth * 10 + column }
    }

    /// How long after its start a block's words need their room (minutes): what begins later may lie over the rest of it.
    public static let headMinutes = 50

    /// The Calendar's blocks as the laptop lays them (nexus `desktop/src/screens/Calendar.tsx` `lay`, Dec 22 2026): side by side where
    /// they start close together, and one that starts `headMinutes` or more after the blocks still running lies over them, one step
    /// in, at nearly the day's whole width. In start order, longer first at the same start.
    public static func stack(_ spans: [Span], minLength: Int = 20) -> [Stacked] { lay(spans, minLength: minLength).placed }

    /// What found no room to be read beside the others at a time: one "+2" at the day's right, over its own minutes.
    public struct More: Equatable, Identifiable, Sendable {
        public var start: Int
        public var end: Int
        public var ids: [String]
        public var id: String { ids.first ?? "" }
        public init(start: Int, end: Int, ids: [String]) { self.start = start; self.end = end; self.ids = ids }
    }

    public struct Laid: Equatable {
        public var placed: [Stacked]
        public var more: [More]
    }

    /// The room a "+2" takes at the right.
    public static let moreWidth = 22.0

    /// The narrowest a block may be drawn, in a day this wide, and still say what it is.
    public static func least(_ width: Double) -> Double { width > 220 ? 84 : 56 }

    /// `stack` in a day `width` points wide, each step in `step` points: where three or more side by side would be too narrow to
    /// read, the first keep a width that reads and the rest wait behind a "+n" (`More`). No width: everything is placed.
    public static func lay(_ spans: [Span], minLength: Int = 20, width: Double? = nil, step: Double = 14) -> Laid {
        struct Row { var depth: Int; var members: [Int] }
        let sorted = spans.sorted { a, b in
            a.start != b.start ? a.start < b.start : a.end != b.end ? a.end > b.end : a.id < b.id
        }
        var out: [Stacked] = []
        var ends: [Int] = []
        var rows: [Row] = []
        for (n, s) in sorted.enumerated() {
            let end = max(s.end, s.start + minLength)
            out.append(Stacked(id: s.id, start: s.start, end: s.end, column: 0, columns: 1, span: 1, depth: 0, bare: end - s.start))
            ends.append(end)
            // the deepest row with a block still running: this one joins it where a column is free, or where it would cover the
            // words of a block there; else it starts a row of its own, one step deeper
            var top: Int?
            for (r, row) in rows.enumerated() where row.members.contains(where: { ends[$0] > s.start }) {
                if let t = top, rows[t].depth >= row.depth { continue }
                top = r
            }
            guard let t = top else { rows.append(Row(depth: 0, members: [n])); continue }
            let running = rows[t].members.filter { ends[$0] > s.start }
            let used = Set(running.map { out[$0].column })
            let wide = (rows[t].members.map { out[$0].column }.max() ?? 0) + 1
            var column = 0
            while used.contains(column) { column += 1 }
            if column < wide || running.contains(where: { s.start - out[$0].start < headMinutes }) {
                out[n].column = column
                out[n].depth = rows[t].depth
                rows[t].members.append(n)
            } else {
                out[n].depth = rows[t].depth + 1
                rows.append(Row(depth: out[n].depth, members: [n]))
            }
        }
        var more: [More] = []
        var away = Set<Int>()
        for row in rows {
            var columns = (row.members.map { out[$0].column }.max() ?? 0) + 1
            var kept = false
            if let width {
                let room = width - Double(row.depth) * step
                if columns > 2 && room / Double(columns) < least(width) {
                    columns = max(1, Int(((room - moreWidth) / least(width)).rounded(.down)))
                    kept = true
                    let ids = Set(row.members.map { out[$0].id })
                    for i in row.members where out[i].column >= columns {
                        away.insert(i)
                        if let last = more.indices.last, out[i].start < more[last].end, more[last].ids.contains(where: ids.contains) {
                            more[last].end = max(more[last].end, ends[i])
                            more[last].ids.append(out[i].id)
                        } else {
                            more.append(More(start: out[i].start, end: ends[i], ids: [out[i].id]))
                        }
                    }
                }
            }
            for i in row.members where !away.contains(i) {
                out[i].beside = kept
                // it runs on to the right until a block beside it needs the room for its own words
                var right = columns
                for j in row.members where out[j].column > out[i].column {
                    if out[j].start < min(ends[i], out[i].start + headMinutes) && ends[j] > out[i].start { right = min(right, out[j].column) }
                }
                out[i].columns = columns
                out[i].span = right - out[i].column
            }
        }
        for i in out.indices where !away.contains(i) {
            for j in out.indices where !away.contains(j) && out[j].level > out[i].level && out[j].start >= out[i].start && out[j].start < ends[i] {
                // (whether they share any of the width, in whole numbers: left < the other's right, both ways)
                let a = out[i], b = out[j]
                let apart = a.column * b.columns >= (b.column + b.span) * a.columns || b.column * a.columns >= (a.column + a.span) * b.columns
                if !apart { out[i].bare = min(out[i].bare, b.start - a.start) }
            }
        }
        return Laid(placed: out.indices.filter { !away.contains($0) }.map { out[$0] }, more: more)
    }

    /// The part of [start, end) that falls on `day` (`YYYY-MM-DD`, midnight to midnight), in minutes; nil when none does.
    /// An event past midnight is cut at the day's edges, so it shows on both days.
    public static func clip(start: Date, end: Date, day: String) -> (start: Int, end: Int)? {
        guard let d0 = Days.date(day), let d1 = Days.calendar.date(byAdding: .day, value: 1, to: d0) else { return nil }
        if end <= start {
            guard start >= d0, start < d1 else { return nil }
            let m = Int((start.timeIntervalSince(d0) / 60).rounded(.down))
            return (m, m)
        }
        let s = max(start, d0), e = min(end, d1)
        guard s < e else { return nil }
        let a = Int((s.timeIntervalSince(d0) / 60).rounded(.down))
        let b = Int((e.timeIntervalSince(d0) / 60).rounded(.up))
        return (a, min(b, 24 * 60))
    }

    /// The days (`YYYY-MM-DD`) an all-day or timed span touches; an end exactly at midnight doesn't touch the next day.
    public static func days(start: Date, end: Date) -> [String] {
        let first = Days.iso(start)
        let last = Days.iso(end > start ? end.addingTimeInterval(-1) : start)
        var out = [first]
        var d = first
        while d < last && out.count < 400 { d = Days.add(d, 1); out.append(d) }
        return out
    }

    /// The words the laptop's study blocks carry in their notes (nexus desktop/backend/src/calblocks.rs: "<subject> · planned in
    /// Nexus. Move or change it in Nexus: this event follows your plan."). Such an event is a planned task copied to the calendar.
    public static let studyBlockMarker = "this event follows your plan"

    /// Whether a calendar event is one of the laptop's study blocks (its notes say so): Today, the Planner, free time and the
    /// notices leave it out, since the task itself already shows there.
    public static func isStudyBlock(notes: String?) -> Bool {
        guard let n = notes, !n.isEmpty else { return false }
        return n.range(of: studyBlockMarker, options: .caseInsensitive) != nil
    }

    /// "09:30" -> 570; nil when it isn't a time.
    public static func minutes(_ hhmm: String?) -> Int? {
        guard let s = hhmm else { return nil }
        let parts = s.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]), (0...23).contains(h), (0...59).contains(m) else { return nil }
        return h * 60 + m
    }

    /// 570 -> "09:30", as the task files write times.
    public static func hhmm(_ minutes: Int) -> String {
        let m = max(0, min(23 * 60 + 59, minutes))
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    /// The first day of the month `iso` is in.
    public static func monthStart(_ iso: String) -> String {
        guard Days.isIso(iso) else { return iso }
        return String(iso.prefix(8)) + "01"
    }

    /// The first day of the month `n` months after the one `iso` is in.
    public static func addMonths(_ iso: String, _ n: Int) -> String {
        guard let d = Days.date(monthStart(iso)), let r = Days.calendar.date(byAdding: .month, value: n, to: d) else { return iso }
        return Days.iso(r)
    }

    /// The month grid: six weeks from the Monday on or before the 1st.
    public static func monthGrid(_ iso: String) -> [String] {
        let first = Days.weekStart(monthStart(iso))
        return (0..<42).map { Days.add(first, $0) }
    }
}

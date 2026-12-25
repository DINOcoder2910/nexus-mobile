import Foundation

/// What the Habits page draws, worked out apart from the drawing (the laptop's Habits.tsx, SleepStudy.tsx and habits.css, Dec 23
/// 2026): how today's rings fall into rows, twelve weeks with a day in the same place for every habit, and the nights on a clock.

// MARK: today's rings

/// The rings under Morning, Any time and Evening: parts stand side by side while they fit, else under one another, and a part
/// wider than the page wraps its own rings.
public enum HabitStage {
    /// a part of the day on a row: which one, the room it has, and how many rings stand in a line of it
    public struct Block: Equatable {
        public var part: Int
        public var width: Double
        public var columns: Int
        public init(part: Int, width: Double, columns: Int) { self.part = part; self.width = width; self.columns = columns }
    }

    /// The rows of parts holding `counts` rings each, on `width` points: `cell` is the least a ring's column may be, `gap` the space
    /// between two parts. A row's parts share its width by how many rings they hold.
    public static func rows(_ counts: [Int], width: Double, cell: Double, gap: Double) -> [[Block]] {
        guard width > 0, cell > 0 else { return [] }
        var lines: [[Int]] = []
        var used: Double = 0
        for (i, n) in counts.enumerated() where n > 0 {
            let wants: Double = min(width, Double(n) * cell)
            if let last = lines.indices.last, used + gap + wants <= width {
                lines[last].append(i)
                used += gap + wants
            } else {
                lines.append([i])
                used = wants
            }
        }
        return lines.map { line in
            let rings: Double = line.reduce(0) { $0 + Double(counts[$1]) }
            let room: Double = width - gap * Double(line.count - 1)
            return line.map { i in
                let w: Double = room * Double(counts[i]) / rings
                return Block(part: i, width: w, columns: columns(counts[i], width: w, cell: cell))
            }
        }
    }

    /// How many of `n` rings stand in a line `width` wide (at least one).
    public static func columns(_ n: Int, width: Double, cell: Double) -> Int {
        // a hair of slack: a third of a width times three may come out just under it
        max(1, min(n, Int((width + 0.01) / max(cell, 1))))
    }

    /// `n` things as lines of `columns`.
    public static func lines(_ n: Int, columns: Int) -> [Range<Int>] {
        let c = max(1, columns)
        return stride(from: 0, to: max(0, n), by: c).map { $0..<min(n, $0 + c) }
    }
}

// MARK: twelve weeks

/// One calendar for every habit: a column a day, weeks from Monday, so the same day is in the same place on every line.
public enum HabitWeeks {
    public static let count = 12

    public enum Mark: String, Equatable {
        case kept, missed, rest, nothing
        /// today, still open
        case open
        /// before the habit began, and days to come
        case before, ahead
    }

    public struct Cell: Equatable {
        public var date: String
        public var mark: Mark
        /// "Mon 14 Dec: 5 of 8 glasses"
        public var words: String
    }

    /// The Mondays of the last `n` weeks, oldest first; the last is this week's.
    public static func mondays(today: String, _ n: Int = count) -> [String] {
        let monday = Days.weekStart(today)
        return (0..<n).map { Days.add(monday, ($0 - n + 1) * 7) }
    }

    /// The month over each week ("" for none): a month's name stands over the first week that begins in it, and the first week says
    /// its own when the next name is far enough away.
    public static func months(_ weeks: [String]) -> [String] {
        var out: [String] = []
        for (i, w) in weeks.enumerated() {
            out.append(i > 0 && weeks[i - 1].prefix(7) != w.prefix(7) ? name(w) : "")
        }
        if let first = weeks.first, !out.dropFirst().prefix(2).contains(where: { !$0.isEmpty }) { out[0] = name(first) }
        return out
    }

    private static func name(_ iso: String) -> String {
        let m = Int(iso.dropFirst(5).prefix(2)) ?? 1
        return Days.months[max(0, min(11, m - 1))]
    }

    /// A habit's days under those weeks, seven to a week.
    public static func cells(_ h: HabitBoard.Habit, weeks: [String], today: String) -> [Cell] {
        var by: [String: HabitBoard.Day] = [:]
        for d in h.grid { by[d.date] = d }
        var out: [Cell] = []
        for w in weeks {
            for i in 0..<7 {
                let date = Days.add(w, i)
                out.append(cell(h, date, by[date], today: today))
            }
        }
        return out
    }

    private static func cell(_ h: HabitBoard.Habit, _ date: String, _ day: HabitBoard.Day?, today: String) -> Cell {
        let on = Days.label(date)
        if date > today { return Cell(date: date, mark: .ahead, words: "\(on): still to come") }
        guard let d = day, h.since.isEmpty || date >= h.since else { return Cell(date: date, mark: .before, words: "\(on): before it began") }
        let isToday = date == today
        let mark: Mark
        if d.done || (h.avoid && isToday && d.value <= 0) { mark = .kept
        } else if d.skipped { mark = .rest
        } else if !d.due || h.perWeek { mark = .nothing
        } else if isToday && !h.avoid { mark = .open
        } else { mark = .missed }
        var was = h
        was.value = d.value
        let value = HabitBoard.valueWords(was)
        let say: String = d.skipped ? "rest day" : !d.due ? "nothing due" : value.isEmpty ? (isToday ? "not yet" : "missed") : value
        return Cell(date: date, mark: mark, words: "\(on): \(say)")
    }

    /// What a line says aloud: "kept 40, missed 6, 1 rest day".
    public static func said(_ cells: [Cell]) -> String {
        func n(_ m: Mark) -> Int { cells.filter { $0.mark == m }.count }
        var out = ["kept \(n(.kept))", "missed \(n(.missed))"]
        let r = n(.rest)
        if r > 0 { out.append("\(r) rest day\(r == 1 ? "" : "s")") }
        return out.joined(separator: ", ")
    }

    /// How the page shows them: names and numbers beside the strip where there is room (`table`), else over it; and how many weeks
    /// stand side by side, so a day is never too thin to read (the rest is a swipe away).
    public struct Shape: Equatable {
        public var table: Bool
        public var perPage: Int
        public var pages: Int { HabitWeeks.count / perPage }
        public init(table: Bool, perPage: Int) { self.table = table; self.perPage = perPage }
    }
    public static func shape(width: Double, bigText: Bool = false) -> Shape {
        Shape(table: width >= 640 && !bigText, perPage: width >= 500 ? count : count / 2)
    }

    /// Where a day stands on a strip `width` wide holding `weeks` weeks: its left edge and its width. Weeks stand a little apart.
    public static func place(_ i: Int, width: Double, weeks: Int) -> (x: Double, width: Double) {
        let gap: Double = weekGap, small: Double = dayGap
        let week: Double = (width - gap * Double(weeks - 1)) / Double(max(1, weeks))
        let day: Double = max(1, (week - small * 6) / 7)
        return (Double(i / 7) * (week + gap) + Double(i % 7) * (day + small), day)
    }
    public static let weekGap: Double = 6
    public static let dayGap: Double = 1.5

    /// The day under a finger at `x`, nil off the strip.
    public static func hit(_ x: Double, width: Double, weeks: Int) -> Int? {
        guard x >= 0, x < width, weeks > 0 else { return nil }
        let step: Double = (width + weekGap) / Double(weeks)
        let w = min(weeks - 1, Int(x / step))
        let day: Double = (step - weekGap + dayGap) / 7
        let d = min(6, max(0, Int((x - Double(w) * step) / day)))
        return w * 7 + d
    }
}

// MARK: the nights on a clock

/// The last two weeks' nights, each from going to bed to waking on a clock that runs from evening to morning, over that day's study.
public enum HabitClock {
    static let noon = 720
    static let day = 1440

    /// A night in minutes after the noon before it, so an evening and the morning after it run one way; nil without both times.
    public static func span(bed: String?, wake: String?) -> ClosedRange<Double>? {
        guard let b = bed.flatMap(minutes), let w = wake.flatMap(minutes) else { return nil }
        let from = (b - noon + day) % day
        let slept = (w - b + day) % day
        return Double(from)...Double(from + slept)
    }

    private static func minutes(_ hm: String) -> Int? {
        guard let t = HabitBoard.hhmm(hm) else { return nil }
        return (Int(t.prefix(2)) ?? 0) * 60 + (Int(t.suffix(2)) ?? 0)
    }

    /// Minutes after noon as a clock's words: 690 is "11:30pm".
    public static func words(_ m: Double) -> String {
        let t = ((Int(m.rounded()) + noon) % day + day) % day
        return AppsResults.clockAp(String(format: "%02d:%02d", t / 60, t % 60))
    }

    public struct Column: Equatable, Identifiable {
        public var date: String
        /// "Wed"
        public var day: String
        /// the bar, 0 at the clock's top to 1 at its foot; nil for a night with no times
        public var top: Double?
        public var foot: Double?
        /// the times at its two ends
        public var bed: String
        public var wake: String
        /// hours slept with no times to place them by ("7h 30m"), "" otherwise
        public var only: String
        /// the day's study, 0 to 1 of the fullest day, and its words ("" for none)
        public var study: Double
        public var studied: String
        /// the whole day said
        public var words: String
        public var id: String { date }
    }

    public struct Line: Equatable, Identifiable {
        public var at: Double
        public var words: String
        public var id: Double { at }
    }

    public struct Picture: Equatable {
        /// every other hour down the clock
        public var hours: [Line]
        /// the usual bedtime and waking, dashed across (none under three nights)
        public var usual: [Double]
        public var columns: [Column]
        /// anything to draw at all
        public var any: Bool
    }

    /// The usual bedtime and waking, in minutes after noon: the average of the nights that have times, from three on.
    public static func usual(_ nights: [HabitBoard.Night]) -> (bed: Double, wake: Double)? {
        let known = nights.compactMap { span(bed: $0.bed, wake: $0.wake) }
        guard known.count > 2 else { return nil }
        let n = Double(known.count)
        return (known.reduce(0) { $0 + $1.lowerBound } / n, known.reduce(0) { $0 + $1.upperBound } / n)
    }

    public static func picture(_ nights: [HabitBoard.Night]) -> Picture {
        let spans = nights.map { span(bed: $0.bed, wake: $0.wake) }
        let known = spans.compactMap { $0 }
        // ten to eight at least, wider when a night needs it, on even hours
        let first: Double = min(600, known.map(\.lowerBound).min() ?? 600)
        let last: Double = max(1200, known.map(\.upperBound).max() ?? 1200)
        let from: Double = (first / 120).rounded(.down) * 120
        let to: Double = (last / 120).rounded(.up) * 120
        func y(_ m: Double) -> Double { (m - from) / (to - from) }
        let most: Double = max(60, nights.map(\.studyMin).max() ?? 0)
        var columns: [Column] = []
        for (n, s) in zip(nights, spans) {
            let slept = HabitBoard.dur(n.sleepMin ?? 0)
            let bed = s.map { words($0.lowerBound) } ?? "", wake = s.map { words($0.upperBound) } ?? ""
            let studied = HabitBoard.dur(n.studyMin)
            var said = "\(Days.label(n.date)): "
            if n.sleepMin == nil { said += "no sleep logged" } else {
                said += "slept " + (s == nil ? "" : "\(bed) to \(wake), ") + (slept.isEmpty ? "0m" : slept) + (n.fromHealth ? " (Apple Health)" : "")
            }
            said += ", studied \(studied.isEmpty ? "0m" : studied)"
            columns.append(Column(date: n.date, day: Days.shortDay(n.date), top: s.map { y($0.lowerBound) }, foot: s.map { y($0.upperBound) },
                                  bed: bed, wake: wake, only: s == nil ? slept : "", study: max(0, n.studyMin) / most, studied: studied, words: said))
        }
        let hours: [Line] = stride(from: from, through: to, by: 120).map { Line(at: y($0), words: words($0)) }
        let u = usual(nights)
        return Picture(hours: hours, usual: u.map { [y($0.bed), y($0.wake)] } ?? [], columns: columns,
                       any: nights.contains { $0.sleepMin != nil || $0.studyMin > 0 })
    }

    /// The sentence over the clock, in pieces; the strong ones are its figures.
    public struct Piece: Equatable {
        public var text: String
        public var strong: Bool
        public init(_ text: String, strong: Bool = false) { self.text = text; self.strong = strong }
    }

    public static func sentence(_ b: HabitBoard.Board) -> [Piece] {
        guard b.nights.contains(where: { $0.sleepMin != nil || $0.studyMin > 0 }) else {
            return [Piece("Each night shows here on a clock, with the hours you studied that day under it.")]
        }
        var out: [Piece] = []
        if let u = usual(b.nights) {
            func near(_ m: Double) -> String { words((m / 5).rounded() * 5) }
            out += [Piece("Usually in bed at "), Piece(near(u.bed), strong: true), Piece(" and up at "), Piece(near(u.wake), strong: true), Piece(". ")]
        }
        out.append(Piece("This week "))
        if let s = b.week.sleepAvg, s > 0 { out += [Piece(HabitBoard.dur(s), strong: true), Piece(" of sleep a night")] } else { out.append(Piece("no sleep logged")) }
        let studied = HabitBoard.dur(b.week.studyMin), before = HabitBoard.dur(b.week.lastStudyMin)
        out += [Piece(" and "), Piece(studied.isEmpty ? "0m" : studied, strong: true), Piece(" studied")]
        out.append(Piece(before.isEmpty ? "." : " (\(before) by this day last week)."))
        return out
    }

    /// The button beside the heading.
    public static func logWords(_ nights: [HabitBoard.Night]) -> String { nights.last?.sleepMin != nil ? "Change last night" : "Log last night" }
}

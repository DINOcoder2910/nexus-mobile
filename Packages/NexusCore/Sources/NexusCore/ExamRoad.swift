import Foundation

/// The road at the top of Exams (Dec 22 2026), as the laptop decides it (nexus `desktop/src/screens/ExamRoad.tsx`): which paper is
/// being placed, what a press on a day does, the months shown, and where each exam's light stands between today and the last one.
/// No UI: the screen is Sources/Study/ExamRoadView.swift.
public enum ExamRoad {
    /// A paper not sat yet, with its day.
    public struct Paper: Equatable, Identifiable, Sendable {
        public var id: String
        public var subject: String
        public var subjectName: String
        public var paper: String
        public var date: String
        public var time: String?
        public init(id: String, subject: String, subjectName: String, paper: String, date: String, time: String? = nil) {
            self.id = id; self.subject = subject; self.subjectName = subjectName
            self.paper = paper; self.date = date; self.time = time
        }
        /// "English A essay Paper 1"
        public var words: String { "\(subjectName) \(paper)" }
    }

    /// His own starred "… exam" task in a subject with no exam yet (exams.rs `own_final`): it becomes the exam, never a second one.
    public struct Found: Equatable, Sendable {
        public var title: String
        public var date: String
        public var time: String?
        public init(title: String, date: String, time: String? = nil) { self.title = title; self.date = date; self.time = time }
    }

    public struct Subject: Equatable, Identifiable, Sendable {
        public var id: String
        public var name: String
        /// every paper to come, soonest first
        public var papers: [Paper]
        public var found: Found?
        public init(id: String, name: String, papers: [Paper], found: Found? = nil) {
            self.id = id; self.name = name; self.papers = papers; self.found = found
        }
    }

    /// The paper being placed: a subject's exam to move (`id`), or a new one.
    public struct Pick: Equatable, Sendable {
        public var subject: String
        public var id: String?
        public var paper: String
        public var time: String
        public init(subject: String, id: String? = nil, paper: String, time: String = "") {
            self.subject = subject; self.id = id; self.paper = paper; self.time = time
        }
        public init(_ p: Paper) { self.init(subject: p.subject, id: p.id, paper: p.paper, time: p.time ?? "") }
    }

    // MARK: picking and placing

    /// Every paper to come, soonest first.
    public static func placed(_ subjects: [Subject]) -> [Paper] {
        subjects.flatMap(\.papers).sorted { a, b in
            a.date == b.date ? (a.time ?? "") < (b.time ?? "") : a.date < b.date
        }
    }

    /// The subject's next paper, named by its number.
    public static func fresh(_ s: Subject) -> Pick { Pick(subject: s.id, paper: "Paper \(s.papers.count + 1)") }

    /// What is ready to place: his pick, else the first subject with no exam yet. A pick whose subject is gone counts as none.
    public static func current(_ pick: Pick?, _ subjects: [Subject]) -> Pick? {
        if let pick, subjects.contains(where: { $0.id == pick.subject }) { return pick }
        return subjects.first { $0.papers.isEmpty }.map { fresh($0) }
    }

    /// What a press on a day comes to.
    public struct Placing: Equatable, Sendable {
        public var subject: String
        public var subjectName: String
        /// the exam moved; nil for one added
        public var id: String?
        /// examSet's `new`: another paper beside the ones the subject has
        public var new: Bool
        public var paper: String
        public var date: String
        public var time: String
        /// the paper as it was (its Undo sets it again)
        public var was: Paper?
        /// an added one can be taken away again: not one that was his own task before
        public var canTakeAway: Bool
        /// picked next: the next subject with no day after an added one, nothing after a move
        public var next: Pick?
        /// "Chemistry HL Paper 1 is on Tue 4 May"
        public var words: String { "\(subjectName) \(paper) is on \(Days.label(date))" }
    }

    /// The picked paper put on a day; nil for a day gone by.
    public static func placing(_ p: Pick, on date: String, today: String, _ subjects: [Subject]) -> Placing? {
        guard date >= today, let s = subjects.first(where: { $0.id == p.subject }) else { return nil }
        let typed = p.paper.trimmingCharacters(in: .whitespaces)
        let paper = typed.isEmpty ? "Paper 1" : typed
        // the same paper picked again moves it, never a second Paper 1
        let was = s.papers.first { p.id != nil ? $0.id == p.id : $0.paper == paper }
        let next = subjects.first { $0.id != s.id && $0.papers.isEmpty }
        return Placing(subject: s.id, subjectName: s.name, id: was?.id ?? p.id,
                       new: was == nil && p.id == nil && !s.papers.isEmpty,
                       paper: paper, date: date, time: p.time, was: was,
                       canTakeAway: s.found == nil, next: was == nil ? next.map { fresh($0) } : nil)
    }

    // MARK: words

    static let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    static let dayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    /// "129" over "days to Spanish ab initio Paper 1, 1pm"; "Tomorrow" over the paper's words.
    public static func headline(_ first: Paper, today: String) -> (count: String, rest: String, isNumber: Bool) {
        let n = Days.between(today, first.date)
        var what = first.words
        if let t = first.time, !t.isEmpty { what += ", " + AppsResults.clockAp(t) }
        if n <= 0 { return ("Today", what, false) }
        if n == 1 { return ("Tomorrow", what, false) }
        return ("\(n)", "days to " + what, true)
    }

    /// "Thursday 6 May"
    public static func dayWords(_ iso: String) -> String {
        guard Days.isIso(iso), let d = Int(iso.suffix(2)) else { return iso }
        return "\(dayNames[Days.weekday(iso)]) \(d) \(monthNames[monthOf(iso) % 12])"
    }

    /// A day in the calendar, or a light on the road, read out: "Thursday 6 May, English A essay Paper 1".
    public static func dayLabel(_ iso: String, _ papers: [Paper]) -> String {
        ([dayWords(iso)] + papers.map(\.words)).joined(separator: ", ")
    }

    /// "today", "tomorrow", "in 129 days"
    public static func until(_ n: Int) -> String { n <= 0 ? "today" : n == 1 ? "tomorrow" : "in \(n) days" }

    // MARK: months (counted from year 0, so the next one is always + 1)

    public static func monthOf(_ iso: String) -> Int {
        let y = Int(iso.prefix(4)) ?? 0, m = Int(iso.dropFirst(5).prefix(2)) ?? 1
        return y * 12 + m - 1
    }

    public static func firstOf(_ month: Int) -> String {
        let y = String(month / 12), m = String(month % 12 + 1)
        return String(repeating: "0", count: max(0, 4 - y.count)) + y + "-" + (m.count < 2 ? "0" + m : m) + "-01"
    }

    public static func monthName(_ month: Int) -> String { monthNames[month % 12] }
    public static func monthShort(_ month: Int) -> String { String(monthNames[month % 12].prefix(3)) }
    public static func year(_ month: Int) -> Int { month / 12 }
    public static func dayCount(_ month: Int) -> Int { Days.between(firstOf(month), firstOf(month + 1)) }
    /// The empty places before the 1st, the week starting on Monday.
    public static func lead(_ month: Int) -> Int { (Days.weekday(firstOf(month)) + 6) % 7 }

    /// A month's six weeks, Monday first, nil where there is no day of it.
    public static func weeks(_ month: Int) -> [[String?]] {
        let first = firstOf(month), before = lead(month), n = dayCount(month)
        return (0..<6).map { w in
            (0..<7).map { d in
                let i = w * 7 + d - before
                return i >= 0 && i < n ? Days.add(first, i) : nil
            }
        }
    }

    /// The first month shown: the first exam's, else his own task's that looks like one, else this month.
    public static func start(_ subjects: [Subject], today: String) -> Int {
        let found = subjects.compactMap { $0.found?.date }.filter { $0 >= today }.min()
        return monthOf(placed(subjects).first?.date ?? found ?? today)
    }

    /// The months the calendar can show: from this one, three years on.
    public static func months(today: String) -> ClosedRange<Int> { monthOf(today)...(monthOf(today) + 35) }

    public static func clamp(_ month: Int, today: String) -> Int {
        let all = months(today: today)
        return min(max(month, all.lowerBound), all.upperBound)
    }

    /// The month strip: `count` months from this one, moved along only once the ones shown would be past its end.
    public static func strip(today: String, at: Int, shown: Int, count: Int = 9) -> [Int] {
        let from = max(monthOf(today), at + shown - count)
        return Array(from..<(from + count))
    }

    // MARK: the layout for a width

    public struct Shape: Equatable, Sendable {
        /// months side by side: 3, 2 or 1
        public var months: Int
        /// the subjects left of the calendar, not above it
        public var beside: Bool
        public var left: Double
        /// the calendar's inside width, and one day's
        public var calendar: Double
        public var cell: Double
        /// the space round everything, round the calendar, and between two months
        public var pad: Double
        public var inset: Double
        /// the subjects' column is too narrow for a name and its day on one line: the day goes under the name
        public var stacked: Bool { left < 290 }
        public static let gap: Double = 20
        public static let monthGap: Double = 18
    }

    /// Three months where a day still has room, else two, else one; the subjects above the calendar where the two don't fit side by
    /// side. On the iPhone a day is never narrower than 40 points.
    public static func shape(width: Double, phone: Bool) -> Shape {
        let beside = width >= 620
        let pad: Double = beside ? 20 : 12, inset: Double = beside ? 14 : 8
        let left: Double = !beside ? width - 2 * pad : width >= 1060 ? 300 : width >= 800 ? 276 : 250
        let outer: Double = beside ? width - 2 * pad - left - Shape.gap : width - 2 * pad
        let inside = max(0, outer - 2 * inset)
        let least: Double = phone ? 40 : 28
        var months = 1
        var cell = inside / 7
        for n in [3, 2] where beside {
            let one = (inside - Double(n - 1) * Shape.monthGap) / Double(n) / 7
            if one >= least { months = n; cell = one; break }
        }
        return Shape(months: months, beside: beside, left: left, calendar: inside, cell: cell, pad: pad, inset: inset)
    }

    // MARK: the road

    /// A day with an exam (or more) and its place on the road, 0 today to 1 at its end.
    public struct Light: Equatable, Identifiable, Sendable {
        public var date: String
        public var papers: [Paper]
        public var x: Double
        public var id: String { date }
    }

    public struct Mark: Equatable, Identifiable, Sendable {
        public var month: Int
        public var x: Double
        public var id: Int { month }
    }

    /// The road's last day: a little past the last exam, or six months on while there is none.
    public static func end(_ last: String?, today: String) -> String {
        guard let last else { return Days.add(today, 182) }
        let n = Double(Days.between(today, last))
        return Days.add(last, max(5, Int((n * 0.05).rounded())))
    }

    static func place(_ date: String, today: String, end: String) -> Double {
        Double(Days.between(today, date)) / Double(max(1, Days.between(today, end)))
    }

    public static func lights(_ placed: [Paper], today: String) -> [Light] {
        let last = end(placed.last?.date, today: today)
        var out: [Light] = []
        for p in placed {
            if let i = out.indices.last, out[i].date == p.date { out[i].papers.append(p); continue }
            out.append(Light(date: p.date, papers: [p], x: place(p.date, today: today, end: last)))
        }
        return out
    }

    /// The months' names along the road, each at its 1st: every second one from ten months on or where they would touch, and none
    /// over "Today" or past the end.
    public static func marks(last: String?, today: String, width: Double) -> [Mark] {
        let end = end(last, today: today)
        var all: [Mark] = []
        var m = monthOf(today) + 1
        while firstOf(m) <= end { all.append(Mark(month: m, x: place(firstOf(m), today: today, end: end))); m += 1 }
        let month = width * 30.4 / Double(max(1, Days.between(today, end)))
        let every = month < 17 ? 4 : all.count >= 10 || month < 34 ? 2 : 1
        return all.filter { $0.x > 0.05 && $0.x < 0.98 && $0.x * width > 50 && $0.month % every == 0 }
    }
}

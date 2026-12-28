import Foundation

/// Placing an exam, as the laptop decides it (nexus `desktop/src/screens/exams/Placing.tsx`): which paper is being placed, what a
/// press on a day does and the months shown. Where the lights stand on the road is ExamRoadPins.swift.
/// No UI: the screen is Sources/Study/ExamPlacing.swift.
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

    /// The same, and with every subject placed another paper of the first: the calendar always has something ready.
    public static func ready(_ pick: Pick?, _ subjects: [Subject]) -> Pick? {
        current(pick, subjects) ?? subjects.first.map { fresh($0) }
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
}

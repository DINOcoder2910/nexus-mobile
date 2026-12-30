import Foundation

/// What the Exams page shows, from the backend's `exams` and `finals` (nexus desktop/backend/src/exams.rs) and in the laptop's words
/// (desktop/src/screens/exams/): each subject's papers to come and sat, its class tests on a core that sends them, the months the
/// rows fall in, and the names on the road. No UI: Sources/Study/ExamsView.swift.
public enum ExamsPage {
    public struct Exam: Equatable, Identifiable, Sendable {
        public var id: String
        public var paper: String
        public var date: String
        public var time: String?
        public var days: Int
        public var room: String?
        /// his own leave by, and the one that counts (45 minutes before it until he sets his)
        public var leave: String?
        public var leaveBy: String?
        public var bring: String?
        public var bringBy: String?
    }

    /// a class test: his own task with a deadline that is one
    public struct Test: Equatable, Identifiable, Sendable {
        public var id: String
        public var title: String
        public var date: String
        public var time: String?
        public var days: Int
    }

    public struct Sat: Equatable, Identifiable, Sendable {
        public var id: String
        public var paper: String
        public var date: String
        public var felt: String?
        public var score: String?
        public var note: String?
        public var hard: [String]
    }

    public struct Ready: Equatable, Sendable {
        public var due: Int, done: Int, hard: Int, minutes: Int
    }

    public struct Subject: Equatable, Identifiable, Sendable {
        public var id: String
        public var name: String
        /// every paper not sat yet, soonest first
        public var exams: [Exam]
        /// nil on a core older than the class tests
        public var tests: [Test]?
        public var sat: [Sat]
        public var ready: Ready?
        /// no exam yet, but his own starred "… exam" task
        public var found: ExamRoad.Found?
    }

    /// A row of a tab: whose it is, and it.
    public struct Of<T: Equatable & Identifiable & Sendable>: Equatable, Identifiable, Sendable where T.ID == String {
        public var subject: Subject
        public var it: T
        public var id: String { it.id }
    }

    // MARK: reading

    private static func words(_ v: JSONValue?) -> String? {
        guard let s = v?.string, !s.isEmpty else { return nil }
        return s
    }

    private static func strings(_ v: JSONValue?) -> [String] {
        if let one = words(v) { return [one] }
        return (v?.array ?? []).compactMap(\.string)
    }

    static func exam(_ e: JSONValue) -> Exam? {
        guard let id = e["id"]?.string, let date = e["date"]?.string else { return nil }
        return Exam(id: id, paper: words(e["paper"]) ?? "Paper 1", date: date, time: words(e["time"]), days: Int(e["days"]?.number ?? 0),
                    room: words(e["room"]), leave: words(e["leave"]), leaveBy: words(e["leaveBy"]), bring: words(e["bring"]), bringBy: words(e["bringBy"]))
    }

    private static func test(_ t: JSONValue) -> Test? {
        guard let id = t["id"]?.string, let date = t["date"]?.string else { return nil }
        return Test(id: id, title: words(t["title"]) ?? "Test", date: date, time: words(t["time"]), days: Int(t["days"]?.number ?? 0))
    }

    private static func sat(_ x: JSONValue) -> Sat? {
        guard let id = x["id"]?.string else { return nil }
        return Sat(id: id, paper: words(x["paper"]) ?? "Paper", date: x["date"]?.string ?? "", felt: words(x["felt"]), score: words(x["score"]),
                   note: words(x["note"]), hard: strings(x["hard"]))
    }

    /// What `exams` answered, every class subject in its order.
    public static func read(_ v: JSONValue) -> [Subject] {
        var out: [Subject] = []
        for s in v["subjects"]?.array ?? [] {
            guard let id = s["id"]?.string else { continue }
            // a core from before a row per paper sends only the next one
            var exams: [Exam] = (s["exams"]?.array ?? []).compactMap { exam($0) }
            if exams.isEmpty, let one = s["exam"].flatMap({ exam($0) }) { exams = [one] }
            var ready: Ready?
            if let r = s["ready"], let due = r["due"]?.number {
                ready = Ready(due: Int(due), done: Int(r["done"]?.number ?? 0), hard: Int(r["hard"]?.number ?? 0), minutes: Int(r["minutes"]?.number ?? 0))
            }
            var found: ExamRoad.Found?
            if let f = s["found"], let title = f["title"]?.string, let date = f["date"]?.string {
                found = ExamRoad.Found(title: title, date: date, time: words(f["time"]))
            }
            let tests: [Test]? = s["tests"]?.array.map { $0.compactMap { test($0) } }
            let sats: [Sat] = (s["sat"]?.array ?? []).compactMap { sat($0) }
            out.append(Subject(id: id, name: s["name"]?.string ?? id, exams: exams, tests: tests, sat: sats, ready: ready, found: found))
        }
        return out
    }

    // MARK: the rows

    private static func before(_ a: (String, String?), _ b: (String, String?)) -> Bool {
        a.0 == b.0 ? (a.1 ?? "") < (b.1 ?? "") : a.0 < b.0
    }

    /// every paper not sat yet, soonest first
    public static func papers(_ subjects: [Subject]) -> [Of<Exam>] {
        var out: [Of<Exam>] = []
        for s in subjects { for e in s.exams { out.append(Of(subject: s, it: e)) } }
        return out.sorted { before(($0.it.date, $0.it.time), ($1.it.date, $1.it.time)) }
    }

    /// every class test, soonest first; nil when no subject carries them (the tab stays away)
    public static func tests(_ subjects: [Subject]) -> [Of<Test>]? {
        guard subjects.contains(where: { $0.tests != nil }) else { return nil }
        var out: [Of<Test>] = []
        for s in subjects { for t in s.tests ?? [] { out.append(Of(subject: s, it: t)) } }
        return out.sorted { before(($0.it.date, $0.it.time), ($1.it.date, $1.it.time)) }
    }

    /// every paper sat, in the order they were
    public static func sat(_ subjects: [Subject]) -> [Of<Sat>] {
        var out: [Of<Sat>] = []
        for s in subjects { for x in s.sat { out.append(Of(subject: s, it: x)) } }
        return out.sorted { $0.it.date < $1.it.date }
    }

    /// the subjects with no day yet: none placed and none sat, or his own task that looks like the exam
    public static func unplaced(_ subjects: [Subject]) -> [Subject] {
        subjects.filter { $0.exams.isEmpty && ($0.sat.isEmpty || $0.found != nil) }
    }

    public struct Month<T>: Identifiable {
        public var id: String
        /// "May", and with its year when that isn't this one's
        public var name: String
        public var rows: [T]
    }

    /// Rows already in order, in the months they fall in.
    public static func byMonth<T>(_ rows: [T], today: String, _ day: (T) -> String) -> [Month<T>] {
        var out: [Month<T>] = []
        for r in rows {
            let m = String(day(r).prefix(7))
            if out.last?.id == m { out[out.count - 1].rows.append(r); continue }
            let month = ExamRoad.monthOf(m + "-01")
            let near: Bool = abs(month - ExamRoad.monthOf(today)) < 12
            let name = ExamRoad.monthName(month)
            out.append(Month(id: m, name: near ? name : "\(name) \(ExamRoad.year(month))", rows: [r]))
        }
        return out
    }

    /// The subject for the calendar: its papers from today on.
    public static func road(_ s: Subject, today: String) -> ExamRoad.Subject {
        var papers: [ExamRoad.Paper] = []
        for e in s.exams where e.date >= today {
            papers.append(ExamRoad.Paper(id: e.id, subject: s.id, subjectName: s.name, paper: e.paper, date: e.date, time: e.time))
        }
        return ExamRoad.Subject(id: s.id, name: s.name, papers: papers, found: s.found)
    }

    /// The five units with the least to show, the weakest last; from those taught in class when one of them still needs work (as the
    /// weakest unit is picked everywhere, mastery.rs).
    public static func standing(_ m: MasteryMap) -> [MasteryMap.Unit] {
        let scored = m.units.filter { $0.score != nil }.sorted { ($0.score ?? 0) > ($1.score ?? 0) }
        let taught = scored.filter { $0.status == "done" || $0.status == "partial" }
        let from = taught.contains { $0.level != "strong" } ? taught : scored
        return Array(from.suffix(5))
    }

    // MARK: words

    /// "Chemistry", "English A": a subject's name without its level
    public static func plainName(_ name: String) -> String {
        let cut = name.replacingOccurrences(of: #"\s+(?:A[AI]\s+)?(?:HL|SL|ab initio|lang.*)$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces)
        return cut.isEmpty ? name : cut
    }

    /// "Paper 1" in the middle of a line
    public static func small(_ paper: String) -> String { paper.prefix(1).lowercased() + paper.dropFirst() }

    /// "Mon 3"
    public static func dayShort(_ iso: String) -> String {
        guard Days.isIso(iso), let d = Int(iso.suffix(2)) else { return "" }
        return "\(Days.shortDay(iso)) \(d)"
    }

    /// "Today", "Tomorrow", "5 days", "past"
    public static func left(_ n: Int) -> String {
        n < 0 ? "past" : n == 0 ? "Today" : n == 1 ? "Tomorrow" : "\(n) days"
    }

    /// "Tuesday 11 May, 1:30pm, in 135 days"
    public static func whenLine(_ date: String, _ time: String?, days: Int) -> String {
        var out = ExamRoad.dayWords(date)
        if let time { out += ", " + AppsResults.clockAp(time) }
        return days < 0 ? out : out + ", " + ExamRoad.until(days)
    }

    /// "Paper 1, 9am"
    public static func fact(_ name: String, _ time: String?) -> String {
        guard let time else { return name }
        return "\(name), \(AppsResults.clockAp(time))"
    }

    /// The names on the road: the subject, with its paper where it has more than one to come.
    public static func roadItems(_ coming: [Of<Exam>], short: Bool = false) -> [ExamRoadPins.Item] {
        coming.map { p in
            let many: Bool = !short && coming.filter { $0.subject.id == p.subject.id }.count > 1
            let name = plainName(p.subject.name)
            return ExamRoadPins.Item(id: p.id, date: p.it.date, label: many ? "\(name), \(small(p.it.paper))" : name)
        }
    }

    /// What the first light is: "your first final, Economics", "your next paper, Maths paper 1".
    public static func firstWords(_ coming: [Of<Exam>], begun: Bool) -> String {
        guard let p = coming.first else { return "" }
        let many: Bool = coming.filter { $0.subject.id == p.subject.id }.count > 1
        let name = plainName(p.subject.name)
        return "your \(begun ? "next paper" : "first final"), \(many ? "\(name) \(small(p.it.paper))" : name)"
    }

    /// The days large, and the line under them: "127 days", "to your next paper, Maths paper 1 on Monday 3 May"; `short`, for the
    /// iPhone's one line: "to Maths paper 1, Mon 3 May".
    public static func headline(_ first: String, date: String, time: String?, days: Int, short: Bool = false) -> (count: String, rest: String) {
        if short, days > 1 {
            let name = first.range(of: ", ").map { String(first[$0.upperBound...]) } ?? first
            return ("\(days) days", "to \(name), \(Days.label(date))")
        }
        if days > 1 { return ("\(days) days", "to \(first) on \(ExamRoad.dayWords(date))") }
        let said = first.prefix(1).uppercased() + first.dropFirst()
        return (days == 1 ? "Tomorrow" : "Today", fact(said, time))
    }

    /// "6 papers sat", "2 well, 1 okay · 1 of 3 scored"
    public static func satLine(_ all: [Of<Sat>]) -> (count: String, how: String) {
        var how: [String] = []
        for f in ["well", "okay", "badly"] {
            let n = all.filter { $0.it.felt == f }.count
            if n > 0 { how.append("\(n) \(f)") }
        }
        let scored = all.filter { $0.it.score != nil }.count
        let end = "\(scored) of \(all.count) scored"
        return (all.count == 1 ? "1 paper sat" : "\(all.count) papers sat", how.isEmpty ? end : how.joined(separator: ", ") + " · " + end)
    }
}

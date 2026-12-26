import Foundation

/// A course of his own on its Grades page (`own: true` in grades.yaml, made from its syllabus): what the shared backend answers
/// `grades` and `gpa` with, read for Sources/Study/OwnCourseView.swift, and the words for it (the laptop's
/// desktop/src/screens/study/OwnCourse.tsx). The sums are the shared core's (nexus core/src/study/standing.rs), never worked out here.
public enum CourseMarks {
    /// one part of the grade: its weight, and how it stands
    public struct Part: Identifiable, Equatable, Sendable {
        public var id: String { name }
        public var name: String
        public var weight: Double?
        public var drop: Int
        public var extra: Bool
        public var average: Double?
        public var marked: Int

        /// "3 marked, lowest 2 dropped"
        public var detail: String {
            [marked > 0 ? "\(marked) marked" : "", drop > 0 ? "lowest \(drop == 1 ? "" : "\(drop) ")dropped" : "", extra ? "extra credit" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
        }
    }

    public enum Tone: Sendable { case safe, open, out }

    /// what one letter still needs, said plainly
    public struct Need: Identifiable, Equatable, Sendable {
        public var id: String { letter }
        public var letter: String
        public var from: Double
        public var said: String
        public var tone: Tone
    }

    public struct Mark: Identifiable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var category: String
        public var due: String
        public var score: String
        public var max: String
        public var task: String
        public var percent: Double?
        public var dropped: Bool
    }

    /// something done that has no mark yet
    public struct Waiting: Identifiable, Equatable, Sendable {
        public var id: String { task }
        public var task: String
        public var title: String
        public var category: String
        public var due: String
    }

    public struct Course: Equatable, Sendable {
        public var id: String
        public var name: String
        public var soFar: Double?
        public var letter: String?
        public var weights: Double
        public var markedShare: Double
        public var parts: [Part]
        public var needs: [Need]
        /// over the letters: "What you need on the final"
        public var needsTitle: String
        public var needsNote: String?
        /// newest first
        public var marks: [Mark]
        public var waiting: [Waiting]

        /// "B+ 88.6%"
        public var grade: String { CourseMarks.grade(letter, soFar) }
    }

    /// The course of his own in what `grades` answered; nil for a class whose marks a school site fills.
    public static func course(_ v: JSONValue) -> Course? {
        guard let c = (v["courses"]?.array ?? []).first(where: { $0["own"]?.bool == true }), let st = c["standing"] else { return nil }
        let stands = st["categories"]?.array ?? []
        let parts: [Part] = (c["categories"]?.array ?? []).enumerated().map { i, p in
            let s: JSONValue? = stands.indices.contains(i) ? stands[i] : nil
            return Part(name: text(p["name"]), weight: number(p["weight"]), drop: Int(number(p["drop"]) ?? 0), extra: p["extra"]?.bool == true,
                        average: s?["average"]?.number, marked: Int(s?["marked"]?.number ?? 0))
        }
        let dropped = Set(stands.flatMap { $0["dropped"]?.array ?? [] }.map { text($0) })
        let items = (c["periods"]?.array ?? []).flatMap { $0["items"]?.array ?? [] }
        let marks: [Mark] = items.reversed().map { i in
            let id = text(i["id"]), out = number(i["max"]) ?? 100
            let percent: Double? = out > 0 ? number(i["score"]).map { 100 * $0 / out } : nil
            return Mark(id: id, title: text(i["title"]), category: text(i["category"]), due: String(text(i["due"]).prefix(10)), score: text(i["score"]), max: text(i["max"]), task: text(i["task"]),
                        percent: percent, dropped: dropped.contains(id))
        }
        let waiting = (c["waiting"]?.array ?? []).map { Waiting(task: text($0["task"]), title: text($0["title"]), category: text($0["category"]), due: String(text($0["due"]).prefix(10))) }
        let soFar = st["soFar"]?.number, left = st["leftShare"]?.number ?? 0, share = st["finalShare"]?.number ?? 0
        let all = st["needs"]?.array ?? []
        let onFinal = all.contains { ($0["final"] ?? .null) != .null }
        let needs: [Need] = all.compactMap { n in
            guard let from = n["from"]?.number, from > 0, let l = n["left"] else { return nil }
            let f: JSONValue? = (n["final"] ?? .null) == .null ? nil : n["final"]
            let (said, tone) = need(f ?? l, left: l, onFinal: f != nil)
            return Need(letter: text(n["letter"]), from: from, said: said, tone: tone)
        }
        let open = !needs.isEmpty && left > 0
        return Course(id: text(c["id"]), name: text(c["name"]), soFar: soFar, letter: st["letter"]?.string, weights: st["weights"]?.number ?? 0, markedShare: st["markedShare"]?.number ?? 0,
                      parts: parts, needs: needs, needsTitle: !open ? "The letters" : onFinal ? "What you need on the final" : "What you still need",
                      needsNote: open && onFinal && left > share + 0.01 ? "if the rest stays at \(percent(soFar))" : nil, marks: marks, waiting: waiting)
    }

    static func need(_ n: JSONValue, left: JSONValue, onFinal: Bool) -> (String, Tone) {
        let it = n["is"]?.string ?? "", rest = left["is"]?.string ?? ""
        if it == "got" { return ("Yours", .safe) }
        if rest == "safe" { return ("Safe already, whatever is left", .safe) }
        if rest == "out" || it == "missed" { return ("Out of reach now", .out) }
        if it == "safe" { return ("Safe if the rest stays as it is", .safe) }
        guard it == "mark", let m = n["mark"]?.number else { return ("Out of reach on the final alone", .out) }
        return ("\(plain(m))% \(onFinal ? "on the final" : "on everything left")", .open)
    }

    /// What a what-if comes to ("A- 91.1%"), from the standing `gradeWhatIf` answers.
    public static func whatIf(_ v: JSONValue) -> String { grade(v["letter"]?.string, v["soFar"]?.number) }

    /// the usual letters in the US, for a syllabus that gave none; his to change
    public static let usual: [(String, Double)] = [("A", 93), ("A-", 90), ("B+", 87), ("B", 83), ("B-", 80), ("C+", 77), ("C", 73), ("C-", 70), ("D+", 67), ("D", 63), ("D-", 60), ("F", 0)]
    public static var usualScale: JSONValue { .array(usual.map { .object([("letter", .string($0.0)), ("from", .number($0.1))]) }) }

    // MARK: the GPA

    public struct GpaCourse: Identifiable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var code: String
        public var credits: String
        public var letter: String?
        public var points: Double?
        /// marks are still to come, so its letter is the one so far
        public var soFar: Bool
    }
    /// a term he typed himself, at its place in the file
    public struct Earlier: Identifiable, Equatable, Sendable {
        public var id: Int
        public var term: String
        public var gpa: String
        public var credits: String
    }
    public struct Term: Identifiable, Equatable, Sendable {
        public var id: String { name }
        public var name: String
        public var gpa: Double?
        public var courses: [GpaCourse]
        public var earlier: [Earlier]
    }
    public struct Letter: Identifiable, Equatable, Sendable {
        public var id: String { letter }
        public var letter: String
        public var points: Double
        public var usual: Double?
    }
    public struct Gpa: Equatable, Sendable {
        public var gpa: Double?
        public var credits: Double
        public var terms: [Term]
        public var letters: [Letter]
        public var earlier: [Earlier]

        /// The terms he typed, as `gpaSet` takes them: one changed (`at`), added (nil) or taken off (`row` nil).
        public func earlier(at: Int?, _ row: (term: String, gpa: String, credits: String)?) -> JSONValue {
            var rows: [JSONValue] = earlier.map { CourseMarks.row($0.term, $0.gpa, $0.credits) }
            if let row {
                let r = CourseMarks.row(row.term, row.gpa, row.credits)
                if let at, rows.indices.contains(at) { rows[at] = r } else { rows.append(r) }
            } else if let at, rows.indices.contains(at) {
                rows.remove(at: at)
            }
            return .array(rows)
        }

        /// The letters whose points are his own, with this one changed; back to the usual when it is emptied.
        public func points(_ letter: String, _ typed: String) -> JSONValue {
            var own: [(String, JSONValue)] = letters.filter { $0.points != $0.usual && $0.letter != letter }.map { ($0.letter, .number($0.points)) }
            let t = typed.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty, Double(t) == nil || Double(t) != letters.first(where: { $0.letter == letter })?.usual { own.append((letter, .string(t))) }
            return .object(own)
        }
    }
    private static func row(_ term: String, _ gpa: String, _ credits: String) -> JSONValue {
        .object([("term", .string(term.trimmingCharacters(in: .whitespaces))), ("gpa", .string(gpa.trimmingCharacters(in: .whitespaces))), ("credits", .string(credits.trimmingCharacters(in: .whitespaces)))])
    }

    /// What `gpa` answered; nil while there is nothing to show (no course with letters, no term typed).
    public static func gpa(_ v: JSONValue) -> Gpa? {
        let earlier: [Earlier] = (v["earlier"]?.array ?? []).enumerated().map { i, e in Earlier(id: i, term: text(e["term"]), gpa: text(e["gpa"]), credits: text(e["credits"])) }
        let terms: [Term] = (v["terms"]?.array ?? []).map { t in
            let courses: [GpaCourse] = (t["courses"]?.array ?? []).map { c in
                let letter = c["letter"]?.string
                return GpaCourse(id: text(c["id"]), name: text(c["name"]), code: text(c["code"]), credits: text(c["credits"]), letter: letter, points: c["points"]?.number, soFar: letter != nil && (c["left"]?.number ?? 0) > 0)
            }
            let typed: [Earlier] = (t["earlier"]?.array ?? []).compactMap { $0.number.map(Int.init) }.filter(earlier.indices.contains).map { earlier[$0] }
            return Term(name: text(t["term"]), gpa: t["gpa"]?.number, courses: courses, earlier: typed)
        }
        guard !terms.isEmpty || !earlier.isEmpty else { return nil }
        let letters: [Letter] = (v["points"]?.array ?? []).compactMap { p in p["points"]?.number.map { Letter(letter: text(p["letter"]), points: $0, usual: p["usual"]?.number) } }
        return Gpa(gpa: v["gpa"]?.number, credits: v["credits"]?.number ?? 0, terms: terms, letters: letters, earlier: earlier)
    }

    // MARK: words

    /// "3.73", "–" with none
    public static func gpaText(_ x: Double?) -> String { x.map { String(format: "%.2f", ($0 * 100 + 1e-6).rounded() / 100) } ?? "–" }
    /// "88.6%", "–" with none
    public static func percent(_ x: Double?) -> String { x.map { plain($0) + "%" } ?? "–" }
    static func grade(_ letter: String?, _ soFar: Double?) -> String { soFar == nil ? "No grade" : [letter ?? "", percent(soFar)].filter { !$0.isEmpty }.joined(separator: " ") }
    /// a number to a tenth, with no ".0"
    public static func plain(_ x: Double) -> String { JSONValue.format((x * 10 + 1e-9).rounded() / 10) }
    /// a value of a file as text, a number as it is written
    public static func text(_ v: JSONValue?) -> String {
        switch v {
        case .string(let s)?: return s
        case .number(let n)?: return JSONValue.format(n)
        default: return ""
        }
    }
    static func number(_ v: JSONValue?) -> Double? { v?.number ?? v?.string.flatMap { Double($0.trimmingCharacters(in: .whitespaces)) } }
}

/// What a course's syllabus said, for its page (`syllabusFacts`; the laptop's CourseFacts in SubjectFacts.tsx): nil for a subject with none.
public struct CourseSaid: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        /// Class, Teacher or Office
        public var kind: String
        public var main: String
        public var rest: String
    }
    public struct Rule: Equatable, Sendable {
        public var title: String
        public var text: String
    }
    /// "MATH 221 · Fall 2027 · 4 credits"
    public var head: String
    public var lines: [Line]
    public var rules: [Rule]
    /// the syllabus kept with it, from the data folder
    public var file: String?
    public var read: String

    public init?(_ v: JSONValue) {
        guard v.object != nil else { return nil }
        func t(_ x: JSONValue, _ k: String) -> String { CourseMarks.text(x[k]) }
        func joined(_ parts: [String]) -> String { parts.filter { !$0.isEmpty }.joined(separator: " · ") }
        let credits = t(v, "credits")
        head = joined([t(v, "code"), t(v, "term"), credits.isEmpty ? "" : "\(credits) credit\(credits == "1" ? "" : "s")"])
        lines = (v["classes"]?.array ?? []).map { Line(kind: "Class", main: SyllabusForm.times($0), rest: joined([t($0, "kind"), t($0, "place")])) }
            + (v["teachers"]?.array ?? []).map { x in
                let name = t(x, "name"), email = t(x, "email")
                return Line(kind: "Teacher", main: name.isEmpty ? email : name, rest: joined([t(x, "role"), name.isEmpty ? "" : email, t(x, "office")]))
            }
            + (v["hours"]?.array ?? []).map { Line(kind: "Office", main: t($0, "when"), rest: joined([t($0, "place"), t($0, "who")])) }
        rules = (v["policies"]?.array ?? []).map { Rule(title: t($0, "title"), text: t($0, "text")) }
        file = v["file"]?.string
        read = t(v, "read")
    }
}

import Foundation

/// The form of a course read from its syllabus (nexus desktop/backend syllabus.rs has its shape in words), as the review page changes
/// it, and what the page says about it: weights that don't add up, a day with no year, a day gone by (the laptop's
/// desktop/src/screens/study/syllabusForm.ts). Pure, so Sources/Study/SyllabusView.swift only draws it.
public struct SyllabusForm: Equatable, Sendable {
    public enum Kind: Sendable { case text, number, date, time, tick, days }
    public struct Field: Identifiable, Sendable {
        public var id: String { key }
        public let key: String
        public let label: String
        public let kind: Kind
    }
    /// one of the review's lists: what it is called, one of it, and what is missing when it is empty
    public struct Part: Identifiable, Sendable {
        public var id: String { key }
        public let key: String
        public let title: String
        public let one: String
        public let none: String
        public let fields: [Field]
    }
    public struct Entry: Identifiable, Equatable, Sendable {
        public let id: Int
        /// ticked: it becomes part of the course
        public var on = true
        public var v: JSONValue
        public var page: Int? { v["page"]?.number.map(Int.init) }
        public func text(_ k: String) -> String { CourseMarks.text(v[k]) }
        public func flag(_ k: String) -> Bool { v[k]?.bool == true }
        public var days: [Int] { (v["days"]?.array ?? []).compactMap { $0.number.map(Int.init) } }
        public mutating func set(_ k: String, _ x: JSONValue) { v = v.setting(k, x) }
    }
    public struct Fact: Identifiable, Equatable, Sendable {
        public var id: String { key }
        public let key: String
        public let label: String
        public var value: String
        public let page: Int?
    }

    public private(set) var facts: [Fact]
    public private(set) var lists: [String: [Entry]]
    private var next = 0

    private static func f(_ key: String, _ label: String, _ kind: Kind = .text) -> Field { Field(key: key, label: label, kind: kind) }
    /// in the order he reads them
    public static let parts: [Part] = [
        Part(key: "categories", title: "Grading", one: "part of the grade", none: "how it is graded",
             fields: [f("name", "Part"), f("weight", "Weight %", .number), f("drop", "Lowest dropped", .number), f("final", "The final", .tick), f("extra", "Extra credit", .tick)]),
        Part(key: "scale", title: "Letter grades", one: "letter", none: "what percent each letter needs", fields: [f("letter", "Letter"), f("from", "From %", .number)]),
        Part(key: "exams", title: "Exams", one: "exam", none: "any exam", fields: [f("title", "Exam"), f("date", "Day", .date), f("start", "Starts", .time), f("place", "Room")]),
        Part(key: "deadlines", title: "Deadlines", one: "deadline", none: "any deadline", fields: [f("title", "What is due"), f("date", "Day", .date), f("time", "By", .time), f("category", "Part of the grade")]),
        Part(key: "units", title: "Units", one: "unit", none: "its units or weeks", fields: [f("code", "No."), f("title", "Unit"), f("when", "When")]),
        Part(key: "teachers", title: "Teachers", one: "teacher", none: "who teaches it", fields: [f("name", "Name"), f("role", "Role"), f("email", "Email"), f("office", "Office")]),
        Part(key: "hours", title: "Office hours", one: "office hour", none: "office hours", fields: [f("when", "When"), f("place", "Where"), f("who", "Who")]),
        Part(key: "classes", title: "Class times", one: "class time", none: "when it meets", fields: [f("kind", "Kind"), f("days", "Days", .days), f("start", "From", .time), f("end", "To", .time), f("place", "Room")]),
        Part(key: "policies", title: "Policies", one: "policy", none: "any policies", fields: [f("title", "About"), f("text", "What it says")]),
    ]

    public init(_ v: JSONValue) {
        facts = [("name", "Name"), ("code", "Code"), ("term", "Term"), ("credits", "Credits")].map { k, label in
            Fact(key: k, label: label, value: CourseMarks.text(v[k]?["v"]), page: v[k]?["page"]?.number.map(Int.init))
        }
        lists = [:]
        for p in Self.parts {
            var l: [Entry] = []
            for x in v[p.key]?.array ?? [] where x.object != nil { l.append(Entry(id: next, v: x)); next += 1 }
            lists[p.key] = l
        }
    }

    public subscript(_ part: String) -> [Entry] { lists[part] ?? [] }
    public var name: String { fact("name").trimmingCharacters(in: .whitespacesAndNewlines) }
    public func fact(_ k: String) -> String { facts.first { $0.key == k }?.value ?? "" }
    public mutating func set(fact k: String, _ value: String) { if let i = facts.firstIndex(where: { $0.key == k }) { facts[i].value = value } }
    public mutating func change(_ part: String, _ id: Int, _ with: (inout Entry) -> Void) {
        guard let i = lists[part]?.firstIndex(where: { $0.id == id }) else { return }
        with(&lists[part]![i])
    }
    /// An empty one at the end of its list; answers its id.
    public mutating func add(_ part: Part) -> Int {
        let blank: [(String, JSONValue)] = part.fields.map { f in
            switch f.kind {
            case .text, .date, .time: return (f.key, .string(""))
            case .number: return (f.key, .null)
            case .tick: return (f.key, .bool(false))
            case .days: return (f.key, .array([]))
            }
        }
        let e = Entry(id: next, v: .object(blank + [("page", .null)]))
        next += 1
        lists[part.key, default: []].append(e)
        return e.id
    }

    // MARK: what to look at

    /// what the ticked weights add up to, extra credit left out; nil with none
    public var weightSum: Double? {
        let l = self["categories"].filter { $0.on && !$0.flag("extra") }.compactMap { CourseMarks.number($0.v["weight"]) }
        return l.isEmpty ? nil : (l.reduce(0, +) * 100).rounded() / 100
    }

    /// what to look at about a dated entry, or nil
    public static func dateFlag(_ x: Entry, today: String) -> String? {
        let said = x.text("said"), date = x.text("date")
        if date.isEmpty { return said.isEmpty ? "No day given, so it gets no task." : "The syllabus says “\(said)”. Give it a day to get a task for it." }
        if x.flag("noYear") { return "The syllabus gives no year\(said.isEmpty ? "" : " (“\(said)”)"). Check it." }
        return date < today ? "This day has gone by. Check the year." : nil
    }

    public func flag(_ part: String, _ x: Entry, today: String) -> String? { part == "deadlines" || part == "exams" ? Self.dateFlag(x, today: today) : nil }

    /// how many things to look at, over the whole form
    public func flagged(today: String) -> Int {
        (self["deadlines"] + self["exams"]).filter { $0.on && Self.dateFlag($0, today: today) != nil }.count + (weightSum.map { $0 == 100 ? 0 : 1 } ?? 0)
    }

    // MARK: an entry in words

    /// "Mon, Wed 09:30–10:20"
    public static func times(_ x: JSONValue) -> String {
        let week = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        let days = (x["days"]?.array ?? []).compactMap { $0.number.map(Int.init) }.filter { (1...7).contains($0) }.map { week[$0 - 1] }.joined(separator: ", ")
        let start = CourseMarks.text(x["start"]), end = CourseMarks.text(x["end"])
        return [days, start + (end.isEmpty ? "" : "–" + end)].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// "Wed 6 Oct 2027"
    public static func day(_ iso: String) -> String { Days.isIso(iso) ? "\(Days.label(iso)) \(iso.prefix(4))" : iso }

    /// An entry as its row says it: the thing itself, then the rest of what is known.
    public static func words(_ part: String, _ x: Entry) -> (main: String, rest: String) {
        func t(_ k: String) -> String { x.text(k) }
        func joined(_ l: [String]) -> String { l.filter { !$0.isEmpty }.joined(separator: " · ") }
        switch part {
        case "categories":
            let drop = Int(CourseMarks.number(x.v["drop"]) ?? 0)
            return (t("name"), joined([t("weight").isEmpty ? "no weight given" : t("weight") + "%", drop > 0 ? "lowest \(drop == 1 ? "" : "\(drop) ")dropped" : "", x.flag("final") ? "the final" : "", x.flag("extra") ? "extra credit" : ""]))
        case "scale": return (t("letter"), t("from").isEmpty ? "" : "from \(t("from"))%")
        case "exams": return (t("title"), joined([day(t("date")), t("start"), t("place")]))
        case "deadlines": return (t("title"), joined([day(t("date")), t("time").isEmpty ? "" : "by \(t("time"))", t("category")]))
        case "units": return ([t("code"), t("title")].filter { !$0.isEmpty }.joined(separator: ". "), t("when"))
        case "teachers": return (t("name").isEmpty ? t("email") : t("name"), joined([t("role"), t("name").isEmpty ? "" : t("email"), t("office")]))
        case "hours": return (t("when"), joined([t("place"), t("who")]))
        case "classes": return (times(x.v), joined([t("kind"), t("place")]))
        default: return (t("title"), t("text"))
        }
    }

    /// The form as it is made: the unticked left out.
    public var toMake: JSONValue {
        var out: [(String, JSONValue)] = facts.map { f in
            let v = f.value.trimmingCharacters(in: .whitespacesAndNewlines)
            return (f.key, .object([("v", v.isEmpty ? .null : .string(v)), ("page", f.page.map { .number(Double($0)) } ?? .null)]))
        }
        for p in Self.parts { out.append((p.key, .array(self[p.key].filter(\.on).map(\.v)))) }
        return .object(out)
    }

    /// "Made Calculus II: 2 deadlines and 2 exams in your tasks"
    public static func made(_ name: String, tasks: Int, exams: Int) -> String {
        func many(_ n: Int, _ one: String) -> String { n == 0 ? "" : "\(n) \(one)\(n == 1 ? "" : "s")" }
        let what = [many(tasks, "deadline"), many(exams, "exam")].filter { !$0.isEmpty }.joined(separator: " and ")
        return "Made \(name)" + (what.isEmpty ? "" : ": \(what) in your tasks")
    }
}

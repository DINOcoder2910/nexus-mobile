import Foundation

/// The question bank as rows of the one table (TableRules): every fact of a question a column, with the laptop's ids and choices
/// (BankTable.tsx), so a view of the Table look (views/question-bank.json) says the same on every device.
public enum BankTable {
    /// A question as its columns ask, read once from the bank's answer (bank.rs `bankQuestions`), so a sort of thousands reads no JSON.
    public struct Row: Identifiable, Equatable, Sendable {
        public let paper: String, q: String
        public var id: String { paper + "#" + q }
        public let mark: String?
        let title: String, type: String?, written: String?
        let units: [String], origin: [String], sources: [String], tags: [String]
        let marks: Double?, difficulty: Double?, minutes: Double?
        let markedOn: String?, wroteOn: String?, added: String?
        let command: String?, level: String?, paperNo: String?, year: String?, calculator: String?
        let example: Bool

        public init(_ v: JSONValue) {
            func some(_ v: JSONValue?) -> String? {
                if let n = v?.number { return JSONValue.format(n) }
                return v?.string.flatMap { $0.isEmpty ? nil : $0 }
            }
            func day(_ v: JSONValue?) -> String? { some(v).map { String($0.prefix(10)) } }
            func list(_ v: JSONValue?) -> [String] { v?.array?.compactMap(\.string) ?? [] }
            let facts = v["facts"]
            paper = v["paper"]?.string ?? ""
            q = v["q"]?.string ?? ""
            title = v["title"]?.string ?? ""
            type = some(v["type"])
            mark = some(v["mark"])
            written = some(v["written"])
            units = list(v["topics"])
            origin = list(v["origin"])
            // (an import may have written one source as a plain word)
            sources = facts?["source"]?.string.map { [$0] } ?? list(facts?["source"])
            tags = list(v["tags"])
            marks = v["marks"]?.number
            difficulty = v["difficulty"]?.number
            minutes = v["took"]?.number.flatMap { $0 > 0 ? ($0 / 6).rounded() / 10 : nil }
            markedOn = day(v["markedAt"])
            wroteOn = day(v["lastWritten"])
            added = day(v["added"])
            command = some(v["command"])
            level = some(v["level"]) ?? some(facts?["level"])
            paperNo = some(v["paperNo"]) ?? some(facts?["paper"])
            year = some(facts?["year"])
            calculator = some(v["gdc"])
            example = v["worked"]?.bool ?? false
        }
    }

    /// "3(a)(ii)"; in the second part of a PDF whose numbering starts over (key "P2 3a"), "Part 2 · 3(a)" (Bank.tsx `qName`).
    static func name(_ q: String) -> String {
        if q.first == "P", let gap = q.firstIndex(of: " ") {
            let n = q[q.index(after: q.startIndex)..<gap], rest = q[q.index(after: gap)...]
            if !n.isEmpty, n.allSatisfy({ $0.isASCII && $0.isNumber }), !rest.isEmpty { return "Part \(n) · \(one(String(rest)))" }
        }
        return one(q)
    }
    private static func one(_ q: String) -> String {
        if q.first == "c", q.count > 1, q.dropFirst().allSatisfy({ $0.isASCII && $0.isNumber }) { return "Question \(q.dropFirst())" }
        let digits = q.prefix { $0.isASCII && $0.isNumber }, rest = q.dropFirst(digits.count)
        guard !digits.isEmpty, let c = rest.first, ("a"..."h").contains(c) else { return q }
        return "\(digits)(\(c))\(rest.dropFirst())"
    }

    private static func capital(_ s: String?) -> String { s.map { $0.prefix(1).uppercased() + String($0.dropFirst()) } ?? "" }

    public static let marks = [TableOption("done", "Done", mark: "green"), TableOption("hard", "Hard", mark: "orange"), TableOption("review", "Review later")]

    /// The columns. `units` are the subject's in syllabus order, `papers` the papers' titles by path, `origins` where they are from by key.
    public static func columns(units: [TableOption], papers: [String: String], origins: [String: String]) -> [DataColumn<Row>] {
        typealias C = DataColumn<Row>
        func number(_ n: Double?) -> TableValue { n.map { .number($0) } ?? .none }
        let types = [TableOption("mcq", "Multiple choice"), TableOption("short", "Short answer"), TableOption("structured", "Structured"), TableOption("data", "Data-based")]
        let written = [TableOption("none", "Not yet"), TableOption("some", "Started"), TableOption("plenty", "Written")]
        let calculator = [TableOption("C", "Calculator"), TableOption("N", "No calculator")]
        let shown: [C] = [
            C("q", "Question", .text, width: 230) { .text(name($0.q)) },
            C("paper", "Paper", .choice, width: 260, label: { [papers[$0.paper] ?? $0.title] }) { .text($0.paper) },
            C("unit", "Units", .many, options: units, none: "No unit yet", width: 150, show: { $0.units.joined(separator: ", ") }) { .many($0.units) },
            C("type", "Type", .choice, options: types, none: "Not known", width: 140) { .text($0.type) },
            C("marks", "Marks", .number, none: "Not known", width: 84) { number($0.marks) },
            C("difficulty", "Difficulty", .number, none: "Not known", width: 100) { number($0.difficulty) },
            C("mark", "My mark", .choice, options: marks, none: "Not marked", width: 130) { .text($0.mark) },
            C("written", "Written", .choice, options: written, width: 110) { .text($0.written) },
            C("marked", "Marked on", .date, none: "Never", width: 116) { .text($0.markedOn) },
        ]
        let facts: [C] = [
            C("worked-on", "Last written", .date, none: "Never", hide: true, width: 116) { .text($0.wroteOn) },
            C("origin", "Where it's from", .many, none: "Not known", hide: true, width: 160, label: { r in r.origin.map { origins[$0] ?? $0 } }) { .many($0.origin) },
            C("source", "Source tags", .many, none: "None", hide: true, width: 150) { .many($0.sources) },
            C("command", "Command", .choice, none: "None", hide: true, width: 120, label: { [capital($0.command)] }) { .text($0.command) },
            C("level", "Level", .choice, none: "Not known", hide: true, width: 90) { .text($0.level) },
            C("paper-no", "Paper number", .choice, none: "Not known", hide: true, width: 120) { .text($0.paperNo) },
        ]
        let more: [C] = [
            C("year", "Year", .choice, none: "Not known", hide: true, width: 90) { .text($0.year) },
            C("calculator", "Calculator", .choice, options: calculator, none: "Not said", hide: true, width: 120) { .text($0.calculator) },
            C("tags", "Tags", .many, none: "No tags", hide: true, width: 140) { .many($0.tags) },
            C("example", "Worked example", .yesno, hide: true, width: 130) { .bool($0.example) },
            C("minutes", "Minutes taken", .number, none: "Not timed", hide: true, width: 120) { number($0.minutes) },
            C("added", "Added", .date, none: "Not known", hide: true, width: 110) { .text($0.added) },
        ]
        return shown + facts + more
    }

    public static let views: [(id: String, name: String, empty: String?, look: TableLook)] = [
        ("order", "In order", nil, TableLook(calc: ["marks": "sum"])),
        ("unit", "By unit", nil, TableLook(group: [TableGroup("unit")], calc: ["marks": "sum"])),
        ("left", "Still to do", "Every question here is done.",
         TableLook(filter: TableFilter(rules: [.one(TableCondition(col: "mark", op: "none", v: .list([.text("done")])))]), sort: [TableSort("difficulty")], calc: ["marks": "sum"])),
        ("paper", "By paper", nil, TableLook(group: [TableGroup("paper")], calc: ["marks": "sum"])),
    ]
}

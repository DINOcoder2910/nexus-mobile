import Foundation

/// One graded item with its course and period (Dec 26 2026; the laptop's Grades.tsx, page "grades"): a row of the one table. The column
/// ids, the choices' ids and the views are the laptop's: a saved view names them (views/grades.json).
public struct GradeRow: Identifiable, Equatable {
    public let id: String
    /// its course's and its period's own record, as the backend's `grades` answers them
    public let course: JSONValue, period: JSONValue
    /// as Schoology gave it, and as he says it is
    public let given: JSONValue, item: JSONValue

    public var title: String { item["title"]?.string ?? "" }
    public var periodName: String { period["name"]?.string ?? "" }
    public var category: String { item["category"]?.string ?? "" }
    public var due: String { item["due"]?.string ?? "" }
    public var comment: String { item["comment"]?.string ?? "" }
    public var notes: String { item["notes"]?.string ?? "" }
    public var hidden: Bool { Self.hidden(given) }
    public var fixed: Bool { Self.isNum(given["fixed"]) }

    public static func rows(_ courses: [JSONValue]) -> [GradeRow] {
        var out: [GradeRow] = []
        for co in courses {
            for p in co["periods"]?.array ?? [] {
                for i in p["items"]?.array ?? [] {
                    out.append(GradeRow(id: "\(text(co["id"]))|\(p["name"]?.string ?? "")|\(text(i["id"]))", course: co, period: p, given: i, item: own(i)))
                }
            }
        }
        return out
    }

    // MARK: what Schoology's words come to

    public static func text(_ v: JSONValue?) -> String {
        switch v {
        case .string(let s)?: return s
        case .number(let n)?: return n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n)
        default: return ""
        }
    }
    public static func isNum(_ v: JSONValue?) -> Bool { Double(text(v)) != nil }
    /// "34 / 40" from a score and what it was out of
    public static func score(_ i: JSONValue) -> String {
        guard isNum(i["score"]) else { return text(i["score"]) }
        return isNum(i["max"]) ? "\(text(i["score"])) / \(text(i["max"]))" : text(i["score"])
    }
    /// an IB-scale item: its grade is its score (6 of 7), shown once, as the grade
    public static func ibScale(_ i: JSONValue) -> Bool { !text(i["grade"]).isEmpty && text(i["grade"]) == text(i["score"]) }
    /// the grade as Schoology gave it ("6 / 7" for an IB-scale item), else the percentage from the score
    public static func grade(_ i: JSONValue) -> String {
        if ibScale(i) { return score(i) }
        if !text(i["grade"]).isEmpty { return text(i["grade"]) }
        return share(i).map { "\($0)%" } ?? ""
    }
    private static func share(_ i: JSONValue) -> Double? {
        guard let s = Double(text(i["score"])), let m = Double(text(i["max"])), m > 0 else { return nil }
        return (s / m * 1000).rounded() / 10
    }
    /// out of 100, whichever way it was graded
    public static func percent(_ i: JSONValue) -> Double? {
        let said = text(i["grade"]).trimmingCharacters(in: .whitespaces)
        if let end = said.firstIndex(of: "%"), let n = Double(said[..<end].trimmingCharacters(in: .whitespaces)) { return n }
        return share(i)
    }
    /// hidden by him (`hidden: true`): left out of the list until he looks at the hidden ones
    public static func hidden(_ i: JSONValue) -> Bool { i["hidden"]?.bool == true || text(i["hidden"]) == "true" }
    /// the item as he says it is: his `fixed` score in place of Schoology's (the laptop's `ownItem`)
    public static func own(_ i: JSONValue) -> JSONValue {
        guard isNum(i["fixed"]), case .object(var pairs) = i else { return i }
        let f = i["fixed"]!
        let ib = ibScale(i)
        pairs.removeAll { $0.0 == "score" || $0.0 == "grade" }
        pairs.append(("score", f))
        if ib { pairs.append(("grade", .string(text(f)))) }
        return .object(pairs)
    }

    // MARK: the table

    public static func columns(_ rows: [GradeRow], _ courses: [JSONValue]) -> [DataColumn<GradeRow>] {
        typealias C = DataColumn<GradeRow>
        func number(_ n: Double?) -> TableValue { n.map { .number($0) } ?? .none }
        func day(_ s: String) -> String? { let d = String(s.prefix(10)); return TableRules.isDay(d) ? d : nil }
        var seen = Set<String>()
        let periods: [TableOption] = rows.map(\.periodName).filter { seen.insert($0).inserted }.map { TableOption($0, $0) }
        let classes: [TableOption] = courses.map { TableOption(text($0["id"]), $0["name"]?.string ?? "Course") }
        return [
            C("title", "Graded item", .text, width: 300) { .text($0.title) },
            C("period", "Period", .choice, options: periods, width: 130) { .text($0.periodName) },
            C("category", "Kind", .choice, none: "No kind", width: 130) { .text($0.category) },
            C("due", "Date", .date, width: 120) { .text(day($0.due)) },
            C("score", "Score", .number, width: 100) { number(Double(text($0.item["score"]))) },
            C("percent", "Percent", .number, width: 100) { number(percent($0.item)) },
            C("notes", "Your notes", .text, width: 220) { .text($0.notes) },
            C("course", "Course", .choice, options: classes, hide: true, width: 150) { .text(text($0.course["id"])) },
            C("grade", "Grade", .text, hide: true, width: 90) { .text(grade($0.item)) },
            C("comment", "Teacher's comment", .text, hide: true, width: 280) { .text($0.comment) },
            C("status", "Status", .choice, hide: true, width: 120) { .text($0.item["status"]?.string) },
            C("copies", "Copies", .number, hide: true, width: 80) { .number(Double($0.item["files"]?.array?.count ?? 0)) },
            C("fixed", "Your fix", .yesno, hide: true, width: 90) { .bool($0.fixed) },
            C("hidden", "Hidden", .yesno, hide: true, width: 90) { .bool($0.hidden) },
        ]
    }

    /// Hidden only while something is.
    public static func views(_ rows: [GradeRow], courses: Int) -> [TablePageLook] {
        func rule(_ col: String, _ op: String) -> TableRule { .one(TableCondition(col: col, op: op)) }
        let shown = rule("hidden", "unchecked"), only = TableFilter(rules: [shown])
        let over = courses > 1 ? [TableGroup("course")] : []
        var out: [TablePageLook] = [
            (id: "period", name: "By period", look: TableLook(filter: only, group: over + [TableGroup("period")]), empty: nil),
            (id: "weakest", name: "Weakest first", look: TableLook(filter: TableFilter(rules: [shown, rule("percent", "filled")]), sort: [TableSort("percent")]), empty: nil),
            (id: "kind", name: "By kind", look: TableLook(filter: only, group: [TableGroup("category")], calc: ["percent": "average"]), empty: nil),
        ]
        if rows.contains(where: \.hidden) { out.append((id: "hidden", name: "Hidden", look: TableLook(filter: TableFilter(rules: [rule("hidden", "checked")])), empty: nil)) }
        return out
    }
}

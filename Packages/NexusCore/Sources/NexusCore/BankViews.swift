import Foundation

/// The question bank's saved views (`views/question-bank.json`, nexus docs/data-format.md "Table views"; the laptop's bankviews.ts): the
/// filters, the order and the look under a name. A filter of the bank's own is a rule on `bank:<its key>`, beside the rules of the Table
/// look, which knows only its columns. A view that filters on units, sources or papers names its subject (`bank:subject`) and is listed
/// only there. A filter this version doesn't know is left out on screen and stays in the file.
public enum BankViews {
    public static let page = "question-bank"
    public static let path = "views/question-bank.json"
    /// what stands there before the first view, so its Undo leaves a file every device can read
    public static let blank = "{\n  \"format\": \"nexus-views/1\",\n  \"views\": []\n}\n"
    /// the bank's filters and its order (`sort`), by the laptop's names (Bank.tsx NONE)
    public static let keys = ["find", "unit", "type", "command", "mark", "written", "difficulty", "origin", "level", "sort", "paperNo", "syllabus", "use", "worked",
                              "gdc", "ibdp", "markedBefore", "pace", "added", "addedFrom", "addedTo", "all", "match", "src", "marks", "or", "not"]
    static let mark = "bank:"
    static let subjectRule = "bank:subject"
    /// what one subject has and another hasn't
    static let itsOwn: Set<String> = ["unit", "origin", "src", "command", "paperNo"]

    private static func rules(_ v: JSONValue) -> [JSONValue] { v["filter"]?["rules"]?.array ?? [] }
    private static func isBank(_ r: JSONValue) -> Bool { r["col"]?.string?.hasPrefix(mark) ?? false }
    private static func key(_ r: JSONValue) -> String { String((r["col"]?.string ?? "").dropFirst(mark.count)) }
    private static func words(_ v: JSONValue) -> String {
        switch v {
        case .string(let s): return s
        case .number(let n): return JSONValue.format(n)
        default: return ""
        }
    }
    private static func rule(_ col: String, _ picks: [String]) -> JSONValue {
        .object([("col", .string(col)), ("op", .string("any")), ("v", .array(picks.map { JSONValue.string($0) }))])
    }

    // MARK: reading

    /// The views a subject has: its own and those that hold for every subject.
    public static func list(_ text: String?, subject: String) -> [TableSavedView] { TableViews.list(text).filter { inSubject($0.raw, subject) } }

    public static func isTable(_ v: JSONValue) -> Bool { v["layout"]?.string == "table" }

    public static func inSubject(_ v: JSONValue, _ id: String) -> Bool {
        rules(v).allSatisfy { r in
            guard r["col"]?.string == subjectRule else { return true }
            return (r["v"]?.array ?? []).contains(.string(id))
        }
    }

    /// The filters a view sets, by their keys, each list's choices joined by "|" as the bank has them.
    public static func filters(_ v: JSONValue) -> [String: String] {
        var out: [String: String] = [:]
        for r in rules(v) where isBank(r) && keys.contains(key(r)) {
            out[key(r)] = r["v"]?.array.map { l in l.map(words).joined(separator: "|") } ?? r["v"].map(words) ?? ""
        }
        return out
    }

    /// The view as the table knows it: only its own rules, and not how the bank is laid out.
    public static func table(_ v: JSONValue) -> JSONValue {
        let its = rules(v).filter { !isBank($0) }
        var filter: JSONValue?
        if its.count == 1, its[0]["rules"] != nil { filter = its[0] } else if !its.isEmpty { filter = .object([("join", .string("all")), ("rules", .array(its))]) }
        return .object((v.object ?? []).filter { $0.0 != "filter" && $0.0 != "layout" } + (filter.map { [("filter", $0)] } ?? []))
    }
    public static func tables(_ text: String?, subject: String) -> [TableSavedView] {
        list(text, subject: subject).map { TableSavedView(id: $0.id, name: $0.name, raw: table($0.raw), whole: $0.raw) }
    }

    // MARK: writing

    /// The file with this view in it, and the view's id. `look` is what the table shows; nil saves a view of the Cards. With the `id` of
    /// one that is there it takes the filters and the look given, and keeps what it says that this version doesn't know.
    public static func save(_ text: String?, id: String? = nil, name: String, filters: [String: String], subject: String, look: TableLook?,
                            known: [String: TableKind] = [:]) throws -> (text: String, id: String) {
        let got = try TableViews.put(text, id: id, name: name) { old in
            var bank: [JSONValue] = keys.compactMap { k in
                guard let v = filters[k], !v.isEmpty else { return nil }
                return rule(mark + k, v.split(separator: "|", omittingEmptySubsequences: false).map(String.init))
            }
            let others = old.map { rules($0).filter { r in isBank(r) && r["col"]?.string != subjectRule && !keys.contains(key(r)) } } ?? []
            let wasOne = !others.isEmpty && old.map { o in rules(o).contains { $0["col"]?.string == subjectRule } } == true
            if wasOne || itsOwn.contains(where: { !(filters[$0] ?? "").isEmpty }) { bank.insert(rule(subjectRule, [subject]), at: 0) }
            var part: JSONValue = look?.json() ?? .object([])
            if let look, let old { part = TableViews.keeping(table(old), in: look.json(), known) }
            return with(bank + others, part, table: look != nil)
        }
        return (got.text, got.view.id)
    }

    private static func with(_ bank: [JSONValue], _ part: JSONValue, table: Bool) -> JSONValue {
        var its = rules(part)
        if part["filter"]?["join"]?.string == "any", its.count > 1 { its = [.object([("join", .string("any")), ("rules", .array(its))])] }
        return part.setting("layout", .string(table ? "table" : "list")).setting("filter", .object([("join", .string("all")), ("rules", .array(bank + its))]))
    }
}

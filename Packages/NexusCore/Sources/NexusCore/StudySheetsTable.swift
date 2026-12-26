import Foundation

/// Practice sheets as rows of the one table (Dec 26 2026; the laptop's Sheets.tsx, page "sheets"). The column ids, the choices' ids and
/// the views are the laptop's: a saved view names them (views/sheets.json). Its "From" and "Filed" aren't here: the iPad's sheets don't
/// hold them.
extension StudySheets {
    /// `units`: the units' names by their code, for the filter's list and the headings.
    public static func columns(_ groups: [Group], units: [String: String]) -> [DataColumn<Sheet>] {
        typealias C = DataColumn<Sheet>
        func number(_ n: Int?) -> TableValue { n.map { .number(Double($0)) } ?? .none }
        func named(_ code: String) -> String { units[code].flatMap { $0.isEmpty ? nil : "\(code) \($0)" } ?? code }
        let folders: [TableOption] = groups.map { TableOption($0.path, $0.label) }
        let schemes: [TableOption] = [TableOption("with", "With markscheme", mark: "green"), TableOption("none", "No markscheme"), TableOption("only", "Markscheme only", mark: "orange")]
        let syllabus: [TableOption] = [TableOption("2025", "2025"), TableOption("pre-2025", "Before 2025")]
        return [
            C("title", "Sheet", .text, width: 330) { .text($0.title) },
            C("folder", "Unit folder", .choice, options: folders, none: "Not in a unit folder", width: 190) { .text($0.group?.path) },
            C("kind", "Kind", .choice, width: 150) { .text($0.kind) },
            C("ms", "Markscheme", .choice, options: schemes, width: 150) { .text($0.ms) },
            C("marks", "Marks", .number, width: 80) { number($0.marks) },
            C("files", "Files", .text, width: 250) { .text($0.files.map(\.name).joined(separator: ", ")) },
            C("units", "Units", .many, none: "No unit", hide: true, width: 130, label: { $0.codes.map(named) }) { .many($0.codes) },
            C("level", "Level", .choice, none: "Not said", hide: true, width: 90) { .text($0.level) },
            C("era", "Syllabus", .choice, options: syllabus, none: "Not marked", hide: true, width: 110) { s in .text(syllabus.contains { $0.id == s.era } ? s.era : nil) },
            C("pages", "Pages", .number, hide: true, width: 80) { number($0.pages) },
        ]
    }

    public static var views: [TablePageLook] {
        let without = TableFilter(rules: [.one(TableCondition(col: "ms", op: "any", v: .list([.text("none")])))])
        return [
            (id: "unit", name: "By unit", look: TableLook(group: [TableGroup("folder")]), empty: nil),
            (id: "title", name: "A to Z", look: TableLook(sort: [TableSort("title")]), empty: nil),
            (id: "marks", name: "Most marks", look: TableLook(sort: [TableSort("marks", desc: true)]), empty: nil),
            (id: "noms", name: "No markscheme", look: TableLook(filter: without), empty: "Every sheet has its markscheme."),
        ]
    }

    /// Find's words: anywhere in what the sheet is, its files and its units.
    public static func found(_ s: Sheet, _ q: String) -> Bool { !filter([s], Filter(q: q)).isEmpty }

    /// The filter with only this unit's sheets (a theme's: every unit of it the sheets carry), whichever unit it had before.
    public static func only(unit code: String, _ f: TableFilter, in sheets: [Sheet]) -> TableFilter {
        let among = isTheme(code) ? Set(sheets.flatMap(\.codes).filter { themeOf($0) == code }).subtracting([code]).sorted() : []
        var out = f
        out.rules.removeAll { if case .one(let c) = $0 { return c.col == "units" }; return false }
        return out.with(.one(TableCondition(col: "units", op: "any", v: .list(([code] + among).map { .text($0) }))))
    }
}

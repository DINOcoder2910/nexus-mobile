import XCTest
@testable import NexusCore

/// Every case of the laptop's `dev/shared/table-view.json` (its `about` says how to read it), and the file of saved views.
final class TableRulesTests: XCTestCase {
    typealias Row = JSONValue
    var doc: JSONValue!
    var columns: [DataColumn<Row>] = []
    var rows: [Row] = []

    override func setUpWithError() throws {
        let own = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("shared/table-view.json")
        let dir = ProcessInfo.processInfo.environment["NEXUS_TABLE_CASES"].map { URL(fileURLWithPath: $0) } ?? own // (the laptop's, before it is copied here)
        doc = try JSONValue.parse(String(contentsOf: dir, encoding: .utf8))
        rows = doc["rows"]?.array ?? []
        columns = (doc["columns"]?.array ?? []).map { c in
            let id = c["id"]?.string ?? "", kind = TableKind(rawValue: c["kind"]?.string ?? "")!
            let options = c["options"]?.array?.map { TableOption($0["id"]?.string ?? "", $0["name"]?.string ?? "", mark: $0["mark"]?.string) }
            var out = DataColumn<Row>(id, c["name"]?.string ?? "", kind, options: options, none: c["none"]?.string) { r in
                switch r[id] {
                case .string(let s): return .text(s)
                case .number(let n): return .number(n)
                case .bool(let b): return .bool(b)
                case .array(let a): return .many(a.compactMap(\.string))
                default: return .none
                }
            }
            if let l = c["label"]?.string { out.label = { r in r[l]?.string.map { [$0] } } }
            return out
        }
    }

    var ctx: TableContext<Row> { ctx(rows) }
    func ctx(_ rows: [Row]) -> TableContext<Row> {
        TableRules.ready(columns, rows, today: doc["today"]?.string ?? "") { iso in
            "\(Int(iso.suffix(2)) ?? 0) \(TableRules.months[(Int(iso.dropFirst(5).prefix(2)) ?? 1) - 1].prefix(3))"
        }
    }
    func cases(_ kind: String) -> [JSONValue] {
        let l = doc[kind]?.array ?? []
        XCTAssertFalse(l.isEmpty, kind)
        return l
    }
    func view(_ v: JSONValue?) -> TableLook { TableRules.clean(v, columns) }
    func id(_ r: Row) -> String { r["id"]?.string ?? "" }
    /// the same whatever the order of an object's keys
    func plain(_ v: JSONValue?) -> String {
        switch v {
        case .object(let o): return "{" + o.sorted { $0.0 < $1.0 }.map { "\($0.0):\(plain($0.1))" }.joined(separator: ",") + "}"
        case .array(let a): return "[" + a.map { plain($0) }.joined(separator: ",") + "]"
        default: return v?.text ?? "nothing"
        }
    }

    func testShows() {
        for c in cases("shows") {
            let name = c["name"]?.string ?? ""
            let some = c["rows"]?.array?.compactMap(\.string)
            let from = some.map { ids in ids.compactMap { x in rows.first { id($0) == x } } } ?? rows
            let ctx = ctx(from), got = TableRules.look(from, view(c["view"]), ctx, q: c["search"]?.string ?? "")
            func said(_ g: TableSection<Row>) -> JSONValue {
                var o: [(String, JSONValue)] = [("key", .string(g.key)), ("name", .string(g.name))]
                if let m = g.mark { o.append(("mark", .string(m))) }
                o.append(("count", .number(Double(g.rows.count))))
                if let k = g.kids { o.append(("kids", .array(k.map(said)))) } else { o.append(("rows", .array(g.rows.map { .string(id($0)) }))) }
                return .object(o)
            }
            var o: [(String, JSONValue)] = [("count", .number(Double(got.rows.count)))]
            if let g = got.groups { o.append(("groups", .array(g.map(said)))) } else { o.append(("rows", .array(got.rows.map { .string(id($0)) }))) }
            XCTAssertEqual(plain(.object(o)), plain(c["expect"]), name)
        }
    }

    func testLines() {
        for c in cases("lines") {
            let got: [JSONValue] = TableRules.look(rows, view(c["view"]), ctx).lines.map {
                switch $0 {
                case .heading(let g, let shut): return .string("\(shut ? "+" : "-") \(g.key)")
                case .row(let r, _): return .string(id(r))
                }
            }
            XCTAssertEqual(plain(.array(got)), plain(c["expect"]), c["name"]?.string ?? "")
        }
    }

    func testSums() throws {
        for c in cases("sums") {
            let some = c["rows"]?.array?.compactMap(\.string)
            let from = some.map { ids in ids.compactMap { want in rows.first { id($0) == want } } } ?? rows // (one named twice counts twice)
            let ctx = ctx(from), col = try XCTUnwrap(ctx.by[c["col"]?.string ?? ""])
            let got = TableRules.calculate(from, col, c["calc"]?.string, ctx)
            let said: JSONValue = got.map { .object([("words", .string($0.words)), ("value", .string($0.value))]) } ?? .null
            XCTAssertEqual(plain(said), plain(c["expect"]), c["name"]?.string ?? "")
        }
    }

    func testNumbers() {
        for c in cases("numbers") { XCTAssertEqual(TableRules.plainNumber(c["n"]?.number ?? .nan), c["expect"]?.string, c["name"]?.string ?? "") }
    }

    /// a value that doesn't fit its column: shown and found as words, empty to the filters
    func testWordsOfAMisfitAreShownAndFound() throws {
        let col = DataColumn<Row>("n", "Pages", .number, show: { $0["n"]?.string ?? "" }) { $0["n"]?.number.map { .number($0) } ?? .none }
        let row = Row.object([("n", .string("about 300"))]), ctx = TableRules.ready([col], [row], today: "2026-12-26") { $0 }
        XCTAssertEqual(TableRules.text(row, try XCTUnwrap(ctx.by["n"]), ctx), "about 300")
        XCTAssertEqual(TableRules.look([row], TableLook(cols: ["n"]), ctx, q: "about").rows.count, 1)
        XCTAssertEqual(TableRules.look([row], TableLook(filter: .init(rules: [.one(.init(col: "n", op: "filled"))])), ctx).rows.count, 0)
    }

    func rule(_ v: JSONValue?) -> TableRule? {
        guard let v else { return nil }
        // (a column that is gone stays here: cleaning would drop it)
        return TableRules.clean(.object([("filter", .object([("rules", .array([v]))]))])).filter.rules.first
    }

    func testChips() throws {
        for c in cases("chips") {
            let got = TableRules.words(try XCTUnwrap(rule(c["rule"])), ctx)
            XCTAssertEqual([got.0, got.1], c["expect"]?.array?.compactMap(\.string), c["name"]?.string ?? "")
        }
    }

    func testClean() {
        for c in cases("clean") {
            let got = c["columns"]?.bool == false ? TableRules.clean(c["view"]) : view(c["view"])
            XCTAssertEqual(plain(got.json(shut: true)), plain(c["expect"]), c["name"]?.string ?? "")
        }
    }

    func testHides() {
        for c in cases("hides") {
            let some = c["rows"]?.array?.compactMap(\.string)
            let from = some.map { ids in ids.compactMap { x in rows.first { id($0) == x } } } ?? rows
            let said: JSONValue
            switch TableRules.hiding(from, view(c["view"]), ctx(from), q: c["search"]?.string ?? "") {
            case .search: said = .object([("search", .bool(true))])
            case .rule(let r): said = .object([("rule", r.json)])
            case .all: said = .object([("all", .bool(true))])
            case nil: said = .null
            }
            XCTAssertEqual(plain(said), plain(c["expect"]), c["name"]?.string ?? "")
        }
    }

    func testSame() {
        for c in cases("same") { XCTAssertEqual(TableRules.same(view(c["a"]), view(c["b"])), c["expect"]?.bool, c["name"]?.string ?? "") }
    }

    func testDays() {
        for (n, day) in [(0, "1970-01-01"), (-1, "1969-12-31"), (11_016, "2000-02-29"), (20_813, "2026-12-26")] {
            XCTAssertEqual(TableRules.iso(n), day)
            XCTAssertEqual(TableRules.number(day), n)
        }
        XCTAssertFalse(TableRules.isDay("2026-02-29"))
        XCTAssertFalse(TableRules.isDay("2026-2-01"))
        XCTAssertEqual(TableRules.monday("2026-12-26"), "2026-12-21")
        XCTAssertEqual(TableRules.monday("2026-12-21"), "2026-12-21")
        XCTAssertEqual(TableRules.monday("1969-12-31"), "1969-12-29")
    }

    func testOneMoreCondition() {
        let a = TableRule.one(.init(col: "paid", op: "checked")), b = TableRule.one(.init(col: "what", op: "empty"))
        XCTAssertEqual(TableFilter().with(a), TableFilter(rules: [a]))
        XCTAssertEqual(TableFilter(rules: [a]).with(b), TableFilter(rules: [a, b]))
        XCTAssertEqual(TableFilter(any: true, rules: [a, b]).with(a), TableFilter(rules: [.group(TableFilter(any: true, rules: [a, b])), a]))
    }

    /// a thousand rows filtered, sorted by words and grouped, while he types
    func testAThousandRowsAreQuick() {
        let many: [Row] = (0..<1000).map { i in rows[i % rows.count].setting("what", .string("Row \(997 * i % 1000)")) }
        let v = TableLook(filter: .init(rules: [.one(.init(col: "hours", op: "filled"))]), sort: [.init("what")], group: [.init("due", by: "week")], cols: columns.map(\.id))
        let at = Date()
        XCTAssertGreaterThan(TableRules.look(many, v, ctx(many), q: "row").rows.count, 700)
        XCTAssertLessThan(Date().timeIntervalSince(at), 2)
    }

    // MARK: views/<page>.json, as the laptop's tableviews.rs tests it

    func testAViewIsSavedChangedWhereItStandsAndDropped() throws {
        let look = view(try JSONValue.parse(#"{"filter":{"join":"all","rules":[{"col":"state","op":"any","v":["late"]}]},"sort":[{"col":"due","dir":"asc"}],"shut":["x"]}"#))
        var (text, v) = try TableViews.save(nil, id: nil, name: " Late ones ", look: look)
        XCTAssertEqual(v.id, "my-late-ones")
        XCTAssertEqual(v.name, "Late ones")
        XCTAssertNil(v.raw["shut"], "which headings are closed is each device's own")
        XCTAssertTrue(TableRules.same(view(v.raw), look))
        (text, v) = try TableViews.save(text, id: nil, name: "Late ones", look: look)
        XCTAssertEqual(v.id, "my-late-ones-2")
        (text, v) = try TableViews.save(text, id: nil, name: "日本", look: look)
        XCTAssertEqual(v.id, "my-view")
        var other = look
        other.layout = "board"
        other.by = "state"
        text = try TableViews.save(text, id: "my-late-ones", name: "Late", look: other).text
        XCTAssertEqual(TableViews.list(text).map(\.name), ["Late", "Late ones", "日本"])
        XCTAssertEqual(TableViews.list(text)[0].raw["by"]?.string, "state")
        text = try TableViews.drop(TableViews.drop(text, id: "my-late-ones"), id: "my-late-ones")
        XCTAssertEqual(TableViews.list(text).count, 2)
        XCTAssertEqual(try JSONValue.parse(text)["format"]?.string, "nexus-views/1")
        XCTAssertThrowsError(try TableViews.save(text, id: nil, name: "  ", look: look))
    }

    func testWhatThisVersionDoesNotKnowStaysAndABrokenFileIsLeftAlone() throws {
        let file = "\u{feff}{\"format\":\"nexus-views/2\",\"pinned\":\"a\",\"views\":[{\"id\":\"a\",\"name\":\"A\",\"colour\":\"blue\",\"by\":\"who\"},{\"name\":\"no id\"}]}"
        XCTAssertEqual(TableViews.list(file).count, 1)
        let saved = try JSONValue.parse(TableViews.save(file, id: "a", name: "B", look: TableLook()).text)
        XCTAssertEqual(saved["format"]?.string, "nexus-views/2")
        XCTAssertEqual(saved["pinned"]?.string, "a")
        XCTAssertEqual(saved["views"]?.array?.count, 2)
        XCTAssertEqual(saved["views"]?.array?[0]["colour"]?.string, "blue")
        XCTAssertNil(saved["views"]?.array?[0]["by"])
        let renamed = try JSONValue.parse(TableViews.rename(file, id: "a", name: "C"))
        XCTAssertEqual(plain(renamed["views"]?.array?[0]), "{by:\"who\",colour:\"blue\",id:\"a\",name:\"C\"}")
        XCTAssertEqual(try TableViews.save("", id: nil, name: "C", look: TableLook()).view.id, "my-c", "a file Undo emptied takes a view again")
        XCTAssertEqual(TableViews.list("{ broken"), [])
        XCTAssertThrowsError(try TableViews.save("{ broken", id: nil, name: "C", look: TableLook()))
        XCTAssertThrowsError(try TableViews.drop("{ broken", id: "a"))
    }

    /// a view that speaks of columns only the laptop has: changed here, that part stays in the file
    func testAnotherDevicesColumnsStay() throws {
        let known = Dictionary(uniqueKeysWithValues: columns.map { ($0.id, $0.kind) })
        let file = #"{"views":[{"id":"a","name":"A","layout":"table","filter":{"join":"all","rules":[{"col":"cost","op":"gt","v":1},{"col":"paid","op":"checked"},{"join":"any","rules":[{"col":"cost","op":"lt","v":9},{"col":"what","op":"has","v":"x"}]}]},"sort":[{"col":"cost","dir":"asc"}],"group":[],"cols":["what","cost"],"calc":{"cost":"sum"}}]}"#
        let raw = try XCTUnwrap(TableViews.list(file).first).raw
        XCTAssertTrue(TableViews.hasUnknown(raw, known))
        var look = view(raw)
        XCTAssertEqual(look.filter.rules.count, 2)
        look.sort = [TableSort("due")]
        look.cols = ["what", "due"]
        let got = try TableViews.save(file, id: "a", name: "A", look: look, known: known).view.raw
        XCTAssertEqual(plain(got["cols"]), #"["what","due","cost"]"#)
        XCTAssertEqual(got["layout"]?.string, "table")
        XCTAssertEqual(got["calc"]?["cost"]?.string, "sum")
        XCTAssertEqual(got["sort"]?.array?.compactMap { $0["col"]?.string }, ["due", "cost"])
        XCTAssertEqual(got["filter"]?["rules"]?.array?.count, 3)
        XCTAssertEqual(got["filter"]?["rules"]?.array?[1]["rules"]?.array?.count, 2, "the group takes back the condition it couldn't show")
        XCTAssertFalse(TableViews.hasUnknown(look.json(), known))
    }

    func testPagesThatCanBe() {
        XCTAssertEqual(TableViews.path("ideas"), "views/ideas.json")
        for bad in ["tasks", "", "-a", "a/b", "Ideas", "con", "com1", "../x"] { XCTAssertNil(TableViews.path(bad), bad) }
    }
}

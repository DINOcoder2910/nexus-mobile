import XCTest
@testable import NexusCore

/// The question bank in the one table: its columns as the laptop has them, and views/question-bank.json read and written by the laptop's
/// rules (nexus bankviews.ts) without losing what this app doesn't know.
final class BankViewsTests: XCTestCase {
    /// a file as the laptop leaves it: a view of the table in one subject, one of the list for every subject
    private let laptop = """
    {"format": "nexus-views/1", "from": "later", "views": [
      {"id": "my-hard", "name": "Hard R1", "sort": [{"col": "difficulty", "dir": "desc"}], "cols": ["q", "marks", "newer"], "colour": "red", "layout": "table",
       "filter": {"join": "all", "rules": [{"col": "bank:subject", "op": "any", "v": ["chem"]}, {"col": "bank:unit", "op": "any", "v": ["R1.1", "R1.2"]},
         {"col": "bank:sort", "op": "any", "v": ["mixed"]}, {"col": "bank:mood", "op": "any", "v": ["calm"]},
         {"join": "any", "rules": [{"col": "marks", "op": "gt", "v": 3}, {"col": "mark", "op": "any", "v": ["hard"]}]}]}},
      {"id": "my-left", "name": "Not marked", "layout": "list", "filter": {"join": "all", "rules": [{"col": "bank:mark", "op": "any", "v": ["none"]}]}}
    ]}
    """
    private let columns = BankTable.columns(units: [TableOption("R1.1", "R1.1 Enthalpy")], papers: ["a.pdf": "Paper A"], origins: ["school": "School"])
    private var kinds: [String: TableKind] { Dictionary(columns.map { ($0.id, $0.kind) }, uniquingKeysWith: { $1 }) }
    private func view(_ text: String, _ id: String) throws -> JSONValue { try XCTUnwrap(TableViews.list(text).first { $0.id == id }).raw }

    func testALaptopsViewOpensWhole() throws {
        XCTAssertEqual(BankViews.list(laptop, subject: "chem").map(\.id), ["my-hard", "my-left"])
        XCTAssertEqual(BankViews.list(laptop, subject: "maths").map(\.id), ["my-left"], "another subject's units are listed here")
        let hard = try view(laptop, "my-hard"), left = try view(laptop, "my-left")
        XCTAssertTrue(BankViews.isTable(hard))
        XCTAssertFalse(BankViews.isTable(left))
        XCTAssertEqual(BankViews.filters(hard), ["unit": "R1.1|R1.2", "sort": "mixed"])
        XCTAssertEqual(BankViews.filters(left), ["mark": "none"])
        let look = TableRules.clean(BankViews.tables(laptop, subject: "chem")[0].raw, columns)
        XCTAssertTrue(look.filter.any)
        XCTAssertEqual(look.filter.rules.count, 2, "the table's own rules, without the bank's")
        XCTAssertEqual(look.sort, [TableSort("difficulty", desc: true)])
        XCTAssertNil(look.layout)
        XCTAssertEqual(BankViews.tables(laptop, subject: "chem")[0].whole.map(BankViews.filters), ["unit": "R1.1|R1.2", "sort": "mixed"], "the bank's own filters are there to compare with")
    }

    func testSavingAgainKeepsWhatThisAppDoesntKnow() throws {
        let look = TableRules.clean(BankViews.tables(laptop, subject: "chem")[0].raw, columns)
        let text = try BankViews.save(laptop, id: "my-hard", name: "Hard R1", filters: ["type": "mcq"], subject: "chem", look: look, known: kinds).text
        let v = try view(text, "my-hard"), doc = try JSONValue.parse(text)
        XCTAssertEqual(doc["from"]?.string, "later")
        XCTAssertEqual(v["colour"]?.string, "red")
        XCTAssertEqual(v["cols"]?.array?.compactMap(\.string), ["q", "marks", "newer"])
        XCTAssertEqual(v["filter"]?["rules"]?.array?.compactMap { $0["col"]?.string }, ["bank:subject", "bank:type", "bank:mood"])
        XCTAssertEqual(v["filter"]?["rules"]?.array?.last?["join"]?.string, "any", "either of two became both")
        XCTAssertEqual(BankViews.filters(v), ["type": "mcq"])
        XCTAssertEqual(TableRules.clean(BankViews.table(v), columns), look)
        XCTAssertEqual(try view(text, "my-left"), try view(laptop, "my-left"))
    }

    func testANewViewNamesItsSubjectOnlyWhenItMust() throws {
        let one = try BankViews.save(nil, name: "Structured", filters: ["type": "structured", "find": "", "sort": "unit"], subject: "chem", look: nil)
        XCTAssertEqual(one.id, "my-structured")
        let v = try view(one.text, one.id)
        XCTAssertEqual(v["layout"]?.string, "list")
        XCTAssertEqual(v["filter"]?["rules"]?.array?.compactMap { $0["col"]?.string }, ["bank:type", "bank:sort"])
        let two = try BankViews.save(BankViews.blank, name: "R1", filters: ["unit": "R1.1"], subject: "chem", look: TableLook())
        XCTAssertTrue(BankViews.isTable(try view(two.text, two.id)))
        XCTAssertEqual(BankViews.list(two.text, subject: "maths"), [])
        XCTAssertThrowsError(try BankViews.save("{ not json", name: "x", filters: [:], subject: "chem", look: nil))
        let gone = try TableViews.drop(TableViews.rename(two.text, id: two.id, name: "Heat"), id: "other")
        XCTAssertEqual(BankViews.list(gone, subject: "chem").map(\.name), ["Heat"])
    }

    func testColumnsSayWhatTheLaptopsDo() throws {
        XCTAssertEqual(columns.map(\.id), ["q", "paper", "unit", "type", "marks", "difficulty", "mark", "written", "marked", "worked-on", "origin", "source", "command", "level",
                                           "paper-no", "year", "calculator", "tags", "example", "minutes", "added"])
        let r = BankTable.Row(try JSONValue.parse("""
        {"paper": "a.pdf", "q": "3a(ii)", "title": "a", "topics": ["R1.1"], "type": "short", "marks": 4, "difficulty": 6.5, "mark": "hard", "markedAt": "2026-12-20T10:00:00Z",
         "written": "some", "origin": ["school"], "command": "explain", "level": null, "paperNo": null, "took": 95, "worked": null, "gdc": "N", "facts": {"level": "HL", "paper": "2", "year": 2025, "source": "Oxford"}}
        """))
        let ctx = TableRules.ready(columns, [r], today: "2026-12-26") { $0 }
        func says(_ id: String) throws -> String { TableRules.text(r, try XCTUnwrap(ctx.by[id]), ctx) }
        let want = ["q": "3(a)(ii)", "paper": "Paper A", "unit": "R1.1", "type": "Short answer", "marks": "4", "difficulty": "6.5", "mark": "Hard", "written": "Started", "marked": "2026-12-20",
                    "origin": "School", "source": "Oxford", "command": "Explain", "level": "HL", "paper-no": "2", "year": "2025", "calculator": "No calculator", "example": "", "minutes": "1.6", "added": ""]
        for (id, words) in want { XCTAssertEqual(try says(id), words, id) }
        XCTAssertEqual(ctx.by["unit"]?.option("R1.1")?.name, "R1.1 Enthalpy")
        XCTAssertEqual(BankTable.name("P2 3a"), "Part 2 · 3(a)")
        XCTAssertEqual(BankTable.name("c12"), "Question 12")
    }
}

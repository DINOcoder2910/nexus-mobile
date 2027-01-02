import XCTest
@testable import NexusCore

/// The columns look and what a new row starts with (TableColumns.swift), as nexus clients/shared/table/2 answers.
final class TableColumnsTests: XCTestCase {
    struct Row: Identifiable, Equatable { let id: String; var state: String?; var tags: [String] = []; var due = "" }
    let rows = [Row(id: "a", state: "doing", tags: ["x"], due: "2026-12-24"), Row(id: "b", state: nil), Row(id: "c", state: "doing", due: "2026-11-02"), Row(id: "d", state: "lost")]
    let columns: [DataColumn<Row>] = [
        DataColumn("title", "Title", .text) { .text($0.id) },
        DataColumn("state", "State", .choice, options: [TableOption("todo", "To do", mark: "grey"), TableOption("doing", "Doing", mark: "yellow")]) { .text($0.state) },
        DataColumn("tags", "Tags", .many, options: [TableOption("x", "X"), TableOption("y", "Y")]) { $0.tags.isEmpty ? .none : .many($0.tags) },
        DataColumn("due", "Due", .date) { $0.due.isEmpty ? .none : .text($0.due) },
        DataColumn("done", "Done", .yesno) { _ in .none },
    ]
    var ctx: TableContext<Row> { TableRules.ready(columns, rows, today: "2026-12-26") { $0 } }
    func said(_ v: [(String, JSONValue)]) -> String { JSONValue.object(v).text.filter { !$0.isWhitespace } }

    func testPlaces() {
        let all = TableRules.placed(rows, by: "state", all: true, ctx)!
        XCTAssertEqual(all.places.map(\.id), ["todo", "doing", ""])
        XCTAssertEqual(all.places.map { $0.rows.map(\.id) }, [[], ["a", "c"], ["b", "d"]], "a value that is no choice stands with none")
        XCTAssertEqual(all.places.last?.name, "No state")
        XCTAssertEqual(TableRules.placed(rows, by: "state", all: false, ctx)?.places.map(\.id), ["doing", ""])
        XCTAssertNil(TableRules.placed(rows, by: "gone", all: true, ctx))
        XCTAssertEqual(TableRules.placedBy(TableLook(by: "title"), columns, usual: "gone")?.id, "state")
    }

    func testStartValuesOfAFilterAndAColumn() {
        var look = TableLook()
        look.filter = TableFilter(rules: [.one(.init(col: "tags", op: "any", v: .list([.text("x")]))), .one(.init(col: "done", op: "checked")), .one(.init(col: "due", op: "today")),
                                          .one(.init(col: "state", op: "any", v: .list([.text("todo"), .text("doing")])))])
        XCTAssertEqual(said(TableRules.startValues(look, ctx, place: ("state", "doing"))), #"{"tags":["x"],"done":true,"due":"2026-12-26","state":"doing"}"#)
        XCTAssertEqual(said(TableRules.startValues(TableLook(), ctx, place: ("state", ""))), #"{"state":null}"#)
        look.filter.any = true
        XCTAssertTrue(TableRules.startValues(look, ctx).isEmpty, "any of several leaves it open")
    }

    func testStartValuesUnderHeadings() {
        func start(_ group: [TableGroup], _ name: String...) -> String {
            let look = TableLook(group: group)
            var under: [TableSection<Row>] = [], at = TableRules.grouped(rows, group, ctx)
            for n in name { let g = at!.first { $0.name == n }!; under.append(g); at = g.kids }
            return said(TableRules.startValues(look, ctx, under: under))
        }
        XCTAssertEqual(start([TableGroup("state"), TableGroup("due", by: "week")], "Doing", "This week"), #"{"due":"2026-12-26","state":"doing"}"#)
        XCTAssertEqual(start([TableGroup("due", by: "month")], "November 2026"), #"{"due":"2026-11-01"}"#)
        XCTAssertEqual(start([TableGroup("tags")], "X"), #"{"tags":["x"]}"#)
        XCTAssertEqual(start([TableGroup("tags")], "No tags"), #"{"tags":[]}"#)
    }

    func testACardTakenOutComesBackWithTheSameUndo() throws {
        let steps = CardUndoStep.read(try JSONValue.parse(#"{"path":"brain/a.md","text":"---\nid: a\n---\nHi"}"#))
        XCTAssertEqual(steps.map(\.path), ["brain/a.md"])
        let told = JSONValue.object(CardUndoStep.command(steps).args)
        XCTAssertEqual(told["undo"]?.array?.first?["now"], .null)
        XCTAssertEqual(told["undo"]?.array?.first?["text"]?.string, "---\nid: a\n---\nHi")
        XCTAssertTrue(CardUndoStep.read(try JSONValue.parse(#"{"path":"brain/a.md"}"#)).isEmpty)
        var lib = CardLibrary(try JSONValue.parse(CardLibraryTests.answer))
        lib.show(CardCommand("brainRemove", [("id", .string("a1"))]))
        XCTAssertFalse(lib.cards.contains { $0.id == "a1" })
    }
}

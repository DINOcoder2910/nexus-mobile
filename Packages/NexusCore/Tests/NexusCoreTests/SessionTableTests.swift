import XCTest
@testable import NexusCore

/// Every session and the Browser's history in the one table: what their columns say, and the views they open with.
final class SessionTableTests: XCTestCase {
    func testSessions() throws {
        let study = TimeLog.Entry(task: "study:physics", start: "2026-12-20T10:00:00Z", end: "2026-12-20T11:30:00Z", path: "a", device: "laptop")
        let run = TimeLog.Entry(task: "t1", start: "2026-12-21T10:00:00Z", path: "a", device: "ipad", goal: 25)
        let rows = [SessionTable.Row(study, title: "Physics", subject: "physics"), SessionTable.Row(run, title: "Essay", subject: nil)]
        let columns = SessionTable.columns(subjects: [TableOption("physics", "Physics HL")])
        XCTAssertEqual(columns.map(\.id), ["title", "subject", "on", "from", "to", "hours", "note", "task", "focus", "device"])
        let ctx = TableRules.ready(columns, rows, today: "2026-12-26") { $0 }
        func says(_ id: String, _ i: Int) throws -> String { TableRules.text(rows[i], try XCTUnwrap(ctx.by[id]), ctx) }
        XCTAssertEqual(columns.first { $0.id == "hours" }?.get(rows[0]), .number(1.5))
        XCTAssertEqual(try says("hours", 0), "1h 30m")
        XCTAssertEqual(try says("hours", 1), "running")
        XCTAssertEqual(TableRules.calculate([rows[0], rows[0]], try XCTUnwrap(ctx.by["hours"]), "sum", ctx)?.value, "3h", "added up as time, not 3")
        XCTAssertEqual(try says("subject", 0), "Physics HL")
        XCTAssertEqual(try says("task", 0), "Physics")
        XCTAssertEqual(columns.first { $0.id == "task" }?.get(rows[0]), .text("study:physics\nPhysics"))
        XCTAssertEqual(try says("focus", 1), "Yes")
    }

    func testThisMonthIsTheWholeMonth() throws {
        let month = try XCTUnwrap(SessionTable.views(today: "2026-02-10").first { $0.id == "month" }).look
        XCTAssertEqual(month.filter.rules, [.one(TableCondition(col: "on", op: "between", v: .list([.text("2026-02-01"), .text("2026-02-28")])))])
    }

    func testHistory() {
        let v = [("https://www.rsc.org/a", "A"), ("https://khanacademy.org/b", ""), ("https://www.rsc.org/c", "C")].enumerated().map {
            HistoryTable.Row(WebHistory.Visit(url: $1.0, title: $1.1, at: Int64(1_790_000_000_000 + $0 * 60_000)))
        }
        let ctx = TableRules.ready(HistoryTable.columns, v, today: "2026-12-26") { $0 }
        let newest = TableRules.look(v, HistoryTable.views[0].look, ctx)
        XCTAssertEqual(newest.rows.map(\.visit.title), ["C", "", "A"])
        XCTAssertEqual(TableRules.text(v[1], ctx.by["page"]!, ctx), "https://khanacademy.org/b", "a page without a title goes by its address")
        XCTAssertEqual(TableRules.look(v, HistoryTable.views[1].look, ctx).groups?.map(\.rows.count).sorted(), [1, 2])
    }
}

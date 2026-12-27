import XCTest
@testable import NexusCore

/// Tasks in the one table: its columns as the laptop has them, and views/tasks.json read and written without losing what this app
/// doesn't know (the laptop's rules, nexus taskviews.rs).
final class TaskTableTests: XCTestCase {
    private let today = "2026-12-26"

    private func task(_ id: String, _ make: (inout NexusTask) -> Void = { _ in }) -> NexusTask {
        var t = NexusTask(id: id, title: id, file: "inbox.yaml", workstream: nil)
        make(&t)
        return t
    }

    func testColumnsSayWhatTheLaptopsDo() throws {
        var s = Snapshot(root: URL(fileURLWithPath: "/tmp"))
        var lab = task("lab") { $0.est = "1h30m"; $0.due = "2026-12-20"; $0.tags = ["lab"]; $0.children = ["a", "b"] }
        lab.plan = [PlanEntry(day: "2026-12-21"), PlanEntry(day: "2026-12-28", time: "16:00")]
        let a = task("a") { $0.done = true; $0.doneOn = "2026-12-25"; $0.parent = "lab" }, b = task("b") { $0.waitingOn = "Ms Rao"; $0.parent = "lab" }
        for t in [lab, a, b] { s.tasks[t.id] = t }
        let rows = [lab, a, b].map { TaskTable.Row($0, in: s, today: today) }
        let columns = TaskTable.columns(rows, places: [], today: today)
        XCTAssertEqual(columns.map(\.id), ["title", "ws", "due", "plan", "est", "star", "tags", "status", "wait", "every", "added", "done", "when", "sometime", "spent", "steps", "parent", "by"])
        func of(_ id: String, _ i: Int) throws -> TableValue { try XCTUnwrap(columns.first { $0.id == id }).get(rows[i]) }
        XCTAssertEqual(try of("ws", 0), .text("inbox"))
        XCTAssertEqual(try of("plan", 0), .text("2026-12-28"))
        XCTAssertEqual(try of("est", 0), .number(1.5))
        XCTAssertEqual(try of("when", 0), .text("late"))
        XCTAssertEqual(try of("steps", 0), .number(1))
        XCTAssertEqual(try of("status", 1), .text("done"))
        XCTAssertEqual(try of("status", 2), .text("waiting"))
        XCTAssertEqual(try of("parent", 2), .text("lab"))
        let ctx = TableRules.ready(columns, rows, today: today) { $0 }
        XCTAssertEqual(TableRules.calculate(rows, try XCTUnwrap(ctx.by["est"]), "max", ctx)?.value, "1h 30m", "hours are said as time")
        let long = try XCTUnwrap(TaskTable.views.first { $0.id == "long" }).look
        XCTAssertEqual(TableRules.look(rows, long, ctx).rows.first?.id, "lab")
    }

    func testHoursTrackedCountWhatIsUnderATask() throws {
        var s = Snapshot(root: URL(fileURLWithPath: "/tmp"))
        let lab = task("lab") { $0.children = ["a"] }, a = task("a") { $0.parent = "lab"; $0.children = ["deep"] }
        for t in [lab, a, task("deep") { $0.parent = "a" }, task("none")] { s.tasks[t.id] = t }
        let log = [
            TimeLog.Entry(task: "lab", start: "2026-12-24T10:00:00Z", end: "2026-12-24T11:00:00Z"),
            TimeLog.Entry(task: "deep", start: "2026-12-24T12:00:00Z", end: "2026-12-24T12:20:00Z"),
            TimeLog.Entry(task: "none", start: "2026-12-24T12:00:00Z", end: "2026-12-24T12:00:40Z"),
        ]
        let spent = TimeLog.byTask(log), rows = ["lab", "a", "none"].compactMap { s.tasks[$0] }.map { TaskTable.Row($0, in: s, today: today, spent: spent) }
        let ctx = TableRules.ready(TaskTable.columns(rows, places: [], today: today), rows, today: today) { $0 }
        let c = try XCTUnwrap(ctx.by["spent"])
        XCTAssertEqual(rows.map(c.col.get), [.number(1.33), .number(0.33), .none])
        XCTAssertEqual(rows.map { TableRules.text($0, c, ctx) }, ["1h 20m", "20m", ""])
        XCTAssertTrue(c.col.hide, "it is picked in Columns, as on the laptop")
    }

    private let laptop = """
    {"later": 1, "views": [
      {"name": "Cards one", "lens": "deadlines", "view": "cards", "group": "when", "ws": ["physics"], "tags": [], "colour": "red"},
      {"name": "Biggest", "id": "Big", "lens": "all", "view": "table", "group": "none", "ws": [], "tags": [],
       "table": {"sort": [{"col": "est", "dir": "desc"}], "cols": ["title", "spent"], "calc": {"spent": "sum"}, "wide": true}},
      {"name": "Bank", "lens": "soon"}
    ]}
    """

    func testAViewOfTheTableIsRead() throws {
        let l = TaskViewsFile.list(laptop)
        XCTAssertEqual(l.map(\.id), ["Cards one", "Big"], "the one with a lens this app doesn't have is left out")
        XCTAssertEqual(l[1].view, "table")
        let look = TableRules.clean(TaskViewsFile.tables(l)[1].raw, kinds: ["title": .text, "est": .number])
        XCTAssertEqual(look.sort, [TableSort("est", desc: true)])
        XCTAssertNil(l[0].table)
    }

    func testSavingKeepsWhatThisAppDoesNotKnow() throws {
        let now = TaskView(name: "", lens: .deadlines, view: "table", group: "when", ws: ["physics"], tags: [], short: false)
        let known: [String: TableKind] = ["title": .text, "est": .number, "ws": .choice]
        let r = try TaskViewsFile.updateTable(laptop, id: "Big", now, look: TableLook(group: [TableGroup("ws")], cols: ["title", "est"]), known: known)
        let doc = try JSONValue.parse(r.text), v = try XCTUnwrap(doc["views"]?.array?[1])
        XCTAssertEqual(doc["later"], .number(1))
        XCTAssertEqual(doc["views"]?.array?.count, 3, "a view this app can't show stays in the file")
        XCTAssertEqual(doc["views"]?.array?[0]["colour"]?.string, "red")
        XCTAssertEqual(v["name"]?.string, "Biggest")
        XCTAssertEqual(v["id"]?.string, "Big")
        XCTAssertEqual(v["lens"]?.string, "deadlines", "saving again takes what is listed now")
        XCTAssertEqual(v["table"]?["group"]?.array?.first?["col"]?.string, "ws")
        XCTAssertEqual(v["table"]?["cols"]?.array?.compactMap(\.string), ["title", "est", "spent"], "the laptop's own column stays")
        XCTAssertEqual(v["table"]?["calc"]?["spent"]?.string, "sum")
        XCTAssertEqual(v["table"]?["wide"]?.bool, true)
    }

    func testNewRenamedReplacedAndForgotten() throws {
        let now = TaskView(name: "Deep work", lens: .all, view: "table", group: "none", ws: [], tags: [], short: false)
        let first = try TaskViewsFile.saveTable(TaskViewsFile.blank, now, look: TableLook(sort: [TableSort("est")]))
        XCTAssertEqual(first.id, "Deep work")
        XCTAssertThrowsError(try TaskViewsFile.saveTable(first.text, now, look: TableLook()), "a name in use is never written over")
        let renamed = try TaskViewsFile.rename(first.text, id: "Deep work", name: "Long ones")
        XCTAssertEqual(TaskViewsFile.list(renamed).map { [$0.id, $0.name] }, [["Deep work", "Long ones"]])
        XCTAssertNotNil(TaskViewsFile.list(renamed)[0].table, "the name only")
        // a new view under the first name goes by another id
        let two = try TaskViewsFile.saveTable(renamed, now, look: TableLook())
        XCTAssertEqual(two.id, "Deep work 2")
        XCTAssertEqual(try TaskViewsFile.list(TaskViewsFile.drop(two.text, id: "Deep work")).map(\.name), ["Deep work"])
        // the same name from the Cards replaces it where it stands, and its table goes
        var cards = now
        cards.view = "cards"
        let over = try TaskViewsFile.list(TaskViewsFile.save(two.text, cards).text)
        XCTAssertEqual(over.map(\.view), ["table", "cards"])
        XCTAssertNil(over[1].table)
    }

    func testABrokenFileIsNeverWrittenOver() {
        let now = TaskView(name: "x", lens: .all, view: "cards", group: "none", ws: [], tags: [], short: false)
        for text in ["", "{\"views\": [", "{\"views\": 3}"] {
            XCTAssertTrue(TaskViewsFile.list(text).isEmpty)
            XCTAssertThrowsError(try TaskViewsFile.save(text, now))
            XCTAssertThrowsError(try TaskViewsFile.drop(text, id: "x"))
        }
        XCTAssertNoThrow(try TaskViewsFile.save(nil, now))
    }
}

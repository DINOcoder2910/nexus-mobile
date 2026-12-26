import XCTest
@testable import NexusCore

/// A subject's grades as rows of the one table, as the laptop's Grades.tsx has them.
final class GradesTableTests: XCTestCase {
    func testColumnsAndViews() throws {
        let v = try JSONValue.parse(#"""
        {"courses":[{"id":12,"name":"Economics","periods":[
          {"name":"Semester 1","items":[
            {"id":1,"title":"Essay","category":"Test","due":"2026-10-02","score":34,"max":40,"notes":"Define first"},
            {"id":2,"title":"Quiz","category":"Quiz","score":6,"max":7,"grade":"6"},
            {"id":3,"title":"Wrong one","score":2,"max":10,"hidden":true}]},
          {"name":"Semester 2","items":[
            {"id":4,"title":"Mock","category":"Test","due":"soon","score":10,"max":20,"fixed":"15","files":["a.pdf"]},
            {"id":5,"title":"Said","grade":"62.5 %"},
            {"id":6,"title":"Not marked"}]}]}]}
        """#)
        let courses = v["courses"]?.array ?? [], rows = GradeRow.rows(courses), columns = GradeRow.columns(rows, courses)
        XCTAssertEqual(rows.map(\.id).first, "12|Semester 1|1")
        XCTAssertEqual(columns.map(\.id), ["title", "period", "category", "due", "score", "percent", "notes", "course", "grade", "comment", "status", "copies", "fixed", "hidden"])
        XCTAssertEqual(rows.map { GradeRow.percent($0.item) }, [85, 85.7, 20, 75, 62.5, nil])
        XCTAssertEqual(rows.map { GradeRow.grade($0.item) }, ["85.0%", "6 / 7", "20.0%", "75.0%", "62.5 %", ""])
        let due = columns.first { $0.id == "due" }
        XCTAssertEqual(rows.map { due?.get($0) }.prefix(4), [.text("2026-10-02"), TableValue.none, TableValue.none, TableValue.none])
        let ctx = TableRules.ready(columns, rows, today: "2026-12-26") { $0 }
        var shown: [String: TableShown<GradeRow>] = [:]
        for v in GradeRow.views(rows, courses: 1) {
            XCTAssertEqual(TableRules.clean(v.look.json(), columns).filter, v.look.filter, v.name)
            shown[v.id] = TableRules.look(rows, v.look, ctx)
        }
        XCTAssertEqual(shown["period"]?.groups?.map(\.name), ["Semester 1", "Semester 2"])
        XCTAssertEqual(shown["period"]?.rows.count, 5, "a hidden one is listed")
        XCTAssertEqual(shown["weakest"]?.rows.map(\.title), ["Said", "Mock", "Essay", "Quiz"])
        XCTAssertEqual(shown["kind"]?.groups?.last?.name, "No kind")
        XCTAssertEqual(shown["hidden"]?.rows.map(\.title), ["Wrong one"])
        XCTAssertEqual(GradeRow.views(rows.filter { !$0.hidden }, courses: 2).map(\.id), ["period", "weakest", "kind"])
        XCTAssertEqual(GradeRow.views(rows, courses: 2).first?.look.group.map(\.col), ["course", "period"])
    }
}

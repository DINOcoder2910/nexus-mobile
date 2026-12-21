import XCTest
@testable import NexusCore

/// Tasks' saved views as the laptop's backend keeps them (views/tasks.json, nexus taskviews.rs): the laptop's lens names both ways,
/// and what taskViewSave is sent reads back the same.
final class TaskViewsTests: XCTestCase {
    func testLaptopLensNamesBothWays() {
        for l in Planning.Lens.allCases { XCTAssertEqual(Planning.Lens(laptopId: l.laptopId), l) }
        XCTAssertEqual(Planning.Lens.noDate.laptopId, "nodate")
        XCTAssertNil(Planning.Lens(laptopId: "unplanned"), "the Planner bank's lenses aren't Tasks'")
    }

    func testAViewReadsBackWhatItSends() throws {
        let v = TaskView(name: "Catch up", lens: .slipped, view: "list", group: "subject", ws: ["physics"], tags: ["lab"], short: true)
        let answer = JSONValue.object([("views", .array([v.json, .object([("name", .string("Bank")), ("lens", .string("soon"))])]))])
        XCTAssertEqual(TaskView.list(answer), [v], "a lens this app doesn't have is left out")
        let plain = try XCTUnwrap(TaskView(.object([("name", .string("All of it"))])))
        XCTAssertEqual(plain.lens, .all)
        XCTAssertEqual(plain.view, "cards")
        XCTAssertFalse(plain.short)
    }

    /// By day (the laptop's group "when", Dec 20 2026) reads back; a grouping this app doesn't know reads as none.
    func testByDayGroupingReadsBack() throws {
        let v = TaskView(name: "This week", lens: .all, view: "list", group: "when", ws: [], tags: [], short: false)
        XCTAssertEqual(TaskView(v.json)?.group, "when")
        let odd = try XCTUnwrap(TaskView(.object([("name", .string("Odd")), ("group", .string("tag"))])))
        XCTAssertEqual(odd.group, "none")
    }

    /// What a view hides (Dec 21 2026) goes out and reads back; a view hiding nothing sends no hide keys.
    func testWhatAViewHidesReadsBack() throws {
        let v = TaskView(name: "No college", lens: .all, view: "cards", group: "none", ws: [], tags: [], short: false, hideWs: ["columbia", "inbox"], hideTags: ["admin"])
        let back = try XCTUnwrap(TaskView(v.json))
        XCTAssertEqual(back.hideWs, ["columbia", "inbox"])
        XCTAssertEqual(back.hideTags, ["admin"])
        XCTAssertEqual(back, v)
        let plain = TaskView(name: "Plain", lens: .all, view: "cards", group: "none", ws: [], tags: [], short: false)
        XCTAssertNil(plain.json["hideWs"], "nothing hidden, no key")
        XCTAssertEqual(TaskView(plain.json)?.hideTags, [])
    }
}

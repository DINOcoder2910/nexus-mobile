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
}

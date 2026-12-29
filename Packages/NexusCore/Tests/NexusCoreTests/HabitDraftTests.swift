import XCTest
@testable import NexusCore

final class HabitDraftTests: XCTestCase {
    private let water = HabitBoard.Habit(id: "water", name: "Drink water", kind: "count", goal: 6, unit: "glasses")

    private func sent(_ d: HabitDraft, _ key: String) -> JSONValue? { JSONValue.object(d.args)[key] }

    func testSaveWaitsForAChange() {
        var d = HabitDraft(water)
        XCTAssertFalse(d.canSave)
        d.goal = 8
        XCTAssertTrue(d.canSave)
        XCTAssertEqual(sent(d, "id"), .string("water"))
        XCTAssertEqual(sent(d, "goal"), .number(8))
        XCTAssertEqual(sent(d, "unit"), .string("glasses"))
        d.goal = 6
        d.name = "Drink water "
        XCTAssertFalse(d.canSave, "a space at the end is no change")
        d.name = " "
        XCTAssertFalse(d.canSave)
    }

    func testCountedAnotherWayAndBack() {
        var d = HabitDraft(water)
        d.count(as: "minutes")
        XCTAssertEqual(d.goal, 20)
        XCTAssertEqual(sent(d, "unit"), .string(""))
        XCTAssertTrue(d.canSave)
        d.count(as: "count")
        XCTAssertEqual(d.goal, 6)
        XCTAssertFalse(d.canSave)
    }

    func testHowOften() {
        var d = HabitDraft(HabitBoard.Habit(id: "a", name: "A", days: "wed, mon"))
        XCTAssertEqual(d.often, .days)
        XCTAssertFalse(d.canSave)
        XCTAssertEqual(sent(d, "days"), .string("mon,wed"))
        d.days = []
        XCTAssertFalse(d.canSave, "some days, and none picked")
        d.often = .week
        XCTAssertTrue(d.canSave)
        XCTAssertEqual(sent(d, "week"), .number(3))
        XCTAssertEqual(sent(d, "days"), .string(""))
        XCTAssertEqual(HabitDraft(HabitBoard.Habit(id: "a", name: "A", perWeek: true, weekPer: 4)).week, 4)
    }

    func testANewOne() {
        var d = HabitDraft()
        XCTAssertFalse(d.canSave)
        d.name = "Read"
        XCTAssertTrue(d.canSave)
        XCTAssertNil(sent(d, "id"))
        d.count(as: "count")
        d.goal = 0
        XCTAssertEqual(sent(d, "goal"), .number(8), "no goal typed is the usual one")
    }
}

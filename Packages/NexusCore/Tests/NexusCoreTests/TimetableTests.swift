import XCTest
@testable import NexusCore

/// The school timetable as the laptop reads it (nexus desktop/backend/src/cal/timetable.rs's tests): the data folder's
/// timetable.json, its term, days off and a two-week timetable's Week A and Week B.
final class TimetableTests: XCTestCase {
    func testATwoWeekTimetableAlternatesFromAWeekA() throws {
        // Wed 2 Dec is in a week A: Mon 30 Nov – Sun 6 Dec A, 7–13 B, 14–20 A
        let t = try XCTUnwrap(Timetable.parse("""
        {"aWeek": "2026-12-02", "slots": [
          {"days": [1], "start": "08:00", "end": "09:00", "title": "Art", "week": 1},
          {"days": [1], "start": "08:00", "end": "09:00", "title": "Music", "week": 2},
          {"days": [1], "start": "10:00", "end": "11:00", "title": "Maths"}]}
        """))
        XCTAssertEqual(["2026-11-30", "2026-12-06", "2026-12-07", "2026-12-14", "2026-11-23"].map(t.weekOf), [1, 1, 2, 1, 2])
        XCTAssertEqual(t.periods(from: "2026-11-30", through: "2026-12-14").map { "\($0.day) \($0.slot.title)" },
                       ["2026-11-30 Art", "2026-11-30 Maths", "2026-12-07 Music", "2026-12-07 Maths", "2026-12-14 Art", "2026-12-14 Maths"])
    }

    func testTheTermAndDaysOff() throws {
        let t = try XCTUnwrap(Timetable.parse("""
        {"from": "2026-12-01", "to": "2026-12-11", "off": ["2026-12-09"], "slots": [{"days": [3], "start": "08:00", "end": "09:10", "title": "Chemistry HL", "place": "Lab 2"}]}
        """))
        XCTAssertEqual(t.periods(from: "2026-11-01", through: "2026-12-31").map(\.day), ["2026-12-02"])
        XCTAssertEqual(t.slots.first?.place, "Lab 2")
        XCTAssertNil(Timetable.parse("{\"slots\": []}"))
        XCTAssertNil(Timetable.parse(nil))
    }
}

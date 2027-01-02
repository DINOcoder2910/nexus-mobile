import XCTest
@testable import NexusCore

final class TaskFactsTests: XCTestCase {
    func testAnEmptyTaskKeepsTheRareOnesUnderMore() {
        let r = TaskFactLine.rare(has: [], open: nil, more: false)
        XCTAssertEqual(r.said, [])
        XCTAssertEqual(r.rest, [.wait, .ask, .sometime, .event, .tags, .someday])
    }

    func testWhatTheFileHasIsALine() {
        let r = TaskFactLine.rare(has: [.tags, .from, .wait, .remind], open: nil, more: true)
        XCTAssertEqual(r.said, [.wait, .remind, .tags, .from])
        XCTAssertEqual(r.rest, [.ask, .sometime, .event, .someday])
    }

    /// Its last tag taken off: the line stays while its editor is open. Opened under More it stays under More.
    func testTheOneBeingEmptiedStays() {
        XCTAssertEqual(TaskFactLine.rare(has: [], open: .tags, more: false).said, [.tags])
        XCTAssertEqual(TaskFactLine.rare(has: [], open: .tags, more: true).said, [])
        XCTAssertEqual(TaskFactLine.rare(has: [], open: .due, more: false).said, [])
    }

    func testWords() {
        XCTAssertEqual(TaskFactWords.longDate("2026-11-27"), "Friday 27 November")
        XCTAssertEqual(TaskFactWords.longDate("soon"), "soon")
        XCTAssertEqual(TaskFactWords.away("2026-11-27", today: "2026-11-21"), "in 6 days")
        XCTAssertEqual(TaskFactWords.away("2026-11-22", today: "2026-11-21"), "tomorrow")
        XCTAssertEqual(TaskFactWords.away("2026-11-20", today: "2026-11-21"), "1 day late")
    }
}

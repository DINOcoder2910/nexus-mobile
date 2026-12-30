import XCTest
@testable import NexusCore

/// What the iPhone's Today and Tasks decide without drawing.
final class PhoneTodayTests: XCTestCase {
    func testHours() {
        XCTAssertEqual(PhoneToday.hours("8:30am", "9:45am"), "8:30 – 9:45am")
        XCTAssertEqual(PhoneToday.hours("11:30am", "1pm"), "11:30am – 1pm")
        XCTAssertEqual(PhoneToday.hours("8:30am", nil), "8:30am")
    }

    func testWords() {
        XCTAssertEqual(PhoneToday.study(cards: 18, practice: 0), "18 cards")
        XCTAssertEqual(PhoneToday.study(cards: 1, practice: 2), "1 card, 2 to practise")
        XCTAssertEqual(PhoneToday.study(cards: 0, practice: 1), "1 to practise")
        XCTAssertEqual(PhoneToday.tomorrow("Wed", things: 0), "Wed, nothing yet")
        XCTAssertEqual(PhoneToday.tomorrow("Wed", things: 3), "Wed, 3 things")
    }

    func testTasksLine() {
        let days = PhoneToday.days(late: 1, today: 2, week: 2)
        XCTAssertEqual(days, "1 late, 2 today, 2 this week")
        XCTAssertNil(PhoneToday.days(late: 0, today: 0, week: 0))
        XCTAssertEqual(PhoneToday.line(days: days, pairs: 0), "1 late, 2 today, 2 this week")
        XCTAssertEqual(PhoneToday.line(days: "2 today", pairs: 1), "2 today · 2 look the same")
        XCTAssertEqual(PhoneToday.line(days: nil, pairs: 1), "2 look like the same task")
        XCTAssertNil(PhoneToday.line(days: nil, pairs: 0))
    }

    func testWhatStartsOpen() {
        XCTAssertTrue(PhoneToday.startsOpen(group: "when-late", all: true, alone: false))
        XCTAssertFalse(PhoneToday.startsOpen(group: "when-none", all: true, alone: false))
        // the No date tab, and a list with nothing else in it, would open on nothing
        XCTAssertTrue(PhoneToday.startsOpen(group: "when-none", all: false, alone: false))
        XCTAssertTrue(PhoneToday.startsOpen(group: "when-later", all: true, alone: true))
    }
}

import XCTest
@testable import NexusCore

/// The Calendar's one-line lede and its problem cards (the laptop's Calendar.tsx since round 5): the worst problem first, each
/// with its button, and no lede while a card speaks.
final class CalendarWordsTests: XCTestCase {
    func testTheWorstProblemFirst() {
        XCTAssertEqual(CalendarWords.problem(canRead: false, notAsked: true, calendars: 0, shown: 0), .notAsked)
        XCTAssertEqual(CalendarWords.problem(canRead: false, notAsked: false, calendars: 3, shown: 3), .noAccess)
        XCTAssertEqual(CalendarWords.problem(canRead: true, notAsked: false, calendars: 0, shown: 0), .noCalendars)
        XCTAssertEqual(CalendarWords.problem(canRead: true, notAsked: false, calendars: 3, shown: 0), .allHidden)
        XCTAssertNil(CalendarWords.problem(canRead: true, notAsked: false, calendars: 3, shown: 1))
    }

    func testEachCardHasItsButton() {
        XCTAssertEqual(CalendarWords.card(.notAsked, device: "iPad").button, "Allow access")
        XCTAssertEqual(CalendarWords.card(.noAccess, device: "iPad").button, "Open Settings")
        XCTAssertEqual(CalendarWords.card(.noCalendars, device: "iPhone").title, "No calendars on this iPhone yet")
        XCTAssertEqual(CalendarWords.card(.allHidden, device: "iPad").button, "Show them all")
        XCTAssertTrue(CalendarWords.card(.notAsked, device: "iPhone").detail.hasPrefix("Nexus shows the calendars on this iPhone."))
    }

    func testTheLedeIsOneLine() {
        XCTAssertEqual(CalendarWords.lede(todayEvents: 3, hidden: 0, problem: nil), "3 events today.")
        XCTAssertEqual(CalendarWords.lede(todayEvents: 1, hidden: 0, problem: nil), "1 event today.")
        XCTAssertEqual(CalendarWords.lede(todayEvents: 0, hidden: 0, problem: nil), "Nothing on today.")
        XCTAssertEqual(CalendarWords.lede(todayEvents: 2, hidden: 1, problem: nil), "2 events today · 1 calendar switched off.")
        XCTAssertNil(CalendarWords.lede(todayEvents: 2, hidden: 0, problem: .noAccess), "the card speaks instead")
        for p in [CalendarWords.Problem.notAsked, .noAccess, .noCalendars, .allHidden] {
            XCTAssertFalse(CalendarWords.card(p, device: "iPad").title.contains("\n"))
        }
    }
}

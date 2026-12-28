import XCTest
@testable import NexusCore

final class DayPutTests: XCTestCase {
    let today = "2026-12-28" // a Monday

    func testWhichButtonHoldsIt() {
        XCTAssertEqual(DayPut.day(today).choice(today: today), .today)
        XCTAssertEqual(DayPut.day("2026-12-29").choice(today: today), .tomorrow)
        XCTAssertEqual(DayPut.day("2026-12-30").choice(today: today), .pick)
        XCTAssertEqual(DayPut.none.choice(today: today), .pick)
        XCTAssertEqual(DayPut.stay.choice(today: today), .pick)
    }

    func testPickSaysTheDay() {
        XCTAssertEqual(DayPut.day(today).pickWords(today: today), "Pick")
        XCTAssertEqual(DayPut.day("2026-12-31").pickWords(today: today), "Thu")
        XCTAssertEqual(DayPut.day("2027-01-14").pickWords(today: today), TaskSpot.dayMonth("2027-01-14"))
        XCTAssertEqual(DayPut.none.pickWords(today: today), "No day")
        XCTAssertEqual(DayPut.stay.pickWords(today: today), "Waits")
    }

    func testTheDaysOnOffer() {
        let two = DayPut.days(today: today)
        XCTAssertEqual(two.map(\.day), ["2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02", "2027-01-03", "2027-01-04"])
        XCTAssertEqual(two.first?.words, "Wed 30")
        XCTAssertEqual(DayPut.days(today: today, from: 0).prefix(2).map(\.words), ["Today", "Tomorrow"])
    }
}

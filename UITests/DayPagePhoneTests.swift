// covers: Sources/Cards/Day*.swift, Sources/Common/TestHooks+DayPage.swift, Sources/Boards/{SideBySide,BoardPanes}.swift, Sources/Cards/CardChips.swift, NC/DayPageWords.swift
import XCTest

/// A day's page on the iPhone (TestHooks+DayPage.swift), and as a sheet over a board. Screenshots "day-page-phone-…".
final class DayPagePhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("the iPhone's page") }
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
    func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    func press(_ id: String, _ why: String) {
        let e = app.buttons[id].firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: 12), why)
        e.tap()
    }
    func open(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestDayPage"] + more
        app.launch()
    }

    func testPageAndWhatTheDayHolds() {
        open()
        XCTAssertTrue(app.webViews["day-words"].firstMatch.waitForExistence(timeout: 40), "the day's page didn't open")
        XCTAssertTrue(boxHolds("better", in: "day-words", app), "his words aren't in the box")
        XCTAssertTrue(any("day-checkin").waitForExistence(timeout: 12), "the evening's check-in isn't under them")
        shot("day-page-phone-light")
        press("day-month-open", "no month")
        XCTAssertTrue(any("day-month").waitForExistence(timeout: 8), "the month didn't open")
        shot("day-page-phone-month")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'day-cell-' AND selected == true")).firstMatch.tap()
        let card = app.buttons["day-card"].firstMatch
        for _ in 0..<6 where !card.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.35)))
        }
        XCTAssertTrue(card.isHittable, "the card kept today isn't under the words")
        shot("day-page-phone-held")
        card.tap()
        XCTAssertTrue(any("card-title").waitForExistence(timeout: 12), "the card didn't open")
    }

    func testDark() {
        open(["-NexusTestDark"])
        XCTAssertTrue(app.webViews["day-words"].firstMatch.waitForExistence(timeout: 40), "the day's page didn't open")
        XCTAssertTrue(boxHolds("better", in: "day-words", app), "his words aren't in the box")
        shot("day-page-phone-dark")
    }

    func testFromTodayAndTheCalendar() {
        open(["-NexusTestDayStay"])
        press("today-more", "Today has no ⋯")
        press("today-day-page", "Today's ⋯ has no way to its page")
        XCTAssertTrue(app.webViews["day-words"].firstMatch.waitForExistence(timeout: 20), "Today's page didn't open")
        press("day-more", "the page has no ⋯")
        press("day-calendar", "⋯ has no Open in the Calendar")
        press("cal-more", "the Calendar didn't open")
        press("calendar-day-page", "the Calendar's ⋯ has no day's page")
        XCTAssertTrue(app.webViews["day-words"].firstMatch.waitForExistence(timeout: 20), "the Calendar didn't open the day's page")
    }

    func testOverABoard() {
        open(["-NexusTestCardBoard"])
        press("board-more", "the board didn't open")
        press("board-day-page", "⋯ has no Today's page")
        XCTAssertTrue(app.webViews["day-words"].firstMatch.waitForExistence(timeout: 20), "the page didn't open over the board")
        writeWords(" Beside", in: "day-words", app)
        shot("day-page-phone-over-board")
        press("pane-close", "the sheet has no close button")
        press("board-more", "the board isn't under it")
        press("board-day-page", "⋯ has no Today's page")
        XCTAssertTrue(boxHolds("Beside", in: "day-words", app), "closing the sheet lost the words")
    }
}

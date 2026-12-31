// covers: Sources/Cards/Day*.swift, Sources/Common/TestHooks+DayPage.swift, Sources/Boards/{SideBySide,BoardPanes}.swift, Sources/Cards/CardChips.swift, NC/DayPageWords.swift
import XCTest

/// A day's page on the iPad (TestHooks+DayPage.swift), alone and beside a board. Screenshots "day-page-pad-…".
final class DayPageTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("the iPad's page") }
        XCUIDevice.shared.orientation = .landscapeLeft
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
    func title(_ days: Int) -> String {
        let f = DateFormatter()
        f.dateFormat = "d MMMM"
        // (Nexus's day ends at 4 in the morning)
        return f.string(from: Date().addingTimeInterval(Double(days) * 86400 - 4 * 3600))
    }
    func shows(_ days: Int, _ why: String) {
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == 'day-title' AND label BEGINSWITH %@", title(days))).firstMatch.waitForExistence(timeout: 12), why)
    }

    func testWhatTheDayHolds() {
        open()
        XCTAssertTrue(app.webViews["day-words"].firstMatch.waitForExistence(timeout: 40), "the day's page didn't open")
        shows(0, "it isn't today's")
        for part in ["day-checkin", "day-part-events", "day-part-done", "day-part-cards", "day-part-recordings"] {
            XCTAssertTrue(any(part).waitForExistence(timeout: 15), "no \(part)")
        }
        XCTAssertTrue(boxHolds("better", in: "day-words", app), "his words aren't in the box")
        shot("day-page-pad-light")
        // the kept card opens its own page, and Back comes back
        press("day-card", "the card kept today isn't there")
        XCTAssertTrue(any("card-title").waitForExistence(timeout: 12), "the card didn't open")
        app.navigationBars.buttons.matching(NSPredicate(format: "label == 'Day' OR label == 'Back'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["day-prev"].firstMatch.waitForExistence(timeout: 12), "Back didn't come back to the day")
    }

    func testDark() {
        open(["-NexusTestDark"])
        XCTAssertTrue(any("day-part-cards").waitForExistence(timeout: 40), "the day's page didn't open")
        XCTAssertTrue(boxHolds("better", in: "day-words", app), "his words aren't in the box")
        shot("day-page-pad-dark")
    }

    /// Typed words are there after another day, and the check-in is word for word what it was.
    func testTypingKeepsTheCheckIn() {
        open()
        XCTAssertTrue(app.webViews["day-words"].firstMatch.waitForExistence(timeout: 40), "the day's page didn't open")
        press("day-checkin-open", "the check-in doesn't open whole")
        let said = any("day-checkin-words").label
        XCTAssertTrue(said.contains("the redox set is done") && said.contains("Mood: calm") && said.contains("the lab went well"), "the check-in reads: \(said)")
        XCTAssertFalse(said.contains("second trial"), "his page is in the check-in")
        writeWords(" Zinc wins", in: "day-words", app)
        // straight on to the day before: nothing typed is lost
        press("day-prev", "no arrow to the day before")
        shows(-1, "the arrow didn't go to yesterday")
        XCTAssertTrue(any("day-checkin").waitForExistence(timeout: 12), "yesterday's check-in isn't there")
        XCTAssertFalse(any("day-part-done").exists, "a part with nothing is shown")
        press("day-today", "no Today")
        shows(0, "Today didn't go to today")
        XCTAssertTrue(boxHolds("wins", in: "day-words", app), "the typed words are gone")
        press("day-checkin-open", "the check-in doesn't open whole again")
        XCTAssertEqual(any("day-checkin-words").label, said, "typing changed the check-in")
        shot("day-page-pad-typed")
    }

    /// A date chip in his words is that day's page, as on the laptop.
    func testADateChip() {
        open()
        let page = app.webViews["day-words"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 40), "the day's page didn't open")
        let f = DateFormatter()
        f.dateFormat = "EEE d MMM"
        let day = f.string(from: Date().addingTimeInterval(-28 * 3600))
        let chip = page.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", day)).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 12), "no chip for \(day)")
        chip.tap()
        shows(-1, "the chip didn't open yesterday's page")
    }

    func testMonth() {
        open()
        XCTAssertTrue(app.webViews["day-words"].firstMatch.waitForExistence(timeout: 40), "the day's page didn't open")
        if !any("day-month").exists { press("day-month-open", "no month") }
        XCTAssertTrue(any("day-month").waitForExistence(timeout: 8), "the month isn't there")
        let third = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'day-cell-' AND label == %@", title(-2) + ", has a page")).firstMatch
        XCTAssertTrue(third.waitForExistence(timeout: 8), "a day with a page isn't marked")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'day-cell-' AND label == %@", title(-1) + ", has a page")).firstMatch.exists, "a day with only a check-in is marked")
        third.tap()
        shows(-2, "the month didn't go to the day")
        XCTAssertTrue(boxHolds("Kuhn", in: "day-words", app), "that day's words aren't there")
    }

    func besideABoard(_ dark: Bool) {
        open(["-NexusTestCardBoard"] + (dark ? ["-NexusTestDark"] : []))
        press("board-more", "the board didn't open")
        press("board-day-page", "⋯ has no Today's page beside")
        XCTAssertTrue(app.webViews["day-words"].firstMatch.waitForExistence(timeout: 20), "the page isn't beside the board")
        XCTAssertTrue(boxHolds("better", in: "day-words", app), "his words aren't in the pane")
        XCTAssertTrue(any("board-card").exists, "the board is gone") // (its narrow bar has no ⋯: that is in the Draw menu)
        if !dark {
            writeWords(" Beside", in: "day-words", app)
            shot("day-page-pad-beside-board-light")
            XCTAssertTrue(app.buttons["day-more"].firstMatch.isHittable, "the page has no ⋯ in the pane")
            press("pane-close", "the pane has no close button")
            press("board-more", "the board has no ⋯")
            press("board-day-page", "⋯ has no Today's page beside")
            XCTAssertTrue(boxHolds("Beside", in: "day-words", app), "closing the pane lost the words")
        } else { shot("day-page-pad-beside-board-dark") }
    }
    func testBesideABoard() { besideABoard(false) }
    func testBesideABoardDark() { besideABoard(true) }

    func testFromTodayAndTheCalendar() {
        open(["-NexusTestDayStay"])
        press("today-more", "Today has no ⋯")
        press("today-day-page", "Today's ⋯ has no way to its page")
        XCTAssertTrue(app.webViews["day-words"].firstMatch.waitForExistence(timeout: 20), "Today's page didn't open")
        press("day-more", "the page has no ⋯")
        press("day-calendar", "⋯ has no Open in the Calendar")
        press("cal-more", "the Calendar didn't open")
        press("calendar-day-page", "the Calendar's menu has no day's page")
        shows(0, "the Calendar didn't open the day's page")
    }
}

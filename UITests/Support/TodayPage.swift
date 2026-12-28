import XCTest

/// Today as redrawn (Sources/Screens/TodayView.swift), for every test that presses something on it: what the other places want is a line
/// of buttons, Also today, each opening its list there; the day's hours are at the side, or behind The day in the bar.
extension XCTestCase {
    func todayPage(_ app: XCUIApplication) -> XCUIElement { app.scrollViews["today-page"].firstMatch }

    /// Brings `e` into sight on Today's page.
    @discardableResult
    func slideToday(to e: XCUIElement, in app: XCUIApplication, tries: Int = 12) -> Bool {
        for _ in 0..<tries where !(e.exists && e.isHittable) { todayPage(app).swipeUp(velocity: .slow) }
        return e.exists && e.isHittable
    }

    /// One of Also today's lists is open: `learn`, `cards`, `study`, `replies`, `habits`, `wins`, `others`, `sometime`, `working`, `since`.
    func openAlso(_ key: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons["also-" + key].firstMatch
        _ = button.waitForExistence(timeout: 20)
        XCTAssertTrue(slideToday(to: button, in: app), "Also today has no \(key)", file: file, line: line)
        if !button.isSelected { button.tap(); usleep(600_000) }
        XCTAssertTrue(app.descendants(matching: .any)["also-open"].firstMatch.waitForExistence(timeout: 5), "\(key) didn't open its list", file: file, line: line)
    }

    /// The day's hours are up: at the side already, else from the bar's The day. Gives their column.
    @discardableResult
    func openTheDay(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let side = app.scrollViews["today-side"].firstMatch
        if !side.waitForExistence(timeout: 3) {
            let day = app.buttons["today-day"].firstMatch
            XCTAssertTrue(day.waitForExistence(timeout: 8), "no The day in the bar, and no day at the side", file: file, line: line)
            day.tap()
        }
        XCTAssertTrue(side.waitForExistence(timeout: 8), "the day's hours aren't up", file: file, line: line)
        return side
    }

    /// Puts the day's sheet away, where it is one.
    func closeTheDay(in app: XCUIApplication) {
        let done = app.navigationBars.buttons["Done"].firstMatch
        if app.buttons["today-day"].firstMatch.exists && done.exists { done.tap(); sleep(1) }
    }
}

// covers: Sources/Kit/PhonePage.swift, Sources/Calendar/{CalendarPhone,CalendarView,CalendarGrids,OpenTime}.swift, NC/PhonePage.swift
import XCTest

/// The iPhone's Calendar of Dec 30 2026: the date in the bar, the week as a strip, everything without a time behind one line that stays
/// as he left it, the hours down to the screen's end under a tab bar that steps aside with the +. On `-NexusTestStretches` with a
/// holiday (`-NexusTestAllDay`). Screenshots "phone-declutter-…".
final class CalendarDeclutterPhoneTests: XCTestCase {
    private var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
    }

    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    private func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = "phone-declutter-" + name
        a.lifetime = .keepAlways
        add(a)
    }

    private func open(dark: Bool) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString] + (dark ? ["-NexusTestDark"] : []) + ["-NexusTestStretches", "-NexusTestAllDay", "-NexusTestFoot"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
        let tab = app.tabBars.buttons["Calendar"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15), "no Calendar tab")
        tab.tap()
        view("Day")
    }

    private func view(_ name: String) {
        let menu = el("calendar-view")
        XCTAssertTrue(menu.waitForExistence(timeout: 15), "the Calendar didn't open")
        let pick = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != 'calendar-view'", name)).firstMatch
        menu.tap()
        if !pick.waitForExistence(timeout: 4) { menu.tap() }
        XCTAssertTrue(pick.waitForExistence(timeout: 5), "no \(name) in the view menu")
        pick.tap()
        sleep(2)
    }

    private var hours: XCUIElement? {
        app.scrollViews.allElementsBoundByIndex.first { $0.frame.height > 300 }
    }

    private func checkPlus() {
        let plus = app.buttons["New event"].firstMatch
        XCTAssertTrue(plus.waitForExistence(timeout: 5) && plus.isHittable, "the + can't be pressed")
    }

    func testLight() {
        open(dark: false)
        XCTAssertTrue(el("line-allday").waitForExistence(timeout: 12), "no line for the holiday and what he works on")
        shot("shut-light")
    }

    func testTheDay() throws {
        open(dark: true)
        let line = el("line-allday")
        XCTAssertTrue(line.waitForExistence(timeout: 12), "no line for the holiday and what he works on")
        XCTAssertEqual(line.value as? String, "Closed", "the line starts open")
        XCTAssertTrue(line.label.contains("Winter Holiday"), "the line doesn't name the holiday: \(line.label)")
        let grid = try XCTUnwrap(hours, "no hours")
        let screen = app.windows.firstMatch.frame.height
        XCTAssertLessThan(grid.frame.minY, screen * 0.4, "the hours start too low")
        checkPlus()
        shot("shut")

        line.tap()
        XCTAssertTrue(el("cal-allday").waitForExistence(timeout: 5), "the holiday isn't under the line")
        XCTAssertTrue(el("stretch-row").exists && el("stretch-add").isHittable, "what he works on isn't under the line")
        shot("opened")
        app.tabBars.buttons["Today"].tap()
        sleep(1)
        app.tabBars.buttons["Calendar"].tap()
        XCTAssertTrue(el("line-allday").waitForExistence(timeout: 10))
        XCTAssertEqual(el("line-allday").value as? String, "Open", "the line didn't stay as it was left")
        el("line-allday").tap()
        XCTAssertTrue(el("stretch-row").waitForNonExistence(timeout: 5), "the line didn't shut")

        let bar = app.tabBars.firstMatch.frame.minY
        let late = el("cal-fold-late")
        for _ in 0..<5 { hours?.swipeUp() }
        sleep(1)
        XCTAssertTrue(late.exists, "the late hours' row isn't there")
        XCTAssertLessThanOrEqual(late.frame.maxY, bar, "the last row stays under the tab bar")
        checkPlus()
        shot("scrolled")
        // the + beside the shrunken bar makes an event too
        app.buttons["New event"].firstMatch.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "the + did nothing")
        cancel.tap()
        app.footBack()
        XCTAssertTrue(app.tabBars.buttons["Go"].isHittable, "scrolling up didn't bring the tabs back")

        let days = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'week-day-'"))
        XCTAssertEqual(days.count, 7, "the strip isn't a week")
        let other = days.element(boundBy: days.element(boundBy: 0).isSelected ? 1 : 0)
        other.tap()
        XCTAssertTrue(other.isSelected, "the day pressed isn't picked")
        XCTAssertTrue(app.navigationBars.buttons["Today"].waitForExistence(timeout: 5), "nothing leads back to today")
        shot("other-day")
        let first = days.element(boundBy: 0).identifier
        days.element(boundBy: 5).press(forDuration: 0.05, thenDragTo: days.element(boundBy: 1))
        sleep(1)
        XCTAssertNotEqual(days.element(boundBy: 0).identifier, first, "a swipe on the strip didn't go to the next week")
        app.navigationBars.buttons["Today"].tap()
    }

    func testTheOtherViews() {
        open(dark: true)
        for (name, picture) in [("3 days", "3days"), ("Week", "week"), ("Month", "month"), ("Agenda", "agenda")] {
            view(name)
            checkPlus()
            shot(picture)
        }
        let fold = el("fold-working")
        XCTAssertTrue(fold.waitForExistence(timeout: 8), "the list has no Working on")
        XCTAssertEqual(fold.value as? String, "Closed")
        fold.tap()
        XCTAssertTrue(el("working-on-row").waitForExistence(timeout: 5), "Working on didn't open")
        shot("agenda-working")
        view("3 days")
        app.openAllDayLine()
        shot("3days-opened")
    }
}

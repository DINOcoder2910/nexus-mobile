// covers: Sources/Kit/PhonePage.swift, Sources/Calendar/{CalendarPhone,CalendarView,CalendarGrids,OpenTime,Stretches}.swift, NC/PhonePage.swift
import XCTest

/// The iPhone's Calendar of Dec 30 2026: the date in the bar, its views in a row under it, the week as a strip, two bars for what
/// has no time with the rest behind a chevron that stays as he left it, the open time lit, the hours down to the screen's end under a tab bar that steps aside with the +. On `-NexusTestStretches` with a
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
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString] + (dark ? ["-NexusTestDark"] : []) + ["-NexusTestStretches", "-NexusTestAllDay", "-NexusTestFoot", "-NexusTestNavTrace"]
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
        let pick = el("calendar-view").buttons[name].firstMatch
        XCTAssertTrue(pick.waitForExistence(timeout: 15), "no \(name) in the row of views")
        pick.tap()
        sleep(2)
        XCTAssertTrue(pick.isSelected, "\(name) isn't picked")
    }

    private var hours: XCUIElement? {
        app.scrollViews.allElementsBoundByIndex.first { $0.frame.height > 300 }
    }

    /// What the foot heeded (PhoneFootState.note), into the log, for a failure's why.
    private func trace(_ at: String) {
        let t = el("nav-trace")
        print("UISTEP foot \(at): " + (t.exists ? t.label : "(none)"))
    }

    private func checkPlus() {
        let plus = app.buttons["New event"].firstMatch
        XCTAssertTrue(plus.waitForExistence(timeout: 5) && plus.isHittable, "the + can't be pressed")
    }

    /// The whole tab bar, and the + clear of it.
    private func checkBar(_ when: String) {
        let bar = app.tabBars.firstMatch, plus = app.buttons["New event"].firstMatch
        XCTAssertTrue(app.tabBars.buttons["Go"].waitForExistence(timeout: 5) && app.tabBars.buttons["Go"].isHittable, "Go can't be pressed \(when)")
        XCTAssertFalse(app.buttons["phone-tabs-back"].exists, "the button for the tab bar stands beside the bar \(when)")
        XCTAssertTrue(plus.waitForExistence(timeout: 5) && plus.isHittable, "the + can't be pressed \(when)")
        XCTAssertFalse(plus.frame.intersects(bar.frame), "the + \(plus.frame) lies on the tab bar \(bar.frame) \(when)")
    }

    /// The bar gone, its button and the + on one low line.
    private func checkLow() {
        let bar = app.tabBars.firstMatch, back = app.buttons["phone-tabs-back"].firstMatch, plus = app.buttons["New event"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5) && back.isHittable, "no button for the tab bar after scrolling down")
        XCTAssertFalse(bar.exists && bar.isHittable, "the tab bar is still there after scrolling down")
        XCTAssertTrue(plus.exists && plus.isHittable, "the + can't be pressed after scrolling down")
        XCTAssertEqual(back.frame.midY, plus.frame.midY, accuracy: 2, "the two low buttons aren't on one line")
        XCTAssertGreaterThan(back.frame.midY, app.windows.firstMatch.frame.height - 80, "the low buttons stand too high")
    }

    func testLight() {
        open(dark: false)
        XCTAssertTrue(el("cal-allday").waitForExistence(timeout: 12), "no bar for the holiday")
        shot("shut-light")
    }

    func testTheDay() throws {
        open(dark: true)
        let holiday = el("cal-allday")
        XCTAssertTrue(holiday.waitForExistence(timeout: 12), "no bar for the holiday")
        XCTAssertTrue(holiday.label.contains("Winter Holiday") && holiday.label.contains("until"), "the bar doesn't say what it is and until when: \(holiday.label)")
        let line = el("cal-bars")
        XCTAssertTrue(line.waitForExistence(timeout: 12), "five bars, and no chevron to open them")
        XCTAssertEqual(line.value as? String, "Closed", "the bars start open")
        XCTAssertTrue(el("cal-allday-more").label.hasSuffix("more all day"), "the second bar doesn't say how many wait")
        let few = app.descendants(matching: .any).matching(identifier: "stretch").count
        XCTAssertGreaterThan(app.descendants(matching: .any).matching(identifier: "cal-open").count, 0, "no open time is lit")
        let grid = try XCTUnwrap(hours, "no hours")
        let screen = app.windows.firstMatch.frame.height
        XCTAssertLessThan(grid.frame.minY, screen * 0.37, "the hours start too low")
        checkPlus()
        app.nameIsWhole("cal-range", "cal-left", atLeast: 90)
        checkBar("as the page opens")
        shot("shut")

        line.tap()
        XCTAssertTrue(el("cal-allday-more").waitForNonExistence(timeout: 5), "bars still wait though all are open")
        XCTAssertGreaterThan(app.descendants(matching: .any).matching(identifier: "stretch").count, few, "opening showed no more of what he works on")
        shot("opened")
        app.tabBars.buttons["Today"].tap()
        sleep(1)
        app.tabBars.buttons["Calendar"].tap()
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        XCTAssertEqual(line.value as? String, "Open", "the bars didn't stay as they were left")
        line.tap()
        XCTAssertTrue(el("cal-allday-more").waitForExistence(timeout: 5), "the bars didn't shut")
        el("cal-allday-more").tap()
        sleep(1)
        XCTAssertEqual(line.value as? String, "Open", "the +3 didn't open the bars")
        line.tap()

        let bar = app.tabBars.firstMatch.frame.minY
        let late = el("cal-fold-late")
        // (in the evening the day opens near its end, too near for a scroll that sends the bar away)
        trace("before the scroll")
        for _ in 0..<2 { hours?.swipeDown() }
        trace("at the top")
        for _ in 0..<5 { hours?.swipeUp() }
        sleep(1)
        trace("at the end")
        XCTAssertTrue(late.exists, "the late hours' row isn't there")
        XCTAssertLessThanOrEqual(late.frame.maxY, bar, "the last row stays under the tab bar")
        checkLow()
        shot("scrolled")
        app.buttons["phone-tabs-back"].firstMatch.tap()
        sleep(1)
        checkBar("after its button was pressed")
        hours?.swipeDown()
        hours?.swipeUp()
        sleep(1)
        checkLow()
        hours?.swipeDown(velocity: .slow)
        sleep(1)
        checkBar("after a way up")
        hours?.swipeUp()
        sleep(1)
        checkLow()
        // the + on the low line makes an event too
        app.buttons["New event"].firstMatch.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "the + did nothing")
        cancel.tap()
        app.footBack()
        XCTAssertTrue(app.tabBars.buttons["Go"].isHittable, "the tabs didn't come back")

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
        app.openAllDayBars()
        shot("3days-opened")
    }
}

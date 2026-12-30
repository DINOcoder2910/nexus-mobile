// covers: Sources/Kit/PhonePage.swift, Sources/Screens/{PlannerView,PlannerPhone,PlannerAll,WeekGoalsRow}.swift, Sources/Calendar/PlanSwitch.swift, NC/PhonePage.swift
import XCTest

/// The iPhone's Planner of Dec 30 2026: the week's name in the bar, the week as a strip, one quiet line, and each day a section that
/// folds and stays as he left it. Screenshots "phone-planner-declutter-…".
final class PlannerDeclutterPhoneTests: XCTestCase {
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
        a.name = "phone-planner-declutter-" + name
        a.lifetime = .keepAlways
        add(a)
    }

    private func toPlanner() {
        let tab = app.tabBars.buttons["Calendar"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15), "no Calendar tab")
        tab.tap()
        let way = el("calendar-planner")
        XCTAssertTrue(way.waitForExistence(timeout: 15), "the Calendar's bar has no Planner")
        way.tap()
        XCTAssertTrue(el("planner").waitForExistence(timeout: 15), "the Planner isn't up")
        sleep(1)
    }

    private func open(dark: Bool) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString] + (dark ? ["-NexusTestDark"] : []) + ["-NexusTestSchoolWeek", "-NexusTestStretches"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
        toPlanner()
        if el("show-all").exists { el("show-all").tap() }
        app.planSpan("Week")
    }

    func testLight() {
        open(dark: false)
        shot("week-light")
    }

    func testTheWeek() {
        open(dark: true)
        let screen = app.windows.firstMatch.frame.height
        XCTAssertEqual(el("week-range").label, "This week")
        app.nameIsWhole("week-range", "plan-jump")
        XCTAssertFalse(el("week-today").exists, "Today is offered on today's own week")
        let days = app.planDays
        XCTAssertEqual(days.count, 7, "the week isn't seven days")
        let today = days.element(boundBy: 0)
        XCTAssertEqual(today.value as? String, "Open", "today starts shut")
        XCTAssertLessThan(today.frame.minY, screen * 0.4, "the list starts too low")
        XCTAssertTrue(el("plan-span-7").isSelected, "the switch doesn't say Week")
        XCTAssertTrue(["plan-span-2", "plan-span-3", "plan-span-35", "plan-span-0"].allSatisfy { el($0).isHittable }, "not every view stands in the switch")
        shot("week")

        // what is quiet opens where it stands
        let events = el("day-events")
        if events.exists { events.tap(); sleep(1); XCTAssertTrue(el("plan-event").exists, "the events' line opened nothing"); shot("events"); events.tap(); sleep(1) }

        // what comes back doesn't stick out to the left (a row of the old Planner did, 8 points)
        let back = el("day-repeats")
        if back.exists {
            XCTAssertGreaterThanOrEqual(back.frame.minX, 0, "the line of repeats is over the left edge")
            back.tap()
            sleep(1)
            let row = el("plan-repeat")
            XCTAssertTrue(row.exists, "the repeats' line opened nothing")
            XCTAssertGreaterThanOrEqual(row.frame.minX, 0, "a repeat is over the left edge")
            XCTAssertGreaterThanOrEqual(el("plan-repeat-tick").frame.minX, 0, "a repeat's ring is over the left edge")
            back.tap()
            sleep(1)
        }

        // a day shut by him stays shut, and the strip opens one
        today.tap()
        sleep(1)
        XCTAssertEqual(today.value as? String, "Closed")
        shot("today-shut")
        app.tabBars.buttons["Today"].tap()
        sleep(1)
        toPlanner()
        XCTAssertEqual(app.planDays.element(boundBy: 0).value as? String, "Closed", "today didn't stay as it was left")
        let strip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'week-day-'"))
        XCTAssertEqual(strip.count, 7, "the strip isn't a week")
        strip.element(boundBy: 0).tap()
        sleep(1)
        XCTAssertEqual(app.planDays.element(boundBy: 0).value as? String, "Open", "the strip didn't open its day")

        app.openPlanLine()
        XCTAssertTrue(el("stretch-card").waitForExistence(timeout: 5), "what he works on isn't under the line")
        shot("working-on")
        el("line-week").tap()

        for _ in 0..<4 { app.swipeUp() }
        sleep(1)
        XCTAssertTrue(el("fold-bank").exists, "no task bank at the page's end")
        XCTAssertTrue(strip.element(boundBy: 0).isHittable, "the week left the screen")
        shot("scrolled")

        // a week on, and back
        let first = strip.element(boundBy: 0).identifier
        strip.element(boundBy: 5).press(forDuration: 0.05, thenDragTo: strip.element(boundBy: 1))
        sleep(1)
        XCTAssertNotEqual(strip.element(boundBy: 0).identifier, first, "a swipe on the strip didn't go to the next week")
        XCTAssertNotEqual(el("week-range").label, "This week")
        for _ in 0..<4 { app.swipeDown(velocity: .fast) }
        shot("next-week")
        el("week-today").tap()
        sleep(1)
        XCTAssertEqual(el("week-range").label, "This week", "Today didn't lead back")

        el("plan-jump").tap()
        XCTAssertTrue(el("week-next").waitForExistence(timeout: 5), "the name opened nothing")
        sleep(1)
        shot("jump")
        app.buttons["Done"].firstMatch.tap()

        for (span, picture) in [("3 days", "3days"), ("Month", "month"), ("All", "all")] {
            app.planSpan(span)
            shot(picture)
            XCTAssertTrue(el("plan-tools").exists, "\(span): the name pushed the bar's own ⋯ away")
            if span != "All" { XCTAssertTrue(el("bank-toggle").exists, "\(span): the name pushed Task bank away") }
        }
        app.planSpan("Week")
        XCTAssertTrue(el("plan-tools").exists && el("bank-toggle").exists, "the week's name pushed a button away")
        el("planner-calendar").tap()
        XCTAssertTrue(el("calendar-view").waitForExistence(timeout: 10), "the bar's Calendar didn't open it")
    }

    /// A task dropped on a shut day is planned there, and the days stay as they were.
    func testDropOnAShutDay() {
        open(dark: true)
        let days = app.planDays
        let today = days.element(boundBy: 0)
        let card = el("plan-card")
        XCTAssertTrue(card.exists, "nothing planned today")
        let shut = (1..<days.count).map { days.element(boundBy: $0) }.first { $0.value as? String == "Closed" }
        guard let shut else { XCTFail("no day starts shut"); return }
        let id = shut.identifier, was = shut.label
        for _ in 0..<4 where shut.frame.maxY > app.frame.height * 0.72 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.6)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.45)))
            sleep(1)
        }
        let cards = app.descendants(matching: .any).matching(identifier: "plan-card").allElementsBoundByIndex
        guard let from = cards.last(where: { $0.isHittable && $0.frame.maxY < shut.frame.minY }) else { XCTFail("no card in sight over the shut day"); return }
        from.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            .press(forDuration: 0.6, thenDragTo: el(id).coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.8)
        expectation(for: NSPredicate(format: "label != %@", was), evaluatedWith: el(id))
        waitForExpectations(timeout: 10)
        XCTAssertEqual(el(id).value as? String, "Closed", "the drop opened the day")
        XCTAssertEqual(today.value as? String, "Open", "the drop shut today")
        shot("dropped")
    }

    func testTheOtherSpans() {
        open(dark: true)
        for (name, picture) in [("3 days", "3days"), ("Month", "month"), ("All", "all")] {
            app.planSpan(name)
            shot(picture)
        }
        XCTAssertEqual(el("week-range").label, "All tasks")
        app.planSpan("Week")
    }
}

// covers: Sources/Calendar/{EventMenu,CalendarGrids,CalendarView,EventSheets,CalendarClaude}.swift, Sources/Search/GoAnywhereSheet.swift, Sources/Common/{TaskRow,TestHooks+CallEvent}.swift, Sources/Screens/{TodayParts,PlannerParts}.swift, NC/EventCopy.swift
import XCTest

/// Press and hold (a trackpad's right-click too) where there was no menu: an event on the Calendar's hours and in its list, and a task
/// found in the one box. The iPad's; HoldMenuPhoneTests is the iPhone's. Screenshots "hold-…".
class HoldMenuTests: DayLoadTests {
    /// The two tests of DayLoadTests, light and dark: the event's menu in each.
    override func run(dark: Bool) {
        launchWithCall(dark: dark)
        go("Calendar")
        view("Day")

        // in the hours
        let event = callEvent()
        guard event.waitForExistence(timeout: 10) else { return XCTFail("the call isn't on today") }
        reach(event)
        XCTAssertTrue(hold(event, for: "event-menu-copy"), "a hold on an event opens no menu")
        for id in ["event-menu-open", "event-menu-join", "event-menu-task", "event-menu-delete"] {
            XCTAssertTrue(el(id).exists, "\(id) isn't in the event's menu")
        }
        shot("hold-event-\(dark ? "dark" : "light")")

        // a task to prepare for it: the event's own Tasks page
        el("event-menu-task").tap()
        XCTAssertTrue(el("ev-linked-add").waitForExistence(timeout: 8), "the line to add a task didn't open")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(el("ev-linked-add").waitForNonExistence(timeout: 5), "the tasks page stayed")

        // in the list: deleted, and back with Undo
        view("Agenda")
        let line = callEvent()
        guard line.waitForExistence(timeout: 8) else { return XCTFail("the call isn't in the list") }
        reach(line)
        XCTAssertTrue(hold(line, for: "event-menu-delete"), "a hold on an event's line opens no menu")
        el("event-menu-delete").tap()
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 8), "deleting it has no Undo")
        XCTAssertTrue(callEvent().waitForNonExistence(timeout: 5), "the event stayed")
        undo.tap()
        XCTAssertTrue(callEvent().waitForExistence(timeout: 8), "Undo didn't bring it back")
    }

    /// The same menu on Today's hours, which are drawn beside the list on the iPad (the iPhone's Today is the list).
    func testAnEventOnToday() throws {
        try XCTSkipIf(phone, "the iPhone's Today shows its events in the list")
        launchWithCall(dark: true)
        go("Today")
        let event = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'day-event' AND label CONTAINS 'Maths help call'")).firstMatch
        guard event.waitForExistence(timeout: 10) else { return XCTFail("the call isn't on Today's hours") }
        reach(event)
        XCTAssertTrue(hold(event, for: "event-menu-copy"), "a hold on Today's event opens no menu")
        shot("hold-event-today")
    }

    /// A task found in the one box: its own actions, and Open closes the box first.
    func testATaskFoundInTheBox() {
        launch(dark: false)
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 15), "no Go tab")
            tab.tap()
            app.buttons["launch-search"].firstMatch.tap()
        } else {
            let button = app.buttons["go-anywhere"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 15), "no search over the sidebar")
            button.tap()
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText("Reaction rates")
        let found = app.buttons["go-task"].firstMatch
        guard found.waitForExistence(timeout: 8) else { return XCTFail("the task isn't found") }
        found.press(forDuration: 1.2)
        let subtask = app.buttons["Add a subtask"].firstMatch
        XCTAssertTrue(subtask.waitForExistence(timeout: 5), "a hold on a found task has none of its actions")
        shot("hold-found-task")
        app.buttons["Open"].firstMatch.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 8), "the box stayed over the task")
        sleep(1)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Reaction rates' OR value CONTAINS 'Reaction rates'")).firstMatch
            .waitForExistence(timeout: 8), "the task didn't open")
        shot("hold-found-opened")
    }

    // MARK: help

    private func launchWithCall(dark: Bool) {
        app = XCUIApplication()
        app.launchArguments = (dark ? ["-NexusTestDark"] : []) + ["-NexusTestSchoolWeek", "-NexusTestCallEvent"]
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
    }

    private func callEvent() -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Maths help call'")).firstMatch
    }

    /// Drags the page that holds it, a little at a time and then back the other way, until it can be pressed.
    private func reach(_ e: XCUIElement) {
        let pages = app.scrollViews.allElementsBoundByIndex + app.collectionViews.allElementsBoundByIndex
        guard !e.isHittable, let page = pages.first(where: { p in
            p.frame.height > 300 && p.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Maths help call'")).firstMatch.exists
        }) else { return }
        for n in 0..<12 where !e.isHittable {
            let up = n < 4
            let from = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.6 : 0.4))
            from.press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.35 : 0.65)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
    }

    /// Held until its menu shows; once more when the first press came while the page was still laying out.
    private func hold(_ e: XCUIElement, for id: String) -> Bool {
        for _ in 0..<2 {
            e.press(forDuration: 1.2)
            if el(id).waitForExistence(timeout: 4) { return true }
        }
        return false
    }
}

/// The same on the iPhone.
final class HoldMenuPhoneTests: HoldMenuTests {
    override class var forPhone: Bool { true }
}

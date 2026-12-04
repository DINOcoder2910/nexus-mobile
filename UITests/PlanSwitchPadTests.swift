// covers: Sources/Calendar/{PlanSwitch,CalendarView}.swift, Sources/Screens/PlannerView.swift
import XCTest

/// The laptop's one head for the week on the iPad (Dec 5 2026): the Planner's and the Calendar's bars carry Lanes | Time | Agenda,
/// Time opens the Calendar, Agenda its list, and Lanes goes back to the Planner. Nothing here changes the sample folder. The
/// screenshots ("switch-…") are printed in the UI check log. Skips itself on the iPhone.
final class PlanSwitchPadTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func launch() {
        app = XCUIApplication()
        app.launch()
        // a cold simulator can drop the first tap (docs/ci-lessons.md, Nov 22)
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 20) {
            sample.tap()
            if sample.waitForExistence(timeout: 3) { sample.tap() }
        }
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "Today isn't up")
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
    }

    func segment(_ name: String) -> XCUIElement { app.segmentedControls["plan-switch"].buttons[name] }

    func testLanesTimeAgendaSwitchBetweenPlannerAndCalendar() {
        launch()
        let row = app.staticTexts["Planner"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "the sidebar isn't up")
        row.tap()
        let lanes = segment("Lanes")
        XCTAssertTrue(lanes.waitForExistence(timeout: 15), "the Planner's bar has Lanes | Time | Agenda")
        XCTAssertTrue(lanes.isSelected, "with Lanes on")
        shot("switch-planner")
        segment("Time").tap()
        XCTAssertTrue(el("calendar-view").waitForExistence(timeout: 15), "Time opens the Calendar")
        XCTAssertTrue(segment("Time").waitForExistence(timeout: 5) && segment("Time").isSelected, "with Time on")
        shot("switch-time")
        segment("Agenda").tap()
        sleep(1)
        XCTAssertTrue(segment("Agenda").isSelected, "Agenda shows the Calendar's list")
        XCTAssertTrue(el("calendar-view").label.contains("List"), "the Calendar's view is its list")
        shot("switch-agenda")
        segment("Time").tap()
        sleep(1)
        XCTAssertFalse(el("calendar-view").label.contains("List"), "Time goes back to the hours")
        segment("Lanes").tap()
        XCTAssertTrue(segment("Lanes").waitForExistence(timeout: 15), "Lanes goes back to the Planner")
        sleep(1)
        XCTAssertTrue(segment("Lanes").isSelected && !el("calendar-view").exists, "the Planner is up again")
    }
}

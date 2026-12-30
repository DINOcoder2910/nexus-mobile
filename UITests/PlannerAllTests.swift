// covers: Sources/Screens/{PlannerAll,PlannerView}.swift, NC/PlanAll.swift
import XCTest

/// The Planner's All (Dec 23 2026, the laptop's half is nexus desktop/tests/fourviews.mjs): every open task in one list under a week of
/// days that stays in sight, and a task with no day dragged onto one has a day. Screenshots "planall-…".
class PlannerAllTests: XCTestCase {
    var app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func all(_ id: String) -> XCUIElementQuery { app.descendants(matching: .any).matching(identifier: id) }
    func el(_ id: String) -> XCUIElement { all(id).firstMatch }

    func launch(dark: Bool) {
        app = XCUIApplication()
        app.launchArguments = (dark ? ["-NexusTestDark"] : []) + ["-NexusTestSchoolWeek", "-NexusTestFullDays"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
    }

    func go(_ place: String) {
        if phone && place == "Calendar" {
            let tab = app.tabBars.buttons[place].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 15), "no \(place) tab")
            tab.tap()
        } else if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
            more.tap()
            let row = app.buttons[place].firstMatch
            var tries = 0
            while !row.waitForExistence(timeout: 2) && tries < 6 { app.swipeUp(); tries += 1 }
            row.tap()
        } else {
            let row = app.staticTexts[place].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 20), "the sidebar isn't up")
            row.tap()
        }
        sleep(2)
    }

    func noDay() -> Int {
        let words = el("plan-all-sum").label
        guard let r = words.range(of: "[0-9]+ with no day", options: .regularExpression) else { return 0 }
        return Int(words[r].prefix { $0.isNumber }) ?? 0
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        launch(dark: dark)
        go("Planner")
        XCTAssertTrue(el("planner").waitForExistence(timeout: 15), "the Planner isn't up")
        app.planSpan("All")
        XCTAssertTrue(el("plan-all-sum").waitForExistence(timeout: 10), "All didn't open")
        // the days are what the next test class expects to find
        defer { app.planSpan("Week") }
        sleep(1)
        XCTAssertFalse(el("bank").exists, "the same tasks in a bank under it")
        shot("planall-\(mode)")

        let days = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'plan-all-day-' OR identifier BEGINSWITH 'week-day-'"))
        XCTAssertEqual(days.count, 7, "a week of days to drop on")
        let head = el(phone ? "fold-all-none" : "plan-all-head-none"), before = noDay()
        XCTAssertGreaterThan(before, 0, "the sample has no task with no day")
        let window = app.windows.firstMatch.frame
        var ups = 0
        while (!head.exists || head.frame.maxY > window.maxY * 0.6) && ups < 14 { app.swipeUp(velocity: .slow); ups += 1 }
        XCTAssertTrue(days.element(boundBy: 3).isHittable, "the days left the screen")
        if phone && head.value as? String == "Closed" {
            shot("planall-folded-\(mode)")
            head.tap()
            sleep(1)
        }
        defer { if phone && head.exists && head.isHittable && head.value as? String == "Open" { head.tap() } }
        // the first one clear of the week of days, which stays on top of the list
        let clear = max(head.frame.maxY - 2, days.element(boundBy: 3).frame.maxY + 8)
        let row = all("task-row").allElementsBoundByIndex.first { $0.frame.minY > clear && $0.frame.maxY < window.maxY - 90 }
        guard let row else { XCTFail("no task under No day in sight"); return }
        shot("planall-scrolled-\(mode)")
        // (by its name: on the iPad its time stands in the middle, and a hold there opens How long)
        let from = row.coordinate(withNormalizedOffset: CGVector(dx: phone ? 0.4 : 0.12, dy: 0.3))
        let to = days.element(boundBy: 3).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // (held longer, a slow Mac opens the task's hold menu before the finger moves, and nothing is dragged)
        from.press(forDuration: 0.6, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.8)
        let gone = NSPredicate { _, _ in self.noDay() == before - 1 }
        expectation(for: gone, evaluatedWith: nil)
        waitForExpectations(timeout: 10)
        // moved, not ticked: on the iPhone the drag had pressed Done in the row's menu, and a task fewer looked like a move (Dec 24)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Done'")).firstMatch.exists, "the drag ticked the task")
        shot("planall-dropped-\(mode)")
        var downs = 0
        while !phone && !el("plan-span").isHittable && downs < 14 { app.swipeDown(velocity: .fast); downs += 1 }
    }

    func testPlannerAllLight() { run(dark: false) }
    func testPlannerAllDark() { run(dark: true) }
}

final class PlannerAllPhoneTests: PlannerAllTests {
    override class var forPhone: Bool { true }
}

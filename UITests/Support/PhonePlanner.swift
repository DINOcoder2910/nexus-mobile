import XCTest

/// The Planner's ways that differ between the iPad's bar and the iPhone's page of Dec 30 2026.
extension XCUIApplication {
    /// Week, Month, All…: in the iPhone's view menu, else in the switch on the page.
    func planSpan(_ name: String) {
        let menu = descendants(matching: .any).matching(identifier: "plan-view").firstMatch
        if menu.waitForExistence(timeout: 3) {
            let pick = buttons.matching(NSPredicate(format: "label == %@ AND identifier != 'plan-view'", name)).firstMatch
            menu.tap()
            if !pick.waitForExistence(timeout: 4) { menu.tap() }
            XCTAssertTrue(pick.waitForExistence(timeout: 5), "no \(name) in the Planner's view menu")
            pick.tap()
        } else {
            let b = descendants(matching: .any).matching(identifier: "plan-span").firstMatch.buttons[name].firstMatch
            if b.waitForExistence(timeout: 5) && b.isHittable { b.tap() }
        }
        sleep(1)
    }

    /// The days' headings: the iPhone's fold their day.
    var planDays: XCUIElementQuery {
        descendants(matching: .any).matching(NSPredicate(format: "identifier == 'day-head' OR identifier BEGINSWITH 'fold-day-'"))
    }

    /// The iPhone's strip opens a day when it is pressed: every day of the week open, and the page back at its top.
    func openPlanDays() {
        let days = buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'week-day-'"))
        guard descendants(matching: .any).matching(identifier: "plan-view").firstMatch.exists else { return }
        for i in 0..<days.count { days.element(boundBy: i).tap(); usleep(700_000) }
        for _ in 0..<5 { swipeDown(velocity: .fast) }
        sleep(1)
    }

    /// The iPhone's goals and what he works on stand behind one line.
    func openPlanLine() {
        let line = descendants(matching: .any).matching(identifier: "line-week").firstMatch
        if line.waitForExistence(timeout: 5), line.value as? String == "Closed" { line.tap(); sleep(1) }
    }
}

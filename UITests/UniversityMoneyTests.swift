// covers: Sources/Money/UniversityView.swift, Sources/Money/MoneyView.swift, Sources/Common/TestHooks+Money.swift, NC/UniMoney.swift
import XCTest

/// Money › University on made-up schools and prices (`-NexusTestUniversity`): opened at the budget from Go anywhere, "12.50 lunch" goes
/// under Food with Undo, a plan is typed in its place, the two offers stand cheapest first, and a picked school shows what is left to
/// find. Screenshots are "university-…" (iPad) and "phone-university-…" (iPhone, UniversityMoneyPhoneTests).
class UniversityMoneyTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestUniversity", "-NexusTestSlowToast"] + (name.contains("Dark") ? ["-NexusTestDark"] : [])
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-university-" : "university-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func press(_ id: String, _ what: String, timeout: TimeInterval = 12) {
        let e = el(id)
        XCTAssertTrue(e.waitForExistence(timeout: timeout), "no \(what)")
        for _ in 0..<10 where !e.isHittable { usleep(300_000) }
        e.tap()
    }

    /// scrolls with short held drags until the element is well inside the screen
    func reveal(_ e: XCUIElement) {
        for _ in 0..<14 {
            if e.exists && e.isHittable && e.frame.midY < app.frame.height * 0.7 && e.frame.minY > app.frame.height * 0.2 { return }
            let up = !e.exists || e.frame.midY > app.frame.height * 0.5
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: phone ? 0.04 : 0.6, dy: up ? 0.65 : 0.4))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: phone ? 0.04 : 0.6, dy: up ? 0.35 : 0.7)))
            usleep(500_000)
        }
    }

    func openBudget() {
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 30), "no Go tab")
            tab.tap(); usleep(400_000); tab.tap()
            press("launch-search", "Find on Go")
        } else {
            press("go-anywhere", "Go anywhere button over the sidebar", timeout: 30)
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the box didn't open")
        field.tap()
        field.typeText("university budget")
        press("go-p-budget", "University budget in the box")
        XCTAssertTrue(el("uni-line").waitForExistence(timeout: 20), "the box for what he spent")
    }

    /// how many things are on the month's list
    func entries(_ n: Int, _ why: String) {
        let list = app.buttons.matching(identifier: "uni-entry")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: NSPredicate(format: "count == \(n)"), evaluatedWith: list)], timeout: 30), .completed, "\(why): \(list.count)")
    }

    func testSpendingAtTheShop() {
        openBudget()
        XCTAssertFalse(el("problem").exists, "a problem is shown: \(el("problem").label)")
        entries(2, "this month's two")
        let sums = el("uni-sums")
        XCTAssertTrue(sums.label.contains("$919.60"), "what is left: \(sums.label)")
        let line = app.textFields["uni-line"].firstMatch
        if phone { XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "the cursor waits in the box") } else { line.tap() }
        line.typeText("12.50 lunch")
        shot("adding")
        press("uni-line-add", "Add")
        entries(3, "the lunch joins the list")
        XCTAssertTrue(el("toast-undo-action").waitForExistence(timeout: 10), "it can be undone")
        XCTAssertTrue(sums.label.contains("$907.10"), "what is left after it: \(sums.label)")
        shot("budget")
        press("toast-undo-action", "Undo")
        entries(2, "Undo takes it away")

        // a plan typed in its place
        let plan = app.textFields["uni-plan-food"].firstMatch
        reveal(plan)
        plan.tap()
        plan.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "250\n")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: NSPredicate(format: "label CONTAINS '$869.60'"), evaluatedWith: sums)], timeout: 20), .completed, "the plan counts: \(sums.label)")

        // one opened to change
        let bus = app.buttons.matching(NSPredicate(format: "identifier == 'uni-entry' AND label CONTAINS 'bus pass'")).firstMatch
        reveal(bus)
        bus.tap()
        XCTAssertTrue(el("uni-e-amount").waitForExistence(timeout: 10), "its sheet")
        shot("change")
        press("uni-e-gone", "Take it away")
        entries(1, "it is gone")
        XCTAssertTrue(el("toast-undo-action").waitForExistence(timeout: 10), "with Undo")
    }

    /// University is one of In and out's three, and its page in the dark, top to end
    func testUniversityDark() {
        openBudget()
        if phone {
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "the cursor waits in the box")
            app.swipeUp(velocity: .slow)
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "reading on puts the keyboard away")
            app.swipeDown(velocity: .slow)
        }
        XCTAssertTrue(el("uni-sums").waitForExistence(timeout: 20), "the month")
        sleep(1)
        shot("dark")
        let earned = app.buttons["Earned"].firstMatch
        XCTAssertTrue(earned.waitForExistence(timeout: 5), "the switch of In and out")
        earned.tap()
        XCTAssertTrue(el("money-earned").waitForExistence(timeout: 10), "what came in")
        app.buttons["University"].firstMatch.tap()
        XCTAssertTrue(el("uni-sums").waitForExistence(timeout: 15), "back at the month")
        if phone, app.keyboards.firstMatch.waitForExistence(timeout: 6) {
            app.swipeUp(velocity: .slow)
            _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 6)
        }
        reveal(app.buttons["uni-offer-northfield"].firstMatch)
        shot("dark-schools")
        reveal(el("uni-left"))
        shot("dark-pays")
    }

    func testTheSchoolsAndWhatPays() {
        openBudget()
        if phone {
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "the cursor waits in the box")
            app.swipeUp(velocity: .slow)
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "reading on puts the keyboard away")
        }
        let cheap = app.buttons["uni-offer-northfield"].firstMatch, dear = app.buttons["uni-offer-harbour"].firstMatch
        reveal(cheap)
        XCTAssertTrue(cheap.exists && dear.exists, "both offers")
        XCTAssertTrue(cheap.label.contains("$35,000") && cheap.label.contains("the lowest"), "its net cost: \(cheap.label)")
        XCTAssertLessThan(cheap.frame.minY, dear.frame.minY, "the cheapest first")
        shot("schools")
        let pick = el("uni-school-pick")
        reveal(pick)
        pick.tap()
        let row = app.collectionViews.buttons["Northfield Institute"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the school in the menu")
        row.tap()
        let left = el("uni-left")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: NSPredicate(format: "label CONTAINS 'Left to find' AND label CONTAINS '$18,000'"), evaluatedWith: left)], timeout: 20), .completed, "35,000 less the family's 15,000 and work-study's 2,000: \(left.label)")
        reveal(left)
        shot("pays")
    }
}

final class UniversityMoneyPhoneTests: UniversityMoneyTests {
    override class var forPhone: Bool { true }
}

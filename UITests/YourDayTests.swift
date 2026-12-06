// covers: Sources/Screens/YourDay.swift, @today, NC/SharedBackend.swift, @rustcore
import XCTest

/// Your day on the iPad (Dec 4 2026): the morning plan, the evening shutdown and the finals' countdown on Today and Home, Needs
/// you on Home, the shutdown and Exam dates sheets, then the morning plan kept. `-NexusTestYourDay` (two exams, a drafted
/// morning plan, the backend's clock at 21:30). Light and dark; screenshots "your-day-…". Skips itself on the iPhone.
final class YourDayTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func sidebar(_ name: String) {
        let b = app.buttons[name].firstMatch.exists ? app.buttons[name].firstMatch : app.staticTexts[name].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 10), "the sidebar has no \(name)")
        b.tap()
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestYourDay"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the sidebar isn't up")
        sidebar("Today")
        XCTAssertTrue(el("morning-plan").waitForExistence(timeout: 20), "Today has no morning plan")
        XCTAssertTrue(el("morning-again").exists, "the morning plan has no Draft again")
        XCTAssertTrue(el("finals-exam").waitForExistence(timeout: 5), "Today has no finals")
        XCTAssertTrue(el("shutdown-strip").exists, "Today has no shutdown strip at 21:30")
        sleep(1)
        shot("your-day-today-\(mode)")
        // Plan revision on an exam (the laptop's): one revision block a day on its free days, then Undo
        let plan = el("final-plan")
        XCTAssertTrue(plan.exists, "the exam has no Plan revision")
        if !dark && plan.isEnabled {
            plan.tap()
            XCTAssertTrue(el("final-unplan").waitForExistence(timeout: 10), "Plan revision planned nothing (no Undo)")
            shot("your-day-plan-revision")
            el("final-unplan").tap()
            XCTAssertTrue(el("final-plan").waitForExistence(timeout: 10), "Undo lost the exam card")
        }

        sidebar("Home")
        XCTAssertTrue(el("needs-you").waitForExistence(timeout: 15), "Home has no Needs you")
        XCTAssertTrue(el("morning-plan").waitForExistence(timeout: 5), "Home has no morning plan")
        sleep(1)
        shot("your-day-home-\(mode)")

        el("shutdown-strip").tap()
        XCTAssertTrue(app.staticTexts["Shut down the day"].firstMatch.waitForExistence(timeout: 10), "the shutdown didn't open")
        XCTAssertTrue(app.staticTexts["Done today"].firstMatch.exists || app.staticTexts["DONE TODAY"].firstMatch.exists, "the shutdown has no Done today")
        sleep(1)
        shot("your-day-shutdown-\(mode)")
        app.buttons["Later"].firstMatch.tap()
        sleep(1)

        XCTAssertTrue(el("finals-dates").waitForExistence(timeout: 5), "the finals have no Exam dates")
        el("finals-dates").tap()
        let chem = el("exam-subject-chemistry-hl")
        XCTAssertTrue(chem.waitForExistence(timeout: 10), "Exam dates has no Chemistry")
        chem.tap()
        XCTAssertTrue(el("exam-save").waitForExistence(timeout: 5), "Chemistry's exam has no Save")
        sleep(1)
        shot("your-day-exams-\(mode)")
        app.buttons["Done"].firstMatch.tap()
        sleep(1)

        if !dark {
            let keep = el("morning-keep")
            XCTAssertTrue(keep.waitForExistence(timeout: 5), "the morning plan has no Keep")
            keep.tap()
            XCTAssertTrue(el("morning-kept").waitForExistence(timeout: 15), "keeping the morning plan didn't show it kept")
            sleep(1)
            shot("your-day-kept-\(mode)")
            let okay = el("exam-felt-okay")
            XCTAssertTrue(okay.waitForExistence(timeout: 5), "the finals don't ask how yesterday's paper went")
            okay.tap()
            let ask = el("finals-ask")
            let gone = NSPredicate(format: "exists == false")
            expectation(for: gone, evaluatedWith: ask)
            waitForExpectations(timeout: 15)
        }
    }

    /// Paper day (Dec 5 2026): Chemistry's paper today at 23:00 in Hall B leads the finals on Today with its countdown and what to
    /// bring; yesterday's paper asks how it went with a line to type. Screenshots "paper-day-…".
    func testPaperDay() {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestYourDay", "-NexusTestPaperDay"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the sidebar isn't up")
        sidebar("Today")
        XCTAssertTrue(el("paper-day").waitForExistence(timeout: 20), "Today has no paper day card")
        XCTAssertTrue(el("paper-day-count").exists, "the paper day card has no countdown")
        XCTAssertTrue(el("exam-note").waitForExistence(timeout: 5), "the ask has no line to type")
        el("exam-note").tap()
        el("exam-note").typeText("Ran out of time on 1B.")
        sleep(1)
        shot("paper-day-today")
        el("exam-felt-okay").tap()
        let ask = el("finals-ask")
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: ask)
        waitForExpectations(timeout: 15)
        sidebar("Home")
        XCTAssertTrue(el("paper-day").waitForExistence(timeout: 15), "Home has no paper day card")
        sleep(1)
        shot("paper-day-home")
    }

    func testYourDayLight() { run(dark: false) }
    func testYourDayDark() { run(dark: true) }
}

/// The same on the iPhone: Today's morning plan, shutdown strip and finals, then the shutdown. Screenshots "phone-your-day-…".
final class YourDayPhoneTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = true
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestYourDay"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        let today = app.tabBars.buttons["Today"].firstMatch
        if today.waitForExistence(timeout: 30) { today.tap() }
        XCTAssertTrue(el("morning-plan").waitForExistence(timeout: 20), "Today has no morning plan")
        XCTAssertTrue(el("shutdown-strip").waitForExistence(timeout: 5), "Today has no shutdown strip at 21:30")
        sleep(1)
        shot("phone-your-day-today-\(mode)")
        XCTAssertTrue(el("finals-exam").waitForExistence(timeout: 5), "Today has no finals")
        let strip = el("shutdown-strip")
        XCTAssertTrue(strip.isHittable, "the shutdown strip is off the screen")
        strip.tap()
        XCTAssertTrue(app.staticTexts["Shut down the day"].firstMatch.waitForExistence(timeout: 10), "the shutdown didn't open")
        sleep(1)
        shot("phone-your-day-shutdown-\(mode)")
    }

    func testYourDayPhoneLight() { run(dark: false) }
    func testYourDayPhoneDark() { run(dark: true) }
}

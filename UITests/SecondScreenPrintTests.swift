// covers: Sources/Screens/SecondScreenView.swift, Sources/Screens/TaskViewsMenu.swift, Sources/Printer/PrinterScreen.swift, NC/PrinterGlance.swift, NC/TaskViewRows.swift
import XCTest
import UIKit

/// The Second screen's print and its list (Dec 24 2026): a print that runs shows as the printer's own live view, in the day and under
/// a timer, with the camera's setup only when it is asked for; one that failed waits until it is closed; and the list shows any saved
/// Tasks view, remembered. `-NexusTestSecond` writes the pretend print and the views (TestHooks+Second), with no camera set up, so
/// nothing reaches a network. Screenshots are "second-…" (iPad) and "phone-second-…" (iPhone) in the ui-check log.
class SecondScreenPrintPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    /// The simulator keeps the folder for the next class: the print and the views go again.
    override func tearDown() {
        guard phone == Self.forPhone else { return }
        app.terminate()
        app.launchArguments = ["-NexusTestSecond", "-NexusTestSecondClean"]
        app.launch()
        _ = app.wait(for: .runningForeground, timeout: 10)
        sleep(2)
        app.terminate()
    }

    func open(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestSecond"] + more
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
        go("second screen", "go-p-second")
        XCTAssertTrue(el("s2-time").waitForExistence(timeout: 10), "the Second screen's time")
        // a timer another test left running
        if el("s2-stop").waitForExistence(timeout: 2) { el("s2-stop").tap() }
        XCTAssertTrue(el("s2-tasks").waitForExistence(timeout: 10), "the day")
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-second-" : "second-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Go anywhere (the iPhone's Find on Go, the iPad's button over the sidebar), the words typed, one row picked.
    func go(_ words: String, _ id: String) {
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            if tab.waitForExistence(timeout: 8) { tab.tap(); usleep(400_000); tab.tap() }
            let row = app.buttons["launch-search"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8), "no Find on Go")
            row.tap()
        } else {
            let button = app.buttons["go-anywhere"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 12), "no Go anywhere button over the sidebar")
            button.tap()
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText(words)
        let b = app.buttons[id].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), "the box doesn't list " + words)
        b.tap()
    }

    func scrollTo(_ e: XCUIElement) {
        for _ in 0..<8 where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) }
    }

    func testAPrintRunsBesideTheDayAndUnderTheTimer() {
        open()
        let job = app.buttons["printer-open"].firstMatch
        XCTAssertTrue(job.waitForExistence(timeout: 12), "the print that runs")
        XCTAssertTrue(job.label.contains("Desk hook"), "what it prints: " + job.label)
        if phone { scrollTo(app.buttons["printer-camera-toggle"].firstMatch) }
        shot("day-print")

        // the camera isn't set up here: no sheet by itself, its setup on Watch live
        XCTAssertFalse(el("printer-ip").exists, "the camera's setup opened by itself")
        app.buttons["printer-camera-toggle"].firstMatch.tap()
        XCTAssertTrue(el("printer-ip").waitForExistence(timeout: 8), "Watch live opens the camera's setup")
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(el("printer-ip").waitForNonExistence(timeout: 5), "Cancel closes the setup")

        // under a timer: still there, smaller than the clock
        let start = el("next-start")
        // (Next up is far above the camera: swipe up to it from wherever the page was left, before looking further down)
        if phone { for _ in 0..<12 where !(start.exists && start.isHittable) { app.swipeDown(velocity: .slow) } }
        scrollTo(start)
        if start.exists {
            start.tap()
            XCTAssertTrue(el("s2-clock").waitForExistence(timeout: 10), "the timer's clock")
            XCTAssertTrue(app.buttons["printer-open"].firstMatch.waitForExistence(timeout: 5), "the print under the timer")
            shot("timer-print")
            for _ in 0..<4 where !el("s2-stop").isHittable { app.swipeDown(velocity: .slow) }
            el("s2-stop").tap()
            XCTAssertTrue(el("s2-tasks").waitForExistence(timeout: 10), "Stop turns it back to the day")
        } else {
            XCTFail("no Start on Next up")
        }

        // a tap on the print opens the printer
        scrollTo(app.buttons["printer-open"].firstMatch)
        app.buttons["printer-open"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Smart home"].waitForExistence(timeout: 10), "the printer opens, a section of Smart home")
    }

    func testAFailedPrintWaitsUntilItIsClosed() {
        open(["-NexusTestSecondFailed"])
        let ended = app.buttons["s2-print-ended"].firstMatch
        XCTAssertTrue(ended.waitForExistence(timeout: 12), "the print that failed")
        XCTAssertTrue(ended.label.contains("Print failed") && ended.label.contains("Desk hook"), ended.label)
        XCTAssertFalse(app.buttons["printer-open"].exists, "nothing runs")
        if phone { scrollTo(app.buttons["s2-print-close"].firstMatch) }
        shot("print-failed")
        app.buttons["s2-print-close"].firstMatch.tap()
        XCTAssertTrue(ended.waitForNonExistence(timeout: 5), "closed")
        // the next look at the printer, seconds later, doesn't bring it back
        sleep(6)
        XCTAssertFalse(ended.exists, "it stays closed")
    }

    func testTheListShowsASavedView() {
        open()
        let menu = app.buttons["s2-view"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 8), "the list's title is a menu")
        XCTAssertEqual(menu.label, "Today's list")
        scrollTo(menu)
        menu.tap()
        let chemistry = app.buttons["Chemistry by day"].firstMatch
        XCTAssertTrue(chemistry.waitForExistence(timeout: 5), "the saved views in the menu")
        XCTAssertTrue(app.buttons["Make a view in Tasks"].firstMatch.exists, "a way to make one")
        shot("views-menu")
        chemistry.tap()
        XCTAssertTrue(expect(menu, "Chemistry by day"), "the title names the view")
        let row = el("task-row")
        XCTAssertTrue(row.waitForExistence(timeout: 8), "its tasks, in Tasks' own rows")
        shot("view")

        // remembered: away and back
        go("printer", "go-p-printer")
        go("second screen", "go-p-second")
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        XCTAssertTrue(expect(menu, "Chemistry by day"), "the choice is kept")

        // grouped by subject with a place hidden, then Today's list again
        scrollTo(menu)
        menu.tap()
        app.buttons["No physics"].firstMatch.tap()
        XCTAssertTrue(expect(menu, "No physics"))
        XCTAssertFalse(el("s2-list").staticTexts["Physics HL"].exists, "the hidden subject has no section")
        shot("view-grouped")
        menu.tap()
        app.buttons["Today's list"].firstMatch.tap()
        XCTAssertTrue(expect(menu, "Today's list"))
    }

    func testDark() {
        open(["-NexusTestDark"])
        XCTAssertTrue(app.buttons["printer-open"].firstMatch.waitForExistence(timeout: 12), "the print that runs")
        if phone { scrollTo(app.buttons["printer-camera-toggle"].firstMatch) }
        shot("day-print-dark")
        let menu = app.buttons["s2-view"].firstMatch
        scrollTo(menu)
        menu.tap()
        app.buttons["Chemistry by day"].firstMatch.tap()
        XCTAssertTrue(expect(menu, "Chemistry by day"))
        shot("view-dark")
    }

    /// waits for the element to say `words`
    func expect(_ e: XCUIElement, _ words: String) -> Bool {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", words), object: e)
        return XCTWaiter().wait(for: [ready], timeout: 6) == .completed
    }
}

final class SecondScreenPrintPhoneTests: SecondScreenPrintPadTests {
    override class var forPhone: Bool { true }
}

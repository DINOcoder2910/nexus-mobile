// covers: Sources/TestLog/*.swift, Sources/Screens/{ProjectPart,ProjectPage}.swift, NC/TestLog.swift
import XCTest
import UIKit

/// A project's test log on the iPad (this class) and the iPhone (TestLogPhoneTests), on a made-up leaf picker's tries
/// (-NexusTestTrials, Sources/TestLog/TestLogDemo.swift): the sentence and the chart, tries logged with a tap each and one undone,
/// a number's chart, a try opened, and the form a test starts with. Skipped on a core without the commands (nexus trials.rs).
/// Screenshots "testlog-…" ("phone-testlog-…").
class TestLogTests: XCTestCase {
    let app = XCUIApplication()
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

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }

    /// The project's Tests tab.
    var page: XCUIElement { app.scrollViews.containing(NSPredicate(format: "identifier == %@", "project-tests")).firstMatch }

    /// Drags the page, through the middle of what shows of it, until `e` is well inside the screen.
    func bring(_ e: XCUIElement) {
        let window: CGRect = app.windows.firstMatch.frame
        let from = page.coordinate(withNormalizedOffset: .zero)
        for _ in 0..<12 {
            let shown: CGRect = page.frame.intersection(window)
            guard shown.height > 100 else { return }
            var dy: CGFloat = -shown.height * 0.4
            if e.exists && !e.frame.isEmpty {
                let away: CGFloat = shown.minY + shown.height * 0.45 - e.frame.midY
                if abs(away) < shown.height * 0.25 { return }
                let most: CGFloat = shown.height * 0.4
                dy = min(most, max(-most, away))
            }
            let x: CGFloat = shown.midX - page.frame.minX
            let y: CGFloat = shown.midY - page.frame.minY
            let start = from.withOffset(CGVector(dx: x, dy: y - dy / 2))
            let end = from.withOffset(CGVector(dx: x, dy: y + dy / 2))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: XCUIGestureVelocity(400), thenHoldForDuration: 0.4)
        }
    }

    func openProject() {
        app.launchArguments = ["-NexusTestTrials", "-NexusTestSlowToast"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
        if phone {
            let tab = app.tabBars.buttons["Subjects"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 30), "no Subjects tab")
            tab.tap()
            let row = el("subject-nexus")
            var swipes = 0
            while !(row.exists && row.isHittable) && swipes < 8 { app.collectionViews.firstMatch.swipeUp(velocity: .slow); swipes += 1 }
            XCTAssertTrue(row.exists, "no Nexus in Subjects")
            row.tap()
        } else {
            // the project's row, not the sidebar's own title (as ProjectPageTests)
            let sidebar = app.collectionViews.firstMatch
            XCTAssertTrue(sidebar.waitForExistence(timeout: 30), "no sidebar")
            let named = sidebar.staticTexts.matching(NSPredicate(format: "label == %@", "Nexus"))
            var row = named.element(boundBy: max(0, named.count - 1))
            var swipes = 0
            while !(named.count > 0 && row.exists && row.isHittable) && swipes < 12 {
                sidebar.swipeUp(velocity: .slow); swipes += 1
                row = named.element(boundBy: max(0, named.count - 1))
            }
            XCTAssertTrue(row.exists, "no Nexus in the sidebar")
            row.tap()
        }
        XCTAssertTrue(el("project-standing").waitForExistence(timeout: 15), "the project's page")
        // (a core without the test log has no Tests tab)
        let tests = app.buttons["Tests"].firstMatch
        if tests.waitForExistence(timeout: 12) { tests.tap() }
    }

    func waitLabel(_ e: XCUIElement, _ words: String, _ why: String) {
        let there = expectation(for: NSPredicate(format: "label CONTAINS %@", words), evaluatedWith: e)
        XCTAssertEqual(XCTWaiter().wait(for: [there], timeout: 12), .completed, "\(why): \(e.exists ? e.label : "not there")")
    }

    func testTestLog() throws {
        openProject()
        let headline = el("testlog-headline")
        try XCTSkipUnless(headline.waitForExistence(timeout: 12), "this core has no test log yet (nexus trials.rs)")
        // Foam 18 of 20, Rubber 11 of 19 (its last one is left out), Cork 2 of 3
        XCTAssertTrue(headline.label.hasPrefix("31 of 42 tries worked"), "the sentence: \(headline.label)")
        let chart = el("testlog-chart")
        bring(chart)
        XCTAssertTrue(chart.label.contains("Foam: 18 of 20") && chart.label.contains("Rubber: 11 of 19"), "the chart: \(chart.label)")
        XCTAssertTrue(el("testlog-counted").label.contains("1 left out"), "what is left out: \(el("testlog-counted").label)")
        shot("testlog-section")

        // a tap a try: two logged, one undone, a note on the one that stays
        let log = button("testlog-log")
        bring(log)
        log.tap()
        let one = button("trial-result-One")
        XCTAssertTrue(one.waitForExistence(timeout: 10), "the result's buttons")
        let count = el("trial-count")
        waitLabel(count, "43 tries", "the count before")
        button("trial-set-Foam").tap()
        one.tap()
        waitLabel(count, "44 tries", "one more")
        waitLabel(el("trial-logged"), "Foam · One", "what was logged")
        button("trial-result-Two").tap()
        waitLabel(count, "45 tries", "and one more")
        shot("testlog-logging")
        button("trial-undo").tap()
        waitLabel(count, "44 tries", "Undo takes it off")
        button("trial-done").tap()
        XCTAssertTrue(one.waitForNonExistence(timeout: 8), "the sheet closes")
        waitLabel(headline, "32 of 43 tries worked", "the sentence counts it")

        // a try, opened and left out
        let row = button("testlog-try")
        bring(row)
        row.tap()
        let out = app.switches["trial-out"].firstMatch
        XCTAssertTrue(out.waitForExistence(timeout: 8), "a try opens")
        shot("testlog-try")
        out.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(app.textFields["trial-why"].firstMatch.waitForExistence(timeout: 5), "a reason can be given")
        button("trial-save").tap()
        waitLabel(headline, "31 of 42 tries worked", "it isn't counted")
        XCTAssertTrue(el("testlog-counted").label.contains("2 left out"), "it says so")

        // the other test: numbers on a true scale
        let pick = button("testlog-pick")
        bring(pick)
        pick.tap()
        app.buttons["Grip at each voltage"].firstMatch.tap()
        waitLabel(headline, "over 13 tries", "a number's sentence")
        bring(chart)
        XCTAssertTrue(chart.label.contains("4.5 V"), "each voltage: \(chart.label)")
        shot("testlog-numbers")
        let log2 = button("testlog-log")
        bring(log2)
        log2.tap()
        XCTAssertTrue(app.textFields["trial-number-grip"].firstMatch.waitForExistence(timeout: 8), "a number is typed")
        shot("testlog-logging-number")
        button("trial-done").tap()
    }

    func testStartForm() throws {
        openProject()
        try XCTSkipUnless(el("testlog-headline").waitForExistence(timeout: 12), "this core has no test log yet (nexus trials.rs)")
        let more = button("testlog-more")
        bring(more)
        more.tap()
        app.buttons["New test"].firstMatch.tap()
        let title = app.textFields["testlog-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 8), "the form")
        shot("testlog-start")
        button("testlog-save").tap()
        title.tap()
        title.typeText("Drop one leaf")
        button("testlog-save").tap()
        waitLabel(button("testlog-pick"), "Drop one leaf", "the new test shows")
        XCTAssertFalse(el("testlog-chart").exists, "no chart before a try")
        shot("testlog-new")
    }
}

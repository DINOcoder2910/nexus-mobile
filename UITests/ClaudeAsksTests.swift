// covers: Sources/Screens/ClaudeAsksCard.swift, Packages/NexusCore/Sources/NexusCore/ClaudeAsks.swift
import XCTest
import UIKit

/// A Claude's questions and tasks (Dec 22 2026, nexus `desktop/src/screens/ClaudeAsks.tsx`): Home's Questions for you under who
/// asks and from which project, opened, answered, the next one open; none of them in Tasks; a task it added says "Added by Claude"
/// on its row and in the open task. `-NexusTestClaudeAsks` writes the sample, `-NexusTestClaudeAsksOff` takes it away for the
/// simulator's next class. Screenshots "claude-asks-…", light and dark.
class ClaudeAsksTests: XCTestCase {
    var app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    override func tearDown() {
        guard phone == Self.forPhone else { return }
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestClaudeAsksOff"]
        app.launch()
        _ = app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 15)
        sleep(2)
    }

    func shot(_ base: String) {
        let name = phone ? "claude-phone-" + base : "claude-" + base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func go(_ place: String) {
        if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
            more.tap()
            let row = app.buttons[place].firstMatch
            var tries = 0
            while !row.waitForExistence(timeout: 2) && tries < 6 { app.swipeUp(); tries += 1 }
            row.tap()
        } else {
            let row = app.buttons[place].firstMatch.exists ? app.buttons[place].firstMatch : app.staticTexts[place].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 20), "the sidebar isn't up")
            row.tap()
        }
        sleep(2)
    }

    /// scrolled until it can be pressed
    func reachIt(_ e: XCUIElement, _ why: String) {
        var swipes = 0
        while !(e.waitForExistence(timeout: 2) && e.isHittable) && swipes < 10 { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestClaudeAsks", "-taskOpen", "overlay"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the app isn't up")
        go("Home")
        let first = app.buttons["claude-ask-open-tdq1"].firstMatch
        app.openNeed("projects", until: first)
        reachIt(first, "Home shows no question from the essays' Claude")
        XCTAssertTrue(app.staticTexts["Claude asks, from your college_essays project"].firstMatch.exists, "the card doesn't say which project asks")
        first.tap()
        let box = el("claude-ask-box-tdq1")
        XCTAssertTrue(box.waitForExistence(timeout: 5), "the question didn't open")
        sleep(1)
        shot("asks-\(mode)")
        writeWords("50 sheets", in: "claude-ask-box-tdq1", app)
        let send = app.buttons["claude-ask-send-tdq1"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 5), "no Answer button")
        send.tap()
        XCTAssertTrue(first.waitForNonExistence(timeout: 10), "the answered question stays")
        XCTAssertTrue(el("claude-ask-box-tdq2").waitForExistence(timeout: 5), "the next question didn't open")
        shot("asks-next-\(mode)")

        // a fresh start (the keyboard and the open field out of the way), then Tasks
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the app isn't up again")
        go("Tasks")
        let task = app.staticTexts["Rewrite the Duke essay in your own words"].firstMatch
        reachIt(task, "the task the Claude added isn't in Tasks")
        XCTAssertFalse(app.staticTexts["Did you build the first version alone?"].firstMatch.exists, "a question sits among the tasks")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Added by Claude · college_essays'")).firstMatch.waitForExistence(timeout: 5), "the row doesn't say who added it")
        shot("task-\(mode)")
        task.tap()
        XCTAssertTrue(el("panel-by").waitForExistence(timeout: 10), "the open task doesn't say who added it")
        sleep(1)
        shot("task-open-\(mode)")
    }

    func testLight() { run(dark: false) }
    func testDark() { run(dark: true) }
}

/// The same on the iPhone.
final class ClaudeAsksPhoneTests: ClaudeAsksTests {
    override class var forPhone: Bool { true }
}

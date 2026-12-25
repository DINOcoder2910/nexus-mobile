// covers: Sources/Claude/{ClaudeDay,ClaudeDaySeed,ClaudePlace,ClaudeJobsList,ClaudeJobPages,ClaudeNow}.swift, NC/{Automations,ClaudeDay,ClaudeJobs}.swift
import XCTest

/// Claude › Today as one thread beside the brief (Dec 23 2026), on a made day (`-NexusTestClaudeDay`) and on the first day, with no
/// brief yet (`-NexusTestNoClaudeDay`); and On its own in the laptop's order. Screenshots are "claude-day-…" (iPad) and
/// "phone-claude-day-…" (iPhone).
class ClaudeDayTests: XCTestCase {
    var app = XCUIApplication()
    class var forPhone: Bool { false }
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    override func tearDownWithError() throws { XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = (phone ? "phone-claude-day-" : "claude-day-") + name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(a.name ?? name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func open(_ args: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString] + args
        app.launch()
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 40), "Today isn't up")
        app.openGoAnywhere()
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText("claude")
        let row = app.buttons["go-p-claude"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "the box doesn't list Claude")
        row.tap()
        XCTAssertTrue(app.buttons["claude-tab-today"].firstMatch.waitForExistence(timeout: 15), "the Claude place didn't open")
    }

    /// Swipes the page until `e` can be tapped.
    func reach(_ e: XCUIElement, _ why: String) {
        var swipes = 0
        while !(e.waitForExistence(timeout: 1) && e.isHittable) && swipes < 10 {
            app.swipeUp(velocity: .slow)
            swipes += 1
        }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }

    /// The brief, the drafts to send, then the thread: next, now and what it did with Undo.
    func theDay(_ look: String) {
        let head = el("sweep-headline")
        XCTAssertTrue(head.waitForExistence(timeout: 20), "no headline")
        XCTAssertTrue(el("claude-status").label.contains("Next brief"), "the head: \(el("claude-status").label)")
        XCTAssertTrue(el("claude-cost-bg").label.contains("0.42"), "what the background costs: \(el("claude-cost-bg").label)")
        XCTAssertEqual(app.buttons.matching(identifier: "sweep-need").count, 3, "what needs you")
        XCTAssertEqual(app.buttons.matching(identifier: "claude-draft").count, 1, "only the draft no need stands for")
        XCTAssertTrue(app.buttons.matching(identifier: "sweep-need").firstMatch.label.contains("A reply is drafted"), "the drafted reply shows on its need")
        sleep(1)
        shot("today-\(look)")
        let next = app.descendants(matching: .any).matching(identifier: "claude-next-row")
        XCTAssertEqual(next.count, 4, "two briefs, his automation and the cloud's run; not the one that is off, nor the one with no clock time")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'claude-next-row' AND label CONTAINS 'The week ahead'")).firstMatch.exists, "his own automation is on the thread")
        if phone {
            reach(el("claude-working"), "no Now on the thread")
            XCTAssertGreaterThan(app.staticTexts["Drafted a reply to Robotics club in Gmail"].firstMatch.frame.width, 200, "the thread's words have the width")
            shot("thread-\(look)")
        } else {
            XCTAssertGreaterThan(el("claude-working").frame.minX, head.frame.midX, "the thread is beside the brief")
        }
        reach(app.buttons["did-undo"].firstMatch, "no Undo on what Claude did")
        reach(app.buttons["claude-done-all"].firstMatch, "no way to Everything it did")
        shot("did-\(look)")
        if phone { reach(app.buttons["claude-tokens"].firstMatch, "no way to Token use") }
        XCTAssertTrue(app.buttons["claude-tokens"].firstMatch.exists, "no way to Token use")
    }

    func testTheDay() {
        open(["-NexusTestClaudeDay"])
        theDay("light")
        app.buttons["claude-done-all"].firstMatch.tap()
        XCTAssertTrue(app.buttons["claude-tab-did"].firstMatch.isSelected, "Everything it did opens What it did")
    }

    func testTheDayInDark() {
        open(["-NexusTestClaudeDay", "-NexusTestDark"])
        theDay("dark")
    }

    func testTheFirstDay() {
        for dark in [false, true] {
            open(["-NexusTestNoClaudeDay"] + (dark ? ["-NexusTestDark"] : []))
            let empty = el("sweep-empty")
            XCTAssertTrue(empty.waitForExistence(timeout: 20), "no word on the first brief")
            XCTAssertTrue(empty.label.contains("first brief comes at"), "when it comes: \(empty.label)")
            XCTAssertFalse(app.buttons["did-undo"].firstMatch.exists, "nothing was done")
            sleep(1)
            shot(dark ? "none-dark" : "none-light")
            reach(el("did-empty"), "the thread doesn't say what lands on it")
        }
    }

    func testOnItsOwn() {
        for dark in [false, true] {
            open(["-NexusTestClaudeDay"] + (dark ? ["-NexusTestDark"] : []))
            let every = app.buttons["claude-next-all"].firstMatch
            reach(every, "no Every job")
            every.tap()
            XCTAssertTrue(app.buttons["claude-tab-jobs"].firstMatch.isSelected, "Every job opens On its own")
            XCTAssertTrue(el("bg-cap-spent").waitForExistence(timeout: 10), "no cap line")
            shot(dark ? "jobs-dark" : "jobs-light")
            let plan = app.buttons["job-mode-sweep-plan"].firstMatch
            reach(plan, "no Plan on the brief's row")
            XCTAssertGreaterThanOrEqual(plan.frame.height, 43, "a finger's height")
            shot(dark ? "jobs-rows-dark" : "jobs-rows-light")
            let off = app.buttons.matching(NSPredicate(format: "identifier == 'cloud-job' AND label CONTAINS 'Old briefing copy'")).firstMatch
            reach(off, "the cloud's job that is off isn't listed")
            XCTAssertTrue(off.label.contains("Off"), "it says it is off: \(off.label)")
            shot(dark ? "jobs-cloud-dark" : "jobs-cloud-light")
        }
    }
}

class ClaudeDayPhoneTests: ClaudeDayTests {
    override class var forPhone: Bool { true }

    /// One column on its side too: nothing beside anything.
    func testNothingIsWiderThanThePhone() {
        open(["-NexusTestClaudeDay"])
        let head = el("sweep-headline")
        XCTAssertTrue(head.waitForExistence(timeout: 20), "no headline")
        XCTAssertLessThanOrEqual(head.frame.maxX, app.windows.firstMatch.frame.maxX, "the headline is cut")
        XCTAssertLessThanOrEqual(el("claude-ask-go").frame.maxX, app.windows.firstMatch.frame.maxX, "the box to ask in is cut")
    }
}

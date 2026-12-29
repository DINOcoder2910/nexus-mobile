// covers: Sources/Claude/{ClaudeDay,ClaudeDraft,ClaudeDaySeed,ClaudePlace,ClaudeJobsList,ClaudeJobPages,ClaudeNow}.swift, NC/{Automations,ClaudeDay,ClaudeJobs,ReplyDraft}.swift
import XCTest

/// Claude › Today (its layout of Dec 28 2026): the brief's band, what needs him with the first drafted reply open, and Claude's day
/// beside them (under them on the iPhone), on a made day (`-NexusTestClaudeDay`) and on the first day, with no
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
        XCTAssertTrue(app.claudePlaceTabs.waitForExistence(timeout: 15), "the Claude place didn't open")
    }

    /// Swipes the page until `e` can be tapped.
    func reach(_ e: XCUIElement, _ why: String, in place: XCUIElement? = nil) {
        var swipes = 0
        while !(e.waitForExistence(timeout: 1) && e.isHittable) && swipes < 10 {
            // on the iPad Claude's day scrolls on its own at the side: the drag is there
            let w = place ?? app.windows.firstMatch
            let x = phone || place != nil ? 0.4 : 0.9
            let from = w.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.7))
            from.press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.35)), withVelocity: .default, thenHoldForDuration: 0.2)
            swipes += 1
        }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }

    /// The brief, the drafts to send, then the thread: next, now and what it did with Undo.
    func theDay(_ look: String) {
        let head = el("sweep-headline")
        XCTAssertTrue(head.waitForExistence(timeout: 20), "no headline")
        XCTAssertTrue(el("claude-status").waitForExistence(timeout: 5), "no line on what Claude watches")
        XCTAssertTrue(el("claude-status").label.contains("next brief"), "what it watches: \(el("claude-status").label)")
        XCTAssertTrue(el("claude-cost-bg").label.contains("0.42"), "what the background costs: \(el("claude-cost-bg").label)")
        XCTAssertEqual(app.buttons.matching(identifier: "sweep-need").count, 3, "what needs you")
        XCTAssertEqual(app.buttons.matching(identifier: "claude-draft").count, 1, "only the draft no need stands for")
        XCTAssertTrue(app.buttons.matching(identifier: "sweep-need").firstMatch.label.contains("Claude wrote a reply"), "the drafted reply shows on its need")
        XCTAssertTrue(el("need-words").exists, "the first drafted reply isn't open")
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
        XCTAssertTrue(app.claudeTabIsOpen("did", "What it did"), "Everything it did opens What it did")
    }

    func testTheDayInDark() {
        open(["-NexusTestClaudeDay", "-NexusTestDark"])
        theDay("dark")
    }

    /// Dec 28 2026: the open draft, on the pretend mailbox. Who it goes to, Not now folds it, Send waits with Undo, Undo gives its words
    /// back in the composer, and once it has gone the row says so.
    func testTheOpenDraft() {
        open(["-NexusTestClaudeDay", "-NexusTestMail", "-NexusTestDark"])
        let send = app.buttons["need-send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 20), "no Send on the open draft: \(el("need-why").exists ? el("need-why").label : "no reason")")
        XCTAssertTrue(el("need-to").label.contains("office@fenwick.example"), "who it goes to: \(el("need-to").label)")
        XCTAssertTrue(el("need-words").label.contains("That time works for me"), "the draft in Gmail, not what Claude noted: \(el("need-words").label)")
        sleep(1)
        shot("draft-dark")
        app.buttons["need-fold"].firstMatch.tap()
        XCTAssertTrue(send.waitForNonExistence(timeout: 5), "Not now left it open")
        app.buttons["need-see"].firstMatch.tap()
        XCTAssertTrue(send.waitForExistence(timeout: 15), "See the draft didn't open it")
        if !send.isHittable { app.swipeUp(velocity: .slow) }
        send.tap()
        let undo = app.buttons["need-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 8), "no Undo after Send")
        undo.tap()
        let again = app.buttons["mail-send"].firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 10), "Undo didn't give the words back")
        shot("draft-undone-dark")
        again.tap()
        let done = app.buttons.matching(NSPredicate(format: "identifier == 'sweep-need' AND label CONTAINS 'Answered'")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 30), "the row doesn't say it was answered")
        XCTAssertFalse(send.exists, "another Send came up by itself")
        shot("draft-sent-dark")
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
            XCTAssertTrue(app.claudeTabIsOpen("jobs", "On its own"), "Every job opens On its own")
            let list = el("claude-jobs-list")
            XCTAssertTrue(list.waitForExistence(timeout: 10), "On its own has no list")
            XCTAssertTrue(app.buttons["claude-background"].firstMatch.waitForExistence(timeout: 3) || el("bg-cap-spent").exists, "no way to All background work")
            shot(dark ? "jobs-dark" : "jobs-light")
            let brief = app.buttons["job-open-sweep"].firstMatch
            reach(brief, "the brief isn't in the list", in: list)
            brief.tap()
            let plan = app.buttons["job-mode-sweep-plan"].firstMatch
            reach(plan, "no Plan in the brief's own column", in: el("detail"))
            XCTAssertGreaterThanOrEqual(plan.frame.height, 43, "a finger's height")
            shot(dark ? "jobs-rows-dark" : "jobs-rows-light")
            let close = app.buttons["detail-close"].firstMatch
            if close.exists { close.tap() } else { app.navigationBars.buttons.element(boundBy: 0).tap() }
            sleep(1)
            let off = app.buttons.matching(NSPredicate(format: "identifier == 'cloud-job' AND label CONTAINS 'Old briefing copy'")).firstMatch
            reach(off, "the cloud's job that is off isn't listed", in: list)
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

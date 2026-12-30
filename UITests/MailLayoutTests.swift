// covers: Sources/Mail/{MailView,MailRows,MailHead,MailAnswer,MailNeedsView,MailNeedsLook}.swift, Sources/Kit/Panes.swift, NC/{MailBox,MailRow,MailNeeds,PanesPlan}.swift
import XCTest

/// Mail as redrawn on the iPad (Dec 28 2026): the lists, the conversations, and the open mail or Needs you with the most room. On the
/// pretend mailbox with more people waiting (-NexusTestMailBusy). MailLayoutPhoneTests is its iPhone twin. Screenshots "mail-pad-…".
final class MailLayoutTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestMail", "-NexusTestMailBusy", "-nexus-mail-tab-2", "all"] + more)
        tapSidebarRow("sidebar-mail", in: app)
        XCTAssertTrue(app.el("mail-row-t1").waitForExistence(timeout: 20), "the Inbox didn't show")
        XCTAssertTrue(app.el("mail-needs-says").waitForExistence(timeout: 15), "with no mail open the side isn't Needs you")
        sleep(1)
    }

    /// Mr Lopez's mail, the oldest there: the list builds only the rows on screen, so it is slid up to it (by its own column, which
    /// is not the one a swipe on the window's middle moves).
    private func openMrLopez() {
        let row = app.el("mail-row-t11"), win = app.windows.firstMatch
        let x: CGFloat = app.el("mail-row-t1").frame.midX - win.frame.minX
        let from = win.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.75)).withOffset(CGVector(dx: x, dy: 0))
        let to = win.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.45)).withOffset(CGVector(dx: x, dy: 0))
        for _ in 0..<6 where !(row.waitForExistence(timeout: 1) && row.frame.maxY < win.frame.maxY - 40) {
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(row.exists, "Mr Lopez's mail isn't in the Inbox")
        row.tap()
    }

    func testNeedsYouThenReading() {
        open(["-NexusTestDark"])
        for kind in ["reply", "due", "draft"] { XCTAssertTrue(app.el("mail-needs-\(kind)").exists, "Needs you has no \(kind)") }
        checkMailRows(app)
        XCTAssertTrue(app.el("mail-band").exists, "no day over the conversations")
        // the draft from the spring and the empty one are only counted
        let old = app.el("mail-needs-old")
        XCTAssertTrue(old.waitForExistence(timeout: 5), "the older drafts aren't counted")
        XCTAssertEqual(old.label, "2 older or empty drafts")
        XCTAssertFalse(app.el("mail-needs-row-draft-draft:old1").exists, "a draft from the spring still asks to be finished")
        tableShot("mail-pad-normal-dark-needs")

        openMrLopez()
        XCTAssertTrue(app.el("mail-subject").waitForExistence(timeout: 15), "the mail didn't open")
        checkMailSigns(app)
        let box = app.buttons["mail-reply-box"].firstMatch
        XCTAssertTrue(box.isHittable && box.label.contains("Reply to Mr Lopez"), "the answer box isn't in view: \(box.label)")
        XCTAssertTrue(app.buttons["mail-forward"].firstMatch.isHittable && app.el("mail-answer-claude").isHittable, "no Forward or Claude in the box")
        // (against the window: a row of the list gives itself 610 points where 305 show)
        let wide = app.windows.firstMatch.frame.width
        XCTAssertGreaterThan(app.el("mail-thread").frame.width, wide * 0.45, "the mail hasn't the most room")
        tableShot("mail-pad-normal-dark-reading")
        app.buttons["detail-close"].firstMatch.tap()
        XCTAssertTrue(app.el("mail-needs-says").waitForExistence(timeout: 8), "Close didn't bring back Needs you")
    }

    /// Gmail asks for a wait: a quiet line over what was kept, and the rest comes by itself.
    func testGmailNeedsAMinute() {
        app.launchForTables(["-NexusTestMail", "-NexusTestMailBusy", "-nexus-mail-tab-2", "all", "-NexusTestDark", "-NexusTestMailSlow"])
        tapSidebarRow("sidebar-mail", in: app)
        let slow = app.el("mail-slow")
        XCTAssertTrue(slow.waitForExistence(timeout: 20), "nothing says Gmail needs a minute")
        XCTAssertFalse(app.el("mail-error").exists, "a wait is shown as an error")
        tableShot("mail-pad-normal-dark-slow")
        XCTAssertTrue(slow.waitForNonExistence(timeout: 25), "the list wasn't read again by itself")
        XCTAssertTrue(app.el("mail-row-t1").waitForExistence(timeout: 10), "the Inbox didn't come")
        sleep(1)
        checkMailRows(app)
    }

    func testAWaitingDraft() {
        open(["-NexusTestDark"])
        app.el("mail-row-t1").tap()
        checkWaitingDraft(app)
        tableShot("mail-pad-normal-dark-draft")
        app.buttons["mail-finish-draft"].firstMatch.tap()
        XCTAssertTrue(app.textFields["mail-to"].firstMatch.waitForExistence(timeout: 10), "Finish and send didn't open the draft to look over")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        checkMailRows(app)
        let news = app.el("mail-row-t2")
        XCTAssertFalse(news.label.contains("three new chemistry papers"), "Compact still says a mail's first words: \(news.label)")
        tableShot("mail-pad-compact-dark-needs")
        openMrLopez()
        XCTAssertTrue(app.buttons["mail-reply-box"].firstMatch.waitForExistence(timeout: 15) && app.buttons["mail-reply-box"].firstMatch.isHittable, "the answer box isn't in view")
        tableShot("mail-pad-compact-dark-reading")
    }

    func testLight() {
        open()
        tableShot("mail-pad-normal-light-needs")
        app.el("mail-row-t1").tap()
        checkWaitingDraft(app)
        tableShot("mail-pad-normal-light-draft")
    }

    func testTurnedItKeepsTheMail() {
        open(["-NexusTestDark"])
        openMrLopez()
        XCTAssertTrue(app.el("mail-subject").waitForExistence(timeout: 15))
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssertTrue(app.el("mail-subject").waitForExistence(timeout: 8), "turning the iPad lost the open mail")
        XCTAssertTrue(app.buttons["mail-reply-box"].firstMatch.isHittable, "upright, the answer box isn't in view")
        tableShot("mail-pad-portrait-dark-reading")
        app.buttons["detail-close"].firstMatch.tap()
        // (upright an 11-inch iPad has no room for the left column: the same lists are the menu over the mail)
        if !app.el("mail-lists").exists {
            let menu = app.buttons["mail-views"].firstMatch
            XCTAssertTrue(menu.waitForExistence(timeout: 8) && menu.isHittable, "upright, nothing leads to the other lists")
            menu.tap()
        }
        app.buttons["mail-view-flagged"].firstMatch.tap()
        XCTAssertTrue(app.el("mail-row-t2").waitForNonExistence(timeout: 10), "Needs reply lists the newsletter")
        XCTAssertFalse(app.el("mail-row-t1").label.contains("Needs reply"), "a row says the name of its own list")
    }
}

// MARK: what holds on both devices

/// No row says more than one of the labels.
func checkMailRows(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'mail-row-t'")).allElementsBoundByIndex
    XCTAssertGreaterThan(rows.count, 3, "too few rows to look at", file: file, line: line)
    for r in rows {
        let said = ["Needs reply", "Due ", "Deadline", "Waiting", " to add"].filter { r.label.contains($0) }
        XCTAssertLessThanOrEqual(said.count, 1, "more than one label: \(r.label)", file: file, line: line)
    }
    XCTAssertTrue(app.buttons["mail-row-t1"].firstMatch.label.contains("Needs reply"), "the mail he owes an answer doesn't say so", file: file, line: line)
}

/// The small signs over an open mail.
func checkMailSigns(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    // (on the iPhone they are in the bar, the ones pressed less in its ⋯)
    let phone = UIDevice.current.userInterfaceIdiom == .phone
    for id in ["mail-archive", "mail-snooze", "mail-more"] + (phone ? [] : ["mail-star", "mail-task", "mail-suggest"]) {
        XCTAssertTrue(app.buttons[id].firstMatch.waitForExistence(timeout: 5) && app.buttons[id].firstMatch.isHittable, "no \(id) over the mail", file: file, line: line)
    }
}

/// Presses one of them that the iPhone keeps in ⋯.
func pressMailSign(_ app: XCUIApplication, _ id: String, file: StaticString = #filePath, line: UInt = #line) {
    if UIDevice.current.userInterfaceIdiom == .phone { app.buttons["mail-more"].firstMatch.tap() }
    let sign = app.buttons[id].firstMatch
    XCTAssertTrue(sign.waitForExistence(timeout: 8), "no \(id)", file: file, line: line)
    sign.tap()
}

/// The draft stands in the answer box with its first words, and not a second time among the messages.
func checkWaitingDraft(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let words = app.buttons["mail-draft-words"].firstMatch
    XCTAssertTrue(words.waitForExistence(timeout: 15), "the draft isn't in the answer box", file: file, line: line)
    XCTAssertTrue(words.label.contains("That time works for me"), "its first words: \(words.label)", file: file, line: line)
    let finish = app.buttons.matching(identifier: "mail-finish-draft")
    XCTAssertEqual(finish.count, 1, "the draft shows twice", file: file, line: line)
    XCTAssertTrue(finish.firstMatch.isHittable, "Finish and send isn't in view", file: file, line: line)
    for id in ["mail-reply", "mail-reply-all", "mail-forward"] { XCTAssertTrue(app.buttons[id].firstMatch.isHittable, "no \(id) in the box", file: file, line: line) }
}

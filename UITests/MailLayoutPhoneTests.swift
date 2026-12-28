// covers: Sources/Mail/{MailView,MailRows,MailHead,MailAnswer,MailNeedsView,MailNeedsLook}.swift, Sources/Kit/Panes.swift, NC/{MailBox,MailRow,MailNeeds,PanesPlan}.swift
import XCTest

/// Mail as redrawn on the iPhone (MailLayoutTests' twin): the list with its menu and tabs, a mail as a page, and Needs you from its line
/// over the Inbox. Screenshots "mail-phone-…".
final class MailLayoutPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestMail", "-NexusTestMailBusy", "-nexus-mail-tab-2", "all"] + more)
        app.openPlace("mail", "go-p-mail") // (sidebar-mail is Go's own tile, under the box: the tap landed on a result)
        XCTAssertTrue(app.el("mail-row-t1").waitForExistence(timeout: 20), "the Inbox didn't show")
        XCTAssertTrue(app.buttons["mail-needs-open"].firstMatch.waitForExistence(timeout: 15), "no Needs you line over the Inbox")
        sleep(1)
    }
    private func pick(_ id: String) {
        app.el(id).tap()
        XCTAssertTrue(app.el("mail-subject").waitForExistence(timeout: 15), "the mail didn't open")
        sleep(1)
    }
    private func back() { app.navigationBars.buttons.element(boundBy: 0).tap() }

    func testListReadingAndNeedsYou() {
        open(["-NexusTestDark"])
        checkMailRows(app)
        for id in ["mail-views", "mail-tab-all", "mail-new", "mail-bar-more"] { XCTAssertTrue(app.buttons[id].firstMatch.isHittable, "no \(id)") }
        tableShot("mail-phone-normal-dark")
        pick("mail-row-t2")
        checkMailSigns(app)
        let box = app.buttons["mail-reply-box"].firstMatch
        XCTAssertTrue(box.isHittable && box.label.contains("Reply to Study Weekly"), "the answer box isn't in view: \(box.label)")
        XCTAssertTrue(app.buttons["mail-forward"].firstMatch.isHittable && app.el("mail-answer-claude").isHittable, "no Forward or Claude in the box")
        tableShot("mail-phone-normal-dark-reading")
        back()
        let line = app.buttons["mail-needs-open"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 8))
        line.tap()
        XCTAssertTrue(app.el("mail-needs-says").waitForExistence(timeout: 8), "the line didn't open Needs you")
        sleep(1)
        tableShot("mail-phone-normal-dark-needs")
        app.buttons["mail-needs-back"].firstMatch.tap()
        XCTAssertTrue(app.el("mail-row-t1").waitForExistence(timeout: 8), "the way back isn't the Inbox")
    }

    func testAWaitingDraft() {
        open(["-NexusTestDark"])
        pick("mail-row-t1")
        checkWaitingDraft(app)
        tableShot("mail-phone-normal-dark-draft")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        checkMailRows(app)
        tableShot("mail-phone-compact-dark")
    }

    func testLight() {
        open()
        pick("mail-row-t1")
        checkWaitingDraft(app)
        tableShot("mail-phone-normal-light-draft")
    }
}

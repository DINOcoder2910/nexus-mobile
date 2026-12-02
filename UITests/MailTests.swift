// covers: Sources/Mail/**, NC/MailBox.swift
import XCTest
import UIKit

/// Mail on the iPad (this class) and the iPhone (MailPhoneTests), with the pretend mailbox (-NexusTestMail, Sources/Mail/MailService.swift
/// MailFake) standing in for the hub: the sidebar's Mail, the Inbox with who wrote and what is unread, Claude Duet's Needs reply and its
/// draft with Finish and send, a reply to all that leaves me out, and Send. "mail-…" / "phone-mail-…" screenshots are in ui-check's log.
class MailTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func launch(_ extra: [String] = []) {
        app.launchArguments = ["-NexusTestMail"] + extra
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 5) { sample.tap() }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// The sidebar's Mail row (under More on the iPhone), opened.
    func openMail() {
        if phone {
            let more = app.tabBars.buttons["More"]
            XCTAssertTrue(more.waitForExistence(timeout: 20), "no More tab")
            more.tap()
        }
        var row = app.buttons["sidebar-mail"].firstMatch
        if !row.waitForExistence(timeout: 15) { row = app.buttons["Mail"].firstMatch }
        // the iPhone's More list is a table, the iPad's sidebar a collection view; swipe whichever is there
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 8 {
            if app.collectionViews.firstMatch.exists { app.collectionViews.firstMatch.swipeUp() }
            else if app.tables.firstMatch.exists { app.tables.firstMatch.swipeUp() }
            else { app.swipeUp() }
            swipes += 1
        }
        XCTAssertTrue(row.exists, "no Mail row in the sidebar")
        row.tap()
    }

    func element(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func testMail() {
        launch()
        openMail()
        let meeting = element("mail-row-t1")
        XCTAssertTrue(meeting.waitForExistence(timeout: 20), "the meeting mail isn't in the Inbox")
        XCTAssertTrue(element("mail-row-t3").exists, "the class mail isn't in the Inbox")
        XCTAssertFalse(element("mail-row-t4").exists, "sent mail shows in the Inbox")
        sleep(1)
        shot("mail-1-inbox")

        // Duet's list
        let duet = element("mail-view-flagged")
        XCTAssertTrue(duet.exists, "no Needs reply")
        duet.tap()
        XCTAssertTrue(meeting.waitForExistence(timeout: 10), "Needs reply doesn't list the meeting mail")
        XCTAssertFalse(element("mail-row-t3").exists, "Needs reply lists the class mail")

        // the conversation: Duet's label and its draft
        meeting.tap()
        XCTAssertTrue(element("mail-subject").waitForExistence(timeout: 15), "the conversation didn't open")
        XCTAssertTrue(element("mail-flagged").exists, "Duet's label doesn't show")
        // by its id, or by its words (a card's own id once hid the button's on the runner)
        let finish = element("mail-finish-draft").exists ? element("mail-finish-draft") : app.buttons["Finish and send"].firstMatch
        let reader = element("mail-subject")
        var swipes = 0
        while !(finish.exists && finish.isHittable) && swipes < 4 { reader.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(element("mail-finish-draft").exists || app.buttons["Finish and send"].exists, "Duet's draft has no Finish and send")
        shot("mail-2-reading")

        // reply to all: everyone but me
        let all = element("mail-reply-all")
        swipes = 0
        while !(all.exists && all.isHittable) && swipes < 6 { app.swipeDown(velocity: .slow); swipes += 1 }
        all.tap()
        let to = app.textFields["mail-to"].firstMatch
        XCTAssertTrue(to.waitForExistence(timeout: 10), "the composer didn't open")
        let toValue = to.value as? String ?? ""
        XCTAssertTrue(toValue.contains("office@doshi.example"), "To isn't the sender: \(toValue)")
        let cc = app.textFields["mail-cc"].firstMatch
        let ccValue = cc.value as? String ?? ""
        XCTAssertTrue(ccValue.contains("umaima@example.com") && !ccValue.contains("me@example.com"), "Cc isn't everyone but me: \(ccValue)")
        let body = app.textViews["mail-body"].firstMatch
        body.tap()
        body.typeText("We will be there at 5.")
        shot("mail-3-reply-all")
        app.buttons["mail-send"].firstMatch.tap()
        var waits = 0
        while to.exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(to.exists, "the composer is still open after Send")
        // answered: Duet's label came off
        XCTAssertTrue(element("mail-thread").waitForExistence(timeout: 10), "back on the conversation")
        waits = 0
        while element("mail-flagged").exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(element("mail-flagged").exists, "Needs reply is still on after the reply")
        shot("mail-4-sent")
    }

    /// Search: the tap filters are Gmail's search words; a saved search lands in the data folder (mail/searches.yaml) and shows with the lists.
    func testMailSearch() {
        launch()
        openMail()
        XCTAssertTrue(element("mail-row-t1").waitForExistence(timeout: 20), "the meeting mail isn't in the Inbox")
        let unread = element("mail-chip-unread")
        XCTAssertTrue(unread.waitForExistence(timeout: 10), "no Unread filter")
        unread.tap()
        var waits = 0
        while element("mail-row-t1").exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(element("mail-row-t1").exists, "Unread still lists the read meeting mail")
        XCTAssertTrue(element("mail-row-t3").exists && element("mail-row-t2").exists, "Unread lost the unread mail")
        element("mail-chip-files").tap()
        waits = 0
        while element("mail-row-t2").exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(element("mail-row-t2").exists, "Attachments still lists the newsletter")
        XCTAssertTrue(element("mail-row-t3").exists, "Attachments lost the class mail")
        sleep(1)
        shot("mail-6-filters")

        // save it
        let save = element("mail-save-search")
        XCTAssertTrue(save.waitForExistence(timeout: 10), "no Save search")
        save.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no name box")
        field.tap()
        field.typeText("Class files")
        app.alerts.buttons["Save"].firstMatch.tap()
        let saved = element("mail-saved")
        XCTAssertTrue(saved.waitForExistence(timeout: 10), "the saved search doesn't show with the lists")
        XCTAssertTrue(element("mail-unsave").waitForExistence(timeout: 5), "the search doesn't show as saved")
        // back to the Inbox, then the saved search again
        element("mail-view-inbox").tap()
        XCTAssertTrue(element("mail-row-t1").waitForExistence(timeout: 10), "the Inbox didn't come back")
        saved.tap()
        waits = 0
        while element("mail-row-t1").exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(element("mail-row-t1").exists, "the saved search didn't run")
        XCTAssertTrue(element("mail-row-t3").exists, "the saved search lost the class mail")
        sleep(1)
        shot("mail-7-saved-search")
        element("mail-unsave").tap()
        waits = 0
        while saved.exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(saved.exists, "the saved search is still there after removing it")
    }

    func testMailDark() {
        launch(["-NexusTestDark"])
        openMail()
        let meeting = element("mail-row-t1")
        XCTAssertTrue(meeting.waitForExistence(timeout: 20), "the meeting mail isn't in the Inbox")
        if !phone {
            element("mail-row-t3").tap()
            XCTAssertTrue(element("mail-attachment").waitForExistence(timeout: 15), "the class mail's PDF isn't shown")
        }
        sleep(1)
        shot("mail-5-dark")
    }
}

final class MailPhoneTests: MailTests {
    override class var forPhone: Bool { true }
}

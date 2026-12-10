// covers: Sources/Notices/*.swift, Sources/Reminders/ReminderCenter.swift, NC/SampleFolder.swift
import XCTest
import UIKit

/// Notifications (Dec 10 2026, the laptop's Notifications place and focus modes), on sample data: Claude's morning sweep (what needs
/// you, worth knowing), what Claude did on its own (a task from WhatsApp, a reply drafted to a mail, its words shown, never sent),
/// Study turned on for an hour and off again, and the modes' editor letting Mail through Study. All of it is the shared backend's
/// (watch.rs, focusmodes.rs). Screenshots are "notices-…" (iPad) and "phone-notices-…" (iPhone) in the ui-check log.
class NoticesPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up after the sample data")
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-notices-" : "notices-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Notifications: the bell at the sidebar's foot (iPad), a row under More (iPhone)
    func openNotices() {
        if phone {
            let more = app.tabBars.buttons["More"]
            XCTAssertTrue(more.waitForExistence(timeout: 20), "no More tab")
            more.tap()
        }
        let row = app.buttons["sidebar-notices"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no Notifications in the sidebar")
        let list = app.collectionViews.firstMatch
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 8 { list.swipeUp(); swipes += 1 }
        row.tap()
        XCTAssertTrue(app.navigationBars["Notifications"].waitForExistence(timeout: 15), "Notifications didn't open")
    }

    func testSweepWhatClaudeDidAndFocusModes() {
        openNotices()
        // the focus modes: none on, the three built in to turn on
        XCTAssertTrue(app.staticTexts["No focus mode on"].waitForExistence(timeout: 15), "the focus row")
        XCTAssertTrue(app.buttons["focus-hour-study"].exists, "Study for an hour")
        // Claude's morning sweep
        let head = el("sweep-headline")
        XCTAssertTrue(head.waitForExistence(timeout: 15), "no sweep headline")
        XCTAssertTrue(head.label.contains("redox worksheet Monday"), "the sweep's headline: \(head.label)")
        XCTAssertEqual(app.buttons.matching(identifier: "sweep-need").count, 2, "what needs you")
        shot("1-sweep")
        // what Claude did on its own, further down
        let draft = app.staticTexts["Drafted a reply to Ms Rao in Gmail"].firstMatch
        var swipes = 0
        while !(draft.exists && draft.isHittable) && swipes < 4 { app.collectionViews.firstMatch.swipeUp(); swipes += 1 }
        XCTAssertTrue(draft.exists, "the reply Claude drafted")
        XCTAssertTrue(app.staticTexts["Monday works, thank you! I will bring it to class."].exists, "the draft's words, never sent")
        XCTAssertTrue(app.staticTexts["Added “Send Mr K the integration set” to the Inbox"].exists, "the task Claude added")
        shot("2-did")
        // Study for an hour, then off
        while !app.buttons["focus-hour-study"].isHittable && swipes > -4 { app.collectionViews.firstMatch.swipeDown(); swipes -= 1 }
        app.buttons["focus-hour-study"].tap()
        XCTAssertTrue(app.staticTexts["Study is on"].waitForExistence(timeout: 10), "Study turned on")
        XCTAssertTrue(app.buttons["focus-off"].exists, "and Turn off")
        shot("3-study-on")
        // the editor: Mail gets through Study
        app.buttons["focus-edit"].tap()
        let save = app.buttons["focus-save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10), "the modes' editor")
        let mail = app.switches["focus-kind-mail"].firstMatch
        XCTAssertTrue(mail.waitForExistence(timeout: 5), "Mail's switch in Study")
        XCTAssertEqual(mail.value as? String, "0", "Study holds mail at first")
        mail.tap()
        shot("4-editor")
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), "the editor closed after Save")
        app.buttons["focus-off"].tap()
        XCTAssertTrue(app.staticTexts["No focus mode on"].waitForExistence(timeout: 10), "off again")
    }
}

class NoticesPhoneTests: NoticesPadTests {
    override class var forPhone: Bool { true }
}

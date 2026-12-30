// covers: Sources/Notices/{NoticesScreen,FocusModesView}.swift, Sources/Reminders/ReminderCenter.swift, NC/SampleFolder.swift
import XCTest
import UIKit

/// Notifications (Dec 10 2026, the laptop's Notifications place and focus modes), on sample data: the way to the Claude place (its
/// whole brief and what it did are there since Dec 21 2026), Study turned on for an hour and off again, and the modes' editor letting Mail through Study. All of it is the shared backend's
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
        if sample.offered(timeout: 10) { sample.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up after the sample data")
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
        // a timer an earlier class left running on this simulator (StudyFriendsTests' study session) turns Study on by itself,
        // so the focus row read "Study is on" and Study's own buttons were gone (train 13 run 1): stop it first
        let stop = app.buttons["Stop the timer"].firstMatch
        if stop.waitForExistence(timeout: 2) { stop.tap(); sleep(1) }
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

    /// The focus modes' list, in the sheet Notifications' Focus modes opens (Dec 23 2026)
    var list: XCUIElement {
        let named = app.collectionViews["focus-list"].firstMatch
        return named.exists ? named : app.collectionViews.element(boundBy: app.collectionViews.count - 1)
    }

    /// Scrolls that list until the element is on screen (rows below the fold aren't in the tree until then).
    func reach(_ e: XCUIElement, down: Bool) {
        var n = 0
        while !(e.exists && e.isHittable) && n < 8 {
            if down { list.swipeUp(velocity: .slow) } else { list.swipeDown(velocity: .slow) }
            n += 1
        }
    }

    /// Notifications: the bell at the sidebar's foot (iPad), by its link (iPhone)
    func openNotices() {
        if phone {
            // a tile on Go since Dec 10 2026
            XCTAssertTrue(app.goStraight(to: "nexus://notices", until: app.navigationBars["Notifications"]), "Notifications didn't open")
            return
        }
        let row = app.buttons["sidebar-notices"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no Notifications in the sidebar")
        row.tap()
        XCTAssertTrue(app.navigationBars["Notifications"].waitForExistence(timeout: 15), "Notifications didn't open")
    }

    /// What the focus row says with no mode turned on: Sleep's schedule (23:00-06:30, built in) turns it on at night, and the
    /// check runs at any hour (train 12 run 9 ran at 01:00 and found "Sleep is on")
    var idle: String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let m = (c.hour ?? 12) * 60 + (c.minute ?? 0)
        return (m >= 23 * 60 || m < 6 * 60 + 30) ? "Sleep is on" : "No focus mode on"
    }

    func testClaudeRowAndFocusModes() {
        openNotices()
        // Claude's brief stands here in short; the whole of it and what it did are in the Claude place (ClaudePlaceTests)
        let claude = el("notices-claude")
        // (on the iPhone the brief is one line but in the morning, until it is read)
        let line = app.buttons["fold-brief"].firstMatch
        if phone, line.waitForExistence(timeout: 15), line.value as? String == "Closed" { line.tap() }
        XCTAssertTrue(claude.waitForExistence(timeout: 15), "no Open Claude by the brief")
        shot("1-claude-row")
        // the arrow by the moon; on the iPhone a line in the bar's ⋯
        let more = app.buttons["notices-more-menu"].firstMatch
        if phone {
            XCTAssertTrue(more.waitForExistence(timeout: 15), "no ⋯ in the bar")
            more.tap()
        }
        let modes = app.buttons["notices-focus"].firstMatch
        XCTAssertTrue(modes.waitForExistence(timeout: 15), "no Focus modes in the bar")
        modes.tap()
        // the focus modes: none on, the three built in to turn on
        XCTAssertTrue(app.staticTexts[idle].waitForExistence(timeout: 15), "the focus row (\(idle))")
        XCTAssertTrue(app.buttons["focus-hour-study"].exists, "Study for an hour")
        // Study for an hour, then off
        let hour = app.buttons["focus-hour-study"].firstMatch
        reach(hour, down: false)
        hour.tap()
        XCTAssertTrue(app.staticTexts["Study is on"].waitForExistence(timeout: 10), "Study turned on")
        XCTAssertTrue(app.buttons["focus-off"].exists, "and Turn off")
        shot("3-study-on")
        // the editor: Mail gets through Study (Do not disturb's section comes first, so Study's switch is further down the form)
        let edit = app.buttons["focus-edit"].firstMatch
        reach(edit, down: true)
        edit.tap()
        let save = app.buttons["focus-save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10), "the modes' editor")
        let mail = app.switches["focus-kind-study-mail"].firstMatch
        let form = app.collectionViews["focus-editor"].exists ? app.collectionViews["focus-editor"] : app.collectionViews.element(boundBy: app.collectionViews.count - 1)
        var n = 0
        while !(mail.exists && mail.isHittable) && n < 10 { form.swipeUp(velocity: .slow); n += 1 }
        XCTAssertTrue(mail.exists, "Mail's switch in Study")
        XCTAssertEqual(mail.value as? String, "0", "Study holds mail at first")
        mail.tap()
        shot("4-editor")
        // the small model (Dec 23): off, never offered on Do not disturb; on, it takes his own words. (A Form's switch flips at its right end.)
        XCTAssertFalse(app.switches["focus-model-dnd"].exists, "nothing gets through Do not disturb")
        let model = app.switches["focus-model-study"].firstMatch
        n = 0
        while !(model.exists && model.isHittable) && n < 10 { form.swipeUp(velocity: .slow); n += 1 }
        XCTAssertTrue(model.exists, "the model's switch in Study")
        XCTAssertEqual(model.value as? String, "0", "off until he turns it on")
        model.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let brief = app.descendants(matching: .any).matching(identifier: "focus-brief-study").firstMatch
        XCTAssertTrue(brief.waitForExistence(timeout: 10), "his own words, once it is on")
        shot("5-editor-model")
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), "the editor closed after Save")
        let off = app.buttons["focus-off"].firstMatch
        reach(off, down: false)
        app.buttons["focus-off"].tap()
        // at night Turn off may also hold Sleep off until its end: either way no mode the test turned on
        let offAgain = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "exists == true"), evaluatedWith: app.staticTexts.matching(NSPredicate(format: "label == %@ OR label == 'No focus mode on'", idle)).firstMatch)], timeout: 10) == .completed
        XCTAssertTrue(offAgain, "off again (\(idle))")
        app.buttons["focus-done"].firstMatch.tap()
        let bar = phone ? more : modes
        XCTAssertTrue(bar.waitForExistence(timeout: 10) && bar.isHittable, "Done goes back to Notifications")
    }
}

class NoticesPhoneTests: NoticesPadTests {
    override class var forPhone: Bool { true }
}

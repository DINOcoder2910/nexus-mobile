// covers: Sources/Screens/{LookAlikesCard,TasksView,InboxFiling,WorkstreamView}.swift
import XCTest

/// Round 6 of the planning improvements on the iPad (Dec 4 2026), on sample data: the Tasks' Untouched lens, Look-alikes above
/// the All lens (Keep this deletes the other, Undo on the bar brings it back), and the Inbox rows' From chip and "N days here".
/// Round 7: Shortest first. Screenshots ("plan6-…", "plan7-…") are printed in the UI check log. Skips itself on the iPhone.
final class PlanHelpersPadTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func launch(_ args: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        // a cold simulator can drop the first tap (docs/ci-lessons.md, Nov 22); a hook makes the sample itself
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: args.isEmpty ? 20 : 5) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "Today isn't up")
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
    }

    func testLookAlikesAndUntouched() {
        launch()
        let row = app.staticTexts["Tasks"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "the sidebar isn't up")
        row.tap()
        XCTAssertTrue(el("tasks").waitForExistence(timeout: 15), "the Tasks screen isn't up")
        let card = el("look-alikes")
        XCTAssertTrue(card.waitForExistence(timeout: 10), "Look-alikes shows the two Ms Rivera tasks")
        shot("plan6-look-alikes")
        // Dec 20 2026: the two are live task rows, and the card offers Merge into one and Not the same (no more Keep this)
        XCTAssertTrue(el("look-alike-task").exists, "the pair isn't drawn as task rows")
        XCTAssertTrue(el("look-alike-will").exists, "no Merged it will have line")
        let merge = el("look-alike-merge")
        // (the line of days stands over it)
        if !merge.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(merge.isHittable, "Merge into one can be tapped")
        merge.tap()
        // the Undo bar goes after 5 seconds: tap it first, then look (waiting 3 s for the card to go used most of that time on CI)
        // each query is a snapshot that can take seconds on a slow runner, so nothing is asked between seeing Undo and tapping it
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 6), "the Undo bar after Merge into one")
        undo.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 10), "Undo brings the other back")
        let notSame = el("look-alike-not")
        XCTAssertTrue(notSame.waitForExistence(timeout: 5), "no Not the same")
        notSame.tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 6), "the Undo bar after Not the same")
        undo.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 10), "Undo of Not the same brings the pair back")
        shot("plan6-look-alikes-back")
        let quiet = el("lens-Untouched")
        XCTAssertTrue(quiet.waitForExistence(timeout: 5), "the Untouched lens is there")
        quiet.tap()
        sleep(1)
        shot("plan6-untouched")
        // round 7: Shortest first sorts by estimate
        el("lens-All").tap()
        sleep(1)
        el("tasks-filter").tap()
        let short = el("tasks-short")
        XCTAssertTrue(short.waitForExistence(timeout: 5), "Shortest first is in the Filter panel")
        short.tap()
        el("filter-done").tap()
        sleep(1)
        shot("plan7-shortest-first")
        let off = el("used-short")
        XCTAssertTrue(off.waitForExistence(timeout: 4), "Shortest first isn't a chip under the controls")
        off.tap()
    }

    func testInboxFromAndAge() {
        // the sample's mail slip back in the Inbox: an earlier class on this simulator may have filed it (docs/ci-lessons.md, Dec 11)
        launch(["-NexusTestInboxSlip"])
        // (never the row's words: they can stand under the icons at the sidebar's foot, and the tap opened Money, train 20)
        tapSidebarRow("sidebar-Inbox", in: app)
        let slip = app.staticTexts.matching(NSPredicate(format: "identifier == 'inbox-old' AND label == 'From Mail, 24 days here'")).firstMatch
        XCTAssertTrue(slip.waitForExistence(timeout: 15), "the slip from mail doesn't say so, or how long it waited")
        slip.tap()
        XCTAssertTrue(el("inbox-via").waitForExistence(timeout: 8), "picked, it doesn't say it came from Mail")
        shot("plan6-inbox")
    }
}

// covers: Sources/Screens/{ToSortView,WorkstreamView,InboxFiling,RadarCard,DropView}.swift, Sources/App.swift
import XCTest
import UIKit

/// To sort (Dec 2026, flow map suggestion 3) on the iPad (this class) and the iPhone (ToSortPhoneTests): the Inbox is one queue of
/// what waits on him to decide. On sample data with Drop/ as a sync leaves it (-NexusTestDrop) and the radar's mail and class group
/// (-NexusTestRadar): the Inbox opens as To sort with To confirm, the tasks to place and New in Drop, and no strip of links on top;
/// Make a task settles a date, Leave them in Drop clears the new files. "tosort-…" / "phone-tosort-…" screenshots in ui-check's log.
class ToSortTests: XCTestCase {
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

    func testToSort() {
        app.launchArguments = ["-NexusTestDrop", "-NexusTestRadar"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 5) { sample.tap() }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }

        if phone {
            let tab = app.tabBars.buttons["Inbox"]
            XCTAssertTrue(tab.waitForExistence(timeout: 20), "no Inbox tab")
            tab.tap()
        } else {
            let inbox = el("sidebar-Inbox")
            XCTAssertTrue(inbox.waitForExistence(timeout: 20), "no Inbox in the sidebar")
            let list = app.collectionViews.firstMatch
            var swipes = 0
            while !(inbox.exists && inbox.isHittable) && swipes < 8 { list.swipeUp(velocity: .slow); swipes += 1 }
            inbox.tap()
        }
        XCTAssertTrue(app.staticTexts["To sort"].firstMatch.waitForExistence(timeout: 15), "the Inbox isn't To sort")
        XCTAssertFalse(el("inbox-strip").exists, "the strip of links is still on top")
        XCTAssertTrue(el("tosort-confirm-mail|radar1|s1").waitForExistence(timeout: 15), "To confirm isn't in To sort")
        sleep(1)
        shot("tosort-1")

        // Make a task settles the worksheet; the row goes
        let add = app.buttons["tosort-confirm-add-mail|radar1|s1"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "no Make a task on To confirm")
        add.tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: el("tosort-confirm-mail|radar1|s1"))
        waitForExpectations(timeout: 10)

        // New in Drop sits under To confirm: on a landscape iPad it can start below the screen, where a List has no rows in the
        // tree, so the list is swiped to it (docs/ci-lessons.md, Dec 11)
        let photo = app.buttons["tosort-drop-IMG_0042.jpg"].firstMatch
        var swipes = 0
        while !photo.waitForExistence(timeout: swipes == 0 ? 10 : 2) && swipes < 6 { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(photo.exists, "the photo from Duo isn't under New in Drop")
        shot("tosort-drop")

        // Leave them in Drop: no longer new here
        let leave = app.buttons["tosort-drop-leave"].firstMatch
        var tries = 0
        while !(leave.exists && leave.isHittable) && tries < 8 { app.swipeUp(velocity: .slow); tries += 1 }
        XCTAssertTrue(leave.exists, "no Leave them in Drop")
        leave.tap()
        expectation(for: gone, evaluatedWith: app.buttons["tosort-drop-IMG_0042.jpg"].firstMatch)
        waitForExpectations(timeout: 10)
        sleep(1)
        shot("tosort-2")
    }
}

final class ToSortPhoneTests: ToSortTests {
    override class var forPhone: Bool { true }
}

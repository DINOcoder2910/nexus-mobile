// covers: Sources/Inbox/**, Sources/Screens/{ToSortView,InboxFiling,RadarCard,DropView,DropDesk}.swift, Sources/App.swift, NC/TaskPlace.swift, NC/AskBack.swift
import XCTest
import UIKit

/// The Inbox's own things on the iPad (this class) and the iPhone (ToSortPhoneTests): it is one queue of
/// what waits on him to decide. On sample data with Drop/ as a sync leaves it (-NexusTestDrop) and the radar's mail and class group
/// (-NexusTestRadar): the Inbox has Tasks to place, Dates to confirm and New files, and no strip of links on top;
/// Add settles a date, Leave in Drop clears the new files. (Filing one after the other: InboxLayoutTests.) "tosort-…" / "phone-tosort-…" screenshots in ui-check's log.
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
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestDrop", "-NexusTestRadar"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) { sample.tap() }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        ask.answerIfAsked()

        if phone {
            XCTAssertTrue(app.goStraight(to: "inbox", until: el("inbox-list")), "the Inbox didn't open")
        } else {
            tapSidebarRow("sidebar-Inbox", in: app)
        }
        XCTAssertTrue(el("inbox-list").waitForExistence(timeout: 15), "the Inbox didn't open")
        XCTAssertFalse(el("inbox-strip").exists, "the strip of links is still on top")
        XCTAssertTrue(el("tosort-confirm-mail|radar1|s1").waitForExistence(timeout: 15), "Dates to confirm isn't in the Inbox")
        sleep(1)
        shot("tosort-1")

        // Add settles the worksheet; the row goes
        let add = app.buttons["tosort-confirm-add-mail|radar1|s1"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "no Add on a date")
        add.tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: el("tosort-confirm-mail|radar1|s1"))
        waitForExpectations(timeout: 10)

        // New files sit under the dates: on a landscape iPad it can start below the screen, where a List has no rows in the
        // tree, so the list is swiped to it (docs/ci-lessons.md, Dec 11)
        let photo = app.buttons["tosort-drop-IMG_0042.jpg"].firstMatch
        var swipes = 0
        while !photo.waitForExistence(timeout: swipes == 0 ? 10 : 2) && swipes < 6 { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(photo.exists, "the photo from Duo isn't under New files")
        shot("tosort-drop")

        // picked, it has Drop's own actions at the side; Leave in Drop: no longer new here
        photo.tap()
        let leave = app.buttons["tosort-drop-leave"].firstMatch
        XCTAssertTrue(leave.waitForExistence(timeout: 8), "no Leave in Drop at the photo's side")
        XCTAssertTrue(el("tosort-drop-keep").exists && el("tosort-drop-task").exists, "the photo's side has no Keep it in a folder or Make a task")
        leave.tap()
        expectation(for: gone, evaluatedWith: app.buttons["tosort-drop-IMG_0042.jpg"].firstMatch)
        waitForExpectations(timeout: 10)
        sleep(1)
        shot("tosort-2")
    }

    /// Stop tasks from a sender (Dec 16 2026): three Inbox tasks one sender's emails made have one line in the ⋯ menu; it takes
    /// them away (and stops that sender), Undo brings them back. The other sender's one task has no line.
    func testStopSender() {
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestMailSenders"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) { sample.tap() }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        ask.answerIfAsked()
        if phone {
            XCTAssertTrue(app.goStraight(to: "inbox", until: el("inbox-list")), "the Inbox didn't open")
        } else {
            tapSidebarRow("sidebar-Inbox", in: app)
        }
        XCTAssertTrue(el("inbox-list").waitForExistence(timeout: 20), "the Inbox didn't open")
        let task = app.staticTexts["Look into failed simulator run"].firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 20), "the sender's tasks aren't here")
        sleep(2) // (who they came from is read a moment later)
        let stop = app.buttons["tosort-sender-stop-Build bot"].firstMatch
        el("inbox-more").tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 5), "the menu has no line for the sender with three tasks")
        XCTAssertFalse(app.buttons["tosort-sender-stop-Liven"].exists, "a sender with one task got a line")
        shot("tosort-sender")
        stop.tap()
        // the Undo bar is short-lived: tap it first (ci-lessons, Dec 12), then check what it brought back
        let undo = app.buttons["tosort-sender-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo")
        XCTAssertFalse(task.exists, "the tasks stayed after Remove")
        shot("tosort-sender-done")
        undo.tap()
        XCTAssertTrue(task.waitForExistence(timeout: 10), "Undo didn't bring the tasks back")
        // leave the sample Inbox as other classes expect it: the three go again
        sleep(2)
        el("inbox-more").tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 5), "back again, the menu has no line for them")
        stop.tap()
        XCTAssertTrue(task.waitForNonExistence(timeout: 10), "the tasks stayed the second time")
    }
}

final class ToSortPhoneTests: ToSortTests {
    override class var forPhone: Bool { true }
}

// covers: Sources/Inbox/**, Sources/Screens/{ToSortView,InboxFiling,RadarCard,DropDesk}.swift, Sources/Common/TaskRow.swift, Sources/Kit/Panes.swift, NC/{InboxQueue,TaskEditor,PanesPlan}.swift
import XCTest

/// The Inbox as redrawn on the iPhone (InboxLayoutTests' twin): the list, a task as a page that goes on to the next one when it is filed,
/// and Undo. Screenshots "inbox-phone-…".
final class InboxLayoutPhoneTests: XCTestCase {
    let app = XCUIApplication()
    private let date = "tosort-confirm-mail|radar1|s1"

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    private func open(_ more: [String] = []) {
        app.launchForInbox(more)
        XCTAssertTrue(app.goStraight(to: "inbox", until: app.el("inbox-list")), "the Inbox didn't open")
        XCTAssertTrue(app.staticTexts["Return the phys lab goggles"].firstMatch.waitForExistence(timeout: 10), "the tasks aren't here")
        XCTAssertFalse(app.el("detail").exists, "a page opened unasked")
    }
    private func pick() {
        app.staticTexts["Return the phys lab goggles"].firstMatch.tap()
        XCTAssertTrue(app.inboxShows("Return the phys lab goggles"), "a tap didn't open its page")
        sleep(1)
    }

    func testFileOneAndTheNextOpens() {
        open(["-NexusTestDark"])
        sleep(1)
        tableShot("inbox-phone-normal-dark")
        pick()
        tableShot("inbox-phone-picked-dark")
        app.buttons["inbox-one-file"].firstMatch.tap()
        XCTAssertTrue(app.inboxShows("Chemistry HL mole worksheet copies"), "the page didn't go on to the next one")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(app.inboxShows("Return the phys lab goggles"), "Undo didn't bring it back")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.el("inbox-list").waitForExistence(timeout: 8), "Back didn't show the list")
        XCTAssertTrue(app.el("detail").waitForNonExistence(timeout: 5), "Back opened another page")
    }

    func testADateAndSeveral() {
        open(["-NexusTestDark"])
        app.el("inbox-more").tap()
        app.pickInMenu("inbox-pick-mode")
        let one = app.buttons["inbox-pick-smpib1"].firstMatch
        XCTAssertTrue(one.waitForExistence(timeout: 8), "Pick several didn't start")
        one.tap()
        app.buttons["inbox-pick-smpib2"].firstMatch.tap()
        XCTAssertEqual(app.el("inbox-pick-count").label, "2 picked")
        tableShot("inbox-phone-several-dark")
        app.buttons["inbox-pick-clear"].firstMatch.tap()
        let row = app.el(date)
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.el("inbox-list").swipeUp(velocity: .slow) }
        XCTAssertTrue(row.exists, "no dates under the tasks")
        row.tap()
        XCTAssertTrue(app.inboxShows("R3.4 redox worksheet"), "a date has no page")
        sleep(1)
        tableShot("inbox-phone-date-dark")
        app.buttons["inbox-date-add"].firstMatch.tap()
        XCTAssertTrue(app.buttons["radar-undo"].firstMatch.waitForExistence(timeout: 8), "an added date has no Undo")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        sleep(1)
        tableShot("inbox-phone-compact-dark")
    }

    func testLight() {
        open()
        sleep(1)
        tableShot("inbox-phone-normal-light")
        pick()
        tableShot("inbox-phone-picked-light")
    }
}

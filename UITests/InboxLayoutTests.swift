// covers: Sources/Inbox/**, Sources/Screens/{ToSortView,InboxFiling,RadarCard,DropDesk}.swift, Sources/Common/TaskRow.swift, Sources/Kit/Panes.swift, NC/{InboxQueue,TaskEditor,PanesPlan}.swift, NC/AskBack.swift
import XCTest

/// The Inbox as redrawn on the iPad (Dec 28 2026): one list by kind, the first thing picked by itself, File it goes on to the next, one
/// Undo brings it back. A folder of its own each time (-NexusTestFresh) with the sample's Inbox, two dates, new files in Drop and two
/// recordings. InboxLayoutPhoneTests is its iPhone twin. Screenshots "inbox-pad-…".
final class InboxLayoutTests: XCTestCase {
    let app = XCUIApplication()
    private let date = "tosort-confirm-mail|radar1|s1"

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    private func open(_ more: [String] = []) {
        app.launchForInbox(more)
        tapSidebarRow("sidebar-Inbox", in: app)
        XCTAssertTrue(app.el("inbox-list").waitForExistence(timeout: 15), "the Inbox didn't open")
        XCTAssertTrue(app.inboxShows("Ask about the field trip form"), "the first one isn't picked by itself")
        XCTAssertTrue(app.el(date).waitForExistence(timeout: 15), "the dates aren't in the list")
    }

    func testFileOneAndTheNextOpens() {
        open(["-NexusTestDark"])
        XCTAssertTrue(app.el("inbox-at").label.hasPrefix("1 of "), "where he is in the queue: \(app.el("inbox-at").label)")
        XCTAssertFalse(app.buttons["inbox-one-file"].firstMatch.isEnabled, "with no place chosen there is something to file")
        app.staticTexts["Return the phys lab goggles"].firstMatch.tap()
        XCTAssertTrue(app.inboxShows("Return the phys lab goggles"), "a tap didn't pick it")
        XCTAssertTrue(app.buttons["inbox-place-physics-hl"].firstMatch.isSelected, "its best guess isn't chosen")
        tableShot("inbox-pad-normal-dark")
        app.buttons["inbox-one-tomorrow"].firstMatch.tap()
        XCTAssertTrue(app.buttons["inbox-one-tomorrow"].firstMatch.isSelected, "Tomorrow isn't chosen")
        app.buttons["inbox-one-file"].firstMatch.tap()
        // the Undo bar is short-lived: read it first (ci-lessons, Dec 12)
        XCTAssertTrue(app.staticTexts["Filed in Physics HL, planned for tomorrow"].firstMatch.waitForExistence(timeout: 5), "nothing says it was filed, with its day")
        XCTAssertLessThan(app.buttons["Undo"].firstMatch.frame.maxY, app.buttons["inbox-one-file"].firstMatch.frame.minY + 1, "the Undo bar lies on File it")
        XCTAssertTrue(app.inboxShows("Chemistry HL mole worksheet copies"), "the next one didn't open")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(app.inboxShows("Return the phys lab goggles"), "Undo didn't bring it back to the side")
        XCTAssertFalse(app.buttons["inbox-one-tomorrow"].firstMatch.isSelected, "Undo left its day")

        // Skip goes on; Close shows where they are heading
        app.buttons["inbox-one-skip"].firstMatch.tap()
        XCTAssertTrue(app.inboxShows("Chemistry HL mole worksheet copies"), "Skip didn't go on")
        app.buttons["detail-close"].firstMatch.tap()
        XCTAssertTrue(app.el("inbox-aside").waitForExistence(timeout: 8), "closed, it doesn't say where they are heading")
        tableShot("inbox-pad-closed-dark")
    }

    func testPickAPlaceByName() {
        open()
        app.buttons["inbox-find-open"].firstMatch.tap()
        let find = app.textFields["inbox-find"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 8), "Somewhere else has no search")
        find.tap()
        find.typeText("phys")
        app.buttons["inbox-hit-physics-hl"].firstMatch.tap()
        XCTAssertTrue(app.buttons["inbox-one-file"].firstMatch.isEnabled, "a place found by name isn't chosen")
        app.buttons["inbox-one-file"].firstMatch.tap()
        XCTAssertTrue(app.inboxShows("Return the phys lab goggles"), "filed by name, the next one didn't open")
        tableShot("inbox-pad-normal-light")
    }

    func testADate() {
        open(["-NexusTestDark"])
        app.el(date).tap()
        XCTAssertTrue(app.inboxShows("R3.4 redox worksheet"), "a date has no side")
        tableShot("inbox-pad-date-dark")
        app.buttons["inbox-date-add"].firstMatch.tap()
        let undo = app.buttons["radar-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 8), "an added date has no Undo")
        XCTAssertFalse(app.el(date).exists, "added, it stays in the list")
        undo.tap()
        XCTAssertTrue(app.el(date).waitForExistence(timeout: 10), "Undo didn't ask it again")
    }

    func testSeveral() {
        open(["-NexusTestDark"])
        app.el("inbox-more").tap()
        app.pickInMenu("inbox-pick-mode")
        let one = app.buttons["inbox-pick-smpib1"].firstMatch, two = app.buttons["inbox-pick-smpib2"].firstMatch
        XCTAssertTrue(one.waitForExistence(timeout: 8), "Pick several didn't start")
        one.tap()
        two.tap()
        XCTAssertEqual(app.el("inbox-pick-count").label, "2 picked")
        tableShot("inbox-pad-several-dark")
        app.buttons["inbox-pick-later"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["2 tasks back tomorrow"].firstMatch.waitForExistence(timeout: 5), "nothing says they were put off")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Return the phys lab goggles"].firstMatch.waitForExistence(timeout: 8), "one Undo didn't bring both back")
        XCTAssertTrue(app.staticTexts["Chemistry HL mole worksheet copies"].firstMatch.exists, "one Undo brought only one back")
        XCTAssertFalse(app.el("inbox-later-fold").exists, "one is still set for later")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        app.staticTexts["Return the phys lab goggles"].firstMatch.tap()
        XCTAssertTrue(app.inboxShows("Return the phys lab goggles"))
        tableShot("inbox-pad-compact-dark")
    }

    func testUpright() {
        open(["-NexusTestDark"])
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        // (picked by itself, it doesn't come over the list)
        XCTAssertTrue(app.el("inbox-one-file").waitForNonExistence(timeout: 8), "upright, the first one lies over the list unasked")
        tableShot("inbox-pad-portrait-dark")
        app.staticTexts["Return the phys lab goggles"].firstMatch.tap()
        XCTAssertTrue(app.inboxShows("Return the phys lab goggles"), "a tap didn't bring it over the list")
        sleep(1)
        tableShot("inbox-pad-portrait-dark-picked")
        app.buttons["inbox-one-file"].firstMatch.tap()
        XCTAssertTrue(app.inboxShows("Chemistry HL mole worksheet copies"), "over the list, the next one didn't open")
    }
}

extension XCUIApplication {
    /// the sample's Inbox in a folder of its own, with something of every kind
    func launchForInbox(_ more: [String]) {
        launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestRadar", "-NexusTestDrop", "-NexusTestRecordings"] + more)
    }
    /// the side is on the one with this name
    func inboxShows(_ name: String) -> Bool {
        staticTexts.matching(NSPredicate(format: "identifier == 'detail-title' AND label == %@", name)).firstMatch.waitForExistence(timeout: 10)
    }
}

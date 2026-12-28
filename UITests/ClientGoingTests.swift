// covers: Sources/Clients/{ClientGoing,ClientGoingPage,ClientGoingSide,ClientUse}.swift, Sources/Kit/PagePanes.swift, NC/{ClientsGoing,ClientsSampleGoing,PagePanesPlan}.swift
import XCTest

/// Clients, "How it's going" on the iPad (Dec 28 2026, the laptop's Health): the Community's invented people (-NexusTestClientsBoard), the hub's
/// answers invented too (NexusCore ClientsSampleGoing). ClientGoingPhoneTests is its iPhone twin. Screenshots "going-pad-…".
final class ClientGoingTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestClients", "-NexusTestClientsBoard"] + more)
        tapSidebarRow("sidebar-clients", in: app)
        app.openGoing()
    }

    /// Everyone is beside the page where there is room, else behind People.
    private func showPeople() {
        let people = app.buttons["client-going-people"].firstMatch
        if !app.el("page-side").exists, people.waitForExistence(timeout: 3) { people.tap() }
        XCTAssertTrue(app.buttons["client-going-need"].firstMatch.waitForExistence(timeout: 8), "nobody needs a look")
    }

    func testThePageAndSomeone() {
        open(["-NexusTestDark"])
        XCTAssertTrue(app.el("client-going-errors").label.contains("3, errors in 30 days, from one person"), app.el("client-going-errors").label)
        XCTAssertTrue(app.el("client-going-start").exists, "no time to start")
        if app.frame.width >= 1300 {
            XCTAssertTrue(app.el("page-side").exists && app.buttons["client-name-community"].firstMatch.exists, "a wide iPad doesn't show the list, the page and the people together")
            XCTAssertFalse(app.buttons["client-going-people"].firstMatch.exists, "a People button beside the people")
        }
        tableShot("going-pad-normal-dark")
        app.segmentedControls.buttons["Actions"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Tasks ticked, 148'")).firstMatch.waitForExistence(timeout: 5), "Actions doesn't show what they did")
        showPeople()
        tableShot("going-pad-people-dark")
        let first = app.buttons["client-going-need"].firstMatch
        XCTAssertTrue(first.label.contains("Tomas Berg") && first.label.contains("3 errors in 30 days"), first.label)
        first.tap()
        XCTAssertTrue(app.el("client-going-error").waitForExistence(timeout: 10), "his errors aren't on his card")
        XCTAssertEqual(app.el("detail-title").label, "Tomas Berg")
        sleep(1)
        tableShot("going-pad-picked-dark")
        app.buttons["client-going-back"].firstMatch.tap()
        XCTAssertTrue(app.el("detail-title").waitForNonExistence(timeout: 5), "Everyone left the card")
        XCTAssertTrue(app.buttons["client-going-need"].firstMatch.waitForExistence(timeout: 5), "Everyone didn't bring them back")
        app.buttons["client-going-need"].firstMatch.tap()
        let chat = app.buttons["client-going-chat"].firstMatch
        XCTAssertTrue(chat.waitForExistence(timeout: 8), "no Open the chat")
        chat.tap()
        XCTAssertTrue(app.el("client-going").waitForNonExistence(timeout: 8), "his chat didn't take the page's place")
    }

    func testFurtherDownLight() {
        open()
        tableShot("going-pad-normal-light")
        let row = app.buttons["client-going-activity"].firstMatch
        app.dragUp(row, x: 0.6)
        XCTAssertTrue(row.isHittable, "everyone's days aren't further down")
        tableShot("going-pad-further-light")
        row.tap()
        XCTAssertTrue(app.el("detail-title").waitForExistence(timeout: 8), "a press on someone's days didn't bring their card")
    }

    /// Upright the people are behind their button, and it brings everyone, not whoever was picked last.
    func testUprightThePeopleFold() {
        open(["-NexusTestDark"])
        showPeople()
        app.buttons["client-going-need"].firstMatch.tap()
        XCTAssertTrue(app.el("detail-title").waitForExistence(timeout: 8), "the card didn't open")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        let people = app.buttons["client-going-people"].firstMatch
        XCTAssertTrue(people.waitForExistence(timeout: 8), "no People button upright")
        tableShot("going-pad-portrait-dark")
        if app.el("page-side").exists { app.buttons["page-side-close"].firstMatch.tap() }
        people.tap()
        XCTAssertTrue(app.buttons["client-going-need"].firstMatch.waitForExistence(timeout: 8), "People didn't bring everyone")
        tableShot("going-pad-portrait-people-dark")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot("going-pad-compact-dark")
    }

    func testTheG14Away() {
        open(["-NexusTestDark", "-NexusTestHubAway"])
        XCTAssertTrue(app.el("client-going-problem").waitForExistence(timeout: 8), "it doesn't say the G14 is away")
        tableShot("going-pad-away-dark")
        app.buttons["Try again"].firstMatch.tap()
        XCTAssertTrue(app.el("client-going-people").waitForExistence(timeout: 8) || app.el("client-going-needs").exists, "Try again didn't bring them")
    }
}

extension XCUIApplication {
    /// The row in Clients' list, then the page
    func openGoing() {
        let row = buttons["client-going-community"].firstMatch
        XCTAssertTrue(el("client-name-community").waitForExistence(timeout: 15), "the Community isn't in the list")
        // the list is the left of the page on the iPad, all of it on the iPhone
        dragUp(row, x: UIDevice.current.userInterfaceIdiom == .pad ? 0.38 : 0.5)
        XCTAssertTrue(row.waitForExistence(timeout: 5), "no How it's going in the list")
        row.tap()
        XCTAssertTrue(el("client-going").waitForExistence(timeout: 10), "the page didn't open")
    }

    /// Drags up at `x` of the window until it can be pressed.
    func dragUp(_ e: XCUIElement, x: CGFloat, most: Int = 12) {
        let w = windows.firstMatch
        for _ in 0..<most where !(e.exists && e.isHittable) {
            w.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.7)).press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.35)))
        }
    }
}

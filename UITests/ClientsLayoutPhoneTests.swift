// covers: Sources/Clients/{ClientsView,ClientOverviewView,ClientAppSide,ClientReadyCard,ClientFind,ClientsLibrary,ClientPersonView,ClientPersonSide,ClientVersionCard}.swift, Sources/Kit/PagePanes.swift, NC/{ClientsList,ClientsFind,ClientsPersonSide,ClientsReady,ClientsOverview,ClientsSample,ClientsVersions,PagePanesPlan}.swift
import XCTest

/// Clients as redrawn on the iPhone (Dec 28 2026): the list, and an app's page with its side's content under it. ClientsLayoutTests is its
/// iPad twin. Screenshots "clients-phone-…".
final class ClientsLayoutPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestClients", "-NexusTestClientsApp"] + more)
        app.openPlace("clients", "go-p-clients")
        XCTAssertTrue(app.buttons["client-name-harbour"].firstMatch.waitForExistence(timeout: 15), "the list didn't show")
    }

    private func drag(until e: XCUIElement) {
        for _ in 0..<12 where !(e.exists && e.frame.maxY < app.frame.height * 0.8) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
        }
    }

    private func openNorthgate() {
        let row = app.buttons["client-name-northgate"].firstMatch
        drag(until: row)
        row.tap()
        XCTAssertTrue(app.el("client-ready").waitForExistence(timeout: 12), "no card for the version that is ready")
    }

    func testAnAppsPageAndItsSideUnderIt() {
        open(["-NexusTestDark"])
        XCTAssertTrue(app.buttons["client-everyone-harbour"].firstMatch.exists, "no Everyone")
        tableShot("clients-phone-list-dark")
        openNorthgate()
        XCTAssertFalse(app.buttons["page-side-open"].firstMatch.exists, "a button for a side that stands under the page")
        tableShot("clients-phone-app-dark")
        let runs = app.el("client-runs")
        drag(until: runs)
        XCTAssertTrue(runs.exists, "it doesn't say how the app runs")
        let task = app.staticTexts["Add the Excel button"].firstMatch
        drag(until: task)
        XCTAssertTrue(task.exists, "the project's next task isn't there")
        tableShot("clients-phone-app-lower-dark")
        let access = app.buttons["client-overview-access"].firstMatch
        drag(until: access)
        access.tap()
        XCTAssertTrue(app.el("client-access-ways").waitForExistence(timeout: 10) || app.el("client-access-ask").exists, "Invitations didn't open")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(access.waitForExistence(timeout: 8), "Back didn't bring the app's page")
    }

    /// Its project opens on top of its page, the project's row brings the client, and Back goes one page at a time.
    func testItsProjectAndBack() {
        open(["-NexusTestDark"])
        openNorthgate()
        app.buttons["client-project-page"].firstMatch.tap()
        let row = app.buttons["subject-client"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 12), "the project's page didn't open, or has no row for its client")
        tableShot("clients-phone-project-dark")
        row.tap()
        XCTAssertTrue(app.el("client-ready").waitForExistence(timeout: 12), "the row didn't open the client")
        tableShot("clients-phone-from-project-dark")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(row.waitForExistence(timeout: 8), "Back isn't the project's page")
    }

    func testFindAndBack() {
        open()
        let box = app.textFields["clients-find"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 8), "no box to find in")
        box.tap()
        box.typeText("every branch")
        let hit = app.buttons["clients-hit"].firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 10), "the message isn't found")
        tableShot("clients-phone-find-light")
        hit.tap()
        XCTAssertTrue(hit.waitForNonExistence(timeout: 10), "her chat didn't open")
        tableShot("clients-phone-find-opened-light")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(hit.waitForExistence(timeout: 8), "Back lost what was found")
        app.buttons["clients-find-clear"].firstMatch.tap()
        box.tap()
        box.typeText("zzzz")
        XCTAssertTrue(app.el("clients-find-none").waitForExistence(timeout: 8), "it doesn't say that nothing matches")
        tableShot("clients-phone-find-none-light")
    }

    /// Asha's chat: her drafts over the reply box with the talk in sight above them, and what stands beside it.
    func testAPersonsPage() {
        open(["-NexusTestDark"])
        aPerson("asha")
        let drafts = app.el("client-drafts"), reply = app.el("client-reply")
        XCTAssertTrue(drafts.waitForExistence(timeout: 12), "no drafts over the reply box")
        XCTAssertLessThanOrEqual(drafts.frame.maxY, reply.frame.minY + 1, "the drafts aren't over the reply box")
        XCTAssertGreaterThan(app.el("client-talk").frame.height, 100, "the drafts leave no room for the talk")
        XCTAssertFalse(app.buttons["client-draft-send"].firstMatch.exists, "an unpaired device has a Send that can't work")
        tableShot("clients-phone-person-chat-dark")
        app.buttons["client-computers"].firstMatch.tap()
        XCTAssertTrue(app.el("client-computer").waitForExistence(timeout: 8), "her computer isn't there")
        XCTAssertTrue(app.el("client-computer").label.contains("Opens in 1.1 seconds, no errors."), app.el("client-computer").label)
        XCTAssertTrue(app.buttons["client-person-asked"].firstMatch.exists, "no way to all she asked for")
        XCTAssertTrue(app.buttons["client-person-ask"].firstMatch.exists, "what she asked for isn't there")
        XCTAssertTrue(app.el("client-person-used").exists, "how far she is in her course isn't there")
        tableShot("clients-phone-person-side-dark")
        // her computer has one version and waits for the next: a tap shows both
        XCTAssertTrue(app.el("client-computer").label.contains("Has version 1.2, 1.3 is offered"), app.el("client-computer").label)
        app.buttons["client-computer"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Version 1.3"].firstMatch.waitForExistence(timeout: 8), "a tap doesn't show what is in the version")
        XCTAssertTrue(app.staticTexts["Version 1.2"].firstMatch.exists, "the version she has isn't there")
        tableShot("clients-phone-version-dark")
        app.buttons["client-version-done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["client-version-done"].firstMatch.waitForNonExistence(timeout: 8), "the version stayed open")
        app.buttons["client-person-asked"].firstMatch.tap()
        XCTAssertTrue(app.buttons["client-computers-done"].firstMatch.waitForNonExistence(timeout: 8), "the sheet stayed over her requests")
        XCTAssertTrue(app.el("client-talk").waitForNonExistence(timeout: 8), "her requests didn't open")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.el("client-talk").waitForExistence(timeout: 8), "Back didn't bring the chat")
    }

    private func aPerson(_ id: String) {
        let row = app.buttons["client-person-\(id)"].firstMatch
        drag(until: row)
        row.tap()
    }

    func testCompactAndLight() {
        open(["-NexusTestLayoutCompact"])
        tableShot("clients-phone-list-compact-light")
        openNorthgate()
        tableShot("clients-phone-app-compact-light")
    }
}

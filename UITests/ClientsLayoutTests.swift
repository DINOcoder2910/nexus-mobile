// covers: Sources/Clients/{ClientsView,ClientOverviewView,ClientAppSide,ClientReadyCard,ClientFind,ClientsLibrary,ClientPersonView,ClientPersonSide,ClientVersionCard,ClientUpdatesView}.swift, Sources/Kit/PagePanes.swift, NC/{ClientsList,ClientsFind,ClientsPersonSide,ClientsReady,ClientsOverview,ClientsSample,ClientsVersions,PagePanesPlan}.swift
import XCTest

/// Clients as redrawn on the iPad (Dec 28 2026): the list, an app's page and its side, and how they fold. With a version that is ready,
/// a project and an app with eight people (-NexusTestClientsApp). ClientsLayoutPhoneTests is its iPhone twin. Screenshots "clients-pad-…".
final class ClientsLayoutTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestClients", "-NexusTestClientsApp"] + more)
        tapSidebarRow("sidebar-clients", in: app)
        XCTAssertTrue(app.buttons["client-name-harbour"].firstMatch.waitForExistence(timeout: 15), "the list didn't show")
    }

    /// Harbour Club comes first, so Northgate can stand under the list's foot
    private func openNorthgate() {
        let row = app.buttons["client-name-northgate"].firstMatch
        listTo(row)
        row.tap()
        XCTAssertTrue(app.el("client-ready").waitForExistence(timeout: 12), "no card for the version that is ready")
    }

    /// the side, by its button where it has no room of its own
    private func showSide() {
        let more = app.buttons["page-side-open"].firstMatch
        if !app.el("page-side").exists, more.waitForExistence(timeout: 3) { more.tap() }
        XCTAssertTrue(app.el("page-side").waitForExistence(timeout: 8), "nothing stands beside its page")
    }

    func testAnAppsPage() {
        open(["-NexusTestDark"])
        XCTAssertTrue(app.buttons["client-name-harbour"].firstMatch.label.contains("8 people"), "an app with many people doesn't say how many")
        openNorthgate()
        XCTAssertTrue(app.staticTexts["Northgate Orders 1.4 is ready"].firstMatch.exists, "it doesn't say which version")
        XCTAssertTrue(app.buttons["client-press-pair-here"].firstMatch.exists, "an unpaired iPad doesn't say how to pair")
        XCTAssertFalse(app.buttons["client-ready-send"].firstMatch.exists, "an unpaired iPad has a Send that can't work")
        XCTAssertTrue(app.buttons["client-overview-person-ravi"].firstMatch.label.contains("one install failed"), "Ravi's failed update isn't said")
        tableShot("clients-pad-app-normal-dark")
        showSide()
        XCTAssertTrue(app.el("client-runs").exists, "it doesn't say how the app runs")
        XCTAssertTrue(app.staticTexts["Add the Excel button"].firstMatch.exists, "the project's next task isn't there")
        tableShot("clients-pad-app-side-dark")
    }

    /// What a version brought: a tap on it beside the app's page, with the rest of what was built into it, and on a computer that waits.
    func testWhatAVersionBrought() {
        open(["-NexusTestDark"])
        openNorthgate()
        showSide()
        let line = app.buttons["client-overview-version"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 8), "no version beside its page")
        line.tap()
        XCTAssertTrue(app.staticTexts["client-version-name"].firstMatch.waitForExistence(timeout: 8), "a tap doesn't show what is in it")
        XCTAssertEqual(app.staticTexts["client-version-name"].firstMatch.label, "Version 1.3")
        XCTAssertEqual(app.staticTexts["client-version-number"].firstMatch.label, "1.3.0")
        XCTAssertTrue(app.staticTexts["Fixed"].firstMatch.exists, "its note isn't in groups")
        tableShot("clients-pad-version-dark")
        let more = app.buttons["client-version-more"].firstMatch
        XCTAssertEqual(more.label, "and 2 more")
        more.tap()
        XCTAssertTrue(app.staticTexts["A clearer word when a price is missing"].firstMatch.waitForExistence(timeout: 5), "the rest doesn't show")
        tableShot("clients-pad-version-all-dark")
    }

    /// Updates: each version's note as lists, and what was built into it folded.
    func testUpdatesLight() {
        open()
        openNorthgate()
        showSide()
        app.buttons["client-overview-updates"].firstMatch.tap()
        let version = app.buttons["client-version"].firstMatch
        XCTAssertTrue(version.waitForExistence(timeout: 10), "the updates didn't open")
        XCTAssertTrue(version.label.contains("Version 1.3"), version.label)
        let built = app.buttons["client-version-built-1.3.0"].firstMatch
        XCTAssertTrue(built.waitForExistence(timeout: 5), "nothing says what was built into it")
        XCTAssertFalse(app.staticTexts["Long orders print whole"].firstMatch.exists, "what was built into it isn't folded")
        built.tap()
        XCTAssertTrue(app.staticTexts["Long orders print whole"].firstMatch.waitForExistence(timeout: 5), "it didn't unfold")
        tableShot("clients-pad-updates-light")
        version.tap()
        XCTAssertTrue(app.staticTexts["client-version-name"].firstMatch.waitForExistence(timeout: 8), "a tap doesn't show what is in it")
        // (near the page's foot the popover has less room than its words: it scrolls, and starts at its name)
        sleep(1)
        let card = app.popovers.firstMatch.frame, name = app.staticTexts["client-version-name"].firstMatch.frame
        XCTAssertTrue(card.contains(name), "the version's name is cut off: \(name) in \(card)")
        tableShot("clients-pad-version-light")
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
        tableShot("clients-pad-person-chat-dark")
        showSide()
        XCTAssertTrue(app.el("client-computer").waitForExistence(timeout: 8), "her computer isn't there")
        XCTAssertTrue(app.el("client-computer").label.contains("Opens in 1.1 seconds, no errors."), app.el("client-computer").label)
        XCTAssertTrue(app.buttons["client-person-asked"].firstMatch.exists, "no way to all she asked for")
        XCTAssertTrue(app.buttons["client-person-ask"].firstMatch.exists, "what she asked for isn't there")
        XCTAssertTrue(app.el("client-person-used").exists, "how far she is in her course isn't there")
        tableShot("clients-pad-person-side-dark")
        app.buttons["client-person-ask"].firstMatch.tap()
        XCTAssertTrue(app.el("client-talk").waitForNonExistence(timeout: 10), "the request didn't open in the chat's place")
    }

    /// Slides the list until the row is well on the page: a slow drag from the box over it, which stays put (a quick one by the app's own
    /// place opened the row it began on and moved nothing).
    private func listTo(_ row: XCUIElement) {
        let foot = app.textFields["clients-find"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1))
        for _ in 0..<8 where !(row.exists && row.frame.maxY < app.windows.firstMatch.frame.maxY * 0.8) {
            foot.withOffset(CGVector(dx: 0, dy: 440)).press(forDuration: 0.05, thenDragTo: foot.withOffset(CGVector(dx: 0, dy: 190)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
    }

    private func aPerson(_ id: String) {
        let row = app.buttons["client-person-\(id)"].firstMatch
        listTo(row)
        row.tap()
    }

    /// Ravi's update failed: the one thing that is amber. Upright, the side is behind Computers.
    func testAPersonsPageUprightAndLight() {
        open()
        aPerson("ravi")
        showSide()
        XCTAssertTrue(app.el("client-computer").waitForExistence(timeout: 8), "his computer isn't there")
        XCTAssertTrue(app.el("client-computer").label.contains("Couldn't install version 1.3"), app.el("client-computer").label)
        tableShot("clients-pad-person-failed-light")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssertTrue(app.buttons["page-side-open"].firstMatch.waitForExistence(timeout: 8), "no Computers button")
        tableShot("clients-pad-person-portrait-light")
    }

    func testEveryoneOpensInPlace() {
        open(["-NexusTestDark"])
        let all = app.buttons["client-everyone-harbour"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 8), "no Everyone")
        XCTAssertTrue(app.buttons["client-person-omar"].firstMatch.exists, "the one who wrote isn't in the short list")
        XCTAssertFalse(app.buttons["client-person-lena-f"].firstMatch.exists, "all eight stand in the short list")
        all.tap()
        XCTAssertTrue(app.buttons["client-person-lena-f"].firstMatch.waitForExistence(timeout: 8), "Everyone didn't open")
        tableShot("clients-pad-everyone-dark")
        all.tap()
        XCTAssertTrue(app.buttons["client-person-lena-f"].firstMatch.waitForNonExistence(timeout: 8), "Show fewer did nothing")
    }

    /// Upright: the side goes behind its button; where the list has no room either, a back arrow brings it.
    func testUprightTheSideFolds() {
        open(["-NexusTestDark"])
        openNorthgate()
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssertTrue(app.el("client-ready").waitForExistence(timeout: 8), "turning the iPad lost the page")
        XCTAssertTrue(app.buttons["page-side-open"].firstMatch.waitForExistence(timeout: 8), "no button for the side")
        tableShot("clients-pad-portrait-dark")
        showSide()
        tableShot("clients-pad-portrait-side-dark")
        app.buttons["page-side-close"].firstMatch.tap()
        XCTAssertTrue(app.el("page-side").waitForNonExistence(timeout: 8), "Close left the side there")
        let back = app.buttons["panes-back"].firstMatch
        if back.exists {
            back.tap()
            tableShot("clients-pad-portrait-list-dark")
        }
        XCTAssertTrue(app.buttons["client-name-northgate"].firstMatch.waitForExistence(timeout: 8), "the list is out of reach")
    }

    func testItsProjectPage() {
        open()
        openNorthgate()
        tableShot("clients-pad-app-normal-light")
        app.buttons["client-project-page"].firstMatch.tap()
        XCTAssertTrue(app.el("client-overview").waitForNonExistence(timeout: 10), "Its project page didn't leave Clients")
        XCTAssertTrue(app.staticTexts["Northgate"].firstMatch.waitForExistence(timeout: 10), "the project's page didn't open")
        let row = app.buttons["subject-client"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the project's page has no row for its client")
        tableShot("clients-pad-project-light")
        row.tap()
        XCTAssertTrue(app.el("client-ready").waitForExistence(timeout: 12), "the row didn't open the client")
        tableShot("clients-pad-from-project-light")
    }

    /// Find narrows the apps and people, finds messages in every chat, and says when there is nothing.
    func testFind() {
        open(["-NexusTestDark"])
        let box = app.textFields["clients-find"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 8), "no box to find in")
        box.tap()
        box.typeText("omar")
        XCTAssertTrue(app.buttons["client-name-northgate"].firstMatch.waitForNonExistence(timeout: 8), "an app nobody matches in stays")
        XCTAssertTrue(app.buttons["client-person-omar"].firstMatch.exists, "Omar went from the list")
        app.buttons["clients-find-clear"].firstMatch.tap()
        box.tap()
        box.typeText("EVERY branch")
        let hit = app.buttons["clients-hit"].firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 10), "the message isn't found")
        XCTAssertTrue(hit.label.contains("Asha") && hit.label.contains("counts every branch"), hit.label)
        tableShot("clients-pad-find-dark")
        hit.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "the keyboard stays over her chat")
        let said = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'The total here counts every branch'")).firstMatch
        XCTAssertTrue(said.waitForExistence(timeout: 12), "her chat didn't open")
        // the page goes there twice in its first half second
        let talk = app.el("client-talk")
        let there = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in talk.frame.contains(CGPoint(x: said.frame.midX, y: said.frame.midY)) }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [there], timeout: 8), .completed, "her chat isn't at the message: \(said.frame) in \(talk.frame)")
        tableShot("clients-pad-find-opened-dark")
        app.buttons["clients-find-clear"].firstMatch.tap()
        box.tap()
        box.typeText("zzzz")
        XCTAssertTrue(app.el("clients-find-none").waitForExistence(timeout: 8), "it doesn't say that nothing matches")
        tableShot("clients-pad-find-none-dark")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        openNorthgate()
        tableShot("clients-pad-app-compact-dark")
    }
}

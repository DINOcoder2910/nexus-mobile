// covers: Sources/Clients/{ClientGoing,ClientGoingPage,ClientGoingSide,ClientUse}.swift, Sources/Kit/PagePanes.swift, NC/{ClientsGoing,ClientsSampleGoing,PagePanesPlan}.swift
import XCTest

/// "How it's going" on the iPhone (ClientGoingTests' twin): one column with the people under it, and a person as a page. Screenshots "going-phone-…".
final class ClientGoingPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestClients", "-NexusTestClientsBoard"] + more)
        app.openPlace("clients", "go-p-clients")
        app.openGoing()
        XCTAssertTrue(app.el("client-going-errors").waitForExistence(timeout: 10), "no numbers")
    }

    func testThePageAndSomeone() {
        open(["-NexusTestDark"])
        tableShot("going-phone-normal-dark")
        app.buttons["client-going-people"].firstMatch.tap()
        let first = app.buttons["client-going-need"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 8), "nobody needs a look")
        sleep(1)
        XCTAssertTrue(first.isHittable, "People didn't go down to them")
        tableShot("going-phone-people-dark")
        first.tap()
        let chat = app.buttons["client-going-chat"].firstMatch
        XCTAssertTrue(chat.waitForExistence(timeout: 10), "his page didn't open, or has no Open the chat")
        XCTAssertTrue(app.el("client-going-error").waitForExistence(timeout: 8), "his errors aren't there")
        sleep(1)
        tableShot("going-phone-picked-dark")
        chat.tap()
        XCTAssertTrue(chat.waitForNonExistence(timeout: 8), "his chat didn't open")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(chat.waitForExistence(timeout: 8), "Back from the chat isn't his page")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["client-going-need"].firstMatch.waitForExistence(timeout: 8), "Back isn't how it's going")
    }

    func testFurtherDownLight() {
        open()
        tableShot("going-phone-normal-light")
        let row = app.buttons["client-going-activity"].firstMatch
        app.dragUp(row, x: 0.5)
        XCTAssertTrue(row.isHittable, "everyone's days aren't further down")
        tableShot("going-phone-further-light")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot("going-phone-compact-dark")
    }
}

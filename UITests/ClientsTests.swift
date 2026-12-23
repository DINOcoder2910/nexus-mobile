// covers: Sources/Clients/**, NC/Clients.swift, NC/ClientsSample.swift
import XCTest
import UIKit

/// Clients (Dec 23 2026, the laptop's Clients) with an invented client in the folder (-NexusTestClients): the list, a person's talk, the
/// draft edited, put away and put back, a request opened in place and its chat, the updates. Nothing here can go to a client: the page
/// has no Send. Screenshots are "clients-…" (iPad) and "phone-clients-…" (iPhone), in light and dark.
class ClientsTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }
    private var mode = "light"

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    private func launch(dark: Bool) {
        mode = dark ? "dark" : "light"
        app.launchArguments = ["-NexusTestClients"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 5) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
    }

    private func shot(_ name: String) {
        let full = (phone ? "phone-clients-" : "clients-") + name + "-" + mode
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    private func button(_ id: String) -> XCUIElement { app.buttons.matching(identifier: id).firstMatch }

    private func press(_ id: String, _ why: String) {
        let b = button(id)
        XCTAssertTrue(b.waitForExistence(timeout: 12), why)
        b.tap()
    }

    /// The place, from the sidebar (iPad) or its tile on Go (iPhone).
    private func openClients() {
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 20), "no Go tab")
            tab.tap()
            press("launch-search", "no Find on Go")
            let field = app.textFields["go-field"].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
            field.tap()
            field.typeText("clients")
            press("go-p-clients", "the box doesn't list Clients")
        } else {
            tapSidebarRow("sidebar-clients", in: app)
        }
        XCTAssertTrue(button("client-person-asha").waitForExistence(timeout: 15), "Clients didn't open")
    }

    /// back to the list on the iPhone; the iPad has it beside the page
    private func back() {
        guard phone else { return }
        let b = app.navigationBars.buttons["Clients"].firstMatch
        if b.waitForExistence(timeout: 4) { b.tap() } else { app.navigationBars.buttons["Back"].firstMatch.tap() }
        XCTAssertTrue(button("client-person-asha").waitForExistence(timeout: 8), "didn't go back to the list")
    }

    private func openAsha() {
        press("client-person-asha", "Asha isn't in the list")
        XCTAssertTrue(app.staticTexts["Could the orders also go out to Excel?"].firstMatch.waitForExistence(timeout: 12), "her talk didn't open")
    }

    func testTheDraft() {
        launch(dark: false)
        openClients()
        shot("1-list")
        openAsha()
        XCTAssertTrue(app.staticTexts["Claude's draft"].firstMatch.waitForExistence(timeout: 8), "no draft of Claude's")
        XCTAssertFalse(app.buttons["Send"].exists, "nothing is sent from here")
        shot("2-person")

        press("client-draft-edit", "no Edit on the draft")
        let box = app.descendants(matching: .any).matching(identifier: "client-reply").firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 8), "the box didn't open")
        box.tap()
        box.typeText(" By Friday.")
        shot("3-editing")
        press("client-reply-keep", "no Keep draft")
        XCTAssertTrue(app.staticTexts["Your draft"].firstMatch.waitForExistence(timeout: 10), "the draft isn't his now")
        shot("4-your-draft")

        press("client-draft-not-now", "no Not now on the draft")
        press("client-draft-undo", "no Undo after Not now")
        XCTAssertTrue(app.staticTexts["Your draft"].firstMatch.waitForExistence(timeout: 10), "Undo didn't bring the draft back")
    }

    func testRequestsAndUpdates() {
        launch(dark: false)
        openClients()
        walk()
    }

    func testDark() {
        launch(dark: true)
        openClients()
        shot("1-list")
        openAsha()
        shot("2-person")
        back()
        walk()
    }

    /// A request in Look at these, its chat, the person's computers, the updates.
    private func walk() {
        press("client-requests-northgate", "no Requests row")
        press("client-request-ready", "no fix to look at")
        XCTAssertTrue(app.staticTexts["What Claude changed"].firstMatch.waitForExistence(timeout: 8), "the request didn't open in place")
        XCTAssertTrue(app.staticTexts["client-request-laptop"].firstMatch.waitForExistence(timeout: 5), "it doesn't say where to ship it")
        XCTAssertFalse(app.buttons["Ship it"].exists, "nothing ships from here")
        shot("5-request")
        let chat = button("client-open-chat")
        for _ in 0..<4 where !(chat.exists && chat.isHittable) { app.collectionViews.element(boundBy: app.collectionViews.count - 1).swipeUp() }
        press("client-open-chat", "no Open the chat")
        XCTAssertTrue(app.staticTexts["Could the orders also go out to Excel?"].firstMatch.waitForExistence(timeout: 12), "the chat didn't open")
        // a wide window has the computers beside the talk
        let computers = button("client-computers")
        if computers.waitForExistence(timeout: 4) {
            computers.tap()
            let done = button("client-computers-done")
            XCTAssertTrue(done.waitForExistence(timeout: 8), "the computers didn't open")
            shot("6-computers")
            done.tap()
        }
        back()
        press("client-updates-northgate", "no Updates row")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "client-version").firstMatch.waitForExistence(timeout: 10), "no version listed")
        shot("7-updates")
    }
}

/// The same on the iPhone, where each page is pushed.
final class ClientsPhoneTests: ClientsTests {
    override class var forPhone: Bool { true }
}

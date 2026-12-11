// covers: Sources/Screens/WhatsNewView.swift
import XCTest

/// What's new on the iPad and iPhone (Dec 9 2026): after an update the sidebar (More on the iPhone) has a What's new row with what
/// the update brought; it opens the page (newest first, New since your last update on top) and goes once seen. Roadmap has
/// "What's new in each update". -NexusTestWhatsNew = as after an update that brought the newest day's features.
/// The screenshots ("whatsnew-…") are the preview; the iPhone's are WhatsNewPhoneTests (the phone step runs only …PhoneTests).
class WhatsNewTests: XCTestCase {
    let app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func launch() {
        app.launchArguments = ["-NexusTestWhatsNew", "-NexusTestIdeas", "-NexusTestRoadmap"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
    }

    /// the row opens the page in a sheet; Done closes it and the row is gone
    func openFromRow(_ prefix: String) {
        let row = el("whatsnew-row")
        XCTAssertTrue(row.waitForExistence(timeout: 20), "no What's new row after an update")
        shot(prefix + "row")
        row.tap()
        XCTAssertTrue(el("whatsnew-card").waitForExistence(timeout: 10), "the page has no feature cards")
        // What you're on: this device's build, and the laptop's ship in a few words
        XCTAssertTrue(el("whatsnew-on-me").exists, "no What you're on for this device")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'launch grid and 10 more'")).firstMatch.exists
                      || el("whatsnew-on-device").label.contains("and 10 more"), "the laptop's ship isn't in a few words")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'New since your last update'")).firstMatch.exists,
                      "no New since your last update at the top")
        shot(prefix + "page")
        el("whatsnew-done").tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: el("whatsnew-row"))
        waitForExpectations(timeout: 10)
    }

    func testWhatsNewPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the sidebar isn't up")
        openFromRow("whatsnew-pad-")

        // Roadmap's What's new in each update
        let ideas = app.buttons["sidebar-Ideas"].firstMatch
        XCTAssertTrue(ideas.waitForExistence(timeout: 15), "no Ideas in the sidebar")
        ideas.tap()
        let button = el("roadmap-whats-new")
        XCTAssertTrue(button.waitForExistence(timeout: 15), "Roadmap has no What's new in each update")
        button.tap()
        XCTAssertTrue(el("whatsnew-lede").waitForExistence(timeout: 10), "What's new didn't open from Roadmap")
        shot("whatsnew-pad-roadmap")
        el("whatsnew-done").tap()
    }
}

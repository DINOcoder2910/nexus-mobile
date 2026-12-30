// covers: Sources/Screens/{WhatsNewView,G14PartsRows}.swift, Sources/Screens/GuideView.swift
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
        if sample.offered(timeout: 10) { sample.tap() }
    }

    /// drags the open What's new page up, from the middle of its list, until `e` is well on screen
    func scrollTo(_ e: XCUIElement, tries: Int = 12) -> Bool {
        let bar = app.navigationBars["What's new"].firstMatch
        for _ in 0..<tries {
            let top = bar.frame.maxY
            if e.exists, e.frame.minY >= top, e.frame.minY < top + 380 { return true }
            let from = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1)).withOffset(CGVector(dx: 0, dy: 380))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -180)))
        }
        return e.exists && e.isHittable
    }

    /// the row opens the page in a sheet; Done closes it and the row is gone
    func openFromRow(_ prefix: String) {
        let row = el("whatsnew-row")
        XCTAssertTrue(row.waitForExistence(timeout: 20), "no What's new row after an update")
        shot(prefix + "row")
        row.tap()
        // What you're on: this device's build, and the laptop's ship in a few words
        XCTAssertTrue(el("whatsnew-on-me").waitForExistence(timeout: 10), "no What you're on for this device")
        let ship = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'launch grid and 10 more'")).firstMatch
        XCTAssertTrue(ship.exists, "the laptop's ship isn't in a few words")
        // no word from the G14 yet: one calm line, no parts
        XCTAssertTrue(el("g14parts-head").label.contains("The G14 hasn’t said what it runs yet"), "the G14 without a file: \(el("g14parts-head").label)")
        XCTAssertFalse(el("g14part-hub").exists, "parts without a file")
        shot(prefix + "page")
        XCTAssertTrue(scrollTo(el("whatsnew-card")), "the page has no feature cards")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'New since your last update'")).firstMatch.exists,
                      "no New since your last update above the first card")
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
        XCTAssertTrue(app.buttons["ideas.more"].firstMatch.waitForExistence(timeout: 15), "the Roadmap has no ⋯")
        app.buttons["ideas.more"].firstMatch.tap()
        let button = app.buttons["What's new in each update"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15), "Roadmap has no What's new in each update")
        button.tap()
        XCTAssertTrue(el("whatsnew-lede").waitForExistence(timeout: 10), "What's new didn't open from Roadmap")
        shot("whatsnew-pad-roadmap")
        // its foot goes to How Nexus works › Features
        let all = el("whatsnew-all")
        for _ in 0..<40 where !(all.exists && all.isHittable) { app.collectionViews.allElementsBoundByIndex.last?.swipeUp(velocity: .fast) }
        all.tap()
        XCTAssertTrue(app.buttons["feat-card"].firstMatch.waitForExistence(timeout: 15), "Everything Nexus can do didn't open Features")
    }
}

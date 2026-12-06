// covers: Sources/Screens/{FeaturesView,GuideView}.swift, Resources/Tools/guide/**
import XCTest

/// How Nexus works › Everything Nexus can do (Dec 5 2026, the laptop's Features tab): the laptop's list of every feature, its cards,
/// Find, New and Tried it. The screenshots ("features-…", "phone-features-…") are the preview.
final class FeaturesTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// How Nexus works, from the sidebar on the iPad and from More on the iPhone.
    func openGuide() {
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        if pad {
            XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the sidebar isn't up")
            func find() -> XCUIElement { app.buttons["How Nexus works"].firstMatch.exists ? app.buttons["How Nexus works"].firstMatch : app.staticTexts["How Nexus works"].firstMatch }
            var row = find()
            var swipes = 0
            while !row.waitForExistence(timeout: 3) && swipes < 6 { app.collectionViews.firstMatch.swipeUp(); swipes += 1; row = find() }
            XCTAssertTrue(row.waitForExistence(timeout: 10), "the sidebar has no How Nexus works")
            row.tap()
        } else {
            let more = app.tabBars.buttons["More"]
            XCTAssertTrue(more.waitForExistence(timeout: 30), "no More tab")
            _ = el("today-list").waitForExistence(timeout: 20)
            sleep(1)
            more.tap()
            let row = app.buttons["How Nexus works"].firstMatch
            var tries = 0
            while !row.waitForExistence(timeout: 2) && tries < 8 {
                if !more.isSelected { more.tap(); tries += 1; continue }
                app.swipeUp(); tries += 1
            }
            XCTAssertTrue(row.waitForExistence(timeout: 5), "More has no How Nexus works")
            row.tap()
        }
        sleep(1)
    }

    func testEveryFeatureFromTheGuide() {
        let phone = UIDevice.current.userInterfaceIdiom != .pad
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        openGuide()

        let link = el("guide-features")
        XCTAssertTrue(link.waitForExistence(timeout: 10), "How Nexus works has no Everything Nexus can do")
        link.tap()
        XCTAssertTrue(el("feat-lede").waitForExistence(timeout: 10), "the features page didn't open")
        XCTAssertTrue(el("feat-card").waitForExistence(timeout: 5), "the features page shows no feature")
        sleep(1)
        shot(phone ? "phone-features" : "features")

        // Tried it marks the first card, and the lede counts it
        let tried = el("feat-tried")
        XCTAssertTrue(tried.exists, "a card has no Tried it")
        tried.tap()
        XCTAssertEqual(el("feat-tried").value as? String, "tried", "Tried it didn't mark the card")
        el("feat-tried").tap()

        // Find narrows the list to what holds the words
        let search = app.searchFields.firstMatch
        if !search.exists { app.swipeDown() }
        XCTAssertTrue(search.waitForExistence(timeout: 5), "no Find a feature")
        search.tap()
        search.typeText("zzqqxx")
        XCTAssertTrue(el("feat-none").waitForExistence(timeout: 5), "a find that matches nothing still shows cards")
        sleep(1)
        shot(phone ? "phone-features-none" : "features-none")
    }
}

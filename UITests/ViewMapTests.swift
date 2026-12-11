// covers: Sources/Screens/{ViewMapView,GuideView}.swift, Sources/Ideas/AtlasView.swift, Resources/Tools/guide/viewmap*.json, tools/viewmap/**
import XCTest

/// How Nexus works › View map (Dec 10 2026, the laptop's View map tab): every screen with the presses to it and its path, a row
/// opening to where its buttons lead, the suggestions on top, and the laptop's map beside this device's. The screenshots
/// ("viewmap-…", "phone-viewmap-…") are the preview.
final class ViewMapTests: XCTestCase {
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

    /// How Nexus works, from the sidebar on the iPad and from More on the iPhone (as FeaturesTests.openGuide).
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
            // the iPhone's last tab: More, or Go since the Dec 10 redesign (whichever this build has)
            let go = app.tabBars.buttons["Go"]
            _ = app.tabBars.firstMatch.waitForExistence(timeout: 30)
            let more = go.exists ? go : app.tabBars.buttons["More"]
            XCTAssertTrue(more.waitForExistence(timeout: 10), "no Go or More tab")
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

    func testEveryScreenAndThePressesToIt() {
        let pre = UIDevice.current.userInterfaceIdiom == .pad ? "" : "phone-"
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        openGuide()

        let link = el("guide-viewmap")
        XCTAssertTrue(link.waitForExistence(timeout: 10), "How Nexus works has the View map")
        XCTAssertTrue(el("guide-atlas").exists, "and the Feature map (Atlas) beside it: the three maps together")
        link.tap()
        XCTAssertTrue(el("vm-sum").waitForExistence(timeout: 10), "the View map opens with its counts")
        XCTAssertTrue(el("vm-idea").waitForExistence(timeout: 5), "the suggestions show on top")
        shot("\(pre)viewmap")

        // a row opens to where its buttons lead: found with the find field, so nothing scrolls
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "the map has a find field")
        search.tap()
        search.typeText("Today")
        let today = el("vm-row-screen/today")
        XCTAssertTrue(today.waitForExistence(timeout: 5), "Today is on the map")
        today.tap()
        XCTAssertTrue(el("vm-link").waitForExistence(timeout: 5), "a row opens to where its buttons lead")
        shot("\(pre)viewmap-row")

        // the laptop's map beside this device's
        let laptop = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Laptop'")).firstMatch
        XCTAssertTrue(laptop.waitForExistence(timeout: 5), "the Laptop choice")
        laptop.tap()
        search.tap()
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + "Home")
        XCTAssertTrue(el("vm-row-place/home").waitForExistence(timeout: 5), "the laptop's screens")
        shot("\(pre)viewmap-laptop")
    }
}

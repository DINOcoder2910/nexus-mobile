// covers: Sources/Screens/{ViewMapView,ViewMapPicture,GuideView}.swift, Sources/Ideas/AtlasView.swift, Resources/Tools/guide/viewmap*.json, tools/viewmap/**, NC/MapStatus.swift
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

    /// How Nexus works on this map's tab, by its link (FeaturesTests has the tabs)
    func openMap(_ tab: String) {
        XCTAssertTrue(app.goStraight(to: "guide", until: app.el("guide-tabs")), "How Nexus works didn't open")
        sleep(1)
        app.turnGuideTab(tab)
    }

    func testEveryScreenAndThePressesToIt() {
        let pre = UIDevice.current.userInterfaceIdiom == .pad ? "" : "phone-"
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        openMap("View map")

        // the map opens as it was left: back to List if a run left it on Picture
        let listLook = app.buttons["List"].firstMatch
        if listLook.waitForExistence(timeout: 5) && !listLook.isSelected { listLook.tap() }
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

        // the laptop's map beside this device's: the device choice is pinned above the list (train 12 runs 3 to 5 lost it when an
        // open row scrolled it away), so no scrolling; clear the find whole first
        search.tap()
        let clear = search.buttons["Clear text"].firstMatch
        if clear.exists { clear.tap() } else { search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20)) }
        let laptop = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Laptop'")).firstMatch
        XCTAssertTrue(laptop.waitForExistence(timeout: 5) && laptop.isHittable, "the Laptop choice")
        laptop.tap()
        search.tap()
        search.typeText("Home")
        // the list keeps where it was scrolled to when the device changes (train 12 run 8: the laptop's Sidebar group, Home
        // first, sat above the top with "Settings › Your other devices" showing): drag any map row down until Home is there
        let home = el("vm-row-place/home")
        let anyRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'vm-row-'")).firstMatch
        for _ in 0..<4 where !home.waitForExistence(timeout: 2) && anyRow.exists { anyRow.swipeDown(velocity: .fast) }
        XCTAssertTrue(home.waitForExistence(timeout: 5), "the laptop's screens")
        shot("\(pre)viewmap-laptop")
    }

    /// Picture (Dec 11, his "a more visual view of it, in addition"): the same map as a tree, a box per screen, a tapped box opens
    /// its card with where its buttons lead, and In the list goes back to its row
    func testPicture() {
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        openMap("View map")
        XCTAssertTrue(el("vm-idea-status").waitForExistence(timeout: 10), "each suggestion says where it stands")
        let picture = app.buttons["Picture"].firstMatch
        XCTAssertTrue(picture.waitForExistence(timeout: 5), "the Picture choice")
        picture.tap()
        let today = el("vm-box-screen/today")
        XCTAssertTrue(today.waitForExistence(timeout: 10) && today.isHittable, "Today is a box on the picture")
        shot("viewmap-picture")
        today.tap()
        let back = el("vm-pic-tolist")
        XCTAssertTrue(back.waitForExistence(timeout: 5), "a box opens its card")
        shot("viewmap-picture-picked")
        back.tap()
        XCTAssertTrue(el("vm-row-screen/today").waitForExistence(timeout: 10), "In the list goes back to its row")
    }

}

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

        // the laptop's map beside this device's. The open row scrolls the device picker off the top (train 12 run 3: the tap
        // missed it and the find stayed on the iPad's map), so clear the find, scroll back up, then pick Laptop and find Home
        search.tap()
        // train 12 run 4: five deletes left part of the word, the find matched nothing and the list had no vm-row to hold:
        // clear it whole
        let clear = search.buttons["Clear text"].firstMatch
        if clear.exists { clear.tap() } else { search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20)) }
        let laptop = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Laptop'")).firstMatch
        var ups = 0
        // the map's own list (the iPad's sidebar is a list too), dragged held from its middle, never a whole-app swipe (ci-lessons Dec 8)
        let rows = app.collectionViews.containing(NSPredicate(format: "identifier BEGINSWITH 'vm-row'")).firstMatch
        // no row built (an empty find): the right-most list, which is the map's (the sidebar's is on the left)
        let map = rows.waitForExistence(timeout: 3) ? rows
            : (app.collectionViews.allElementsBoundByIndex.max(by: { $0.frame.minX < $1.frame.minX }) ?? app.collectionViews.firstMatch)
        while !(laptop.exists && laptop.isHittable) && ups < 8 {
            let from = map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)), to = map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
            from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
            ups += 1
        }
        XCTAssertTrue(laptop.waitForExistence(timeout: 5) && laptop.isHittable, "the Laptop choice")
        laptop.tap()
        search.tap()
        search.typeText("Home")
        XCTAssertTrue(el("vm-row-place/home").waitForExistence(timeout: 5), "the laptop's screens")
        shot("\(pre)viewmap-laptop")
    }

    /// Picture (Dec 11, his "a more visual view of it, in addition"): the same map as a tree, a box per screen, a tapped box opens
    /// its card with where its buttons lead, and In the list goes back to its row
    func testPicture() {
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        openGuide()
        let link = el("guide-viewmap")
        XCTAssertTrue(link.waitForExistence(timeout: 10), "How Nexus works has the View map")
        link.tap()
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

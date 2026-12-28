// covers: Sources/Screens/{FlowMapView,GuideView}.swift, Resources/Tools/guide/flowmap.json, tools/flowmap/**
import XCTest

/// How Nexus works › Flow map (Dec 10 2026, the laptop's Flow map tab): every way something gets into Nexus with what it makes and
/// where it lands, the Inbox answer, the numbered suggestions on top (Show on the map), and the Always to the Inbox filter. The
/// screenshots ("flowmap-…" on the iPad, "phone-flowmap-…" on the iPhone) are the preview.
class FlowMapTests: XCTestCase {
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

    func testWhereEveryWayInLands() {
        let pre = UIDevice.current.userInterfaceIdiom == .pad ? "" : "phone-"
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        openMap("Flow map")

        XCTAssertTrue(el("fm-device").waitForExistence(timeout: 10), "the Flow map opens")
        // below the list's first section on an iPhone, and a row off the screen isn't in the tree
        func scroll(to id: String) { for _ in 0..<8 where !(el(id).exists && el(id).isHittable) { app.swipeUp(velocity: .slow) } }
        _ = el("fm-idea").waitForExistence(timeout: 5)
        scroll(to: "fm-idea")
        XCTAssertTrue(el("fm-idea").exists, "the numbered suggestions show")
        shot("\(pre)flowmap")

        // Show on the map lights the ways a suggestion joins
        let show = el("fm-idea-show")
        scroll(to: "fm-idea-show")
        XCTAssertTrue(show.waitForExistence(timeout: 5), "a suggestion has Show on the map")
        show.tap()
        sleep(1)
        shot("\(pre)flowmap-lit")

        // only the ways that can end in the Inbox (none always does: every add reads its words first)
        let inbox = app.buttons["To Inbox"].firstMatch
        XCTAssertTrue(inbox.waitForExistence(timeout: 5), "the To Inbox filter")
        inbox.tap()
        XCTAssertTrue(el("fm-tag-inbox").waitForExistence(timeout: 5), "the ways that can end in the Inbox, tagged")
        XCTAssertFalse(app.staticTexts["Always to the Inbox"].exists, "no way always ends in the Inbox any more")
        shot("\(pre)flowmap-inbox")

        // a find inside the filter (rows below the screen's foot aren't in the tree, so find them rather than look)
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "the map has a find field")
        search.tap()
        search.typeText("Save to Nexus")
        XCTAssertTrue(el("fm-row-share").waitForExistence(timeout: 5), "Save to Nexus puts a task the words don't place in the Inbox")

        // a find over everything: this device's +
        search.buttons["Clear text"].firstMatch.tap()
        app.buttons["Everything"].firstMatch.tap()
        search.tap()
        search.typeText("photo")
        XCTAssertTrue(el("fm-row-phone-plus").waitForExistence(timeout: 5), "the + is found by photo")
    }
}

final class FlowMapPhoneTests: FlowMapTests {}

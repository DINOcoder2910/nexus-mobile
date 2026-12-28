// covers: Sources/Screens/{FlowMapView,GuideView}.swift, Sources/Guide/{MapParts,GuideRows}.swift, Resources/Tools/guide/flowmap.json, tools/flowmap/**, NC/GuideMaps.swift
import XCTest

/// How Nexus works › Flow map as redrawn (Dec 28 2026): a row for every way in with where it lands, the picked one at the side (the
/// iPhone's page), its kinds at the left, the filter in the bar, and what could merge or go. FlowMapPhoneTests runs the same on the
/// iPhone. Screenshots "flowmap-pad-…", "flowmap-phone-…".
class FlowMapTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    private var pre: String { phone ? "flowmap-phone-" : "flowmap-pad-" }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, "the other device's class")
        continueAfterFailure = false
        if !phone { XCUIDevice.shared.orientation = .landscapeLeft }
    }
    override func tearDown() { if !phone { XCUIDevice.shared.orientation = .landscapeLeft } }

    private func open(_ arguments: [String] = []) {
        app.openHowNexusWorks(arguments)
        app.turnGuideTab("Flow map")
        XCTAssertTrue(app.buttons["fm-view"].firstMatch.waitForExistence(timeout: 10), "the Flow map didn't open")
    }
    /// a kind, the Inbox answer or the suggestions: in the left column, or in its menu over the list
    private func part(_ id: String) {
        let row = app.buttons["fm-part-" + id].firstMatch
        if !row.exists { app.buttons["fm-parts"].firstMatch.tap() }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "nothing goes to \(id)")
        row.tap()
        sleep(2)
    }
    private func filter(_ id: String) {
        app.buttons["fm-view"].firstMatch.tap()
        app.pickInMenu(id)
        sleep(1)
    }
    private func find(_ words: String) {
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no Find in the bar")
        field.tap()
        field.typeText(words)
    }
    private func title(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'detail-title' AND label CONTAINS %@", words)).firstMatch
    }

    func testPickAWayIn() {
        open(["-NexusTestDark"])
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'fm-row-'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 8), "no ways in")
        tableShot(pre + "dark")
        first.tap()
        XCTAssertTrue(app.el("fm-reach").waitForExistence(timeout: 8), "a tap didn't open how he gets to it")
        XCTAssertTrue(app.el("fm-lands").exists, "it doesn't say where it lands")
        sleep(1)
        tableShot(pre + "dark-picked")
    }

    func testTheInboxAndASuggestion() {
        open()
        part("inbox")
        XCTAssertTrue(app.el("fm-inbox").waitForExistence(timeout: 5), "Is the Inbox dead? isn't under the map")
        tableShot(pre + "inbox-light")
        part("ideas")
        let idea = app.buttons["fm-idea"].firstMatch
        XCTAssertTrue(idea.waitForExistence(timeout: 5) && idea.isHittable, "the suggestions aren't under the map")
        idea.tap()
        XCTAssertTrue(app.el("fm-idea-status").waitForExistence(timeout: 8), "a suggestion doesn't say where it stands")
        sleep(1)
        tableShot(pre + "idea-light")
        // Show on the map lights the ways it joins, the first in sight
        app.buttons["fm-idea-show"].firstMatch.tap()
        sleep(2)
        let lit = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'fm-row-' AND selected == true")).firstMatch
        XCTAssertTrue(lit.waitForExistence(timeout: 5) && lit.isHittable, "Show on the map lit nothing in sight")
        tableShot(pre + "lit-light")
    }

    func testFilterAndFind() {
        open(["-NexusTestDark"])
        // only the ways that can end in the Inbox (none always does: every add reads its words first)
        filter("fm-show-inbox")
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'fm-row-'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5) && first.label.contains("Inbox if unplaced"), "a way in that can't end in the Inbox: \(first.label)")
        XCTAssertFalse(app.el("fm-inbox").exists, "a filter still ends in the Inbox answer")
        tableShot(pre + "filter-dark")
        // a find inside the filter, then over everything on this device
        find("Save to Nexus")
        XCTAssertTrue(app.el("fm-row-share").waitForExistence(timeout: 5), "Save to Nexus puts a task the words don't place in the Inbox")
        app.searchFields.firstMatch.typeText(" zzqqxx")
        XCTAssertTrue(app.el("fm-none").waitForExistence(timeout: 5), "a find that matches nothing still shows ways in")
    }

    func testFindOnThisDevice() {
        open()
        filter(phone ? "fm-dev-iphone" : "fm-dev-ipad")
        find("photo")
        let plus = app.el("fm-row-phone-plus")
        XCTAssertTrue(plus.waitForExistence(timeout: 5), "the + isn't found by photo")
        plus.tap()
        XCTAssertTrue(app.el("fm-reach").waitForExistence(timeout: 8))
        sleep(1)
        tableShot(pre + "find-light-picked")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot(pre + "compact-dark")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'fm-row-'")).firstMatch.tap()
        XCTAssertTrue(app.el("fm-reach").waitForExistence(timeout: 8))
        sleep(1)
        tableShot(pre + "compact-dark-picked")
    }

    func testUprightItComesOverTheList() throws {
        try XCTSkipIf(phone, "iPad only")
        open(["-NexusTestDark"])
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'fm-row-'")).firstMatch.tap()
        XCTAssertTrue(app.el("fm-reach").waitForExistence(timeout: 8))
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssertTrue(app.el("fm-reach").exists, "turning the iPad lost what he picked")
        tableShot(pre + "portrait-dark-picked")
        app.buttons["detail-close"].firstMatch.tap()
        sleep(1)
        part("ideas")
        XCTAssertTrue(app.buttons["fm-idea"].firstMatch.waitForExistence(timeout: 5), "the parts' menu didn't go there")
    }
}

final class FlowMapPhoneTests: FlowMapTests {
    override class var forPhone: Bool { true }
}

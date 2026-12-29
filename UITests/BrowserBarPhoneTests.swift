// covers: Sources/Web/{PhoneBrowserBar,PhoneTabsPage,PhoneWebTabs,BrowserView,BrowserStart}.swift, NC/PhoneTabs.swift, Sources/Shell/SwipeBack.swift
import XCTest

/// The iPhone's Browser (Dec 29 2026): the page has the whole screen with one bar at the foot; tabs that are switched by a swipe on
/// the address, from its box, or on the tabs page; the bar shrinking while he reads down; the ways out. Local pages
/// (-NexusTestBrowser; long.… is several screens tall). The screenshots are "phone-web-…", dark unless they say light.
final class BrowserBarPhoneTests: XCTestCase {
    private var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = "phone-web-" + name
        a.lifetime = .keepAlways
        add(a)
    }
    private func holds(_ format: String, _ words: String, _ e: XCUIElement, _ secs: TimeInterval = 10) -> Bool {
        XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: format, words), object: e)], timeout: secs) == .completed
    }
    /// the address holds `words` (its value is the whole address)
    private func at(_ words: String, _ why: String, line: UInt = #line) {
        XCTAssertTrue(holds("value CONTAINS %@", words, el("browser-address"), 25), "\(why): \(el("browser-address").value as? String ?? "")", line: line)
    }
    private func count(_ n: Int, line: UInt = #line) {
        XCTAssertTrue(holds("value == %@", "\(n)", el("browser-tabs")), "not \(n) tabs: \(el("browser-tabs").value as? String ?? "")", line: line)
    }
    private func page(_ host: String) -> XCUIElement { app.webViews.staticTexts["A page on \(host)"].firstMatch }

    private func open(dark: Bool = true, _ more: [String] = []) {
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestBrowser", "-NexusTestMotion", "-NexusTestSlowToast"] + (dark ? ["-NexusTestDark"] : []) + more
        app.launch()
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 40), "Today isn't up")
        toBrowser()
    }
    private func toBrowser() {
        app.openGoAnywhere()
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText("browser")
        let row = app.buttons["go-p-browser"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "the box doesn't list the Browser")
        row.tap()
        XCTAssertTrue(el("browser-address").waitForExistence(timeout: 20), "the Browser has no bar")
    }
    private func go(_ host: String) {
        app.typeAddress("https://\(host)/\n")
        XCTAssertTrue(page(host).waitForExistence(timeout: 20), "\(host) didn't open")
    }
    /// a second tab, on `host`
    private func newTab(_ host: String) {
        el("browser-tabs").tap()
        XCTAssertTrue(el("browser-new-tab").waitForExistence(timeout: 5), "the tabs page has no +")
        el("browser-new-tab").tap()
        XCTAssertTrue(el("browser-start-page").waitForExistence(timeout: 10), "a new tab isn't the start page")
        go(host)
    }
    /// the address swiped: to the left is the next tab
    private func swipeAddress(left: Bool) {
        let e = el("browser-address")
        e.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.9 : 0.1, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: e.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.1 : 0.9, dy: 0.5)))
    }
    private func edgeSwipe() {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.4)).withOffset(CGVector(dx: 1, dy: 0))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 220, dy: 0)), withVelocity: .default, thenHoldForDuration: 0.1)
    }

    /// The page nearly the whole height, one bar, nothing else of Nexus's.
    func testWholePage() {
        open()
        shot("start")
        XCTAssertFalse(app.tabBars.firstMatch.exists && app.tabBars.firstMatch.isHittable, "the app's tab bar is still there")
        XCTAssertFalse(app.navigationBars["Browser"].exists, "the title is still there")
        XCTAssertFalse(app.buttons["phone-add"].firstMatch.exists, "the floating + is still there")
        XCTAssertFalse(el("browser-big-search").exists, "a second search box")
        go("long.example")
        let web = app.webViews.firstMatch.frame, all = app.frame
        XCTAssertGreaterThan(web.height, all.height * 0.88, "the page isn't as tall as the screen: \(web) in \(all)")
        XCTAssertGreaterThan(web.maxY, all.maxY - 2, "the page stops above the foot: \(web)")
        for id in ["browser-back", "browser-address", "browser-tabs", "browser-menu"] {
            let f = el(id).frame
            XCTAssertGreaterThanOrEqual(f.height, 43.5, "\(id) is too low to press")
            XCTAssertGreaterThan(f.minY, all.height * 0.85, "\(id) isn't at the foot")
        }
        shot("page")
    }

    func testLight() {
        open(dark: false)
        go("long.example")
        shot("page-light")
        newTab("second.example")
        el("browser-tabs").tap()
        XCTAssertTrue(el("browser-tab-1").waitForExistence(timeout: 5), "no second card")
        sleep(1)
        shot("tabs-light")
    }

    /// Reading down leaves the site alone; a tap or reading up brings the bar back.
    func testTheBarShrinks() {
        open()
        go("long.example")
        app.webViews.firstMatch.swipeUp()
        let small = el("browser-mini")
        XCTAssertTrue(small.waitForExistence(timeout: 5), "the bar didn't shrink")
        XCTAssertFalse(el("browser-address").exists, "both bars")
        shot("reading")
        small.tap()
        XCTAssertTrue(el("browser-address").waitForExistence(timeout: 5), "a tap didn't bring the bar back")
        app.webViews.firstMatch.swipeUp()
        XCTAssertTrue(small.waitForExistence(timeout: 5), "the bar didn't shrink again")
        app.webViews.firstMatch.swipeDown()
        XCTAssertTrue(el("browser-address").waitForExistence(timeout: 5), "reading up didn't bring the bar back")
    }

    func testTabs() {
        open()
        go("first.example")
        newTab("second.example")
        count(2)
        swipeAddress(left: false)
        at("first.example", "a swipe didn't go to the tab before")
        XCTAssertTrue(page("first.example").waitForExistence(timeout: 10), "the first tab's page isn't there")
        swipeAddress(left: true)
        at("second.example", "a swipe didn't go to the next tab")

        // the address offers the open tab first
        app.typeAddress("first")
        let row = el("browser-suggest-tab-0")
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the open tab isn't offered")
        shot("address")
        row.tap()
        at("first.example", "the open tab wasn't switched to")
        count(2)

        // the tabs page
        el("browser-tabs").tap()
        XCTAssertTrue(el("browser-tab-1-close").waitForExistence(timeout: 5), "no ✕ on a card")
        sleep(1)
        shot("tabs")
        el("browser-tab-1-close").tap()
        XCTAssertTrue(el("browser-tab-1").waitForNonExistence(timeout: 5), "the tab didn't close")
        el("browser-tabs-done").tap()
        at("first.example", "Done didn't go back to the page")
        count(1)

        // past the last tab, a new one
        swipeAddress(left: true)
        XCTAssertTrue(el("browser-start-page").waitForExistence(timeout: 5), "no new tab past the last")
        count(2)

        // all of them, and back
        el("browser-tabs").tap()
        el("browser-tabs-close-all").tap()
        XCTAssertTrue(el("browser-tab-1").waitForNonExistence(timeout: 5), "Close all left tabs")
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo after Close all")
        shot("closed-all")
        undo.tap()
        XCTAssertTrue(holds("label CONTAINS %@", "first.example", el("browser-tab-0")), "Undo didn't bring the tab back")
    }

    /// A link that asks for a window of its own opens a tab in front; its first page's Back leaves the Browser, the tabs stay.
    func testNewWindowAndBack() {
        open()
        go("long.example")
        app.webViews.links["In a new window"].firstMatch.tap()
        at("window.example", "the new window didn't open in front")
        count(2)
        el("browser-back").tap()
        XCTAssertTrue(app.buttons["launch-search"].firstMatch.waitForExistence(timeout: 8), "Back on a first page didn't leave")
        toBrowser()
        count(2)
        at("window.example", "not the page he left")
    }

    func testLeaveFromTheMenu() {
        open()
        go("long.example")
        el("browser-menu").tap()
        XCTAssertTrue(el("browser-find").waitForExistence(timeout: 5), "the page's list isn't in ⋯")
        shot("menu")
        XCTAssertTrue(el("browser-leave").isHittable, "the way out is under the menu's edge")
        el("browser-leave").tap()
        XCTAssertTrue(app.buttons["launch-search"].firstMatch.waitForExistence(timeout: 8), "Leave the Browser didn't go back to Go")
        XCTAssertTrue(app.tabBars.firstMatch.isHittable, "the app's tab bar didn't come back")
    }

    func testEdgeSwipe() {
        open()
        go("first.example")
        // over the page: the tabs page first
        el("browser-tabs").tap()
        XCTAssertTrue(el("browser-tabs-done").waitForExistence(timeout: 5), "the tabs page didn't open")
        edgeSwipe()
        XCTAssertTrue(el("browser-tabs-done").waitForNonExistence(timeout: 5), "the swipe didn't close the tabs page")
        at("first.example", "the swipe went too far")
        edgeSwipe()
        XCTAssertTrue(app.buttons["launch-search"].firstMatch.waitForExistence(timeout: 8), "the swipe on a first page didn't leave")
    }

    /// The tabs come back after the app was closed.
    func testTabsAreKept() {
        open()
        go("first.example")
        newTab("second.example")
        sleep(1)
        app.terminate()
        open(["-NexusTestKeepTabs"])
        count(2)
        at("second.example", "not the tab he was on")
        XCTAssertTrue(page("second.example").waitForExistence(timeout: 20), "its page didn't load")
    }
    private func open(_ more: [String]) { open(dark: true, more) }

    func testOnItsSide() {
        open()
        go("long.example")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        let all = app.frame
        for id in ["browser-back", "browser-address", "browser-tabs", "browser-menu"] {
            XCTAssertTrue(el(id).isHittable && all.contains(el(id).frame), "\(id) isn't in reach on its side: \(el(id).frame)")
        }
        XCTAssertGreaterThan(app.webViews.firstMatch.frame.height, all.height * 0.88, "the page isn't as tall as the screen")
        shot("sideways")
        el("browser-tabs").tap()
        XCTAssertTrue(el("browser-tabs-done").waitForExistence(timeout: 5), "the tabs page didn't open")
        shot("sideways-tabs")
    }
}

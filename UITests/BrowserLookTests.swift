// covers: Sources/Web/**, NC/WebCarry.swift, NC/WebHistory.swift, NC/WebLists.swift, NC/HistoryTable.swift
import XCTest

/// The Browser's new tab and library of Dec 23 2026 (the laptop's Start.tsx and Library.tsx), on BrowserTests' files with a made
/// history (`-NexusTestBrowser`, `-NexusTestWebHistory`): the subject on now is Chemistry all day. Screenshots are "browser-look-…"
/// (iPad) and "phone-browser-look-…" (iPhone).
class BrowserLookTests: XCTestCase {
    var app = XCUIApplication()
    class var forPhone: Bool { false }
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    override func tearDownWithError() throws { XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = (phone ? "phone-browser-look-" : "browser-look-") + name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(a.name ?? name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func open(_ more: [String] = ["-NexusTestWebHistory"]) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestBrowser", "-NexusTestMotion"] + more
        app.launch()
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 40), "Today isn't up")
        app.openGoAnywhere()
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText("browser")
        let row = app.buttons["go-p-browser"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "the box doesn't list the Browser")
        row.tap()
        XCTAssertTrue(el(search).waitForExistence(timeout: 20), "the new tab has no search box")
    }

    /// where he types: the iPhone's start page has the bar at its foot, no box of its own
    var search: String { phone ? "browser-address" : "browser-big-search" }

    /// Swipes the page until `e` can be tapped.
    func reach(_ e: XCUIElement, _ why: String) {
        var swipes = 0
        while !(e.waitForExistence(timeout: 1) && e.isHittable) && swipes < 10 {
            app.swipeUp(velocity: .slow)
            swipes += 1
        }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }

    func label(_ id: String) -> String { let e = el(id); return e.waitForExistence(timeout: 8) ? e.label : "not there" }

    /// The new tab: the class on now, the page he highlighted first, then those on a site only it uses, and today in one line, in order.
    func testCarryOn() {
        open()
        XCTAssertTrue(label("browser-carry-on").contains("Carry on with Chemistry HL"), "the class on now: \(label("browser-carry-on"))")
        XCTAssertTrue(label("browser-carry-on").contains("Class now"), "why it is first: \(label("browser-carry-on"))")
        XCTAssertTrue(label("browser-carry-0").contains("1 highlight"), "the highlighted page first: \(label("browser-carry-0"))")
        XCTAssertTrue(label("browser-carry-1").contains("Iron"), "then the site only Chemistry uses: \(label("browser-carry-1"))")
        XCTAssertFalse(app.buttons.containing(NSPredicate(format: "identifier BEGINSWITH 'browser-carry-' AND label CONTAINS 'Othello'")).firstMatch.exists, "another subject's page is carried on with")
        let order = (phone ? ["browser-date", "browser-pinned-0", "browser-carry-0", "browser-day"] : ["browser-date", "browser-big-search", "browser-pinned-0", "browser-carry-0", "browser-day"]).map { el($0).frame.minY }
        XCTAssertEqual(order, order.sorted(), "the order of the first screen")
        shot("newtab-light")
        reach(el("browser-door-history"), "no History door")
        XCTAssertFalse(el("browser-door-downloads").exists, "a door with nothing behind it")
        shot("newtab-foot-light")
    }

    func testCarryOnDark() {
        open(["-NexusTestWebHistory", "-NexusTestDark"])
        XCTAssertTrue(el("browser-carry").waitForExistence(timeout: 8), "nothing to carry on with")
        shot("newtab-dark")
        reach(el("browser-door-history"), "no History door")
        el("browser-door-history").tap()
        XCTAssertTrue(el("browser-library-title").waitForExistence(timeout: 5), "the library didn't open")
        shot("library-history-dark")
        el("browser-library-highlights").tap()
        XCTAssertTrue(el("browser-highlight").waitForExistence(timeout: 5), "no highlight")
        shot("library-highlights-dark")
    }

    /// The iPad beside another app's width is tried upright: the column narrows, nothing is cut.
    func testUpright() throws {
        try XCTSkipIf(phone, "the iPad's other way up")
        open()
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(el("browser-carry").waitForExistence(timeout: 8), "nothing to carry on with")
        shot("newtab-upright")
    }

    /// Typing in the box goes there, and a page opened is in this device's history.
    func testSearchBoxAndHistory() {
        open([])
        XCTAssertFalse(el("browser-door-history").exists, "a History door with no history")
        if phone { app.typeAddress("example.com\n") } else {
            let box = el("browser-big-search")
            box.tap()
            box.typeText("example.com\n")
        }
        XCTAssertTrue(app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS 'A page on'")).firstMatch.waitForExistence(timeout: 30), "the page isn't shown")
        sleep(3)
        app.browserTool("browser-start").tap()
        reach(el("browser-door-history"), "the page isn't in the history")
        el("browser-door-history").tap()
        XCTAssertTrue(label("browser-library-count").contains("1 page, on this"), "how many, and where: \(label("browser-library-count"))")
        XCTAssertTrue(label("browser-history-row").contains("example.com"), "the page: \(label("browser-history-row"))")
    }

    /// History by day with a site's pages gathered, the search, one page and a day taken out with Undo, all cleared.
    func testLibrary() {
        open()
        reach(el("browser-door-history"), "no History door")
        el("browser-door-history").tap()
        let count = el("browser-library-count")
        XCTAssertTrue(label("browser-library-count").hasPrefix("10 pages, on this"), count.label)
        XCTAssertTrue(label("browser-history-site-rsc.org").contains("2 pages"), "a site's pages aren't gathered")
        shot("library-history-light")
        el("browser-history-menu").tap()
        let off = app.buttons["Remove from History"].firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 5), "a page's ⋯ has no Remove from History")
        off.tap()
        XCTAssertTrue(waitLabel(count, "9 pages"), "the page is still there: \(count.label)")
        let undo = el("toast-undo-action")
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo")
        undo.tap()
        XCTAssertTrue(waitLabel(count, "10 pages"), "Undo didn't bring it back: \(count.label)")
        // the search, over titles and addresses
        let search = el("browser-library-search")
        search.tap()
        search.typeText("khan")
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Khan Academy'")).firstMatch.waitForExistence(timeout: 5), "the search doesn't find a page")
        XCTAssertFalse(el("browser-history-site-rsc.org").exists, "the search kept what doesn't match")
        shot("library-search")
        // another page of the library starts with an empty search
        el("browser-library-bookmarks").tap()
        XCTAssertTrue(el("browser-folder-Bookmarks").waitForExistence(timeout: 5), "no Bookmarks folder")
        shot("library-bookmarks-light")
        el("browser-library-highlights").tap()
        XCTAssertTrue(el("browser-highlight").waitForExistence(timeout: 5), "no highlight")
        shot("library-highlights-light")
        el("browser-library-later").tap()
        XCTAssertTrue(el("browser-library-later-row").waitForExistence(timeout: 5), "nothing to read later")
        shot("library-later-light")
        el("browser-library-history").tap()
        let clear = el("browser-history-clear")
        reach(clear, "no Clear all history")
        clear.tap()
        XCTAssertTrue(el("browser-library-nothing").waitForExistence(timeout: 5), "the history isn't cleared")
        shot("library-history-empty")
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo after clearing")
        undo.tap()
        XCTAssertTrue(waitLabel(count, "10 pages"), "Undo didn't bring the history back: \(count.label)")
    }

    /// History as a table: by site, then the library's own search over it, and back to the days.
    func testHistoryTable() {
        open()
        reach(el("browser-door-history"), "no History door")
        el("browser-door-history").tap()
        XCTAssertTrue(el("browser-history-look").waitForExistence(timeout: 8), "History has no Days | Table switch")
        el("browser-history-look").buttons["Table"].firstMatch.tap()
        let site = app.buttons["table-view-site"].firstMatch
        XCTAssertTrue(site.waitForExistence(timeout: 8), "the table has no views")
        shot("library-history-table")
        site.tap()
        XCTAssertTrue(el("table-group-site=desmos.com").waitForExistence(timeout: 5), "it isn't grouped by site")
        let search = el("browser-library-search")
        search.tap()
        search.typeText("khan")
        XCTAssertTrue(el("table-group-site=desmos.com").waitForNonExistence(timeout: 5), "the search kept what doesn't match")
        shot("library-history-table-search")
        el("browser-history-look").buttons["Days"].firstMatch.tap()
        XCTAssertTrue(el("browser-history-row").waitForExistence(timeout: 5), "the days didn't come back")
    }

    func waitLabel(_ e: XCUIElement, _ words: String) -> Bool {
        XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "label CONTAINS %@", words), evaluatedWith: e)], timeout: 10) == .completed
    }
}

final class BrowserLookPhoneTests: BrowserLookTests {
    override class var forPhone: Bool { true }
}

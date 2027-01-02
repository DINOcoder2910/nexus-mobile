// covers: Sources/Web/PageAlert*.swift, Sources/Web/BrowserView.swift, Sources/Web/BrowserLibrary.swift, NC/PageAlerts.swift
import XCTest

/// Page alerts in the Browser (Dec 27 2026) on made-up pages and alerts (`-NexusTestPageAlerts` with `-NexusTestBrowser`: no site is
/// asked). They need the Rust core of the nexus commit whose page alerts take `pages`: on an older one the Browser shows none of this.
/// Screenshots are "page-alerts-…" (iPad) and "phone-page-alerts-…" (iPhone).
class PageAlertsTests: XCTestCase {
    var app = XCUIApplication()
    class var forPhone: Bool { false }
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = (phone ? "phone-page-alerts-" : "page-alerts-") + name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func open(_ more: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestBrowser", "-NexusTestPageAlerts", "-NexusTestMotion"] + more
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
        XCTAssertTrue(el(box).waitForExistence(timeout: 20), "the new tab has no search box")
    }

    /// where an address is typed on a new tab: the iPhone has its bar at the foot alone
    var box: String { phone ? "browser-address" : "browser-big-search" }

    func go(_ address: String) {
        if phone { return app.typeAddress(address + "\n") }
        el(box).tap()
        app.typeText(address + "\n")
    }

    func sheet(_ address: String) {
        go(address)
        let menu = app.buttons["browser-menu"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 20), "the page has no menu")
        menu.tap()
        let tell = app.buttons["browser-page-alert"].firstMatch
        XCTAssertTrue(tell.waitForExistence(timeout: 8), "no Tell me when this changes (is the core older than nexus's page alerts?)")
        tell.tap()
    }

    func list() {
        let door = el("browser-door-alerts")
        var swipes = 0
        while !(door.waitForExistence(timeout: 1) && door.isHittable) && swipes < 10 { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(door.isHittable, "no Page alerts door")
        door.tap()
        XCTAssertTrue(el("page-alert-row").waitForExistence(timeout: 10), "no page alerts listed")
    }

    var rows: XCUIElementQuery { app.buttons.matching(identifier: "page-alert-row") }

    /// a shop's page: the price and stock now beside their choices, a price to wait for, and the alert in the list
    func testTellMeWhenAPriceFalls() {
        open()
        sheet("https://shop.example/robot-arm")
        let below = el("page-alert-choice-below")
        XCTAssertTrue(below.waitForExistence(timeout: 15), "the price isn't offered")
        XCTAssertTrue(below.label.contains("₹8,499 now"), below.label)
        XCTAssertTrue(el("page-alert-choice-stock").label.contains("Out of stock now"), el("page-alert-choice-stock").label)
        shot("sheet")
        below.tap()
        let price = app.textFields["page-alert-price"].firstMatch
        XCTAssertTrue(price.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["page-alert-save"].firstMatch.isEnabled, "it can be made without a price")
        price.tap()
        price.typeText("7000")
        shot("sheet-price")
        app.buttons["page-alert-save"].firstMatch.tap()
        XCTAssertTrue(app.buttons["page-alert-save"].firstMatch.waitForNonExistence(timeout: 20), "the sheet stayed")
        app.browserTool("browser-start").tap()
        list()
        XCTAssertEqual(rows.count, 4)
        XCTAssertTrue(rows.containing(NSPredicate(format: "label CONTAINS 'the price is ₹7,000 or less'")).firstMatch.exists, "the new one isn't listed")
    }

    /// a page without a price offers none, its own lines can be picked, and one that refuses says so
    func testOnlyWhatFitsAndWhyNot() {
        open()
        sheet("https://uni.example/apply")
        XCTAssertTrue(el("page-alert-choice-any").waitForExistence(timeout: 15))
        XCTAssertFalse(el("page-alert-choice-below").exists, "a price on a page without one")
        el("page-alert-choice-part").tap()
        let block = app.buttons.matching(identifier: "page-alert-block").containing(NSPredicate(format: "label CONTAINS '3 March 2027'")).firstMatch
        XCTAssertTrue(block.waitForExistence(timeout: 8), "the page's lines aren't listed")
        shot("parts")
        block.tap()
        let part = app.buttons["page-alert-part"].firstMatch
        XCTAssertTrue(part.waitForExistence(timeout: 8))
        XCTAssertTrue(part.label.contains("3 March 2027"), part.label)
        app.buttons["page-alert-cancel"].firstMatch.tap()
        app.browserTool("browser-start").tap()
        XCTAssertTrue(el(box).waitForExistence(timeout: 10))
        sheet("https://private.example/page")
        XCTAssertTrue(el("page-alert-why").waitForExistence(timeout: 15), "it doesn't say why")
        XCTAssertFalse(app.buttons["page-alert-save"].firstMatch.exists)
        shot("why-not")
    }

    /// the list: the unseen one first, its history marks it seen; pause, remove and Undo
    func testTheListAndItsHistory() {
        open()
        list()
        XCTAssertEqual(rows.count, 3)
        XCTAssertTrue(rows.element(boundBy: 0).label.contains("Distance sensor is ₹6,999 (was ₹7,499)"), rows.element(boundBy: 0).label)
        shot("list")
        rows.element(boundBy: 0).tap()
        XCTAssertTrue(el("page-alert-history-row").waitForExistence(timeout: 8), "no history")
        shot("history")
        app.buttons["page-alert-done"].firstMatch.tap()
        let seen = expectation(for: NSPredicate { [rows] _, _ in !rows.containing(NSPredicate(format: "label CONTAINS 'was ₹7,499'")).firstMatch.exists }, evaluatedWith: nil)
        wait(for: [seen], timeout: 10)
        app.buttons.matching(identifier: "page-alert-menu").element(boundBy: 0).tap()
        app.buttons["page-alert-remove"].firstMatch.tap()
        let undo = app.buttons["toast-undo-action"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 8), "no Undo")
        XCTAssertEqual(rows.count, 2)
        undo.tap()
        let back = expectation(for: NSPredicate { [rows] _, _ in rows.count == 3 }, evaluatedWith: nil)
        wait(for: [back], timeout: 10)
    }

    func testInTheDark() {
        open(["-NexusTestDark"])
        list()
        shot("list-dark")
        app.buttons["browser-library-close"].firstMatch.tap()
        sheet("https://shop.example/robot-arm")
        XCTAssertTrue(el("page-alert-choice-stock").waitForExistence(timeout: 15))
        shot("sheet-dark")
    }
}

final class PageAlertsPhoneTests: PageAlertsTests {
    override class var forPhone: Bool { true }
}

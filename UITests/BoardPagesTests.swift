// covers: @boardbar, Sources/Boards/BoardController+Pages.swift, Sources/Boards/BoardShortcuts.swift
import XCTest

/// Pages on a board (Dec 5 2026, as the laptop's Pages column and OneNote's page list): the board's title menu lists the other
/// boards of its notebook folder, this one ticked, with Next page and Previous page; a row opens that board in this one's place.
/// On the nested notebooks of `-NexusTestNestedNotebooks` (Sources/Common/TestHooks.swift): R3 Energetics › Week 1 holds
/// Calorimetry and Enthalpy of combustion. The screenshots ("pages-…") are printed in the ui-check log.
final class BoardPagesTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("the iPad's board bar") }
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// The title menu's Pages, opened (a menu row tapped while the menu is still opening can be dropped: try once more).
    func openPages() {
        let title = app.buttons["board-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 20), "no title button on the board")
        title.tap()
        let pages = app.buttons["Pages"].firstMatch
        if !pages.waitForExistence(timeout: 5) { title.tap() }
        XCTAssertTrue(pages.waitForExistence(timeout: 5), "no Pages in the title menu")
        pages.tap()
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        app.launchArguments = ["-NexusTestNestedNotebooks"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 20), "the sidebar isn't up")
        sleep(2)

        // Calorimetry, found from the sidebar's find field
        let field = app.textFields["notebook-find"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no find field at the top of the sidebar")
        field.tap()
        field.typeText("calor")
        let calorimetry = app.collectionViews.firstMatch.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Calorimetry")).firstMatch
        XCTAssertTrue(calorimetry.waitForExistence(timeout: 20), "Calorimetry wasn't found")
        calorimetry.tap()
        XCTAssertTrue(app.buttons["Insert"].firstMatch.waitForExistence(timeout: 20), "Calorimetry didn't open")
        sleep(1)

        // Pages: the folder's boards, Next page to the other one
        openPages()
        let other = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Enthalpy of combustion")).firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 10), "the other board of Week 1 isn't in Pages")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "New page")).firstMatch.exists, "no New page in Pages")
        sleep(1)
        shot("pages-menu-\(mode)")
        other.tap()
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "Enthalpy of combustion"), object: app.buttons["board-title"].firstMatch)
        XCTAssertEqual(XCTWaiter().wait(for: [moved], timeout: 20), .completed, "the board from Pages didn't open in this one's place")
        sleep(1)
        shot("pages-opened-\(mode)")

        // with the app's sidebar open beside the board (about 904 points on an 11-inch iPad), its name still has room and nothing
        // of the bar is lost
        let title = app.buttons["board-title"].firstMatch, side = app.buttons["Sidebar"].firstMatch
        let before = title.frame.minX
        side.tap()
        sleep(2)
        shot("pages-sidebar-\(mode)")
        XCTAssertTrue(title.exists, "no name on the bar beside the sidebar")
        XCTAssertGreaterThan(title.frame.minX, before + 150, "the sidebar didn't open beside the board")
        XCTAssertGreaterThan(title.frame.width, 100, "the board's name is squeezed beside the sidebar")
        for id in ["board-mode-draw", "board-page-place", "board-more"] { XCTAssertTrue(app.buttons[id].firstMatch.exists, "no \(id) beside the sidebar") }

        // upright, without the sidebar
        side.tap()
        sleep(1)
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        shot("pages-upright-\(mode)")
        XCTAssertTrue(title.exists, "no name on the upright bar")
        XCTAssertGreaterThan(title.frame.width, 100, "the board's name is squeezed on an upright iPad")
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func testPagesLight() { run(dark: false) }
    func testPagesDark() { run(dark: true) }
}

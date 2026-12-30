// covers: Sources/Cards/**, Sources/Common/TestHooks+CardLibrary.swift, Sources/Common/DataTable/**, NC/{CardLibrary,CardProps,TableColumns}.swift
import XCTest

/// The library's page on the iPad (TestHooks+CardLibrary.swift's cards). Screenshots "cards-pad-…".
final class CardsPageTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("the iPad's page") }
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
    func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    @discardableResult
    func press(_ id: String, _ why: String) -> XCUIElement {
        let e = app.buttons[id].firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: 12), why)
        e.tap()
        return e
    }
    /// a cell by what it says: its column's id holds a hash of the property's name
    func cell(_ card: String, _ says: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "table-cell-\(card)-", says)).firstMatch
    }
    func head(_ column: String, _ says: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label == %@", "table-column-head-\(column)", says)).firstMatch
    }
    func open(_ tag: String, _ more: [String] = []) {
        app.launchArguments = ["-NexusTestCardLibrary", "-NexusTestCardsPage", tag] + more
        app.launch()
        XCTAssertTrue(app.buttons["cards-new"].firstMatch.waitForExistence(timeout: 40), "the library didn't open")
    }

    func testFromTheBrain() {
        app.launchArguments = ["-NexusTestCardLibrary"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
        app.open(URL(string: "nexus://screen/ideas")!)
        press("Brain", "no Brain beside the ideas")
        press("brain-cards", "no Cards in the Brain's bar")
        XCTAssertTrue(app.buttons["cards-new"].firstMatch.waitForExistence(timeout: 20), "the library didn't open")
        XCTAssertTrue(app.buttons["table-row-lib-kuhn-book"].firstMatch.waitForExistence(timeout: 20), "the cards aren't there")
    }

    func testAllTheCardsAndATag() {
        open("all")
        XCTAssertTrue(any("table-grid").waitForExistence(timeout: 20), "all the cards aren't a table")
        XCTAssertTrue(app.buttons["table-row-lib-loose"].firstMatch.waitForExistence(timeout: 8), "a card without a tag isn't there")
        shot("cards-pad-all-light")
        press("cards-tag-Book", "no tags beside the cards")
        XCTAssertTrue(cell("lib-kuhn-book", "Status: Reading").waitForExistence(timeout: 10), "a tag's properties aren't its columns")
        XCTAssertFalse(app.buttons["table-row-lib-loose"].firstMatch.exists, "a card without the tag is there")
        shot("cards-pad-tag-light")
        // a cell is changed where it stands
        cell("lib-kuhn-book", "Status: Reading").tap()
        XCTAssertTrue(app.textFields["choice-find"].firstMatch.waitForExistence(timeout: 8), "the cell didn't open its choices")
        shot("cards-pad-cell-light")
        app.buttons.matching(identifier: "choice-row").matching(NSPredicate(format: "label CONTAINS 'To read'")).firstMatch.tap()
        XCTAssertTrue(cell("lib-kuhn-book", "Status: To read").waitForExistence(timeout: 10), "the cell didn't change")
        press("cards-toast-undo", "no Undo")
        XCTAssertTrue(cell("lib-kuhn-book", "Status: Reading").waitForExistence(timeout: 10), "Undo didn't bring it back")
        press("table-row-lib-kuhn-book", "no row to open")
        XCTAssertTrue(any("card-title").waitForExistence(timeout: 12), "the card's page didn't open")
    }

    func testByStatusAndANewCardThere() {
        open("Book")
        press("table-view-by", "no By status")
        XCTAssertTrue(head("Reading", "Reading · 1").waitForExistence(timeout: 10), "no column for Reading")
        XCTAssertTrue(head("", "No status · 1").exists, "no column for a book without a status")
        shot("cards-pad-by-status-light")
        // Move to… in the hold menu
        app.buttons["table-card-lib-kuhn-book"].firstMatch.press(forDuration: 1.2)
        let move = app.buttons["Move to…"].firstMatch
        XCTAssertTrue(move.waitForExistence(timeout: 8), "no Move to")
        move.tap()
        let to = app.buttons["table-move-Read"].firstMatch
        XCTAssertTrue(to.waitForExistence(timeout: 8), "Read isn't offered")
        to.tap()
        XCTAssertTrue(head("Read", "Read · 3").waitForExistence(timeout: 10), "the card didn't move")
        press("cards-toast-undo", "no Undo")
        XCTAssertTrue(head("Reading", "Reading · 1").waitForExistence(timeout: 10), "Undo didn't move it back")
        // dragged across (held shorter than the menu takes), to a column that is whole: held at the row's edge, the columns scroll on
        let from = app.buttons["table-card-lib-kuhn-book"].firstMatch
        from.press(forDuration: 0.6, thenDragTo: any("table-column-To read"), withVelocity: .slow, thenHoldForDuration: 0.5)
        XCTAssertTrue(head("To read", "To read · 3").waitForExistence(timeout: 12), "dragging didn't move the card")
        press("table-column-add-To read", "no New card in a column")
        XCTAssertTrue(app.buttons["Status: To read"].firstMatch.waitForExistence(timeout: 15), "the new card hasn't the column's choice")
        shot("cards-pad-new-in-column-light")
    }

    func testAViewIsKept() {
        open("Book")
        press("table-sort", "no Sort")
        press("table-sort-add", "nothing to sort by")
        let pages = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'table-sort-add-' AND label == 'Pages'")).firstMatch
        XCTAssertTrue(pages.waitForExistence(timeout: 8), "Pages isn't offered")
        pages.tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.95)).tap()
        press("table-views-more", "no menu of views")
        press("table-view-new", "the view can't be kept")
        let name = app.alerts.textFields.firstMatch // (a field in an alert keeps no name of its own)
        XCTAssertTrue(name.waitForExistence(timeout: 8), "no name asked")
        name.tap()
        name.typeText("Longest")
        app.alerts.buttons["Save"].firstMatch.tap()
        let kept = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'table-view-' AND label == 'Longest'")).firstMatch
        XCTAssertTrue(kept.waitForExistence(timeout: 10), "the view isn't in the strip")
        shot("cards-pad-view-light")
    }

    func testSeveralAtOnce() {
        open("Book")
        press("cards-more", "no menu")
        press("cards-select", "no Select")
        press("table-row-lib-kuhn-book", "no row to pick")
        press("table-row-lib-levi-book", "no second row to pick")
        XCTAssertEqual(app.staticTexts["cards-picked"].firstMatch.label, "2 cards picked")
        press("cards-bar-set", "no Property")
        press("cards-set-Status", "Status isn't offered")
        XCTAssertTrue(app.textFields["choice-find"].firstMatch.waitForExistence(timeout: 8), "the choices didn't open")
        shot("cards-pad-several-light")
        app.buttons.matching(identifier: "choice-row").matching(NSPredicate(format: "label BEGINSWITH 'Read' AND NOT label BEGINSWITH 'Reading'")).firstMatch.tap()
        let undo = app.buttons["cards-toast-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "no Undo for both")
        press("cards-pick-done", "no Done")
        XCTAssertTrue(cell("lib-levi-book", "Status: Read").waitForExistence(timeout: 10), "the second card didn't change")
        undo.tap()
        XCTAssertTrue(cell("lib-kuhn-book", "Status: Reading").waitForExistence(timeout: 10), "one Undo didn't bring both back")
        XCTAssertTrue(cell("lib-levi-book", "Status: To read").waitForExistence(timeout: 10), "one Undo didn't bring both back")
    }

    func testInTheDark() {
        open("Book", ["-NexusTestDark"])
        XCTAssertTrue(cell("lib-kuhn-book", "Status: Reading").waitForExistence(timeout: 20), "no table")
        shot("cards-pad-tag-dark")
        press("table-view-by", "no By status")
        XCTAssertTrue(head("Reading", "Reading · 1").waitForExistence(timeout: 10), "no columns")
        shot("cards-pad-by-status-dark")
        press("cards-all", "no All cards")
        XCTAssertTrue(app.buttons["table-row-lib-loose"].firstMatch.waitForExistence(timeout: 10), "all the cards aren't there")
        shot("cards-pad-all-dark")
    }
}

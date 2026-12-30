// covers: Sources/Cards/**, Sources/Common/TestHooks+CardLibrary.swift, Sources/Common/DataTable/**, Sources/Ideas/BrainView.swift, NC/{CardLibrary,CardProps,TableColumns}.swift
import XCTest

/// The library's page on the iPhone (CardsPageTests' cards). Screenshots "cards-phone-…".
final class CardsPagePhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("the iPhone's page") }
    }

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
    func head(_ column: String, _ says: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label == %@", "table-column-head-\(column)", says)).firstMatch
    }
    func open(_ tag: String, _ more: [String] = []) {
        app.launchArguments = ["-NexusTestCardLibrary", "-NexusTestSlowToast", "-NexusTestCardsPage", tag] + more
        app.launch()
        XCTAssertTrue(app.buttons["cards-more"].firstMatch.waitForExistence(timeout: 40), "the library didn't open")
    }
    /// a view of the page, picked behind View in the bar
    func view(_ id: String, _ why: String, shot name: String? = nil) {
        press("table-open", "no View in the bar")
        let line = app.buttons["table-view-" + id].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 8), why)
        if let name { shot(name) }
        line.tap()
        press("table-sheet-done", "View has no Done")
    }

    func testFromTheBrain() {
        app.launchArguments = ["-NexusTestCardLibrary"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
        app.open(URL(string: "nexus://screen/ideas")!)
        press("Brain", "no Brain beside the ideas")
        press("brain.more", "no ⋯ in the Brain's bar")
        press("brain-cards", "no Cards in the Brain's ⋯")
        XCTAssertTrue(app.buttons["cards-row-lib-kuhn-book"].firstMatch.waitForExistence(timeout: 20), "the cards aren't there")
        shot("cards-phone-all-light")
        press("cards-tag-Book", "no strip of tags")
        XCTAssertTrue(app.buttons["cards-row-lib-loose"].firstMatch.waitForNonExistence(timeout: 10), "a card without the tag is there")
        shot("cards-phone-tag-light")
        press("cards-row-lib-kuhn-book", "no card to open")
        XCTAssertTrue(any("card-title").waitForExistence(timeout: 12), "the card's page didn't open")
    }

    func testByStatusOneColumnWide() {
        open("Book")
        view("by", "no By status", shot: "cards-phone-view-light")
        XCTAssertTrue(head("To read", "To read · 2").waitForExistence(timeout: 10), "no column for To read")
        shot("cards-phone-by-status-light")
        app.buttons["table-card-lib-levi-book"].firstMatch.press(forDuration: 1.2)
        let move = app.buttons["Move to…"].firstMatch
        XCTAssertTrue(move.waitForExistence(timeout: 8), "no Move to")
        move.tap()
        let to = app.buttons["table-move-Reading"].firstMatch
        XCTAssertTrue(to.waitForExistence(timeout: 8), "Reading isn't offered")
        to.tap()
        XCTAssertTrue(head("To read", "To read · 1").waitForExistence(timeout: 10), "the card didn't move")
        press("cards-toast-undo", "no Undo")
        XCTAssertTrue(head("To read", "To read · 2").waitForExistence(timeout: 10), "Undo didn't move it back")
        press("table-column-add-To read", "no New card in the column")
        XCTAssertTrue(any("card-title").waitForExistence(timeout: 15), "the new card's page didn't open")
    }

    func testTagsWithASwipeAndSeveralAtOnce() {
        open("all")
        let row = app.buttons["cards-row-lib-kuhn-book"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "no cards")
        row.swipeRight()
        press("cards-swipe-tags", "no Tags on a swipe")
        XCTAssertTrue(app.textFields["tag-find"].firstMatch.waitForExistence(timeout: 8), "the tags didn't open")
        shot("cards-phone-tags-light")
        app.buttons.matching(identifier: "tag-row").matching(NSPredicate(format: "label CONTAINS 'Experiment'")).firstMatch.tap()
        // (over the sheet, but under the camera's island, which takes a tap itself)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        XCTAssertTrue(app.textFields["tag-find"].firstMatch.waitForNonExistence(timeout: 8), "the tags didn't close")
        press("cards-toast-undo", "no Undo")
        press("cards-more", "no menu")
        press("cards-select", "no Select")
        row.tap()
        XCTAssertEqual(app.staticTexts["cards-picked"].firstMatch.label, "1 card picked")
        shot("cards-phone-several-light")
        press("cards-bar-out", "no Take out")
        XCTAssertTrue(row.waitForNonExistence(timeout: 10), "the card is still there")
        press("cards-toast-undo", "no Undo")
        XCTAssertTrue(row.waitForExistence(timeout: 12), "Undo didn't bring the card back")
    }

    func testFindAndANewCard() {
        open("all")
        let row = app.buttons["cards-row-lib-kuhn-book"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "no cards")
        press("cards-open-find", "no Find in the bar")
        let find = app.textFields["cards-find"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 8), "Find didn't open")
        find.typeText("Popper")
        XCTAssertTrue(row.waitForNonExistence(timeout: 8), "Find found nothing out")
        press("cards-find.close", "Find has no way back")
        XCTAssertTrue(row.waitForExistence(timeout: 8), "the cards didn't come back")
        press("cards-more", "no ⋯")
        press("cards-new", "⋯ has no New card")
        XCTAssertTrue(any("card-title").waitForExistence(timeout: 15), "the new card's page didn't open")
    }

    func testInTheDark() {
        open("all", ["-NexusTestDark"])
        XCTAssertTrue(app.buttons["cards-row-lib-kuhn-book"].firstMatch.waitForExistence(timeout: 20), "no cards")
        shot("cards-phone-all-dark")
        press("cards-tag-Book", "no strip of tags")
        view("by", "no By status")
        XCTAssertTrue(head("To read", "To read · 2").waitForExistence(timeout: 10), "no columns")
        shot("cards-phone-by-status-dark")
    }
}

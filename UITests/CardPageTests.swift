// covers: Sources/Cards/**, Sources/Common/TestHooks+CardLibrary.swift, Sources/Boards/CardEditor.swift, Sources/Boards/SourceCard{Face,Player}.swift, NC/{CardProps,CardLibrary}.swift
import XCTest

/// A card's own page on the iPad (TestHooks+CardLibrary.swift). Screenshots "card-page-…".
final class CardPageTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("the iPad's page") }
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

    func open(_ card: String, _ more: [String] = []) {
        app.launchArguments = ["-NexusTestCardLibrary", "-NexusTestCard", card] + more
        app.launch()
        XCTAssertTrue(any("card-title").waitForExistence(timeout: 40), "the card's page didn't open")
    }

    func testPageAndItsProperties() {
        open("lib-kuhn-book")
        XCTAssertTrue(app.buttons["card-tag-Book"].firstMatch.exists, "its tag isn't there")
        XCTAssertTrue(app.buttons["card-mention-day"].firstMatch.waitForExistence(timeout: 20), "today's page mentions it")
        XCTAssertTrue(app.buttons["card-board"].firstMatch.waitForExistence(timeout: 10), "the board it is on")
        shot("card-page-pad-light")
        // a choice that isn't there yet becomes one
        press("prop-open-Status", "no Status")
        let find = app.textFields["choice-find"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 8), "the choices didn't open")
        shot("card-page-pad-choices")
        find.tap()
        find.typeText("Given up")
        press("choice-make", "a new choice isn't offered")
        XCTAssertTrue(app.buttons["Status: Given up"].firstMatch.waitForExistence(timeout: 10), "the new choice isn't the value")
        press("cards-toast-undo", "no Undo")
        XCTAssertTrue(app.buttons["Status: Reading"].firstMatch.waitForExistence(timeout: 10), "Undo didn't bring the value back")
        // typed in place
        let pages = app.textFields["prop-in-Pages"].firstMatch
        XCTAssertTrue(pages.exists, "no Pages")
        pages.tap()
        pages.typeText("5\n")
        XCTAssertTrue(app.buttons["cards-toast-undo"].firstMatch.waitForExistence(timeout: 10), "the number wasn't saved")
        // its kinds
        press("prop-name-Status", "no property to press")
        XCTAssertTrue(app.buttons["prop-kind"].firstMatch.waitForExistence(timeout: 8), "the property didn't open")
        shot("card-page-pad-property")
    }

    func testTagsAndANewProperty() {
        open("lib-loose")
        press("card-add-tag", "no + Tag")
        let find = app.textFields["tag-find"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 8), "the tags didn't open")
        find.tap()
        find.typeText("Question")
        press("tag-make", "a new tag isn't offered")
        XCTAssertTrue(app.buttons["card-tag-Question"].firstMatch.waitForExistence(timeout: 10), "the new tag isn't on the card")
        // (beside the popover: the keyboard is over the page's foot)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.4)).tap()
        XCTAssertTrue(find.waitForNonExistence(timeout: 8), "the tags didn't close")
        press("prop-add", "no + Property")
        let name = app.textFields["prop-new-name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 8), "a new property has no name")
        name.typeText("Answered")
        shot("card-page-pad-new-property")
        press("prop-new-yesno", "no Yes or no")
        XCTAssertTrue(app.switches["prop-yes"].firstMatch.waitForExistence(timeout: 10), "the property isn't on the card")
        shot("card-page-pad-tagged")
    }

    func testWordsStayAndTakenOutComesBack() {
        open("lib-popper")
        let title = any("card-title")
        title.tap()
        title.typeText(" again")
        // gone before the pause is over: nothing is lost
        press("card-more", "no menu")
        press("card-take-out", "nothing to take it out with")
        XCTAssertTrue(any("card-gone").waitForExistence(timeout: 10), "a card that is gone doesn't say so")
        shot("card-page-pad-gone")
        press("card-put-back", "no way back")
        XCTAssertTrue(title.waitForExistence(timeout: 10), "it didn't come back")
        XCTAssertTrue((title.value as? String ?? "").contains("again"), "the title typed is lost")
    }

    func testAVideoInTheDark() {
        open("lib-video", ["-NexusTestSources", "-NexusTestDark"])
        XCTAssertTrue(any("card-source-top").waitForExistence(timeout: 10), "no video at the top")
        XCTAssertTrue(app.buttons["card-moment"].firstMatch.exists, "the moment in its words can't be pressed")
        shot("card-page-pad-video-dark")
    }

    func testATopicAndTheOddValueInTheDark() {
        open("lib-hawking-book", ["-NexusTestDark"])
        let pages = app.textFields["prop-in-Pages"].firstMatch
        XCTAssertTrue(pages.waitForExistence(timeout: 10), "no Pages")
        XCTAssertEqual(pages.value as? String, "about 250", "a value that isn't a number is shown as its words")
        shot("card-page-pad-dark")
        press("card-tag-Book", "no tag to press")
        XCTAssertTrue(any("cards-page").waitForExistence(timeout: 10), "a tag doesn't open its cards")
    }
}

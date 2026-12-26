// covers: Sources/Boards/BoardController+BoardOnBoard.swift, Sources/Boards/BoardOnBoardView.swift, Sources/Boards/BoardLookPicture.swift, Sources/Boards/BoardPickSheet.swift, NC/BoardOnBoard.swift
import XCTest

/// A board on a board on the iPad, on the board of `-NexusTestBoardOnBoard` (Sources/Common/TestHooks+BoardOnBoard.swift). The pictures
/// are "pad-onboard-…".
final class BoardOnBoardPadTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("the iPad's board") }
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
    func card(_ name: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'board-on-board' AND label == %@", name)).firstMatch
    }
    /// The board takes the touch, not the spoken element.
    func middle(_ e: XCUIElement) -> XCUICoordinate { e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) }
    func says(_ name: String, _ words: String) {
        wait(for: [expectation(for: NSPredicate(format: "value == %@", words), evaluatedWith: card(name))], timeout: 15)
    }

    func open(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestBoardOnBoard"] + more
        app.launch()
        XCTAssertTrue(card("Acids").waitForExistence(timeout: 40), "the board opened without the one on it")
        says("Acids", "Board")
        says("Bonding", "It isn’t there any more")
        app.putSidebarAway()
    }

    func testOpenedAndBack() {
        open()
        shot("pad-onboard-board")
        middle(card("Acids")).tap()
        XCTAssertTrue(app.buttons["board-card-open"].firstMatch.waitForExistence(timeout: 6), "no bar by the picked board")
        shot("pad-onboard-picked")
        middle(card("Acids")).tap()
        let back = app.buttons["board-back"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 15), "no way back")
        XCTAssertEqual(back.label, "Back to Overview")
        shot("pad-onboard-inside")
        back.tap()
        XCTAssertTrue(card("Acids").waitForExistence(timeout: 15), "not back on the first board")
        XCTAssertFalse(app.buttons["board-back"].firstMatch.exists, "a way back from where he began")
    }

    func testMovedAndTakenOff() {
        open()
        let was = card("Acids").frame
        // rested on, then moved: no tap first
        middle(card("Acids")).press(forDuration: 0.4, thenDragTo: middle(card("Acids")).withOffset(CGVector(dx: 260, dy: 90)), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
        XCTAssertEqual(card("Acids").frame.minX, was.minX + 260, accuracy: 24)
        XCTAssertEqual(card("Acids").frame.width, was.width, accuracy: 2)
        app.buttons["board-card-off"].firstMatch.tap()
        XCTAssertTrue(card("Acids").waitForNonExistence(timeout: 5), "still on the board")
        app.buttons.matching(NSPredicate(format: "label == 'Undo'")).firstMatch.tap()
        XCTAssertTrue(card("Acids").waitForExistence(timeout: 5), "Undo didn't bring it back")
    }

    func testFoundAgain() {
        open()
        middle(card("Bonding")).tap()
        let find = app.buttons["board-card-find"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 6), "no Find it")
        find.tap()
        let row = app.buttons["board-pick-Bonding now"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the board isn't offered")
        shot("pad-onboard-find")
        row.tap()
        XCTAssertTrue(card("Bonding now").waitForExistence(timeout: 6), "the card doesn't point at it")
        says("Bonding now", "Nothing on it yet")
    }

    func testANewOneInTheDark() {
        open(["-NexusTestDark"])
        shot("pad-onboard-dark")
        app.buttons.matching(NSPredicate(format: "label == 'Insert'")).firstMatch.tap()
        let row = app.buttons.matching(NSPredicate(format: "label == 'Board'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6), "Insert has no Board")
        row.tap()
        let name = app.textFields["board-new-name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 8), "nowhere to name it")
        name.tap()
        name.typeText("Salts")
        app.buttons["board-new-make"].firstMatch.tap()
        XCTAssertTrue(card("Salts").waitForExistence(timeout: 8), "the new board isn't on this one")
        says("Salts", "Nothing on it yet")
        shot("pad-onboard-dark-new")
    }
}

// covers: Sources/Boards/BoardController+BoardOnBoard.swift, Sources/Boards/BoardOnBoardView.swift, Sources/Boards/BoardLookPicture.swift, Sources/Boards/BoardPickSheet.swift, NC/BoardOnBoard.swift
import XCTest

/// A board on a board on the iPhone (BoardOnBoardPadTests' board). A finger draws on an iPhone's board, so the hand is picked first.
final class BoardOnBoardPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("the iPhone's board") }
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
    func tapCard(_ name: String) { card(name).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap() }

    func open(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestBoardOnBoard"] + more
        app.launch()
        XCTAssertTrue(card("Acids").waitForExistence(timeout: 40), "the board opened without the one on it")
        let hand = app.buttons["phone-tool-hand"].firstMatch
        XCTAssertTrue(hand.waitForExistence(timeout: 8), "no hand among the tools")
        if !hand.isSelected { hand.tap() }
        wait(for: [expectation(for: NSPredicate(format: "value == 'Board'"), evaluatedWith: card("Acids"))], timeout: 15)
    }

    func testOpenedAndBack() {
        open()
        shot("phone-onboard-board")
        tapCard("Acids")
        XCTAssertTrue(app.buttons["board-card-open"].firstMatch.waitForExistence(timeout: 6), "no bar by the picked board")
        shot("phone-onboard-picked")
        app.buttons["board-card-open"].firstMatch.tap()
        let back = app.buttons["board-back"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 15), "no way back")
        shot("phone-onboard-inside")
        back.tap()
        XCTAssertTrue(card("Acids").waitForExistence(timeout: 15), "not back on the first board")
    }

    func testOneHeHasInTheDark() {
        open(["-NexusTestDark"])
        shot("phone-onboard-dark")
        app.buttons["phone-tool-plus"].firstMatch.tap()
        let row = app.buttons.matching(NSPredicate(format: "label == 'Board'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6), "Insert has no Board")
        row.tap()
        let pick = app.buttons["board-pick-Bonding now"].firstMatch
        XCTAssertTrue(pick.waitForExistence(timeout: 10), "his boards aren't offered")
        shot("phone-onboard-pick")
        pick.tap()
        XCTAssertTrue(card("Bonding now").waitForExistence(timeout: 8), "it isn't on this board")
        shot("phone-onboard-dark-put")
    }
}

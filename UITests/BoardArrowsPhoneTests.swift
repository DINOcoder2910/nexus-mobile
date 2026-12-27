// covers: Sources/Boards/BoardController+Arrows.swift, Sources/Boards/BoardController+ArrowTools.swift, Sources/Boards/BoardController+ArrowMaking.swift, Sources/Boards/BoardArrowViews.swift, Sources/Boards/BoardPalette.swift, Sources/Common/TestHooks+Arrows.swift, Packages/NexusCore/Sources/NexusCore/BoardArrows.swift
import XCTest

/// Arrows on the iPhone's board (BoardArrowsPadTests' cards, in one column). The finger draws there, so the hand is picked first.
final class BoardArrowsPhoneTests: XCTestCase {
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

    func named(_ id: String, _ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@", id, title)).firstMatch
    }
    func card(_ title: String) -> XCUIElement { named("board-card", title) }
    var goes: XCUIElement { named("board-arrow", "Arrow from Redox to Oxidation states") }
    var arrows: XCUIElementQuery { app.descendants(matching: .any).matching(identifier: "board-arrow") }
    func top(_ e: XCUIElement) -> XCUICoordinate { e.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 60, dy: 18)) }

    func open(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestCards", "-NexusTestArrows"] + more
        app.launch()
        XCTAssertTrue(card("Redox").waitForExistence(timeout: 40), "the board opened without its cards")
        XCTAssertTrue(goes.waitForExistence(timeout: 8), "the board has no arrow")
        let hand = app.buttons["phone-tool-hand"].firstMatch
        XCTAssertTrue(hand.waitForExistence(timeout: 8), "no hand among the tools")
        // (a tap on the one in hand opens its sheet over the board)
        if !hand.isSelected { hand.tap() }
        sleep(1)
    }

    func testPickedAndDrawnFromADot() {
        open()
        shot("phone-arrows-board")
        goes.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let line = app.buttons["arrow-line"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 6), "a tap on an arrow brought no bar")
        shot("phone-arrows-bar")
        app.buttons["arrow-heads"].firstMatch.tap()
        let both = app.buttons["A head at both ends"].firstMatch
        XCTAssertTrue(both.waitForExistence(timeout: 6), "no ends to choose")
        both.tap()
        wait(for: [expectation(for: NSPredicate(format: "value CONTAINS 'both ends'"), evaluatedWith: goes)], timeout: 6)
        let n: Int = arrows.count
        top(card("Redox")).tap()
        sleep(1)
        shot("phone-arrows-dots")
        let dot = card("Redox").coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: 28, dy: 0))
        dot.press(forDuration: 0.05, thenDragTo: top(card("Oxidation states")), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
        XCTAssertEqual(arrows.count, n + 1, "the dot drew no arrow")
        shot("phone-arrows-two")
    }

    func testInsertedInTheDark() {
        open(["-NexusTestDark"])
        shot("phone-arrows-dark")
        let n: Int = arrows.count
        app.buttons["phone-tool-plus"].firstMatch.tap()
        let row = app.buttons.matching(NSPredicate(format: "label == 'Arrow'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6), "Insert has no Arrow")
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["arrow-drawer"].firstMatch.waitForExistence(timeout: 6))
        // a tap on each
        top(card("Oxidation states")).tap()
        top(card("Redox")).tap()
        sleep(1)
        XCTAssertEqual(arrows.count, n + 1, "two taps joined nothing")
        shot("phone-arrows-dark-new")
    }
}

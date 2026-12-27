// covers: Sources/Boards/BoardController+Sections.swift, Sources/Boards/BoardController+SectionTools.swift, Sources/Boards/BoardSectionViews.swift, Sources/Boards/BesideBar.swift, Sources/Boards/BoxHandles.swift, Sources/Boards/BoardController+GroupMove.swift, Sources/Common/TestHooks+Sections.swift, Packages/NexusCore/Sources/NexusCore/BoardSections.swift
import XCTest

/// Sections on the iPhone's board (BoardSectionsPadTests' board, in one column). The finger draws there, so the hand is picked first.
final class BoardSectionsPhoneTests: XCTestCase {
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
    func section(_ title: String) -> XCUIElement { named("board-section", title) }

    /// A finger on a section's title: the board itself takes the touch, not the spoken element.
    func on(_ s: XCUIElement, _ x: CGFloat = 60) -> XCUICoordinate { s.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: 12)) }

    func open(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestCards", "-NexusTestSections"] + more
        app.launch()
        XCTAssertTrue(card("Redox").waitForExistence(timeout: 40), "the board opened without its cards")
        XCTAssertTrue(section("Redox basics").waitForExistence(timeout: 8), "the board has no section")
        let hand = app.buttons["phone-tool-hand"].firstMatch
        XCTAssertTrue(hand.waitForExistence(timeout: 8), "no hand among the tools")
        // (a tap on the one in hand opens its sheet over the board)
        if !hand.isSelected { hand.tap() }
        sleep(1)
    }

    func testMovedFoldedAndColoured() {
        open()
        shot("phone-sections-board")
        let was: CGRect = card("Redox").frame
        let from = on(section("Redox basics"))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 4, dy: 60)), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
        XCTAssertGreaterThan(card("Redox").frame.minY, was.minY + 35, "the card in it stayed behind")
        let bar = app.buttons["section-colour"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 6), "a picked section has no bar")
        shot("phone-sections-bar")
        bar.tap()
        let green = app.buttons["Green"].firstMatch
        XCTAssertTrue(green.waitForExistence(timeout: 6), "no colours")
        shot("phone-sections-colours")
        green.tap()
        wait(for: [expectation(for: NSPredicate(format: "value CONTAINS 'Green'"), evaluatedWith: section("Redox basics"))], timeout: 6)
        on(section("Redox basics"), 12).tap()
        XCTAssertTrue(card("Redox").waitForNonExistence(timeout: 6), "folded, it still shows its card")
        shot("phone-sections-folded")
    }

    func testRenamedInTheDark() {
        open(["-NexusTestDark"])
        shot("phone-sections-dark")
        on(section("Redox basics")).doubleTap()
        let name = app.textFields["section-name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 6), "a double tap on the title doesn't rename it")
        shot("phone-sections-naming")
        name.typeText(" again\n")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'board-section' AND label CONTAINS 'again'")).firstMatch.waitForExistence(timeout: 6), "the name wasn't kept")
    }
}

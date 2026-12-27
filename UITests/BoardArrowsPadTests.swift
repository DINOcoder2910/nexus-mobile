// covers: Sources/Boards/BoardController+Arrows.swift, Sources/Boards/BoardController+ArrowTools.swift, Sources/Boards/BoardController+ArrowMaking.swift, Sources/Boards/BoardArrowViews.swift, Sources/Boards/BoardPalette.swift, Sources/Common/TestHooks+Arrows.swift, Packages/NexusCore/Sources/NexusCore/BoardArrows.swift
import XCTest

/// Arrows on the iPad's board: `-NexusTestCards -NexusTestArrows` (Sources/Common/TestHooks+Arrows.swift). Shots "pad-arrows-…".
final class BoardArrowsPadTests: XCTestCase {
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

    func named(_ id: String, _ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@", id, title)).firstMatch
    }
    func card(_ title: String) -> XCUIElement { named("board-card", title) }
    func arrow(_ from: String, _ to: String) -> XCUIElement { named("board-arrow", "Arrow from \(from) to \(to)") }
    func middle(_ e: XCUIElement) -> XCUICoordinate { e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) }

    /// A card's title, where a tap only picks it.
    func top(_ e: XCUIElement) -> XCUICoordinate { e.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 60, dy: 18)) }

    func open(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestCards", "-NexusTestArrows"] + more
        app.launch()
        XCTAssertTrue(card("Redox").waitForExistence(timeout: 40), "the board opened without its cards")
        wait(for: [expectation(for: NSPredicate(format: "label CONTAINS 'Electrons move'"), evaluatedWith: card("Redox"))], timeout: 15)
        XCTAssertTrue(arrow("Redox", "Oxidation states").waitForExistence(timeout: 8), "the board has no arrow")
        app.putSidebarAway()
    }

    func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex.first { $0.exists && $0.isHittable }
            ?? app.buttons[label].firstMatch
    }

    func choose(_ bar: String, _ row: String) {
        app.buttons[bar].firstMatch.tap()
        let r = app.buttons[row].firstMatch
        XCTAssertTrue(r.waitForExistence(timeout: 6), "no \(row) under \(bar)")
        r.tap()
        sleep(1)
    }

    func testItFollowsItsCard() {
        open()
        shot("pad-arrows-board")
        let a = arrow("Redox", "Oxidation states")
        let was: CGRect = a.frame, other: CGRect = arrow("Redox", "Why does").frame
        let from = top(card("Half equations"))
        XCTAssertTrue(arrow("Half equations", "Winkler").exists)
        let last: CGRect = arrow("Half equations", "Winkler").frame
        from.press(forDuration: 0.3, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 80)), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
        XCTAssertGreaterThan(arrow("Half equations", "Winkler").frame.midY, last.midY + 15, "the arrow stayed behind")
        XCTAssertEqual(a.frame.midY, was.midY, accuracy: 2, "another arrow moved")
        XCTAssertEqual(arrow("Redox", "Why does").frame.midY, other.midY, accuracy: 2)
        shot("pad-arrows-moved")
        button("Undo").tap()
        sleep(1)
        XCTAssertEqual(arrow("Half equations", "Winkler").frame.midY, last.midY, accuracy: 2, "one Undo didn't put it back")
    }

    func testPickedAndChanged() {
        open()
        middle(arrow("Redox", "Oxidation states")).tap()
        XCTAssertTrue(app.buttons["arrow-turn"].firstMatch.waitForExistence(timeout: 6), "a tap on an arrow brought no bar")
        shot("pad-arrows-bar")
        choose("arrow-line", "Straight")
        choose("arrow-heads", "A head at both ends")
        choose("arrow-colour", "Pink")
        let said: String = arrow("Redox", "Oxidation states").value as? String ?? ""
        XCTAssertTrue(said.contains("Straight") && said.contains("both ends") && said.contains("Pink"), said)
        app.buttons["arrow-turn"].firstMatch.tap()
        XCTAssertTrue(arrow("Oxidation states", "Redox").waitForExistence(timeout: 6), "it didn't turn round")
        shot("pad-arrows-changed")
        app.buttons["arrow-label-btn"].firstMatch.tap()
        let box = app.textFields["arrow-label-input"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 6), "no place to type its words")
        shot("pad-arrows-naming")
        box.typeText("explains\n")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'board-arrow' AND label CONTAINS 'explains'")).firstMatch.waitForExistence(timeout: 6), "its words weren't kept")
        app.buttons["arrow-delete"].firstMatch.tap()
        XCTAssertTrue(arrow("Oxidation states", "Redox").waitForNonExistence(timeout: 6), "it stayed")
        XCTAssertTrue(card("Redox").exists)
    }

    func testDrawnFromADot() {
        open()
        let states = card("Oxidation states"), half = card("Half equations")
        top(states).tap()
        sleep(1)
        shot("pad-arrows-dots")
        // the dot on its right, 28 points out, to the card under it
        let dot = states.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: 28, dy: 0))
        dot.press(forDuration: 0.05, thenDragTo: top(half), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(arrow("Oxidation states", "Half equations").waitForExistence(timeout: 6), "the dot drew no arrow")
        shot("pad-arrows-joined")
        // out to empty board: a new block there, open to type in
        top(states).tap()
        sleep(1)
        dot.press(forDuration: 0.05, thenDragTo: dot.withOffset(CGVector(dx: 120, dy: 30)), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8), "the new block isn't open")
        app.typeText("A new idea")
        shot("pad-arrows-new-block")
        XCTAssertTrue(arrow("Oxidation states", "“A new idea").waitForExistence(timeout: 6), "no arrow to the new block")
    }

    func testInsertAndAFoldInTheDark() {
        open(["-NexusTestSections", "-NexusTestDark"])
        XCTAssertFalse(card("Winkler").exists, "the section is folded")
        XCTAssertTrue(arrow("Half equations", "Winkler").exists, "an arrow to something folded away goes to the section's title")
        shot("pad-arrows-dark")
        button("Insert").tap()
        button("Arrow").tap()
        XCTAssertTrue(app.descendants(matching: .any)["arrow-drawer"].firstMatch.waitForExistence(timeout: 6))
        top(card("Why does")).press(forDuration: 0.05, thenDragTo: top(card("Half equations")), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(arrow("Why does Cu not react with HCl?", "Half equations").waitForExistence(timeout: 6), "Insert › Arrow drew none")
        shot("pad-arrows-new-dark")
    }
}

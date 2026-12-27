// covers: Sources/Boards/BoardController+Sections.swift, Sources/Boards/BoardController+SectionTools.swift, Sources/Boards/BoardSectionViews.swift, Sources/Boards/BesideBar.swift, Sources/Boards/BoxHandles.swift, Sources/Boards/BoardController+GroupMove.swift, Sources/Common/TestHooks+Sections.swift, Packages/NexusCore/Sources/NexusCore/BoardSections.swift
import XCTest

/// Sections on the iPad's board: `-NexusTestCards -NexusTestSections` (Sources/Common/TestHooks+Sections.swift). Shots "pad-sections-…".
final class BoardSectionsPadTests: XCTestCase {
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
    func section(_ title: String) -> XCUIElement { named("board-section", title) }

    /// A finger on a section's title: the board itself takes the touch, not the spoken element.
    func on(_ s: XCUIElement, _ x: CGFloat = 60) -> XCUICoordinate { s.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: 12)) }

    func open(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestCards", "-NexusTestSections"] + more
        app.launch()
        XCTAssertTrue(card("Redox").waitForExistence(timeout: 40), "the board opened without its cards")
        wait(for: [expectation(for: NSPredicate(format: "label CONTAINS 'Electrons move'"), evaluatedWith: card("Redox"))], timeout: 15)
        XCTAssertTrue(section("Redox basics").waitForExistence(timeout: 8), "the board has no section")
        app.putSidebarAway()
    }

    func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex.first { $0.exists && $0.isHittable }
            ?? app.buttons[label].firstMatch
    }

    func testMovedWithWhatItHolds() {
        open()
        shot("pad-sections-board")
        let was: CGRect = card("Redox").frame, other: CGRect = card("Oxidation states").frame, title: CGRect = section("Redox basics").frame
        let from = on(section("Redox basics"))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 60, dy: 90)), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
        let now: CGRect = card("Redox").frame
        XCTAssertGreaterThan(now.minY, was.minY + 40, "the card in it stayed behind")
        XCTAssertEqual(now.minX - was.minX, section("Redox basics").frame.minX - title.minX, accuracy: 2, "the card and its section went different ways")
        XCTAssertEqual(card("Oxidation states").frame.minY, other.minY, accuracy: 2, "a card outside went along")
        shot("pad-sections-moved")
        button("Undo").tap()
        sleep(1)
        XCTAssertEqual(card("Redox").frame.minY, was.minY, accuracy: 2, "one Undo didn't put it back")
        // a press on its empty inside is a press on the board
        let bare = section("Redox basics").coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 330 * was.width / 320, dy: 80))
        bare.press(forDuration: 0.02, thenDragTo: bare.withOffset(CGVector(dx: 0, dy: -80)), withVelocity: .default, thenHoldForDuration: 0.2)
        sleep(1)
        XCTAssertEqual(card("Redox").frame.minY - section("Redox basics").frame.minY, was.minY - title.minY, accuracy: 2, "the inside took the finger")
    }

    func testFoldedAndItsBar() {
        open()
        let later = section("Later")
        XCTAssertTrue((later.value as? String ?? "").contains("1 thing + ink"), "a folded one says what it holds: \(later.value ?? "")")
        XCTAssertFalse(card("Winkler").exists, "a folded section shows its card")
        on(later, 12).tap()
        XCTAssertTrue(card("Winkler").waitForExistence(timeout: 6), "its arrow didn't open it")
        shot("pad-sections-open")
        on(section("Redox basics")).tap()
        let bar = app.buttons["section-rename"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 6), "a tap on the title brought no bar")
        shot("pad-sections-bar")
        // sized by its bottom right corner
        let z: CGFloat = card("Redox").frame.width / 320
        let corner = section("Redox basics").coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 1)).withOffset(CGVector(dx: 390 * z, dy: 358 * z))
        corner.press(forDuration: 0.05, thenDragTo: corner.withOffset(CGVector(dx: 0, dy: -20)), withVelocity: .slow, thenHoldForDuration: 0.2)
        shot("pad-sections-sized")
        app.buttons["section-tidy"].firstMatch.tap()
        sleep(1)
        shot("pad-sections-tidy")
        app.buttons["section-fold"].firstMatch.tap()
        XCTAssertTrue(card("Redox").waitForNonExistence(timeout: 6), "folded, it still shows its card")
        shot("pad-sections-folded")
        app.buttons["section-fold"].firstMatch.tap()
        XCTAssertTrue(card("Redox").waitForExistence(timeout: 6), "it didn't open again")
        app.buttons["section-delete"].firstMatch.tap()
        let keep = app.buttons["Delete, keep its things"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 6), "Delete asks nothing")
        keep.tap()
        XCTAssertTrue(section("Redox basics").waitForNonExistence(timeout: 6), "the section stayed")
        XCTAssertTrue(card("Redox").exists, "its card went with it")
    }

    func testMadeAndNamedInTheDark() {
        open(["-NexusTestDark"])
        shot("pad-sections-dark")
        button("Insert").tap()
        button("Section").tap()
        let win = app.windows.firstMatch
        let from = win.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.72))
        from.press(forDuration: 0.05, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.92)), withVelocity: .slow, thenHoldForDuration: 0.1)
        let name = app.textFields["section-name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 6), "the new section isn't ready to be named")
        name.typeText("Paper 2")
        shot("pad-sections-naming")
        name.typeText("\n")
        XCTAssertTrue(section("Paper 2").waitForExistence(timeout: 6), "its name isn't on it")
        shot("pad-sections-new-dark")
    }
}

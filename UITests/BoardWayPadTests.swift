// covers: Sources/Boards/BoardContentsPanel.swift, Sources/Boards/BoardMinimap.swift, Sources/Boards/BoardWay.swift, Sources/Boards/BoardController+Focus.swift, Sources/Boards/BoardFarTitlesView.swift, Sources/Boards/BoardLineUp.swift, NC/BoardContents.swift, NC/BoardFarTitles.swift
import XCTest

/// Finding your way on a board on the iPad (Contents, Focus, the switches in Options), on BoardSectionsPadTests' board. The pictures are "pad-way-…".
final class BoardWayPadTests: XCTestCase {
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
    func section(_ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'board-section' AND label BEGINSWITH %@", title)).firstMatch
    }
    func row(_ title: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "identifier == 'contents-row' AND label == %@", title)).firstMatch }

    func card(_ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'board-card' AND label BEGINSWITH %@", title)).firstMatch
    }
    func far(_ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'far-title' AND label BEGINSWITH %@", title)).firstMatch
    }

    /// The switches come as they do on a new device (`-NexusTestWay`); given as launch arguments they couldn't be changed.
    func open(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestCards", "-NexusTestSections", "-NexusTestWay"] + more
        app.launch()
        XCTAssertTrue(section("Redox basics").waitForExistence(timeout: 40), "the board opened without its section")
        wait(for: [expectation(for: NSPredicate(format: "label CONTAINS 'Electrons move'"), evaluatedWith: card("Redox"))], timeout: 15)
        app.putSidebarAway()
        app.buttons.matching(NSPredicate(format: "label == 'View'")).firstMatch.tap()
    }
    /// One of View › Options' switches.
    func flip(_ title: String, picture: String? = nil) {
        let options = app.buttons["view-options"].firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 6), "View has no Options")
        options.tap()
        let b = app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 6), "Options has no \(title)")
        if let picture { shot(picture) }
        b.tap()
        sleep(1)
    }
    func zoomOut() {
        // on a card: a pinch in starts at its element's corners, and the window's lie on the bars, which leaves the board one finger
        let was = card("Redox").frame
        card("Redox").pinch(withScale: 0.3, velocity: -2)
        sleep(1)
        let now = card("Redox").frame
        XCTAssertLessThan(now.width, was.width * 0.6, "it didn't zoom out")
        XCTAssertEqual(now.midX, was.midX, accuracy: 24, "the board slid sideways from under the fingers")
        XCTAssertEqual(now.midY, was.midY, accuracy: 24, "the board slid up or down from under the fingers")
    }
    func drag(_ c: XCUIElement, _ x: CGFloat, _ y: CGFloat, by d: CGVector) {
        let from = c.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
        from.press(forDuration: 0.3, thenDragTo: from.withOffset(d), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
    }

    func testContents() {
        open()
        let button = app.buttons["contents-btn"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 6), "View has no Contents")
        button.tap()
        XCTAssertTrue(row("Redox basics").waitForExistence(timeout: 6), "the section isn't listed")
        XCTAssertTrue(row("Redox").waitForExistence(timeout: 6), "the card in it isn't listed")
        shot("pad-way-contents")
        let was = section("Redox basics").frame
        row("Later").tap()
        sleep(1)
        XCTAssertNotEqual(section("Redox basics").frame, was, "the board stayed where it was")
        XCTAssertTrue(section("Later").exists)
        shot("pad-way-gone-to")
        app.buttons["contents-close"].firstMatch.tap()
        XCTAssertTrue(row("Later").waitForNonExistence(timeout: 5))
    }

    func testTheMinimapsSwitchAndGoingThere() {
        open()
        let map = app.descendants(matching: .any)["minimap"].firstMatch
        XCTAssertFalse(map.exists, "the minimap is off until it is asked for")
        flip("Minimap", picture: "pad-way-options")
        XCTAssertTrue(map.waitForExistence(timeout: 6), "no minimap")
        shot("pad-way-minimap")
        let was = section("Redox basics").frame
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.2)).press(forDuration: 0.1, thenDragTo: map.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.8)))
        sleep(1)
        XCTAssertNotEqual(section("Redox basics").frame, was, "a drag on it moved nothing")
        shot("pad-way-minimap-gone-to")
        flip("Minimap")
        XCTAssertTrue(map.waitForNonExistence(timeout: 6), "the switch didn't take it away")
    }

    func focusOnRedox() -> XCUIElement {
        card("Redox").coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 60, dy: 22)).tap()
        sleep(1)
        let focus = app.buttons["focus-btn"].firstMatch
        XCTAssertTrue(focus.waitForExistence(timeout: 6), "View has no Focus")
        focus.tap()
        sleep(1)
        return app.buttons["focus-btn"].firstMatch
    }

    func testFocus() {
        open()
        let focus = focusOnRedox()
        XCTAssertTrue(focus.isSelected, "Focus isn't on")
        shot("pad-way-focus")
        // another thing picked: it goes there
        card("Oxidation states").coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 60, dy: 22)).tap()
        sleep(1)
        XCTAssertTrue(app.buttons["focus-btn"].firstMatch.isSelected)
        shot("pad-way-focus-moved")
        app.buttons["focus-btn"].firstMatch.tap()
        sleep(1)
        XCTAssertFalse(app.buttons["focus-btn"].firstMatch.isSelected, "Focus didn't end")
        shot("pad-way-focus-over")
    }

    func testTitlesWhenZoomedOut() {
        open()
        XCTAssertFalse(far("Oxidation states").exists, "titles over things that can be read")
        zoomOut()
        XCTAssertTrue(far("Oxidation states").waitForExistence(timeout: 6), "no titles zoomed out")
        XCTAssertFalse(far("Redox basics").exists, "a section has its tab: no second title")
        shot("pad-way-titles")
        flip("Titles when zoomed out")
        shot("pad-way-titles-off")
        flip("Titles when zoomed out")
        XCTAssertTrue(far("Oxidation states").waitForExistence(timeout: 6))
    }

    /// The section's top comes level with the card beside it; with the grid on, a card goes by the paper's 24.
    func testLiningUpAndTheGrid() {
        open(["-NexusTestCardLines"])
        let zoom: CGFloat = card("Redox").frame.width / 320
        let was: CGRect = section("Redox basics").frame
        drag(section("Redox basics"), 60, 12, by: CGVector(dx: 0, dy: 38 * zoom))
        shot("pad-way-lines")
        XCTAssertNotEqual(section("Redox basics").frame.minY, was.minY, "the section didn't move")
        flip("Line things up")
        flip("Snap to grid")
        drag(card("Oxidation states"), 120, 22, by: CGVector(dx: 31 * zoom, dy: 40 * zoom))
        let one: CGRect = card("Oxidation states").frame
        drag(card("Oxidation states"), 120, 22, by: CGVector(dx: 31 * zoom, dy: 40 * zoom))
        let two: CGRect = card("Oxidation states").frame
        shot("pad-way-grid")
        for d in [(two.minX - one.minX) / zoom, (two.minY - one.minY) / zoom] {
            XCTAssertGreaterThan(d, 20, "it didn't move")
            XCTAssertEqual(d, (d / 24).rounded() * 24, accuracy: 1.5, "not by the grid")
        }
    }

    func testInTheDark() {
        open(["-NexusTestDark"])
        flip("Minimap")
        app.buttons["contents-btn"].firstMatch.tap()
        XCTAssertTrue(row("Redox basics").waitForExistence(timeout: 6))
        shot("pad-way-dark")
        app.buttons["contents-close"].firstMatch.tap()
        flip("Minimap")
        XCTAssertTrue(focusOnRedox().isSelected)
        shot("pad-way-focus-dark")
        app.buttons["focus-btn"].firstMatch.tap()
        zoomOut()
        XCTAssertTrue(far("Oxidation states").waitForExistence(timeout: 6))
        shot("pad-way-titles-dark")
    }
}

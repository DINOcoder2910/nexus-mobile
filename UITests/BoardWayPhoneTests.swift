// covers: Sources/Boards/BoardContentsPanel.swift, Sources/Boards/BoardMinimap.swift, Sources/Boards/BoardWay.swift, Sources/Boards/BoardController+Focus.swift, Sources/Boards/BoardFarTitlesView.swift, Sources/Boards/BoardLineUp.swift, NC/BoardContents.swift, NC/BoardFarTitles.swift
import XCTest

/// Finding your way on the iPhone: Contents as a sheet, Focus and Options in the ⋯ menu, on BoardSectionsPhoneTests' board.
final class BoardWayPhoneTests: XCTestCase {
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
    func row(_ title: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "identifier == 'contents-row' AND label == %@", title)).firstMatch }

    func open(_ more: [String]) {
        app.launchArguments = ["-NexusTestCards", "-NexusTestSections", "-NexusTestWay"] + more
        app.launch()
        XCTAssertTrue(app.buttons["board-more"].firstMatch.waitForExistence(timeout: 40), "the board didn't open")
        sleep(2)
    }
    /// A row of the board's ⋯ menu.
    func menu(_ title: String) {
        app.buttons["board-more"].firstMatch.tap()
        let item = app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
        for _ in 0..<4 where !item.exists || !item.isHittable { app.swipeUp() }
        XCTAssertTrue(item.waitForExistence(timeout: 6), "the menu has no \(title)")
        item.tap()
    }
    func contents(_ more: [String]) {
        open(more)
        menu("Contents")
        XCTAssertTrue(row("Redox basics").waitForExistence(timeout: 8), "the section isn't listed")
    }
    func far(_ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'far-title' AND label BEGINSWITH %@", title)).firstMatch
    }

    /// Focus on the first card, then the titles of the board zoomed out, and their switch.
    func focusAndTitles(_ name: String) {
        let hand = app.buttons["phone-tool-hand"].firstMatch
        XCTAssertTrue(hand.waitForExistence(timeout: 8), "no hand among the tools")
        if !hand.isSelected { hand.tap() }
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'board-card' AND label BEGINSWITH 'Redox'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        card.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 60, dy: 22)).tap()
        sleep(1)
        menu("Focus")
        sleep(1)
        shot("phone-way-focus" + name)
        menu("Focus")
        // on a card: a pinch in starts at its element's corners, and the window's lie on the bars, which leaves the board one finger
        let was = card.frame
        card.pinch(withScale: 0.3, velocity: -2)
        sleep(1)
        XCTAssertLessThan(card.frame.width, was.width * 0.6, "it didn't zoom out")
        XCTAssertEqual(card.frame.midY, was.midY, accuracy: 24, "the board slid up or down from under the fingers")
        XCTAssertTrue(far("Oxidation states").waitForExistence(timeout: 6), "no titles zoomed out")
        shot("phone-way-titles" + name)
    }

    func testContentsGoesThere() {
        contents([])
        shot("phone-way-contents")
        row("Redox basics").tap()
        XCTAssertTrue(row("Redox basics").waitForNonExistence(timeout: 6), "the list stayed over the board")
        shot("phone-way-gone-to")
    }

    func testContentsInTheDark() {
        contents(["-NexusTestDark"])
        shot("phone-way-dark")
    }

    func testFocusTitlesAndOptions() {
        open([])
        focusAndTitles("")
        menu("Options")
        let titles = app.buttons.matching(NSPredicate(format: "label == 'Titles when zoomed out'")).firstMatch
        XCTAssertTrue(titles.waitForExistence(timeout: 6), "Options has no titles")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == 'Snap to grid'")).firstMatch.exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label == 'Minimap'")).firstMatch.exists, "a minimap on an iPhone")
        shot("phone-way-options")
        titles.tap()
        sleep(1)
        shot("phone-way-titles-off")
    }

    func testFocusAndTitlesInTheDark() {
        open(["-NexusTestDark"])
        focusAndTitles("-dark")
    }
}

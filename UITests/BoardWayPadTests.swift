// covers: Sources/Boards/BoardContentsPanel.swift, Sources/Boards/BoardMinimap.swift, NC/BoardContents.swift
import XCTest

/// Finding your way on a board on the iPad (Contents, the minimap), on BoardSectionsPadTests' board. The pictures are "pad-way-…".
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

    /// `map`: the minimap's switch, kept on the device, is given for the run (the button can't change it then).
    func open(_ more: [String] = [], map: Bool = false) {
        app.launchArguments = ["-NexusTestCards", "-NexusTestSections", "-board.minimap", map ? "YES" : "NO"] + more
        app.launch()
        XCTAssertTrue(section("Redox basics").waitForExistence(timeout: 40), "the board opened without its section")
        app.buttons.matching(NSPredicate(format: "label == 'View'")).firstMatch.tap()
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

    func testTheMinimapGoesThere() {
        open(map: true)
        let map = app.descendants(matching: .any)["minimap"].firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 6), "no minimap")
        XCTAssertTrue(app.buttons["minimap-btn"].firstMatch.exists, "View has no Minimap")
        shot("pad-way-minimap")
        let was = section("Redox basics").frame
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.2)).press(forDuration: 0.1, thenDragTo: map.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.8)))
        sleep(1)
        XCTAssertNotEqual(section("Redox basics").frame, was, "a drag on it moved nothing")
        shot("pad-way-minimap-gone-to")
    }

    func testBothInTheDark() {
        open(["-NexusTestDark"], map: true)
        app.buttons["contents-btn"].firstMatch.tap()
        XCTAssertTrue(row("Redox basics").waitForExistence(timeout: 6))
        shot("pad-way-dark")
    }
}

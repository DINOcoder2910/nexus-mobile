// covers: Sources/Boards/BoardContentsPanel.swift, Sources/Boards/BoardMinimap.swift, NC/BoardContents.swift
import XCTest

/// Contents on the iPhone: a sheet, on BoardSectionsPhoneTests' board.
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

    func contents(_ more: [String]) {
        app.launchArguments = ["-NexusTestCards", "-NexusTestSections"] + more
        app.launch()
        let menu = app.buttons["board-more"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 40), "the board didn't open")
        sleep(2)
        menu.tap()
        let item = app.buttons.matching(NSPredicate(format: "label == 'Contents'")).firstMatch
        for _ in 0..<4 where !item.exists || !item.isHittable { app.swipeUp() }
        XCTAssertTrue(item.waitForExistence(timeout: 6), "the menu has no Contents")
        item.tap()
        XCTAssertTrue(row("Redox basics").waitForExistence(timeout: 8), "the section isn't listed")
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
}

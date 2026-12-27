// covers: Sources/Boards/MindMapView.swift, Sources/Boards/MindMapTools.swift, Sources/Boards/BoardController+MindMap.swift, Sources/Boards/BoardController+MindMapTyping.swift, Sources/Boards/BoardController+MindMapDrag.swift, NC/MindMap.swift, NC/MindMapLayout.swift, NC/MindMapWords.swift
import XCTest

/// Mind maps on a board on the iPhone (MindMapPadTests' board). A finger draws on an iPhone's board, so the hand is picked first.
final class MindMapPhoneTests: XCTestCase {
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
    func node(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'map-node' AND label == %@", words)).firstMatch
    }

    func open(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestMaps"] + more
        app.launch()
        XCTAssertTrue(node("Cell").waitForExistence(timeout: 40), "the board opened without its map")
        let hand = app.buttons["phone-tool-hand"].firstMatch
        XCTAssertTrue(hand.waitForExistence(timeout: 8), "no hand among the tools")
        if !hand.isSelected { hand.tap() }
    }

    /// A new simulator's first keyboard puts its "Speed up your typing" page over what is under it.
    func pastKeyboardTip() {
        let tip = app.buttons["Continue"].firstMatch
        if tip.waitForExistence(timeout: 2) { tip.tap() }
    }

    func testAddABranch() {
        open()
        shot("phone-map-board")
        node("Cell").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let add = app.buttons["map-add-child"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 6), "no + by the picked node")
        shot("phone-map-picked")
        add.tap()
        let box = app.textViews["map-words"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 6), "+ opened nothing to type in")
        box.typeText("Shape")
        pastKeyboardTip()
        shot("phone-map-typing")
        app.buttons["map-type-done"].firstMatch.tap()
        XCTAssertTrue(node("Shape").waitForExistence(timeout: 5), "the new branch isn't there")
    }

    func testANewOneInTheDark() {
        open(["-NexusTestDark"])
        shot("phone-map-dark")
        app.buttons["phone-tool-plus"].firstMatch.tap()
        let row = app.buttons.matching(NSPredicate(format: "label == 'Mind map'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6), "Insert has no Mind map")
        row.tap()
        let box = app.textViews["map-words"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 8), "its root isn't open for typing")
        box.typeText("Acids\nStrong")
        pastKeyboardTip()
        app.buttons["map-type-done"].firstMatch.tap()
        XCTAssertTrue(node("Strong").waitForExistence(timeout: 5))
        shot("phone-map-dark-new")
    }
}

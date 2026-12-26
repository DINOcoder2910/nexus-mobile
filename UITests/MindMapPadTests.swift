// covers: Sources/Boards/MindMapView.swift, Sources/Boards/MindMapTools.swift, Sources/Boards/BoardController+MindMap.swift, Sources/Boards/BoardController+MindMapTyping.swift, Sources/Boards/BoardController+MindMapDrag.swift, NC/MindMap.swift, NC/MindMapLayout.swift, NC/MindMapWords.swift
import XCTest

/// Mind maps on a board on the iPad, on the board of `-NexusTestMaps` (Sources/Common/TestHooks+Maps.swift). The pictures are "pad-map-…".
final class MindMapPadTests: XCTestCase {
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
    func node(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'map-node' AND label == %@", words)).firstMatch
    }
    /// The board takes the touch, not the spoken element.
    func middle(_ e: XCUIElement) -> XCUICoordinate { e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) }
    func tool(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }

    func open(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestMaps"] + more
        app.launch()
        XCTAssertTrue(node("Cell").waitForExistence(timeout: 40), "the board opened without its map")
        app.putSidebarAway()
    }
    func pick(_ words: String) {
        middle(node(words)).tap()
        XCTAssertTrue(tool("map-edit").waitForExistence(timeout: 6), "no bar by \(words)")
    }

    func testBranchesFoldAndUndo() {
        open()
        XCTAssertFalse(node("Proteins").exists, "folded")
        shot("pad-map-board")
        pick("Membrane")
        shot("pad-map-picked")
        tool("map-fold").tap()
        XCTAssertTrue(node("Proteins").waitForExistence(timeout: 5), "the fold didn't open")
        tool("map-add-child").tap()
        let box = app.textViews["map-words"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 6), "+ opened nothing to type in")
        box.typeText("Channels\n")
        XCTAssertTrue(node("Channels").waitForExistence(timeout: 5), "the new branch isn't there")
        box.typeText("Pumps")
        shot("pad-map-typing")
        app.buttons["map-type-done"].firstMatch.tap()
        XCTAssertTrue(node("Pumps").waitForExistence(timeout: 5), "Return didn't go on to the next one")
        app.buttons.matching(NSPredicate(format: "label == 'Undo'")).firstMatch.tap()
        XCTAssertTrue(node("Pumps").waitForNonExistence(timeout: 5), "Undo left the last branch")
        XCTAssertTrue(node("Channels").exists, "Undo took more than one step")
        pick("Channels")
        tool("map-delete").tap()
        XCTAssertTrue(node("Channels").waitForNonExistence(timeout: 5), "Delete left it")
        XCTAssertTrue(node("Proteins").exists, "Delete took more than the branch")
    }

    func testDraggedAndTurned() {
        open()
        pick("RNA")
        XCTAssertEqual(node("RNA").value as? String, "Level 2")
        // over the left half of Energy: before or after it, a main branch
        let to = node("Energy").coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.8))
        middle(node("RNA")).press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.6)
        wait(for: [expectation(for: NSPredicate(format: "value == 'Level 1'"), evaluatedWith: node("RNA"))], timeout: 6)
        shot("pad-map-dragged")
        let was = node("Nucleus").frame
        pick("Cell")
        tool("map-way").tap()
        sleep(1)
        XCTAssertGreaterThan(node("Nucleus").frame.minY, node("Cell").frame.maxY, "not laid down")
        XCTAssertNotEqual(node("Nucleus").frame, was)
        shot("pad-map-down")
        // the root takes the map along
        let root = node("Cell").frame
        let from = middle(node("Cell"))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 60, dy: 70)))
        sleep(1)
        XCTAssertEqual(node("Cell").frame.minY, root.minY + 70, accuracy: 14)
    }

    func testANewOneInTheDark() {
        open(["-NexusTestDark"])
        shot("pad-map-dark")
        app.buttons.matching(NSPredicate(format: "label == 'Insert'")).firstMatch.tap()
        let row = app.buttons.matching(NSPredicate(format: "label == 'Mind map'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6), "Insert has no Mind map")
        row.tap()
        let box = app.textViews["map-words"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 6), "its root isn't open for typing")
        box.typeText("Acids\nStrong\nWeak")
        app.buttons["map-type-done"].firstMatch.tap()
        XCTAssertTrue(node("Weak").waitForExistence(timeout: 5))
        XCTAssertEqual(node("Weak").value as? String, "Level 1")
        shot("pad-map-dark-new")
        middle(node("Weak")).doubleTap()
        XCTAssertTrue(box.waitForExistence(timeout: 6), "two taps didn't open the words")
        box.typeText(" acids")
        app.buttons["map-type-done"].firstMatch.tap()
        XCTAssertTrue(node("Weak acids").waitForExistence(timeout: 5))
    }
}

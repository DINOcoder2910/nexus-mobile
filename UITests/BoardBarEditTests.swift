// covers: @boardbar, Sources/Boards/BarButton.swift, NC/BarLayout.swift
import XCTest

/// Edit toolbar (Dec 24 2026): a board's buttons on the bar or in its ⋯ menu, in his order, the drawing row's tools, colours and
/// sizes; Reset. On the board with a PDF of `-NexusTestPdfBoard` (Sources/Common/TestHooks.swift). The screenshots ("bar-…") are
/// printed in the ui-check log.
final class BoardBarEditTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("the iPad's board bar") }
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }

    func press(_ id: String, _ why: String) {
        let b = button(id)
        XCTAssertTrue(b.waitForExistence(timeout: 10), why)
        b.tap()
        sleep(1)
    }

    /// The sidebar floats over the board in landscape: put away with the bar's Sidebar button (as in NewLookTests).
    func hideSidebar() {
        let width = app.windows.firstMatch.frame.width
        for _ in 0..<4 {
            let close = app.buttons.matching(NSPredicate(format: "label == 'Close the board'")).allElementsBoundByIndex.first { $0.exists && $0.frame.width > 0 }
            guard let close, close.frame.minX > width * 0.1 else { return }
            let sides = app.buttons.matching(identifier: "Sidebar").allElementsBoundByIndex.filter { $0.exists }
            guard let side = sides.max(by: { $0.frame.minX < $1.frame.minX }) else { return }
            side.tap()
            sleep(2)
        }
    }

    func openEditor() {
        press("board-more", "the board has no ⋯")
        press("board-edit-toolbar", "the board's menu has no Edit toolbar")
        XCTAssertTrue(button("bar-edit-done").waitForExistence(timeout: 10), "Edit toolbar didn't open")
    }

    /// A row of the editor's list, scrolled to when it is further down.
    func row(_ id: String) -> XCUIElement {
        let b = button("bar-edit-" + id)
        for _ in 0..<6 where !(b.exists && b.isHittable) { app.collectionViews["bar-edit-list"].firstMatch.swipeUp(); sleep(1) }
        return b
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        app.launchArguments = ["-NexusTestPdfBoard", "-board.dark", dark ? "always" : "never"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        XCTAssertTrue(app.buttons["Insert"].firstMatch.waitForExistence(timeout: 30), "the PDF board didn't open")
        sleep(3)
        hideSidebar()
        // the standard one, whatever an earlier run left
        openEditor()
        press("bar-edit-reset", "Edit toolbar has no Reset")
        press("bar-edit-done", "Edit toolbar has no Done")
        for id in ["board-reading", "board.links.menu"] { XCTAssertFalse(button(id).exists, "\(id) is on the standard bar") }
        shot("bar-standard-\(mode)")
        press("board-more", "the board has no ⋯")
        for name in ["Study tools", "Syllabus", "Read aloud", "Link things", "Show links"] {
            XCTAssertTrue(button(name).waitForExistence(timeout: 5), "the menu has no \(name)")
        }
        shot("bar-menu-\(mode)")
        XCTAssertEqual(app.keyboards.count, 0, "the keyboard came up over the board's menu")
        press("board-edit-toolbar", "the board's menu has no Edit toolbar")
        XCTAssertTrue(button("bar-edit-done").waitForExistence(timeout: 10), "Edit toolbar didn't open")
        shot("bar-edit-top-\(mode)")

        // Syllabus onto the bar, Undo off it
        let undo = row("undo")
        XCTAssertTrue(undo.isHittable, "no Undo among the bar's buttons")
        undo.tap()
        sleep(1)
        let syllabus = row("syllabus")
        XCTAssertTrue(syllabus.isHittable, "no Syllabus among the menu's")
        syllabus.tap()
        sleep(1)
        shot("bar-edit-changed-\(mode)")
        press("bar-edit-done", "no Done")
        XCTAssertTrue(button("board-reading").waitForExistence(timeout: 5), "Syllabus didn't go onto the bar")
        XCTAssertFalse(button("Undo").exists, "Undo is still on the bar")
        press("board-more", "the board has no ⋯")
        XCTAssertTrue(button("Undo").waitForExistence(timeout: 5), "Undo isn't in the menu")
        press("board-edit-toolbar", "no Edit toolbar")

        // the drawing row: no Pencil
        app.segmentedControls.firstMatch.buttons["Drawing row"].tap()
        sleep(1)
        shot("bar-edit-draw-\(mode)")
        press("bar-edit-pencil", "no Pencil among the row's tools")
        press("bar-edit-done", "no Done")
        XCTAssertFalse(button("board-tool-pencil").exists, "the Pencil is still in the row")
        XCTAssertTrue(button("board-tool-pen").exists, "the pen went too")
        shot("bar-own-\(mode)")

        openEditor()
        press("bar-edit-reset", "no Reset")
        press("bar-edit-done", "no Done")
        XCTAssertTrue(button("Undo").waitForExistence(timeout: 5), "Reset didn't bring Undo back")
        XCTAssertTrue(button("board-tool-pencil").exists, "Reset didn't bring the Pencil back")
    }

    func testEditToolbarLight() { run(dark: false) }
    func testEditToolbarDark() { run(dark: true) }

    /// Touch and hold a button on the bar: it moves to the menu.
    func testHoldAButton() {
        app.launchArguments = ["-NexusTestPdfBoard"]
        app.launch()
        XCTAssertTrue(app.buttons["Insert"].firstMatch.waitForExistence(timeout: 30), "the PDF board didn't open")
        sleep(3)
        hideSidebar()
        openEditor()
        press("bar-edit-reset", "Edit toolbar has no Reset")
        press("bar-edit-done", "Edit toolbar has no Done")
        button("Redo").press(forDuration: 1.2)
        press("Move to the menu", "holding Redo offers nothing")
        XCTAssertFalse(button("Redo").exists, "Redo is still on the bar")
        openEditor()
        press("bar-edit-reset", "Edit toolbar has no Reset")
        press("bar-edit-done", "Edit toolbar has no Done")
        XCTAssertTrue(button("Redo").waitForExistence(timeout: 5), "Reset didn't bring Redo back")
    }
}

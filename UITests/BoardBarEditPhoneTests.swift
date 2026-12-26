// covers: Sources/Boards/PhoneToolPill.swift, Sources/Boards/BoardBar+Layout.swift, Sources/Boards/BoardBarEditor.swift, NC/BarLayout.swift
import XCTest

/// Edit toolbar on the iPhone (Dec 24 2026): the tools at the foot of a board, which ones and in what order. On the board with a PDF
/// of `-NexusTestPdfBoard` (Sources/Common/TestHooks.swift). The screenshots ("phone-bar-…") are printed in the ui-check log.
final class BoardBarEditPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("the iPhone's tool pill") }
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func press(_ id: String, _ why: String) {
        let b = app.buttons[id].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 10), why)
        b.tap()
        sleep(1)
    }

    func edit(_ row: String, _ why: String) {
        press("board-more", "the board has no ⋯")
        shot("phone-bar-menu")
        XCTAssertEqual(app.keyboards.count, 0, "the keyboard came up over the board's menu")
        press("board-edit-toolbar", "the board's menu has no Edit toolbar")
        press(row, why)
    }

    func testTheToolsAtTheFoot() {
        app.launchArguments = ["-NexusTestPdfBoard"]
        app.launch()
        let hand = app.buttons["phone-tool-hand"].firstMatch, pencil = app.buttons["phone-tool-pencil"].firstMatch
        XCTAssertTrue(app.buttons["phone-tool-pen"].firstMatch.waitForExistence(timeout: 30), "the PDF board didn't open")
        sleep(2)
        edit("bar-edit-reset", "Edit toolbar has no Reset")
        shot("phone-bar-edit")
        press("bar-edit-hand", "no Hand among the tools")
        press("bar-edit-pencil", "no Pencil to add")
        press("bar-edit-done", "Edit toolbar has no Done")
        XCTAssertTrue(pencil.waitForExistence(timeout: 5), "the Pencil didn't come to the foot")
        XCTAssertFalse(hand.exists, "the Hand is still at the foot")
        shot("phone-bar-own")
        edit("bar-edit-reset", "Edit toolbar has no Reset")
        press("bar-edit-done", "Edit toolbar has no Done")
        XCTAssertTrue(hand.waitForExistence(timeout: 5), "Reset didn't bring the Hand back")
    }
}

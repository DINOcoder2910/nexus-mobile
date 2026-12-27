// covers: Sources/Boards/HandInSheet.swift, Sources/Boards/HandInModel.swift, Sources/Boards/HandInPages.swift, Sources/Boards/BoardController+HandIn.swift, Sources/Common/TestHooks+HandIn.swift, Packages/NexusCore/Sources/NexusCore/HandIn.swift
import XCTest

/// Hand in on the iPhone: the questions above the pages (`-NexusTestHandIn`, Sources/Common/TestHooks+HandIn.swift). It needs a shared core with
/// `handInPlan`: without it the menu has no Hand in…, and this fails. Shots "phone-handin-…".
final class HandInPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("the iPhone's sheet") }
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    func button(_ id: String) -> XCUIElement { app.buttons.matching(identifier: id).firstMatch }
    func says(_ e: XCUIElement, _ words: String, _ why: String) {
        let p = NSPredicate(format: "label CONTAINS %@", words)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: p, evaluatedWith: e)], timeout: 8), .completed, "\(why): \(e.label)")
    }
    /// Brought into view and tapped.
    func tap(_ id: String) {
        let b = button(id)
        for _ in 0..<6 where !b.exists || !b.isHittable { el("handin-pages").swipeUp() }
        XCTAssertTrue(b.waitForExistence(timeout: 8), "no \(id)")
        b.tap()
    }
    func up() { for _ in 0..<3 { el("handin-pages").swipeDown(velocity: .fast) } }

    func openSheet(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestHandIn"] + more
        app.launch()
        let menu = button("board-more")
        XCTAssertTrue(menu.waitForExistence(timeout: 40), "the board didn't open")
        sleep(2)
        menu.tap()
        let row = app.buttons.matching(NSPredicate(format: "label == 'Hand in…'")).firstMatch
        _ = row.waitForExistence(timeout: 6)
        for _ in 0..<4 where !row.exists || !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.exists, "the menu has no Hand in… (does the built core have handInPlan?)")
        row.tap()
        XCTAssertTrue(button("handin-q-1").waitForExistence(timeout: 30), "no questions")
    }

    func testMatchedAndSaved() {
        openSheet()
        says(button("handin-q-2"), "Pages 2, 3", "the second question's pages")
        shot("phone-handin-questions")
        button("handin-q-2").tap()
        tap("handin-page-3")
        says(el("handin-check"), "No question: page 3", "a page with no question")
        shot("phone-handin-pages")
        tap("handin-leave-3")
        says(el("handin-check"), "Every question has its pages", "the page left out")
        button("handin-save").tap()
        XCTAssertTrue(button("handin-line-2").waitForExistence(timeout: 20), "no list")
        says(button("handin-line-2"), "Problem 2, page 2", "the list")
        button("handin-line-1").tap()
        shot("phone-handin-list")
        button("handin-share").tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 15), "no share sheet")
        shot("phone-handin-share")
    }

    func testLargeWords() {
        openSheet(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        shot("phone-handin-large")
        XCTAssertTrue(button("handin-save").isHittable, "Save is off the screen")
    }
}

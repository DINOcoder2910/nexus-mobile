// covers: Sources/Boards/HandInSheet.swift, Sources/Boards/HandInModel.swift, Sources/Boards/HandInPages.swift, Sources/Boards/BoardController+HandIn.swift, Sources/Common/TestHooks+HandIn.swift, Packages/NexusCore/Sources/NexusCore/HandIn.swift
import XCTest

/// Hand in on the iPad: the questions beside the pages (`-NexusTestHandIn`, Sources/Common/TestHooks+HandIn.swift). It needs a shared core with
/// `handInPlan`: without it the menu has no Hand in…, and this fails. Shots "pad-handin-…".
final class HandInPadTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("the iPad's sheet") }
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
        // (the menu hangs from the bar's right end: a swipe in the middle of the screen closes it)
        for _ in 0..<6 where !row.exists || !row.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.87, dy: 0.6)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.87, dy: 0.25)))
        }
        XCTAssertTrue(row.exists, "the menu has no Hand in… (does the built core have handInPlan?)")
        row.tap()
        XCTAssertTrue(button("handin-q-1").waitForExistence(timeout: 30), "no questions")
    }

    func testMatchedSavedAndKept() {
        openSheet()
        XCTAssertTrue(el("handin-found").exists, "the questions aren't said to be found")
        says(button("handin-q-1"), "Problem 1", "the first question")
        says(button("handin-q-2"), "Pages 2, 3", "the second question's pages")
        says(el("handin-check"), "Every question has its pages", "the check")
        shot("pad-handin-found")
        button("handin-q-2").tap()
        tap("handin-page-3")
        says(el("handin-check"), "No question: page 3", "a page with no question")
        button("handin-add").tap()
        says(el("handin-check"), "No page yet: Question 3", "a question with no page")
        tap("handin-page-3")
        says(button("handin-q-3"), "Page 3", "its page")
        button("handin-more-3").tap()
        app.buttons["Rename…"].firstMatch.tap()
        let name = app.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 6), "no box for the name")
        name.typeText(" part b")
        app.alerts.buttons["Save"].firstMatch.tap()
        says(button("handin-q-3"), "Question 3 part b", "the new name")
        button("handin-leave-1").tap()
        says(button("handin-q-2"), "Page 1", "a page left out isn't counted")
        shot("pad-handin-matched")
        button("handin-leave-1").tap()
        button("handin-q-1").tap()
        tap("handin-page-1")
        button("handin-save").tap()
        XCTAssertTrue(button("handin-line-1").waitForExistence(timeout: 20), "no list")
        says(button("handin-line-3"), "Question 3 part b, page 3", "the list")
        button("handin-line-1").tap()
        XCTAssertTrue(button("handin-line-1").isSelected, "not ticked")
        button("handin-beside").tap()
        says(button("handin-beside"), "Saved beside the board", "the copy")
        button("handin-copy").tap()
        says(button("handin-copy"), "Copied", "the list copied")
        shot("pad-handin-list")
        button("handin-close").tap()
        XCTAssertTrue(button("handin-close").waitForNonExistence(timeout: 6))
        // opened again after the app was put away: as it was left
        app.terminate()
        openSheet(["-NexusTestHandInKept"])
        says(button("handin-q-3"), "Question 3 part b", "kept with the board")
        says(button("handin-q-3"), "Page 3", "its page kept")
        app.segmentedControls["handin-paper"].buttons["A4"].tap()
        XCTAssertTrue(button("handin-q-3").waitForExistence(timeout: 20), "no pages on A4")
        says(button("handin-q-3"), "Question 3 part b", "the matching on the other paper")
    }

    /// Written on just before and just after: the matching is kept while the board is open, and the board's own save keeps it. The two
    /// lines are looked at in the shots (the merge itself: NexusCore HandInTests).
    func testInkBeforeAndAfter() {
        let fingers = ["-board.fingersDraw", "YES"]
        openSheet(fingers)
        button("handin-add").tap()
        sleep(1)
        button("handin-close").tap()
        XCTAssertTrue(button("handin-close").waitForNonExistence(timeout: 6))
        line(0.45)
        // at once, before the board has saved the line by itself
        button("board-more").tap()
        let row = app.buttons.matching(NSPredicate(format: "label == 'Hand in…'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        row.tap()
        XCTAssertTrue(button("handin-q-3").waitForExistence(timeout: 30))
        button("handin-add").tap()
        button("handin-close").tap()
        XCTAssertTrue(button("handin-close").waitForNonExistence(timeout: 6))
        line(0.6)
        sleep(3)
        shot("pad-handin-ink")
        app.terminate()
        openSheet(["-NexusTestHandInKept"] + fingers)
        says(button("handin-q-4"), "Question 4", "the board's next save dropped the matching")
        button("handin-close").tap()
        sleep(1)
        shot("pad-handin-ink-again")
    }
    private func line(_ y: CGFloat) {
        let page = app.windows.firstMatch
        page.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: y)).press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: y + 0.04)))
    }
}

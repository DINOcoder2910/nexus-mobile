// covers: Sources/Boards/BoardController+Lasso.swift, NC/Pens.swift
import XCTest

/// The lasso takes what the tutor writes and typed blocks with the ink (Dec 13, his Dec 2 ask that slipped on the iPad): the demo
/// tutor (-NexusTutorDemo) writes an answer, a Select drag round it (-NexusTestLassoBox: the drag's box is the loop) picks its blocks
/// and ink, the box drags them together, Undo puts them back, and Delete in the Select row takes them. Shots "lasso-blocks-…".
final class LassoBlocksTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex.first { $0.exists && $0.isHittable }
            ?? app.buttons[label].firstMatch
    }

    func tap(until done: @escaping () -> Bool, _ element: @escaping () -> XCUIElement) {
        for attempt in 0..<3 {
            let e = element()
            if e.isHittable { e.tap() } else { print("UISTEP tap \(attempt): \(e.label) not hittable") }
            for _ in 0..<8 { if done() { return }; usleep(250_000) }
        }
    }

    /// The sidebar floats over the board in landscape: put it away with the board bar's Sidebar button (as InkTidyTests).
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

    /// A new notebook with a blank board, open (as TutorPanelTests).
    func openBoard(_ notebook: String) {
        let make = app.buttons["New notebook…"]
        var tries = 0
        let foot = app.windows.firstMatch.frame.maxY - 110
        while (!make.isHittable || make.frame.maxY > foot) && tries < 6 { app.collectionViews.firstMatch.swipeUp(); tries += 1 }
        XCTAssertTrue(make.waitForExistence(timeout: 10), "no New notebook… row")
        make.tap()
        let alert = app.alerts.firstMatch
        if !alert.waitForExistence(timeout: 5) { make.tap() }
        XCTAssertTrue(alert.waitForExistence(timeout: 10), "New notebook… opened no name alert")
        alert.textFields.firstMatch.typeText(notebook)
        alert.buttons["Make"].tap()
        let row = app.staticTexts[notebook].firstMatch
        var ups = 0
        while !row.waitForExistence(timeout: ups == 0 ? 6 : 2) && ups < 5 { app.collectionViews.firstMatch.swipeDown(); ups += 1 }
        XCTAssertTrue(row.exists, "the new notebook isn't in the sidebar")
        row.tap()
        let new = app.buttons["New"].firstMatch
        XCTAssertTrue(new.waitForExistence(timeout: 10))
        new.tap()
        app.buttons["Blank board"].firstMatch.tap()
        let name = app.alerts.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.textFields.firstMatch.typeText("Forces")
        name.buttons["Make"].tap()
        XCTAssertTrue(app.buttons["Insert"].firstMatch.waitForExistence(timeout: 15), "the board didn't open")
    }

    /// A Select drag over the whole board in view (with -NexusTestLassoBox its box is the loop). It starts under the board's bar,
    /// found by the Select row's note: train 15 run 1 started it at 12% down, on the bar (with its tool row open), so no loop was drawn.
    /// The loop again after Undo is the same loop (`top` from the first): the note's words change with what is picked, so its
    /// height does too, and a loop starting higher could take in a block the first one left out (train 15 run 2).
    @discardableResult
    func lassoAll(top at: CGFloat? = nil) -> CGFloat {
        let win = app.windows.firstMatch.frame
        let hint = app.staticTexts["lasso-hint"].firstMatch
        let top = at ?? max(win.height * 0.2, (hint.exists ? hint.frame.maxY : 0) + 50)
        print("UISTEP lasso from y \(Int(top)) (note at \(hint.exists ? "\(hint.frame)" : "none"))")
        let origin = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        // drawn up from the lower right to 14 pt from the left edge (the box is the same either way): the answer's green box round
        // x = 4 is the tutor's ink, 30 pt in, and a stroke is picked only whole inside the box (train 15 run 4 left it behind).
        // It ends over the green start flag rather than starting on it; it starts above the tutor's pill.
        origin.withOffset(CGVector(dx: win.width * 0.7, dy: win.height * 0.85))
            .press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: 14, dy: top)),
                   withVelocity: XCUIGestureVelocity(400), thenHoldForDuration: 0)
        sleep(2)
        return top
    }

    /// Waits for the Undo note to start with `words`.
    func note(_ words: String) -> Bool {
        let toast = app.staticTexts["undo-toast-words"].firstMatch
        for _ in 0..<24 {
            if toast.exists, toast.label.hasPrefix(words) { return true }
            usleep(250_000)
        }
        print("UISTEP note: \(toast.exists ? toast.label : "none")")
        return false
    }

    func testLassoMovesTheTutorsWritingWithTheInk() {
        app.launchArguments = ["-NexusTutorDemo", "-NexusTestLassoBox", "-board.fingersDraw", "YES", "-board.dark", "never"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        openBoard("Lasso check")
        sleep(1)
        hideSidebar()

        // the demo tutor writes its answer on the board
        let ask = app.buttons["Tutor: hold to ask, tap to type"].firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 10), "no tutor button on the board's bar")
        ask.tap()
        let explain = app.buttons["Explain what's on my board"].firstMatch
        XCTAssertTrue(explain.waitForExistence(timeout: 10), "the tutor's welcome isn't there")
        explain.tap()
        let pause = app.buttons["Pause"].firstMatch
        _ = pause.waitForExistence(timeout: 20)
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: pause)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 90), .completed, "the tutor didn't finish answering")
        sleep(1)
        let minimise = app.buttons["Minimise the tutor"].firstMatch
        if minimise.exists { minimise.tap(); sleep(1) }
        hideSidebar()

        // Select, and a loop round the whole view: the tutor's blocks are picked with its ink
        tap(until: { self.button("Select").exists }) { self.button("Draw") }
        tap(until: { self.button("Select").isSelected }) { self.button("Select") }
        shot("lasso-blocks-answer")
        let loopTop = lassoAll()
        let picked = app.staticTexts.matching(NSPredicate(format: "label CONTAINS ' block' AND label CONTAINS 'picked'")).firstMatch
        XCTAssertTrue(picked.waitForExistence(timeout: 10), "the lasso should hold the tutor's blocks: \(app.staticTexts["lasso-hint"].firstMatch.label)")
        // the note and the box once the answer's maths has settled (run 3 read "2 blocks" a moment before the box held 3)
        sleep(2)
        print("UISTEP picked: \(picked.label)")
        let firstPick = app.staticTexts["lasso-hint"].firstMatch.label
        let mover = app.buttons["lasso-move"].firstMatch
        XCTAssertTrue(mover.waitForExistence(timeout: 5), "no box to drag round what is picked")
        XCTAssertTrue(app.buttons["lasso-delete"].firstMatch.exists, "no Delete in the Select row")
        let f0 = mover.frame
        shot("lasso-blocks-picked")

        // drag the box: blocks and ink move together, one note with Undo
        let from = mover.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.3, thenDragTo: from.withOffset(CGVector(dx: 160, dy: 90)), withVelocity: XCUIGestureVelocity(300), thenHoldForDuration: 0.2)
        XCTAssertTrue(note("Moved"), "no note after the move")
        let words = app.staticTexts["undo-toast-words"].firstMatch.label
        XCTAssertTrue(words.contains("block"), "the blocks should move with the ink: \(words)")
        XCTAssertTrue(words.contains("stroke"), "the tutor's ink should move with its blocks: \(words)")
        let f1 = app.buttons["lasso-move"].firstMatch.frame
        XCTAssertGreaterThan(f1.minX, f0.minX + 80, "the picked box didn't move right: \(f0) -> \(f1)")
        XCTAssertGreaterThan(f1.minY, f0.minY + 40, "the picked box didn't move down: \(f0) -> \(f1)")
        shot("lasso-blocks-moved")

        // Undo in the note puts it all back: the same loop finds it where it was
        app.buttons["undo-toast-undo"].firstMatch.tap()
        sleep(1)
        lassoAll(top: loopTop)
        XCTAssertTrue(app.buttons["lasso-move"].firstMatch.waitForExistence(timeout: 6), "nothing picked after Undo")
        let again = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'picked'")).firstMatch
        sleep(1)
        print("UISTEP picked after Undo: \(again.exists ? again.label : "none")")
        XCTAssertEqual(app.staticTexts["lasso-hint"].firstMatch.label, firstPick, "the same loop after Undo should pick the same things")
        let f2 = app.buttons["lasso-move"].firstMatch.frame
        XCTAssertEqual(f2.minX, f0.minX, accuracy: 4, "Undo should put the blocks and ink back: \(f0) -> \(f2), \(firstPick) -> \(again.label)")
        XCTAssertEqual(f2.minY, f0.minY, accuracy: 4, "Undo should put the blocks and ink back: \(f0) -> \(f2), \(firstPick) -> \(again.label)")
        shot("lasso-blocks-undone")

        // Delete in the row takes them, Undo brings them back
        app.buttons["lasso-delete"].firstMatch.tap()
        XCTAssertTrue(note("Deleted"), "no note after Delete")
        shot("lasso-blocks-deleted")
        app.buttons["undo-toast-undo"].firstMatch.tap()
        sleep(1)
        shot("lasso-blocks-back")
        app.terminate()
    }
}

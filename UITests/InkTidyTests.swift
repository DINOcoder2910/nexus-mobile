// covers: Sources/Boards/BoardController+Tidy.swift, Sources/Boards/BoardController+Points.swift, NC/InkTidy.swift, NC/ShapeHandles.swift, @board
import XCTest

/// Pencil tidying on the iPad board (Sources/Boards/BoardController+Tidy.swift), as on the laptop: a scratch-out with the pen takes
/// the ink under it away (Undo brings it back), the Eraser and Highlighter rows carry their switches, and lassoed ink turns by its knob
/// and grows by its corner grip, one step of Undo each. XCUITest drags only in straight lines: -NexusTestZigzag reads a pen stroke drawn
/// straight down as a zigzag across, and -NexusTestLassoBox makes a Select drag pick the strokes in its box. Shots "tidy-…".
final class InkTidyTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    /// The sidebar floats over the board in landscape: put it away with the board bar's Sidebar button (as PenExtrasTests).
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
        XCTFail("the sidebar stayed over the board")
    }

    func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex.first { $0.exists && $0.isHittable }
            ?? app.buttons[label].firstMatch
    }

    /// The board's canvas: the biggest scroll view.
    func board() -> XCUIElement {
        let all = app.scrollViews.allElementsBoundByIndex.filter { $0.exists && !$0.frame.isEmpty }
        return all.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) ?? app.windows.firstMatch
    }

    func tap(until done: @escaping () -> Bool, _ element: @escaping () -> XCUIElement) {
        for attempt in 0..<3 {
            let e = element()
            if e.isHittable { e.tap() } else { print("UISTEP tap \(attempt): \(e.label) not hittable") }
            for _ in 0..<8 { if done() { return }; usleep(250_000) }
            print("UISTEP tap \(attempt) on \(e.label) didn't take")
        }
    }

    func drag(_ a: CGVector, _ b: CGVector) {
        board().coordinate(withNormalizedOffset: a).press(forDuration: 0.1, thenDragTo: board().coordinate(withNormalizedOffset: b),
                                                          withVelocity: XCUIGestureVelocity(250), thenHoldForDuration: 0)
        usleep(500_000)
    }

    /// The one-line pick note in the Select tool's row ("1 stroke picked: …"), or "" when nothing is picked.
    func pickedNote() -> String {
        let one = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'picked'")).firstMatch
        return one.exists ? one.label : ""
    }

    /// Waits for the Undo note to start with `words` (an earlier note may still be showing).
    func note(_ toast: XCUIElement, _ words: String) -> Bool {
        for _ in 0..<20 {
            if toast.exists, toast.label.hasPrefix(words) { return true }
            usleep(250_000)
        }
        return false
    }

    func testInkTidyLight() {
        app.launchArguments = ["-NexusTestPdfBoard", "-NexusTestLassoBox", "-NexusTestZigzag", "-board.fingersDraw", "YES",
                               "-board.dark", "never", "-board.penKind", "pen"]
        app.launch()
        XCTAssertTrue(app.buttons["Insert"].firstMatch.waitForExistence(timeout: 30), "the board didn't open")
        sleep(3)
        hideSidebar()

        // a clean page (the test board is shared by every run on the simulator)
        tap(until: { self.button("New page").exists }) { self.button("Insert") }
        let page = button("New page")
        XCTAssertTrue(page.waitForExistence(timeout: 5), "no New page in Insert")
        page.tap()
        let title = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "^(Sun|Mon|Tue|Wed|Thu|Fri|Sat) [0-9]{1,2} [A-Z][a-z]{2}.*")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 15), "the new page didn't open")
        sleep(2)
        hideSidebar()
        tap(until: { self.button("Select").exists }) { self.button("Draw") }

        // the Eraser's row: Scratch out is on
        tap(until: { self.button("Eraser").isSelected }) { self.button("Eraser") }
        let scratch = app.buttons["scratch-out"].firstMatch
        XCTAssertTrue(scratch.waitForExistence(timeout: 5), "no Scratch out in the Eraser's row")
        XCTAssertTrue(scratch.label.hasSuffix("on"), "Scratch out should start on: \(scratch.label)")
        shot("tidy-eraser-row")

        // the Highlighter's row: Straight lines
        tap(until: { self.button("Highlighter").isSelected }) { self.button("Highlighter") }
        let straight = app.buttons["mark-straight"].firstMatch
        XCTAssertTrue(straight.waitForExistence(timeout: 5), "no Highlights choice in the Highlighter's row")
        XCTAssertTrue(straight.label.hasSuffix("Straight lines"), straight.label)
        drag(CGVector(dx: 0.35, dy: 0.25), CGVector(dx: 0.7, dy: 0.26))
        shot("tidy-highlighter")

        // scratch out: two words, then a scribble over the first takes it away
        tap(until: { self.button("Pen").isSelected }) { self.button("Pen") }
        drag(CGVector(dx: 0.46, dy: 0.45), CGVector(dx: 0.54, dy: 0.45))
        drag(CGVector(dx: 0.46, dy: 0.65), CGVector(dx: 0.54, dy: 0.65))
        shot("tidy-before-scratch")
        drag(CGVector(dx: 0.5, dy: 0.40), CGVector(dx: 0.5, dy: 0.50))
        let toast = app.staticTexts["undo-toast-words"].firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 5), "no note after the scratch-out")
        XCTAssertEqual(toast.label, "Scratched out 1 stroke")
        shot("tidy-scratched")
        app.buttons["undo-toast-undo"].firstMatch.tap()
        sleep(1)
        shot("tidy-scratch-undone")

        // turn and size: pick the lower line, turn it a quarter by its knob, then make it bigger by its corner
        tap(until: { self.button("Select").isSelected }) { self.button("Select") }
        drag(CGVector(dx: 0.42, dy: 0.61), CGVector(dx: 0.58, dy: 0.69))
        let one = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '1 stroke picked'")).firstMatch
        XCTAssertTrue(one.waitForExistence(timeout: 5), "the lasso should hold the lower line: \(pickedNote())")
        let knob = app.buttons["lasso-turn"].firstMatch, corner = app.buttons["lasso-size"].firstMatch
        XCTAssertTrue(knob.waitForExistence(timeout: 5), "no turn knob over the picked ink")
        XCTAssertTrue(corner.exists, "no size grip at the picked ink's corner")
        shot("tidy-grips")
        // the knob sits above the middle: drag it level with the middle, to the right, for a quarter turn
        let from = knob.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.2, thenDragTo: from.withOffset(CGVector(dx: 120, dy: 34)), withVelocity: XCUIGestureVelocity(200), thenHoldForDuration: 0.2)
        XCTAssertTrue(note(toast, "Turned"), "no note after the turn")
        print("UISTEP turn: \(toast.label)")
        XCTAssertTrue(toast.label.hasPrefix("Turned 1 stroke"), toast.label)
        shot("tidy-turned")
        sleep(1)
        let grip = app.buttons["lasso-size"].firstMatch
        XCTAssertTrue(grip.waitForExistence(timeout: 5), "the size grip went after the turn")
        let at = grip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        at.press(forDuration: 0.2, thenDragTo: at.withOffset(CGVector(dx: 60, dy: 60)), withVelocity: XCUIGestureVelocity(200), thenHoldForDuration: 0.2)
        XCTAssertTrue(note(toast, "Made"), "no note after the resize")
        print("UISTEP size: \(toast.label)")
        XCTAssertTrue(toast.label.hasPrefix("Made 1 stroke"), toast.label)
        shot("tidy-sized")
        app.terminate()
    }

    /// A line from Shapes, lassoed on its own, has a dot at each end; dragging one moves that end (one Undo step), as on the laptop.
    func testShapePointsDrag() {
        app.launchArguments = ["-NexusTestPdfBoard", "-NexusTestLassoBox", "-board.fingersDraw", "YES", "-board.dark", "never"]
        app.launch()
        XCTAssertTrue(app.buttons["Insert"].firstMatch.waitForExistence(timeout: 30), "the board didn't open")
        sleep(3)
        hideSidebar()
        tap(until: { self.button("New page").exists }) { self.button("Insert") }
        let blank = button("New page")
        XCTAssertTrue(blank.waitForExistence(timeout: 5), "no New page in Insert")
        blank.tap()
        sleep(3)
        tap(until: { self.button("Select").exists }) { self.button("Draw") }
        tap(until: { self.button("Shapes").isSelected }) { self.button("Shapes") }
        drag(CGVector(dx: 0.40, dy: 0.55), CGVector(dx: 0.62, dy: 0.55))
        sleep(1)
        tap(until: { self.button("Select").isSelected }) { self.button("Select") }
        drag(CGVector(dx: 0.36, dy: 0.50), CGVector(dx: 0.66, dy: 0.60))
        let dots = app.buttons.matching(identifier: "lasso-point")
        XCTAssertTrue(dots.firstMatch.waitForExistence(timeout: 5), "no dots on the lassoed line: \(pickedNote())")
        XCTAssertEqual(dots.count, 2, "a line has a dot at each end")
        shot("shape-points")
        let end = dots.element(boundBy: 1).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        end.press(forDuration: 0.2, thenDragTo: end.withOffset(CGVector(dx: 0, dy: 120)), withVelocity: XCUIGestureVelocity(200), thenHoldForDuration: 0.2)
        let toast = app.staticTexts["undo-toast-words"].firstMatch
        XCTAssertTrue(note(toast, "Moved a point"), "no note after dragging the point")
        shot("shape-point-moved")
        app.terminate()
    }
}

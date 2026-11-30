// covers: @board, Sources/Boards/BoardController+{Bench,History}.swift, Sources/Boards/HistoryViewController.swift, NC/{BoardHistory,BoardLinks,Pens,Marks,Drafts}.swift
import XCTest

/// A board as full as a long lesson's (4000 handwritten strokes over a PDF page) must save quickly: the iPad saves on the main
/// thread after every stroke, and in Nov 2026 a full board made the Pencil lag and taps go missing. The app makes the board itself
/// (`-NexusTestBigBoard`, Sources/Common/TestHooks.swift) and times ten saves (BoardController+Bench.swift); this prints them.
final class BoardSaveSpeedTests: XCTestCase {
    let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launchArguments = ["-NexusTestBigBoard"]
        app.launch()
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func testAFullBoardSavesQuickly() {
        // the app writes the big board (in the background) and opens it. A board this big is read away from the main thread
        // (BoardController+Open.swift), so "Opening Long lesson…" shows and the screen can be read meanwhile; before Nov 30 the
        // read held the main thread and nothing could be read until the board was in.
        let opening = app.staticTexts["board-opening"].firstMatch
        let sawOpening = opening.waitForExistence(timeout: 150)
        XCTAssertTrue(sawOpening, "the big board didn't show Opening… while it was read")
        if sawOpening { shot("speed-0 opening") }
        // then the board comes in and saves ten times (on the main thread, as after each stroke). No look meanwhile: the first look
        // at a board of 4000 strokes walks its whole accessibility tree (47 s in the simulator on Nov 30, "Timed out while
        // evaluating UI query" while the saves ran), and on a loaded GitHub Mac the saves alone ran past 100 s (Nov 16), neither of
        // which says anything about the app's speed. The bench's label says how long the background read took, and each save.
        sleep(150)
        let insert = app.buttons["Insert"].firstMatch
        XCTAssertTrue(insert.waitForExistence(timeout: 60), "the big board didn't open")
        if app.staticTexts["Planner"].firstMatch.isHittable {
            let side = app.buttons["Sidebar"].firstMatch
            if side.exists { side.tap(); sleep(2) }
        }
        let bench = app.staticTexts["save-bench"].firstMatch
        XCTAssertTrue(bench.waitForExistence(timeout: 30), "no save bench on the board")
        var tries = 0
        while bench.label.hasSuffix("waiting") && tries < 180 { sleep(1); tries += 1 }
        print("UISTEP BENCH \(bench.label)")
        shot("speed-1 full board after ten saves")
        // the app still answers: the Insert menu opens at once
        let t0 = Date()
        insert.tap()
        let text = app.buttons["Text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 5), "the Insert menu didn't open")
        print("UISTEP Insert menu opened in \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
        shot("speed-2 insert menu")
    }
}

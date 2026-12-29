// covers: @board, Sources/Boards/BoardController+{Bench,History,Save}.swift, Sources/Boards/HistoryViewController.swift, NC/{BoardHistory,BoardLinks,Pens,Marks,Drafts}.swift
import XCTest

/// A board as full as a long lesson's (4000 handwritten strokes over a PDF page) must save without holding up the Pencil: the iPad
/// saved on the main thread after every stroke, and in Nov 2026 a full board made the Pencil lag and taps go missing (since Dec 24
/// 2026 on a thread of its own, BoardController+Save.swift). The app makes the board itself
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
        // the app writes the big board (in the background) and opens it: read away from the main thread (BoardController+Open.swift),
        // since Dec 4 2026 over all the cores and the ink near where it was left first. No look at the screen meanwhile: the
        // "Opening…" cover is now up only a moment, so a look for it landed on the board itself, whose first look walks the
        // accessibility tree of 4000 strokes ("Timed out while evaluating UI query", train 1 on Dec 4; 47 s in the simulator on
        // Nov 30), and on a loaded GitHub Mac the saves alone ran past 100 s (Nov 16), neither of which says anything about the
        // app's speed. The bench's label says how the board was read (in the background, its first look) and each save.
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
        XCTAssertTrue(bench.label.contains("read in the background"), "the big board was read on the main thread: \(bench.label)")
        XCTAssertTrue(bench.label.contains("; 0 not in the background"), "a save of ink ran on the main thread: \(bench.label)")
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

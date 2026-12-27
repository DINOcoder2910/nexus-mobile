// covers: Sources/Common/PdfPage.swift, Sources/Boards/BoardTheme.swift, Sources/Boards/BoardController+Blank.swift, NC/PdfSharpness.swift, Sources/Boards/BoardController+Reading.swift, Sources/Study/ReadingPane.swift, @board
import XCTest

/// Zoomed far into a PDF printout, the page must stay drawn, and stay drawn when zoomed back out (Nov 13 2026: on the iPad a page
/// went grey at deep zoom and stayed grey until scrolled far away). The app makes the board itself (`-NexusTestPdfBoard`,
/// Sources/Common/TestHooks.swift); the screenshots ("zoom-…") are printed in the ui-check log.
final class PdfZoomTests: XCTestCase {
    let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launchArguments = ["-NexusTestPdfBoard"]
        app.launch()
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name) [\(zoomLabel())]")
    }

    /// The zoom pill's "250%".
    func zoomLabel() -> String {
        let pills = app.buttons.allElementsBoundByIndex.map(\.label).filter { $0.hasSuffix("%") && Int($0.dropLast()) != nil }
        return pills.first ?? "?"
    }

    func zoom() -> Int { Int(zoomLabel().dropLast()) ?? 0 }

    /// The board's canvas: the biggest scroll view on screen.
    func board() -> XCUIElement {
        let all = app.scrollViews.allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
        return all.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) ?? app.windows.firstMatch
    }

    func testDeepZoomKeepsThePageDrawn() {
        let insert = app.buttons["Insert"].firstMatch
        XCTAssertTrue(insert.waitForExistence(timeout: 30), "the PDF board didn't open")
        sleep(3)
        // the sidebar floats over the board in landscape: put it away, as when you work on a board
        if app.staticTexts["Planner"].firstMatch.isHittable {
            let side = app.buttons["Sidebar"].firstMatch
            if side.exists { side.tap(); sleep(2) }
        }
        shot("zoom-1 at \(zoom())%")

        var tries = 0
        while zoom() < 480 && tries < 8 { board().pinch(withScale: 2.5, velocity: 3); sleep(1); tries += 1 }
        sleep(4)
        shot("zoom-2 deep at \(zoom())%")
        XCTAssertGreaterThanOrEqual(zoom(), 300, "couldn't zoom in")

        board().swipeUp(velocity: .slow)
        sleep(4)
        shot("zoom-3 deep, moved, at \(zoom())%")

        // back out with the zoom pill's 100% (a pinch out from the test doesn't take on the simulator)
        app.buttons[zoomLabel()].firstMatch.tap()
        let hundred = app.buttons["100%"].firstMatch
        if hundred.waitForExistence(timeout: 5) { hundred.tap() } else { app.collectionViews.buttons["100%"].firstMatch.tap() }
        sleep(4)
        XCTAssertLessThanOrEqual(zoom(), 110, "didn't zoom back out")
        shot("zoom-4 back out at \(zoom())%")
    }

    /// Smart reading on a board with a PDF printed on it, as on the laptop's board (Dec 13): the bar's Syllabus puts the pane beside
    /// the board for the page in view.
    func testSmartReadingBesideTheBoard() {
        let insert = app.buttons["Insert"].firstMatch
        XCTAssertTrue(insert.waitForExistence(timeout: 30), "the PDF board didn't open")
        sleep(3)
        if app.staticTexts["Planner"].firstMatch.isHittable {
            let side = app.buttons["Sidebar"].firstMatch
            if side.exists { side.tap(); sleep(2) }
        }
        // (Syllabus starts in the bar's ⋯ since Dec 24)
        app.buttons["board-more"].firstMatch.tap()
        let syllabus = app.buttons["Syllabus"].firstMatch
        XCTAssertTrue(syllabus.waitForExistence(timeout: 10), "the PDF board's menu has no Syllabus")
        syllabus.tap()
        let pane = app.descendants(matching: .any)["reading-pane"].firstMatch
        XCTAssertTrue(pane.waitForExistence(timeout: 15), "smart reading didn't open beside the board")
        XCTAssertTrue(app.staticTexts["reading-page"].firstMatch.label.hasPrefix("page "), "it names the page in view")
        sleep(2)
        shot("board-reading")
    }

    /// Blank out over the PDF page, then Hide writing covers it and Show writing takes the cover away (as on the laptop, Dec 13).
    func testBlankOutAndHideWriting() {
        let insert = app.buttons["Insert"].firstMatch
        XCTAssertTrue(insert.waitForExistence(timeout: 30), "the PDF board didn't open")
        sleep(3)
        insert.tap()
        let item = app.buttons["Blank out"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "Insert has no Blank out")
        item.tap()
        sleep(1)
        let win = app.windows.firstMatch
        let from = win.coordinate(withNormalizedOffset: CGVector(dx: 0.40, dy: 0.35))
        from.press(forDuration: 0.1, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.60, dy: 0.45)), withVelocity: XCUIGestureVelocity(300), thenHoldForDuration: 0.1)
        // Hide writing / Show writing: in the Board menu once the board has a blank (the bar stays as it was)
        func menu() { let m = app.buttons["Board menu"].firstMatch; XCTAssertTrue(m.waitForExistence(timeout: 10), "no Board menu with a blank on the board"); m.tap() }
        func toggle() {
            menu()
            let t = app.descendants(matching: .any)["board-blank-writing"].firstMatch
            XCTAssertTrue(t.waitForExistence(timeout: 10), "the Board menu has no Hide writing once the board has a blank")
            t.tap()
            sleep(1)
        }
        sleep(1)
        shot("board-blank")
        toggle()
        XCTAssertTrue(app.descendants(matching: .any)["blank-cover"].firstMatch.waitForExistence(timeout: 5), "Hide writing puts a cover over the blank")
        shot("board-blank-hidden")
        toggle()
        XCTAssertFalse(app.descendants(matching: .any)["blank-cover"].firstMatch.exists, "Show writing takes the cover away")
        // touch and hold the blank: Duplicate (as the laptop's Ctrl+D) makes a second one beside it
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.40)).press(forDuration: 1.2)
        let dup = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Duplicate' OR identifier == 'hold-duplicate'")).firstMatch
        XCTAssertTrue(dup.waitForExistence(timeout: 5), "holding a blank offers Duplicate")
        dup.tap()
        sleep(1)
        shot("board-duplicate")
        toggle()
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "blank-cover").count, 2, "Duplicate made a second blank")
        toggle()
        // the PDF board is shared with the next tests on this simulator: Undo both blanks away
        let undo = app.buttons["Undo"].firstMatch
        for _ in 0..<2 where undo.waitForExistence(timeout: 3) { undo.tap(); sleep(1) }
    }

    /// Invert PDF pages on a dark board, as on the laptop (Dec 13 toolbar parity).
    func testInvertPdfPagesOnADarkBoard() {
        XCTAssertTrue(app.buttons["Insert"].firstMatch.waitForExistence(timeout: 30), "the PDF board didn't open")
        sleep(3)
        func menu() { let m = app.buttons["Board menu"].firstMatch; XCTAssertTrue(m.waitForExistence(timeout: 10), "no Board menu"); m.tap() }
        menu()
        let always = app.buttons["Always dark"].firstMatch
        XCTAssertTrue(always.waitForExistence(timeout: 5), "the board menu has no Always dark")
        always.tap(); sleep(1)
        menu()
        let invert = app.buttons["board-invert-pdf"].firstMatch
        XCTAssertTrue(invert.waitForExistence(timeout: 5), "the board menu has no Invert PDF pages")
        invert.tap(); sleep(3)
        shot("board-invert-pdf")
        menu(); app.buttons["board-invert-pdf"].firstMatch.tap(); sleep(1)
        menu(); app.buttons["Follow iPad"].firstMatch.tap()
    }
}

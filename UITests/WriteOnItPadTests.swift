// covers: Sources/Boards/{WriteOnItStore,BoardController+Sheets}.swift, NC/WriteOnIt.swift, Sources/Common/PdfPage.swift, Sources/Study/ReadingPane.swift, Sources/Study/SheetsBrowser.swift, Sources/Search/**, NC/HandwritingShare.swift, NC/PdfFind.swift, @boardbar
import XCTest

/// Write on it beyond a task's PDF (Nov 23 2026), as on the laptop: a Study sheet opens on its PDF page (the clean PDF, its subject,
/// the subject's cards for its unit, Markscheme in a second pane, Write on it), Write on it makes the paper's board in the
/// subject's notebook (Papers › unit) and opens it, the board has a Markscheme button and a clean-PDF icon beside page 1, the
/// sheet's row then says Your board, and search finds a PDF by its name. The screenshots ("write-…") are the preview. iPad only.
final class WriteOnItPadTests: XCTestCase {
    let app = XCUIApplication()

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

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    func labelled(_ label: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch }

    /// Taps what has this identifier, scrolling the list it is in until it can be tapped.
    func tap(_ id: String, _ why: String, in list: XCUIElement? = nil) {
        if app.studyTap(id) { return }
        var e = el(id)
        if !e.waitForExistence(timeout: 8) { e = app.buttons[id].firstMatch }
        let l = list ?? app.collectionViews.firstMatch
        var tries = 0
        while !e.exists && tries < 4 { l.swipeDown(); tries += 1 }
        tries = 0
        while !(e.exists && e.isHittable) && tries < 8 { l.swipeUp(); tries += 1 }
        XCTAssertTrue(e.waitForExistence(timeout: 5), why)
        e.tap()
    }

    /// The sidebar's list (labelled "Sidebar"), not the first list on screen: a Study page has its own. Not "the list holding
    /// sidebar-Study": scrolled down to Search boards, the Study row isn't made, so that query finds nothing.
    var sidebar: XCUIElement { app.collectionViews["Sidebar"].firstMatch }

    func openAcidsSheet() {
        tap("sidebar-Study", "no Study row", in: sidebar)
        sleep(2)
        tap("study-page-chemistry-hl", "no Study page row for Chemistry HL", in: app.collectionViews.element(boundBy: 1))
        tap("study-sheets", "no way to every sheet")
        let search = app.searchFields["Search sheets"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10), "no sheets beside the Study page")
        search.tap()
        // (the list keeps what was found last while the app runs)
        if !((search.value as? String) ?? "").lowercased().contains("acids") { search.typeText("acids") }
        search.typeText("\n") // Return puts the keyboard away: left up, it covers the sidebar's foot and swipes type on it
        sleep(1)
        hideKeyboard()
    }

    func hideKeyboard() {
        guard app.keyboards.firstMatch.exists else { return }
        let hide = app.keyboards.buttons["Hide keyboard"].firstMatch
        if hide.exists { hide.tap() }
        sleep(1)
    }

    func testWriteOnASheet() {
        // (BankTests, run before on the same simulator, leaves a board holding the Acids paper: taken away at launch)
        // (a folder of its own: any earlier test that opened the paper to write left its board, and the page says Your board then)
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestNoBankCheck"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) { sample.tap() }
        openAcidsSheet()
        shot("write-sheet-row")

        // the row's Paper opens its paper on the PDF page (its title opens the paper's board since every paper is a board,
        // Dec 14 2026: train 16 run 3); without a Paper chip (one file), the title
        let paperChip = app.buttons["Open Paper"].firstMatch
        let title = labelled("Acids")
        (paperChip.waitForExistence(timeout: 8) ? paperChip : title).tap()
        XCTAssertTrue(el("pdf-name").waitForExistence(timeout: 30), "the sheet's PDF page didn't open")
        XCTAssertTrue(el("pdf-subject").waitForExistence(timeout: 10), "the PDF page doesn't name its subject")
        XCTAssertTrue(el("pdf-related-cards").exists, "the subject's cards for the sheet's unit aren't there")
        sleep(2)
        shot("write-pdf-page")
        let ms = el("pdf-ms")
        XCTAssertTrue(ms.waitForExistence(timeout: 5), "no Markscheme on a paper that has one")
        ms.tap()
        XCTAssertTrue(el("pdf-ms-pane").waitForExistence(timeout: 10), "the markscheme didn't open beside the paper")
        sleep(2)
        shot("write-pdf-markscheme")

        // Smart reading: Syllabus opens a pane beside the paper with what the page in view covers (or why it can't say)
        ms.tap()
        let reading = el("pdf-reading")
        XCTAssertTrue(reading.waitForExistence(timeout: 5), "no Syllabus button on the PDF page")
        reading.tap()
        XCTAssertTrue(el("reading-pane").waitForExistence(timeout: 10), "the Syllabus pane didn't open beside the paper")
        let outcome = NSPredicate(format: "identifier IN %@", ["reading-unit", "reading-here", "reading-question", "reading-none", "reading-empty"])
        XCTAssertTrue(app.descendants(matching: .any).matching(outcome).firstMatch.waitForExistence(timeout: 90), "the Syllabus pane never said what the page covers")
        sleep(1)
        shot("write-pdf-syllabus")
        el("reading-close").tap()
        sleep(1)
        XCTAssertFalse(el("reading-pane").exists, "Close didn't take the Syllabus pane away")

        // Write on it: the paper's board in the subject's notebook, opened
        el("write-on-it").tap()
        XCTAssertTrue(app.buttons["Insert"].firstMatch.waitForExistence(timeout: 120), "the paper's board didn't open")
        sleep(3)
        let boardMs = el("board-ms")
        XCTAssertTrue(boardMs.waitForExistence(timeout: 10), "no Markscheme on the paper's board")
        XCTAssertTrue(el("printout-clean").waitForExistence(timeout: 10), "no clean-PDF icon beside page 1")
        shot("write-board")
        boardMs.tap()
        sleep(3)
        shot("write-board-markscheme")
        // beside the pane the bar is tight: "Draw ▾" stands for the name and the switch (they were squeezed to letters), and the
        // Markscheme button stays on screen
        XCTAssertTrue(el("board-mode-menu").waitForExistence(timeout: 5), "no Draw ▾ on the tight bar beside the markscheme")
        XCTAssertTrue(el("board-ms").isHittable, "the Markscheme button is off the bar beside the markscheme")
        // Draw ▾ holds the board menu too, for when ⋯ has no room
        el("board-mode-menu").tap()
        XCTAssertTrue(labelled("Board menu").waitForExistence(timeout: 5), "no Board menu in Draw ▾ on the tight bar")
        shot("write-board-tight-menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.6)).tap() // put the menu away, over the markscheme
        sleep(1)
        // with the markscheme beside, page 1's corner may be off the board: the icon moves inside the page
        let clean = el("printout-clean")
        XCTAssertTrue(clean.waitForExistence(timeout: 10), "no clean-PDF icon with the markscheme beside")
        if clean.exists { clean.tap() }
        sleep(3)
        shot("write-board-clean-pdf")

        // back on Study: the sheet's row says Your board, and the PDF page has it as its main button
        let close = app.buttons.matching(NSPredicate(format: "label == 'Close the board'")).firstMatch
        if close.waitForExistence(timeout: 5) { close.tap() }
        sleep(2)
        let yours = labelled("Your board")
        var n = 0
        // back from the board the sheets may show unsearched (the Acids row far below): search for it again
        while !yours.exists && n < 4 {
            let f = app.searchFields["Search sheets"].firstMatch
            if !f.exists && app.studyTap("study-sheets") { sleep(1) } else if !f.exists { openAcidsSheet() }
            else if !((f.value as? String) ?? "").lowercased().contains("acids") { f.tap(); f.typeText("acids\n") } // Return puts the keyboard away
            sleep(2); n += 1
        }
        XCTAssertTrue(yours.waitForExistence(timeout: 10), "the sheet's row doesn't say Your board after writing on it")
        shot("write-sheet-row-after")

        // search finds a PDF by its name, and opens it on its page
        hideKeyboard()
        tap("sidebar-Search boards", "no Search boards row", in: sidebar)
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no search field")
        field.tap()
        field.typeText("bonding")
        let hit = el("search-pdf")
        XCTAssertTrue(hit.waitForExistence(timeout: 30), "search didn't find the Bonding PDF")
        sleep(1)
        shot("write-search")
        hit.tap()
        XCTAssertTrue(el("write-on-it").waitForExistence(timeout: 30), "the searched PDF's page has no Write on it")
        sleep(2)
        shot("write-search-pdf")
        el("pdf-close").tap()

        // search finds words inside a PDF (not in its name), and opens it at that page with the words lit
        let clear = field.buttons["Clear text"]
        if clear.waitForExistence(timeout: 5) { clear.tap() }
        field.tap()
        field.typeText("graphite")
        let inside = el("search-pdf-inside")
        XCTAssertTrue(inside.waitForExistence(timeout: 60), "search didn't find the words inside the Bonding PDF")
        sleep(1)
        shot("search-inside-pdf")
        inside.tap()
        XCTAssertTrue(el("write-on-it").waitForExistence(timeout: 30), "the PDF found by its words didn't open")
        sleep(2)
        shot("search-inside-pdf-opened")
        el("pdf-close").tap()
    }
}

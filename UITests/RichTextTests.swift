// covers: Sources/Writing/**, Sources/Boards/{TextBlockView,BoardHoldMenu,BoardShortcuts}.swift, Sources/Boards/BoardController+{Writing,Drafts,Marks}.swift, NC/{RichWords,TextLook,BlockFacts,Drafts,Marks,MarkdownEdit,LiveMarkdown,Anchor,Critic,Review,Chem,Cards}.swift, NC/Resources/richcore.js, Resources/RichText/**, Sources/Screens/ShortcutsView.swift, @board
import XCTest

/// Typing in a board block with the laptop's rich-text editor (Sources/Writing/RichEditor.swift): a block opens in the web view,
/// markdown-style typing becomes formatting as on the laptop, the format bar drives it, and the Writing view shows the same editor as a
/// page. Run in light and in dark (the board's "Always dark"); the screenshots are kept in the result bundle (ui-check.yml).
final class RichTextTests: XCTestCase {
    var app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func launch(dark: Bool) {
        app = XCUIApplication()
        app.launchArguments = ["-board.dark", dark ? "always" : "never", "-notes.richEditor", "YES", "-debug.blockDump", "YES"]
        app.launch()
        step("launched")
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap(); step("sample data made") }
    }

    func step(_ s: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(s)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = s
        a.lifetime = .keepAlways
        add(a)
    }

    func openBoard(_ notebook: String) {
        let make = app.buttons["New notebook…"]
        var tries = 0
        while !make.isHittable && tries < 6 { app.collectionViews.firstMatch.swipeUp(); tries += 1 }
        XCTAssertTrue(make.waitForExistence(timeout: 10), "no New notebook… row")
        make.tap()
        var alert = app.alerts.firstMatch
        // the first tap can land while the list still moves and open nothing (train 9 run 1, as Oral/TutorPanel in train 7): tap again
        if !alert.waitForExistence(timeout: 5) { make.tap() }
        XCTAssertTrue(alert.waitForExistence(timeout: 10), "New notebook… opened no name alert")
        alert.textFields.firstMatch.typeText(notebook)
        alert.buttons["Make"].tap()
        let row = app.staticTexts[notebook].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        let new = app.buttons["New"].firstMatch
        XCTAssertTrue(new.waitForExistence(timeout: 10))
        new.tap()
        app.buttons["Blank board"].firstMatch.tap()
        alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.textFields.firstMatch.typeText("Rich words")
        alert.buttons["Make"].tap()
        XCTAssertTrue(app.buttons["Insert"].firstMatch.waitForExistence(timeout: 15), "the board didn't open")
        step("board open")
    }

    func typeABlock() {
        let text = app.buttons["Text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 10), "no Text tool")
        text.tap()
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.28)).tap()
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout: 15), "the block didn't open in the rich-text editor")
        sleep(2)
        step("block opened (keyboard up on its own?)")
        // the format bar comes with the keyboard: until it is there the block isn't being typed in, and typeText fails the test
        // (train 19: "neither element nor any descendant has keyboard focus", one tap lost on a busy Mac)
        let ready = app.buttons["Bold"].firstMatch
        var taps = 0
        repeat { web.tap(); taps += 1 } while !ready.waitForExistence(timeout: 6) && taps < 5
        app.typeText("# Why chemistry\n")
        app.typeText("Bonds are **strong** and _fast_ to form: H2O and CO2 .\n")
        app.typeText("A second paragraph, long enough to wrap onto another line when the block is as wide as the board allows it to be.\n")
        app.typeText("## Lists\n")
        app.typeText("- bullet one\nbullet two\n\n")
        app.typeText("1. first\nsecond\n\n")
        app.typeText("[ ] revise R3.2 redox\n")
        app.typeText("read the handout\n\n")
        app.typeText("> A quote from the textbook\n")
        // the format bar: bold on, a word, bold off
        let bold = app.buttons["Bold"].firstMatch
        XCTAssertTrue(bold.waitForExistence(timeout: 5), "no format bar over the keyboard")
        app.typeText("Then ")
        bold.tap()
        app.typeText("bold from the bar")
        bold.tap()
        app.typeText(" and back.")
        // x² and x₂ by hand, and chemistry as you type switched off and on again (the laptop's text bar has the same, Dec 13)
        let sup = app.buttons["Superscript"].firstMatch, sub = app.buttons["Subscript"].firstMatch
        XCTAssertTrue(sup.exists && sub.exists, "x² and x₂ on the format bar")
        app.typeText(" SO")
        sub.tap(); app.typeText("4"); sub.tap()
        sup.tap(); app.typeText("2-"); sup.tap()
        let chem = app.buttons["format-chemauto"].firstMatch
        XCTAssertTrue(chem.exists, "the H₂O switch on the format bar")
        XCTAssertEqual(chem.value as? String, "on", "chemistry as you type starts on")
        chem.tap()
        XCTAssertEqual(chem.value as? String, "off", "the H₂O switch turns it off")
        chem.tap()
        XCTAssertEqual(chem.value as? String, "on", "and on again")
        sleep(1)
        step("typed on the board")
        // closed: drawn by the board itself; it should sit where the editor had it
        app.buttons["Done"].firstMatch.tap()
        sleep(2)
        step("closed on the board")
        dumpBlock("closed")
        onBoard(0.3, 0.18).tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 10), "the block didn't open again")
        sleep(2)
        step("reopened on the board")
        // the whole block, closed and open, at the same place: Done, Show everything, then open it again by a tap on its title (above the keyboard, so the board stays put)
        app.buttons["Done"].firstMatch.tap()
        sleep(1)
        let zoom = app.buttons["100%"].firstMatch
        XCTAssertTrue(zoom.waitForExistence(timeout: 5), "no zoom button")
        zoom.tap()
        let all = app.buttons["Show everything"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 5), "no Show everything")
        all.tap()
        sleep(2)
        step("whole block closed")
        dumpBlock("whole")
        onBoard(0.3, 0.38).tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 10), "the block didn't open at its title")
        sleep(2)
        step("whole block reopened")
    }

    /// Where the closed block draws each line (TextBlockView's debug label), into the log.
    /// A spot on the board, as a share of the window. The iPad's tab row (NexusTabs.swift, Dec 15 2026) sits above the board and
    /// moves it down by the row's height (its buttons plus 8 pt of padding; folded, nothing), so the spot moves down with it.
    func onBoard(_ dx: CGFloat, _ dy: CGFloat) -> XCUICoordinate {
        let w = app.windows.firstMatch
        // over a board the row folds by itself to its handle (Dec 17 2026), which takes no room (Dec 18 2026)
        let add = app.buttons["tabs-add"].firstMatch
        let unfold = app.buttons["tabs-unfold"].firstMatch
        var row: CGFloat = 0
        // (folded, it takes no room: its handle sits in the status bar's strip, Dec 18 2026)
        if add.exists { row = add.frame.height + 8 } else if unfold.exists { row = 0 }
        let shift = w.frame.height > 0 ? row / w.frame.height : 0
        return w.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy + shift))
    }

    func dumpBlock(_ name: String) {
        let d = app.descendants(matching: .any)["blockdump"].firstMatch
        if d.waitForExistence(timeout: 3) { print("UISTEP BLOCKDUMP \(name) \(d.label)") } else { print("UISTEP BLOCKDUMP \(name) none") }
    }

    func writingView() {
        let more = app.buttons["More"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()
        let item = app.buttons["Writing view"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "no Writing view in More")
        item.tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 10), "the Writing view has no editor")
        sleep(2)
        step("writing view")
        app.typeText(" Typed in the Writing view.")
        sleep(1)
        step("writing view typed")
        // the laptop's / menu (nexus richslash.js, Dec 21 2026): / at a line's start lists blocks, typing narrows it, Enter picks;
        // Table asks for its size (Enter takes the one shown), Tab moves to the next cell
        app.typeText("\n/")
        sleep(1)
        XCTAssertTrue(app.webViews.firstMatch.staticTexts["Heading 1"].waitForExistence(timeout: 5), "/ opened no menu")
        step("slash menu")
        app.typeText("table")
        sleep(1)
        step("slash menu narrowed to table")
        app.typeText("\n")
        sleep(1)
        step("table size grid")
        app.typeText("\n")
        sleep(1)
        app.typeText("Uni\tDeadline\tEssays")
        sleep(1)
        step("a table from the slash menu")
        let done = app.buttons["Done"].firstMatch
        done.tap()
        sleep(2)
        step("back on the board")
    }

    func testRichTextLight() {
        launch(dark: false)
        openBoard("Rich light")
        typeABlock()
        writingView()
    }

    func testRichTextDark() {
        launch(dark: true)
        openBoard("Rich dark")
        typeABlock()
        writingView()
    }
}

// covers: Sources/Boards/OneNoteSheet.swift, Sources/Boards/OneNoteImporter.swift, Sources/Boards/OneNoteJob.swift, Sources/Common/TestHooks+OneNote.swift, Sources/Shell/ClassNotebooks.swift, Sources/Shell/SubjectPage.swift, NC/OneNoteWords.swift, Resources/Tools/onenote.html
import XCTest

/// Import from OneNote on the iPad: from a class's ⋯, through its steps, to the notebook under the class and an imported page open as a
/// board; Stop; the link where a class has no notebooks. The sample notebook is OneNoteFixture; OneNoteImportPhoneTests is the iPhone's
/// twin. Screenshots "onenote-pad-…".
final class OneNoteImportTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func testImportANotebook() { app.oneNoteWholeWay(self, "onenote-pad", ["-NexusTestDark"], tag: "dark") }
    func testLightAndOneSection() { app.oneNoteOneSection(self, "onenote-pad") }
    func testStop() { app.oneNoteStop(self, "onenote-pad") }
}

/// The moves both devices' tests make.
extension XCUIApplication {
    /// The first class's page, in a data folder of its own.
    func oneNoteClass(_ more: [String]) {
        launchEnvironment["NEXUS_TEST_ONENOTE"] = Bundle(for: OneNoteImportTests.self).resourceURL?.appendingPathComponent("OneNoteFixture/Class notes").path ?? ""
        launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestOneNote"] + more)
        XCTAssertTrue(goStraight(to: "subject", until: el("ws-menu")), "the class didn't open")
        sleep(1)
    }

    func oneNoteFromMenu() {
        el("ws-menu").tap()
        let row = buttons["import-onenote"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "no Import from OneNote in the class's ⋯")
        // (pressed while the menu still grows, a row has no place yet)
        sleep(1)
        row.tap()
        XCTAssertTrue(buttons["on-pick-file"].firstMatch.waitForExistence(timeout: 10), "the import didn't open")
        sleep(1)
    }

    /// a button by its id, once it is there
    func oneNotePress(_ id: String, _ wait: TimeInterval = 10) {
        let b = buttons[id].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: wait), "no \(id)")
        b.tap()
    }

    func oneNoteWholeWay(_ test: XCTestCase, _ name: String, _ more: [String], tag: String) {
        // (slow: the import is seen going)
        oneNoteClass(more + ["-NexusTestOneNoteSlow"])
        oneNoteFromMenu()
        test.tableShot("\(name)-choose-\(tag)")
        oneNotePress("on-how")
        XCTAssertTrue(staticTexts.matching(NSPredicate(format: "label CONTAINS 'onedrive.live.com'")).firstMatch.waitForExistence(timeout: 5), "the how-to didn't open")
        test.tableShot("\(name)-how-\(tag)")
        oneNotePress("on-pick-folder")
        XCTAssertTrue(el("on-sum").waitForExistence(timeout: 60), "it didn't look inside")
        XCTAssertTrue(el("on-sum").label.hasPrefix("6 pages in 4 sections"), "what is in it: \(el("on-sum").label)")
        XCTAssertEqual(textFields["on-name"].firstMatch.value as? String, "Class notes")
        test.tableShot("\(name)-inside-\(tag)")
        oneNotePress("on-go")
        XCTAssertTrue(buttons["on-stop"].firstMatch.waitForExistence(timeout: 10), "no Stop while it imports")
        XCTAssertFalse(buttons["on-close"].exists, "Close stands beside Stop")
        sleep(3)
        test.tableShot("\(name)-importing-\(tag)")
        XCTAssertTrue(el("on-done").waitForExistence(timeout: 120), "the import didn't end")
        XCTAssertTrue(el("on-done").label.contains("6 pages"), "what came over: \(el("on-done").label)")
        test.tableShot("\(name)-done-\(tag)")
        oneNotePress("on-open")
        let page = staticTexts["Handwriting"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 15), "the notebook didn't open")
        sleep(1)
        test.tableShot("\(name)-notebook-\(tag)")
        // filed under the class: its page has the notebook's pages
        XCTAssertTrue(goStraight(to: "subject", until: el("ws-menu")), "the class didn't open again")
        let tab = buttons.matching(NSPredicate(format: "label == 'Notebooks' AND NOT identifier BEGINSWITH 'sidebar-'")).firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "no Notebooks on the class")
        tab.tap()
        // (two pages have this name, and the second is "Test Page 2")
        let tile = el("page-Test Page")
        XCTAssertTrue(tile.waitForExistence(timeout: 15), "the import isn't under the class")
        tile.tap()
        // (the iPhone keeps the page under the board in the tree, so ask for the board's own bar)
        XCTAssertTrue(buttons["board-title"].firstMatch.waitForExistence(timeout: 20), "the page didn't open as a board")
        sleep(3)
        test.tableShot("\(name)-board-\(tag)")
    }

    func oneNoteOneSection(_ test: XCTestCase, _ name: String) {
        oneNoteClass([])
        let tab = buttons.matching(NSPredicate(format: "label == 'Notebooks' AND NOT identifier BEGINSWITH 'sidebar-'")).firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "no Notebooks on the class")
        tab.tap()
        let link = buttons["nb-import-onenote"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 10), "no Import one from OneNote where there are no notebooks")
        test.tableShot("\(name)-none-light")
        link.tap()
        XCTAssertTrue(buttons["on-pick-file"].firstMatch.waitForExistence(timeout: 10), "the import didn't open")
        sleep(1)
        test.tableShot("\(name)-choose-light")
        oneNotePress("on-pick-file")
        XCTAssertTrue(el("on-sum").waitForExistence(timeout: 60), "it didn't look inside")
        XCTAssertTrue(el("on-sum").label.hasPrefix("2 pages in 1 section"), "what is in it: \(el("on-sum").label)")
        let field = textFields["on-name"].firstMatch
        field.tap()
        field.typeText(" from last year\n")
        test.tableShot("\(name)-inside-light")
        oneNotePress("on-go")
        XCTAssertTrue(el("on-done").waitForExistence(timeout: 60), "the import didn't end")
        XCTAssertTrue(el("on-done").label.contains("from last year"), "the typed name: \(el("on-done").label)")
        test.tableShot("\(name)-done-light")
        oneNotePress("on-close")
        XCTAssertTrue(el("page-Test Page").waitForExistence(timeout: 15), "the class doesn't show what came over")
        test.tableShot("\(name)-class-light")
    }

    func oneNoteStop(_ test: XCTestCase, _ name: String) {
        oneNoteClass(["-NexusTestDark", "-NexusTestOneNoteSlow"])
        oneNoteFromMenu()
        oneNotePress("on-pick-folder")
        XCTAssertTrue(el("on-sum").waitForExistence(timeout: 60), "it didn't look inside")
        oneNotePress("on-go")
        sleep(3)
        oneNotePress("on-stop")
        XCTAssertTrue(el("on-err").waitForExistence(timeout: 15), "Stop didn't stop it")
        XCTAssertTrue(el("on-err").label.contains("You stopped the import"), "what it says: \(el("on-err").label)")
        test.tableShot("\(name)-stopped-dark")
        oneNotePress("on-end")
        XCTAssertTrue(buttons["on-end"].firstMatch.waitForNonExistence(timeout: 10), "Close left the sheet")
    }
}

// covers: Sources/Shell/{ClassPages,ClassNotebooks,ClassFiles,SubjectPage}.swift, Sources/Screens/FilesView.swift, Sources/Kit/Panes.swift, NC/ClassFolder.swift
import XCTest

/// A class's Notebooks and Files as redrawn on the iPad (Dec 28 2026): the choices at the left, tiles newest first, find by name.
/// On sample data with `-NexusTestClassPages`. ClassPagesPhoneTests is its iPhone twin. Screenshots "class-pages-pad-…".
final class ClassPagesTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    private func open(_ part: String, _ more: [String] = []) {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestClassPages"] + more)
        // (the sidebar has a Files too)
        let tab = app.buttons.matching(NSPredicate(format: "label == %@ AND NOT identifier BEGINSWITH 'sidebar-'", part)).firstMatch
        XCTAssertTrue(app.goStraight(to: "subject", until: tab), "the class didn't open")
        tab.tap()
        let sign = app.el(part == "Files" ? "class-file-Mock paper.pdf" : "page-Titration notes")
        XCTAssertTrue(sign.waitForExistence(timeout: 20), "\(part) has no tiles")
        sleep(1)
    }

    func testNotebooks() {
        open("Notebooks", ["-NexusTestDark"])
        XCTAssertTrue(app.el("jump-back-in").exists && app.staticTexts["Earlier"].firstMatch.exists, "no Jump back in, or no Earlier")
        XCTAssertTrue(app.el("class-pick-all").isHittable && app.el("class-pick-loose").exists, "the left has no Everything, or no Loose pages")
        XCTAssertTrue(app.el("class-new-page").isHittable, "no New page in the bar")
        tableShot("class-pages-pad-notebooks-dark")
        app.buttons["By notebook"].firstMatch.tap()
        XCTAssertTrue(app.el("jump-back-in").waitForNonExistence(timeout: 5), "By notebook kept Jump back in")
        tableShot("class-pages-pad-by-notebook-dark")
        app.el("class-pick-loose").tap()
        XCTAssertTrue(app.el("page-Loose page").waitForExistence(timeout: 5), "Loose pages has no loose page")
        XCTAssertTrue(app.el("page-Titration notes").waitForNonExistence(timeout: 5), "Loose pages kept a notebook's page")
    }

    func testANotebookAndFind() {
        open("Notebooks", ["-NexusTestDark"])
        let second = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'class-pick-' AND identifier ENDSWITH ' notes'")).firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 5), "the second notebook isn't at the left")
        second.tap()
        XCTAssertTrue(app.el("class-notebook-open").waitForExistence(timeout: 5), "no Open the notebook")
        XCTAssertTrue(app.el("page-Acid strength").exists, "the second notebook lost its page")
        tableShot("class-pages-pad-one-notebook-dark")
        app.el("class-pick-all").tap()
        let find = app.textFields["class-find"].firstMatch
        find.tap()
        find.typeText("cells")
        XCTAssertTrue(app.el("page-Cells and electrodes").waitForExistence(timeout: 5), "Find lost the page with the word")
        XCTAssertTrue(app.el("page-Titration notes").waitForNonExistence(timeout: 5), "Find left the others")
        app.el("class-find-clear").tap()
        XCTAssertTrue(app.el("page-Titration notes").waitForExistence(timeout: 5), "clearing Find didn't bring them back")
        app.el("page-Titration notes").tap()
        XCTAssertTrue(app.el("page-Titration notes").waitForNonExistence(timeout: 15), "a tap didn't open the page")
    }

    func testFiles() {
        open("Files", ["-NexusTestDark"])
        for id in ["class-pick-pdf", "class-pick-image", "class-pick-sheet", "class-pick-study", "class-browse", "class-bring-in"] {
            XCTAssertTrue(app.el(id).exists, "Files has no \(id)")
        }
        XCTAssertFalse(app.el("class-file-Guide.pdf").exists, "Study's own file stands among his")
        tableShot("class-pages-pad-files-dark")
        app.el("class-pick-image").tap()
        XCTAssertTrue(app.el("class-file-Mock paper.pdf").waitForNonExistence(timeout: 5), "Pictures kept a PDF")
        XCTAssertTrue(app.el("class-file-Flame test.png").exists, "Pictures lost the picture")
        app.el("class-browse").tap()
        XCTAssertTrue(app.el("file-Papers").waitForExistence(timeout: 10), "Browse folders didn't open the class's folder")
    }

    func testCompactAndLight() {
        open("Notebooks", ["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot("class-pages-pad-notebooks-compact")
        app.terminate()
        open("Notebooks")
        tableShot("class-pages-pad-notebooks-light")
    }

    func testNarrow() {
        XCUIDevice.shared.orientation = .portrait
        open("Notebooks", ["-NexusTestDark"])
        tableShot("class-pages-pad-portrait-dark")
        // (how much room there is depends on the sidebar: the column stands, or waits behind its button)
        if app.el("class-choose").exists {
            app.el("class-choose").tap()
            XCTAssertTrue(app.el("class-pick-loose").waitForExistence(timeout: 5), "the button didn't bring up the choices")
            tableShot("class-pages-pad-portrait-choices")
            app.el("class-pick-loose").tap()
        } else {
            app.el("class-pick-loose").tap()
        }
        XCTAssertTrue(app.el("page-Loose page").waitForExistence(timeout: 5), "picking Loose pages didn't show it")
    }
}

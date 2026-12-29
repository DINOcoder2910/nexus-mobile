// covers: Sources/Shell/{ClassHome,ClassBand,ClassSide,ClassNotesPart,SubjectPage,SubjectNav}.swift, NC/{ClassCourse,ClassAhead}.swift
import XCTest

/// A class's Home as redrawn on the iPad (Dec 28 2026): one bar with its parts, the band with where the course is and every unit, what
/// to do next at the left and what is coming at the right, which comes over the page from a button on a narrow iPad. On sample data.
/// ClassHomePhoneTests is its iPhone twin. Screenshots "class-home-pad-…".
final class ClassHomeTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    private func open(_ more: [String] = []) {
        app.launchForTables(more)
        XCTAssertTrue(app.goStraight(to: "subject?class=chemistry-hl", until: app.el("home-tools")), "Chemistry HL's Home didn't open")
        XCTAssertTrue(app.el("band-on").waitForExistence(timeout: 15), "the band doesn't say where the course is")
        XCTAssertTrue(app.el("subject-next").waitForExistence(timeout: 10), "no Next up")
        sleep(1)
    }

    func testBarBandAndColumns() {
        open(["-NexusTestDark"])
        for part in ["Home", "Notebooks", "Study", "Files"] { XCTAssertTrue(app.buttons[part].firstMatch.isHittable, "the bar has no \(part)") }
        for id in ["class-start", "ws-menu", "band-all-tools", "band-now"] { XCTAssertTrue(app.el(id).isHittable, "no \(id)") }
        XCTAssertTrue(app.el("band-on").label.contains("R3.2"), "the band: \(app.el("band-on").label)")
        XCTAssertTrue(app.el("unit-block-R3.2").label.contains("the unit you’re on"), "the ring's unit doesn't say so: \(app.el("unit-block-R3.2").label)")
        XCTAssertFalse(app.el("class-side-open").exists, "a button for a column that is there")
        let coming = app.el("coming-row")
        XCTAssertTrue(coming.waitForExistence(timeout: 10), "nothing is coming")
        XCTAssertGreaterThan(coming.frame.minX, app.el("subject-next").frame.maxX - 1, "Coming up isn't beside Next up")
        tableShot("class-home-pad-normal-dark")
        // a block opens Study
        app.el("unit-block-R1.1").tap()
        XCTAssertTrue(app.el("home-tools").waitForNonExistence(timeout: 10), "a unit didn't open Study")
        XCTAssertTrue(app.buttons["Study"].firstMatch.isSelected, "Study isn't the part shown")
    }

    func testLight() {
        open()
        tableShot("class-home-pad-normal-light")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot("class-home-pad-compact-dark")
    }

    func testNarrow() {
        XCUIDevice.shared.orientation = .portrait
        open(["-NexusTestDark"])
        tableShot("class-home-pad-portrait-dark")
        let side = app.el("class-side-open")
        // (with the sidebar folded a big iPad has room for both even upright)
        guard side.waitForExistence(timeout: 5) else {
            XCTAssertTrue(app.el("coming-row").exists, "neither the right column nor its button")
            return
        }
        XCTAssertFalse(app.el("coming-row").exists, "the right column is there as well as its button")
        side.tap()
        XCTAssertTrue(app.el("coming-row").waitForExistence(timeout: 8), "the button didn't bring what is coming")
        sleep(1)
        tableShot("class-home-pad-portrait-dark-side")
        // (with the sidebar out an upright 11-inch iPad has no room beside it: it takes the page on purpose, and its button closes it)
        side.tap()
        XCTAssertTrue(app.el("coming-row").waitForNonExistence(timeout: 8), "its button didn't close it")
        for name in ["ToggleSidebar", "Hide Sidebar"] {
            let b = app.buttons[name].firstMatch
            if b.exists && b.isHittable { b.tap(); break }
        }
        sleep(2)
        guard side.waitForExistence(timeout: 5) else { return }
        side.tap()
        XCTAssertTrue(app.el("coming-row").waitForExistence(timeout: 8), "the button didn't bring it with the sidebar away")
        sleep(1)
        app.el("subject-next").coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).tap()
        XCTAssertTrue(app.el("coming-row").waitForNonExistence(timeout: 8), "a tap beside it didn't close it")
    }

    func testToolsMenuAndNote() {
        open(["-NexusTestDark", "-NexusTestSlowToast"])
        app.el("band-all-tools").tap()
        XCTAssertTrue(app.el("shelf-find").waitForExistence(timeout: 10), "All tools didn't open")
        sleep(1)
        tableShot("class-home-pad-tools")
        app.el("class-tools-done").tap()
        XCTAssertTrue(app.el("shelf-find").waitForNonExistence(timeout: 8), "Done didn't close All tools")
        app.el("ws-menu").tap()
        for item in ["Add a task", "New note", "Learn", "Rename…"] { XCTAssertTrue(app.buttons[item].firstMatch.waitForExistence(timeout: 5), "⋯ has no \(item)") }
        sleep(1)
        tableShot("class-home-pad-menu")
        app.buttons["New note"].firstMatch.tap()
        let ask = app.alerts.firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 8), "New note didn't ask for a title")
        ask.textFields.firstMatch.tap()
        ask.textFields.firstMatch.typeText("Buffers")
        ask.buttons["Make it"].tap()
        let head = app.navigationBars.matching(NSPredicate(format: "identifier CONTAINS 'Buffers'")).firstMatch
        XCTAssertTrue(head.waitForExistence(timeout: 10), "the new note didn't open")
        sleep(1)
        tableShot("class-home-pad-note")
    }
}

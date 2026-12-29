// covers: Sources/Screens/{DropView,DropDesk,DropRow,DropSide,DropBand}.swift, Sources/Habits/SortIt.swift, Sources/Kit/Panes.swift, NC/{DropPlace,DropMap,PanesPlan}.swift
import XCTest

/// Drop as redrawn on the iPad (Dec 28 2026): the band, what is here now, and the picked file beside it with where it could go. On
/// Drop's sample (-NexusTestDrop). DropLayoutPhoneTests is its iPhone twin. Screenshots "drop-pad-…".
final class DropLayoutTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    private func item(_ name: String) -> XCUIElement { app.buttons["drop-item-\(name)"].firstMatch }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestDrop"] + more)
        app.openPlace("drop", "go-p-drop")
        XCTAssertTrue(item("IMG_0042.jpg").waitForExistence(timeout: 15), "Drop's files didn't show")
    }
    private func pick(_ name: String) {
        item(name).tap()
        XCTAssertTrue(app.staticTexts["detail-title"].firstMatch.waitForExistence(timeout: 8), "a tap didn't pick \(name)")
        XCTAssertEqual(app.staticTexts["detail-title"].firstMatch.label, name)
        sleep(1)
    }

    func testPickAndPlace() {
        open(["-NexusTestDark"])
        XCTAssertTrue(app.el("drop-here-now").label.contains("5"), "Here now doesn't count the files: \(app.el("drop-here-now").label)")
        tableShot("drop-pad-normal-dark")
        // a photo: its picture, no class in its name; New goes with the press and stays on the others
        let before = item("Redox notes.pdf").frame.minY
        pick("IMG_0042.jpg")
        XCTAssertGreaterThanOrEqual(app.el("drop-look").frame.minX, item("IMG_0042.jpg").frame.maxX, "the picked file isn't beside the list")
        XCTAssertEqual(item("Redox notes.pdf").frame.minY, before, accuracy: 2, "the list moved when a file was picked")
        XCTAssertFalse(app.buttons["drop-guess"].firstMatch.exists, "a name that says no class got a guess")
        XCTAssertTrue(app.buttons["drop-task-btn"].firstMatch.exists && app.buttons["drop-copy"].firstMatch.exists, "the photo's side lacks a new task or Copy")
        XCTAssertFalse(item("IMG_0042.jpg").label.contains("New"), "the pressed photo still says New")
        XCTAssertTrue(item("Redox notes.pdf").label.contains("New"), "the PDF nobody pressed lost its New")
        tableShot("drop-pad-normal-dark-picked")
        pick("Redox notes.pdf")
        tableShot("drop-pad-normal-dark-pdf")
        // a name that says a class: one press puts it there, the side closes, Undo brings both back
        pick("Physics data.csv")
        XCTAssertTrue(app.staticTexts["Physics HL"].firstMatch.exists, "the class its name says isn't there")
        tableShot("drop-pad-normal-dark-guess")
        app.buttons["drop-guess"].firstMatch.tap()
        XCTAssertTrue(item("Physics data.csv").waitForNonExistence(timeout: 8), "it is still in Drop")
        XCTAssertFalse(app.buttons["drop-delete"].firstMatch.exists, "the side stayed open on a file that went")
        app.buttons["toast-drop-undo"].firstMatch.tap()
        XCTAssertTrue(item("Physics data.csv").waitForExistence(timeout: 8), "Undo didn't bring it back")
        XCTAssertTrue(item("Physics data.csv").label.contains("From G14"), "back, it lost who sent it")
        XCTAssertTrue(app.buttons["drop-guess"].firstMatch.waitForExistence(timeout: 8), "Undo didn't pick it again")
        app.buttons["detail-close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["drop-delete"].firstMatch.waitForNonExistence(timeout: 8), "Close didn't close it")
    }

    func testDeleteAndUndo() {
        open()
        pick("IMG_0042.jpg")
        tableShot("drop-pad-normal-light-picked")
        app.buttons["drop-delete"].firstMatch.tap()
        XCTAssertTrue(item("IMG_0042.jpg").waitForNonExistence(timeout: 8), "Delete left it in Drop")
        let undo = app.buttons["toast-drop-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "Delete has no Undo")
        undo.tap()
        XCTAssertTrue(item("IMG_0042.jpg").waitForExistence(timeout: 8), "Undo didn't bring it back")
    }

    /// Claude is the made-up one here: a task "Worksheet"
    func testSortIt() {
        open(["-NexusTestDark", "-NexusClaudeDemo"])
        let sort = app.buttons["drop-sort-btn"].firstMatch
        XCTAssertTrue(sort.waitForExistence(timeout: 10), "a new picture has no Sort it")
        sort.tap()
        XCTAssertTrue(item("IMG_0042.jpg").waitForNonExistence(timeout: 8), "the picture is still in Drop")
        let undo = app.buttons["toast-drop-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 20), "nothing says where it went")
        tableShot("drop-pad-sorted")
        undo.tap()
        XCTAssertTrue(item("IMG_0042.jpg").waitForExistence(timeout: 10), "Undo didn't put it back in Drop")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        pick("Physics data.csv")
        tableShot("drop-pad-compact-dark-picked")
    }

    func testPortrait() {
        open(["-NexusTestDark"])
        pick("Redox notes.pdf")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssertTrue(app.buttons["drop-open"].firstMatch.waitForExistence(timeout: 8), "turning the iPad lost what he picked")
        tableShot("drop-pad-portrait-dark-picked")
    }
}

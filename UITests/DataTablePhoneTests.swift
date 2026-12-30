// covers: Sources/Common/DataTable/**, NC/{TableRules,TableViews,RoadmapTable}.swift, Sources/Ideas/IdeasView.swift, Sources/Study/LibraryView.swift, Sources/Recordings/RecordingsView.swift
import XCTest

/// The one table on the iPhone (DataTableTests' twin): the views as a strip, one button for the filter, the order and the groups.
/// Screenshots "table-phone-…".
final class DataTablePhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testRoadmap() {
        app.launchForTables(["-NexusTestIdeas", "-NexusTestRoadmap"])
        app.openPlace("ideas", "go-p-ideas")
        XCTAssertTrue(app.el("roadmap.line").waitForExistence(timeout: 15), "Ideas didn't open")
        shot("roadmap")
        app.openTableView()
        let area = app.buttons["table-view-area"].firstMatch
        XCTAssertTrue(area.exists, "no views in View")
        XCTAssertFalse(app.el("table-look").exists, "the iPhone has no table look")
        area.tap()
        app.buttons["table-sheet-done"].firstMatch.tap()
        XCTAssertTrue(app.el("table-group-area=~new").waitForExistence(timeout: 5), "By area doesn't start with the new ones")
        shot("roadmap-by-area")
    }

    func testFilterAndGroup() {
        app.launchForTables(["-NexusTestLibrary"])
        app.openPlace("research library", "go-p-library")
        let article = app.buttons["lib-paper-smith2021rates"].firstMatch, book = app.buttons["lib-paper-atkins2018physical"].firstMatch
        XCTAssertTrue(article.waitForExistence(timeout: 15) && book.exists, "the library doesn't list both papers")
        shot("library")
        app.addTableCondition("tags", "table-option-IA", phone: true, before: { self.shot("sheet") })
        XCTAssertTrue(book.waitForNonExistence(timeout: 5), "the filter kept the textbook")
        app.buttons["table-tools"].firstMatch.tap()
        let add = app.buttons["table-group-add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 8), "the sheet didn't open again")
        for _ in 0..<4 where !add.isHittable { app.swipeUp(velocity: .slow) }
        add.tap()
        app.pickInMenu("table-group-add-read")
        app.buttons["table-sheet-done"].firstMatch.tap()
        XCTAssertTrue(app.el("table-group-read=to read").waitForExistence(timeout: 8), "it isn't grouped by how far he read")
        shot("grouped")
        app.buttons["table-chip-off-0"].firstMatch.tap()
        XCTAssertTrue(book.waitForExistence(timeout: 5), "taking the condition off didn't bring the textbook back")
    }

    func testRecordingsDark() {
        app.launchForTables(["-NexusTestRecordings", "-NexusTestDark"])
        app.openPlace("recordings", "go-p-recordings")
        // its views stand behind the lines at the top (Dec 28's layout)
        XCTAssertTrue(app.buttons["table-open"].firstMatch.waitForExistence(timeout: 15), "Recordings has no View")
        shot("recordings-dark")
        app.openTableView()
        shot("recordings-view-dark")
    }

    private func shot(_ name: String) { tableShot("table-phone-" + name) }
}

// covers: Sources/Recordings/{RecordingsView,RecordingRow,RecordingPageParts,RecordingLine}.swift, Sources/Common/DataTable/**, Sources/Kit/Panes.swift, NC/{RecordingLayout,PanesPlan}.swift
import XCTest

/// Recordings as redrawn on the iPhone (Dec 28 2026): the list is the page, a recording is pushed over it with its small wave staying at
/// the top, To file first with Accept at the foot. RecordingsLayoutTests is its iPad twin. Screenshots "recs-phone-…".
final class RecordingsLayoutPhoneTests: XCTestCase {
    let app = XCUIApplication()
    private let lesson = "rec-row-Redox: writing half-equations"

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestRecordings", "-NexusTestFresh", UUID().uuidString] + more)
        app.openPlace("recordings", "go-p-recordings")
        XCTAssertTrue(app.buttons[lesson].firstMatch.waitForExistence(timeout: 15), "the seeded class isn't listed")
    }

    private func reviewAndFile(_ name: String) {
        XCTAssertFalse(app.el("rec-line").exists, "a recording opened by itself on the iPhone")
        tableShot("recs-phone-\(name)-list")
        app.buttons[lesson].firstMatch.tap()
        XCTAssertTrue(app.el("rec-line").waitForExistence(timeout: 15), "the class didn't open")
        XCTAssertTrue(app.buttons["rec-tab-file"].firstMatch.waitForExistence(timeout: 5) && app.buttons["rec-tab-file"].firstMatch.isSelected, "To file isn't the first tab")
        sleep(1)
        tableShot("recs-phone-\(name)-review")
        app.buttons["rec-accept"].firstMatch.tap()
        XCTAssertTrue(app.el("rec-filed").waitForExistence(timeout: 15), "nothing says where it was filed")
        sleep(1)
        tableShot("recs-phone-\(name)-filed")
    }

    func testDark() {
        open(["-NexusTestDark"])
        reviewAndFile("normal-dark")
        app.openRecTab("rec-tab-said")
        XCTAssertTrue(app.buttons["rec-para"].firstMatch.waitForExistence(timeout: 8), "no words")
        // the wave stays while the words go by
        app.swipeUp()
        XCTAssertTrue(app.el("rec-line").isHittable, "the wave scrolled away")
        tableShot("recs-phone-normal-dark-words")
    }

    func testLight() {
        open()
        reviewAndFile("normal-light")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        reviewAndFile("compact-dark")
    }
}

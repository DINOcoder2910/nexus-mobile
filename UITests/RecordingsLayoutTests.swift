// covers: Sources/Recordings/{RecordingsView,RecordingRow,RecordingPageParts,RecordingLine}.swift, Sources/Common/DataTable/**, Sources/Kit/Panes.swift, NC/{RecordingLayout,PanesPlan}.swift
import XCTest

/// Recordings as redrawn on the iPad (Dec 28 2026): the list by day, the one picked as the page beside it with its wave staying at the
/// top, what to file at the side of the words where there is room, and In short once filed. RecordingsLayoutPhoneTests is its iPhone
/// twin. Screenshots "recs-pad-…".
final class RecordingsLayoutTests: XCTestCase {
    let app = XCUIApplication()
    private let lesson = "rec-row-Redox: writing half-equations"
    private let meeting = "rec-row-Counsellor letter with Ms Rivera"

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestRecordings", "-NexusTestFresh", UUID().uuidString] + more)
        app.openPlace("recordings", "go-p-recordings")
        XCTAssertTrue(app.buttons[lesson].firstMatch.waitForExistence(timeout: 15), "the seeded class isn't listed")
    }
    private func pick(_ row: String) {
        app.buttons[row].firstMatch.tap()
        let lit = app.buttons.matching(NSPredicate(format: "identifier == %@ AND selected == true", row)).firstMatch
        XCTAssertTrue(lit.waitForExistence(timeout: 8), "\(row) isn't the picked one")
    }
    /// the sidebar put away, so the page has room for what to file beside the words
    private func widen() {
        let side = app.buttons.matching(identifier: "Sidebar").firstMatch
        if side.waitForExistence(timeout: 3) { side.tap(); sleep(1) }
    }

    func testReviewAndFiled() {
        open(["-NexusTestDark"])
        // the newest to review stands open without a tap
        XCTAssertTrue(app.el("rec-line").waitForExistence(timeout: 15), "nothing stands beside the list")
        XCTAssertTrue(app.buttons["rec-accept"].firstMatch.waitForExistence(timeout: 8), "the one open by itself isn't one to review")
        XCTAssertTrue(app.buttons[lesson].firstMatch.label.contains("Review"), "the row doesn't say what it needs: \(app.buttons[lesson].firstMatch.label)")
        tableShot("recs-pad-normal-dark-sidebar")
        pick(lesson)
        widen()
        sleep(1)
        if app.el("rec-side").exists {
            XCTAssertFalse(app.buttons["rec-tab-file"].firstMatch.exists, "To file is beside the words and a tab too")
            XCTAssertTrue(app.buttons["rec-para"].firstMatch.waitForExistence(timeout: 8), "the words aren't the opening tab")
        } else {
            XCTAssertTrue(app.buttons["rec-tab-file"].firstMatch.exists, "what to file is nowhere")
        }
        tableShot("recs-pad-normal-dark-review")
        pick(meeting)
        app.buttons["rec-accept"].firstMatch.tap()
        XCTAssertTrue(app.el("rec-filed").waitForExistence(timeout: 15), "nothing says where it was filed")
        XCTAssertFalse(app.el("rec-side").exists, "filed, its side is still there")
        XCTAssertTrue(app.buttons["rec-tab-file"].firstMatch.isSelected, "In short isn't the open tab")
        XCTAssertFalse(app.buttons[meeting].firstMatch.label.contains("Review"), "a filed one still asks for something")
        sleep(1)
        tableShot("recs-pad-normal-dark-filed")
    }

    func testLight() {
        open()
        pick(lesson)
        widen()
        tableShot("recs-pad-normal-light-review")
        app.buttons["rec-accept"].firstMatch.tap()
        XCTAssertTrue(app.el("rec-filed").waitForExistence(timeout: 15), "nothing says where it was filed")
        sleep(1)
        tableShot("recs-pad-normal-light-filed")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        pick(lesson)
        widen()
        tableShot("recs-pad-compact-dark-review")
        app.buttons["rec-accept"].firstMatch.tap()
        XCTAssertTrue(app.el("rec-filed").waitForExistence(timeout: 15), "nothing says where it was filed")
        sleep(1)
        tableShot("recs-pad-compact-dark-filed")
    }

    func testKindsAndUpright() {
        open(["-NexusTestDark"])
        widen()
        let meetings = app.buttons["Meetings"].firstMatch
        if meetings.waitForExistence(timeout: 5) {
            meetings.tap()
            XCTAssertTrue(app.buttons[lesson].firstMatch.waitForNonExistence(timeout: 5), "a class is among the meetings")
            XCTAssertTrue(app.buttons[meeting].firstMatch.exists, "the meeting went too")
            app.buttons["All"].firstMatch.tap()
            XCTAssertTrue(app.buttons[lesson].firstMatch.waitForExistence(timeout: 5), "All doesn't bring the class back")
        }
        pick(lesson)
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssertTrue(app.el("rec-line").exists, "turned upright, what he picked is gone")
        tableShot("recs-pad-upright")
        // where it lies over the list it can be put away
        let close = app.buttons["rec-close"].firstMatch
        if close.exists {
            close.tap()
            XCTAssertTrue(app.buttons[lesson].firstMatch.waitForExistence(timeout: 5), "Close doesn't bring the list back")
        }
    }
}

/// How the Recordings tests get about: Record is a menu in the bar, a tab may be behind More, and on the iPad three columns scroll on
/// their own, so a drag has to start in the right one.
extension XCUIApplication {
    enum RecColumn { case list, page }

    func startRecording(_ id: String) {
        let record = buttons["rec-record"].firstMatch
        XCTAssertTrue(record.waitForExistence(timeout: 15), "no Record in the bar")
        record.tap()
        let kind = buttons[id].firstMatch
        XCTAssertTrue(kind.waitForExistence(timeout: 5), "no \(id) under Record")
        kind.tap()
    }

    func openRecTab(_ id: String) {
        let tab = buttons[id].firstMatch, more = buttons["rec-tabs-more"].firstMatch
        for _ in 0..<3 {
            if tab.waitForExistence(timeout: 3) {
                tab.tap()
                sleep(1)
                if tab.exists && tab.isSelected { return }
            } else if more.exists {
                more.tap()
                XCTAssertTrue(tab.waitForExistence(timeout: 5), "\(id) isn't behind More either")
                // (a menu's row is there before the menu has grown, and has no point to press yet)
                sleep(1)
                tab.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).tap()
                sleep(1)
                return
            }
        }
        XCTFail("no \(id)")
    }

    /// where across the screen the columns' middles are, as shares of it
    private func recMiddles(_ c: RecColumn) -> [CGFloat] {
        let w = windows.firstMatch.frame.width
        let track = el("rec-track")
        guard w > 600, track.exists else { return [0.5] }
        let left = track.frame.minX
        if c == .list { return [max(0.05, (left - 160) / w)] }
        let side = el("rec-side")
        return side.exists ? [side.frame.midX / w, (left + 160) / w] : [(left + 160) / w]
    }

    /// (from above the Accept bar: on the iPhone it stands at 0.80 to 0.90, over the tab bar, and a drag begun on it moves nothing)
    private func recDrag(_ x: CGFloat, up: Bool) {
        let low = coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.76)), high = coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5))
        (up ? low : high).press(forDuration: 0.02, thenDragTo: up ? high : low, withVelocity: .slow, thenHoldForDuration: 0)
    }

    /// Scrolls until `e` can be pressed: each column down, then back up.
    func revealRec(_ e: XCUIElement, _ n: Int = 8, in c: RecColumn = .page) {
        for x in recMiddles(c) {
            for up in [true, false] {
                var tries = 0
                while !(e.exists && e.isHittable) && tries < n { recDrag(x, up: up); tries += 1 }
                if e.exists && e.isHittable { return }
            }
        }
    }

    func pullRecDown() { recMiddles(.page).forEach { recDrag($0, up: false) } }
}

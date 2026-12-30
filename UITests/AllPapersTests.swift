// covers: Sources/Study/AllPapersView.swift, NC/{AllPapers,AllPapersTable}.swift, Sources/Study/ExamsView.swift
import XCTest
import UIKit

/// All papers (Dec 7 2026, round 6) on the iPad (this class) and the iPhone (AllPapersPhoneTests), with Chemistry HL's question
/// bank as the laptop leaves it (-NexusTestBank): Study › Exams has All papers, which lists every bank's papers, and a row opens
/// that paper in its subject's bank. On a core older than the laptop's (no allPapers yet) Exams has no row and the test says so
/// in its "all-papers-older-core" screenshot. "all-papers-…" / "phone-all-papers-…" screenshots are in ui-check's log.
class AllPapersTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func tap(_ id: String, _ why: String) {
        let e = el(id)
        XCTAssertTrue(e.waitForExistence(timeout: 15), why)
        e.tap()
    }

    /// Swipes the page's list (the last list on screen: the iPad's sidebar is the first) until the row is on screen.
    func reach(_ e: XCUIElement) -> Bool {
        var n = 0
        while !(e.exists && e.isHittable) && n < 12 {
            let lists = app.collectionViews.allElementsBoundByIndex
            let list = lists.last ?? app.collectionViews.firstMatch
            list.swipeUp(velocity: .slow)
            n += 1
        }
        return e.exists && e.isHittable
    }

    func testAllPapersFromExams() {
        app.launchArguments = ["-NexusTestBank"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
            more.tap()
        }
        tap("sidebar-Study", "no Study row")
        sleep(2)
        let exams = el("study-exams")
        XCTAssertTrue(exams.waitForExistence(timeout: 15), "Study has no Exams row")
        XCTAssertTrue(reach(exams), "Exams is off the screen")
        exams.tap()
        let all = el("exams-all-papers")
        XCTAssertTrue(el("exam-road").waitForExistence(timeout: 20), "Exams didn't open")
        // in the bar of a wide iPad, else under ⋯; it is read after the exams
        if !all.waitForExistence(timeout: 5) {
            sleep(3)
            app.buttons["exams-more"].firstMatch.tap()
            _ = all.waitForExistence(timeout: 5)
        }
        guard all.exists else {
            // this device's core is older than the laptop's: no allPapers, so no row
            shot("all-papers-older-core")
            return
        }
        shot("all-papers-exams")
        all.tap()
        // (one line on the iPhone, which opens to the rest)
        XCTAssertTrue(el(phone ? "line-about" : "all-papers-lede").waitForExistence(timeout: 15), "All papers didn't open")
        let row = el("all-papers-row")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "All papers lists no paper of Chemistry's bank")
        sleep(1)
        shot("all-papers")
        // the one table's views: Not started, and back to every paper by its subject
        let fresh = app.buttons["table-view-fresh"].firstMatch
        XCTAssertTrue(fresh.waitForExistence(timeout: 5), "All papers has no views")
        fresh.tap()
        XCTAssertFalse(el("table-group-place=now").waitForExistence(timeout: 2), "Not started still has Working on")
        shot("all-papers-not-started")
        app.buttons["table-view-subject"].firstMatch.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5), "By subject didn't bring the papers back")
        if !phone {
            app.tableLook("Table")
            XCTAssertTrue(el("table-head-questions").waitForExistence(timeout: 8), "the table look has no Questions column")
            shot("all-papers-table")
            app.tableLook("List")
            XCTAssertTrue(row.waitForExistence(timeout: 8), "List didn't come back")
        }
        XCTAssertTrue(reach(row), "the first paper is off the screen")
        row.tap()
        XCTAssertTrue(el("bank-paper-facts").waitForExistence(timeout: 20), "the row didn't open its paper in the bank")
        app.buttons["bank-more"].firstMatch.tap()
        XCTAssertTrue(el("bank-paper-make-test").waitForExistence(timeout: 10), "the bank didn't open at that paper")
        shot("all-papers-bank")
    }
}

final class AllPapersPhoneTests: AllPapersTests {
    override class var forPhone: Bool { true }
}

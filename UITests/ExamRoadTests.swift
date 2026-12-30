// covers: Sources/Study/{ExamPlacing,ExamsView,ExamsModel,ExamRoadView}.swift, NC/{ExamRoad,ExamsPage}.swift
import XCTest

/// Placing exams (Dec 22 2026, in Exams' side since Dec 28), on the iPad (this class) and the iPhone (ExamRoadPhoneTests): none set
/// (-NexusTestNoExams) asks to place them, a press on a day places the picked subject's exam and lights it on the road, Undo takes it
/// away, another day moves it. How the page looks is ExamsLayoutTests. "exam-road-…" / "phone-exam-road-…" screenshots.
class ExamRoadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    private func shot(_ name: String) { tableShot(phone ? "phone-" + name : name) }

    /// "road-day-…" for a day of next month.
    private func nextMonth(_ day: Int) -> String {
        let cal = Calendar(identifier: .gregorian)
        let next = cal.date(byAdding: .month, value: 1, to: Date()) ?? Date()
        let c = cal.dateComponents([.year, .month], from: next)
        return String(format: "road-day-%04d-%02d-%02d", c.year ?? 2027, c.month ?? 1, day)
    }

    /// The first paper in the calendar's list whose words hold these.
    private func paper(_ words: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'road-paper' AND label CONTAINS %@", words)).firstMatch
    }

    private func says(_ e: XCUIElement, _ words: String, _ no: String) {
        expectation(for: NSPredicate(format: "label CONTAINS %@", words), evaluatedWith: e)
        waitForExpectations(timeout: 15) { if $0 != nil { XCTFail(no) } }
    }

    func testPlacingAnExamByPressingItsDay() {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestNoExams", "-NexusTestLongToast"])
        let count = app.el("road-count")
        XCTAssertTrue(app.goStraight(to: "exams", until: count), "Exams has no road")
        says(count, "Place your exams", "none set: no Place your exams")
        XCTAssertFalse(app.buttons["road-exam"].firstMatch.exists, "a light with no exam set")
        shot("exam-road-none")

        // the iPad's side has the calendar by itself; on the iPhone it is a page
        if phone { app.buttons["exams-place"].firstMatch.tap() }
        XCTAssertTrue(paper("press its day").waitForExistence(timeout: 8), "no subject is ready to place")
        app.buttons["road-next"].firstMatch.tap()
        sleep(1)
        let day = app.buttons[nextMonth(15)].firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 5) && day.isHittable, "no 15th of next month in the calendar")
        shot("exam-road-calendar")
        day.tap()
        let undo = app.buttons["exam-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 15), "no Undo after a press on a day")
        says(day, "Paper 1", "the day doesn't name its exam")
        XCTAssertTrue(day.isHittable, "the calendar went to another month")
        XCTAssertTrue(paper("press its day").exists, "the next subject isn't ready")
        if !phone { XCTAssertTrue(app.buttons["road-exam"].firstMatch.waitForExistence(timeout: 5), "no light on the road") }
        shot("exam-road-one")

        // Undo takes it away again
        undo.tap()
        XCTAssertTrue(paper("Paper 1,").waitForNonExistence(timeout: 15), "Undo left the exam")

        // placed again, picked, and moved by another day: then it is the one at the side
        day.tap()
        let placed = paper("Paper 1,")
        XCTAssertTrue(placed.waitForExistence(timeout: 15), "the subject doesn't show its day")
        for _ in 0..<4 where !placed.isHittable { paper("no day yet").swipeUp(velocity: .slow) }
        placed.tap()
        XCTAssertTrue(app.buttons["road-add"].firstMatch.waitForExistence(timeout: 5), "a picked exam has no + Paper")
        let other = app.buttons[nextMonth(17)].firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 5) && other.isHittable, "no 17th of next month")
        other.tap()
        let when = app.staticTexts["exam-when"].firstMatch
        XCTAssertTrue(when.waitForExistence(timeout: 15), "a moved exam isn't at the side")
        XCTAssertTrue(when.label.contains(" 17 "), "it isn't on its new day: \(when.label)")
        shot("exam-road-moved")
        if phone { app.navigationBars.buttons.element(boundBy: 0).tap() }
        XCTAssertTrue(app.buttons["exam-row"].firstMatch.waitForExistence(timeout: 8), "the list has no row for it")
        XCTAssertEqual(app.buttons.matching(identifier: "exam-row").count, 1, "moved, it is there twice")
    }
}

final class ExamRoadPhoneTests: ExamRoadTests {
    override class var forPhone: Bool { true }
}

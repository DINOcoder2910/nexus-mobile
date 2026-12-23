// covers: Sources/Study/ExamRoadView.swift, NC/ExamRoad.swift, Sources/Study/ExamsView.swift
import XCTest

/// The road at the top of Exams (Dec 22 2026), on the iPad (this class) and the iPhone (ExamRoadPhoneTests): none set
/// (-NexusTestNoExams) asks to place them, a press on a day places the picked subject's exam and its row comes below, Undo takes it
/// away, another day moves it; every subject set (-NexusTestExams) in light and dark. "exam-road-…" / "phone-exam-road-…" screenshots.
class ExamRoadTests: XCTestCase {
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

    var papers: XCUIElementQuery { app.buttons.matching(identifier: "road-paper") }

    func openExams(_ args: [String]) {
        app.launchArguments = args + ["-NexusTestLongToast"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 5) { sample.tap() }
        XCTAssertTrue(app.goStraight(to: "exams", until: papers.firstMatch), "Exams has no road")
    }

    /// Swipes the page (the last list on screen: the iPad's sidebar is the first) until the element can be pressed.
    func reach(_ e: XCUIElement) -> Bool {
        var n = 0
        while !(e.exists && e.isHittable) && n < 10 {
            let list = app.collectionViews.allElementsBoundByIndex.last ?? app.collectionViews.firstMatch
            list.swipeUp(velocity: .slow)
            n += 1
        }
        return e.exists && e.isHittable
    }

    /// "road-day-…" for a day of next month.
    func nextMonth(_ day: Int) -> String {
        let cal = Calendar(identifier: .gregorian)
        let next = cal.date(byAdding: .month, value: 1, to: Date()) ?? Date()
        let c = cal.dateComponents([.year, .month], from: next)
        return String(format: "road-day-%04d-%02d-%02d", c.year ?? 2027, c.month ?? 1, day)
    }

    /// The first paper on the road whose words hold these.
    func paper(_ words: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'road-paper' AND label CONTAINS %@", words)).firstMatch
    }

    func testPlacingAnExamByPressingItsDay() {
        openExams(["-NexusTestNoExams"])
        XCTAssertTrue(app.staticTexts["Place your exams"].firstMatch.waitForExistence(timeout: 10), "none set: no Place your exams")
        XCTAssertTrue(paper("press its day").waitForExistence(timeout: 5), "no subject is ready to place")
        XCTAssertFalse(app.buttons["road-exam"].firstMatch.exists, "a light with no exam set")
        shot("exam-road-none")
        let before = papers.count

        if phone { app.buttons["road-next"].firstMatch.tap(); sleep(1) }
        let day = app.buttons[nextMonth(15)].firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 5), "no 15th of next month in the calendar")
        XCTAssertTrue(reach(day), "the 15th is off the screen")
        day.tap()
        let undo = app.buttons["exam-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 15), "no Undo after a press on a day")
        XCTAssertTrue(day.label.contains("Paper 1"), "the day doesn't name its exam: \(day.label)")
        XCTAssertTrue(day.isHittable, "the calendar went to another month")
        XCTAssertTrue(app.buttons["road-exam"].firstMatch.waitForExistence(timeout: 5), "no light on the road")
        XCTAssertEqual(papers.count, before, "one row a subject")
        sleep(1)
        shot("exam-road-one")

        // Undo takes it away again
        undo.tap()
        XCTAssertTrue(app.staticTexts["Place your exams"].firstMatch.waitForExistence(timeout: 15), "Undo left the exam")

        // placed again, picked, and moved by another day
        XCTAssertTrue(day.waitForExistence(timeout: 5), "the month went away")
        day.tap()
        let placed = paper("Paper 1 ·")
        XCTAssertTrue(placed.waitForExistence(timeout: 15), "the subject doesn't show its day")
        placed.tap()
        let other = app.buttons[nextMonth(17)].firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 5) && reach(other), "no 17th of next month")
        other.tap()
        let moved = NSPredicate(format: "label CONTAINS 'Paper 1'")
        expectation(for: moved, evaluatedWith: other)
        waitForExpectations(timeout: 15)
        XCTAssertFalse(day.label.contains("Paper 1"), "the exam is on both days")
        let row = app.descendants(matching: .any)["exam-row"].firstMatch
        XCTAssertTrue(reach(row), "no row under the road for the exam placed")
        shot("exam-road-row")
    }

    func testEverySubjectSet() {
        openExams(["-NexusTestExams"])
        let count = app.descendants(matching: .any)["road-count"].firstMatch
        XCTAssertTrue(count.waitForExistence(timeout: 10), "no days to the next exam")
        XCTAssertTrue(count.label.contains("40 days to"), "the count is wrong: \(count.label)")
        XCTAssertGreaterThan(app.buttons.matching(identifier: "road-exam").count, 1, "each exam's day has a light")
        shot("exam-road-set")
        // an exam picked shows its paper, its time and + Paper
        papers.firstMatch.tap()
        XCTAssertTrue(app.buttons["road-add"].firstMatch.waitForExistence(timeout: 5), "a picked exam has no + Paper")
        shot("exam-road-picked")
        let add = app.buttons["exam-add-paper"].firstMatch
        XCTAssertTrue(reach(add), "no + Paper under a subject's exam")
        shot("exam-road-below")
    }

    func testDark() {
        openExams(["-NexusTestExams", "-NexusTestDark"])
        XCTAssertTrue(app.buttons["road-exam"].firstMatch.waitForExistence(timeout: 10), "no light on the road")
        shot("exam-road-dark")
    }
}

final class ExamRoadPhoneTests: ExamRoadTests {
    override class var forPhone: Bool { true }
}

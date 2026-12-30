// covers: Sources/Study/{OwnCourseView,CourseGpa,CourseFactsCard,SyllabusView,SyllabusWork}.swift, Sources/Shell/GradesView.swift, Sources/Common/TestHooks+Syllabus.swift, NC/CourseMarks.swift, NC/SyllabusForm.swift
import XCTest

/// A course made from its syllabus, on made-up courses (`-NexusTestSyllabus`): its page's facts, its Grades (a mark added with Undo, a
/// what-if, the GPA), and a new course read from a picked PDF by the check's own Claude, checked, made and undone. Screenshots are
/// "course-…" (iPad) and "phone-course-…" (iPhone, OwnCoursePhoneTests).
class OwnCourseTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func launch(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestSyllabus", "-NexusTestPickFile", "-NexusTestLongToast"] + more
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-course-" : "course-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func press(_ id: String, _ what: String, timeout: TimeInterval = 12) {
        let e = el(id)
        XCTAssertTrue(e.waitForExistence(timeout: timeout), "no \(what)")
        for _ in 0..<10 where !e.isHittable { usleep(300_000) }
        e.tap()
    }

    /// scrolls with short held drags at the page's edge until the element is well inside the screen
    /// (`x`: where on the page the finger goes; a class page on the iPad has two columns that scroll on their own)
    func reveal(_ e: XCUIElement, x at: Double? = nil) {
        for _ in 0..<16 {
            if e.exists && e.isHittable && e.frame.midY < app.frame.height * 0.7 && e.frame.minY > app.frame.height * 0.2 { return }
            let up = !e.exists || e.frame.midY > app.frame.height * 0.5
            let x = at ?? (phone ? 0.02 : 0.99)
            app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: up ? 0.7 : 0.4))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: up ? 0.4 : 0.7)))
            usleep(500_000)
        }
    }

    func waits(_ e: XCUIElement, _ words: String, _ why: String) {
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: NSPredicate(format: "label CONTAINS %@", words), evaluatedWith: e)], timeout: 25), .completed, "\(why): \(e.exists ? e.label : "not there")")
    }

    /// a place from Go anywhere, by what is typed and its row there
    func go(_ words: String, _ row: String) {
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 30), "no Go tab")
            tab.tap(); usleep(400_000); tab.tap()
            press("launch-search", "Find on Go")
        } else {
            press("go-anywhere", "Go anywhere button over the sidebar", timeout: 30)
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the box didn't open")
        field.tap()
        field.typeText(words)
        press(row, "\(words) in the box")
    }

    func testTheGrades() { grades() }
    func testTheGradesDark() { grades(dark: true) }

    func grades(dark: Bool = false) {
        launch(dark ? ["-NexusTestDark"] : [])
        go("Calculus II grades", "go-t-calculus-ii-grades")
        let so = el("own-so-far")
        waits(so, "B+", "the letter so far")
        XCTAssertTrue(so.label.contains("88.6%"), "the grade so far: \(so.label)")
        XCTAssertFalse(el("problem").exists, "a problem is shown: \(el("problem").label)")
        shot(dark ? "grades-dark" : "grades")
        if dark { return }

        // Homework 5 is ticked off and waits for its mark
        XCTAssertTrue(el("own-need").exists, "what each letter needs")
        let wait = app.buttons["own-wait"].firstMatch
        reveal(wait)
        XCTAssertTrue(wait.exists && wait.label.contains("Homework 5"), "the done homework waits for its mark")
        shot("marks")
        wait.tap()
        let score = app.textFields["own-wait-line-score"].firstMatch
        XCTAssertTrue(score.waitForExistence(timeout: 10), "its line")
        score.tap(); score.typeText("20")
        let out = app.textFields["own-wait-line-max"].firstMatch
        out.tap(); out.typeText("20")
        press("own-wait-line-go", "Save")
        let marks = app.buttons.matching(identifier: "own-mark")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: NSPredicate(format: "count == 6"), evaluatedWith: marks)], timeout: 25), .completed, "the mark joins the list: \(marks.count)")
        press("toast-undo-action", "Undo")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: NSPredicate(format: "count == 5"), evaluatedWith: marks)], timeout: 25), .completed, "Undo takes it off: \(marks.count)")

        // what if the final came to 97
        let final = app.textFields["own-if-Final exam"].firstMatch
        reveal(final)
        final.tap(); final.typeText("97\n")
        waits(el("own-then"), "A- 91.1%", "what it would come to")
        shot("what-if")

        // the GPA: this course, the other one and the term he typed
        let all = el("gpa-overall")
        reveal(all)
        XCTAssertTrue(all.label.contains("3.73") && all.label.contains("19 credits"), "the GPA: \(all.label)")
        press("gpa-points", "Points per letter")
        XCTAssertTrue(app.textFields["gpa-letter-A+"].firstMatch.waitForExistence(timeout: 10), "a letter's points")
        shot("gpa")
    }

    func testTheCoursePage() { coursePage() }
    func testTheCoursePageDark() { coursePage(dark: true) }

    func coursePage(dark: Bool = false) {
        launch(dark ? ["-NexusTestDark"] : [])
        let column: Double? = phone ? nil : 0.45
        go("Calculus II", "go-s-calculus-ii")
        let line = el("course-line")
        XCTAssertTrue(line.waitForExistence(timeout: 20), "what the syllabus said")
        reveal(line, x: column)
        if dark { shot("page-dark"); return }
        XCTAssertTrue(line.label.contains("Mon, Wed, Fri 09:30–10:20"), "the class times first: \(line.label)")
        let rules = el("course-rules")
        reveal(rules, x: column)
        rules.tap()
        XCTAssertTrue(el("course-rule").waitForExistence(timeout: 10), "the rules to read")
        XCTAssertTrue(el("course-syllabus").exists, "the syllabus itself")
        shot("page")
    }

    func testACourseFromItsSyllabus() { fromSyllabus() }
    func testASyllabusDark() { fromSyllabus(dark: true) }

    func fromSyllabus(dark: Bool = false) {
        launch(dark ? ["-NexusTestDark"] : [])
        go("From a syllabus", "go-p-syllabus")
        XCTAssertTrue(el("syllabus-pick").waitForExistence(timeout: 12), "the way in")
        if dark { shot("syllabus-dark") }
        press("syllabus-pick", "Choose the syllabus")
        let lede = el("syllabus-lede")
        XCTAssertTrue(lede.waitForExistence(timeout: 30), "the review")
        XCTAssertTrue(lede.label.contains("3 things to look at"), "weights, a day with no year, one with no day: \(lede.label)")
        XCTAssertTrue(app.textFields["syllabus-code"].firstMatch.exists, "its code")
        shot(dark ? "review-dark" : "review")
        if dark {
            reveal(app.buttons.matching(identifier: "syllabus-row-deadlines").firstMatch)
            shot("review-dark-lower")
            return
        }
        let part = app.buttons.matching(identifier: "syllabus-row-categories").element(boundBy: 1)
        reveal(part)
        part.tap()
        let weight = app.textFields["syllabus-f-weight"].firstMatch
        XCTAssertTrue(weight.waitForExistence(timeout: 10), "a part's boxes")
        reveal(weight)
        weight.tap()
        weight.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "20\n")
        XCTAssertTrue(el("syllabus-weights").waitForNonExistence(timeout: 10), "at 100 the line goes")
        shot("review-changed")
        press("syllabus-make", "Make the course")
        XCTAssertTrue(el("toast-undo-action").waitForExistence(timeout: 30), "made, with Undo")
        XCTAssertTrue(app.staticTexts["Made Linear Systems: 2 deadlines and 1 exam in your tasks"].firstMatch.exists, "what was made")
        shot("made")
        press("toast-undo-action", "Undo")
        XCTAssertTrue(lede.waitForExistence(timeout: 30), "Undo brings the page back as it was")
    }
}

final class OwnCoursePhoneTests: OwnCourseTests {
    override class var forPhone: Bool { true }
}

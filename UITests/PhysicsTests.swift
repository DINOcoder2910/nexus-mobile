// covers: Sources/Study/{PhysicsPaper1,StudyPage,StudyLibrary,BookletPane,BankQuestionView}.swift, Sources/Common/TestHooks.swift, NC/SharedBackend.swift, @rustcore
import XCTest

/// Physics Paper 1 on the iPad (Dec 2 2026), as the laptop's Study › Physics › Paper 1: the page (the 1A mock,
/// 1B, the units to drill), a drill marked as you answer with the data booklet beside it, a timed 1A mock handed in and its
/// wrong ones gone through, and the 1B list. `-NexusTestPhysics` gives Physics HL with a textbook of keyed MCQs (TestHooks.physicsPaper1).
/// The screenshots ("pad-physics-…") are printed in the ui-check log. Skips itself on the iPhone; PhysicsPhoneTests is its twin.
final class PhysicsTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// Taps a row of a list by its identifier, scrolling the list until it can be tapped (BankTests' way).
    func tap(_ id: String, _ why: String, in list: XCUIElement? = nil) {
        if app.studyTap(id) { return }
        let e = el(id)
        _ = e.waitForExistence(timeout: 8)
        let l = list ?? app.collectionViews.firstMatch
        var downs = 0
        for _ in 0..<14 {
            if e.exists && e.isHittable { break }
            if e.exists {
                if e.frame.midY < l.frame.midY { l.swipeDown() } else { l.swipeUp() }
            } else if downs < 4 {
                l.swipeDown(); downs += 1
            } else {
                l.swipeUp()
            }
            sleep(1)
        }
        XCTAssertTrue(e.waitForExistence(timeout: 5), why)
        e.tap()
    }

    /// Taps a control on a drill or mock page (a scroll view, not a list), scrolling down until it can be tapped.
    func press(_ id: String, _ why: String) {
        var e = el(id)
        if !e.waitForExistence(timeout: 10) { e = app.buttons[id].firstMatch }
        XCTAssertTrue(e.waitForExistence(timeout: 5), why)
        var tries = 0
        while !e.isHittable && tries < 4 { app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch.swipeUp(velocity: .slow); sleep(1); tries += 1 }
        e.tap()
    }

    func testPaper1OnTheIPad() {
        app.launchArguments = ["-NexusTestPhysics"]
        app.launch()
        // a cold simulator can drop the first tap (docs/ci-lessons.md, Nov 22)
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        tap("sidebar-Study", "no Study row")
        sleep(2)
        tap("study-page-physics-hl", "no Study page row for Physics HL", in: app.collectionViews.element(boundBy: 1))
        tap("study-physics", "no Paper 1 on Physics' Study page", in: app.collectionViews.firstMatch)

        // the page: the mock, 1B and the units (Mistakes and Mastery: OneMistakesTests)
        XCTAssertTrue(el("physics-lede").waitForExistence(timeout: 15), "Paper 1 didn't open")
        XCTAssertTrue(el("physics-unit-A.1").waitForExistence(timeout: 5), "no A.1 to drill")
        sleep(2)
        shot("pad-physics-home")

        // a drill of A.1: marked at once, the book's answer and the data booklet a tap away
        tap("physics-unit-A.1", "no A.1 row")
        let drill = el("physics-drill")
        XCTAssertTrue(drill.waitForExistence(timeout: 5) && drill.isEnabled, "Drill isn't on after picking A.1")
        drill.tap()
        XCTAssertTrue(el("physics-question").waitForExistence(timeout: 15), "the drill shows no question")
        sleep(3)
        shot("pad-physics-drill")
        press("physics-opt-A", "no option A")
        XCTAssertTrue(el("physics-result").waitForExistence(timeout: 10), "the answer wasn't marked")
        if el("physics-result").label.hasPrefix("Not") {
            XCTAssertTrue(el("why-careless").waitForExistence(timeout: 5), "a wrong answer doesn't ask why it lost the mark")
        }
        sleep(1)
        shot("pad-physics-drill-marked")
        press("physics-booklet", "no Data booklet button")
        XCTAssertTrue(el("bq-booklet-pane").waitForExistence(timeout: 10), "the data booklet didn't open")
        sleep(2)
        shot("pad-physics-booklet")
        app.buttons["Close the booklet"].firstMatch.tap()
        sleep(1)
        // the rest of the drill, then its score
        for _ in 0..<4 {
            if el("physics-drill-end").exists { break }
            if el("physics-next").exists { press("physics-next", "no Next"); sleep(1); continue }
            press("physics-opt-B", "no option B")
            XCTAssertTrue(el("physics-result").waitForExistence(timeout: 10), "an answer wasn't marked")
        }
        if !el("physics-drill-end").exists && el("physics-next").exists { press("physics-next", "no See the score") }
        XCTAssertTrue(el("physics-drill-end").waitForExistence(timeout: 10), "the drill has no end score")
        sleep(1)
        shot("pad-physics-drill-end")
        app.buttons["Back to Paper 1"].firstMatch.tap()
        XCTAssertTrue(el("physics-lede").waitForExistence(timeout: 10), "not back on Paper 1")
        sleep(2)
        shot("pad-physics-home-after")

        // a 1A mock: the clock, the grid, a flag; hand in, the score by unit, then the wrong ones one by one
        tap("physics-mock", "no Start the mock")
        XCTAssertTrue(el("physics-clock").waitForExistence(timeout: 15), "the mock has no clock")
        press("physics-opt-A", "no option A in the mock")
        press("physics-flag", "no Flag")
        press("physics-mock-next", "no Next in the mock")
        sleep(2)
        shot("pad-physics-mock")
        press("physics-handin", "no Hand in")
        XCTAssertTrue(el("physics-score").waitForExistence(timeout: 15), "the mock wasn't marked")
        sleep(1)
        shot("pad-physics-mock-score")
        press("physics-review-start", "no Go through the wrong ones")
        XCTAssertTrue(el("physics-review").waitForExistence(timeout: 10), "no wrong one to go through")
        sleep(2)
        shot("pad-physics-mock-review")
        let back = app.navigationBars.buttons["Paper 1"].firstMatch
        if back.exists { back.tap() } else { app.navigationBars.buttons.element(boundBy: 0).tap() }
        XCTAssertTrue(el("physics-lede").waitForExistence(timeout: 10), "not back on Paper 1 after the mock")

        // 1B: the data-based questions by unit
        tap("physics-1b", "no 1B practice")
        XCTAssertTrue(el("physics-1b-q").waitForExistence(timeout: 15), "no 1B question listed")
        sleep(1)
        shot("pad-physics-1b")
    }
}

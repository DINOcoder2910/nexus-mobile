// covers: Sources/Study/Maths/**, Sources/Study/Tests/**, Sources/Study/StudyPage.swift, Sources/Common/RunningNow.swift, Sources/Study/BookletPane.swift, Sources/Study/BankQuestionView.swift, NC/SharedBackend.swift
import XCTest

/// Maths' practice papers and the no-calculator drill on the iPad (Dec 2 2026), as on the laptop: Study › Practice papers for Math AA
/// HL (a paper made from the bank, sat against the clock with the formula booklet beside it, finished, marked beside the markscheme,
/// its score by topic), a question that lost marks back to redo, and a drill round. `-NexusTestMaths` gives the bank one past
/// Paper 1 and a paper marked five days ago (TestHooks.mathsPrep). The screenshots ("pad-maths-…") are printed in the ui-check log.
/// Skips itself on the iPhone.
final class MathsPrepTests: XCTestCase {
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

    /// Taps what has this identifier, scrolling the list it is in until it can be tapped (BankTests.tap).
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

    func back() {
        let b = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(b.waitForExistence(timeout: 5), "no Back button")
        b.tap()
        sleep(1)
    }

    func launch() {
        app.launchArguments = ["-NexusTestMaths"]
        app.launch()
        // a cold simulator can drop the first tap (docs/ci-lessons.md, Nov 22)
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
    }

    func testPracticePapersAndTheDrillOnTheIPad() {
        launch()
        tap("sidebar-Study", "no Study row")
        sleep(2)
        tap("study-page-math-aa-hl", "no Study page row for Math AA HL", in: app.collectionViews.element(boundBy: 1))
        tap("tool-maths-papers", "no Practice papers on Math AA HL's Study page", in: app.collectionViews.firstMatch)
        XCTAssertTrue(el("mp-lede").waitForExistence(timeout: 10), "Practice papers didn't open")
        sleep(2)
        shot("pad-maths-papers")
        // the paper marked five days ago: question 3 lost marks, so it is back to redo; by topic shows what was marked
        XCTAssertTrue(el("mp-redo-q").waitForExistence(timeout: 5) || { app.collectionViews.firstMatch.swipeUp(); return el("mp-redo-q").waitForExistence(timeout: 5) }(),
                      "question 3 isn't back to redo")
        app.collectionViews.firstMatch.swipeUp()
        sleep(1)
        XCTAssertTrue(el("mp-res-3").waitForExistence(timeout: 5), "no By unit row for Geometry and trig")
        shot("pad-maths-papers-below")
        // redo question 3 against the markscheme first: a new paper may ask it again and, marked short today, it would wait
        // three more days (PR #88's run)
        tap("mp-redo-q", "no question to redo")
        XCTAssertTrue(el("mp-redo-title").waitForExistence(timeout: 10), "the redo didn't open")
        tap("mp-redo-ms", "no Markscheme on the redo")
        XCTAssertTrue(el("mp-ms-pane").waitForExistence(timeout: 8), "no markscheme on the redo")
        sleep(2)
        shot("pad-maths-redo")
        tap("mp-redo-m-5", "no 5 marks on the redo")
        tap("mp-redo-save", "no Save on the redo")
        sleep(2)
        // full marks: off the list, and no other is ready, so back on Practice papers. Its list is still scrolled down, so
        // the lede is out of the tree: the toolbar's drill button says which screen this is (PR #88's run)
        if !el("mp-drill").waitForExistence(timeout: 6) { back() }
        XCTAssertTrue(el("mp-drill").waitForExistence(timeout: 10), "not back on Practice papers after the redo")
        app.collectionViews.firstMatch.swipeDown(velocity: .fast)
        app.collectionViews.firstMatch.swipeDown(velocity: .fast)
        sleep(1)

        // make a test: Paper 1 (no calculator) questions, as many as are free (up to five), then the clock
        tap("mp-make", "no Make a test")
        XCTAssertTrue(el("tm-make").waitForExistence(timeout: 10), "the Make a test sheet didn't open")
        // (train 18 run 4: a slow simulator hadn't counted the free questions after 10 s; the count reads them from the files)
        if !el("tm-kind-1").waitForExistence(timeout: 20) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(el("tm-kind-1").waitForExistence(timeout: 20), "Make a test has no Paper 1 (no calculator) count")
        shot("pad-maths-test-maker")
        el("tm-make").tap()
        XCTAssertTrue(el("mp-start").waitForExistence(timeout: 10), "the new paper didn't open at its start")
        sleep(1)
        shot("pad-maths-paper-intro")
        tap("mp-start", "no Start the clock")
        XCTAssertTrue(el("mp-clock").waitForExistence(timeout: 10), "no clock once started")
        XCTAssertTrue(el("mp-rail").waitForExistence(timeout: 5), "no questions down the side")
        XCTAssertTrue(el("mp-pdf").waitForExistence(timeout: 10) || el("mp-clip").exists, "no picture of the first question")
        sleep(2)
        shot("pad-maths-paper-sitting")
        // the formula booklet beside the question (D)
        tap("mp-booklet", "no Formula booklet")
        XCTAssertTrue(el("bq-booklet-pane").waitForExistence(timeout: 8), "the formula booklet didn't open beside the question")
        sleep(2)
        shot("pad-maths-paper-booklet")
        tap("mp-booklet", "no Hide the formula booklet")
        // pause and go on
        tap("mp-pause", "no Pause")
        sleep(1)
        XCTAssertEqual(el("mp-clock").value as? String, "paused", "the clock didn't pause")
        tap("mp-pause", "no Go on")
        sleep(1)

        // finish, then mark each question beside its markscheme
        tap("mp-finish", "no Finish")
        // the alert's own Finish, not the toolbar's behind it (the alert's buttons can match twice: firstMatch)
        let finish = app.alerts.firstMatch.buttons["Finish"].firstMatch
        XCTAssertTrue(finish.waitForExistence(timeout: 5), "Finish didn't ask first")
        finish.tap()
        XCTAssertTrue(el("mp-markbox").waitForExistence(timeout: 10), "no marks to give once finished")
        XCTAssertTrue(el("mp-ms-pane").waitForExistence(timeout: 5), "no markscheme beside the question")
        sleep(3)
        shot("pad-maths-paper-marking")
        let n = app.descendants(matching: .any).matching(identifier: "mp-rq").count
        XCTAssertGreaterThan(n, 2, "the paper has too few questions")
        for k in 0..<n {
            tap(k == 0 ? "mp-m-4" : "mp-m-3", "no mark buttons on question \(k + 1)")
            sleep(1)
            if k == 1 {
                // a question below full marks asks why, kept on the bank's mark
                if el("why-careless").waitForExistence(timeout: 5) {
                    el("why-careless").tap()
                    sleep(1)
                    shot("pad-maths-why")
                }
            }
            if k < n - 1 { tap("mp-next", "no next question") }
        }
        XCTAssertTrue(el("mp-results-paper").waitForExistence(timeout: 10), "no score once every question is marked")
        sleep(1)
        let up = app.scrollViews.element(boundBy: 1)
        if up.exists { up.swipeDown(velocity: .fast) }
        sleep(1)
        shot("pad-maths-paper-results")

        // back on Practice papers: the paper is marked, its lost marks waiting three days under To redo
        back()
        XCTAssertTrue(el("mp-drill").waitForExistence(timeout: 10), "not back on Practice papers")
        sleep(2)
        shot("pad-maths-papers-after")

        // the drill: a round, answered by tapping, stopped, its score
        XCTAssertTrue(el("mp-drill").waitForExistence(timeout: 10), "no No-calculator drill on Practice papers")
        el("mp-drill").tap()
        XCTAssertTrue(el("dr-start").waitForExistence(timeout: 10), "the drill didn't open")
        sleep(1)
        shot("pad-maths-drill-start")
        tap("dr-start", "no Start a 3-minute round")
        XCTAssertTrue(el("dr-ask").waitForExistence(timeout: 10), "no question in the round")
        sleep(1)
        shot("pad-maths-drill-question")
        for _ in 0..<4 {
            let a = el("dr-a-0")
            if a.waitForExistence(timeout: 5) { a.tap() }
            sleep(2)
        }
        // the round lives on while you look elsewhere: the sidebar's Running now row (when the sidebar shows), and the drill
        // takes the same round back instead of a new one (Dec 5 2026)
        if el("running-now").waitForExistence(timeout: 5) { shot("pad-running-now") }
        back()
        XCTAssertTrue(el("mp-drill").waitForExistence(timeout: 10), "not back on Practice papers from the round")
        el("mp-drill").tap()
        XCTAssertTrue(el("dr-ask").waitForExistence(timeout: 10), "the round going didn't come back")
        XCTAssertFalse(el("dr-start").exists, "a new round instead of the one going")
        tap("dr-stop", "no Stop")
        // the round's section carries "dr-done", which its texts take over (the score's own "dr-score" doesn't show; PR #88's run)
        XCTAssertTrue(el("dr-done").waitForExistence(timeout: 10), "no score after the round")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "^[0-9]+/[0-9]+$")).firstMatch.exists, "no right/asked score")
        sleep(1)
        shot("pad-maths-drill-done")
    }
}

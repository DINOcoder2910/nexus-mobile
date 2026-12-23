// covers: Sources/Study/{ChemPaper1View,StudyPage,BankQuestionCard,BankQuestionView,BookletPane}.swift, Sources/Common/TestHooks.swift, NC/SharedBackend.swift, @rustcore
import XCTest

/// Chemistry's Paper 1 practice on the iPad (Dec 2 2026), as on the laptop: Study › Paper 1 (the sets, the units in play), a 1A set
/// marked as you answer (a paper with its markscheme's key, and a quiz with none, whose answer you tap in from its markscheme), the
/// score, then a full timed paper whose 1B parts you mark at the end. `-NexusTestPaper1` gives the papers (TestHooks.paper1). The
/// screenshots ("pad-paper1-…") are printed in the ui-check log. Skips itself on the iPhone.
final class Paper1Tests: XCTestCase {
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

    /// What the app noted of its calls to the backend (NavTrace), printed when an answer isn't marked
    func trace(_ at: String) {
        let t = el("nav-trace")
        print("UISTEP trace \(at): " + (t.exists ? t.label : "(none)"))
    }

    /// Study's units, below the subject's tools (StudyShelf.swift)
    func reachUnits(timeout: TimeInterval = 10) -> Bool { reachRow("study-theme-R1", timeout: timeout) }

    /// A row of the Study page, which opens with the subject's tools: wait for the page, then swipe its list (down the page
    /// first, then back up) until the row is on screen (a list only builds the rows near the screen)
    func reachRow(_ id: String, timeout: TimeInterval = 10) -> Bool {
        let row = el(id)
        let shelf = el("shelf-learn")
        let start = Date()
        // the Learn group can sit below the screen's edge (Start studying is a tall row): the page's first row says it is there too
        let top = el("start-studying")
        while !row.exists && !shelf.exists && Date().timeIntervalSince(start) < timeout {
            if top.exists && Date().timeIntervalSince(start) > 6 { break }
            sleep(1)
        }
        var index: Int?
        var n = 0
        while !(row.exists && row.isHittable) && n < 14 {
            if index == nil {
                let probe = shelf.exists ? shelf : row.exists ? row : top
                if probe.exists {
                    let p = CGPoint(x: probe.frame.midX, y: probe.frame.midY)
                    index = app.collectionViews.allElementsBoundByIndex.lastIndex { $0.frame.contains(p) }
                }
            }
            let list = index.map { app.collectionViews.element(boundBy: $0) } ?? app.collectionViews.firstMatch
            if row.exists {
                if row.frame.midY < list.frame.midY { list.swipeDown() } else { list.swipeUp() }
            } else if n < 6 {
                list.swipeUp()
            } else {
                list.swipeDown()
            }
            sleep(1)
            n += 1
        }
        return row.waitForExistence(timeout: 2)
    }

    /// Taps what has this identifier, scrolling the list it is in until it can be tapped (BankTests.tap).
    func tap(_ id: String, _ why: String, in list: XCUIElement? = nil) {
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

    func launch() {
        app.launchArguments = ["-NexusTestPaper1", "-NexusTestNavTrace"]
        app.launch()
        // a cold simulator can drop the first tap (docs/ci-lessons.md, Nov 22)
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
    }

    func openPaper1() {
        tap("sidebar-Study", "no Study row")
        sleep(2)
        tap("study-page-chemistry-hl", "no Study page row for Chemistry HL", in: app.collectionViews.element(boundBy: 1))
        XCTAssertTrue(reachUnits(timeout: 10), "no units on the Study page")
        tap("study-paper1", "no Paper 1 under Tools on Chemistry's Study page", in: app.collectionViews.firstMatch)
        XCTAssertTrue(el("p1-lede").waitForExistence(timeout: 10), "Paper 1 didn't open")
    }

    func testPaper1SetMarkedAsYouGoThenATimedPaper() {
        launch()
        openPaper1()
        // 7 multiple choice in play: R1.3 (not taught yet) is out; the 1B question's two parts are one question
        let lede = el("p1-lede").label
        XCTAssertTrue(lede.contains("7 multiple-choice questions") && lede.contains("1 data-based question"), "the counts: \(lede)")
        sleep(1)
        shot("pad-paper1-home")

        // a 1A set: B every time. The May paper's key is read off its markscheme (1 is B; 2, 3 and 5 aren't); the quiz has no key,
        // so its answer is tapped in (B), and the pick is marked by it
        tap("p1-1a-10", "no 1A set of 10", in: app.collectionViews.firstMatch)
        XCTAssertTrue(el("p1-picture").waitForExistence(timeout: 10), "the set didn't start")
        var shotWrong = false, shotNoKey = false
        for i in 0..<7 {
            let opt = el("p1-opt-B")
            XCTAssertTrue(opt.waitForExistence(timeout: 8), "no answer buttons on question \(i + 1)")
            opt.tap()
            // marked by the paper's own key, or asked for the answer once it is known that there is none to read
            let verdict = el("p1-verdict"), key = el("p1-key-B")
            let marked = app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN {'p1-verdict', 'p1-key-B'}")).firstMatch
            if !marked.waitForExistence(timeout: 20) { trace("question \(i + 1), no key and no mark") }
            if !verdict.exists && key.exists {
                if !shotNoKey { sleep(1); shot("pad-paper1-nokey"); shotNoKey = true }
                key.tap()
            }
            if !verdict.waitForExistence(timeout: 6) {
                trace("A question \(i + 1), after one tap")
                for b in ["bench-bordered", "bench-plain", "bench-gesture", "bench-soft-outside"] where el(b).exists { el(b).tap(); sleep(2) }
                trace("A2 after the bench buttons")
                el("p1-flag").tap(); sleep(1)
                trace("B flag shown: \(app.staticTexts["Flagged"].firstMatch.exists)")
                key.tap()
                if !verdict.waitForExistence(timeout: 5) {
                    trace("C after a second tap")
                    key.press(forDuration: 0.4)
                    if !verdict.waitForExistence(timeout: 5) {
                        trace("D after a longer press")
                        key.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
                        _ = verdict.waitForExistence(timeout: 5)
                        trace("E after a tap at its top")
                    }
                }
            } else { trace("OK question \(i + 1)") }
            XCTAssertTrue(verdict.exists, "question \(i + 1) wasn't marked")
            if !shotWrong && verdict.label.hasPrefix("Not") {
                XCTAssertTrue(el("why-careless").waitForExistence(timeout: 5), "a wrong answer doesn't ask why it lost the mark")
                shot("pad-paper1-wrong")
                shotWrong = true
            }
            if i < 6 {
                let next = el("p1-next")
                XCTAssertTrue(next.waitForExistence(timeout: 5), "no Next on question \(i + 1)")
                // Next moves down when the verdict and the why-row appear, so a tap can land where it was: check the count moved on
                // (· 7 of 7), tap again if not (train 14 run 1: question 6 tapped twice, the last never reached)
                let moved = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "\(i + 2) of ")).firstMatch
                next.tap()
                if !moved.waitForExistence(timeout: 4) { sleep(1); if next.exists { next.tap() } }
                XCTAssertTrue(moved.waitForExistence(timeout: 6), "Next didn't move on from question \(i + 1)")
            }
        }
        XCTAssertTrue(shotWrong, "no question was marked wrong")
        let end = el("p1-end")
        XCTAssertTrue(end.waitForExistence(timeout: 5), "no Finish on the last question")
        end.tap()
        let score = el("p1-score")
        XCTAssertTrue(score.waitForExistence(timeout: 10), "no score")
        XCTAssertEqual(score.label, "57%", "4 of 7 right")
        sleep(1)
        shot("pad-paper1-done")

        // a full timed paper: the clock counts down; the 1B question's two parts are marked at the end
        // (launched again rather than going Back, which the split view's several bars make hard to find)
        app.terminate()
        launch()
        openPaper1()
        tap("p1-full", "no full paper", in: app.collectionViews.firstMatch)
        let clock = el("p1-clock")
        XCTAssertTrue(clock.waitForExistence(timeout: 10), "the full paper didn't start")
        sleep(2)
        shot("pad-paper1-timed")
        el("p1-finish").tap()
        let mark = el("p1-mark-2")
        XCTAssertTrue(mark.waitForExistence(timeout: 10), "the 1B parts aren't there to mark")
        XCTAssertGreaterThanOrEqual(app.descendants(matching: .any).matching(identifier: "p1-mark-0").count, 2, "each 1B part is marked")
        mark.tap()
        sleep(1)
        shot("pad-paper1-mark-1b")
    }
}

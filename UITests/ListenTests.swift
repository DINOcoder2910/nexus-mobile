// covers: Sources/Spanish/{ListenLibrary,ListenViews,ListenPaperView,ListenDemo,SpanishDemo}.swift, NC/{ListenPaper,ListenRun}.swift
import XCTest

/// Spanish › Listening with the demo (-NexusSpanishDemo: one whole paper with one marked exam, canned answers in place of Claude, no
/// voice): the page with its papers, an exam's phases, practice with the words shown, the marking, "That should count", Do it again,
/// and a new paper. The steps both devices share; ListenTests runs them on the iPad, ListenPhoneTests on the iPhone (both in this
/// file, so `[ui-only: ListenTests]` runs both). The screenshots are "pad-listen-…" and "phone-listen-…".
class ListenSteps: XCTestCase {
    var app = XCUIApplication()
    var kind: String { "pad" }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = kind + "-listen-" + name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    func text(_ contains: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", contains)).firstMatch }

    /// Scrolls (down, then back up) until the element can be tapped.
    func reveal(_ e: XCUIElement, _ what: String) {
        if app.studyShow(e) { return }
        var swipes = 0
        while !(e.exists && e.isHittable) && swipes < 10 { app.swipeUp(velocity: .slow); swipes += 1 }
        while !(e.exists && e.isHittable) && swipes < 22 { app.swipeDown(velocity: .slow); swipes += 1 }
        XCTAssertTrue(e.waitForExistence(timeout: 5), "no \(what)")
    }

    func launch() {
        app = XCUIApplication()
        app.launchArguments = ["-NexusSpanishDemo", "-NexusTestSlowToast"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) { sample.tap() }
        if sample.offered(timeout: 2) && sample.isHittable { sample.tap() }
    }

    /// To the Study page of Spanish ab initio.
    func openStudy() {}

    func openListening() {
        openStudy()
        let row = el("study-listening")
        reveal(row, "Listening row on the Study page")
        // a row at the screen's foot is hittable while a tap at its middle misses (the timer's pill, the tab bar)
        if row.frame.maxY > app.frame.maxY - 160 { app.swipeUp(velocity: .slow) }
        row.tap()
        XCTAssertTrue(el("listen-paper").waitForExistence(timeout: 20), "the Listening page lists no paper")
    }

    func listening() {
        openListening()
        XCTAssertTrue(text("20/25").exists, "the best mark isn't shown")
        shot("home")
        let kinds = el("listen-kind")
        reveal(kinds, "marks by kind of question")

        // the exam: reading, then the first text by itself; no way to stop or replay it
        let paper = el("listen-paper")
        reveal(paper, "the paper")
        paper.tap()
        let exam = el("listen-exam")
        XCTAssertTrue(exam.waitForExistence(timeout: 10), "no Start the exam")
        shot("start")
        exam.tap()
        XCTAssertTrue(text("Reading time · Text A").waitForExistence(timeout: 10), "the exam doesn't start with the reading time")
        shot("exam-reading")
        el("listen-go-on").tap()
        XCTAssertTrue(text("Playing 1 of 3 · Text A").waitForExistence(timeout: 10), "the text isn't played")
        XCTAssertFalse(el("listen-go-on").exists, "a text being played can be skipped")
        XCTAssertFalse(el("listen-play").exists, "the exam has a player")
        XCTAssertTrue(text("Pause before play 2 of 3").waitForExistence(timeout: 30), "no pause after the first play")
        el("listen-stop").tap()
        let away = app.buttons["Stop and throw away"].firstMatch
        XCTAssertTrue(away.waitForExistence(timeout: 5), "Stop doesn't ask")
        away.tap()

        // practice: the words, an answer the code can match and one Claude reads
        let practice = el("listen-practice")
        XCTAssertTrue(practice.waitForExistence(timeout: 10), "not back before the paper")
        reveal(practice, "Practise")
        practice.tap()
        let words = el("listen-words")
        XCTAssertTrue(words.waitForExistence(timeout: 10), "no Show the words")
        XCTAssertFalse(text("una habitación para tres personas").exists, "the words show before they are asked for")
        words.tap()
        XCTAssertTrue(text("una habitación para tres personas").waitForExistence(timeout: 5), "the words don't show")
        words.tap()
        let one = el("listen-answer-1")
        reveal(one, "the first gap")
        one.tap(); one.typeText("El Faro\n")
        let two = el("listen-answer-2")
        reveal(two, "the second gap")
        two.tap(); two.typeText("tres amigos\n")
        XCTAssertTrue(text("2 of 5 answered").exists, "the answers aren't counted")
        shot("practice")
        let hand = el("listen-hand-in")
        reveal(hand, "Hand in and mark")
        hand.tap()

        // the result
        let mark = el("listen-mark")
        XCTAssertTrue(mark.waitForExistence(timeout: 30), "no result")
        XCTAssertTrue(mark.label.contains("2 of 25"), "the mark is \(mark.label)")
        shot("result")
        let again = el("listen-again")
        reveal(again, "Do it again")
        again.tap()

        // the earlier exam: an answer that should count, and Undo
        let tries = app.descendants(matching: .any).matching(identifier: "listen-try")
        let first = tries.element(boundBy: 1)
        reveal(first, "the earlier exam")
        first.tap()
        XCTAssertTrue(text("20 of 25").waitForExistence(timeout: 15), "the earlier exam doesn't open")
        let count = el("listen-count-4")
        reveal(count, "That should count")
        count.tap()
        let undo = el("listen-count-undo")
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "no Undo for the counted answer")
        XCTAssertTrue(text("You counted this one").exists, "the answer doesn't say it was counted")
        shot("result-counted")
        undo.tap()
        XCTAssertTrue(el("listen-count-4").waitForExistence(timeout: 10), "Undo didn't take the mark back")
        let line = el("listen-line-1")
        reveal(line, "the script")
        shot("result-script")
    }

    func newPaper() {
        openListening()
        el("listen-new").tap()
        let a = app.buttons["Text A"].firstMatch
        XCTAssertTrue(a.waitForExistence(timeout: 10), "no Text A to choose")
        shot("new-paper")
        a.tap()
        el("listen-make").tap()
        XCTAssertTrue(text("Un curso de cocina").waitForExistence(timeout: 40), "the new paper isn't listed")
        shot("home-new")
    }
}

final class ListenTests: ListenSteps {
    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    override func openStudy() {
        launch()
        let study = el("sidebar-Study")
        XCTAssertTrue(study.waitForExistence(timeout: 20), "no Study row in the sidebar")
        study.tap()
        let page = el("study-page-spanish-ab")
        var again = 0
        while !page.waitForExistence(timeout: 3) && !study.isSelected && again < 3 { study.tap(); again += 1 }
        reveal(page, "Spanish ab initio on the Study page")
        page.tap()
    }

    func testListening() { listening() }
    func testANewPaper() { newPaper() }
}

final class ListenPhoneTests: ListenSteps {
    override var kind: String { "phone" }

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        continueAfterFailure = false
    }

    override func openStudy() {
        launch()
        let go = app.tabBars.buttons["Go"]
        XCTAssertTrue(go.waitForExistence(timeout: 15), "no Go tab")
        // a tap while the sample data is still landing can be dropped: tap until it's selected
        var taps = 0
        repeat { go.tap(); sleep(1); taps += 1 } while !go.isSelected && taps < 4
        let study = el("sidebar-Study")
        reveal(study, "Study row")
        study.tap()
        let page = el("study-page-spanish-ab")
        reveal(page, "Spanish ab initio on the Study page")
        page.tap()
        if !el("study-listening").waitForExistence(timeout: 10) && page.exists && page.isHittable { page.tap() }
    }

    func testListening() { listening() }
    func testANewPaper() { newPaper() }
}

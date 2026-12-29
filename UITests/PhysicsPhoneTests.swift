// covers: Sources/Study/{PhysicsPaper1,StudyPage,StudyLibrary,BookletPane}.swift, Sources/Common/TestHooks.swift, NC/SharedBackend.swift, @rustcore
import XCTest

/// Physics Paper 1 on the iPhone (Dec 2 2026): the same as PhysicsTests on the iPad, laid out for the phone (the data booklet and
/// the book's answer in sheets). `-NexusTestPhysics` gives Physics HL with a textbook of keyed MCQs. Screenshots ("phone-physics-…")
/// are printed in the ui-check log. Skips on the iPad.
final class PhysicsPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// Taps a row of a list, scrolling it into the top 70% of the screen (BankPhoneTests' way).
    func tap(_ id: String, _ why: String) {
        if app.studyTap(id) { return }
        var e = el(id)
        if !e.waitForExistence(timeout: 8) { e = app.buttons[id].firstMatch }
        // (Go, where Study is a tile, is a scroll view, not a list)
        var list: XCUIElement { app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch }
        var tries = 0
        while !e.exists && tries < 4 { list.swipeDown(); sleep(1); tries += 1 }
        tries = 0
        // swipe the list the row is in (train 3 run 1: firstMatch was the More list behind, so Paper 1 stayed at the foot)
        var page = list
        if e.exists {
            let p = CGPoint(x: e.frame.midX, y: e.frame.midY)
            if let i = app.collectionViews.allElementsBoundByIndex.lastIndex(where: { $0.frame.contains(p) }) { page = app.collectionViews.element(boundBy: i) }
        }
        // (20 short drags: every tool sits under the pinned ones now)
        while !(e.exists && e.isHittable && e.frame.maxY < app.frame.height * 0.7) && tries < 20 {
            // a row not in the tree yet is on the page in front, the last list, not the one left behind it
            if !e.exists && app.collectionViews.count > 0 { page = app.collectionViews.element(boundBy: app.collectionViews.count - 1) }
            // above the middle and not hittable: under the navigation bar, so back down (train 4 run 8: one slow swipe took Paper 1
            // from the foot to under the bar, its foot at 103, below the old 100 line, and the next swipes took it off the top)
            let high = e.exists && (e.frame.maxY < page.frame.minY + 100 || (!e.isHittable && e.frame.midY < app.frame.height * 0.5))
            nudge(page, up: !high)
            sleep(1)
            tries += 1
        }
        XCTAssertTrue(e.waitForExistence(timeout: 5), why)
        e.tap()
    }

    /// Drags a list by a fifth of its height from its middle: a short step, so a row near the foot stops in view instead of
    /// flying past the top as a whole swipe can.
    func nudge(_ page: XCUIElement, up: Bool) {
        let from = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.6 : 0.4))
        let to = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.4 : 0.6))
        from.press(forDuration: 0.1, thenDragTo: to)
    }

    /// Taps a control on a drill or mock page (a scroll view, not a list), scrolling down until it can be tapped.
    func press(_ id: String, _ why: String) {
        var e = el(id)
        if !e.waitForExistence(timeout: 10) { e = app.buttons[id].firstMatch }
        XCTAssertTrue(e.waitForExistence(timeout: 5), why)
        var tries = 0
        while !(e.isHittable && e.frame.maxY < app.frame.height * 0.85) && tries < 5 { app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch.swipeUp(velocity: .slow); sleep(1); tries += 1 }
        e.tap()
    }

    /// The app's first launch asks to send notifications; that alert dims the screen and eats taps (train 3 run 3: Paper 1
    /// read not hittable under it, so the helper scrolled it away). StudyPrepPhoneTests' way.
    func answerAlert() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for name in ["Allow", "Don\u{2019}t Allow", "Don't Allow"] {
            let b = springboard.buttons[name].firstMatch
            if b.waitForExistence(timeout: 2) { b.tap(); print("UISTEP answered the notifications alert"); return }
        }
    }

    func testPaper1OnTheIPhone() {
        app.launchArguments = ["-NexusTestPhysics"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        answerAlert()
        let more = app.tabBars.buttons["Go"]
        XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
        more.tap()
        tap("sidebar-Study", "no Study row")
        sleep(2)
        tap("study-page-physics-hl", "no Study page row for Physics HL")
        answerAlert()
        tap("study-physics", "no Paper 1 on Physics' Study page")

        if !el("physics-lede").waitForExistence(timeout: 8), el("study-physics").exists, el("study-physics").isHittable { el("study-physics").tap() }
        XCTAssertTrue(el("physics-lede").waitForExistence(timeout: 15), "Paper 1 didn't open")
        sleep(2)
        shot("phone-physics-home")
        app.collectionViews.firstMatch.swipeUp(velocity: .slow)
        sleep(1)
        shot("phone-physics-units")

        // a drill of A.1, marked at once
        tap("physics-unit-A.1", "no A.1 row")
        let drill = el("physics-drill")
        XCTAssertTrue(drill.waitForExistence(timeout: 5) && drill.isEnabled, "Drill isn't on after picking A.1")
        drill.tap()
        XCTAssertTrue(el("physics-question").waitForExistence(timeout: 15), "the drill shows no question")
        sleep(3)
        shot("phone-physics-drill")
        press("physics-opt-A", "no option A")
        XCTAssertTrue(el("physics-result").waitForExistence(timeout: 10), "the answer wasn't marked")
        sleep(1)
        shot("phone-physics-drill-marked")
        press("physics-booklet", "no Data booklet button")
        XCTAssertTrue(el("bq-booklet-pane").waitForExistence(timeout: 10), "the data booklet didn't open")
        sleep(2)
        shot("phone-physics-booklet")
        app.buttons["Close the booklet"].firstMatch.tap()
        sleep(1)
        let back = app.navigationBars.buttons["Paper 1"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "no way back to Paper 1")
        back.tap()

        // a 1A mock: answer one, hand in, the score
        tap("physics-mock", "no Start the mock")
        XCTAssertTrue(el("physics-clock").waitForExistence(timeout: 15), "the mock has no clock")
        press("physics-opt-B", "no option B in the mock")
        sleep(2)
        shot("phone-physics-mock")
        press("physics-handin", "no Hand in")
        XCTAssertTrue(el("physics-score").waitForExistence(timeout: 15), "the mock wasn't marked")
        sleep(1)
        shot("phone-physics-mock-score")
        let back2 = app.navigationBars.buttons["Paper 1"].firstMatch
        XCTAssertTrue(back2.waitForExistence(timeout: 5), "no way back to Paper 1 after the mock")
        back2.tap()

        // 1B
        tap("physics-1b", "no 1B practice")
        XCTAssertTrue(el("physics-1b-q").waitForExistence(timeout: 15), "no 1B question listed")
        sleep(1)
        shot("phone-physics-1b")
    }
}

// covers: Sources/Study/{MistakesView,MasteryView,PhysicsPaper1}.swift, Sources/Common/TestHooks.swift, NC/{MistakeStack,MasteryMap}.swift, @rustcore
import XCTest

/// One Mistakes and one Mastery for every subject (Dec 22 2026, his pick 6), on the iPad (this class) and the iPhone
/// (OneMistakesPhoneTests): Physics' Paper 1 page points to both, Mistakes lists its two wrong answers (one due again, one with the
/// day it comes back) and redoes the due one, and Mastery drills its weakest units. `-NexusTestPhysicsWrong` seeds the answers
/// (TestHooks.physicsPaper1). Screenshots "pad-onemistakes-…" / "phone-onemistakes-…".
class OneMistakesTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ base: String) {
        let name = (phone ? "phone-onemistakes-" : "pad-onemistakes-") + base
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// Scrolls the list the row is in (or the page's first) a short step at a time until the row is clear of the screen's foot.
    func reach(_ id: String, in list: XCUIElement? = nil) -> XCUIElement {
        if app.studyShow(app.el(id)) { return app.el(id) }
        let e = el(id)
        _ = e.waitForExistence(timeout: 10)
        var tries = 0
        while !(e.exists && e.isHittable && e.frame.maxY < app.frame.height * 0.85) && tries < 14 {
            var page: XCUIElement = list ?? (app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch
                : app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch)
            if e.exists {
                let p = CGPoint(x: e.frame.midX, y: e.frame.midY)
                if let i = app.collectionViews.allElementsBoundByIndex.lastIndex(where: { $0.frame.contains(p) }) { page = app.collectionViews.element(boundBy: i) }
            }
            let high: Bool = e.exists && !e.isHittable && e.frame.midY < app.frame.height * 0.4
            let from = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: high ? 0.4 : 0.65))
            let to = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: high ? 0.65 : 0.4))
            from.press(forDuration: 0.1, thenDragTo: to)
            sleep(1)
            tries += 1
        }
        return e
    }

    func tap(_ id: String, _ why: String, in list: XCUIElement? = nil) {
        if app.studyTap(id) { return }
        let e = reach(id, in: list)
        XCTAssertTrue(e.exists, why)
        e.tap()
    }

    func answerAlert() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for name in ["Allow", "Don\u{2019}t Allow", "Don't Allow"] {
            let b = springboard.buttons[name].firstMatch
            if b.waitForExistence(timeout: 2) { b.tap(); return }
        }
    }

    func openPaper1() {
        app.launchArguments = ["-NexusTestPhysics", "-NexusTestPhysicsWrong"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 20) {
            sample.tap()
            if sample.waitForExistence(timeout: 3) { sample.tap() }
        }
        answerAlert()
        if phone {
            let go = app.tabBars.buttons["Go"]
            XCTAssertTrue(go.waitForExistence(timeout: 15), "no Go tab")
            go.tap()
        }
        tap("sidebar-Study", "no Study row")
        sleep(2)
        tap("study-page-physics-hl", "no Study page row for Physics HL", in: phone ? nil : app.collectionViews.element(boundBy: 1))
        if phone { answerAlert() }
        tap("study-physics", "no Paper 1 on Physics' Study page")
        XCTAssertTrue(el("physics-lede").waitForExistence(timeout: 15), "Paper 1 didn't open")
    }

    func back() {
        let b = app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch
        (b.waitForExistence(timeout: 3) ? b : app.navigationBars.buttons.firstMatch).tap()
    }

    func testPhysicsStandsInMistakesAndMastery() {
        openPaper1()
        XCTAssertFalse(el("physics-weak").exists, "Paper 1 still has a weakest-units list of its own")
        let toMistakes = reach("physics-to-mistakes")
        XCTAssertTrue(toMistakes.exists, "Paper 1 doesn't point to Mistakes")
        XCTAssertTrue(toMistakes.label.contains("1 due again, 1 later"), "what waits there: \(toMistakes.label)")
        shot("paper1")
        toMistakes.tap()

        // Mistakes: both wrong answers, never the right one; the due one in a run
        XCTAssertTrue(el("mistakes-lede").waitForExistence(timeout: 10), "Mistakes didn't open")
        XCTAssertTrue(el("mistakes-redo").waitForExistence(timeout: 10), "no Paper 1 answers in Mistakes")
        XCTAssertEqual(app.descendants(matching: .button).matching(identifier: "mistakes-redo").count, 2, "the two answered wrong")
        shot("mistakes")
        tap("mistakes-redo-go", "no way to redo the due one")
        XCTAssertTrue(el("physics-question").waitForExistence(timeout: 15), "the redo shows no question")
        sleep(2)
        shot("redo")
        back()
        XCTAssertTrue(el("mistakes-lede").waitForExistence(timeout: 10), "Back didn't return to Mistakes")
        back()
        XCTAssertTrue(el("physics-lede").waitForExistence(timeout: 10), "Back didn't return to Paper 1")

        // Mastery: the drill of the weakest units, and how each unit went in papers
        tap("physics-to-mastery", "Paper 1 doesn't point to Mastery")
        XCTAssertTrue(el("mastery-lede").waitForExistence(timeout: 20), "Mastery didn't open")
        let drill = reach("mastery-drill")
        XCTAssertTrue(drill.exists, "no drill of the weakest units on Mastery")
        XCTAssertTrue(reach("mastery-papers-A.1").exists, "A.1 doesn't say how it went in papers")
        shot("mastery")
        tap("mastery-drill", "no drill to open")
        XCTAssertTrue(el("physics-question").waitForExistence(timeout: 15), "the drill shows no question")
        sleep(2)
        shot("drill")
    }
}

final class OneMistakesPhoneTests: OneMistakesTests {
    override class var forPhone: Bool { true }
}

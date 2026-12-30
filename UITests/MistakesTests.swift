// covers: Sources/Study/{MistakesView,CramView}.swift, NC/{MistakeStack,GradeForecast,CramRedo}.swift, Sources/Shell/SubjectPage.swift
import XCTest
import UIKit

/// A subject's mistakes on the iPad (this class) and the iPhone (MistakesPhoneTests), with Chemistry HL's question bank as the
/// laptop leaves it (-NexusTestBank: a question marked Review later among its marks): the Exam group of its Study shelf has
/// Mistakes, which lists the question and opens it, and Go through them walks them with Next. On a core older than the laptop's
/// (no mistakeStack yet) the row isn't there and Cram is. "mistakes-…" / "phone-mistakes-…" screenshots are in ui-check's log.
class MistakesTests: XCTestCase {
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
        if app.studyTap(id) { return }
        let e = el(id)
        XCTAssertTrue(e.waitForExistence(timeout: 15), why)
        e.tap()
    }

    /// Swipes the Study page's own list (the one holding the shelf: on a wide iPad the practice sheets are a second list
    /// beside it, so "the last list" scrolled the wrong one, train 4 run 9) until the row is on screen.
    func reach(_ e: XCUIElement) -> Bool {
        if app.studyShow(e) { return true }
        var n = 0
        // the Study page's list, found while its Learn group is on screen: once swiped away, "containing shelf-learn" matches
        // nothing (a lazy list drops it) and the last list was another column (iPad train 14+15 run 2): keep swiping where it is
        let page = app.collectionViews.containing(.any, identifier: "shelf-learn").firstMatch
        let at: CGRect? = page.exists ? page.frame : nil
        while !(e.exists && e.isHittable) && n < 12 {
            if page.exists { page.swipeUp(velocity: .slow) }
            else if let f = at {
                let w = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
                w.withOffset(CGVector(dx: f.midX, dy: f.minY + f.height * 0.75))
                    .press(forDuration: 0.05, thenDragTo: w.withOffset(CGVector(dx: f.midX, dy: f.minY + f.height * 0.3)))
            } else { (app.collectionViews.allElementsBoundByIndex.last ?? app.collectionViews.firstMatch).swipeUp(velocity: .slow) }
            n += 1
        }
        return e.exists && e.isHittable
    }

    func testMistakesOnTheShelf() {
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
        tap("study-page-chemistry-hl", "no Study page row for Chemistry HL")
        XCTAssertTrue(el("shelf-learn").waitForExistence(timeout: 15), "the Study page has no Learn group")
        let cram = el("study-cram")
        XCTAssertTrue(reach(cram), "no Cram in the Exam group")
        let row = el("study-mistakes")
        guard row.waitForExistence(timeout: 8) else {
            // this device's core is older than the laptop's: no mistakes stack, so no row
            shot("mistakes-older-core")
            return
        }
        _ = reach(row)
        shot("mistakes-shelf")
        row.tap()
        XCTAssertTrue(el("mistakes-lede").waitForExistence(timeout: 10), "the Mistakes page")
        XCTAssertTrue(el("mistake-row").waitForExistence(timeout: 5), "the question marked Review later")
        shot("mistakes")
        tap("mistakes-go", "Go through them")
        let count = el("mistakes-walk-count")
        XCTAssertTrue(count.waitForExistence(timeout: 10), "the walk's count at the foot")
        XCTAssertTrue(count.label.hasPrefix("Mistake 1 of"), count.label)
        shot("mistakes-walk")
    }

    /// The subject's overview (round 6, the laptop's At a glance › Mistakes): Chemistry HL's Study card says "N mistakes to go back
    /// over" and opens its stack. On a core without mistakeStack the line isn't there.
    func testMistakesFactOnTheSubject() {
        app.launchArguments = ["-NexusTestBank"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        if phone {
            let tab = app.tabBars.buttons["Subjects"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 30), "no Subjects tab")
            tab.tap()
            let subject = el("subject-chemistry-hl")
            var tries = 0
            while !(subject.exists && subject.isHittable) && tries < 6 { app.collectionViews.firstMatch.swipeUp(velocity: .slow); tries += 1 }
            XCTAssertTrue(subject.exists, "no Chemistry HL in Subjects")
            subject.tap()
        } else {
            let sidebar = app.collectionViews.firstMatch
            XCTAssertTrue(sidebar.waitForExistence(timeout: 30), "no sidebar")
            let name = sidebar.staticTexts["Chemistry HL"].firstMatch
            var tries = 0
            while !(name.exists && name.isHittable) && tries < 8 { sidebar.swipeUp(velocity: .slow); tries += 1 }
            XCTAssertTrue(name.exists, "no Chemistry HL in the sidebar")
            name.tap()
        }
        app.unfold("fold-glance", timeout: 12)
        let fact = el("facts-mistakes")
        guard fact.waitForExistence(timeout: 12) else {
            shot("mistakes-fact-older-core")
            return
        }
        // (at the page's right on the iPad, which scrolls by itself)
        app.slide(to: fact)
        XCTAssertTrue(fact.label.contains("to go back over"), "the Mistakes fact: \(fact.label)")
        shot("mistakes-fact")
        fact.tap()
        XCTAssertTrue(el("mistakes-lede").waitForExistence(timeout: 10), "the fact didn't open the Mistakes page")
    }

    /// Cram (Dec 7, round 6): Redo your mistakes has Go through them whenever the subject has a mistake (the question marked
    /// Review later), which walks them with Next, as the laptop's Cram.
    func testCramGoesThroughThem() {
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
        tap("study-page-chemistry-hl", "no Study page row for Chemistry HL")
        XCTAssertTrue(el("shelf-learn").waitForExistence(timeout: 15), "the Study page has no Learn group")
        let cramRow = el("study-cram")
        XCTAssertTrue(reach(cramRow), "no Cram in the Exam group")
        // a core with no mistakes stack counts none, so Cram has no Go through them there
        let olderCore = !el("study-mistakes").waitForExistence(timeout: 8)
        cramRow.tap()
        XCTAssertTrue(el("cram-lede").waitForExistence(timeout: 15), "Cram didn't open")
        if olderCore {
            shot("cram-older-core")
            return
        }
        let through = el("cram-through")
        XCTAssertTrue(through.waitForExistence(timeout: 10), "Cram has no Go through them with a question marked Review later")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '1 mistake' OR label CONTAINS ' mistakes'")).firstMatch.exists,
                      "Go through them doesn't say how many mistakes")
        shot("cram-through")
        through.tap()
        let walk = el("mistakes-walk-count")
        XCTAssertTrue(walk.waitForExistence(timeout: 10), "Go through them didn't walk the mistakes")
        XCTAssertTrue(walk.label.hasPrefix("Mistake 1 of"), walk.label)
        shot("cram-walk")
    }
}

final class MistakesPhoneTests: MistakesTests {
    override class var forPhone: Bool { true }
}

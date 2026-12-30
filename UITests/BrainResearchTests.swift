// covers: Sources/Ideas/BrainView.swift, Sources/Study/LibraryView.swift, NC/{BrainShelf,PaperCite}.swift
import XCTest

/// The Research library in the Brain too, on the iPad (this class) and the iPhone (BrainResearchPhoneTests) (Dec 22 2026, his pick 7:
/// "add it to the brain but also keep it as a separate place"): the two seeded sources stand among what was kept, alone under Research
/// with the way to the library, in the Brain's find, and one opens its page. `-NexusTestLibrary` seeds the sources and
/// `-NexusTestBrain` the kept things. Screenshots "pad-brainresearch-…" / "phone-brainresearch-…".
class BrainResearchTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ base: String) {
        let name = (phone ? "phone-brainresearch-" : "pad-brainresearch-") + base
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func openBrain() {
        app.launchArguments = ["-NexusTestLibrary", "-NexusTestBrain"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
        if phone {
            let go = app.tabBars.buttons["Go"].firstMatch
            XCTAssertTrue(go.waitForExistence(timeout: 15), "no Go tab")
            go.tap()
            // Go makes its tiles as they scroll near
            var drags = 0
            while !(el("sidebar-Ideas").waitForExistence(timeout: 2) && el("sidebar-Ideas").isHittable) && drags < 6 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
                drags += 1
            }
        }
        let ideas = el("sidebar-Ideas")
        XCTAssertTrue(ideas.waitForExistence(timeout: 15), "no Ideas")
        ideas.tap()
        let brain = app.buttons["Brain"].firstMatch
        XCTAssertTrue(brain.waitForExistence(timeout: 15), "no Brain in Ideas' switch")
        brain.tap()
    }

    /// The Brain's list moved by a held drag on it (its left half on the iPad, not the map), without a fling.
    func slide(from: CGFloat, to: CGFloat) {
        let home = app.scrollViews["brain.home"].firstMatch
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
            .press(forDuration: 0.05, thenDragTo: home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)), withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    func testResearchStandsInTheBrain() {
        openBrain()
        // (the iPhone's is a menu, which holds every view)
        let show = phone ? app.buttons["brain.show"].firstMatch : app.segmentedControls["brain.show"].firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 15), "the Brain didn't open")
        app.buttons["brain.more"].firstMatch.tap()
        let research = app.buttons["brain.view.research"].firstMatch
        XCTAssertTrue(research.waitForExistence(timeout: 15), "no Research in the menu")
        research.tap()
        let article = el("brain.source.smith2021rates")
        XCTAssertTrue(article.waitForExistence(timeout: 10), "the article isn't under Research")
        XCTAssertTrue(el("brain.library").exists, "no way to the library")
        // (the list has no row far below the screen's foot: slid up a little
        // at a time, so the article stays in sight)
        let book = el("brain.source.atkins2018physical")
        var drags = 0
        while !book.exists && drags < 5 { slide(from: 0.7, to: 0.55); drags += 1 }
        XCTAssertTrue(book.waitForExistence(timeout: 3), "the book isn't under Research")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Ms Rao: the mock covers redox")).firstMatch.exists, "Research lists a kept note")
        shot("research")

        // its page is the library's own
        drags = 0
        while !(article.exists && article.isHittable) && drags < 5 { slide(from: 0.55, to: 0.7); drags += 1 }
        article.tap()
        XCTAssertTrue(el("lib-cite-apa").waitForExistence(timeout: 10), "the source didn't open its page")
        shot("source")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // among everything kept, and in the find
        XCTAssertTrue(show.waitForExistence(timeout: 10), "Back didn't return to the Brain")
        if phone {
            show.tap()
            app.buttons["Everything"].firstMatch.tap()
            sleep(1)
        } else {
            let all = app.buttons["brain.view.off"].firstMatch
            for _ in 0..<5 where !(all.exists && all.isHittable) { slide(from: 0.4, to: 0.7) }
            all.tap()
        }
        for _ in 0..<8 where !(article.exists && article.isHittable) { slide(from: 0.75, to: 0.45) }
        XCTAssertTrue(article.exists, "the article isn't among what was kept")
        shot("kept")
        if phone { app.buttons["brain-open-find"].firstMatch.tap() }
        let field = el("brain.find")
        _ = field.waitForExistence(timeout: 5)
        XCTAssertTrue(field.exists, "no find field")
        field.tap()
        field.typeText("rates water")
        XCTAssertTrue(article.waitForExistence(timeout: 10), "the find doesn't list the article")
        XCTAssertTrue(el("brain.source.atkins2018physical").waitForNonExistence(timeout: 5), "the find lists the book too")
        shot("find")
    }
}

final class BrainResearchPhoneTests: BrainResearchTests {
    override class var forPhone: Bool { true }
}

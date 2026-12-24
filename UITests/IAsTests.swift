// covers: Sources/Shell/{IAPage,IAFeedbackSheet,SubjectPage}.swift, Sources/Screens/IAsView.swift, NC/{IAs,IAsLatex}.swift
import XCTest
import UIKit

/// IAs (Dec 23 2026): a Physics IA with a teacher's comments and a Maths IA in LaTeX (-NexusTestIAs). All of them on one
/// page from Go anywhere, then the Physics IA's: a comment ticked off and put back with Undo, and feedback added by hand.
/// Screenshots "pad-ias-…" (iPad) and "phone-ias-…" (iPhone).
class IAsTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestIAs"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 5) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "sample data didn't open on Today")
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-ias-" : "pad-ias-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// A switch button by its words ("To do 4").
    func part(_ words: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label == %@", words)).firstMatch }

    func testIAsAndOneIA() {
        app.openGoAnywhere()
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Go anywhere didn't open")
        field.tap()
        field.typeText("ias")
        let place = app.buttons["go-p-ias"].firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 8), "Go anywhere doesn't list IAs")
        place.tap()
        let physics = app.buttons["ias-card-physics-ia"].firstMatch
        XCTAssertTrue(physics.waitForExistence(timeout: 10), "the IAs page has no Physics IA")
        XCTAssertTrue(app.buttons["ias-card-maths-ia"].firstMatch.exists, "the IAs page has no Maths IA")
        XCTAssertTrue(physics.label.contains("4 to do"), "the card doesn't count what is to do: \(physics.label)")
        sleep(1)
        shot("all")

        physics.tap()
        XCTAssertTrue(part("To do 4").waitForExistence(timeout: 10), "the Physics IA doesn't have 4 to do")
        XCTAssertTrue(app.buttons["ia-comment-c1"].firstMatch.exists, "the first comment isn't in the list")
        XCTAssertFalse(el("project-standing").exists || el("project-pulse").exists, "an IA's page has a side project's stage and pulse")
        sleep(1)
        shot("physics")

        let tick = app.buttons["ia-tick-c1"].firstMatch
        XCTAssertTrue(tick.waitForExistence(timeout: 5) && tick.isHittable, "no tick on the first comment")
        tick.tap()
        XCTAssertTrue(part("To do 3").waitForExistence(timeout: 8), "ticking it didn't settle it")
        shot("ticked")
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "ticking it gave no Undo")
        undo.tap()
        XCTAssertTrue(part("To do 4").waitForExistence(timeout: 8), "Undo didn't put it back")

        app.buttons["ia-add"].firstMatch.tap()
        let said = app.descendants(matching: .any).matching(identifier: "ia-add-text").firstMatch
        XCTAssertTrue(said.waitForExistence(timeout: 8), "Add feedback didn't open")
        said.tap()
        said.typeText("Label both axes")
        let person = app.buttons.matching(identifier: "ia-add-person").firstMatch
        XCTAssertTrue(person.waitForExistence(timeout: 5), "nobody on this IA is offered")
        person.tap()
        shot("add")
        app.buttons["ia-add-save"].firstMatch.tap()
        XCTAssertTrue(part("To do 5").waitForExistence(timeout: 8), "the feedback wasn't added")
        shot("added")
    }

    /// The Maths IA is written in LaTeX on Overleaf: its draft, its source and what it is marked on, read by the built core.
    func testLatexIA() throws {
        app.openGoAnywhere()
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Go anywhere didn't open")
        field.tap()
        field.typeText("ias")
        let place = app.buttons["go-p-ias"].firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 8), "Go anywhere doesn't list IAs")
        place.tap()
        let maths = app.buttons["ias-card-maths-ia"].firstMatch
        XCTAssertTrue(maths.waitForExistence(timeout: 10), "the IAs page has no Maths IA")
        maths.tap()
        XCTAssertTrue(el("ia-question").waitForExistence(timeout: 10), "the Maths IA's page didn't open")
        let draft = app.buttons["ia-latex"].firstMatch
        if phone { for _ in 0..<4 where !draft.exists { app.swipeUp() } }
        // (a core built before nexus had IAs in LaTeX shows the page without the draft)
        try XCTSkipUnless(draft.waitForExistence(timeout: 10), "the built core can't read a LaTeX IA yet: rebuild it from a nexus main with ia-overleaf")
        XCTAssertTrue(draft.label.contains("Overleaf draft"), "the draft reads \(draft.label)")
        sleep(1)
        shot("latex")
    }
}

final class IAsPhoneTests: IAsTests {
    override class var forPhone: Bool { true }
}

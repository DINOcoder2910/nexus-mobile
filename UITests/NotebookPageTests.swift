// covers: Sources/Shell/NotebookPage.swift
import XCTest

/// A notebook's page (Dec 5 2026, as the laptop's): In order | Recent above its boards (Recent: the last edited first) and
/// "Find in this notebook" (the words on this notebook's boards only). On the nested notebooks of `-NexusTestNestedNotebooks`
/// (Sources/Common/TestHooks.swift): Spanish holds Verbs and Vocab, written in that order at each launch, so Vocab is the newer.
/// The screenshots ("notebook-page-…") are printed in the ui-check log.
final class NotebookPageTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("the iPad's notebook page") }
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// The sidebar's list (by its own label, not by a row scrolling can take away).
    var sidebar: XCUIElement { app.collectionViews["Sidebar"].exists ? app.collectionViews["Sidebar"] : app.collectionViews.firstMatch }

    /// Swipes the sidebar up, then back down, until `el` can be tapped.
    func reach(_ el: XCUIElement, _ what: String) {
        var tries = 0
        while !(el.exists && el.isHittable) && tries < 10 { sidebar.swipeUp(velocity: .slow); tries += 1 }
        var back = 0
        while !(el.exists && el.isHittable) && back < 12 { sidebar.swipeDown(velocity: .slow); back += 1 }
        XCTAssertTrue(el.waitForExistence(timeout: 5) && el.isHittable, "can't reach " + what)
    }

    /// A board's card on the page: its label starts with the board's name ("Vocab, Edited …").
    func card(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", name, "Edited")).firstMatch
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        app.launchArguments = ["-NexusTestNestedNotebooks"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 20), "the sidebar isn't up")
        sleep(2)

        // Spanish's page (a notebook's row steps inside it and shows its page)
        let spanish = sidebar.staticTexts["Spanish"].firstMatch
        reach(spanish, "the Spanish notebook")
        spanish.tap()
        let vocab = card("Vocab")
        let verbs = card("Verbs")
        XCTAssertTrue(vocab.waitForExistence(timeout: 30), "Spanish's page doesn't show Vocab's card")
        XCTAssertTrue(verbs.waitForExistence(timeout: 10), "Spanish's page doesn't show Verbs's card")

        // In order: the notebook's own (by name here); Recent: the last edited first
        let sort = app.segmentedControls["nb-sort"].firstMatch
        XCTAssertTrue(sort.waitForExistence(timeout: 10), "no In order | Recent above the boards")
        let order = sort.buttons["In order"].firstMatch
        if !order.isSelected { order.tap() }
        sleep(1)
        XCTAssertLessThan(verbs.frame.minX, vocab.frame.minX, "In order doesn't put Verbs first")
        sort.buttons["Recent"].firstMatch.tap()
        var waited = 0
        while vocab.frame.minX >= verbs.frame.minX && waited < 10 { sleep(1); waited += 1 }
        XCTAssertLessThan(vocab.frame.minX, verbs.frame.minX, "Recent doesn't put Vocab (edited last) first")
        sleep(1)
        shot("notebook-page-recent-\(mode)")
        sort.buttons["In order"].firstMatch.tap()

        // Find in this notebook: nothing here has these words, and the boards come back when it is cleared
        let field = app.searchFields["Find in this notebook"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no Find in this notebook")
        field.tap()
        field.typeText("zzqx")
        XCTAssertTrue(app.staticTexts["nb-find-none"].firstMatch.waitForExistence(timeout: 15), "Find in this notebook didn't answer")
        XCTAssertFalse(vocab.exists, "the boards still show while finding")
        sleep(1)
        shot("notebook-page-find-\(mode)")
        let clear = field.buttons["Clear text"].firstMatch
        if clear.exists { clear.tap() } else { app.buttons["Cancel"].firstMatch.tap() }
        XCTAssertTrue(vocab.waitForExistence(timeout: 10), "the boards didn't come back after Find")
    }

    func testNotebookPageLight() { run(dark: false) }
    func testNotebookPageDark() { run(dark: true) }
}

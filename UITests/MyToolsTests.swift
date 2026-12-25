// covers: Sources/MyTools/*.swift, Sources/Common/TestHooks+MyTools.swift, Resources/MyTools/*, NC/MyTools.swift
import XCTest
import UIKit

/// Your tools (Dec 22 2026, the laptop's desktop/src/mytools): he says what small tool he wants, (a stand-in for) Claude makes it and it
/// opens on his exams and hours, he changes it in words and goes back; a press in a tool changes his tasks, with undo and redo; and a
/// tool that tries to reach the internet or change things by itself gets nowhere. `-NexusTestMyTools` sets it up, all made up, Claude
/// never called. Screenshots are "mytools-…" (iPad) and "phone-mytools-…" (iPhone) in the ui-check log.
class MyToolsPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestMyTools", "-NexusTestSlowToast", "-NexusTestFresh", "mytools-\(name)-\(UUID().uuidString)"]
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-mytools-" : "mytools-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// words on the tool's own page
    func said(_ words: String) -> XCUIElement {
        app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// Go anywhere (the iPhone's Find on Go, the iPad's button over the sidebar), the words typed, one row picked.
    func go(_ words: String, _ id: String) {
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            if tab.waitForExistence(timeout: 8) { tab.tap(); usleep(400_000); tab.tap() }
            let row = app.buttons["launch-search"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8), "no Find on Go")
            row.tap()
        } else {
            let button = app.buttons["go-anywhere"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 12), "no Go anywhere button over the sidebar")
            button.tap()
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText(words)
        let b = app.buttons[id].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), "the box doesn't list " + words)
        b.tap()
    }

    func enabled(_ e: XCUIElement) -> Bool {
        XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: e)], timeout: 15) == .completed
    }

    func testAskedForMadeAndChanged() {
        go("your tools", "go-p-mytools")
        XCTAssertTrue(el("mytool-row-week-board").waitForExistence(timeout: 15), "the tools already made")
        shot("place")
        el("mytools-idea-0").tap()
        el("mytools-ask-send").tap()
        XCTAssertTrue(said("days to Chemistry HL").waitForExistence(timeout: 40), "the tool opens once it is made, on his exams")
        XCTAssertTrue(phone ? el("mytool-name").exists : app.navigationBars.staticTexts.count > 0, "the tool's name is said")
        shot("countdown")
        el("mytool-change").tap()
        let can = el("mytool-can")
        XCTAssertTrue(can.waitForExistence(timeout: 8), "Change it opens")
        XCTAssertTrue(can.label.contains("reads your exams and your tracked time"), can.label)
        let box = el("mytool-ask")
        box.tap()
        box.typeText("Put the date first")
        el("mytool-ask-send").tap()
        XCTAssertTrue(el("mytool-version-2").waitForExistence(timeout: 40), "the next version")
        shot("change")
        // (the new version shows before the page has been tried on his data, and until then nothing here can be pressed)
        XCTAssertTrue(enabled(el("mytool-back-to-1")), "Go back to this stays off")
        el("mytool-back-to-1").tap()
        XCTAssertTrue(el("mytool-version-3").waitForExistence(timeout: 15), "going back is a version too, nothing is lost")
    }

    func testAPressChangesHisTasksWithUndoAndRedo() {
        go("week board", "go-p-mytool-week-board")
        let ticks = app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Tick "))
        XCTAssertTrue(ticks.firstMatch.waitForExistence(timeout: 40), "his tasks are on it")
        shot("week")
        let undo = el("tool-undo"), redo = el("tool-redo")
        XCTAssertFalse(undo.isEnabled, "nothing to undo yet")
        ticks.firstMatch.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Week board: ticked")).firstMatch.waitForExistence(timeout: 15), "what it changed is said")
        shot("ticked")
        XCTAssertTrue(undo.isEnabled, "and can be undone")
        undo.tap()
        XCTAssertTrue(enabled(redo), "undone, so it can be done again")
        redo.tap()
        XCTAssertTrue(enabled(undo), "done again")
    }

    func testATaskDraggedToToday() {
        go("week board", "go-p-mytool-week-board")
        // (the first due, at the top: a lower one is under the iPhone's tab bar)
        let card = said("Physics HW sheet"), day = said("Redox worksheet")
        XCTAssertTrue(card.waitForExistence(timeout: 40), "his tasks are on it")
        XCTAssertTrue(day.waitForExistence(timeout: 10), "today's too")
        card.press(forDuration: 1, thenDragTo: day, withVelocity: .slow, thenHoldForDuration: 0.6)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Week board: planned")).firstMatch.waitForExistence(timeout: 15), "a drag with a finger moves it")
        shot("dragged")
    }

    func testAToolReachesNothingAndChangesNothingByItself() {
        go("reach out", "go-p-mytool-reach-out")
        XCTAssertTrue(said("Storage").waitForExistence(timeout: 60), "it drew")
        shot("reach")
        for what in ["Change by itself", "Change after a made-up press", "Read what it was not made to", "Fetch", "Picture", "Storage"] {
            XCTAssertTrue(said("\(what): stopped").exists, what)
        }
    }
}

/// The same on the iPhone (Change it is a sheet there).
final class MyToolsPhoneTests: MyToolsPadTests {
    override class var forPhone: Bool { true }
}

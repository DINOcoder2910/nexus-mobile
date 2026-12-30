// covers: Sources/Common/{PanelChecklist,TaskDetailView,TaskFilesUI}.swift, Sources/Common/PdfPage.swift, NC/{TaskFiles,TaskFile,TimeLog}.swift, Sources/Spanish/{OralViews,OralLibrary}.swift, Sources/Study/StudyViews.swift, @boardbar
import XCTest
import UIKit

/// The pieces added after the new look (Nov 21 2026), on sample data with the Spanish demo: From Study's Oral practice card, the task
/// panel's checklist (under the one above, bring out, move up and down, a typed line read as capture reads it, delete), and a task's
/// PDF opened to write on. Screenshots "look-checklist-…", "look-write-on-…", "look-today-oral-…" ("phone-" on the iPhone, where
/// `ChecklistLookPhoneTests` runs it).
class ChecklistLookTests: XCTestCase {
    var app = XCUIApplication()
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

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    func all(_ id: String) -> XCUIElementQuery { app.descendants(matching: .any).matching(identifier: id) }

    func launch(dark: Bool) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusSpanishDemo"] + (dark ? ["-NexusTestDark"] : [])
        if phone { app.launchArguments += PhoneFolds.open }
        app.launch()
        // a cold simulator can take a while to draw the first screen, and a tap while it settles can be lost: tap again until
        // the sample data is up
        let sample = app.buttons["Try with sample data"]
        var taps = 0
        if sample.offered(timeout: 20) {
            while sample.exists && taps < 3 { sample.tap(); taps += 1; _ = el("today-date").waitForExistence(timeout: 8) }
        }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
        XCTAssertTrue(el("today-date").waitForExistence(timeout: 20), "Today isn't up")
        sleep(2)
    }

    func openTasks() {
        if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
            more.tap()
            let row = app.buttons["Tasks"].firstMatch
            var tries = 0
            while !row.waitForExistence(timeout: 2) && tries < 6 { app.swipeUp(); tries += 1 }
            row.tap()
        } else {
            let row = app.staticTexts["Tasks"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 20), "the sidebar isn't up")
            row.tap()
        }
        // a busy Mac can drop the tap (train 12 run 4, JoinUpPad too): press Tasks once more
        if !el("tasks").waitForExistence(timeout: 12) {
            let again = el("sidebar-Tasks")
            if again.exists { again.tap() } else { app.staticTexts["Tasks"].firstMatch.tap() }
        }
        XCTAssertTrue(el("tasks").waitForExistence(timeout: 20), "the Tasks screen isn't up")
        sleep(1)
    }

    /// Slides the list up until `e` stands clear of its foot: the look-alikes card and the days before can put it below the screen, where
    /// the list builds no row.
    func slideTasks(to e: XCUIElement) -> Bool {
        let list = el("tasks")
        for _ in 0..<12 {
            if e.waitForExistence(timeout: 1), e.isHittable, e.frame.maxY < app.windows.firstMatch.frame.maxY - 110 { return true }
            let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.7))
            from.press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.4)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        return e.exists && e.isHittable
    }

    /// The panel's ⋯ for the n-th subtask line, then one of its choices.
    func menu(_ n: Int, _ choice: String) {
        let m = all("check-menu").element(boundBy: n)
        XCTAssertTrue(m.waitForExistence(timeout: 5), "no ⋯ on subtask \(n)")
        m.tap()
        let b = app.buttons[choice].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 5), "no \(choice) in the subtask's menu")
        b.tap()
        sleep(1)
    }

    func line(_ n: Int) -> String { (all("check-line").element(boundBy: n).value as? String) ?? "" }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        launch(dark: dark)

        // From Study: the Spanish demo's oral three days ago
        // the Spanish demo writes the oral just after launch: wait for the card before looking further down
        openAlso("study", in: app)
        let oral = el("study-oral")
        var tries = 0
        _ = oral.waitForExistence(timeout: 15)
        while !(oral.exists && oral.isHittable) && tries < 4 { app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch.swipeUp(velocity: .slow); tries += 1 }
        XCTAssertTrue(oral.exists, "no Oral practice in From Study")
        XCTAssertTrue(oral.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "3 days ago")).firstMatch.exists, "the oral card doesn't say when the last one was")
        shot("look-today-oral-\(mode)")

        // the physics sheet's panel: its PDF, and its checklist
        openTasks()
        let card = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Physics HW sheet")).firstMatch
        XCTAssertTrue(slideTasks(to: card), "no Physics HW sheet card")
        card.tap()
        XCTAssertTrue(el("panel-title").waitForExistence(timeout: 8), "the panel didn't open")
        XCTAssertTrue(el("panel-write-on").waitForExistence(timeout: 5), "no Write on it for the sheet the task points at")
        XCTAssertTrue(el("task-file").exists, "no file chip")
        let subs = el("panel-subtasks")
        XCTAssertTrue(slideTask(to: all("check-menu").element(boundBy: 1), in: app) && subs.exists, "no checklist in the panel")
        XCTAssertEqual(all("check-line").count, 2, "the checklist doesn't hold the two subtasks")
        XCTAssertEqual(line(0), "Q1–5"); XCTAssertEqual(line(1), "Q6–10")
        shot("look-checklist-\(mode)")

        // under the one above, then out again
        menu(1, "Under the one above")
        menu(1, "Bring out")       // its menu offers Bring out only when it is nested
        XCTAssertEqual(line(1), "Q6–10", "Q6–10 didn't come back out")
        // up, then down again
        menu(1, "Move up")
        XCTAssertEqual(line(0), "Q6–10", "Move up didn't move it")
        menu(0, "Move down")
        XCTAssertEqual(line(0), "Q1–5", "Move down didn't move it back")

        // a typed line, read as capture reads it
        let add = el("subtask-add")
        XCTAssertTrue(slideTask(to: add, in: app), "no line to add a subtask")
        add.tap()
        add.typeText("Q11–15 by fri 30m")
        sleep(1)
        shot("look-checklist-typing-\(mode)")
        add.typeText("\n")
        XCTAssertTrue(all("check-line").element(boundBy: 2).waitForExistence(timeout: 5), "the typed subtask wasn't added")
        XCTAssertEqual(line(2), "Q11–15", "the line's date and estimate stayed in its title")
        // Return on the empty add line puts the keyboard away
        add.typeText("\n")
        sleep(1)
        // nest it, to show the indent, then take it away again
        menu(2, "Under the one above")
        shot("look-checklist-nested-\(mode)")
        menu(2, "Delete")
        XCTAssertEqual(all("check-line").count, 2, "Delete didn't take the subtask out")

        // Write on it: the sheet's board (in a subject, its notebook › Papers, as the laptop makes it; else beside the PDF)
        // it is at the opened task's foot (Goes with), where the Undo bar of the Delete above lies over it: that goes first
        // (one bar: the window's, behind the task, showed the same words, and its × is outside the task and closed it)
        let undoWords = el("undo-bar-words")
        XCTAssertLessThanOrEqual(all("undo-bar-words").count, 1, "the same Undo bar stands behind the opened task too")
        if undoWords.exists { app.buttons["Dismiss"].firstMatch.tap() }
        XCTAssertTrue(undoWords.waitForNonExistence(timeout: 15), "the Undo bar stays over the opened task")
        XCTAssertTrue(el("panel-title").exists || el("panel-subtasks").exists, "Dismiss closed the opened task")
        let write = el("panel-write-on")
        XCTAssertTrue(slideTask(to: write, in: app) && write.isHittable, "can't reach Write on it")
        write.tap()
        XCTAssertTrue(app.buttons["Insert"].firstMatch.waitForExistence(timeout: 30), "the sheet's board didn't open")
        sleep(4)
        shot("look-write-on-\(mode)")
    }

    func testChecklistLight() { run(dark: false) }
    func testChecklistDark() { run(dark: true) }
}

final class ChecklistLookPhoneTests: ChecklistLookTests {
    override class var forPhone: Bool { true }
}

// covers: @tasks, @rustcore, NC/{TaskTable,TaskViews}.swift
import XCTest
import UIKit

/// The Tasks screen, the task panel and capture as the new laptop app has them (Nov 21 2026), on sample data: the lens tabs and
/// cards, a card's subtasks opened in place, the list view, the panel with its rows and checklist, and capture's preview.
/// The screenshots ("look-tasks-…", "phone-look-tasks-…") are printed in the UI check log; `TasksLookPhoneTests` runs it on the iPhone.
class TasksLookTests: XCTestCase {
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

    func openTasks(dark: Bool) {
        app = XCUIApplication()
        app.launchArguments = dark ? ["-NexusTestDark"] : []
        if phone { app.launchArguments += PhoneFolds.open }
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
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
        XCTAssertTrue(el("tasks").waitForExistence(timeout: 15), "the Tasks screen isn't up")
        sleep(2)
    }

    /// the list, the cards or the table, in View
    func look(_ name: String) { app.tasksView("view-\(name.lowercased())") }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        openTasks(dark: dark)
        XCTAssertTrue(el("lens-All").exists, "no All lens")
        XCTAssertTrue(el("tasks-title").exists, "no bar over the tasks")
        look("Cards")
        shot("look-tasks-\(mode)")
        // the line of days and a look-alike pair can fill the iPad's first screen
        var first = 0
        while !el("task-card").waitForExistence(timeout: 3) && first < 3 { app.swipeUp(velocity: .slow); first += 1 }
        XCTAssertTrue(el("task-card").exists, "no task card")

        // a card's subtasks open in place (the physics sheet's or Northwestern's)
        // (a key date's words start with its star)
        let bar = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'Physics HW sheet'")).firstMatch
        // by day, the sheet stands under what is late and today's: scroll to it
        var down = 0
        while !(bar.waitForExistence(timeout: 2) && bar.isHittable) && down < 8 { app.swipeUp(velocity: .slow); down += 1 }
        if bar.waitForExistence(timeout: 5) {
            bar.press(forDuration: 1.2)
            let steps = app.buttons["Show the steps"].firstMatch
            XCTAssertTrue(steps.waitForExistence(timeout: 5), "the card's menu doesn't open its steps")
            steps.tap()
            sleep(1)
            let one = app.staticTexts["Q1–5"].firstMatch, other = app.staticTexts["Why Northwestern draft"].firstMatch
            XCTAssertTrue(one.waitForExistence(timeout: 5) || other.exists, "the card's subtasks didn't open")
            shot("look-tasks-subtasks-\(mode)")
        } else {
            XCTFail("no Physics HW sheet among the cards")
        }

        // the list
        look("List")
        XCTAssertTrue(el("task-row").waitForExistence(timeout: 5), "no list rows")
        shot("look-tasks-list-\(mode)")
        look("Cards")

        // the panel
        // the sample folder is shared by the tests on one simulator, so an earlier test's tasks (Recordings files two) can sit
        // above this card: scroll until it is on screen
        let open = app.staticTexts["Columbia short answers"].firstMatch
        var swipes = 0
        while !(open.waitForExistence(timeout: 2) && open.isHittable) && swipes < 14 { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(open.exists, "no Columbia card")
        open.tap()
        XCTAssertTrue(el("panel-title").waitForExistence(timeout: 8), "the task panel didn't open")
        XCTAssertTrue(el("fact-est").exists, "no Takes line")
        sleep(1)
        shot("look-panel-\(mode)")
        let subs = el("panel-subtasks")
        XCTAssertTrue(slideTask(to: subs, in: app), "no Steps in the panel")
        shot("look-panel-foot-\(mode)")
        closePanel(in: app)
        sleep(1)

        // capture: "task:" reads the words as they are typed (without it Claude sorts the line, below)
        app.tapNewTask()
        let field = el("capture-field")
        XCTAssertTrue(field.waitForExistence(timeout: 8), "capture didn't open")
        field.tap()
        field.typeText("task: phys lab report by fri 2h; data table; graph")
        sleep(1)
        XCTAssertTrue(el("capture-preview").exists, "no preview")
        XCTAssertTrue(el("capture-chips").exists, "the preview read no fields")
        shot("look-capture-\(mode)")
        app.buttons["Cancel"].firstMatch.tap()
        sleep(1)

        // Dec 10 2026: any other line is sorted by Claude (a task, an event, an idea, a project, a change, a job for Claude Code),
        // with the Task | Idea | Keep | Sort it switch over it
        app.tapNewTask()
        XCTAssertTrue(field.waitForExistence(timeout: 8), "capture didn't open again")
        field.tap()
        field.typeText("what if my grades showed on Home")
        sleep(1)
        XCTAssertTrue(el("capture-sort").waitForExistence(timeout: 4), "a line with no task: or idea: isn't sorted by Claude")
        XCTAssertTrue(el("capture-kind").exists, "no Task | Idea | Keep | Sort it switch")
        shot("look-capture-sort-\(mode)")
        XCTAssertFalse(app.buttons["Keep"].exists, "Keep is still in the switch")
        app.buttons["Idea"].firstMatch.tap()
        XCTAssertTrue(el("capture-idea-line").waitForExistence(timeout: 4), "Idea didn't say it goes to Ideas")
        shot("look-capture-idea-\(mode)")
        app.buttons["Cancel"].firstMatch.tap()
        sleep(1)

        // Capture to a project (Dec 10 2026): an idea that names one goes to its log; a talk that names none asks which
        app.tapNewTask()
        XCTAssertTrue(field.waitForExistence(timeout: 8), "capture didn't open a third time")
        field.tap()
        field.typeText("idea: a hinge sketch for Nexus")
        sleep(1)
        XCTAssertTrue(el("capture-project").waitForExistence(timeout: 4), "an idea naming the Nexus project didn't say it goes to its log")
        shot("look-capture-project-\(mode)")
        el("capture-project-off").tap()
        XCTAssertTrue(el("capture-idea-line").waitForExistence(timeout: 4), "Not a project didn't send it back to Ideas")
        app.buttons["Cancel"].firstMatch.tap()
        sleep(1)
        app.tapNewTask()
        XCTAssertTrue(field.waitForExistence(timeout: 8), "capture didn't open a fourth time")
        field.tap()
        field.typeText("idea: after the talk with my friend today")
        sleep(1)
        XCTAssertTrue(el("capture-ask-project").waitForExistence(timeout: 4), "a talk with no project named didn't ask which project")
        shot("look-capture-ask-project-\(mode)")
        el("capture-project-nexus").tap()
        XCTAssertTrue(el("capture-project").waitForExistence(timeout: 4), "the picked project isn't where it goes")
        app.buttons["Add"].firstMatch.tap()
        let filed = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Nexus: after the talk")).firstMatch
        XCTAssertTrue(filed.waitForExistence(timeout: 8), "the sheet doesn't list it as added to Nexus")
        shot("look-capture-project-added-\(mode)")
        app.buttons["Close"].firstMatch.tap()
    }

    /// The Table look: the tasks in the one table, another view of it, and a view kept in Tasks' own list, which brings the table back
    /// from the Cards.
    func testTable() {
        openTasks(dark: false)
        look("Table")
        let long = app.buttons["table-view-long"].firstMatch
        XCTAssertTrue(long.waitForExistence(timeout: 10), "the Table look has no views of its own")
        XCTAssertTrue(el("tasks-title").exists && el("lens-All").exists, "the bar or its tabs went with it")
        XCTAssertFalse(el("tasks-views").exists, "Tasks' Views menu stands beside the table's strip")
        shot("look-tasks-table")
        long.tap()
        XCTAssertTrue(long.isSelected, "Longest first wasn't picked")
        if !phone { XCTAssertTrue(el("table-head-due").waitForExistence(timeout: 5), "no Deadline column") }
        app.buttons["table-views-more"].firstMatch.tap()
        app.pickInMenu("table-view-new")
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5), "nothing asks for the view's name")
        name.typeText("Big ones")
        app.alerts.buttons["Save"].firstMatch.tap()
        let mine = app.buttons["table-view-Big ones"].firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 10), "the new view isn't in the strip")
        XCTAssertTrue(mine.isSelected, "he isn't on the view he saved")
        look("Cards")
        XCTAssertTrue(el("task-items").waitForExistence(timeout: 8), "the Cards didn't come back")
        el("tasks-filter").tap()
        XCTAssertTrue(el("tasks-views").waitForExistence(timeout: 5), "View has no saved views")
        el("tasks-views").tap()
        let saved = app.buttons["Big ones"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5), "the table's view isn't among Tasks' views")
        saved.tap()
        el("filter-done").tap()
        XCTAssertTrue(mine.waitForExistence(timeout: 8) && mine.isSelected, "the view didn't open the table on itself")
        shot("look-tasks-table-view")
        app.buttons["table-views-more"].firstMatch.tap()
        app.pickInMenu("table-view-delete")
        XCTAssertTrue(mine.waitForNonExistence(timeout: 8), "the deleted view still has a tab")
        look("Cards") // (the look is remembered: the next test starts on the Cards)
    }

    /// A task ticked from the wide table: its ring stands before its name, and the tap doesn't open it.
    func testTickInTable() throws {
        try XCTSkipIf(phone, "the iPhone has rows with their own ring")
        openTasks(dark: false)
        look("Table")
        let ring = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'table-tick-'")).firstMatch
        XCTAssertTrue(ring.waitForExistence(timeout: 10), "no ring in the table")
        let id = String(ring.identifier.dropFirst("table-tick-".count)), mine = app.buttons["table-tick-\(id)"].firstMatch
        shot("look-tasks-table-tick")
        mine.tap()
        // (a repeat is ticked for today and may stay)
        let ticked = mine.waitForNonExistence(timeout: 8) || mine.label.hasPrefix("Mark not done")
        XCTAssertTrue(ticked, "the task isn't ticked")
        XCTAssertFalse(el("panel-title").exists, "the ring opened the task")
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo")
        undo.tap()
        let back = expectation(for: NSPredicate(format: "exists == true AND label BEGINSWITH 'Mark done'"), evaluatedWith: mine)
        wait(for: [back], timeout: 10)
        look("Cards") // (the look is remembered: the next test starts on the Cards)
    }

    func testTasksLight() { run(dark: false) }
    func testTasksDark() { run(dark: true) }
}

final class TasksLookPhoneTests: TasksLookTests {
    override class var forPhone: Bool { true }
}

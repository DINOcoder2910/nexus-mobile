// covers: @today, Sources/Kit/PhonePage.swift, Sources/Screens/{TodayPhone,TodayView,TodayParts,TodayAlso,ClassCard,TasksView,LookAlikesCard}.swift, NC/{PhonePage,PhoneToday}.swift
import XCTest

/// The iPhone's Today and Tasks of Dec 30 2026: the name in the bar, the list high on the page, and everything in sections that fold and
/// stay as he left them. Screenshots "phone-declutter-today-…" and "phone-declutter-tasks-…".
final class TodayTasksPhoneTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
    }

    private func shot(_ name: String) { tableShot("phone-declutter-" + name) }

    private func open(_ place: String, dark: Bool, until sign: String) {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestSchoolDay", "-NexusTestAlsoUpNext", "-NexusTestFoot",
                             "-tasksView", "list", "-tasksGroup", "when"]  // (a look another test left stays on this simulator)
                             + (dark ? ["-NexusTestDark"] : []))
        XCTAssertTrue(app.goStraight(to: place, until: app.el(sign)), "\(place) didn't open")
        sleep(2)
    }

    /// The first of the list stands in the top 40% of the screen.
    private func high(_ e: XCUIElement, _ what: String, part: CGFloat = 0.4) {
        XCTAssertTrue(e.waitForExistence(timeout: 10), "no \(what)")
        let screen = app.windows.firstMatch.frame.height
        print("UISTEP \(what) starts at \(e.frame.minY) of \(screen)")
        XCTAssertLessThan(e.frame.minY, screen * part, "\(what) starts too low")
    }

    /// (a group's rows can come first in the tree though another group stands over them)
    private func topmost(_ q: XCUIElementQuery) -> XCUIElement {
        _ = q.firstMatch.waitForExistence(timeout: 10)
        return q.allElementsBoundByIndex.filter { $0.frame.height > 0 }.min { $0.frame.minY < $1.frame.minY } ?? q.firstMatch
    }

    private func away(_ place: String, back tab: String) {
        app.tabBars.buttons[place].firstMatch.tap()
        sleep(1)
        app.tabBars.buttons[tab].firstMatch.tap()
        sleep(1)
    }

    func testToday() {
        open("today", dark: true, until: "today-date")
        let start = app.el("next-start"), todo = app.buttons["fold-todo"].firstMatch
        // while a class is on (or just over, or next) its card is the first thing on the page: that one stands in the top 40%, and what
        // is next follows it as close as the card's two buttons allow
        let card = app.el("class-card-name")
        if card.exists {
            high(card, "the class that is on")
            high(start, "the row that is next, under the class", part: 0.43)
        } else {
            high(start, "the row that is next")
        }
        for id in ["today-claude", "today-day", "today-more"] { XCTAssertTrue(app.el(id).isHittable, "the bar has no \(id)") }
        app.nameIsWhole("today-date", "phone-head")
        shot("today")

        let keys = app.buttons["line-keys"].firstMatch
        XCTAssertTrue(keys.exists, "no line of key dates (the sample has a starred deadline)")
        keys.tap()
        XCTAssertTrue(app.el("key-date").waitForExistence(timeout: 5), "the line didn't open")
        shot("today-keys")
        keys.tap()

        let due = app.buttons["class-card-due"].firstMatch
        if due.exists {
            due.tap()
            XCTAssertTrue(app.el("class-hw-tick").waitForExistence(timeout: 5), "what is due for the class didn't open")
            shot("today-due")
            due.tap()
        }

        XCTAssertEqual(todo.value as? String, "Open", "To do doesn't start open")
        todo.tap()
        XCTAssertTrue(start.waitForNonExistence(timeout: 5), "To do didn't fold")
        shot("today-folded")
        away("Calendar", back: "Today")
        XCTAssertEqual(todo.value as? String, "Closed", "To do didn't stay as it was left")
        let tomorrow = app.buttons["fold-tomorrow"].firstMatch
        XCTAssertTrue(slideToday(to: tomorrow, in: app), "no Tomorrow")
        if tomorrow.value as? String == "Closed" { tomorrow.tap() }
        XCTAssertTrue(app.el("tomorrow").waitForExistence(timeout: 5), "Tomorrow didn't open")
        todayPage(app).swipeUp()
        sleep(1)
        shot("today-scrolled")
    }

    func testTasks() {
        open("tasks", dark: true, until: "tasks-title")
        // (a group of one task has only the group's name in the tree: SwiftUI makes the two one element)
        high(topmost(app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN {'task-row', 'task-items'}"))), "the first task")
        app.nameIsWhole("tasks-title", "phone-head")
        shot("tasks")

        let line = app.buttons["line-days"].firstMatch
        XCTAssertTrue(line.exists, "no quiet line under the tabs")
        XCTAssertEqual(line.value as? String, "Closed")
        line.tap()
        XCTAssertTrue(app.el("task-days").waitForExistence(timeout: 5), "the line has no strip of days")
        shot("tasks-days")
        line.tap()

        let today = app.groupHead("when-today")
        XCTAssertEqual(today.value as? String, "Open", "Today doesn't start open")
        today.tap()
        sleep(1)
        XCTAssertEqual(today.value as? String, "Closed", "Today didn't fold")
        shot("tasks-folded")
        // (not by its link: that starts the app again, afresh)
        away("Today", back: "Go")
        if !app.el("tasks-title").waitForExistence(timeout: 4) { app.buttons["Tasks"].firstMatch.tap() }
        XCTAssertTrue(app.el("tasks-title").waitForExistence(timeout: 8), "Tasks isn't there again")
        XCTAssertEqual(app.groupHead("when-today").value as? String, "Closed", "the group didn't stay as it was left")

        let none = app.groupHead("when-none")
        for _ in 0..<8 where !(none.exists && none.isHittable) { app.scrollViews["tasks"].firstMatch.swipeUp(velocity: .slow) }
        XCTAssertEqual(none.value as? String, "Closed", "No day starts open")
        none.tap()
        sleep(1)
        app.scrollViews["tasks"].firstMatch.swipeUp()
        sleep(1)
        shot("tasks-scrolled")
    }

    /// A tab of its own isn't shut on what it is about, and Find opens what it finds.
    func testTheOtherTabsAndFind() {
        open("tasks", dark: true, until: "tasks-title")
        app.el("lens-No date").tap()
        XCTAssertTrue(app.el("task-row").waitForExistence(timeout: 5), "the No date tab opens on nothing")
        app.el("lens-All").tap()
        app.el("tasks-find-open").tap()
        let field = app.textFields["tasks-find"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Find didn't open")
        field.typeText("a")
        XCTAssertTrue(app.el("task-row").waitForExistence(timeout: 5), "Find shows nothing")
        shot("tasks-find")
    }

    func testLight() {
        open("today", dark: false, until: "today-date")
        shot("today-light")
        XCTAssertTrue(app.goStraight(to: "tasks", until: app.el("tasks-title")), "Tasks didn't open")
        sleep(1)
        shot("tasks-light")
    }
}

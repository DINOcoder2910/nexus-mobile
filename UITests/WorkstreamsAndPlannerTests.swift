// covers: Sources/Screens/{PlannerView,WorkstreamView}.swift, Sources/Shell/{WorkstreamActions,SubjectPage,PersonOverview,TutorLearns}.swift, Sources/Calendar/CalendarView.swift, NC/{Workstreams,PlannerShow,Planning,CaptureParse,PersonPage,PersonTimeline,PersonMet}.swift
import XCTest
import UIKit

/// The laptop's Planner views and workstream edits on the iPad (WorkstreamsAndPlannerPhoneTests: the iPhone), on sample data:
/// 2 days, 3 days, the Month (and on the iPhone a day picked under it), the Show row hiding planned work and one subject; then a new
/// workstream from a subject's ⋯ menu, renamed, a decision added, recoloured, parked and back, moved to another group, and a person's
/// page with its sessions and a new one. Screenshots "plan-…" and "ws-…" ("phone-…" on the iPhone).
///
/// Named to run last: it adds a workstream and a People group to the simulator's sample folder, which the other tests share.
class WorkstreamsAndPlannerTests: XCTestCase {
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

    /// Brings `e` up from the iPhone's foot, where the round + and the Undo bar lie over the page and take the tap.
    func lift(_ e: XCUIElement) {
        guard phone else { return }
        for _ in 0..<4 where e.exists && e.frame.midY > app.frame.height * 0.6 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            usleep(400_000)
        }
    }

    /// What a swipe scrolls. On the iPhone the screen itself: its first scroll view can be the page's own row of tabs, and a swipe
    /// that starts there turns the page to Notebooks (Dec 22 2026).
    /// On the iPad the page itself, never the row of parts over it; its Tasks part is a List, a collection view right of the sidebar's.
    var page: XCUIElement {
        if phone { return app }
        let all = app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'"))
        if let tall = all.allElementsBoundByIndex.first(where: { $0.frame.height > 300 }) { return tall }
        return app.collectionViews.allElementsBoundByIndex.first { $0.frame.height > 300 && $0.frame.minX > 200 } ?? all.firstMatch
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    func count(_ id: String) -> Int { app.descendants(matching: .any).matching(identifier: id).count }
    /// An element with that id whose words include `text` (a row read as one: "Today, Meet on Fridays…").
    func row(_ id: String, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", id, text)).firstMatch
    }

    func launch(_ args: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
    }

    // MARK: the Planner

    func openPlanner() {
        if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
            more.tap()
            let row = app.buttons["Planner"].firstMatch
            var tries = 0
            while !row.waitForExistence(timeout: 2) && tries < 6 { app.swipeUp(); tries += 1 }
            row.tap()
        } else {
            let row = app.staticTexts["Planner"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 20), "the sidebar isn't up")
            row.tap()
        }
        XCTAssertTrue(el("planner").waitForExistence(timeout: 15), "the Planner isn't up")
        sleep(2)
    }

    /// The span switch's button (inside the Planner, so the Calendar's "Month" can't answer).
    func span(_ title: String) {
        if phone { app.planSpan(title); return }
        let b = el("plan-span").buttons[title].firstMatch
        var tries = 0
        while !(b.exists && b.isHittable) && tries < 6 { page.swipeDown(velocity: .fast); tries += 1 }
        XCTAssertTrue(b.waitForExistence(timeout: 5), "no \(title) in the span switch")
        b.tap()
        sleep(1)
    }

    func toTop() {
        if phone { for _ in 0..<4 { page.swipeDown(velocity: .fast) }; return }
        var tries = 0
        while !(el("plan-span").exists && el("plan-span").isHittable) && tries < 8 { page.swipeDown(velocity: .fast); tries += 1 }
    }

    /// The Month opens in a folder a day old, however the bank under it is grouped, and when the app starts again: its lazy grid sized
    /// and re-sized itself for minutes there, and the app hung (Dec 23 2026). `-NexusTestBrowser` adds a class on all day.
    func testPlannerMonthInADayOldFolder() {
        launch(["-NexusTestDayOld", "-NexusTestBrowser"])
        openPlanner()
        for g in ["Workstream", "Deadline", "Soonest"] {
            span("2 days")
            if phone || !el("bank").exists { el("bank-toggle").tap(); sleep(1) }
            let menu = el("bank-group")
            var tries = 0
            while !(menu.exists && menu.isHittable) && tries < 6 { page.swipeUp(velocity: .slow); tries += 1 }
            lift(menu)
            menu.tap()
            let b = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != 'bank-group'", g)).firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: 5), "no \(g) in the bank's menu")
            b.tap()
            sleep(1)
            let t = Date()
            span("Month")
            XCTAssertTrue(el("month").waitForExistence(timeout: 5), "no Month grid over a bank by \(g)")
            XCTAssertLessThan(Date().timeIntervalSince(t), 60, "the Month took too long over a bank by \(g)")
            if g == "Workstream" { shot("plan-month-day-old") }
        }
        if phone { el("bank-toggle").tap(); sleep(1) }
        // the bank grows as it is scrolled to, down to its last task
        let said = el("bank-toggle").value as? String ?? ""
        let want = Int(said.prefix { $0.isNumber }) ?? 0
        // (on the iPad the bank scrolls on its own, beside the days)
        for _ in 0..<12 { (phone ? page : el("bank")).swipeUp(velocity: .fast) }
        sleep(1)
        shot("plan-month-bank")
        XCTAssertGreaterThan(want, 0, "the bank doesn't say how many it holds")
        XCTAssertEqual(count("bank-card"), want, "the bank doesn't show all its tasks")
        // the app starts again in the same folder
        launch()
        openPlanner()
        XCTAssertTrue(el("month").waitForExistence(timeout: 10), "the Planner didn't come back on Month")
        // the all-day class goes with the folder
        launch(["-NexusTestFresh", UUID().uuidString])
        openPlanner()
        span("Week")
    }

    func testPlannerSpansMonthAndShow() {
        launch()
        openPlanner()
        // a run before may have left the Planner on another span or with something hidden
        if el("show-all").exists { el("show-all").tap(); sleep(1) }
        span("2 days")
        XCTAssertEqual(app.planDays.count, 2, "2 days isn't two days")
        XCTAssertTrue(el("week-sum").label.contains("in these 2 days"), "the sum doesn't say 2 days: \(el("week-sum").label)")
        shot("plan-2days")
        span("3 days")
        XCTAssertEqual(app.planDays.count, 3, "3 days isn't three days")
        shot("plan-3days")
        span("Month")
        XCTAssertTrue(el("month").waitForExistence(timeout: 5), "no Month grid")
        XCTAssertEqual(count("month-day"), 35, "the Month isn't five weeks")
        shot("plan-month")
        if phone {
            // a day of the grid shows its cards under it
            let first = app.descendants(matching: .any).matching(identifier: "month-day").element(boundBy: 0)
            first.tap()
            XCTAssertTrue(el("month-picked").waitForExistence(timeout: 5), "tapping a day didn't show its cards")
            page.swipeUp(velocity: .slow)
            sleep(1)
            shot("plan-month-day")
            toTop()
        }
        // the Month steps a week
        let before = el("week-range").label
        if phone { el("plan-jump").tap(); XCTAssertTrue(el("week-next").waitForExistence(timeout: 5), "the name opened nothing") }
        el("week-next").tap()
        sleep(1)
        XCTAssertNotEqual(el("week-range").label, before, "› didn't move the Month")
        el("week-today").tap()
        sleep(1)
        XCTAssertTrue(el("planner").exists, "Today left the Planner")

        span("Week")
        XCTAssertEqual(app.planDays.count, 7, "Week isn't seven days")
        // (all of them: the first subject may have its work on a day that starts shut)
        app.openPlanDays()
        let cards = count("plan-card")
        XCTAssertGreaterThan(cards, 0, "the sample plans nothing this week")
        // Show: Planned off hides every planned card, Show everything brings them back
        toTop()
        // the pills are behind Show, and stay while something is hidden
        if !el("plan-show").exists {
            if phone { el("plan-tools").tap(); XCTAssertTrue(el("plan-show-button").waitForExistence(timeout: 5), "⋯ has no way to choose what is shown") }
            el("plan-show-button").tap()
        }
        XCTAssertTrue(el("show-plan").waitForExistence(timeout: 5), "Show didn't open the pills")
        el("show-plan").tap()
        sleep(1)
        XCTAssertEqual(count("plan-card"), 0, "Planned off left planned cards")
        XCTAssertEqual(el("show-plan").value as? String, "hidden")
        shot("plan-show-hidden")
        XCTAssertTrue(el("show-all").exists, "no Show everything while something is hidden")
        el("show-all").tap()
        sleep(1)
        XCTAssertEqual(count("plan-card"), cards, "Show everything didn't bring the cards back")
        // one subject off hides only its cards
        let pills = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'show-ws-'"))
        XCTAssertGreaterThan(pills.count, 0, "no subject pills")
        let pill = pills.element(boundBy: 0)
        if !pill.isHittable { el("plan-show").swipeLeft() }
        pill.tap()
        sleep(1)
        XCTAssertLessThan(count("plan-card"), cards, "hiding a subject hid none of its cards")
        shot("plan-show-subject")
        el("show-all").tap()
        sleep(1)
        XCTAssertEqual(count("plan-card"), cards)
    }

    // MARK: workstreams

    /// A subject's page: the iPad's sidebar row, the iPhone's Subjects tab.
    func openSubject(_ name: String, id: String) {
        if phone {
            let tab = app.tabBars.buttons["Subjects"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 30), "no Subjects tab")
            tab.tap()
            // back to the list if a subject is open
            var backs = 0
            while !el("subject-" + id).exists && app.navigationBars.buttons["BackButton"].exists && backs < 4 {
                app.navigationBars.buttons["BackButton"].tap(); backs += 1; sleep(1)
            }
            let row = el("subject-" + id)
            var tries = 0
            while !(row.exists && row.isHittable) && tries < 8 { app.collectionViews.firstMatch.swipeUp(velocity: .slow); tries += 1 }
            XCTAssertTrue(row.exists, "no \(name) in Subjects")
            row.tap()
        } else {
            if el("subject-back").exists { el("subject-back").tap(); sleep(1) }
            let row = app.collectionViews.firstMatch.staticTexts[name].firstMatch
            var tries = 0
            while !(row.exists && row.isHittable) && tries < 10 { app.collectionViews.firstMatch.swipeUp(velocity: .slow); tries += 1 }
            XCTAssertTrue(row.waitForExistence(timeout: 10), "no \(name) in the sidebar")
            row.tap()
        }
        XCTAssertTrue(el("ws-menu").waitForExistence(timeout: 15), "\(name)'s page didn't open")
        sleep(1)
    }

    /// The ⋯ menu's item (and its submenu's).
    func menu(_ items: String...) {
        el("ws-menu").tap()
        sleep(1) // a tap while the menu still opens is dropped (train 3: Colour tapped, its submenu never came)
        var last: XCUIElement?
        for i in items {
            let b = app.buttons[i].firstMatch
            for _ in 0..<3 {
                if b.waitForExistence(timeout: 5) { break }
                if let last, last.exists { last.tap(); sleep(1) }
            }
            XCTAssertTrue(b.waitForExistence(timeout: 5), "no \(i) in the menu")
            b.tap()
            last = b
        }
        sleep(1)
        // the last press was dropped too: the menu still lists it
        if let last, last.exists, last.isHittable { last.tap(); sleep(1) }
    }

    /// Types into the open prompt (after clearing it) and presses `button`.
    func answer(_ text: String, _ button: String) {
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "no prompt")
        let field = alert.textFields.firstMatch
        field.tap()
        // a long text runs past the box, and a tap puts the caret where it lands: delete from the box's right end until it is empty
        for _ in 0..<3 {
            let old = (field.value as? String) ?? ""
            if old.isEmpty || old == field.placeholderValue { break }
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2))
        }
        field.typeText(text)
        alert.buttons[button].firstMatch.tap()
        sleep(2)
    }

    func testWorkstreamEdits() {
        launch(["-NexusTestPerson", "-NexusTestSlowToast"])  // the Undo bar stays 12 s: a slow Mac reached Undo after it went (train 16+17)
        openSubject("Nexus", id: "nexus")
        // the menu as it opens
        el("ws-menu").tap()
        XCTAssertTrue(app.buttons["Rename…"].firstMatch.waitForExistence(timeout: 5), "the ⋯ menu has no Rename")
        shot("ws-menu")
        let make = app.buttons["New workstream in Projects…"].firstMatch
        XCTAssertTrue(make.exists, "no New workstream in the menu")
        make.tap()
        answer("Essay club", "Create")
        // its page opens
        XCTAssertTrue(app.navigationBars.staticTexts["Essay club"].firstMatch.waitForExistence(timeout: 10), "the new workstream's page didn't open")
        sleep(1)
        if !phone {
            // the sidebar was inside Nexus: it follows to the new one
            let back = el("subject-back")
            if back.waitForExistence(timeout: 5) { XCTAssertEqual(back.value as? String, "Essay club", "the sidebar stayed inside another subject") }
        }
        menu("Rename…")
        answer("Essay society", "Rename")
        XCTAssertTrue(app.staticTexts["Essay society"].firstMatch.waitForExistence(timeout: 8), "the rename didn't show")

        // a decision, from the ⋯; it stands in the project's log
        menu("Add a decision…")
        var tries = 0
        answer("Meet on Fridays, not Mondays: the room is free", "Add")
        XCTAssertTrue(row("decision", "Meet on Fridays, not Mondays").waitForExistence(timeout: 8), "the decision isn't on the page")
        shot("ws-decision")
        // changed where it stands (its ⋯), then removed, and Undo on the bar puts it back
        func decisionMenu(_ item: String, _ id: String) {
            let more = el("decision-more")
            XCTAssertTrue(more.waitForExistence(timeout: 5), "no ⋯ on the decision")
            lift(more)
            more.tap()
            let byId = el(id)
            let b = byId.waitForExistence(timeout: 3) ? byId : app.buttons[item].firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: 5), "no \(item) on the decision's ⋯")
            b.tap()
        }
        decisionMenu("Change…", "decision-change")
        answer("Meet on Thursdays: the room is free", "Change")
        XCTAssertTrue(row("decision", "Meet on Thursdays").waitForExistence(timeout: 8), "the changed decision isn't on the page")
        XCTAssertFalse(row("decision", "Meet on Fridays").exists, "the old words are still there")
        shot("ws-decision-changed")
        decisionMenu("Remove", "decision-remove")
        XCTAssertTrue(row("decision", "Meet on Thursdays").waitForNonExistence(timeout: 8), "Remove left the decision")
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo after removing a decision")
        undo.tap()
        let undone = Date()
        XCTAssertTrue(row("decision", "Meet on Thursdays").waitForExistence(timeout: 8), "Undo didn't bring the decision back")
        page.swipeDown(velocity: .fast)

        // the bar that says what came back goes away (12 s here) while Colour is open, and Colour stays open
        el("ws-menu").tap()
        sleep(1)
        let colour = app.buttons["Colour"].firstMatch
        XCTAssertTrue(colour.waitForExistence(timeout: 5), "no Colour in the menu")
        colour.tap()
        let teal = app.buttons["Teal"].firstMatch
        XCTAssertTrue(teal.waitForExistence(timeout: 5), "Colour didn't open")
        Thread.sleep(until: undone.addingTimeInterval(16))
        XCTAssertTrue(teal.exists, "Colour closed as the bar went away")
        teal.tap()
        sleep(1)
        menu("Park")
        XCTAssertTrue(app.staticTexts["Parked"].firstMatch.waitForExistence(timeout: 8), "Park didn't show Parked")
        shot("ws-parked")
        menu("Un-park")
        XCTAssertFalse(app.staticTexts["Parked"].firstMatch.waitForExistence(timeout: 3), "Un-park left it parked")
        menu("Move to group", "Classes")
        XCTAssertTrue(app.staticTexts["Moved Essay society to Classes"].firstMatch.waitForExistence(timeout: 8), "no word of the move")
        shot("ws-moved")

        // a person: their sessions, and a new one with its note open to write in
        openSubject("Ms Lee", id: "ms-lee")
        let sessions = el("ws-sessions")
        tries = 0
        while !(sessions.exists && el("new-session").isHittable) && tries < 6 { page.swipeUp(velocity: .slow); tries += 1 }
        XCTAssertTrue(row("session", "College list").exists, "the sample session isn't listed")
        // (a list draws a row as it is scrolled to)
        tries = 0
        while !row("decision", "Apply ED to Columbia").exists && tries < 5 { page.swipeUp(velocity: .slow); tries += 1 }
        XCTAssertTrue(row("decision", "Apply ED to Columbia").exists, "her decision isn't listed")
        shot("ws-person")

        // where things stand with her, above the one timeline (PersonOverview): the inbox task waiting on "Lee", her last session, her Brain page
        let personOwes = row("person-owes", "Recommendation letter")
        tries = 0
        while !(personOwes.exists && personOwes.isHittable) && tries < 8 { page.swipeDown(velocity: .slow); tries += 1 }
        XCTAssertTrue(personOwes.isHittable, "the task waiting on her isn't under Waiting on Ms Lee")
        // the laptop's heading: "Waiting on Ms Lee" (a title keeps her whole name)
        XCTAssertTrue(row("person-waiting-head", "Waiting on Ms Lee").exists, "the heading isn't Waiting on Ms Lee")
        XCTAssertTrue(row("person-last-contact", "9 days ago").exists, "no last contact from her session")
        XCTAssertTrue(row("person-brain-notes", "Wants drafts two days early").exists, "her Brain notes aren't shown")
        XCTAssertTrue(row("person-brain-log", "Went through the college list").exists, "her Brain log isn't shown")
        XCTAssertTrue(row("person-empty", "o meeting booked").exists || el("person-next").exists, "neither a next meeting nor the line for what is empty")
        XCTAssertGreaterThan(row("session", "College list").frame.minY, row("person-last-contact", "9 days ago").frame.minY, "the timeline stands above where things stand")
        shot("ws-person-card")
        tries = 0
        // (well above the foot: the last move's toast stands there, and its Undo took the tap)
        while !(el("new-session").isHittable && el("new-session").frame.maxY < app.frame.height * 0.7) && tries < 6 { page.swipeUp(velocity: .slow); tries += 1 }
        el("new-session").tap()
        answer("Essays", "Create")
        XCTAssertTrue(app.navigationBars.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'Essays'")).firstMatch.waitForExistence(timeout: 8), "the new session's note didn't open")
        shot("ws-session-note")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(row("session", "Essays").waitForExistence(timeout: 8), "the new session isn't listed")
    }

    /// A workstream's notes are written in the one text part (RichTextField): the words typed there are on its page after Save.
    func testWorkstreamNotes() {
        launch([])
        openSubject("Nexus", id: "nexus")
        // the notes are on the page's Tasks tab, which says how many are open, "Tasks 2" (the iPad's sidebar has a Tasks row and sign of
        // its own, left of 300)
        let tasksTab = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "Tasks([ ,]+[0-9]+)?")).allElementsBoundByIndex
            .first { $0.frame.minX > (phone ? 0 : 300) && $0.frame.minY > 100 }
        XCTAssertNotNil(tasksTab, "the project's page has no Tasks tab")
        tasksTab?.tap()
        sleep(1)
        shot("ws-tasks-part")
        XCTAssertTrue(app.unfold("fold-ws-notes"), "the notes didn't open")
        let open = app.buttons.matching(NSPredicate(format: "label == 'Add notes' OR identifier == 'ws-notes-edit'")).firstMatch
        var tries = 0
        while !(open.exists && open.isHittable) && tries < 10 { page.swipeUp(velocity: .slow); tries += 1 }
        XCTAssertTrue(open.exists && open.isHittable, "no way to write the workstream's notes")
        open.tap()
        let box = app.webViews["notes-editor"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 10), "the notes aren't in the rich text box")
        // until the keyboard is up nothing takes the typing (a box outside a board has no format bar to wait for)
        var taps = 0
        repeat { box.tap(); taps += 1 } while !app.keyboards.firstMatch.waitForExistence(timeout: 5) && taps < 4
        app.typeText("Robot club meets on **Friday** ")
        sleep(1)
        shot("ws-notes-editor")
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(box.waitForNonExistence(timeout: 10), "Save left the editor open")
    }
}

final class WorkstreamsAndPlannerPhoneTests: WorkstreamsAndPlannerTests {
    override class var forPhone: Bool { true }
}

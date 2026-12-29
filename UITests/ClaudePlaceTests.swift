// covers: Sources/Claude/{ClaudePlace,ClaudeDay,ClaudeJobsList,ClaudeJobPages,ClaudeNow,DayBriefCard,ClaudeMemoryView}.swift, Sources/Screens/{HomeView,PhoneLauncher}.swift, Sources/Shell/PhoneGoTab.swift, Sources/Notices/*.swift, NC/{Automations,ClaudeDay,ClaudeJobs,SidebarLayout,SampleFolder}.swift
import XCTest
import UIKit

/// The Claude place (Dec 21 2026, the laptop's Claude place: desktop/src/claude/Place.tsx), on sample data: the iPad sidebar's Claude
/// row and the iPhone Go's Claude tile open it on Today (this morning's brief: its headline, what needs you, what Claude did for you
/// with Undo, worth knowing; beside it Claude's day; ClaudeDayTests has the thread); On its own lists every job with its Plan · API chip (the
/// morning plan on the plan, the rest on the key), this month's $0.42 of the $5 cap and the cloud's jobs, and a tap moves Read new
/// mail onto the plan and back (claude/background.json); What it did, Memory (with Claude's rules), Setup and Chats; and Home's
/// Claude card opens it. Screenshots are "claude-place-…" (iPad) and "phone-claude-place-…" (iPhone) in the ui-check log.
class ClaudePlacePadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }
    /// the class's first test paid for the Mac's cold first launch: its first look at the app ran out of time twice (Dec 22 2026)
    static var warmed = false

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        // a sample of its own: ClaudeDayTests leaves this simulator's folder with no brief, no jobs and no automations
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString]
        app.launch()
        if !Self.warmed {
            // nothing is asked of the app while it starts for the first time; the second launch is a warm one
            Self.warmed = true
            sleep(25)
            app.terminate()
            app.launch()
        }
        let sample = app.buttons["Try with sample data"].firstMatch
        if sample.waitForExistence(timeout: 20) {
            sample.tap()
            // a Mac's first launch is still busy when the button is there, and the tap goes nowhere (Dec 22 2026): again while it stays
            var again = 0
            while !sample.waitForNonExistence(timeout: 6) && again < 4 { sample.tap(); again += 1 }
        }
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up after the sample data")
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-claude-place-" : "claude-place-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// the Claude row in the iPad's sidebar, the Claude tile in the iPhone's Go
    func openClaude() {
        if phone {
            let go = app.tabBars.buttons["Go"].firstMatch
            XCTAssertTrue(go.waitForExistence(timeout: 15), "no Go tab")
            var taps = 0
            repeat { go.tap(); sleep(1); taps += 1 } while !go.isSelected && taps < 4
        }
        let row = el("sidebar-claude")
        _ = row.waitForExistence(timeout: 10)
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 6 {
            let list = app.scrollViews.firstMatch.exists && phone ? app.scrollViews.firstMatch : app.collectionViews.firstMatch
            (list.exists ? list : app.windows.firstMatch).swipeUp(velocity: .slow)
            swipes += 1
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), phone ? "no Claude tile in Go" : "no Claude row in the sidebar")
        row.tap()
        XCTAssertTrue(app.buttons["claude-tab-today"].firstMatch.waitForExistence(timeout: 10), "the Claude place didn't open")
    }

    func tab(_ id: String) {
        let t = app.buttons["claude-tab-\(id)"].firstMatch
        XCTAssertTrue(t.waitForExistence(timeout: 10), "no \(id) tab")
        // the row scrolls sideways where it is wider than the screen: drag it from the first tab until this one is in view
        let first = app.buttons["claude-tab-today"].firstMatch
        var n = 0
        while !t.isHittable && first.exists && n < 3 {
            let from = first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: -160, dy: 0)))
            n += 1
        }
        t.tap()
        sleep(1)
    }

    func testTheClaudePlace() {
        openClaude()
        // Today: this morning's brief
        let head = el("sweep-headline")
        XCTAssertTrue(head.waitForExistence(timeout: 15), "no brief headline")
        XCTAssertTrue(head.label.contains("redox worksheet Monday"), "the brief's headline: \(head.label)")
        XCTAssertEqual(app.buttons.matching(identifier: "sweep-need").count, 2, "what needs you")
        XCTAssertTrue(app.buttons["claude-tab-today"].firstMatch.isSelected, "Today is the tab it opens on")
        XCTAssertTrue(el("claude-status").label.contains("Next brief"), "the head says when the next brief comes: \(el("claude-status").label)")
        if !phone {
            XCTAssertTrue(app.staticTexts["Drafted a reply to Ms Rao in Gmail"].firstMatch.exists, "the reply Claude drafted, on Claude's day")
            // (the sample's two have no change id to take back, so no Undo: the task's Open is there)
            XCTAssertTrue(app.buttons["did-open"].firstMatch.exists, "Open beside the task Claude added")
            XCTAssertTrue(el("claude-cost-bg").label.contains("0.42"), "what the background jobs cost: \(el("claude-cost-bg").label)")
        }
        sleep(1)
        shot("1-today")

        // On its own: every job, its Plan · API chip, the cap, the cloud's jobs
        tab("jobs")
        let spent = el("bg-cap-spent")
        XCTAssertTrue(spent.waitForExistence(timeout: 15), "On its own didn't open")
        find(spent, "no cap line")
        XCTAssertTrue(spent.label.contains("$0.42 of $5"), "this month's spend against the cap: \(spent.label)")
        let sweepApi = app.buttons["job-mode-sweep-api"].firstMatch
        find(sweepApi, "no API chip on the brief")
        XCTAssertTrue(sweepApi.isSelected, "the brief follows the switch: API")
        shot("2-jobs")
        let mailPlan = app.buttons["job-mode-mail-plan"].firstMatch
        find(mailPlan, "no Plan chip on Read new mail")
        mailPlan.tap()
        let moved = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: mailPlan)], timeout: 5) == .completed
        XCTAssertTrue(moved, "Read new mail didn't move onto the plan")
        sleep(1)
        shot("3-mail-on-plan")
        app.buttons["job-mode-mail-api"].firstMatch.tap()
        // the morning plan (on the plan in the sample) and the cloud's jobs, further down
        let morning = app.buttons["job-mode-morning-plan"].firstMatch
        find(morning, "no Plan chip on the morning plan")
        XCTAssertTrue(morning.isSelected, "the morning plan keeps its own pick: Plan")
        find(app.buttons.matching(NSPredicate(format: "identifier == 'cloud-job' AND label CONTAINS 'Daily run'")).firstMatch, "the cloud's Daily run isn't listed")
        sleep(1)
        shot("4-jobs-cloud")

        // What it did, Memory (Claude's rules on top), Setup, Chats
        tab("did")
        shot("5-did")
        tab("memory")
        XCTAssertTrue(el("claude-rules").waitForExistence(timeout: 10), "no Claude's rules in Memory")
        shot("6-memory")
        tab("setup")
        shot("7-setup")
        tab("chats")
        XCTAssertTrue(el("claude-input").waitForExistence(timeout: 10), "Chats has no box to ask in")
        shot("8-chats")
    }

    /// back from a page On its own opened
    private func back() {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1)
    }

    private func find(_ e: XCUIElement, _ why: String) {
        // the page's own list: the iPad's sidebar is one too, sometimes the last, and the drags moved that instead (Dec 22 2026)
        let lists = app.collectionViews.allElementsBoundByIndex.map { (list: $0, width: $0.frame.width) }
        let widest = lists.map(\.width).max() ?? 0
        guard let list = lists.last(where: { $0.width == widest })?.list else { return XCTFail("\(why): no list to scroll") }
        // short held drags, down the page and then back up it: a swipe runs on after the finger, further on a slow Mac, and went past a
        // one-line row (the cap line, Dec 22 2026)
        for down in [true, false] {
            var n = 0
            while !(e.exists && e.isHittable) && n < 20 {
                let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.7 : 0.45))
                let to = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.45 : 0.7))
                from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0.2)
                n += 1
            }
            if e.exists && e.isHittable { return }
        }
        XCTFail(why)
    }

    /// Dec 22 2026: his automations with their switch and a run's Undo; a job's page (times, his words, the prompt it last sent); a cloud
    /// job's change, kept for the daily run and dropped again
    func testAutomationsAndEveryJobOpen() {
        openClaude()
        tab("jobs")
        let auto = app.buttons["auto-tutor-worksheets-k3v9qa"].firstMatch
        XCTAssertTrue(el("bg-mode").waitForExistence(timeout: 15), "On its own didn't open")
        find(auto, "his automations aren't in On its own")
        XCTAssertTrue(auto.label.contains("An email from Ms Rao about worksheet with a file comes in"), "what starts it, in words: \(auto.label)")
        shot("11-automations")
        // the one that is off, switched on: it says its next Sunday
        let sunday = app.switches["auto-on-sunday-look-m2x7pd"].firstMatch
        find(sunday, "no switch on Sunday look")
        XCTAssertEqual(sunday.value as? String, "0", "Sunday look starts off")
        sunday.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).tap()
        let turned = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: sunday)], timeout: 8) == .completed
        XCTAssertTrue(turned, "Sunday look didn't switch on")
        XCTAssertTrue(app.buttons["auto-sunday-look-m2x7pd"].firstMatch.label.contains("next"), "a timed one on says when it runs next")

        find(auto, "his automation can't be opened")
        auto.tap()
        XCTAssertTrue(app.navigationBars["Tutor worksheets"].waitForExistence(timeout: 10), "the automation didn't open")
        sleep(1)
        shot("12-automation")
        let undo = app.buttons["run-undo"].firstMatch
        find(undo, "no Undo on the run that added a task")
        undo.tap()
        XCTAssertTrue(app.staticTexts["run-undone"].firstMatch.waitForExistence(timeout: 15), "the run wasn't taken back")
        shot("13-run-undone")
        back()

        let brief = app.buttons["job-open-sweep"].firstMatch
        find(brief, "the brief has no page to open")
        brief.tap()
        XCTAssertTrue(app.navigationBars["Morning and evening brief"].waitForExistence(timeout: 10), "the brief's page didn't open")
        XCTAssertTrue(el("sweep-time-1").waitForExistence(timeout: 5), "the brief's two times")
        sleep(1)
        shot("14-brief-job")
        let prompt = app.buttons["job-prompt"].firstMatch
        find(prompt, "no prompt it last sent")
        prompt.tap()
        // it opens at the foot of the page: below the edge of an iPad's
        sleep(1)
        find(app.staticTexts["job-prompt-text"].firstMatch, "the prompt doesn't open")
        shot("15-brief-prompt")
        back()

        let daily = app.buttons.matching(NSPredicate(format: "identifier == 'cloud-job' AND label CONTAINS 'Daily run'")).firstMatch
        find(daily, "the cloud's Daily run can't be opened")
        daily.tap()
        XCTAssertTrue(app.navigationBars["Daily run"].waitForExistence(timeout: 10), "the cloud job didn't open")
        let on = app.switches["cloud-on"].firstMatch
        XCTAssertTrue(on.waitForExistence(timeout: 5), "no switch on the cloud job")
        on.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let drop = app.buttons["cloud-drop"].firstMatch
        XCTAssertTrue(drop.waitForExistence(timeout: 8), "the change isn't kept for the daily run")
        shot("16-cloud-waits")
        drop.tap()
        XCTAssertTrue(drop.waitForNonExistence(timeout: 8), "the change wasn't dropped")
    }

    func testHomesClaudeCardOpensIt() {
        if phone {
            let go = app.tabBars.buttons["Go"].firstMatch
            XCTAssertTrue(go.waitForExistence(timeout: 15), "no Go tab")
            go.tap()
        }
        // Home: a row in the iPad's sidebar, a tile in the iPhone's Go (both "sidebar-Home")
        let home = el("sidebar-Home")
        _ = home.waitForExistence(timeout: 10)
        var swipes = 0
        while !(home.exists && home.isHittable) && swipes < 6 && phone { app.scrollViews.firstMatch.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(home.exists, "no Home to open")
        home.tap()
        // in the day brief, which the two lines under the greeting open
        let open = el("home-claude-open")
        XCTAssertTrue(el("home-sum").waitForExistence(timeout: 15), "Home's sky has no lines")
        el("home-sum").tap()
        XCTAssertTrue(open.waitForExistence(timeout: 15), "Home has no Claude card")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "home-claude-need").count >= 1, "the brief's top need on Home")
        sleep(1)
        shot("9-home-card")
        open.tap()
        XCTAssertTrue(app.buttons["claude-tab-today"].firstMatch.waitForExistence(timeout: 10), "Open Claude didn't open the place")
        shot("10-from-home")
    }
}

class ClaudePlacePhoneTests: ClaudePlacePadTests {
    override class var forPhone: Bool { true }
}

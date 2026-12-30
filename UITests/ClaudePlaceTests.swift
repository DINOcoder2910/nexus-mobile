// covers: Sources/Claude/{ClaudePlace,ClaudeDay,ClaudeJobsList,ClaudeJobPages,ClaudeNow,DayBriefCard,ClaudeMemoryView,ClaudeMemoryTab,ClaudeDid,ClaudeSetup}.swift, Sources/Screens/{HomeView,PhoneLauncher}.swift, Sources/Shell/PhoneGoTab.swift, Sources/Notices/*.swift, NC/{Automations,RulesParts,ClaudeDay,ClaudeJobs,SidebarLayout,SampleFolder}.swift
import XCTest
import UIKit

/// The Claude place (Dec 21 2026, the laptop's Claude place: desktop/src/claude/Place.tsx), on sample data: the iPad sidebar's Claude
/// row and the iPhone Go's Claude tile open it on Today (this morning's brief: its headline, what needs you, what Claude did for you
/// with Undo, worth knowing; beside it Claude's day; ClaudeDayTests has the thread); On its own lists every job, All background work has
/// this month's $0.42 of the $5 cap, a job's own column its Plan · API chip (the morning plan on the plan, the rest on the key), and a
/// tap moves Read new mail onto the plan and back (claude/background.json); What it did, Memory (with Claude's rules), Setup and Chats;
/// each tab and a picked job in dark; and Home's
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
        XCTAssertTrue(app.claudePlaceTabs.waitForExistence(timeout: 10), "the Claude place didn't open")
    }

    func tab(_ id: String) {
        app.claudeTab(id)
    }

    func testTheClaudePlace() {
        openClaude()
        // Today: this morning's brief
        let head = el("sweep-headline")
        XCTAssertTrue(head.waitForExistence(timeout: 15), "no brief headline")
        XCTAssertTrue(head.label.contains("redox worksheet Monday"), "the brief's headline: \(head.label)")
        XCTAssertEqual(app.buttons.matching(identifier: "sweep-need").count, 2, "what needs you")
        XCTAssertTrue(app.claudeTabIsOpen("today", "Today"), "Today is the tab it opens on")
        XCTAssertTrue(el("claude-status").label.contains("next brief"), "the line says when the next brief comes: \(el("claude-status").label)")
        if !phone {
            XCTAssertTrue(app.staticTexts["Drafted a reply to Ms Rao in Gmail"].firstMatch.exists, "the reply Claude drafted, on Claude's day")
            // (the sample's two have no change id to take back, so no Undo: the task's Open is there)
            XCTAssertTrue(app.buttons["did-open"].firstMatch.exists, "Open beside the task Claude added")
            XCTAssertTrue(el("claude-cost-bg").label.contains("0.42"), "what the background jobs cost: \(el("claude-cost-bg").label)")
        }
        sleep(1)
        shot("1-today")

        // On its own: the cap (at the side, or a sheet from the list's first line), then every job; its Plan · API chip is in its own column
        tab("jobs")
        XCTAssertTrue(jobs.waitForExistence(timeout: 15), "On its own didn't open")
        let ways = app.buttons["claude-background"].firstMatch
        let sheet = ways.waitForExistence(timeout: 3)
        XCTAssertTrue(sheet || !phone, "the iPhone has no way to All background work")
        if sheet { ways.tap() }
        let spent = el("bg-cap-spent")
        XCTAssertTrue(spent.waitForExistence(timeout: 10), "no cap line")
        XCTAssertTrue(spent.label.contains("$0.42 of $5"), "this month's spend against the cap: \(spent.label)")
        XCTAssertTrue(el("bg-mode").exists, "no Plan or API for them all")
        shot("2-background")
        if sheet { app.buttons["Done"].firstMatch.tap(); sleep(1) }
        shot("2-jobs")
        pick("job-open-sweep", "Morning and evening brief")
        let sweepApi = app.buttons["job-mode-sweep-api"].firstMatch
        find(sweepApi, "no API chip on the brief", in: el("detail"))
        XCTAssertTrue(sweepApi.isSelected, "the brief follows the switch: API")
        back()
        pick("job-open-mail", "Read new mail")
        let mailPlan = app.buttons["job-mode-mail-plan"].firstMatch
        find(mailPlan, "no Plan chip on Read new mail", in: el("detail"))
        mailPlan.tap()
        let moved = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: mailPlan)], timeout: 5) == .completed
        XCTAssertTrue(moved, "Read new mail didn't move onto the plan")
        sleep(1)
        shot("3-mail-on-plan")
        app.buttons["job-mode-mail-api"].firstMatch.tap()
        back()
        // the morning plan (on the plan in the sample) and the cloud's jobs, further down
        pick("job-open-morning", "Draft a morning plan by itself")
        let morning = app.buttons["job-mode-morning-plan"].firstMatch
        find(morning, "no Plan chip on the morning plan", in: el("detail"))
        XCTAssertTrue(morning.isSelected, "the morning plan keeps its own pick: Plan")
        back()
        find(app.buttons.matching(NSPredicate(format: "identifier == 'cloud-job' AND label CONTAINS 'Daily run'")).firstMatch, "the cloud's Daily run isn't listed")
        sleep(1)
        shot("4-jobs-cloud")

        // What it did, Memory (Claude's rules as text), Setup (its parts), Chats
        tab("did")
        XCTAssertTrue(el("claude-did-history").waitForExistence(timeout: 10) || el("claude-did-list").exists, "What it did didn't open")
        shot("5-did")
        tab("memory")
        openRules()
        XCTAssertTrue(app.buttons["claude-rules-part"].firstMatch.waitForExistence(timeout: 10), "Claude's rules don't show as text")
        shot("6-rules")
        app.buttons["claude-rules-edit"].firstMatch.tap()
        XCTAssertTrue(el("claude-rules-text").waitForExistence(timeout: 10), "Edit didn't open the rules")
        app.navigationBars["Claude’s rules"].buttons.element(boundBy: 0).tap()
        sleep(1)
        if app.buttons["Done"].firstMatch.exists { app.buttons["Done"].firstMatch.tap(); sleep(1) }
        shot("6-memory")
        tab("setup")
        for part in ["which", "engines", "models", "usage"] {
            let row = app.buttons["claude-setup-\(part)"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10), "no \(part) in Setup")
            row.tap()
            sleep(1)
            if part == "usage" { XCTAssertTrue(el("usage.api.main").waitForExistence(timeout: 10), "Usage didn't open") }
            shot("7-setup-\(part)")
            if phone { app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(1) }
        }
        tab("chats")
        if phone {
            // (the list first: the sample has a chat from the laptop)
            XCTAssertTrue(el("claude-chats-list").waitForExistence(timeout: 10), "Chats has no list")
            shot("8-chats-list")
            app.buttons["claude-new-chat"].firstMatch.tap()
        }
        XCTAssertTrue(el("claude-input").waitForExistence(timeout: 10), "Chats has no box to ask in")
        shot("8-chats")
    }

    /// Every tab, and a picked job, in dark.
    func testTheTabsInDark() {
        app.terminate()
        app.launchArguments += ["-NexusTestDark"]
        app.launch()
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 30), "Today isn't up in dark")
        openClaude()
        sleep(1)
        shot("dark-1-today")
        tab("did")
        shot("dark-2-did")
        tab("jobs")
        XCTAssertTrue(jobs.waitForExistence(timeout: 15), "On its own didn't open")
        shot("dark-3-jobs")
        pick("job-open-sweep", "Morning and evening brief")
        sleep(1)
        shot("dark-4-job")
        back()
        let ways = app.buttons["claude-background"].firstMatch
        if ways.exists {
            ways.tap()
            XCTAssertTrue(el("bg-cap-spent").waitForExistence(timeout: 10), "All background work didn't open")
            shot("dark-5-background")
            app.buttons["Done"].firstMatch.tap()
            sleep(1)
        }
        tab("memory")
        sleep(1)
        shot("dark-6-memory")
        tab("setup")
        shot("dark-7-setup")
    }

    private var jobs: XCUIElement { el("claude-jobs-list") }

    /// a job's row, pressed: its name stands at the side, or on its own page
    private func pick(_ id: String, _ name: String) {
        let row = app.buttons[id].firstMatch
        find(row, "\(name) isn't in On its own")
        // (its words, not the gap before its time)
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        opened(name)
    }

    private func opened(_ name: String) {
        let title = app.staticTexts.matching(NSPredicate(format: "identifier == 'detail-title' AND label == %@", name)).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10), "\(name) didn't open")
    }

    /// the rules at the side, or as a sheet where the side has no room
    private func openRules() {
        let ways = app.buttons["claude-rules"].firstMatch
        if ways.waitForExistence(timeout: 5) { ways.tap() }
        XCTAssertTrue(el("claude-rules-title").waitForExistence(timeout: 10), "no Claude's rules in Memory")
    }

    /// away from what On its own opened: Back on the iPhone's page, the cross at the iPad's side
    private func back() {
        let close = app.buttons["detail-close"].firstMatch
        if close.exists { close.tap() } else { app.navigationBars.buttons.element(boundBy: 0).tap() }
        sleep(1)
    }

    private func find(_ e: XCUIElement, _ why: String, in place: XCUIElement? = nil) {
        let list = place ?? jobs
        guard list.waitForExistence(timeout: 5) else { return XCTFail("\(why): nothing to scroll") }
        // short held drags, down the page and then back up it: a swipe runs on after the finger, further on a slow Mac, and went past a
        // one-line row (the cap line, Dec 22 2026)
        // (a row under the iPhone's tab bar says it can be pressed, and the press goes to the tab)
        for down in [true, false] {
            var n = 0
            while !(e.exists && e.isHittable && !(phone && e.frame.midY > app.frame.height * 0.86)) && n < 20 {
                let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: down ? 0.7 : 0.45))
                let to = list.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: down ? 0.45 : 0.7))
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
        XCTAssertTrue(jobs.waitForExistence(timeout: 15), "On its own didn't open")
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
        opened("Tutor worksheets")
        sleep(1)
        shot("12-automation")
        let undo = app.buttons["run-undo"].firstMatch
        find(undo, "no Undo on the run that added a task", in: el("detail"))
        undo.tap()
        XCTAssertTrue(app.staticTexts["run-undone"].firstMatch.waitForExistence(timeout: 15), "the run wasn't taken back")
        shot("13-run-undone")
        back()

        pick("job-open-sweep", "Morning and evening brief")
        XCTAssertTrue(el("sweep-time-1").waitForExistence(timeout: 5), "the brief's two times")
        sleep(1)
        shot("14-brief-job")
        let prompt = app.buttons["job-prompt"].firstMatch
        find(prompt, "no prompt it last sent", in: el("detail"))
        prompt.tap()
        // it opens at the foot of the page: below the edge of an iPad's
        sleep(1)
        find(app.staticTexts["job-prompt-text"].firstMatch, "the prompt doesn't open", in: el("detail"))
        shot("15-brief-prompt")
        back()

        let daily = app.buttons.matching(NSPredicate(format: "identifier == 'cloud-job' AND label CONTAINS 'Daily run'")).firstMatch
        find(daily, "the cloud's Daily run can't be opened")
        daily.tap()
        opened("Daily run")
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
        XCTAssertTrue(app.claudePlaceTabs.waitForExistence(timeout: 10), "Open Claude didn't open the place")
        shot("10-from-home")
    }
}

class ClaudePlacePhoneTests: ClaudePlacePadTests {
    override class var forPhone: Bool { true }
}

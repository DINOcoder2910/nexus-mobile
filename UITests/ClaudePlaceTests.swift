// covers: Sources/Claude/{ClaudePlace,ClaudeDay,ClaudeJobsList,ClaudeNow,DayBriefCard,ClaudeMemoryView}.swift, Sources/Screens/{HomeView,PhoneLauncher}.swift, Sources/Shell/PhoneGoTab.swift, Sources/Notices/*.swift, NC/{ClaudeDay,ClaudeJobs,SidebarLayout,SampleFolder}.swift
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

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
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
        XCTAssertTrue(spent.waitForExistence(timeout: 10), "no cap line")
        XCTAssertTrue(spent.label.contains("$0.42 of $5"), "this month's spend against the cap: \(spent.label)")
        XCTAssertTrue(app.buttons["job-mode-sweep-api"].firstMatch.isSelected, "the brief follows the switch: API")
        shot("2-jobs")
        let mailPlan = app.buttons["job-mode-mail-plan"].firstMatch
        XCTAssertTrue(mailPlan.waitForExistence(timeout: 5), "no Plan chip on Read new mail")
        mailPlan.tap()
        let moved = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: mailPlan)], timeout: 5) == .completed
        XCTAssertTrue(moved, "Read new mail didn't move onto the plan")
        sleep(1)
        shot("3-mail-on-plan")
        app.buttons["job-mode-mail-api"].firstMatch.tap()
        // the morning plan (on the plan in the sample) and the cloud's jobs, further down
        let list = app.collectionViews.element(boundBy: app.collectionViews.count - 1)
        let cloud = app.staticTexts["Daily run"].firstMatch
        var n = 0
        while !(cloud.exists && cloud.isHittable) && n < 8 { list.swipeUp(velocity: .slow); n += 1 }
        XCTAssertTrue(cloud.exists, "the cloud's Daily run isn't listed")
        XCTAssertTrue(app.buttons["job-mode-morning-plan"].firstMatch.isSelected, "the morning plan keeps its own pick: Plan")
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
        let open = el("home-claude-open")
        var n = 0
        while !(open.exists && open.isHittable) && n < 4 { app.scrollViews.firstMatch.swipeUp(velocity: .slow); n += 1 }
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

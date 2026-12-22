// covers: Sources/Screens/{InboxFiling,WorkstreamView,HomeView,PlannerView,TodayParts}.swift, Sources/Calendar/{PlaceTasks,CalendarGrids}.swift, Sources/Claude/DuetChangesSection.swift, Sources/Screens/ActionsView.swift, Sources/Study/{StudyTools,StudyPage}.swift
import XCTest

/// The laptop's features the iPad lacked (Dec 4 2026, "Close the gaps between iPad and laptop"), on sample data: the Inbox's
/// "File in <subject>", Move to… and "File N where they point"; ticks on Planner deadline chips, key dates and Calendar blocks;
/// Place tasks rows that open, tick and plan; Settings › Changed by Claude Duet; the Grapher on Physics' Study page. The
/// screenshots ("gaps-…") are printed in the UI check log. Skips itself on the iPhone.
final class GapsPadTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func launch(_ args: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        // a cold simulator can drop the first tap (docs/ci-lessons.md, Nov 22)
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 20) {
            sample.tap()
            if sample.waitForExistence(timeout: 3) { sample.tap() }
        }
        if args.isEmpty { XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "Today isn't up") } else { sleep(3) }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
    }

    /// Taps an element in a list, scrolling the list until it can be tapped.
    func tap(_ id: String, _ why: String, in list: XCUIElement? = nil) {
        let e = el(id)
        _ = e.waitForExistence(timeout: 8)
        let l = list ?? app.collectionViews.firstMatch
        var downs = 0
        for _ in 0..<14 {
            if e.exists && e.isHittable { break }
            if e.exists {
                if e.frame.midY < l.frame.midY { l.swipeDown() } else { l.swipeUp() }
            } else if downs < 4 {
                l.swipeDown(); downs += 1
            } else {
                l.swipeUp()
            }
            sleep(1)
        }
        XCTAssertTrue(e.waitForExistence(timeout: 5), why)
        e.tap()
        sleep(2)
    }

    func testInboxFilingAndTicks() {
        launch()

        // Home: the Inbox card's rows file where their words point
        tap("sidebar-Home", "no Home in the sidebar")
        XCTAssertTrue(el("inbox-file").waitForExistence(timeout: 10), "Home's Inbox rows have no File in <subject>")
        shot("gaps-home-inbox")

        // the Inbox: File in, Move to…, File 2 where they point (one Undo)
        tapSidebarRow("sidebar-Inbox", in: app)
        sleep(2)
        XCTAssertTrue(el("inbox-file").waitForExistence(timeout: 10), "the Inbox has no File in <subject>")
        XCTAssertTrue(el("inbox-move").exists, "the Inbox has no Move to…")
        let all = el("inbox-file-all")
        XCTAssertTrue(all.waitForExistence(timeout: 5), "the Inbox has no File N where they point")
        shot("gaps-inbox")
        el("inbox-move").tap()
        sleep(1)
        shot("gaps-inbox-move-menu")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.9)).tap() // the menu away
        sleep(1)
        all.tap()
        sleep(2)
        XCTAssertFalse(el("inbox-file").exists, "File N where they point left a task that points at a subject")
        shot("gaps-inbox-filed")

        // the Planner: deadline chips tick
        tap("sidebar-Planner", "no Planner in the sidebar")
        sleep(2)
        shot("gaps-planner")

        // the Calendar: task blocks tick; Place tasks rows open, tick and plan
        tap("sidebar-Calendar", "no Calendar in the sidebar")
        let place = app.buttons["Place tasks"].firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 10), "the Calendar has no Place tasks")
        place.tap()
        sleep(2)
        XCTAssertTrue(el("place-open").waitForExistence(timeout: 8), "Place tasks has no rows that open")
        XCTAssertTrue(el("place-at").exists, "Place tasks rows have no Plan at a time")
        shot("gaps-calendar-place")
        el("place-open").tap()
        sleep(2)
        shot("gaps-calendar-place-opened")
    }

    /// History (Dec 10: what Claude did moved out of Settings): Settings › What Claude did opens History on Claude, Duet's change with
    /// Undo; the sidebar foot's History, Nexus updates lists what this iPad gained
    func testWhatClaudeDidInHistory() {
        launch()
        // Settings is an icon at the sidebar's foot (the new look)
        let settings = app.buttons["sidebar-Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10), "no Settings icon at the sidebar's foot")
        settings.tap()
        let link = el("settings-history")
        _ = link.waitForExistence(timeout: 10)
        for _ in 0..<24 where !(link.exists && link.isHittable) { app.swipeUp() }
        sleep(1)
        shot("gaps-settings-history-link")
        XCTAssertTrue(link.isHittable, "Settings has no What Claude did line to History")
        link.tap()
        let undo = el("action-undo-dsmp1")
        XCTAssertTrue(undo.waitForExistence(timeout: 15), "History › Claude has no Duet change with Undo")
        sleep(1)
        shot("gaps-history-claude")
        // the sidebar foot's History, Nexus updates
        let history = app.buttons["sidebar-history"].firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 10), "no History icon at the sidebar's foot")
        history.tap()
        let nexus = app.buttons["Nexus updates"].firstMatch
        XCTAssertTrue(nexus.waitForExistence(timeout: 10), "History has no Nexus updates")
        nexus.tap()
        sleep(1)
        shot("gaps-history-nexus-updates")
    }

    func testGrapherOnPhysicsStudy() {
        launch(["-NexusTestPhysics"])
        tap("sidebar-Study", "no Study row")
        tap("study-page-physics-hl", "no Study page row for Physics HL", in: app.collectionViews.element(boundBy: 1))
        sleep(2)
        let grapher = app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Grapher'")).firstMatch
        var tries = 0
        while !(grapher.exists && grapher.isHittable) && tries < 8 { app.collectionViews.firstMatch.swipeUp(velocity: .slow); tries += 1 }
        XCTAssertTrue(grapher.exists, "Physics' Study page has no Grapher")
        shot("gaps-study-grapher-row")
        grapher.tap()
        // the page is the laptop's own (900 KB with three.js): wait for its words, as StudyPadTests waits for the chemistry tools
        XCTAssertTrue(app.webViews.firstMatch.staticTexts.firstMatch.waitForExistence(timeout: 30), "the Grapher page stayed blank")
        sleep(2)
        shot("gaps-grapher")
    }
}

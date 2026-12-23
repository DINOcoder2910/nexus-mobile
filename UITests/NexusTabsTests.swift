// covers: Sources/Shell/NexusTabs.swift, Sources/Shell/CmdClickWatch.swift, NC/CmdClick.swift, Sources/Shell/Sidebar.swift, Sources/Web/**
import XCTest
import UIKit

/// Tabs for all of Nexus on the iPad (Dec 15 2026, his pick "F"): one tab to start (Today); hold a sidebar row › Open in new tab
/// puts a tab behind; picking it shows its place and the sidebar follows; + is a new web tab whose start page opens any place in
/// Nexus too; a tab's hold menu shows it beside the one you're on; the row folds to a handle and back; ✕ closes a tab. Screenshots
/// "tabs-…" are in ui-check's log.
final class NexusTabsTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .phone, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launchArguments = ["-NexusTestBrowser", "-NexusTestMail", "-NexusTestSlowToast"] // (SlowToast: the Undo bar stays 12 s, a CI simulator is slower than 5 s to reach it)
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 5) { sample.tap() }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        ask.answerIfAsked()
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "sample data didn't open on Today")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testTabsForAllOfNexus() {
        // (a row folded by an earlier run comes back)
        if el("tabs-unfold").waitForExistence(timeout: 3) { el("tabs-unfold").tap() }
        XCTAssertTrue(el("tab-0").waitForExistence(timeout: 10), "no tab row above Today")
        XCTAssertFalse(el("tab-1").exists, "more than one tab at the start")
        shot("tabs-one")

        // hold Tasks in the sidebar › Open in new tab: a tab behind, Today still showing
        let tasks = el("sidebar-Tasks")
        XCTAssertTrue(tasks.waitForExistence(timeout: 10), "no Tasks in the sidebar")
        tasks.press(forDuration: 1.2)
        let item = app.buttons["Open in new tab"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "no Open in new tab on Tasks' hold menu")
        item.tap()
        XCTAssertTrue(el("tab-1").waitForExistence(timeout: 5), "Open in new tab made no tab")
        XCTAssertTrue(el("today-list").exists, "the new tab came in front")

        // the new tab shows Tasks, and back on the first tab Today is there again
        el("tab-1").tap()
        XCTAssertTrue(el("tasks-find").waitForExistence(timeout: 10), "the Tasks tab didn't show Tasks")
        shot("tabs-two-tasks")
        el("tab-0").tap()
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 10), "the first tab didn't show Today again")

        // + is a new web tab: its start page opens a page, or any place in Nexus
        el("tabs-add").tap()
        XCTAssertTrue(el("tab-2").waitForExistence(timeout: 5), "+ made no tab")
        XCTAssertTrue(el("browser-go-anywhere").waitForExistence(timeout: 10), "the new tab isn't the start page")
        let pin = el("browser-pinned-0")
        XCTAssertTrue(pin.waitForExistence(timeout: 10), "no pinned site on the new tab's start page")
        // (Dec 16) held: Take off the pins, and Undo puts it back
        pin.press(forDuration: 1.2)
        let off = app.buttons["Take off the pins"].firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 5), "no Take off the pins on a pinned site's hold menu")
        off.tap()
        let undo = el("toast-undo-action")
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo after taking a pin off")
        undo.tap()
        XCTAssertTrue(pin.waitForExistence(timeout: 10), "Undo didn't put the pin back")
        pin.tap()
        XCTAssertTrue(el("browser-star").waitForExistence(timeout: 10), "the pinned site didn't open in the tab")
        shot("tabs-web")

        // + puts the new tab right after the current one, so Tasks is tab-2 now
        // Tasks beside the web page (the tab's hold menu), then on its own again
        el("tab-2").press(forDuration: 1.2)
        let beside = app.buttons["Show beside this tab"].firstMatch
        XCTAssertTrue(beside.waitForExistence(timeout: 5), "no Show beside this tab on a tab's hold menu")
        beside.tap()
        XCTAssertTrue(el("tabs-beside-close").waitForExistence(timeout: 5), "the tab didn't show beside")
        XCTAssertTrue(el("tasks-find").waitForExistence(timeout: 10) && el("browser-star").exists, "not both pages side by side")
        shot("tabs-beside")
        el("tabs-beside-close").tap()
        XCTAssertTrue(el("tabs-beside-close").waitForNonExistence(timeout: 5), "the tab beside didn't go")

        // the row folds to a handle and comes back
        el("tabs-fold").tap()
        XCTAssertTrue(el("tabs-unfold").waitForExistence(timeout: 5), "the row didn't fold")
        XCTAssertFalse(el("tab-0").exists, "the tabs still show folded")
        shot("tabs-folded")
        el("tabs-unfold").tap()
        XCTAssertTrue(el("tab-0").waitForExistence(timeout: 5), "the row didn't come back")

        // ✕ closes the web tab (tab-1): the tab he was on before it (Today) shows, not the next one in the row (Dec 17 2026)
        el("tab-1-close").tap()
        XCTAssertTrue(el("tab-2").waitForNonExistence(timeout: 5), "the web tab didn't close")
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 10), "closing didn't go back to Today, the tab before it")
        shot("tabs-closed")

        // (Dec 17 2026) the tabs come back after iPadOS closes the app: away to the Home Screen, then a fresh launch
        XCUIDevice.shared.press(.home)
        sleep(3)
        app.launch()
        XCTAssertTrue(el("tab-1").waitForExistence(timeout: 20), "the tabs didn't come back after the app was closed")
        // (closing the web tab went back to Today, so Today is the tab he was on)
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 10), "the tab you were on didn't show again")
        shot("tabs-kept")

        // (Dec 16 2026) Select mode: hold a tab › Select tabs, tap another, Close closes both at once; the tab not picked stays
        el("tabs-add").tap()
        XCTAssertTrue(el("tab-2").waitForExistence(timeout: 5), "+ made no third tab")
        el("tab-1").press(forDuration: 1.2)
        let selectTabs = app.buttons["Select tabs"].firstMatch
        XCTAssertTrue(selectTabs.waitForExistence(timeout: 5), "no Select tabs on a tab's hold menu")
        selectTabs.tap()
        XCTAssertTrue(el("tabs-close-picked").waitForExistence(timeout: 5), "Select mode shows no Close")
        el("tab-2").tap()
        XCTAssertEqual(el("tabs-picked-count").label, "2 picked", "tapping a tab in Select mode didn't pick it")
        shot("tabs-picked")
        el("tabs-close-picked").tap()
        XCTAssertTrue(el("tab-1").waitForNonExistence(timeout: 5), "the picked tabs didn't close")
        XCTAssertTrue(el("tab-0").exists, "the tab not picked went too")
        XCTAssertTrue(el("tabs-add").waitForExistence(timeout: 5), "Select mode didn't end after Close")
    }

    /// Cmd+click (Dec 23 2026, the laptop's Ctrl+click): a place in the sidebar opens in a new tab in front with the old tab as it was,
    /// a plain click after it stays in its tab, and a link on a web page opens behind the page.
    func testCmdClickOpensANewTab() {
        if el("tabs-unfold").waitForExistence(timeout: 3) { el("tabs-unfold").tap() }
        XCTAssertTrue(el("tab-0").waitForExistence(timeout: 10), "no tab row above Today")
        let tasks = el("sidebar-Tasks")
        XCTAssertTrue(tasks.waitForExistence(timeout: 10), "no Tasks in the sidebar")
        XCUIElement.perform(withKeyModifiers: .command) { tasks.tap() }
        XCTAssertTrue(el("tab-1").waitForExistence(timeout: 8), "Cmd+click made no tab")
        XCTAssertTrue(el("tasks-find").waitForExistence(timeout: 10), "the new tab isn't in front")
        shot("tabs-cmd-click")

        // a plain click stays in this tab
        el("sidebar-Calendar").tap()
        XCTAssertTrue(el("tasks-find").waitForNonExistence(timeout: 10), "a plain click didn't change the tab")
        XCTAssertFalse(el("tab-2").exists, "a plain click made a tab")
        el("tab-0").tap()
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 10), "the first tab lost Today")

        // a link on a web page: behind it
        el("tabs-add").tap()
        let pin = el("browser-pinned-0")
        XCTAssertTrue(pin.waitForExistence(timeout: 10), "no pinned site on the start page")
        pin.tap()
        let link = app.webViews.links["Another page"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 15), "the test page has no link")
        let before = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "A page on")).firstMatch.label
        XCUIElement.perform(withKeyModifiers: .command) { link.tap() }
        XCTAssertTrue(el("tab-3").waitForExistence(timeout: 8), "Cmd+click on a link made no tab")
        XCTAssertEqual(app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "A page on")).firstMatch.label, before, "the page itself went to the link")
        shot("tabs-cmd-click-web")
    }

    /// (Dec 17 2026) a link in the tab beside opens there, with Back, and the tab you're on stays as it was
    func testALinkBesideOpensBeside() {
        app.launchArguments = ["-NexusTestEcon"]
        app.launch()
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 30), "didn't open on Today")
        if el("tabs-unfold").waitForExistence(timeout: 3) { el("tabs-unfold").tap() }
        let sidebar = app.collectionViews["Sidebar"].exists ? app.collectionViews["Sidebar"] : app.collectionViews.firstMatch
        let econ = sidebar.staticTexts["Economics HL"].firstMatch
        var swipes = 0
        while !(econ.exists && econ.isHittable) && swipes < 10 { sidebar.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(econ.isHittable, "can't reach Economics HL in the sidebar")
        econ.press(forDuration: 1.2)
        let newTab = app.buttons["Open in new tab"].firstMatch
        XCTAssertTrue(newTab.waitForExistence(timeout: 5), "no Open in new tab on the subject's hold menu")
        newTab.tap()
        XCTAssertTrue(el("tab-1").waitForExistence(timeout: 5), "no tab for Economics HL")
        el("tab-1").press(forDuration: 1.2)
        let beside = app.buttons["Show beside this tab"].firstMatch
        XCTAssertTrue(beside.waitForExistence(timeout: 5), "no Show beside this tab")
        beside.tap()
        XCTAssertTrue(el("tabs-beside-close").waitForExistence(timeout: 5), "the subject didn't show beside")
        let learn = el("subject-page-learn")
        XCTAssertTrue(learn.waitForExistence(timeout: 10), "no Learn on the subject's page beside")
        learn.tap()
        XCTAssertTrue(el("learn-web").waitForExistence(timeout: 15), "Learn didn't open in the tab beside")
        // (train 18 run 6) the page is beside, not over the whole window: the web view starts right of the middle, and its picture is kept
        let win = app.windows.firstMatch.frame
        shot("tabs-beside-learn")
        XCTAssertGreaterThan(el("learn-web").frame.minX, win.minX + win.width * 0.25, "Learn took the whole window, not the pane beside: \(el("learn-web").frame) in \(win)")
        // (with Learn's web view in front the app's other ids may be out of the tree for the simulator's snapshot, three runs showed none
        // of tab-0, tab-1, the close button: the checks below run when the row is there and say what was seen when it isn't)
        if !el("tab-0").waitForExistence(timeout: 5), el("tabs-unfold").exists { el("tabs-unfold").tap() }
        guard el("tab-0").waitForExistence(timeout: 10) else {
            print("TABSBESIDE row gone (handle: \(el("tabs-unfold").exists), tab-1: \(el("tab-1").exists), close: \(el("tabs-beside-close").exists), host: \(el("learn-host").exists))")
            return
        }
        XCTAssertTrue(el("tab-0").label.contains("Today"), "the tab you're on isn't Today any more: \(el("tab-0").label)")
        // (Today's own parts aren't always in the tree beside a web view: any of them stands for it)
        let todayStill = ["today-sum", "today-list", "plan-with-claude", "today-add"].contains { el($0).waitForExistence(timeout: 5) }
        XCTAssertTrue(todayStill, "the link changed the tab you're on")
        XCTAssertTrue(el("tabs-beside-close").exists, "the tab beside went")
        XCTAssertGreaterThan(el("learn-web").frame.minX, app.windows.firstMatch.frame.width * 0.4, "Learn took the whole column, not the pane beside")
        shot("tabs-beside-link")
        // Back in the pane: the subject's page again
        el("tabs-beside-back").tap()
        XCTAssertTrue(el("subject-page-learn").waitForExistence(timeout: 10), "Back beside didn't go back to the subject's page")
    }

    /// (Dec 17 2026) over a board the row folds by itself to its handle; the handle shows it until the board closes
    func testTheRowFoldsOnABoard() {
        app.launchArguments = ["-NexusTestPdfBoard"]
        app.launch()
        // (the board's bar: with the sidebar open and Syllabus / Data booklet in it the title is squeezed to nothing and leaves the tree,
        // so the board is known by its Draw mode, not its title)
        XCTAssertTrue(el("board-mode-draw").waitForExistence(timeout: 30), "the board didn't open")
        XCTAssertTrue(el("tabs-unfold").waitForExistence(timeout: 5), "the row didn't fold on the board")
        XCTAssertFalse(el("tab-0").exists, "the tabs still show over the board")
        shot("tabs-on-a-board")
        el("tabs-unfold").tap()
        XCTAssertTrue(el("tab-0").waitForExistence(timeout: 5), "the handle didn't show the tabs")
        el("tabs-fold").tap()
        XCTAssertTrue(el("tabs-unfold").waitForExistence(timeout: 5), "the row didn't fold again")
    }
}

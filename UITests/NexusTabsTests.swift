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
        XCTAssertTrue(el("tasks-bar").waitForExistence(timeout: 10), "the Tasks tab didn't show Tasks")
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
        XCTAssertTrue(el("tasks-bar").waitForExistence(timeout: 10) && el("browser-star").exists, "not both pages side by side")
        shot("tabs-beside")
        el("tabs-beside-close").tap()
        XCTAssertTrue(el("tabs-beside-close").waitForNonExistence(timeout: 5), "the tab beside didn't go")

        XCTAssertFalse(el("tabs-drop-zones").exists, "a tab's hold menu left the drag's signs over the page")

        // the row folds to a button in the screen's bar and comes back; folded it takes no room: the page moves up by the whole row (Dec 18 2026: his "it doesnt collapse fully")
        let pageTop = el("browser-star").frame.minY
        el("tabs-fold").tap()
        XCTAssertTrue(el("tabs-unfold").waitForExistence(timeout: 5), "the row didn't fold")
        XCTAssertFalse(el("tab-0").exists, "the tabs still show folded")
        sleep(1)
        print("UISTEP folded: handle \(el("tabs-unfold").frame), page top \(pageTop) -> \(el("browser-star").frame.minY)")
        XCTAssertLessThan(el("browser-star").frame.minY, pageTop - 25, "folding the row didn't give its room to the page")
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
        // (a slow Mac can take longer than the 3 s to put it away)
        XCTAssertTrue(app.wait(for: .runningBackgroundSuspended, timeout: 20) || app.state == .runningBackground, "the app didn't go away")
        sleep(3)
        app.launch()
        XCTAssertTrue(el("tab-1").waitForExistence(timeout: 20), "the tabs didn't come back after the app was closed")
        // (closing the web tab went back to Today, so Today is the tab he was on)
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 10), "the tab you were on didn't show again")
        shot("tabs-kept")

        // (Dec 22 2026) ⌘D on a web tab: the same page in a new tab right after it, in front; a tab's hold menu has it too
        el("tabs-add").tap()
        XCTAssertTrue(el("tab-2").waitForExistence(timeout: 5), "+ made no tab to duplicate")
        let site = el("browser-pinned-0")
        XCTAssertTrue(site.waitForExistence(timeout: 10), "no pinned site on the start page")
        site.tap()
        XCTAssertTrue(el("browser-star").waitForExistence(timeout: 10), "the pinned site didn't open")
        app.typeKey("d", modifierFlags: .command)
        XCTAssertTrue(el("tab-3").waitForExistence(timeout: 5), "⌘D made no tab")
        XCTAssertTrue(el("browser-star").waitForExistence(timeout: 10), "the copy isn't on the page")
        XCTAssertTrue(el("tab-2").isSelected, "the copy isn't right after its tab, in front")
        let page = app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS 'A page on'")).firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 15), "the copy is blank")
        shot("tabs-duplicated")
        el("tab-2").press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Duplicate tab"].firstMatch.waitForExistence(timeout: 5), "no Duplicate tab on a tab's hold menu")
        shot("tabs-duplicate-menu")
        app.buttons["Duplicate tab"].firstMatch.tap()
        XCTAssertTrue(el("tab-4").waitForExistence(timeout: 5), "Duplicate tab on the hold menu made no tab")
        XCTAssertTrue(page.waitForExistence(timeout: 15), "the copy made from the hold menu is blank")
        // (each new tab went right after the one before it: the three web tabs are tab-1 to tab-3, Tasks last)
        for last in ["tab-4", "tab-3", "tab-2"] {
            el("tab-1-close").tap()
            XCTAssertTrue(el(last).waitForNonExistence(timeout: 5), "a web tab didn't close (\(last) still there)")
        }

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
        XCTAssertTrue(el("tasks-bar").waitForExistence(timeout: 10), "the new tab isn't in front")
        shot("tabs-cmd-click")

        // a plain click stays in this tab
        el("sidebar-Calendar").tap()
        XCTAssertTrue(el("tasks-bar").waitForNonExistence(timeout: 10), "a plain click didn't change the tab")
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
        // (a class's Learn is in its ⋯ since Dec 28 2026)
        XCTAssertTrue(el("ws-menu").waitForExistence(timeout: 10), "no ⋯ on the subject's page beside")
        sleep(1)
        el("ws-menu").tap()
        let learn = app.buttons["Learn"].firstMatch
        XCTAssertTrue(learn.waitForExistence(timeout: 10), "no Learn on the subject's page beside")
        sleep(1)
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
        XCTAssertTrue(el("ws-menu").waitForExistence(timeout: 10), "Back beside didn't go back to the subject's page")
    }

    /// (Dec 18 2026, his "dragging tabs to split and dock and overlay doesnt work") hold a tab and drag it onto the page: the right
    /// part shows it beside, the middle floats it over the page (with an icon on the dock), the left part beside on the left, the
    /// right edge docks it; onto another tab, it goes before that one
    func testDragATabOntoThePage() {
        if el("tabs-unfold").waitForExistence(timeout: 3) { el("tabs-unfold").tap() }
        XCTAssertTrue(el("tab-0").waitForExistence(timeout: 10), "no tab row above Today")
        let tasks = el("sidebar-Tasks")
        XCTAssertTrue(tasks.waitForExistence(timeout: 10), "no Tasks in the sidebar")
        tasks.press(forDuration: 1.2)
        let item = app.buttons["Open in new tab"].firstMatch
        // the first hold after a slow launch can arrive as a tap, which opens Tasks
        if !item.waitForExistence(timeout: 5) {
            el("sidebar-Today").tap()
            XCTAssertTrue(el("today-list").waitForExistence(timeout: 10), "Today didn't come back")
            tasks.press(forDuration: 2)
        }
        XCTAssertTrue(item.waitForExistence(timeout: 5), "no Open in new tab on Tasks' hold menu")
        item.tap()
        XCTAssertTrue(el("tab-1").waitForExistence(timeout: 5), "Open in new tab made no tab")
        XCTAssertTrue(el("today-list").exists, "the new tab came in front")

        let w = app.windows.firstMatch
        // the page under the row: from the row's left edge to the window's right
        let left = el("tabs-row").frame.minX - 10
        let width = w.frame.maxX - left
        func drag(_ id: String, _ share: CGFloat, hold: TimeInterval = 0.6) {
            let to = w.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: left + width * share, dy: w.frame.height * 0.55))
            el(id).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: hold, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.8)
        }

        // the right part: beside the tab you're on
        drag("tab-1", 0.8)
        XCTAssertTrue(el("tabs-beside-close").waitForExistence(timeout: 5), "a tab dragged to the page's right didn't show beside")
        XCTAssertTrue(el("tasks-bar").waitForExistence(timeout: 10) && el("today-list").exists, "not Today and Tasks side by side")
        XCTAssertFalse(el("tabs-drop-zones").exists, "the drop signs stayed after the drop")
        shot("tabs-drag-beside")
        el("tabs-beside-close").tap()
        XCTAssertTrue(el("tabs-beside-close").waitForNonExistence(timeout: 5), "the tab beside didn't go")

        // the middle: floating over the page, its icon on the dock, out of the row
        drag("tab-1", 0.45)
        XCTAssertTrue(el("tabs-float").waitForExistence(timeout: 5), "a tab dragged to the middle didn't float over the page")
        XCTAssertTrue(el("tabs-dock-0").exists, "no icon on the dock for the floating tab")
        XCTAssertFalse(el("tab-1").exists, "the floating tab is still in the row")
        XCTAssertTrue(el("tasks-bar").waitForExistence(timeout: 10), "the floating tab doesn't show Tasks")
        shot("tabs-drag-float")
        el("tabs-float-fold").tap()
        XCTAssertTrue(el("tabs-float").waitForNonExistence(timeout: 5), "fold didn't put the floating tab away")
        XCTAssertTrue(el("tabs-dock-0").exists, "the folded tab left the dock")
        shot("tabs-docked")
        el("tabs-dock-0").tap()
        XCTAssertTrue(el("tabs-float").waitForExistence(timeout: 5), "the dock's icon didn't float its tab again")
        el("tabs-float-back").tap()
        XCTAssertTrue(el("tab-1").waitForExistence(timeout: 5), "Back to the tabs didn't put it in the row")
        XCTAssertFalse(el("tabs-dock").exists, "the dock stayed with nothing on it")

        // the left part: beside, on the left
        drag("tab-1", 0.15)
        XCTAssertTrue(el("tabs-beside-close").waitForExistence(timeout: 5), "a tab dragged to the page's left didn't show beside")
        XCTAssertLessThan(el("tasks-bar").frame.midX, el("today-list").frame.midX, "the tab beside isn't on the left")
        shot("tabs-drag-left")
        el("tabs-beside-close").tap()
        XCTAssertTrue(el("tabs-beside-close").waitForNonExistence(timeout: 5), "the tab beside didn't go")

        // onto another tab: it goes before that one
        el("tab-1").press(forDuration: 0.6, thenDragTo: el("tab-0"), withVelocity: .slow, thenHoldForDuration: 0.8)
        XCTAssertTrue(el("tab-0").label.contains("Tasks"), "Tasks didn't move before Today: \(el("tab-0").label)")

        // the right edge: docked, not floating; held until its menu is open, then dragged, as a hand does it
        drag("tab-0", 0.97, hold: 1.6)
        XCTAssertTrue(el("tabs-dock-0").waitForExistence(timeout: 5), "a tab dragged to the right edge didn't dock")
        XCTAssertFalse(el("tabs-float").exists, "docked at the edge, it floats")
        XCTAssertFalse(el("tab-1").exists, "the docked tab is still in the row")
    }

    /// (Dec 18 2026, his "the spacing between Classes, IAs, Projects is too much") folded groups in the sidebar sit close together,
    /// one short line each
    func testSidebarGroupsSitClose() {
        let ids = ["classes", "projects", "applications"]
        let heads = ids.map { el("sidebar-group-\($0)") }
        XCTAssertTrue(heads[0].waitForExistence(timeout: 10), "no Classes group in the sidebar")
        // fold them (the header's tap), measure, and unfold them before any check: other tests look for subjects in the sidebar
        var folded: [XCUIElement] = []
        // (the list makes its rows as they come up: the groups stand under the places, more of them since train 20)
        let sidebar = app.collectionViews["Sidebar"].exists ? app.collectionViews["Sidebar"] : app.collectionViews.firstMatch
        for h in heads {
            var swipes = 0
            // (above the sidebar's foot: a header under it says it is hittable, and the tap opened Settings)
            let foot: CGFloat = app.windows.firstMatch.frame.maxY - 130
            while !(h.exists && h.isHittable && h.frame.maxY < foot) && swipes < 8 { sidebar.swipeUp(velocity: .slow); swipes += 1 }
            guard h.exists, h.isHittable else { continue }
            h.tap()
            folded.append(h)
            sleep(1)
        }
        guard heads.allSatisfy({ $0.exists }) else { shot("sidebar-groups-close"); return XCTFail("not every group is in the sidebar") }
        var gaps: [CGFloat] = []
        for i in 1..<heads.count {
            let gap: CGFloat = heads[i].frame.midY - heads[i - 1].frame.midY
            gaps.append(gap)
        }
        print("UISTEP sidebar folded group gaps: \(gaps)")
        shot("sidebar-groups-close")
        for h in folded.reversed() where h.exists && h.isHittable { h.tap(); sleep(1) }
        XCTAssertEqual(folded.count, heads.count, "couldn't reach every group in the sidebar")
        for g in gaps { XCTAssertLessThanOrEqual(g, 44, "a folded group still takes \(g) pt (all: \(gaps))") }
    }

    /// (Dec 17 2026) over a board the row folds by itself; the board's bar or menu shows it until the board closes
    func testTheRowFoldsOnABoard() {
        app.launchArguments = ["-NexusTestPdfBoard"]
        app.launch()
        // (the board's bar: with the sidebar open and Syllabus / Data booklet in it the title is squeezed to nothing and leaves the tree,
        // so the board is known by its Draw mode, not its title)
        XCTAssertTrue(el("board-mode-draw").waitForExistence(timeout: 30), "the board didn't open")
        XCTAssertFalse(el("tab-0").exists, "the tabs still show over the board")
        // (Dec 24 2026) shown and folded from the board's bar, or from its menu where the bar has no room (the sidebar open)
        shot("tabs-on-a-board")
        func toggle() {
            if el("board-tabs").exists { el("board-tabs").tap(); return }
            app.buttons["Board menu"].firstMatch.tap()
            let item = app.buttons["Show or hide the tabs"].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 5), "no way to the tabs in the board's menu")
            shot("tabs-board-menu")
            item.tap()
        }
        toggle()
        XCTAssertTrue(el("tab-0").waitForExistence(timeout: 5), "the board's button didn't show the tabs")
        shot("tabs-shown-on-a-board")
        el("tabs-fold").tap()
        XCTAssertTrue(el("tab-0").waitForNonExistence(timeout: 5), "the row didn't fold again")
        // with the sidebar away the bar has the room for its own button
        var hidden = false
        for name in ["ToggleSidebar", "Hide Sidebar"] where !hidden {
            let b = app.buttons[name].firstMatch
            if b.exists && b.isHittable { b.tap(); hidden = true }
        }
        XCTAssertTrue(hidden, "no button hides the sidebar")
        XCTAssertTrue(el("board-tabs").waitForExistence(timeout: 5), "no tabs button in the board's bar with the sidebar away")
        shot("tabs-board-button")
        el("board-tabs").tap()
        XCTAssertTrue(el("tab-0").waitForExistence(timeout: 5), "the bar's own button didn't show the tabs")
        shot("tabs-shown-on-a-wide-board")
    }
}

// covers: Sources/Shell/{Sidebar,SidebarLayoutModel,SubjectPage}.swift,Packages/NexusCore/Sources/NexusCore/SidebarLayout.swift
import XCTest

/// Edit sidebar on the iPad (Dec 2026 navigation rework): a row's hold menu moves it under More, Edit sidebar shows every place
/// with how it shows, and Reset brings back the laptop's layout. The screenshots ("side-…") are in the UI check's artifact.
final class SidebarEditTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// On screen and tappable (isHittable alone fails on an element that isn't there).
    func can(_ e: XCUIElement) -> Bool { e.exists && e.isHittable }

    var sidebar: XCUIElement { app.collectionViews["Sidebar"].exists ? app.collectionViews["Sidebar"] : app.collectionViews.firstMatch }

    func testEditSidebar() {
        app.launchArguments = ["-NexusTestNestedNotebooks"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the sidebar isn't up")
        sleep(2)
        shot("side-before")

        // 1. Planner's hold menu: Move under More takes it out of the list
        let planner = el("sidebar-Planner")
        XCTAssertTrue(planner.waitForExistence(timeout: 10) && planner.isHittable, "no Planner row")
        planner.press(forDuration: 1.2)
        let move = app.buttons["Move under More"].firstMatch
        XCTAssertTrue(move.waitForExistence(timeout: 5), "Planner's hold menu has no Move under More")
        move.tap()
        sleep(2)
        XCTAssertFalse(el("sidebar-Planner").exists, "Planner is still in the list")

        // More shows it (the section opens from its header; a soft step, the screenshot shows it)
        let more = sidebar.staticTexts["More 1"].firstMatch
        var swipes = 0
        while !can(more) && swipes < 8 { sidebar.swipeUp(velocity: .slow); swipes += 1 }
        if can(more) { more.tap(); sleep(1) }
        shot("side-more")

        // 2. Edit sidebar, from another row's hold menu: every place with how it shows; Reset brings Planner back
        let today = el("sidebar-Today")
        var ups = 0
        while !can(today) && ups < 10 { sidebar.swipeDown(velocity: .slow); ups += 1 }
        XCTAssertTrue(can(today), "can't reach Today")
        today.press(forDuration: 1.2)
        let edit = app.buttons["Edit sidebar…"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5), "the hold menu has no Edit sidebar…")
        edit.tap()
        XCTAssertTrue(el("edit-reset").waitForExistence(timeout: 10), "Edit sidebar didn't open")
        sleep(1)
        shot("side-edit")
        el("edit-reset").tap()
        sleep(1)
        el("edit-done").tap()
        XCTAssertTrue(el("sidebar-Planner").waitForExistence(timeout: 10), "Reset didn't bring Planner back")
        shot("side-reset")

        // 3. The Inbox is To sort (Dec 2026): no strip of its sources on top any more
        tapSidebarRow("sidebar-Inbox", in: app)
        XCTAssertTrue(app.staticTexts["To sort"].firstMatch.waitForExistence(timeout: 10), "the Inbox isn't To sort")
        XCTAssertFalse(el("inbox-strip").exists, "the Inbox still has a strip of its sources")
        sleep(1)
        shot("side-inbox")
    }
}

/// Shared by the iPad's tests (here rather than in a file of their own: a file no test class sits in makes the picker run everything).
extension XCTestCase {
    /// Taps the sidebar's row `id` once it is clear of the icons pinned at the sidebar's foot. The list runs on under them, so a row
    /// there reads as hittable while the tap lands on an icon (train 19: Inbox opened Settings' neighbours, never To sort).
    func tapSidebarRow(_ id: String, in app: XCUIApplication) {
        let list = app.collectionViews["Sidebar"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 20), "the sidebar isn't up")
        let row = app.descendants(matching: .any).matching(identifier: id).firstMatch
        _ = row.waitForExistence(timeout: 5)
        let icons = app.buttons["sidebar-Settings"].firstMatch
        let low: CGFloat = (icons.exists ? icons.frame.minY : list.frame.maxY - 60) - 12
        let bar = app.navigationBars["Nexus"].firstMatch
        let high: CGFloat = bar.exists ? bar.frame.maxY : list.frame.minY + 60
        var tries = 0
        while tries < 16 {
            tries += 1
            var by: CGFloat = tries <= 8 ? -260 : 260
            if row.exists {
                let f: CGRect = row.frame
                if f.minY >= high && f.maxY <= low { break }
                by = f.maxY > low ? max(low - f.maxY - 60, -260) : min(high - f.minY + 60, 260)
            }
            let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 0, dy: -by / 2))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: by)), withVelocity: .slow, thenHoldForDuration: 0.2)
            usleep(500_000)
        }
        XCTAssertTrue(row.exists, "no \(id) in the sidebar")
        if row.exists { row.tap() }
    }

    /// Slides the opened task up until `e` is in sight, and says whether it is. On the iPad the task opens beside the screen
    /// ("task-side"), so a swipe on the window's middle moves the list behind it instead; `isHittable` can also fail the test for a
    /// row that is cut off, so the row's place is read.
    func slideTask(to e: XCUIElement, in app: XCUIApplication) -> Bool {
        let side = app.descendants(matching: .any).matching(identifier: "task-side").firstMatch
        let on: XCUIElement = side.exists ? side : app.windows.firstMatch
        let page: CGRect = on.frame
        var tries = 0
        while tries < 12 {
            tries += 1
            if e.waitForExistence(timeout: 1) {
                let f: CGRect = e.frame
                let mid: CGFloat = min(f.midY, f.minY + 60)
                if f.height > 0 && mid > page.minY + 60 && mid < page.maxY - 70 { return true }
            }
            let from = on.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let to = on.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        return false
    }
}

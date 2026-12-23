// covers: Sources/Shell/{Sidebar,SubjectPage}.swift, Sources/Study/StudyPage.swift, Sources/App.swift
import XCTest

/// Getting around on the iPad (Dec 1 2026: the sidebar was "annoying to navigate", Back "went all the way back", especially in
/// Chemistry, and the folder arrow acted like a tap on the whole subject). The arrow only opens the folder; inside a subject the
/// sidebar's parts show the subject page's own tabs; pages opened inside go Back one at a time; and a board opened over a page
/// comes back to that very page when it closes. The screenshots ("nav-…") are in the UI check's artifact.
final class SidebarBackTests: XCTestCase {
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

    /// What moved the pages (the app's "nav-trace", with -NexusTestNavTrace), into the log, for a failure's why.
    func trace(_ at: String) {
        let t = el("nav-trace")
        print("UISTEP trace \(at): " + (t.exists ? t.label : "(none)"))
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// Study's units, below the subject's tools (StudyShelf.swift)
    func reachUnits(timeout: TimeInterval = 10) -> Bool { reachRow("study-theme-R1", timeout: timeout) }

    /// A row of the Study page, which opens with the subject's tools: wait for the page, then swipe its list (down the page
    /// first, then back up) until the row is on screen (a list only builds the rows near the screen)
    func reachRow(_ id: String, timeout: TimeInterval = 10) -> Bool {
        let row = el(id)
        let shelf = el("shelf-learn")
        let start = Date()
        // the Learn group can sit below the screen's edge (Start studying is a tall row): the page's first row says it is there too
        let top = el("start-studying")
        while !row.exists && !shelf.exists && Date().timeIntervalSince(start) < timeout {
            if top.exists && Date().timeIntervalSince(start) > 6 { break }
            sleep(1)
        }
        var index: Int?
        var n = 0
        while !(row.exists && row.isHittable) && n < 14 {
            if index == nil {
                let probe = shelf.exists ? shelf : row.exists ? row : top
                if probe.exists {
                    let p = CGPoint(x: probe.frame.midX, y: probe.frame.midY)
                    index = app.collectionViews.allElementsBoundByIndex.lastIndex { $0.frame.contains(p) }
                }
            }
            let list = index.map { app.collectionViews.element(boundBy: $0) } ?? app.collectionViews.firstMatch
            if row.exists {
                if row.frame.midY < list.frame.midY { list.swipeDown() } else { list.swipeUp() }
            } else if n < 6 {
                list.swipeUp()
            } else {
                list.swipeDown()
            }
            sleep(1)
            n += 1
        }
        return row.waitForExistence(timeout: 2)
    }

    /// The sidebar's list (by its own label, not by a row scrolling can take away).
    var sidebar: XCUIElement { app.collectionViews["Sidebar"].exists ? app.collectionViews["Sidebar"] : app.collectionViews.firstMatch }

    /// Swipes the sidebar up (then back down, for a row above the screen) until `e` can be tapped, clear of the footer icons.
    func reach(_ e: XCUIElement, _ what: String) {
        var tries = 0
        while !(e.exists && e.isHittable) && tries < 10 { sidebar.swipeUp(velocity: .slow); tries += 1 }
        var back = 0
        while !(e.exists && e.isHittable) && back < 12 { sidebar.swipeDown(velocity: .slow); back += 1 }
        let bottom = app.windows.firstMatch.frame.maxY
        if e.exists && e.frame.maxY > bottom - 140 { sidebar.swipeUp(velocity: .slow) }
        XCTAssertTrue(e.waitForExistence(timeout: 5) && e.isHittable, "can't reach " + what)
    }

    /// The page's own Back: the first button of the navigation bar furthest right (the sidebar has a bar of its own, "Nexus").
    func pageBack(_ why: String) {
        // not the sidebar's own bar ("Nexus"): after a board closed, its frame could come first, and its first button is New task
        let bars = app.navigationBars.allElementsBoundByIndex.filter { $0.exists && $0.frame.width > 0 && $0.identifier != "Nexus" }
        let bar = bars.max { $0.frame.minX < $1.frame.minX }
        let b = bar?.buttons.element(boundBy: 0)
        XCTAssertTrue(b?.exists == true, why)
        b?.tap()
        sleep(2)
    }

    /// Taps a field until it has the keyboard, then types (a tap on a settling screen can be dropped).
    func enter(_ text: String, into field: XCUIElement) {
        var tries = 0
        repeat {
            field.tap()
            tries += 1
            if (field.value(forKey: "hasKeyboardFocus") as? Bool) == true { break }
            sleep(1)
        } while tries < 5
        field.typeText(text)
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        app.launchArguments = ["-NexusTestNestedNotebooks", "-NexusTestNavTrace"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the sidebar isn't up")
        sleep(2)
        shot("nav-sidebar-\(mode)")

        // 1. The folder arrow opens the folder, and only that: the sidebar stays on every subject, the page stays on Today
        let arrow = app.buttons["Expand Chemistry HL"].firstMatch
        reach(arrow, "Chemistry HL's arrow")
        arrow.tap()
        let folderStudy = el("subject-study-chemistry-hl")
        if !folderStudy.waitForExistence(timeout: 5) { sidebar.swipeUp(velocity: .slow) }
        // a stalled simulator can take half a minute to open a folder (ci-lessons, SidebarTreeTests' "School")
        XCTAssertTrue(folderStudy.waitForExistence(timeout: 40), "Chemistry HL didn't open as a folder")
        XCTAssertFalse(el("subject-back").exists, "the arrow stepped inside Chemistry HL as well as opening it")
        XCTAssertFalse(el("ws-menu").exists, "the arrow opened Chemistry HL's page as well as the folder")
        sleep(1)
        shot("nav-folder-\(mode)")
        app.buttons["Collapse Chemistry HL"].firstMatch.tap()
        sleep(1)
        // the classes sit as close as the places above them (Dec 10: "the classes in the sidebar r still spaced out way tm")
        let arrows = sidebar.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Expand '")).allElementsBoundByIndex.filter { $0.isHittable }
        if arrows.count >= 2 {
            let gap = arrows[1].frame.minY - arrows[0].frame.minY
            // a place row is the list's own height (44 on the iPad); a class row was taller (its 36-point arrow plus the insets)
            let today = el("sidebar-Today"), planner = el("sidebar-Planner")
            let places = today.exists && planner.exists ? abs(planner.frame.minY - today.frame.minY) : 44
            print("UISTEP class row gap \(gap), place row gap \(places)")
            XCTAssertLessThanOrEqual(gap, max(places, 44) + 1, "the classes in the sidebar are \(gap) points apart, the places \(places)")
        }

        // 2. The name steps inside; the sidebar's Study is the page's Study tab (the page's header stays)
        let name = sidebar.staticTexts["Chemistry HL"].firstMatch
        reach(name, "Chemistry HL's name")
        name.tap()
        XCTAssertTrue(el("subject-back").waitForExistence(timeout: 10), "didn't step inside Chemistry HL")
        XCTAssertTrue(el("ws-menu").waitForExistence(timeout: 15), "Chemistry HL's page didn't open")
        let study = el("subject-study-chemistry-hl")
        XCTAssertTrue(study.waitForExistence(timeout: 10), "no Study among Chemistry HL's parts")
        study.tap()
        // a busy Mac can drop the tap or take half a minute over the page (train 19): once more if the page isn't there
        if !el("start-studying").waitForExistence(timeout: 20) && study.exists { study.tap() }
        XCTAssertTrue(reachUnits(timeout: 40), "the sidebar's Study didn't show the units")
        XCTAssertTrue(el("ws-menu").exists, "the sidebar's Study replaced the subject's page instead of showing its Study tab")
        sleep(2)
        shot("nav-subject-study-\(mode)")

        // 3. Two pages in: a theme, then a unit
        el("study-theme-R1").tap()
        let unitRow = el("study-unit-R1.2")
        XCTAssertTrue(unitRow.waitForExistence(timeout: 10), "R1's units didn't open")
        unitRow.tap()
        let unitBar = app.navigationBars["R1.2"].firstMatch
        XCTAssertTrue(unitBar.waitForExistence(timeout: 10), "R1.2 didn't open")
        sleep(1)
        shot("nav-unit-\(mode)")
        trace("on R1.2")

        // 4. A board over the unit (found from the sidebar), closed: the unit is still there, not the subject's first page
        // the sidebar stepping back out of the subject leaves the page where it is
        el("subject-back").tap()
        sleep(2)
        trace("after stepping out")
        XCTAssertTrue(unitBar.exists, "stepping out of the subject in the sidebar took the page off R1.2")
        let field = app.textFields["notebook-find"].firstMatch
        var up = 0
        while !(field.exists && field.isHittable) && up < 8 { sidebar.swipeDown(velocity: .slow); up += 1 }
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no find field at the top of the sidebar")
        enter("Calorimetry\n", into: field)
        let close = app.buttons.matching(NSPredicate(format: "label == 'Close the board'")).firstMatch
        let opened = close.waitForExistence(timeout: 30)
        trace("after find")
        XCTAssertTrue(opened, "Calorimetry didn't open")
        sleep(3)
        shot("nav-board-\(mode)")
        close.tap()
        sleep(1)
        trace("after closing the board")
        XCTAssertTrue(unitBar.waitForExistence(timeout: 15), "closing the board didn't come back to R1.2")
        sleep(1)
        shot("nav-after-board-\(mode)")

        // 5. Back one step at a time: the unit's theme, then the subject's Study tab (still on Study)
        pageBack("no Back on R1.2")
        XCTAssertTrue(unitRow.waitForExistence(timeout: 10), "Back from R1.2 didn't go to R1's units")
        shot("nav-back-1-\(mode)")
        pageBack("no Back on R1's units")
        XCTAssertTrue(reachUnits(timeout: 10), "Back from R1's units didn't go to the Study tab")
        XCTAssertTrue(el("ws-menu").exists, "Back went past Chemistry HL's page")
        shot("nav-back-2-\(mode)")
    }

    /// Dec 9 2026 ("hard to get back"): a link inside a screen to a place (Home's "planned today") opens it on top, with Back to
    /// Home, as on the iPhone; it used to switch the sidebar's place, so the only way back to Home was its sidebar row.
    func testHomeFigureComesBack() {
        app.launchArguments = ["-NexusTestNestedNotebooks", "-NexusTestNavTrace"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the sidebar isn't up")
        sleep(2)
        let named = NSPredicate(format: "label == 'Home' OR label BEGINSWITH 'Home,'")
        var home = sidebar.buttons.matching(named).firstMatch
        if !home.exists { home = sidebar.cells.matching(named).firstMatch }
        reach(home, "Home")
        home.tap()
        let fig = el("home-fig-planned")
        XCTAssertTrue(fig.waitForExistence(timeout: 15), "no planned today figure on Home")
        fig.tap()
        sleep(2)
        trace("after the figure")
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 10), "planned today didn't open Today")
        shot("nav-home-figure-today")
        pageBack("no Back on Today opened from Home")
        XCTAssertTrue(fig.waitForExistence(timeout: 10), "Back from Today didn't come back to Home")
        shot("nav-home-figure-back")
    }

    func testGettingAroundLight() { run(dark: false) }
    func testGettingAroundDark() { run(dark: true) }
}

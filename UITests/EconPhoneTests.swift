// covers: Sources/Study/{EconPaper1,EconChapterBar,EconExampleRow,StudyPage,StudyLibrary}.swift, Sources/Shell/{GradesView,SubjectPage}.swift, Sources/Claude/ClaudeDemo.swift, Sources/Common/TestHooks.swift, Resources/Tools/econ/**, NC/{SharedBackend,GradesTable}.swift, @rustcore
import XCTest

/// EconTests on the iPhone (Dec 3 2026): Economics' page from More › Study, an answer marked, a diagram against its model, then the
/// grades from Subjects. `-NexusTestEcon` with Claude's canned marking (-NexusClaudeDemo). Light and dark. Screenshots "phone-econ-…".
final class EconPhoneTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// Taps a row of a list, scrolling it into the top 70% of the screen (BankPhoneTests' way).
    func tap(_ id: String, _ why: String) {
        if app.studyTap(id) { return }
        var e = el(id)
        if !e.waitForExistence(timeout: 8) { e = app.buttons[id].firstMatch }
        // (Go, where Study is a tile, is a scroll view, not a list)
        var list: XCUIElement { app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch }
        var tries = 0
        while !e.exists && tries < 4 { list.swipeDown(); sleep(1); tries += 1 }
        tries = 0
        // Economics keeps its tabs and chapters over the list: a row scrolled under them counts as hittable, and the tap lands on a tab
        let pinned = ["Diagrams", "econ-chapters"].map { app.buttons[$0].firstMatch }
        var head: CGFloat { pinned.contains { !$0.exists } ? 0 : pinned.map { $0.frame.maxY }.max() ?? 0 }
        while !(e.exists && e.isHittable && e.frame.minY >= head && e.frame.maxY < app.frame.height * 0.7) && tries < 8 {
            if e.exists && head > 0 {
                // by as much as it takes: a swipe jumps past it
                let by = max(-260, min(260, (head + app.frame.height * 0.7) / 2 - e.frame.midY))
                let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: by)), withVelocity: .slow, thenHoldForDuration: 0.3)
            } else if e.exists && e.frame.maxY < list.frame.minY + 100 { list.swipeDown(velocity: .slow) } else { list.swipeUp(velocity: .slow) }
            sleep(1)
            tries += 1
        }
        XCTAssertTrue(e.waitForExistence(timeout: 5), why)
        e.tap()
    }

    /// Taps a control on a page that is a scroll view, scrolling down until it can be tapped.
    func press(_ id: String, _ why: String) {
        reveal(el(id), why)
        el(id).tap()
    }

    /// Scrolls the page until the element is on screen, clear of the foot (a drag also puts the keyboard away).
    func reveal(_ e: XCUIElement, _ why: String) {
        if app.studyShow(e) { return }
        XCTAssertTrue(e.waitForExistence(timeout: 10), why)
        if app.keyboards.count > 0 { scrollPage(); sleep(1) }
        var swipes = 0
        while !(e.isHittable && e.frame.maxY < app.frame.height * 0.8) && swipes < 8 { scrollPage(); sleep(1); swipes += 1 }
    }

    /// Scrolls the page up by a drag. The page is the scroll view named "econ-page" (the first scroll view can be a pad or a
    /// text box). The drag starts in the middle of the part of the page that is on the screen (the iPad runs apps in windows,
    /// and a drag at a window's edge moves or resizes it), above the keyboard, and not on a pad (a finger there draws).
    func scrollPage() {
        let named = app.scrollViews["econ-page"].firstMatch
        if !named.exists { print("UIDEBUG no econ-page scroll view:\n\(app.debugDescription)") }
        let page = named.exists ? named : app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var area = page.frame.intersection(board.frame).insetBy(dx: 30, dy: 12)
        if app.keyboards.count > 0 {
            let k = app.keyboards.firstMatch.frame
            if k.minY > area.minY { area.size.height = min(area.height, k.minY - area.minY - 16) }
        }
        let pads = app.descendants(matching: .any).matching(identifier: "econ-pad").allElementsBoundByIndex.map { $0.frame.insetBy(dx: -6, dy: -6) }
        let x = area.midX
        var y = area.minY + area.height * 0.85
        while y > area.minY + 30 && pads.contains(where: { $0.contains(CGPoint(x: x, y: y)) }) { y -= 16 }
        let zero = board.coordinate(withNormalizedOffset: .zero)
        zero.withOffset(CGVector(dx: x, dy: y))
            .press(forDuration: 0.05, thenDragTo: zero.withOffset(CGVector(dx: x, dy: max(area.minY + 4, y - area.height * 0.45))))
    }

    /// Economics' list (on the iPad the sidebar is a list too).
    func econList() -> XCUIElement {
        let named = app.collectionViews["econ-home"].firstMatch
        return named.exists ? named : app.collectionViews.element(boundBy: max(0, app.collectionViews.count - 1))
    }

    /// Back on Economics: its title, then its list scrolled to the top, where the tabs are (a list drops rows that are off screen
    /// from the tree, so the lede and the tabs vanish once a question further down was tapped).
    func backOnEconomics() {
        XCTAssertTrue(app.navigationBars["Economics"].firstMatch.waitForExistence(timeout: 10), "not back on Economics")
        let tab = app.buttons["Diagrams"].firstMatch
        var n = 0
        while !(tab.exists && tab.isHittable) && n < 8 { econList().swipeDown(); sleep(1); n += 1 }
        XCTAssertTrue(tab.exists && tab.isHittable, "Economics' tabs aren't on screen")
    }

    func testEconAndGradesOnTheIPhoneLight() { run(dark: false) }
    func testEconAndGradesOnTheIPhoneDark() { run(dark: true) }

    /// The chapter picked on the page, then Paper 2's practice sets, one opened in Learn (Jan 2 2027).
    func testChaptersAndPaper2OnTheIPhone() {
        openEconomics(dark: true)
        el("econ-chapters").tap()
        let part = app.buttons["Introduction and micro"].firstMatch
        XCTAssertTrue(part.waitForExistence(timeout: 5), "no micro part in the chapter menu")
        part.tap()
        let seven = app.buttons["Ch 7 Market power"].firstMatch
        XCTAssertTrue(seven.waitForExistence(timeout: 5), "no Ch 7 in the chapter menu")
        seven.tap()
        XCTAssertTrue(words("Ch 7 · Market power").waitForExistence(timeout: 5), "no questions of Ch 7")
        XCTAssertFalse(el("econ-q-q-3-1-b").exists, "a macro question shows under Ch 7")
        shot("phone-econ-chapter-7")
        app.buttons["Terms"].firstMatch.tap()
        XCTAssertTrue(words("Ch 7 · Market power").waitForExistence(timeout: 5), "no terms of Ch 7")
        shot("phone-econ-terms-7")
        app.buttons["Paper 1"].firstMatch.tap()
        tap("econ-paper2", "no way to Paper 2")
        XCTAssertTrue(el("econ-p2-lede").waitForExistence(timeout: 10), "Paper 2 didn't open")
        let set = el("econ-p2-econ-2.10-p2-mobile-merger")
        XCTAssertTrue(set.waitForExistence(timeout: 10), "no set on market power")
        XCTAssertFalse(el("econ-p2-econ-3.5-p2-energy-shock").exists, "a macro set shows under Ch 7")
        shot("phone-econ-paper2")
        set.tap()
        XCTAssertTrue(el("learn-web").waitForExistence(timeout: 15), "the set didn't open in Learn")
        XCTAssertTrue(app.webViews.buttons["Start the test"].firstMatch.waitForExistence(timeout: 40), "the set's page stayed empty")
        shot("phone-econ-paper2-set")
    }

    private func words(_ s: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label == %@", s)).firstMatch }

    func openEconomics(dark: Bool) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestEcon", "-NexusClaudeDemo"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 30), "Today didn't open")
        let more = app.tabBars.buttons["Go"]
        XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
        more.tap()
        tap("sidebar-Study", "no Study row")
        sleep(2)
        tap("study-page-economics-hl", "no Study page row for Economics HL")
        tap("study-econ", "no Paper 1 on Economics' Study page")
        XCTAssertTrue(el("econ-lede").waitForExistence(timeout: 15), "Economics didn't open")
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        openEconomics(dark: dark)
        sleep(2)
        shot("phone-econ-home-\(mode)")
        // macro only: this run's questions, diagrams and examples are its
        el("econ-chapters").tap()
        app.buttons["Macro"].firstMatch.tap()
        let all = app.buttons["All of it, Ch 8 to 13"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 5), "no Macro in the chapter menu")
        all.tap()
        sleep(1)

        // an answer marked (the pad left empty: the marking says no diagram was drawn)
        tap("econ-q-q-3-1-b", "no business cycle question")
        press("econ-start", "no Start the clock")
        press("econ-a", "no box for (a)")
        app.typeText("The business cycle shows real GDP rising and falling around its long-term trend. In an expansion output grows and unemployment falls; at the peak the economy is above potential and inflation rises. ")
        press("econ-b", "no box for (b)")
        app.typeText("GDP figures miss inequality, the informal economy and the environment, so comparing countries needs care. ")
        press("econ-mark", "no Mark it")
        XCTAssertTrue(el("econ-grade").waitForExistence(timeout: 30), "the answer wasn't marked")
        sleep(1)
        shot("phone-econ-marked-\(mode)")
        app.navigationBars.buttons.firstMatch.tap()

        // a diagram: the model and its checklist
        backOnEconomics()
        app.buttons["Diagrams"].firstMatch.tap()
        tap("econ-diagram-ad-as", "no AD/AS diagram")
        press("econ-show-model", "no Show the model")
        XCTAssertTrue(el("econ-model").waitForExistence(timeout: 5), "the model isn't shown")
        sleep(1)
        shot("phone-econ-diagram-\(mode)")

        // the grades, from Subjects
        let subjects = app.tabBars.buttons["Subjects"].firstMatch
        XCTAssertTrue(subjects.waitForExistence(timeout: 10), "no Subjects tab")
        subjects.tap()
        let row = el("subject-economics-hl")
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 8 { app.collectionViews.firstMatch.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(row.exists, "no Economics HL in Subjects")
        row.tap()
        let grades = app.buttons["Grades"].firstMatch
        XCTAssertTrue(grades.waitForExistence(timeout: 15), "no Grades on Economics HL's page")
        swipes = 0
        while !grades.isHittable && swipes < 3 { grades.swipeLeft(); swipes += 1 }
        grades.tap()
        XCTAssertTrue(el("grades-period-card").waitForExistence(timeout: 15), "the grades didn't open")
        let item = el("grades-item") // under the grades and the table's strip of views
        for _ in 0..<5 where !(item.exists && item.isHittable) { app.swipeUp(velocity: .slow) }
        item.tap()
        XCTAssertTrue(el("grades-teacher").waitForExistence(timeout: 5), "the item didn't open")
        sleep(1)
        shot("phone-grades-\(mode)")
        let weakest = app.buttons["table-view-weakest"].firstMatch
        for _ in 0..<5 where !(weakest.exists && weakest.isHittable) { app.swipeDown(velocity: .slow) }
        weakest.tap()
        XCTAssertTrue(weakest.isSelected, "Weakest first wasn't picked")
        shot("phone-grades-weakest-\(mode)")
    }
}

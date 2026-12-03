// covers: Sources/Study/{EconPaper1,StudyPage,StudyLibrary}.swift, Sources/Shell/{GradesView,SubjectPage}.swift, Sources/Claude/ClaudeDemo.swift, Sources/Common/TestHooks.swift, Resources/Tools/econ, NC/SharedBackend.swift, @rustcore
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
        var e = el(id)
        if !e.waitForExistence(timeout: 8) { e = app.buttons[id].firstMatch }
        let list = app.collectionViews.firstMatch
        var tries = 0
        while !e.exists && tries < 4 { list.swipeDown(); sleep(1); tries += 1 }
        tries = 0
        while !(e.exists && e.isHittable && e.frame.maxY < app.frame.height * 0.7) && tries < 8 {
            if e.exists && e.frame.maxY < list.frame.minY + 100 { list.swipeDown(velocity: .slow) } else { list.swipeUp(velocity: .slow) }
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
        XCTAssertTrue(e.waitForExistence(timeout: 10), why)
        if app.keyboards.count > 0 { scrollPage(); sleep(1) }
        var swipes = 0
        while !(e.isHittable && e.frame.maxY < app.frame.height * 0.8) && swipes < 8 { scrollPage(); sleep(1); swipes += 1 }
    }

    /// Scrolls the page up by a drag above where the keyboard sits. The page is the scroll view named "econ-page": the first
    /// scroll view can be a pad (a PencilKit canvas is one, and a finger there draws) or a text box. The drag runs down the page's
    /// right margin: the pads stop before it, and on the iPad the sidebar floats over the page's left side (iPadOS 26), so a drag
    /// there scrolls the sidebar. It stays well above the screen's foot, which an upward drag would take as "go home".
    func scrollPage() {
        let named = app.scrollViews["econ-page"].firstMatch
        if !named.exists { print("UIDEBUG no econ-page scroll view:\n\(app.debugDescription)") }
        let page = named.exists ? named : app.scrollViews.firstMatch
        page.coordinate(withNormalizedOffset: CGVector(dx: 0.985, dy: 0.42))
            .press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.985, dy: 0.12)))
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

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestEcon", "-NexusClaudeDemo"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 20) {
            sample.tap()
            if sample.waitForExistence(timeout: 3) { sample.tap() }
        }
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 30), "Today didn't open")
        let more = app.tabBars.buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: 15), "no More tab")
        more.tap()
        tap("sidebar-Study", "no Study row")
        sleep(2)
        tap("study-page-economics-hl", "no Study page row for Economics HL")
        tap("study-econ", "no Paper 1 on Economics' Study page")
        XCTAssertTrue(el("econ-lede").waitForExistence(timeout: 15), "Economics didn't open")
        sleep(2)
        shot("phone-econ-home-\(mode)")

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
        el("grades-item").tap()
        XCTAssertTrue(el("grades-teacher").waitForExistence(timeout: 5), "the item didn't open")
        sleep(1)
        shot("phone-grades-\(mode)")
    }
}

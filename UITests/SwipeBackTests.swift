// covers: Sources/Shell/SwipeBack.swift, NC/PlaceTrail.swift, Sources/App.swift
import XCTest

/// Swiping in from the left edge goes to the screen he was on before (Dec 29 2026, his ask), however he got here: from another
/// place, over a board, and page by page inside one. The pictures ("swipeback-…") are taken with the finger still down.
class SwipeBackTests: XCTestCase {
    let app = XCUIApplication()
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf((UIDevice.current.userInterfaceIdiom == .phone) != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = Self.forPhone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestNestedNotebooks", "-NexusTestDark", "-NexusTestNavTrace"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func keep(_ s: XCUIScreenshot, _ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) swipeback-\(name)")
        let a = XCTAttachment(screenshot: s)
        a.name = "swipeback-" + name
        a.lifetime = .keepAlways
        add(a)
    }

    /// A slow swipe in from the left edge. `up` is how far down the window it starts (the iPad's drawer has the middle third).
    func swipeIn(_ name: String? = nil, up: CGFloat = 0.8) {
        let win = app.windows.firstMatch
        let from = win.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: up)).withOffset(CGVector(dx: 1, dy: 0))
        var seen: XCUIScreenshot?
        let done = DispatchSemaphore(value: 0)
        if name != nil {
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.6) { seen = XCUIScreen.main.screenshot(); done.signal() }
        }
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 220, dy: 0)), withVelocity: .default, thenHoldForDuration: name == nil ? 0.1 : 2.5)
        if let name, done.wait(timeout: .now() + 10) == .success, let seen { keep(seen, name) }
        sleep(1)
    }

    func waitFor(_ e: XCUIElement, _ why: String) {
        if e.waitForExistence(timeout: 12) { return }
        trace()
        XCTFail(why)
    }

    /// The screens the app noted and whose each touch on the edge was, for a failure's why.
    func trace() {
        let t = el("nav-trace")
        print("UISTEP trace: " + (t.exists ? t.label : "(none)"))
    }

    func openBoard() {
        let path = "notebooks/School/Chemistry/R3 Energetics/Week 1/Calorimetry.board"
        let link = "nexus://board/" + (path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path)
        XCTAssertTrue(app.goStraight(to: link, until: el("board-title")), "the board didn't open")
        sleep(1)
    }

    func testBackToTheScreenBefore() throws {
        XCTAssertTrue(app.goStraight(to: "today", until: el("today-bar")), "Today didn't open")
        XCTAssertTrue(app.goStraight(to: "tasks", until: el("tasks-bar")), "Tasks didn't open")
        XCTAssertTrue(app.goStraight(to: "time", until: el("time-hero")), "Time didn't open")
        sleep(1)
        swipeIn("place")
        waitFor(el("tasks-bar"), "the swipe didn't go from Time to Tasks")
        keep(XCUIScreen.main.screenshot(), "place-after")
        swipeIn(up: 0.15)
        waitFor(el("today-bar"), "the second swipe didn't go from Tasks to Today")
    }

    func testABoardCloses() throws {
        XCTAssertTrue(app.goStraight(to: "tasks", until: el("tasks-bar")), "Tasks didn't open")
        openBoard()
        swipeIn("board")
        waitFor(el("tasks-bar"), "the swipe didn't go from the board to Tasks")
        XCTAssertFalse(el("board-title").exists, "the board is still open")
        keep(XCUIScreen.main.screenshot(), "board-after")
    }
}

/// The iPhone: the tab bar's tabs, Go's tiles and the system's own swipe over a page.
final class SwipeBackPhoneTests: SwipeBackTests {
    override class var forPhone: Bool { true }

    func tab(_ name: String) -> XCUIElement { app.tabBars.buttons[name].firstMatch }

    func waitTab(_ name: String, _ why: String) {
        let e = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: tab(name))
        if XCTWaiter().wait(for: [e], timeout: 12) == .completed { return }
        trace()
        XCTFail(why)
    }

    func testAcrossTheTabs() throws {
        waitFor(tab("Calendar"), "no tab bar")
        tab("Calendar").tap()
        waitTab("Calendar", "the Calendar didn't show")
        // a class's page opens on Subjects: back is the Calendar, not the list of subjects
        XCTAssertTrue(app.goStraight(to: "subject", until: tab("Subjects")), "no Subjects tab")
        waitTab("Subjects", "the class didn't open on Subjects")
        sleep(1)
        swipeIn("tab")
        waitTab("Calendar", "the swipe didn't go from the class to the Calendar")

        // a tile on Go is a page over Go: the system's own swipe, one page
        tab("Go").tap()
        let tasks = el("sidebar-Tasks")
        waitFor(tasks, "Go has no Tasks tile")
        tasks.tap()
        waitFor(el("tasks-bar"), "the tile didn't open Tasks")
        sleep(1)
        swipeIn()
        waitFor(tasks, "the swipe didn't go from Tasks to Go")
        XCTAssertTrue(tab("Go").isSelected)
        // and from Go's first screen, the tab before it
        swipeIn()
        waitTab("Calendar", "the swipe didn't go from Go to the Calendar")
    }
}

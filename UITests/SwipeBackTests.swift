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
    func swipeIn(_ name: String? = nil, up: CGFloat = 0.8, by: CGFloat = 220) {
        let win = app.windows.firstMatch
        let from = win.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: up)).withOffset(CGVector(dx: 1, dy: 0))
        var seen: XCUIScreenshot?
        let done = DispatchSemaphore(value: 0)
        if name != nil {
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.6) { seen = XCUIScreen.main.screenshot(); done.signal() }
        }
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: by, dy: 0)), withVelocity: .default, thenHoldForDuration: name == nil ? 0.1 : 2.5)
        if let name, done.wait(timeout: .now() + 10) == .success, let seen {
            keep(seen, name)
            during = seen
        }
        sleep(1)
    }

    /// The last picture taken with the finger down.
    var during: XCUIScreenshot?

    /// The darkest point (0 black, 1 white) in a small square of a picture, at a share of its width and height.
    func darkest(_ s: XCUIScreenshot, x: CGFloat, y: CGFloat) -> CGFloat {
        guard let c = s.image.cgImage else { return 0 }
        let side = 40
        let at = CGRect(x: x * CGFloat(c.width) - CGFloat(side) / 2, y: y * CGFloat(c.height) - CGFloat(side) / 2, width: CGFloat(side), height: CGFloat(side))
        guard let piece = c.cropping(to: at) else { return 0 }
        var grey = [UInt8](repeating: 0, count: side * side)
        let drawn: Bool = grey.withUnsafeMutableBytes { b in
            guard let g = CGContext(data: b.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            g.draw(piece, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? CGFloat(grey.min() ?? 0) / 255 : 0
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

    /// The iPad: places picked in the sidebar. (Not by links: `app.open` starts the app again, with nothing before the screen.)
    func testBackToTheScreenBefore() throws {
        waitFor(el("today-date"), "Today isn't up")
        app.buttons["sidebar-Tasks"].firstMatch.tap()
        waitFor(el("tasks-title"), "Tasks didn't open")
        app.buttons["sidebar-Today"].firstMatch.tap()
        waitFor(el("today-date"), "Today didn't open")
        sleep(1)
        swipeIn("place")
        waitFor(el("tasks-title"), "the swipe didn't go from Today to Tasks")
        keep(XCUIScreen.main.screenshot(), "place-after")
        swipeIn(up: 0.15)
        waitFor(el("today-date"), "the second swipe didn't go from Tasks to Today")
    }

    func testABoardCloses() throws {
        openBoard()
        swipeIn("board")
        waitFor(el("today-date"), "the swipe didn't go from the board to Today")
        XCTAssertTrue(el("board-title").waitForNonExistence(timeout: 8), "the board is still open")
        keep(XCUIScreen.main.screenshot(), "board-after")
        // and it drew no line on the iPhone, where the finger is the pen (the board's paper is white between the arrow and the finger)
        if Self.forPhone, let during { XCTAssertGreaterThan(darkest(during, x: 0.35, y: 0.8), 0.7, "the swipe drew a line") }
    }
}

/// The iPhone: the tab bar's tabs, Go's tiles and the system's own swipe over a page.
final class SwipeBackPhoneTests: SwipeBackTests {
    override class var forPhone: Bool { true }

    func tab(_ name: String) -> XCUIElement { app.tabBars.buttons[name].firstMatch }

    func open(_ name: String) {
        waitFor(tab(name), "no \(name) tab")
        tab(name).tap()
        waitTab(name, "\(name) didn't show")
        sleep(1)
    }

    func waitTab(_ name: String, _ why: String) {
        let e = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: tab(name))
        if XCTWaiter().wait(for: [e], timeout: 12) == .completed { return }
        trace()
        XCTFail(why)
    }

    /// A tab with a page open on it: back is the tab before, not the page under it. Three times, since the system's own swipe, which
    /// goes to that page, used to win one time in two.
    override func testBackToTheScreenBefore() throws {
        open("Subjects")
        let row = el("subject-chemistry-hl")
        var tries = 0
        while !(row.exists && row.isHittable) && tries < 8 { app.collectionViews.firstMatch.swipeUp(velocity: .slow); tries += 1 }
        XCTAssertTrue(row.exists, "no Chemistry HL in Subjects")
        row.tap()
        let page = app.buttons["Notebooks"].firstMatch
        waitFor(page, "Chemistry's page didn't open")
        for n in 1...3 {
            open("Calendar")
            open("Subjects")
            XCTAssertTrue(page.exists, "Chemistry's page isn't open any more")
            swipeIn(n == 1 ? "place" : nil)
            waitTab("Calendar", "swipe \(n) didn't go from Chemistry to the Calendar")
        }
        keep(XCUIScreen.main.screenshot(), "place-after")
    }

    func testAcrossTheTabs() throws {
        open("Calendar")
        // a tile on Go is a page over Go: the system's own swipe, one page
        open("Go")
        let tasks = el("sidebar-Tasks")
        waitFor(tasks, "Go has no Tasks tile")
        tasks.tap()
        waitFor(el("tasks-title"), "the tile didn't open Tasks")
        sleep(1)
        // (held still at the end, the system's swipe needs well over half the page, or it slides back)
        swipeIn("page", by: 340)
        waitFor(tasks, "the swipe didn't go from Tasks to Go")
        XCTAssertTrue(tab("Go").isSelected)
        // and from Go's first screen, the tab before it
        swipeIn("tab")
        waitTab("Calendar", "the swipe didn't go from Go to the Calendar")
    }
}

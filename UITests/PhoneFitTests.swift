// covers: Sources/Kit/Kit.swift, Sources/Kit/KitControls.swift, Sources/Shell/ScreenNames.swift, Sources/Screens/ActionsView.swift, Sources/Ideas/AtlasView.swift, Sources/Study/Maths/MathsPrepHome.swift
import XCTest

/// Does every screen fit an iPhone held upright (his Dec 23 2026 yes to "go through every screen at phone size")? Each screen opens by
/// its View map name (`nexus://screen/<name>`), is looked at as it opens and one page further down, and fails for the two faults the
/// first pass found by eye:
///   - squeezed: words in a column so narrow they stand a word a line (History's rows, the Atlas's titles: a chip and a button beside
///     them took the row),
///   - over the edge: words or a button past the side of the screen, outside a strip that scrolls sideways.
/// WidthPhoneTests does the other way up. Its pictures are "phone-fit-<name>" and "phone-fit-<name>-lower".
final class PhoneFitPhoneTests: XCTestCase {
    let app = XCUIApplication()

    /// Every screen with a name but Learn, the Browser and YouTube (web pages, whose words are the page's own).
    static let first = ["today", "home", "planner", "calendar", "tasks", "someday", "inbox", "time", "habits", "applications", "recordings", "drop",
                        "mail", "messages", "money", "library", "books"]
    static let second = ["study", "studyPage", "bank", "courses", "exams", "subject", "project", "ideas", "claude", "history", "notices",
                         "reports", "mytools", "printer", "spending", "trips", "budget", "syllabus", "smarthome", "files", "guide", "settings", "second"]

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    private func start(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestProject"] + more
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 5) { sample.tap() }
    }

    func testEveryScreenFitsUpright() throws {
        start()
        try look(Self.first)
    }

    func testTheOtherScreensFitUpright() throws {
        start()
        try look(Self.second)
    }

    /// On its side the timer and the + stand beside the tab bar, not in a row of their own over the page (iOS 26, 800 points or wider).
    func testSidewaysFootIsOneRow() throws {
        start(["-NexusTestTime"])
        XCUIDevice.shared.orientation = .landscapeLeft
        _ = app.goStraight(to: "today", until: app.buttons["phone-add"].firstMatch)
        let add = app.buttons["phone-add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10), "no + with the iPhone on its side")
        shot("fit-sideways")
        let win = app.windows.firstMatch.frame
        if #available(iOS 26.0, *), win.width >= 800 {
            let bar = app.tabBars.firstMatch
            XCTAssertTrue(bar.waitForExistence(timeout: 5))
            let today = bar.buttons["Today"].firstMatch.frame
            XCTAssertLessThan(abs(add.frame.midY - today.midY), 24, "the + is not on the tab bar's row: \(add.frame) and \(today)")
            add.tap()
            XCTAssertTrue(app.navigationBars["Capture"].waitForExistence(timeout: 10), "the + beside the tab bar didn't open Capture")
            shot("fit-sideways-capture")
        }
    }

    // MARK: looking

    private func look(_ names: [String]) throws {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var faults: [String] = []
        for name in names {
            app.open(URL(string: "nexus://screen/" + name)!)
            let open = springboard.buttons["Open"].firstMatch
            if open.waitForExistence(timeout: 1.5) { open.tap() }
            sleep(2)
            shot("fit-" + name)
            faults += try found(name)
            // (up the page's left margin: from the middle it can take hold of the Time screen's dial instead)
            let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.75))
            low.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.25)))
            sleep(1)
            shot("fit-" + name + "-lower")
            faults += try found(name + " (lower)")
        }
        let words = faults.joined(separator: "\n")
        print("UISTEP fit \(faults.count) faults\n\(words)")
        XCTAssertTrue(faults.isEmpty, "these don't fit an iPhone:\n" + words)
    }

    private func found(_ name: String) throws -> [String] {
        let win = app.windows.firstMatch.frame
        var out: [String] = []
        walk(try app.snapshot(), win, strip: false, &out)
        return out.map { name + ": " + $0 }
    }

    static let bars: Set<XCUIElement.ElementType> = [.navigationBar, .toolbar, .tabBar, .keyboard, .webView]

    /// `strip`: inside something that scrolls sideways, where running off the side is the point.
    private func walk(_ s: XCUIElementSnapshot, _ win: CGRect, strip: Bool, _ out: inout [String]) {
        if Self.bars.contains(s.elementType) { return }
        let f = s.frame
        let sideways: Bool = strip || (s.elementType == .scrollView && Self.runsSideways(s))
        let seen: Bool = f.width > 1 && f.height > 1 && f.maxY > win.minY && f.minY < win.maxY
        if seen && (s.elementType == .staticText || s.elementType == .button) {
            if !sideways && Self.over(f, win) { out.append("over the edge: \"\(s.label.prefix(60))\" \(Int(f.minX))...\(Int(f.maxX))") }
            if s.elementType == .staticText && Self.squeezed(s.label, f) { out.append("squeezed: \"\(s.label.prefix(60))\" \(Int(f.width)) wide, \(Int(f.height)) tall") }
        }
        for c in s.children { walk(c, win, strip: sideways, &out) }
    }

    /// A strip of chips or cards: what is in it reaches past one of its own sides.
    static func runsSideways(_ s: XCUIElementSnapshot) -> Bool {
        var lo: CGFloat = s.frame.minX, hi: CGFloat = s.frame.maxX
        func reach(_ x: XCUIElementSnapshot) {
            if x.frame.width > 1 { lo = min(lo, x.frame.minX); hi = max(hi, x.frame.maxX) }
            for c in x.children { reach(c) }
        }
        for c in s.children { reach(c) }
        return s.frame.height < 420 && (lo < s.frame.minX - 2 || hi > s.frame.maxX + 2)
    }

    static func over(_ f: CGRect, _ win: CGRect) -> Bool {
        let past: Bool = f.minX < win.minX - 2 || f.maxX > win.maxX + 2
        // (a page or a row waiting wholly outside is not on the screen at all)
        return past && f.maxX > win.minX && f.minX < win.maxX
    }

    /// Four lines or more in a column narrower than a third of the page, of words that would fill fewer in a fair one.
    static func squeezed(_ label: String, _ f: CGRect) -> Bool {
        let words = label.split(separator: " ").count
        return words >= 4 && f.width < 110 && f.height > 76
    }

    private func shot(_ base: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = "phone-" + base
        a.lifetime = .keepAlways
        add(a)
    }
}

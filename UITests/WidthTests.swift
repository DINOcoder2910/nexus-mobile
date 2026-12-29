// covers: Sources/Shell/ScreenNames.swift, Sources/Shell/SubjectPage.swift, Sources/Screens/{ProjectPart,ProjectPage}.swift
import XCTest

/// Does each screen use the window's width (his Dec 11 2026 ask: "do this for all screens", with the View map showing which do)?
/// The laptop's twin is nexus desktop/tests/width.mjs, and this measures the same way: every screen opens by its View map name
/// (`nexus://screen/<name>`, Shell/ScreenNames.swift) and the share of the page's height that has something in the right third of
/// the screen's column (text, a button, a picture; not a list's full-width row, not the bars) is its fill. 0.25 or more is full
/// width. Each screen's number goes to the log as "UISTEP width {…}", which nexus tools/viewmap-widths.mjs reads into the View
/// map. The iPad runs in landscape beside the sidebar; the iPhone (WidthPhoneTests) on its side, where a screen is widest.
class WidthTests: XCTestCase {
    let app = XCUIApplication()
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    /// The screens measured (View map "screen/<name>"; project = a side project's page, the subject page of a project).
    static let names = ["home", "today", "planner", "calendar", "tasks", "someday", "inbox", "study", "courses", "exams", "subject",
                        "project", "studyPage", "bank", "learn", "applications", "recordings", "ideas", "time", "habits", "guide",
                        "files", "settings", "claude", "drop", "mail", "youtube", "browser", "messages"]
    /// The screens that must stay full width (the case fails if one goes narrow): each measured full on the UI check of Dec 11
    /// 2026 on both devices. Not here: the Calendar (its week grid is drawn lines, which have no element to measure; the
    /// screenshot shows it fills the width), Browser and YouTube (only their empty start on the test iPad).
    static var full: [String] {
        var out: [String] = []
        for n in names where !["calendar", "browser", "youtube"].contains(n) { out.append(n) }
        return out
    }

    // (the iPhone stayed on its side for the class that ran next)
    override func tearDown() { if phone { XCUIDevice.shared.orientation = .portrait } }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        // Applications opens on the tab it was last left on, and ApplicationsPadTests leaves Research (one short table, 0.24 on
        // train 12 run 9): the argument domain pins Schools (its name of before, tracker, opens it too)
        app.launchArguments = ["-NexusTestProject", "-apps.tab", "tracker"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 5) { sample.tap() }
    }

    func testEveryScreenUsesTheWidth() throws {
        var narrow: [String] = []
        for name in Self.names {
            app.open(URL(string: "nexus://screen/" + name)!)
            let open = springboard.buttons["Open"].firstMatch
            if open.waitForExistence(timeout: 2) { open.tap() }
            sleep(2)
            // Home's sky is one drawing over the whole width, which counts as a card here, and on an iPhone on its side it is the whole
            // first screen: what is measured is the page under it
            if phone && name == "home" { pastTheSky() }
            var fill = try measure()
            // a screen still reading (train 16: Learn was blank at 2 s while the backend was busy) is measured once more
            if Self.full.contains(name) && fill < 0.25 { sleep(5); fill = try measure() }
            let device = phone ? "iphone" : "ipad"
            print("UISTEP width {\"device\":\"\(device)\",\"id\":\"screen/\(name)\",\"fill\":\(Self.rounded(fill))}")
            if Self.full.contains(name) && fill < 0.25 { narrow.append("\(name) \(Self.rounded(fill))") }
            let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            a.name = (phone ? "phone-width-" : "width-") + name
            a.lifetime = .keepAlways
            add(a)
        }
        XCTAssertTrue(narrow.isEmpty, "full-width screens went narrow: " + narrow.joined(separator: ", "))
    }

    /// Slides Home until what stands under its sky begins in the upper half.
    func pastTheSky() {
        let under = app.descendants(matching: .any)["needs-you"].firstMatch
        for _ in 0..<5 {
            if under.exists && under.frame.minY < app.windows.firstMatch.frame.midY { return }
            // (right of the tab bar and left of the +; the page's own margin may be outside the safe area here)
            let win = app.windows.firstMatch
            win.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.65))
                .press(forDuration: 0.05, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.25)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(under.exists, "nothing under Home's sky")
    }

    static func rounded(_ x: Double) -> Double { (x * 100).rounded() / 100 }

    /// The screen's column: the window right of the sidebar (the iPad, sidebar showing) or the whole window.
    func column(_ root: XCUIElementSnapshot) -> CGRect {
        let win = app.windows.firstMatch.frame
        var left = win.minX
        if let side = find(root, { Self.isSidebar($0) }),
           side.frame.minX < win.minX + 4, side.frame.width < win.width / 2 {
            left = side.frame.maxX
        }
        return CGRect(x: left, y: win.minY, width: win.maxX - left, height: win.height)
    }

    static func isSidebar(_ s: XCUIElementSnapshot) -> Bool {
        if s.elementType != .collectionView { return false }
        return s.identifier == "Sidebar" || s.label == "Sidebar"
    }

    func find(_ s: XCUIElementSnapshot, _ test: (XCUIElementSnapshot) -> Bool) -> XCUIElementSnapshot? {
        if test(s) { return s }
        for c in s.children { if let f = find(c, test) { return f } }
        return nil
    }

    static let ink: Set<XCUIElement.ElementType> = [.staticText, .image, .button, .textField, .secureTextField, .textView, .switch,
                                                     .slider, .link, .progressIndicator, .segmentedControl, .stepper, .icon]
    static let skip: Set<XCUIElement.ElementType> = [.navigationBar, .toolbar, .tabBar, .keyboard, .alert, .sheet]

    /// Everything drawn in the column (not the bars at the top and bottom, not the sidebar).
    func inks(_ s: XCUIElementSnapshot, _ col: CGRect, _ out: inout [CGRect]) {
        if Self.skip.contains(s.elementType) { return }
        if Self.isSidebar(s) { return }
        let f = s.frame
        let counts = Self.ink.contains(s.elementType) || (s.elementType == .other && !s.label.isEmpty && s.children.isEmpty)
        if counts && Self.inColumn(f, col) { out.append(f) }
        for c in s.children { inks(c, col, &out) }
    }

    /// Drawn, inside the column, and not as wide as it (a list's row, a card spanning the page).
    static func inColumn(_ f: CGRect, _ col: CGRect) -> Bool {
        let wide: CGFloat = col.width * 0.97
        if f.width <= 1 || f.height <= 1 || f.width >= wide { return false }
        if f.maxY <= col.minY || f.minY >= col.maxY { return false }
        let left: CGFloat = col.minX - 1
        return f.minX >= left
    }

    /// The share of 16 pt bands, from the column's top ink to its lowest, with ink in the right third.
    func measure() throws -> Double {
        let root = try app.snapshot()
        let col = column(root)
        var all: [CGRect] = []
        inks(root, col, &all)
        if all.isEmpty { return 0 }
        var top: CGFloat = all[0].minY
        var bottom: CGFloat = all[0].maxY
        for f in all {
            if f.minY < top { top = f.minY }
            if f.maxY > bottom { bottom = f.maxY }
        }
        if bottom > col.maxY { bottom = col.maxY }
        let bands: Int = Self.band(bottom, top) + 1
        let right: CGFloat = col.minX + col.width * 2 / 3
        var hit = Set<Int>()
        for f in all where f.maxX > right {
            let from: Int = Self.band(f.minY, top)
            var to: Int = Self.band(min(f.maxY, bottom), top)
            if to > bands - 1 { to = bands - 1 }
            if from <= to { for b in from...to { hit.insert(b) } }
        }
        return Double(hit.count) / Double(bands)
    }

    /// Which 16 pt band a height is in, counted from the top.
    static func band(_ y: CGFloat, _ top: CGFloat) -> Int {
        let d: CGFloat = (y - top) / 16
        if d <= 0 { return 0 }
        return Int(d.rounded(.down))
    }
}

/// The same on the iPhone, on its side (`ui-check.yml` runs every "…PhoneTests" class on its iPhone simulator).
final class WidthPhoneTests: WidthTests {
    override class var forPhone: Bool { true }
}

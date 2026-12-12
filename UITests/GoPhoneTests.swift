// covers: Sources/Screens/PhoneLauncher.swift, NC/Launcher.swift, Widgets/NexusLaunchWidget.swift
import XCTest

/// Go, the iPhone's launch grid (Dec 10 2026): nexus://go (the Go widget's tile, Control Center's Go) opens it; the big buttons and
/// a tile for every place show; holding a tile hides it and the foot shows it again; a tile opens its place. The screenshots
/// ("phone-go-…") are the preview, light and dark.
final class GoPhoneTests: XCTestCase {
    let app = XCUIApplication()
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() { continueAfterFailure = false }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) phone-go-\(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = "phone-go-" + name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func openGo(dark: Bool) {
        app.launchArguments = dark ? ["-NexusTestDark"] : []
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        let ask = springboard.alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
        sleep(1)
        app.open(URL(string: "nexus://go")!)
        let open = springboard.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 3) { open.tap() }
        XCTAssertTrue(el("sidebar-Tasks").waitForExistence(timeout: 15), "nexus://go didn't open Go")
    }

    func testGoGrid() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone only") }
        openGo(dark: false)
        for id in ["launch-capture", "launch-photo", "launch-sayit", "launch-search", "sidebar-Tasks"] {
            XCTAssertTrue(el(id).waitForExistence(timeout: 5), "Go has no \(id)")
        }
        // Today and the Calendar are tabs on the iPhone, so Go has no tile for them (Dec 10 2026)
        XCTAssertFalse(el("sidebar-Today").exists, "Go repeats the Today tab")
        shot("1-grid")

        // the rest of the places, lower down: drag the grid up from a tile in its middle (never a whole-app swipe)
        let from = el("sidebar-Inbox").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -420)), withVelocity: .default, thenHoldForDuration: 0.3)
        sleep(1)
        XCTAssertTrue(el("sidebar-Settings").exists, "Go has no Settings tile")
        XCTAssertTrue(el("sidebar-How Nexus works").exists, "Go has no How Nexus works tile")
        shot("2-everything-else")

        // hold a tile: Hide from Go; it goes, and the foot brings it back
        let ideas = el("sidebar-Ideas")
        XCTAssertTrue(ideas.waitForExistence(timeout: 5), "no Ideas tile")
        ideas.press(forDuration: 1.2)
        let hide = app.buttons["Hide from Go"].firstMatch
        XCTAssertTrue(hide.waitForExistence(timeout: 5), "holding a tile has no Hide from Go")
        hide.tap()
        sleep(1)
        XCTAssertFalse(el("sidebar-Ideas").exists, "the hidden tile is still there")
        let foot = el("launch-show-hidden")
        XCTAssertTrue(foot.waitForExistence(timeout: 5), "no Show hidden at the foot")
        shot("3-hidden")
        foot.tap()
        XCTAssertTrue(el("sidebar-Ideas").waitForExistence(timeout: 5), "Show didn't bring the tile back")

        // a tile opens its place: Go goes off screen under it
        el("sidebar-Ideas").tap()
        sleep(2)
        let settings = el("sidebar-Settings")
        XCTAssertFalse(settings.exists && settings.isHittable, "the Ideas tile didn't open Ideas")
        shot("5-opened-ideas")
    }

    func testGoGridDark() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone only") }
        openGo(dark: true)
        XCTAssertTrue(el("launch-capture").waitForExistence(timeout: 5), "Go has no Capture button")
        shot("4-grid-dark")
    }
}

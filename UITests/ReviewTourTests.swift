// covers: Sources/Shell/Sidebar.swift, Sources/Screens/{HomeView,TodayView,PlannerView,TasksView,SettingsView}.swift
// weekly: it takes pictures or measures and checks nothing a push could break (tools/ui-pick/plan.py)
import XCTest
import UIKit

/// A look-around for design reviews (Dec 4 2026, "Run AI review rounds on all of Nexus"): one screenshot of each main screen on
/// sample data, light and dark ("tour-…", "phone-tour-…"), for scoring the screens before and after a polish round. It only looks:
/// a screen it can't reach is noted in the log, never a failure. `ReviewTourPhoneTests` runs it on the iPhone.
class ReviewTourTests: XCTestCase {
    var app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ base: String) {
        let name = (phone ? "phone-tour-" : "tour-") + base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func launch(dark: Bool) {
        app = XCUIApplication()
        app.launchArguments = dark ? ["-NexusTestDark"] : []
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 8) { sample.tap() }
        _ = app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20)
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
        sleep(1)
    }

    /// The sidebar row whose label starts with `title` (rows add a count after the name).
    func row(_ title: String) -> XCUIElement {
        let starts = NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, title + ",")
        let b = app.buttons.matching(starts).firstMatch
        if b.exists { return b }
        return app.cells.matching(starts).firstMatch
    }

    func visit(_ title: String, _ name: String, _ mode: String) {
        var e = row(title)
        var tries = 0
        while !(e.exists && e.isHittable) && tries < 4 {
            let list = app.collectionViews.firstMatch
            if list.exists { list.swipeUp(velocity: .slow) }
            e = row(title)
            tries += 1
        }
        guard e.exists && e.isHittable else { print("TOUR can't reach \(title)"); return }
        e.tap()
        sleep(2)
        shot("\(name)-\(mode)")
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        launch(dark: dark)
        let places: [(String, String)] = [("Home", "home"), ("Today", "today"), ("Planner", "planner"), ("Tasks", "tasks"),
                                          ("Calendar", "calendar"), ("Study", "study"), ("Inbox", "inbox"), ("Ideas", "ideas"),
                                          ("Settings", "settings")]
        for (title, name) in places { visit(title, name, mode) }
    }

    func runPhone(dark: Bool) {
        let mode = dark ? "dark" : "light"
        launch(dark: dark)
        for title in ["Today", "Calendar", "Study", "Subjects", "Go"] {
            let tab = app.tabBars.buttons[title].firstMatch
            guard tab.waitForExistence(timeout: 5) else { print("TOUR no tab \(title)"); continue }
            tab.tap()
            sleep(2)
            shot("\(title.lowercased())-\(mode)")
        }
    }

    func testTourLight() { if phone { runPhone(dark: false) } else { run(dark: false) } }
    func testTourDark() { if phone { runPhone(dark: true) } else { run(dark: true) } }
}

final class ReviewTourPhoneTests: ReviewTourTests {
    override class var forPhone: Bool { true }
}

// covers: Sources/Shell/PhoneGoTab.swift, Sources/Screens/PhoneLauncher.swift
// weekly: it takes pictures or measures and checks nothing a push could break (tools/ui-pick/plan.py)
import XCTest

/// A walk over the whole iPhone app (Dec 10 2026, "the iPhone app is in shambles, so many menus"): every tab, its top bar's
/// buttons and menus, each place one level in, scrolled. Screenshots are named "phone-tour-…"; each screen's top-bar buttons are
/// printed as "TOUR <screen>: <labels>" in the log. It asserts nothing beyond the app starting: it is a map, not a check.
/// Skips itself on the iPad.
final class PhoneTourPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func slug(_ s: String) -> String {
        let keep = s.lowercased().map { c -> Character in c.isLetter || c.isNumber ? c : "-" }
        return String(String(keep).prefix(24))
    }

    func start() {
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        _ = app.descendants(matching: .any)["today-list"].waitForExistence(timeout: 20)
        sleep(2)
    }

    /// Back to a tab's first screen: its button twice (the second pops its stack), after closing what is open over it.
    func home(_ tab: String) {
        app.leaveBrowser()
        closeOver()
        let b = app.tabBars.buttons[tab]
        if b.waitForExistence(timeout: 3) {
            b.tap()
            usleep(400_000)
            b.tap()
            sleep(1)
        }
    }

    /// Closes a menu, a sheet or a cover: Escape-like buttons first, then a drag down from near the top.
    func closeOver() {
        for _ in 0..<3 {
            if app.tabBars.firstMatch.exists && app.tabBars.firstMatch.isHittable { return }
            var closed = false
            for label in ["Cancel", "Done", "Close", "Not now"] {
                let b = app.buttons[label].firstMatch
                if b.exists && b.isHittable { b.tap(); closed = true; sleep(1); break }
            }
            if closed { continue }
            let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
            let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
            top.press(forDuration: 0.05, thenDragTo: low)
            sleep(1)
        }
    }

    /// The top bar's buttons, printed; each one pressed in turn (a menu, a sheet or a page), shot, then closed.
    func walkBar(_ screen: String, tab: String, reopen: () -> Void) {
        let bar = app.navigationBars.firstMatch
        guard bar.waitForExistence(timeout: 3) else { print("TOUR \(screen): no top bar"); return }
        let n = bar.buttons.count
        var labels: [String] = []
        for i in 0..<n { labels.append(bar.buttons.element(boundBy: i).label) }
        print("TOUR \(screen): \(labels.joined(separator: " | "))")
        for (i, label) in labels.enumerated() where i < 6 {
            reopen()
            let bar2 = app.navigationBars.firstMatch
            guard bar2.buttons.count > i else { continue }
            let b = bar2.buttons.element(boundBy: i)
            guard b.exists && b.isHittable, b.label != "Back" else { continue }
            b.tap()
            sleep(2)
            shot("phone-tour-\(screen)-bar\(i)-\(slug(label))")
            home(tab)
        }
    }

    func scrolls(_ screen: String, times: Int) {
        for k in 1...times {
            let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
            let b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
            a.press(forDuration: 0.05, thenDragTo: b)
            sleep(1)
            shot("phone-tour-\(screen)-scroll\(k)")
        }
    }

    /// Every tab: its first screen, its top bar's buttons, and the screen scrolled.
    func testWalkTheTabs() {
        start()
        let tabs = app.tabBars.buttons
        var names: [String] = []
        for i in 0..<tabs.count { names.append(tabs.element(boundBy: i).label) }
        print("TOUR tabs: \(names.joined(separator: " | "))")
        for (i, name) in names.enumerated() {
            home(name)
            let screen = "\(i)-\(slug(name))"
            shot("phone-tour-\(screen)")
            walkBar(screen, tab: name) { home(name) }
            home(name)
            scrolls(screen, times: name == "More" || name == "Go" || name == "Subjects" ? 6 : 3)
        }
    }

    /// Each place on More (or the launcher), one level in: shot, its top bar printed and its buttons pressed.
    func testWalkThePlaces() {
        start()
        let places = ["Home", "Planner", "Tasks", "Applications", "Study", "Recordings", "Drop", "Mail", "Messages", "Inbox",
                      "Someday", "Ideas", "YouTube", "Browser", "Claude", "Habits", "Time", "Files", "Settings", "How Nexus works"]
        let tab = app.tabBars.buttons["More"].exists ? "More" : "Go"
        for p in places {
            func open() -> Bool {
                home(tab)
                let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ OR identifier == %@", "sidebar-" + p, "sidebar-" + p.lowercased())).firstMatch
                var tries = 0
                while !(row.exists && row.isHittable) && tries < 10 {
                    let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
                    let b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                    a.press(forDuration: 0.05, thenDragTo: b)
                    tries += 1
                }
                guard row.exists && row.isHittable else { return false }
                row.tap()
                sleep(2)
                return true
            }
            guard open() else { print("TOUR place \(p): not found"); continue }
            let screen = "place-\(slug(p))"
            shot("phone-tour-\(screen)")
            scrolls(screen, times: 1)
            walkBar(screen, tab: tab) { _ = open() }
        }
    }

    /// A subject's page from the Subjects tab, with its parts.
    func testWalkASubject() {
        start()
        let tab = app.tabBars.buttons["Subjects"]
        guard tab.waitForExistence(timeout: 5) else { print("TOUR no Subjects tab"); return }
        home("Subjects")
        let first = app.cells.element(boundBy: 2)
        guard first.waitForExistence(timeout: 5) else { return }
        first.tap()
        sleep(2)
        shot("phone-tour-subject")
        let bar = app.navigationBars.firstMatch
        var labels: [String] = []
        for i in 0..<bar.buttons.count { labels.append(bar.buttons.element(boundBy: i).label) }
        print("TOUR subject: \(labels.joined(separator: " | "))")
        scrolls("subject", times: 3)
    }
}

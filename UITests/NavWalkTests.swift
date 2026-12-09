// covers: Sources/Shell/SidebarLayoutModel.swift
import XCTest
import UIKit

/// The Back walker (Dec 9 2026, "go through every screen and fix what's not nice: Back going to a weird page, hard to get back"): on each
/// main screen, every button in the page is pressed once from a fresh start of that screen, and what happened is written to the log as
/// a `NAVWALK` line: went to a page (and whether its Back comes back to the same screen), opened a sheet (and whether it has a way out),
/// or nothing seen. It only looks and reports, never fails; a screenshot ("walk-…") of each screen and of each odd press is kept.
/// Run it on purpose (`[ui-only: NavWalkTests]` or Run workflow); `NavWalkPhoneTests` walks the iPhone's tabs.
class NavWalkTests: XCTestCase {
    var app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }
    var shots = 0

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ base: String) {
        shots += 1
        let clean = base.replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: "/", with: "_")
        let name = (phone ? "phone-walk-" : "walk-") + String(format: "%03d-", shots) + String(clean.prefix(40))
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func say(_ line: String) { print("NAVWALK " + line) }

    func launch() {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestNavTrace"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 8) { sample.tap() }
        _ = app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20)
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
        sleep(1)
    }

    // MARK: where things are

    var sidebar: XCUIElement { app.collectionViews["Sidebar"].exists ? app.collectionViews["Sidebar"] : app.collectionViews.firstMatch }

    /// The left edge of the page: right of the sidebar on the iPad, the whole width on the iPhone.
    func pageLeft() -> CGFloat {
        if phone { return 0 }
        let s = sidebar
        if s.exists { return s.frame.maxX }
        return 0
    }

    /// The page's navigation bar (the one right of the sidebar), if it has one.
    func pageBar() -> XCUIElement? {
        let left = pageLeft()
        for b in app.navigationBars.allElementsBoundByIndex where b.exists && b.frame.minX >= left - 2 && b.frame.width > 100 {
            return b
        }
        return nil
    }

    /// What the page shows, enough to tell one page from another: its bar's title, else its first words.
    func look() -> String {
        if let b = pageBar() {
            let t = b.identifier
            if !t.isEmpty { return t }
            let s = b.staticTexts.firstMatch
            if s.exists && !s.label.isEmpty { return s.label }
        }
        let left = pageLeft()
        var words: [String] = []
        for t in app.staticTexts.allElementsBoundByIndex.prefix(40) where t.exists && t.frame.minX >= left && !t.label.isEmpty {
            words.append(String(t.label.prefix(30)))
            if words.count >= 2 { break }
        }
        return words.joined(separator: " | ")
    }

    /// The page bar's Back (the arrow iOS puts first in the bar of a pushed page).
    func backButton() -> XCUIElement? {
        guard let b = pageBar() else { return nil }
        let byId = b.buttons["BackButton"]
        if byId.exists { return byId }
        let first = b.buttons.element(boundBy: 0)
        if first.exists && first.frame.minX < b.frame.minX + 60 && first.isHittable { return first }
        return nil
    }

    /// A sheet or cover over the page: a second window-sized element with its own bar, or a "Done"/"Close"/"Cancel" in view.
    func wayOut() -> XCUIElement? {
        for word in ["Done", "Close", "Cancel", "Back", "Not now", "OK"] {
            let b = app.buttons[word]
            if b.exists && b.isHittable { return b }
        }
        let x = app.buttons.matching(NSPredicate(format: "label == 'Close' OR label == 'xmark' OR label CONTAINS[c] 'close'")).firstMatch
        if x.exists && x.isHittable { return x }
        return nil
    }

    /// Presses that would start, send or change something for good, or leave the app.
    let skip = try! NSRegularExpression(pattern: "delete|remove|clear|sign out|disconnect|send|record|^start|^stop|call|share|install|import|export|print|publish|copy|undo|archive|done|tick|complete|mark|keep|accept|reset|log out|erase|pencil|ink|speak|listen|dictat|mic", options: [.caseInsensitive])

    /// The page's buttons, named by their words (or id), top to bottom, as many as `max`.
    func presses(max: Int) -> [String] {
        let left = pageLeft()
        let bottom = app.windows.firstMatch.frame.maxY
        var seen = Set<String>()
        var out: [String] = []
        for b in app.buttons.allElementsBoundByIndex.prefix(160) {
            guard b.exists else { continue }
            let f = b.frame
            if f.minX < left || f.maxY > bottom - 30 || f.minY < 0 || f.width < 6 { continue }
            if let bar = pageBar(), bar.frame.contains(CGPoint(x: f.midX, y: f.midY)) { continue }
            let name = b.label.isEmpty ? b.identifier : b.label
            if name.isEmpty || seen.contains(name) { continue }
            let range = NSRange(location: 0, length: (name as NSString).length)
            if skip.firstMatch(in: name, range: range) != nil { continue }
            seen.insert(name)
            out.append(name)
            if out.count >= max { break }
        }
        return out
    }

    func press(_ name: String) -> Bool {
        let left = pageLeft()
        let all = app.buttons.matching(NSPredicate(format: "label == %@ OR identifier == %@", name, name))
        for b in all.allElementsBoundByIndex where b.exists && b.isHittable && b.frame.minX >= left {
            b.tap()
            return true
        }
        return false
    }

    // MARK: the walk

    /// Walks one screen: `open` brings it up fresh (its sidebar row or tab, tapped again).
    func walk(_ place: String, max: Int = 12, open: () -> Bool) {
        guard open() else { say("\(place) | can't open"); return }
        sleep(2)
        let home = look()
        shot(place)
        let list = presses(max: max)
        say("\(place) | screen \"\(home)\" | \(list.count) presses: \(list.joined(separator: ", "))")
        for name in list {
            guard open() else { say("\(place) | \(name) | can't reopen the screen"); continue }
            sleep(1)
            if look() != home {
                // the row again didn't bring the screen back to its first page
                say("\(place) | ODD: tapping \(place) again shows \"\(look())\", not its first page \"\(home)\"")
            }
            guard press(name) else { say("\(place) | \(name) | gone"); continue }
            sleep(2)
            let now = look()
            if let back = backButton(), now != home {
                back.tap()
                sleep(2)
                let after = look()
                if after == home {
                    say("\(place) | \(name) | went to \"\(now)\" | Back ok")
                } else {
                    say("\(place) | \(name) | ODD: went to \"\(now)\"; Back landed on \"\(after)\", not \"\(home)\"")
                    shot("\(place)-\(name)-back")
                }
            } else if now != home {
                if let out = wayOut() {
                    let word = out.label
                    out.tap()
                    sleep(2)
                    let after = look()
                    say("\(place) | \(name) | page became \"\(now)\" with no Back; \(word) gave \"\(after)\"" + (after == home ? "" : " ODD"))
                } else {
                    say("\(place) | \(name) | ODD: page became \"\(now)\" with no Back and no Done/Close")
                    shot("\(place)-\(name)-stuck")
                }
            } else if let out = wayOut() {
                // a sheet over the page, or a menu
                let word = out.label
                out.tap()
                sleep(1)
                say("\(place) | \(name) | opened something over the page; \(word) closed it")
            } else {
                say("\(place) | \(name) | nothing seen")
            }
        }
    }

    func row(_ title: String) -> XCUIElement {
        let starts = NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, title + ",")
        let b = sidebar.buttons.matching(starts).firstMatch
        if b.exists { return b }
        return sidebar.cells.matching(starts).firstMatch
    }

    func openRow(_ title: String) -> Bool {
        var e = row(title)
        var tries = 0
        while !(e.exists && e.isHittable) && tries < 6 {
            sidebar.swipeUp(velocity: .slow)
            e = row(title)
            tries += 1
        }
        var back = 0
        while !(e.exists && e.isHittable) && back < 8 {
            sidebar.swipeDown(velocity: .slow)
            e = row(title)
            back += 1
        }
        guard e.exists && e.isHittable else { return false }
        e.tap()
        return true
    }

    func testWalkPad() {
        if phone { return }
        launch()
        let places = ["Home", "Today", "Planner", "Tasks", "Calendar", "Applications", "Study", "Recordings", "Drop", "Mail",
                      "Messages", "Inbox", "Ideas", "YouTube", "Browser", "Habits", "Time", "Files", "Settings", "Chemistry HL"]
        for p in places { walk(p) { openRow(p) } }
    }

    func testWalkPhone() {
        if !phone { return }
        launch()
        let tabs = ["Today", "Calendar", "Inbox", "Subjects", "More"]
        for t in tabs {
            walk(t) {
                let tab = app.tabBars.buttons[t].firstMatch
                guard tab.waitForExistence(timeout: 5) else { return false }
                tab.tap()
                // tapping the shown tab again goes back to its first page
                tab.tap()
                return true
            }
        }
    }
}

final class NavWalkPhoneTests: NavWalkTests {
    override class var forPhone: Bool { true }
}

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

    /// What the page shows, enough to tell one page from another: the screen and how many pages deep (from the app's nav trace,
    /// -NexusTestNavTrace), and the page bar's title.
    func look() -> String {
        let t = app.descendants(matching: .any)["nav-trace"].firstMatch
        let parts = t.exists ? t.label.components(separatedBy: " | ") : []
        var screen = "?"
        var depth = "0"
        for p in parts {
            if p.hasPrefix("screen -> ") { screen = String(p.dropFirst(10)) }
            if p.hasPrefix("path ") {
                let bits = p.components(separatedBy: " -> ")
                if bits.count == 2 { depth = bits[1] }
            }
        }
        var title = ""
        if let b = pageBar() { title = b.identifier }
        return "\(screen.prefix(40)) d\(depth) \(title.prefix(40))"
    }

    /// How many pages deep the page is (the number after "d" in `look()`).
    func depthOf(_ l: String) -> Int {
        for w in l.components(separatedBy: " ") where w.hasPrefix("d") {
            if let n = Int(w.dropFirst()) { return n }
        }
        return 0
    }

    /// Closes what a press left over the page: a menu, a sheet, the Claude panel (Esc on the iPad's keyboard).
    func calm() {
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        usleep(300000)
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        usleep(300000)
    }

    /// The page's Back: the arrow iOS puts first in a pushed page's bar (any bar: with the sidebar floating over the page, the
    /// page's bar starts under it).
    func backButton() -> XCUIElement? {
        for b in app.navigationBars.allElementsBoundByIndex where b.exists {
            let byId = b.buttons["BackButton"]
            if byId.exists && byId.isHittable { return byId }
        }
        if let b = pageBar() {
            let first = b.buttons.element(boundBy: 0)
            if first.exists && first.frame.minX < b.frame.minX + 60 && first.isHittable && first.label != "Show Sidebar" { return first }
        }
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
    let skip = try! NSRegularExpression(pattern: "^app feedback$|^claude$|sonnet|opus|haiku|api key|your plan|delete|remove|clear|sign out|disconnect|send|record|^start|^stop|call|share|install|import|export|print|publish|copy|undo|archive|done|tick|complete|mark|keep|accept|reset|log out|erase|pencil|ink|speak|listen|dictat|mic", options: [.caseInsensitive])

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

    /// Goes in from a screen (the first press that opens a page on top, up to four deep), then Back all the way: each Back should
    /// land one page up, on the same screen, ending where it started.
    func deep(_ place: String, open: () -> Bool) {
        guard open() else { say("\(place) | deep | can't open"); return }
        sleep(2)
        calm()
        var trail: [String] = [look()]
        var via: [String] = [""]
        for _ in 0..<4 {
            let here = trail[trail.count - 1]
            var moved = false
            for name in presses(max: 14) {
                guard press(name) else { continue }
                sleep(2)
                let now = look()
                if depthOf(now) > depthOf(here) {
                    trail.append(now)
                    via.append(name)
                    moved = true
                    break
                }
                if now != here {
                    // went sideways (another screen, a tab of the same page): back to where the trail is, or stop
                    if let back = backButton() { back.tap(); sleep(2) } else { calm() }
                    if look() != here { say("\(place) | deep | \(name) went to \(now) and Back didn't return to \(here)"); break }
                } else {
                    calm()
                }
            }
            if !moved { break }
        }
        shot("\(place)-deep")
        var steps: [String] = []
        for i in 0..<trail.count { steps.append((via[i].isEmpty ? "" : via[i] + " → ") + trail[i]) }
        say("\(place) | deep trail: " + steps.joined(separator: "  ⟶  "))
        var i = trail.count - 1
        while i > 0 {
            guard let back = backButton() else {
                say("\(place) | deep | ODD: on \(trail[i]) there is no Back")
                shot("\(place)-deep-noback")
                break
            }
            back.tap()
            sleep(2)
            let after = look()
            if after != trail[i - 1] {
                say("\(place) | deep | ODD: Back from \(trail[i]) landed on \(after), not \(trail[i - 1])")
                shot("\(place)-deep-back\(i)")
                break
            }
            i -= 1
        }
        if i == 0 { say("\(place) | deep | Back unwound \(trail.count - 1) pages ok") }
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
        let places = ["Chemistry HL", "Study", "Home", "Today", "Tasks", "Applications", "Recordings", "Mail", "Inbox", "Ideas",
                      "Settings", "Files", "Calendar"]
        for p in places {
            deep(p) { openRow(p) }
            calm()
        }
    }

    func testWalkPhone() {
        if !phone { return }
        launch()
        let tabs = ["Today", "Calendar", "Inbox", "Subjects", "More"]
        for t in tabs {
            deep(t) {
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

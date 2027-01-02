import XCTest

extension XCUIElement {
    /// For the start screen's "Try with sample data": true once it is there to tap, false as soon as the app says its data folder is
    /// in (Sources/Common/TestSpeed.swift, "nexus-data-in"), because then it won't come. `waitForExistence` waited its whole time out,
    /// up to 20 s, in every test after a simulator's first (Dec 22 2026: the data stays from test to test).
    func offered(timeout: TimeInterval) -> Bool {
        let dataIn = XCUIApplication().descendants(matching: .any)["nexus-data-in"].firstMatch
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if exists { return true }
            if dataIn.exists { return false }
            usleep(200_000)
        }
        return exists
    }
}

extension XCUIApplication {
    /// A screen by its link (Sources/Shell/ScreenNames.swift), for a test about what is on it and not about the way there; iOS may
    /// ask "Open in Nexus?" first. False when `sign` isn't on screen within the time. It starts the app anew: what was going on is over.
    func goStraight(to link: String, until sign: XCUIElement, timeout: TimeInterval = 30) -> Bool {
        open(URL(string: link.contains(":") ? link : "nexus://screen/" + link)!)
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"].firstMatch
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if sign.exists { return true }
            if ask.exists { ask.tap() }
            usleep(300_000)
        }
        return sign.exists
    }

    /// Taps it with the iPad's number pad up: that is a bubble since iPadOS 26, and what stands beside it takes no tap (`tap()` fails on it)
    /// until the bubble is gone, which a first press anywhere beside it does.
    func tapBesidePad(_ e: XCUIElement) {
        if !e.isHittable {
            e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            let end = Date().addingTimeInterval(4)
            while !e.isHittable && Date() < end { usleep(200_000) }
        }
        e.tap()
    }

    /// A new task from Tasks: the bar's + on the iPad, the floating one on the iPhone (its bar has none).
    func tapNewTask() {
        let add = buttons[UIDevice.current.userInterfaceIdiom == .phone ? "phone-add" : "new-task"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10), "no + on Tasks")
        add.tap()
    }

    /// Tasks' View (Dec 28 2026: how the tasks look, the filters, the saved views): each of these pressed in it, then Done.
    func tasksView(_ ids: String...) {
        let open = descendants(matching: .any)["tasks-filter"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 10), "no View on Tasks")
        open.tap()
        for id in ids {
            let b = buttons[id].firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: 5), "View has no \(id)")
            for _ in 0..<3 where !b.isHittable { descendants(matching: .any)["filter-panel"].firstMatch.swipeUp(velocity: .slow) }
            b.tap()
        }
        buttons["filter-done"].firstMatch.tap()
        sleep(1)
    }

    /// a tab of Tasks' More (Untouched, Sometime, Someday, and the empty ones)
    func tasksMore(_ name: String) {
        let more = descendants(matching: .any)["lens-tabs"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 8), "no More beside the tabs")
        for _ in 0..<5 where !more.isHittable {
            descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'lens-'")).allElementsBoundByIndex.last { $0.isHittable }?.swipeLeft(velocity: .slow)
        }
        more.tap()
        let tab = buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + "  ")).firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "More has no \(name)")
        tab.tap()
        sleep(1)
    }

    /// The Claude place's tabs: a row in the bar of a wide iPad, one menu under 760 points and on the iPhone.
    var claudePlaceTabs: XCUIElement {
        buttons.matching(NSPredicate(format: "identifier == 'claude-tabs' OR identifier == 'claude-tab-today'")).firstMatch
    }

    func claudeTab(_ id: String) {
        XCTAssertTrue(claudePlaceTabs.waitForExistence(timeout: 15), "the Claude place isn't open")
        let menu = buttons["claude-tabs"].firstMatch
        if menu.exists { menu.tap() }
        let tab = buttons["claude-tab-\(id)"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "no \(id) tab")
        tab.tap()
        sleep(1)
    }

    /// On Home: the row of Needs you opened (HomeNeedsYou.swift), until `sign`, something in its list, is there. A row past the first
    /// six stands behind "n more".
    @discardableResult
    func openNeed(_ id: String, until sign: XCUIElement) -> Bool {
        if sign.exists { return true }
        let row = buttons["needs-you-" + id].firstMatch, more = buttons["needs-you-more"].firstMatch
        if !row.waitForExistence(timeout: 15), more.waitForExistence(timeout: 5) {
            slide(to: more)
            more.tap()
        }
        guard row.waitForExistence(timeout: 10) else { return false }
        slide(to: row)
        row.tap()
        return sign.waitForExistence(timeout: 10)
    }

    /// Home slid until `e` can be pressed: short held drags on its right side, down the page and then back up.
    func slide(to e: XCUIElement) {
        for up in [true, false] {
            var n = 0
            while !(e.exists && e.isHittable && e.frame.maxY < frame.height * 0.9), n < 9 {
                let from = coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: up ? 0.75 : 0.35))
                from.press(forDuration: 0.05, thenDragTo: coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: up ? 0.35 : 0.75)))
                n += 1
            }
        }
    }

    /// the tab that is open, by its words on the menu or its light in the row
    func claudeTabIsOpen(_ id: String, _ words: String) -> Bool {
        let menu = buttons["claude-tabs"].firstMatch
        // (on the iPhone the bar says the page's name, which is Claude on Today)
        return menu.exists ? menu.label.contains(words == "Today" ? "Claude" : words) : buttons["claude-tab-\(id)"].firstMatch.isSelected
    }

    /// The one box: Find on the iPhone's Go tab (Dec 10 2026; before, a row on Subjects), the button over the iPad's sidebar.
    func openGoAnywhere() {
        if UIDevice.current.userInterfaceIdiom == .phone {
            let tab = tabBars.buttons["Go"].firstMatch
            // the second tap leaves a page that was open on the tab
            if tab.waitForExistence(timeout: 5) { tab.tap(); usleep(400_000); tab.tap() }
            let find = buttons["launch-search"].firstMatch
            XCTAssertTrue(find.waitForExistence(timeout: 8), "no Find on Go")
            find.tap()
        } else {
            let button = buttons["go-anywhere"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 8), "no Go anywhere button over the sidebar")
            button.tap()
        }
    }
}

/// iOS's one question at the start (may Nexus send notifications), which comes once per simulator. Tests waited 3 or 4 s for it at
/// each launch; now only until it was answered, or two launches went by without it. After that one that is up is still answered.
enum StartQuestion {
    static var launchesToWait = 2
}

extension XCUIElement {
    /// For SpringBoard's first alert, just after a launch.
    func answerIfAsked(timeout: TimeInterval = 4) {
        let asked = StartQuestion.launchesToWait > 0 ? waitForExistence(timeout: timeout) : exists
        StartQuestion.launchesToWait -= 1
        guard asked else { return }
        buttons.element(boundBy: 0).tap()
        StartQuestion.launchesToWait = 0
    }
}

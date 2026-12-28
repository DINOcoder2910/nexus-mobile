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
    /// ask "Open in Nexus?" first. False when `sign` isn't on screen within the time.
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

    /// the tab that is open, by its words on the menu or its light in the row
    func claudeTabIsOpen(_ id: String, _ words: String) -> Bool {
        let menu = buttons["claude-tabs"].firstMatch
        return menu.exists ? menu.label.contains(words) : buttons["claude-tab-\(id)"].firstMatch.isSelected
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

// covers: Sources/Screens/HomeSky.swift, Sources/Screens/WhatChanged.swift, Sources/Screens/HomeView.swift, NC/{HomeSky,WhatChanged}.swift
import XCTest

/// Home as a sky (Dec 22 2026) on the iPad: the morning, a day with nothing timed, the night in a light app and the whole in dark, a
/// card dragged onto the line, and What changed. `-NexusTestHomeDay` makes the day, `-NexusTestHomeNow` holds the sky's clock. The
/// screenshots are "home-sky-…". Skips itself on the iPhone.
final class HomeSkyTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func home(at time: String, _ more: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestHomeDay", "-NexusTestHomeNow", time, "-NexusTestNestedNotebooks"] + more
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 40), "the sidebar isn't up")
        let row = app.buttons["Home"].firstMatch.exists ? app.buttons["Home"].firstMatch : app.staticTexts["Home"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the sidebar has no Home")
        row.tap()
        XCTAssertTrue(el("home-sky").waitForExistence(timeout: 15), "Home has no sky")
        sleep(2)
    }

    func testMorning() {
        home(at: "10:15")
        XCTAssertEqual(el("home-greeting").label, "Good morning")
        XCTAssertTrue(el("home-sky-next").label.contains("Redox problem set 6"), "the line doesn't say what is next: \(el("home-sky-next").label)")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "home-sky-item").count, 3, "the day's three timed tasks stand on the line")
        XCTAssertTrue(el("home-any").exists, "Any time today has no cards")
        XCTAssertTrue(el("plan-with-claude").exists, "no Plan with Claude")
        shot("home-sky-morning")
        drag()
    }

    /// A card held and dragged onto the line stands there; its own menu gives a time too.
    func drag() {
        let items = app.descendants(matching: .any).matching(identifier: "home-sky-item")
        let line = el("home-sky-day"), card = el("home-any")
        let before = items.count
        guard card.isHittable else { XCTFail("the first card is off the screen"); return }
        let to = line.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.5))
        // moved as soon as the card lifts: held longer its menu opens, and the finger then picks from the menu
        for hold in [0.55, 0.7, 0.85, 0.55, 0.7] where items.count == before {
            card.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.4)).press(forDuration: hold, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 1)
            sleep(2)
            // the menu, and the hours beside it when the finger stopped on "Give it a time": a tap outside closes one of them
            let open = app.buttons["Give it a time"].firstMatch
            var taps = 0
            while open.exists && taps < 3 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.02)).tap()
                _ = open.waitForNonExistence(timeout: 4)
                taps += 1
            }
        }
        shot("home-sky-dropped")
        XCTAssertEqual(items.count, before + 1, "the card dropped on the line has no time")
    }

    func testNothingTimed() {
        home(at: "14:10", ["-NexusTestHomeOpen"])
        XCTAssertTrue(el("home-sky-none").waitForExistence(timeout: 5), "the ground doesn't say nothing has a time")
        XCTAssertTrue(el("home-sky-next").label.hasSuffix("is first on your list."), "the line isn't the first on the list")
        shot("home-sky-open")
    }

    /// Night in the light app: the moon, and the dark theme's colours on it
    func testNight() {
        home(at: "21:15", ["-NexusTestSchoolWeek"])
        XCTAssertEqual(el("home-greeting").label, "Good evening")
        shot("home-sky-night")
    }

    func testDark() {
        home(at: "10:15", ["-NexusTestDark", "-NexusTestSchoolWeek"])
        shot("home-sky-dark")
    }

    /// Upright: the figures and buttons go under the sentence
    func testUpright() {
        XCUIDevice.shared.orientation = .portrait
        home(at: "17:20", ["-NexusTestSchoolWeek"])
        shot("home-sky-upright")
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func testWhatChanged() {
        home(at: "10:15", ["-NexusTestAway"])
        let block = el("home-away")
        XCTAssertTrue(app.openNeed("changed", until: block), "Needs you has no What changed")
        let got = el("home-away-seen")
        for _ in 0..<6 where !got.isHittable { app.swipeUp(); sleep(1) }
        // its columns are a lazy grid, in half the page since Home was redrawn: the second row of them is in the tree once it is on the screen
        app.slide(to: el("home-away-building"))
        XCTAssertTrue(el("home-away-shipped").waitForExistence(timeout: 5), "no New in Nexus")
        XCTAssertTrue(el("home-away-building").waitForExistence(timeout: 5), "no Claude is building")
        shot("home-sky-changed")
        app.slide(to: got)
        got.tap()
        XCTAssertTrue(block.waitForNonExistence(timeout: 10), "What changed stays after Got it")
        XCTAssertFalse(app.buttons["needs-you-changed"].exists, "its row stays after Got it")
    }
}

/// The same on the iPhone: the figures in a row, the names only where they fit, Any time today as rows. Skips itself on the iPad.
final class HomeSkyPhoneTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = true
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func home(at time: String, _ more: [String] = [], school: Bool = true) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestHomeDay", "-NexusTestHomeNow", time] + (school ? ["-NexusTestSchoolWeek"] : []) + more
        app.launch()
        let go = app.tabBars.buttons["Go"]
        XCTAssertTrue(go.waitForExistence(timeout: 40), "no Go tab")
        go.tap()
        // Go's grid makes its tiles as they scroll near (Home is in its last group): drag up until it is there
        let tile = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "sidebar-Home", "Home")).firstMatch
        _ = app.buttons["launch-search"].waitForExistence(timeout: 10)
        var swipes = 0
        while !(tile.exists && tile.isHittable) && swipes < 8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            swipes += 1
        }
        XCTAssertTrue(tile.waitForExistence(timeout: 5), "Go has no Home tile")
        tile.tap()
        XCTAssertTrue(el("home-sky").waitForExistence(timeout: 15), "Home has no sky")
        sleep(2)
    }

    func testMorning() {
        home(at: "10:15")
        XCTAssertEqual(el("home-greeting").label, "Good morning")
        // and the day's lessons on a school day
        XCTAssertGreaterThanOrEqual(app.descendants(matching: .any).matching(identifier: "home-sky-item").count, 3, "the day's three timed tasks don't stand on the line")
        XCTAssertTrue(el("home-open-today").exists, "no Open Today")
        shot("phone-home-sky-morning")
        app.swipeUp()
        sleep(1)
        shot("phone-home-sky-lower")
    }

    func testNight() {
        home(at: "21:15")
        shot("phone-home-sky-night")
    }

    func testNothingTimedDark() {
        // without the lessons, which stand on the line on a school day (Dec 24 2026 was one)
        home(at: "14:10", ["-NexusTestHomeOpen", "-NexusTestDark"], school: false)
        XCTAssertTrue(el("home-sky-none").waitForExistence(timeout: 5), "the ground doesn't say nothing has a time")
        shot("phone-home-sky-open-dark")
    }

    func testWhatChanged() {
        home(at: "10:15", ["-NexusTestAway"])
        let got = el("home-away-seen")
        XCTAssertTrue(app.openNeed("changed", until: got), "Needs you has no What changed")
        for _ in 0..<8 where !got.isHittable { app.swipeUp(); sleep(1) }
        shot("phone-home-sky-changed")
        got.tap()
        XCTAssertTrue(got.waitForNonExistence(timeout: 10), "What changed stays after Got it")
    }
}

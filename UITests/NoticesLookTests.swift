// covers: Sources/Notices/*.swift, NC/NoticeGroups.swift
import XCTest

/// Notifications as the laptop's catch-up of Dec 23 2026: what needs him with its buttons, today on one line, the groups, Clear with
/// Undo, a day with nothing and iOS's refusal, on a made list read at ten to six (`-NexusTestNotices`, Sources/Notices/NoticeSeed.swift).
/// Screenshots are "notices-look-…" (iPad) and "phone-notices-look-…" (iPhone).
class NoticesLookTests: XCTestCase {
    var app = XCUIApplication()
    class var forPhone: Bool { false }
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    override func tearDownWithError() throws { XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = (phone ? "phone-notices-look-" : "notices-look-") + name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(a.name ?? name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func open(_ which: String, dark: Bool = false) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestNotices", which] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 40), "Today isn't up")
        if phone {
            XCTAssertTrue(app.goStraight(to: "nexus://notices", until: app.navigationBars["Notifications"]), "Notifications didn't open")
        } else {
            let row = app.buttons["sidebar-notices"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), "no Notifications in the sidebar")
            row.tap()
            XCTAssertTrue(app.navigationBars["Notifications"].waitForExistence(timeout: 15), "Notifications didn't open")
        }
    }

    /// Swipes the page until `e` can be tapped.
    func reach(_ e: XCUIElement, _ why: String) {
        var swipes = 0
        while !(e.waitForExistence(timeout: 1) && e.isHittable) && swipes < 10 {
            app.swipeUp(velocity: .slow)
            swipes += 1
        }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }

    /// The page in light and dark, its top and its foot.
    func testTheCatchUp() {
        open("many")
        XCTAssertTrue(el("notices-needs").waitForExistence(timeout: 20), "no Needs you")
        XCTAssertTrue(el("notices-needs").label.contains("3"), "three need him: \(el("notices-needs").label)")
        XCTAssertTrue(app.buttons["notice-open-event"].exists && app.buttons["notice-snooze-event"].exists, "an event has Open and Snooze")
        XCTAssertTrue(app.buttons["notice-done-remind"].exists, "a reminder has Done")
        shot("many")
        reach(el("notices-day"), "no day line")
        XCTAssertTrue(el("notices-day").label.contains("11 came in"), "today's count: \(el("notices-day").label)")
        shot("day")
        reach(el("notices-held"), "what Study held isn't one group")
        XCTAssertTrue(el("notices-held").label.contains("While Study was on"), el("notices-held").label)
        app.swipeUp(velocity: .slow)
        shot("groups")
        reach(app.buttons["notices-claude"].firstMatch, "the row to Claude is at the foot")
        shot("foot")
    }

    /// The same in dark, upright on the iPad (its narrower page), with a mode on.
    func testDarkAndUpright() {
        XCUIDevice.shared.orientation = .portrait
        open("many", dark: true)
        XCTAssertTrue(el("notices-needs").waitForExistence(timeout: 20), "no Needs you")
        shot("many-dark")
        app.swipeUp(velocity: .slow)
        sleep(1)
        shot("groups-dark")
        for _ in 0..<4 { app.swipeDown() }
        let dnd = app.buttons["notices-dnd"].firstMatch
        if dnd.exists { dnd.tap() }
        XCTAssertTrue(el("notices-focus-on").waitForExistence(timeout: 10), "the mode on isn't said")
        shot("mode-on-dark")
        app.buttons["notices-focus-off"].firstMatch.tap()
        XCTAssertTrue(dnd.waitForExistence(timeout: 10), "Turn off didn't")
    }

    /// Dismiss, Snooze and Done each take one off the top; what is over opens from its fold.
    func testTheButtons() {
        open("many")
        let needs = el("notices-needs")
        XCTAssertTrue(needs.waitForExistence(timeout: 20), "no Needs you")
        app.buttons["notice-snooze-event"].firstMatch.tap()
        XCTAssertTrue(app.buttons["notice-snooze-event"].firstMatch.waitForNonExistence(timeout: 8), "a snoozed event still asks")
        app.buttons["notice-done-remind"].firstMatch.tap()
        XCTAssertTrue(app.buttons["notice-done-remind"].firstMatch.waitForNonExistence(timeout: 8), "a done reminder still asks")
        app.buttons["notice-dismiss-deadline"].firstMatch.tap()
        XCTAssertTrue(needs.waitForNonExistence(timeout: 8), "Needs you is still there with nothing in it")
        shot("all-answered")
        let over = app.buttons["notices-over"].firstMatch
        reach(over, "what is over has no line")
        over.tap()
        shot("over-open")
    }

    /// Clear empties the page and Undo brings it back.
    func testClearAndUndo() {
        open("many")
        let clear = app.buttons["notices-clear"].firstMatch
        XCTAssertTrue(clear.waitForExistence(timeout: 20), "no Clear")
        clear.tap()
        XCTAssertTrue(el("notices-none").waitForExistence(timeout: 8), "it isn't empty after Clear")
        let undo = app.buttons["toast-undo-action"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo after Clear")
        undo.tap()
        XCTAssertTrue(el("notices-needs").waitForExistence(timeout: 8), "Undo didn't bring them back")
    }

    /// Do not disturb from the top, said there and off again.
    func testTheModeOnNow() {
        open("many")
        // Sleep is on by its own times at night, and then the top has Turn off
        let off = app.buttons["notices-focus-off"].firstMatch
        let dnd = app.buttons["notices-dnd"].firstMatch
        XCTAssertTrue(app.buttons["notices-focus"].firstMatch.waitForExistence(timeout: 20), "no Focus modes at the top")
        if off.exists { off.tap() }
        XCTAssertTrue(dnd.waitForExistence(timeout: 10), "no Do not disturb")
        dnd.tap()
        XCTAssertTrue(el("notices-focus-on").waitForExistence(timeout: 10), "the mode on isn't said")
        XCTAssertTrue(el("notices-focus-on").label.contains("Do not disturb is on"), el("notices-focus-on").label)
        shot("mode-on")
        off.tap()
        // (at night Sleep is on by its own times again, and says so in its place)
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in dnd.exists || !self.el("notices-focus-on").label.contains("Do not disturb") }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 10), .completed, "Turn off didn't")
    }

    func testNothingCame() {
        open("empty")
        XCTAssertTrue(el("notices-none").waitForExistence(timeout: 20), "an empty day says nothing")
        XCTAssertFalse(app.buttons["notices-clear"].exists, "Clear with nothing to clear")
        shot("empty")
    }

    func testNothingCameDark() {
        open("empty", dark: true)
        XCTAssertTrue(el("notices-none").waitForExistence(timeout: 20), "an empty day says nothing")
        shot("empty-dark")
    }

    func testRefusedInSettings() {
        open("refused")
        XCTAssertTrue(el("notices-refused").waitForExistence(timeout: 20), "iOS's refusal isn't said")
        XCTAssertTrue(app.buttons["Open Settings"].exists, "no way to iOS Settings")
        XCTAssertFalse(el("notices-state").exists, "it says that things come through")
        shot("refused")
    }
}

final class NoticesLookPhoneTests: NoticesLookTests {
    override class var forPhone: Bool { true }
}

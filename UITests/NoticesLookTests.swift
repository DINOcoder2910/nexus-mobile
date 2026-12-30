// covers: Sources/Notices/*.swift, NC/NoticeGroups.swift
import XCTest

/// Notifications in the laptop's layout of Dec 28 2026: the day as a band, what needs him (the first with its buttons, the others once
/// picked), what came in by group, the three tabs, Clear with Undo, a day with nothing and iOS's refusal, on a made list read at ten to six (`-NexusTestNotices`, Sources/Notices/NoticeSeed.swift).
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

    func open(_ which: String, dark: Bool = false, more: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestNotices", which] + (dark ? ["-NexusTestDark"] : []) + more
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

    /// Swipes the page until `e` can be tapped; where there are two columns, the right one (`left`: the left one).
    func reach(_ e: XCUIElement, _ why: String, left: Bool = false) {
        let own = app.scrollViews["notices-left"].firstMatch
        let page = left && own.exists ? own : app.scrollViews["notices-list"].firstMatch
        var swipes = 0
        while !(e.waitForExistence(timeout: 1) && e.isHittable) && swipes < 10 {
            page.swipeUp(velocity: .slow)
            swipes += 1
        }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }

    /// (on the iPhone the brief is one line but in the morning, until it is read)
    func unfoldBrief() {
        guard phone else { return }
        let line = app.buttons["fold-brief"].firstMatch
        reach(line, "no line for Claude's brief")
        if line.value as? String == "Closed" { line.tap() }
    }

    /// Something the bar has on the iPad and the iPhone keeps in its ⋯ (Focus modes, Clear).
    func inBar(_ id: String) -> XCUIElement {
        if phone {
            let more = app.buttons["notices-more-menu"].firstMatch
            XCTAssertTrue(more.waitForExistence(timeout: 20), "no ⋯ in the bar")
            more.tap()
        }
        return app.buttons[id].firstMatch
    }

    /// Yesterday or Earlier: a segment where the tabs stand, else a line in their menu.
    func tab(_ name: String) {
        let across = app.segmentedControls["notices-tabs"]
        if across.waitForExistence(timeout: 2) {
            across.buttons[name].tap()
        } else {
            app.buttons["notices-tabs"].firstMatch.tap()
            let b = app.buttons[name].firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: 5), "no \(name) in the tabs' menu")
            b.tap()
        }
    }

    func theCatchUp(dark: Bool) {
        let end = dark ? "-dark" : ""
        open("many", dark: dark)
        let needs = el("notices-needs")
        XCTAssertTrue(needs.waitForExistence(timeout: 20), "no Needs you")
        XCTAssertTrue(needs.label.contains("3"), "three need him: \(needs.label)")
        XCTAssertTrue(app.buttons["notice-open-event"].exists && app.buttons["notice-snooze-event"].exists, "the first, an event, has Open and Snooze")
        XCTAssertFalse(app.buttons["notice-done-remind"].exists, "the second shows its buttons before it is picked")
        XCTAssertTrue(el("notices-day").label.contains("11 came in since 8:05am"), "the band's count: \(el("notices-day").label)")
        XCTAssertTrue(el("notices-day").label.contains("3 need you"), el("notices-day").label)
        shot("many" + end)
        app.buttons["notice-pick-remind"].firstMatch.tap()
        XCTAssertTrue(app.buttons["notice-done-remind"].firstMatch.waitForExistence(timeout: 5), "a picked reminder has no Done")
        XCTAssertTrue(app.buttons["notice-open-event"].firstMatch.waitForNonExistence(timeout: 5), "two have their buttons out")
        shot("picked" + end)
        unfoldBrief()
        reach(app.buttons["notices-claude"].firstMatch, "no Claude's brief under Needs you", left: true)
        reach(el("notices-held"), "what Study held isn't one group")
        XCTAssertTrue(el("notices-held").label.contains("While Study was on"), el("notices-held").label)
        shot("groups" + end)
    }

    func testTheCatchUp() { theCatchUp(dark: false) }
    func testTheCatchUpDark() { theCatchUp(dark: true) }

    /// A press on the band goes to its row: one that is over comes out of its fold.
    func testTheBand() {
        open("many", dark: true)
        let mark = app.buttons.matching(NSPredicate(format: "identifier == 'notice-mark' AND label CONTAINS 'Biology reading'")).firstMatch
        XCTAssertTrue(mark.waitForExistence(timeout: 20), "Biology reading isn't on the band")
        mark.tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier == 'notice-row-plan' AND label CONTAINS 'Biology reading'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "its row stayed in the fold")
        for _ in 0..<5 where !row.isHittable { sleep(1) }
        XCTAssertTrue(row.isHittable, "the page didn't go to its row")
        shot("band-pressed-dark")
    }

    /// Yesterday has its own band and parts, Earlier has days and no band.
    func testYesterdayAndEarlier() {
        open("many", dark: true)
        XCTAssertTrue(el("notices-needs").waitForExistence(timeout: 20), "no Needs you")
        tab("Yesterday")
        XCTAssertTrue(el("notices-group-part:yesterday:morning").waitForExistence(timeout: 8), "yesterday's morning isn't a group")
        XCTAssertTrue(el("notices-day").label.contains("2 came in"), "yesterday's band: \(el("notices-day").label)")
        XCTAssertTrue(el("notices-needs").exists, "what needs him went with the tab")
        shot("yesterday-dark")
        tab("Earlier")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'notices-group-day:'")).firstMatch.waitForExistence(timeout: 8), "no older day")
        XCTAssertFalse(el("notices-day").exists, "a band for several days")
        shot("earlier-dark")
    }

    /// The same in dark, upright on the iPad (its narrower page), with a mode on.
    func testDarkAndUpright() {
        XCUIDevice.shared.orientation = .portrait
        open("many", dark: true)
        XCTAssertTrue(el("notices-needs").waitForExistence(timeout: 20), "no Needs you")
        shot("upright-dark")
        turnOnDnd()
        shot("mode-on-dark")
        app.buttons["notices-focus-off"].firstMatch.tap()
        XCTAssertTrue(says("Do not disturb is on").waitForNonExistence(timeout: 10), "Turn off didn't")
        app.swipeUp(velocity: .slow)
        sleep(1)
        shot("groups-upright-dark")
    }

    /// Compact, the tighter spacing.
    func testCompactDark() {
        open("many", dark: true, more: ["-NexusTestLayoutCompact"])
        XCTAssertTrue(el("notices-needs").waitForExistence(timeout: 20), "no Needs you")
        shot("compact-dark")
    }

    /// Dismiss, Snooze and Done each take one off the list; what is over opens from its fold.
    func testTheButtons() {
        open("many", dark: true)
        XCTAssertTrue(el("notices-needs").waitForExistence(timeout: 20), "no Needs you")
        app.buttons["notice-snooze-event"].firstMatch.tap()
        XCTAssertTrue(app.buttons["notice-snooze-event"].firstMatch.waitForNonExistence(timeout: 8), "a snoozed event still asks")
        // the next one is the first now, so its buttons are out by themselves
        let done = app.buttons["notice-done-remind"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5), "the new first has no buttons")
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 8), "a done reminder still asks")
        let dismiss = app.buttons["notice-dismiss-deadline"].firstMatch
        XCTAssertTrue(dismiss.waitForExistence(timeout: 5), "the last one has no Dismiss")
        dismiss.tap()
        XCTAssertTrue(el("notices-needs-none").waitForExistence(timeout: 8), "it doesn't say that nothing is waiting")
        shot("all-answered-dark")
        let over = app.buttons["notices-over"].firstMatch
        reach(over, "what is over has no line")
        over.tap()
        shot("over-open-dark")
    }

    /// Clear empties the page and Undo brings it back.
    func testClearAndUndo() {
        open("many", more: ["-NexusTestSlowToast"])
        XCTAssertTrue(el("notices-needs").waitForExistence(timeout: 20), "no Needs you")
        let clear = inBar("notices-clear")
        XCTAssertTrue(clear.waitForExistence(timeout: 20), "no Clear")
        clear.tap()
        XCTAssertTrue(el("notices-none").waitForExistence(timeout: 8), "it isn't empty after Clear")
        let undo = app.buttons["toast-undo-action"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo after Clear")
        undo.tap()
        XCTAssertTrue(el("notices-needs").waitForExistence(timeout: 8), "Undo didn't bring them back")
    }

    func says(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'notices-focus-on' AND label CONTAINS %@", words)).firstMatch
    }

    /// The bar's moon. (Sleep is on by its own times at night: Do not disturb takes its place.)
    func turnOnDnd() {
        let dnd = app.buttons["notices-dnd"].firstMatch
        XCTAssertTrue(dnd.waitForExistence(timeout: 20), "no Do not disturb")
        dnd.tap()
        XCTAssertTrue(says("Do not disturb is on").waitForExistence(timeout: 10), "the mode on isn't said")
    }

    /// Do not disturb from the bar, said over the band, and off again from there and from the bar.
    func testTheModeOnNow() {
        open("many")
        turnOnDnd()
        shot("mode-on")
        app.buttons["notices-focus-off"].firstMatch.tap()
        XCTAssertTrue(says("Do not disturb is on").waitForNonExistence(timeout: 10), "Turn off didn't")
        turnOnDnd()
        app.buttons["notices-dnd"].firstMatch.tap()
        XCTAssertTrue(says("Do not disturb is on").waitForNonExistence(timeout: 10), "the moon didn't turn it off")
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
        open("refused", dark: true)
        XCTAssertTrue(el("notices-refused").waitForExistence(timeout: 20), "iOS's refusal isn't said")
        XCTAssertTrue(app.buttons["Open Settings"].exists, "no way to iOS Settings")
        shot("refused-dark")
    }
}

final class NoticesLookPhoneTests: NoticesLookTests {
    override class var forPhone: Bool { true }
}

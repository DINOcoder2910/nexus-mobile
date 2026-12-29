// covers: Sources/Habits/{HabitsView,HabitForm,HabitsStage,HabitsHistory,HabitsClock,HabitsModel}.swift, Sources/Kit/Panes.swift, NC/{HabitBoard,HabitDraft,HabitPicture,PanesPlan}.swift
import XCTest

/// Habits in its layout of Dec 28 2026: a habit opened from its name (at the side, or the iPhone's page), changed and saved, a rest day,
/// put away with Undo and from ⋯, and a new one. On made habits (-NexusTestHabits), a fresh folder each time. HabitsLayoutPhoneTests is
/// the iPhone twin. Screenshots "habits-pad-…" and "habits-phone-…".
class HabitsLayoutTests: XCTestCase {
    let app = XCUIApplication()
    class var forPhone: Bool { false }
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestHabits"] + more)
        app.openPlace("habits", "go-p-habits")
        XCTAssertTrue(app.buttons["habit-press-water"].firstMatch.waitForExistence(timeout: 20), "Habits has no Drink water ring")
        sleep(1)
    }
    private func shot(_ name: String) { tableShot((phone ? "habits-phone-" : "habits-pad-") + name) }

    private func pick(_ id: String) {
        reach(app.buttons["habit-name-\(id)"].firstMatch, "no name under the ring of \(id)")
        app.buttons["habit-name-\(id)"].firstMatch.tap()
        XCTAssertTrue(app.el("habit-form-name").waitForExistence(timeout: 8), "a tap on its name didn't open \(id)")
        sleep(1)
    }
    private func close() {
        if phone { app.navigationBars.buttons.element(boundBy: 0).tap() } else { app.buttons["detail-close"].firstMatch.tap() }
        XCTAssertTrue(app.el("habit-form-name").waitForNonExistence(timeout: 8), "it stayed open")
    }

    /// Swipes the page (or what is open, `inside`) up until `e` can be tapped.
    private func reach(_ e: XCUIElement, inside: String? = nil, _ why: String) {
        var swipes = 0
        while !(e.waitForExistence(timeout: 2) && e.isHittable) && swipes < 8 {
            if let inside { app.el(inside).swipeUp(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
            swipes += 1
        }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }
    private func says(_ id: String, _ words: String, _ why: String) {
        let e = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", id, words)).firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: 10), why)
    }
    private func undo(_ why: String) {
        let b = app.buttons["toast-undo-action"].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), why)
        b.tap()
    }

    func testOpenChangeAndSave() {
        open(["-NexusTestDark"])
        says("habits-lede", "of 6 done today", "the bar doesn't say where the habits stand")
        if !phone { says("habits-lede", "this week", "the bar leaves out the week") }
        shot("normal-dark")
        pick("water")
        XCTAssertTrue(app.el("habit-strength").label.hasSuffix("%"), "its strength isn't there")
        let save = app.buttons["habit-form-save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled, "Save is lit with nothing changed")
        if !phone { XCTAssertTrue(app.buttons["habit-name-water"].firstMatch.isSelected, "the open habit isn't marked") }
        shot("normal-dark-picked")
        let evening = app.segmentedControls["habit-form-when"].firstMatch.buttons["Evening"]
        reach(evening, inside: "detail", "no When")
        evening.tap()
        XCTAssertTrue(save.isEnabled, "Save stayed off after a change")
        let goal = app.textFields["habit-form-goal"].firstMatch
        XCTAssertTrue(goal.waitForExistence(timeout: 5), "a number has no goal")
        goal.tap()
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 10)
        goal.typeText(XCUIKeyboardKey.delete.rawValue + "6")
        XCTAssertEqual(goal.value as? String, "6")
        XCTAssertTrue(save.isHittable, "the keyboard covers Save")
        save.tap()
        XCTAssertTrue(app.el("habit-form-name").waitForNonExistence(timeout: 10), "Save didn't close it")
        says("habit-sub-water", "5 of 6 glasses", "the new goal isn't under its ring")
        // closing without Save leaves what was changed
        pick("water")
        let morning = app.segmentedControls["habit-form-when"].firstMatch.buttons["Morning"]
        reach(morning, inside: "detail", "no When the second time")
        XCTAssertTrue(app.segmentedControls["habit-form-when"].firstMatch.buttons["Evening"].isSelected, "Evening wasn't saved")
        morning.tap()
        close()
        pick("water")
        XCTAssertFalse(app.buttons["habit-form-save"].firstMatch.isEnabled, "a change not saved came back")
        close()
    }

    func testRestDayAndPutAway() {
        open()
        shot("normal-light")
        pick("water")
        let rest = app.buttons["habit-side-skip"].firstMatch
        XCTAssertEqual(rest.label, "Rest day today")
        rest.tap()
        says("habit-side-skip", "Not a rest day", "the button doesn't offer the way back")
        says("habit-side-now", "rest day", "it doesn't say it rests")
        shot("normal-light-picked")
        undo("no Undo after a rest day")
        says("habit-side-skip", "Rest day today", "Undo left the rest day")
        app.buttons["habit-side-away"].firstMatch.tap()
        XCTAssertTrue(app.el("habit-form-name").waitForNonExistence(timeout: 8), "put away, it is still open")
        XCTAssertTrue(app.buttons["habit-press-water"].firstMatch.waitForNonExistence(timeout: 8), "put away, its ring is still there")
        undo("no Undo after Put away")
        XCTAssertTrue(app.buttons["habit-press-water"].firstMatch.waitForExistence(timeout: 10), "Undo didn't bring it back")
        // put away for good, it waits in ⋯
        pick("water")
        app.buttons["habit-side-away"].firstMatch.tap()
        XCTAssertTrue(app.buttons["habit-press-water"].firstMatch.waitForNonExistence(timeout: 8))
        app.buttons["habits-more"].firstMatch.tap()
        let back = app.buttons["habit-back-water"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "⋯ doesn't list the habit put away")
        XCTAssertTrue(app.buttons["habits-checkin"].firstMatch.exists && app.buttons["habits-report"].firstMatch.exists, "⋯ has no check-in or report card")
        shot("more")
        back.tap()
        XCTAssertTrue(app.buttons["habit-press-water"].firstMatch.waitForExistence(timeout: 10), "⋯ didn't bring it back")
    }

    func testNewHabit() {
        open(["-NexusTestDark"])
        app.buttons["habit-new"].firstMatch.tap()
        let name = app.textFields["habit-form-name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 8), "New habit didn't open")
        XCTAssertFalse(app.buttons["habit-form-save"].firstMatch.isEnabled, "a habit with no name can be added")
        XCTAssertTrue(app.buttons["habit-starter"].firstMatch.exists, "no starters to pick from")
        sleep(1)
        shot("new-dark")
        name.tap()
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 10)
        name.typeText("Read")
        app.buttons["habit-form-save"].firstMatch.tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 10), "Add it didn't close the form")
        let ring = app.buttons["habit-press-read"].firstMatch
        reach(ring, "the new habit has no ring")
    }

    func testFromTwelveWeeks() {
        open(["-NexusTestDark"])
        let name = app.buttons["habit-weeks-name-water"].firstMatch
        reach(name, "Twelve weeks has no Drink water")
        shot("weeks-dark")
        name.tap()
        XCTAssertTrue(app.el("habit-form-name").waitForExistence(timeout: 8), "its name in Twelve weeks didn't open it")
        sleep(1)
        shot("weeks-dark-picked")
        close()
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        shot("compact-dark")
        pick("water")
        shot("compact-dark-picked")
    }

    /// The iPad upright: one under the other, and what he opened comes over the page and stays through the turn.
    func testNarrow() throws {
        try XCTSkipIf(phone, "the iPad's")
        open(["-NexusTestDark"])
        pick("water")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssertTrue(app.el("habit-form-name").waitForExistence(timeout: 8), "turning the iPad closed it")
        shot("portrait-dark-picked")
        close()
        sleep(1)
        shot("portrait-dark")
    }
}

final class HabitsLayoutPhoneTests: HabitsLayoutTests {
    override class var forPhone: Bool { true }
}

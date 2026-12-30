// covers: @today, Sources/Screens/{TodayView,TodayParts,TodayAlso,TodayDay,DayArc,NowBandView}.swift, NC/{NowBand,TodayAlso}.swift, Sources/Common/{TaskRow,UndoBar}.swift, Sources/Calendar/CalendarStore.swift
import XCTest
import UIKit

/// Today as the laptop has it (Dec 28 2026), on sample data: the key dates in the bar, the band for now and next, the list, Slipped,
/// Also today and Tomorrow, and the day's hours at the side or behind The day; Today on Slipped plans a slipped task today again, and Accept gives a suggested time. The screenshots
/// ("look-today-…", "phone-look-today-…") are printed in the UI check log; `TodayLookPhoneTests` runs it on the iPhone.
class TodayLookTests: XCTestCase {
    var app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func launch(dark: Bool, args: [String] = ["-NexusTestSchoolWeek"], extra: [String] = [], folded: Bool = false) {
        app = XCUIApplication()
        app.launchArguments = (dark ? ["-NexusTestDark"] : []) + args + extra
        if phone && !folded { app.launchArguments += PhoneFolds.open }
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 8) { sample.tap() }
        if phone {
            let tab = app.tabBars.buttons["Today"].firstMatch
            if tab.waitForExistence(timeout: 5) { tab.tap() }
        }
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "Today isn't up")
        // the system's notifications question (the reminders ask on a first launch) would cover the screenshots
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
        sleep(2)
    }

    /// Swipes Today up until `e` is on screen.
    func reach(_ e: XCUIElement, _ what: String) {
        var tries = 0
        while !(e.exists && e.isHittable) && tries < 8 { app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch.swipeUp(velocity: .slow); tries += 1 }
        XCTAssertTrue(e.exists, "can't reach " + what)
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        // (a folder of its own on the iPhone, where Slipped is gone once another test has moved the sample's one task)
        launch(dark: dark, extra: phone ? ["-NexusTestFresh", UUID().uuidString] : [])
        XCTAssertTrue(el(phone ? "fold-todo" : "today-sum").exists, "no summary line")
        XCTAssertTrue(el("key-date").exists, "no key date on the line (the sample has a starred deadline)")
        shot("look-today-\(mode)")
        let side = openTheDay(in: app)
        XCTAssertTrue(el("day-card").exists, "no hours in the day")
        shot("look-today-day-\(mode)")
        // the day's hours run to the end of the app's day (4 am), even with nothing planned that late (Nov 22)
        let end = side.staticTexts.matching(NSPredicate(format: "label == %@", "4am")).firstMatch
        for _ in 0..<6 where !(end.exists && end.isHittable) { side.swipeUp(velocity: .slow) }
        XCTAssertTrue(end.exists, "no 4am at the foot of the day's hours")
        closeTheDay(in: app)
        let slipped = el("slipped")
        reach(slipped, "Slipped")
        reach(el("tomorrow"), "Tomorrow")
        shot("look-today-bottom-\(mode)")
    }

    /// Just after a class (the backend's clock at 10:20): the class and the next task are one band, side by side where the page has 560
    /// points for them (NowBandView) and one under the other on the iPhone and on an iPad whose day stands at the side, the key dates one line above it, and the list starts high on the page.
    /// A folder of its own: another test's morning plan (`-NexusTestYourDay`) stands over the band and pushes the list down.
    func band(dark: Bool) {
        if phone { return card(dark: dark) }
        launch(dark: dark, args: ["-NexusTestFresh", UUID().uuidString, "-NexusTestSchoolDay", "-NexusTestClassEnded"])
        let lesson = el("class-card-ended"), next = el("next-up"), list = el("today-list"), keys = el("today-keys")
        XCTAssertTrue(lesson.waitForExistence(timeout: 20), "no Just ended in the band at 10:20")
        XCTAssertTrue(next.exists, "no next task in the band")
        XCTAssertTrue(el("now-band").exists, "the two aren't one band")
        XCTAssertTrue(el("next-start").exists, "no Start")
        let room = !phone && el("now-band").frame.width >= 560
        if !room {
            XCTAssertLessThanOrEqual(lesson.frame.maxY, next.frame.minY + 8, "what is now isn't over what is next")
        } else {
            XCTAssertLessThanOrEqual(lesson.frame.maxX, next.frame.minX + 1, "the class isn't left of the next task")
            // by their first words: the two halves' own frames count their room differently
            let over = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Just ended'")).firstMatch
            let after = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Next up'")).firstMatch
            XCTAssertEqual(over.frame.minY, after.frame.minY, accuracy: 2, "the halves don't start level")
        }
        XCTAssertLessThan(keys.frame.height, 60, "the key dates are more than one line")
        XCTAssertLessThan(keys.frame.maxY, el("now-band").frame.minY, "the key dates aren't above the band")
        print("UISTEP today-list-top \(list.frame.minY) of \(app.frame.height)")
        // the class's added tasks are a line each, and an earlier class's tests can have added some
        let added = el("class-card-homework")
        let more: CGFloat = added.exists ? max(0, added.frame.height - 30) : 0
        XCTAssertLessThan(list.frame.minY, (phone ? 700 : room ? 520 : 560) + more, "the list starts low on the page")
        XCTAssertGreaterThan(el("slipped").frame.minY, list.frame.minY, "Slipped stands above the list")
        shot("today-band-\(dark ? "dark" : "light")")
        if !dark {
            slideToday(to: el("tomorrow"), in: app)
            shot("today-under-the-list")
        }
    }

    /// The iPhone: the class alone on its card, the task that is next first in To do with Start, the key dates one line above.
    func card(dark: Bool) {
        launch(dark: dark, args: ["-NexusTestFresh", UUID().uuidString, "-NexusTestSchoolDay", "-NexusTestClassEnded"], folded: true)
        let lesson = el("class-card-ended"), list = el("today-list"), keys = el("line-keys")
        XCTAssertTrue(lesson.waitForExistence(timeout: 20), "no card for the class that just ended")
        XCTAssertFalse(el("next-up").exists, "a second card for the next task")
        XCTAssertTrue(el("next-start").exists, "no Start on the row that is next")
        XCTAssertLessThan(el("class-card-name").frame.height, 40, "the class's name is on two lines")
        XCTAssertLessThan(keys.frame.height, 60, "the key dates are more than one line")
        XCTAssertLessThanOrEqual(keys.frame.maxY, lesson.frame.minY + 1, "the key dates aren't above the card")
        XCTAssertLessThanOrEqual(lesson.frame.maxY, list.frame.minY + 1, "the card isn't over the list")
        shot("today-band-\(dark ? "dark" : "light")")
    }

    func testBandLight() { band(dark: false) }
    func testBandDark() { band(dark: true) }

    func testTodayLight() { run(dark: false) }
    func testTodayDark() { run(dark: true) }

    /// Slipped's Today puts the sample's slipped task ("Read 4.2 on waves", planned two days ago) back on today's list.
    func testSlippedBackToToday() throws {
        launch(dark: false)
        let slipped = el("slipped")
        // (the iPhone has no Slipped when nothing did)
        if phone && !slipped.waitForExistence(timeout: 8) { throw XCTSkip("Slipped is empty here: an earlier test already moved the sample's slipped task") }
        reach(slipped, "Slipped")
        let today = slipped.buttons["to-today"].firstMatch
        // another test on this simulator (they share the sample folder) can already have planned it again
        if !today.waitForExistence(timeout: 5) && slipped.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Nothing slipped")).firstMatch.exists {
            shot("look-today-slipped-none")
            throw XCTSkip("Slipped is empty here: an earlier test already moved the sample's slipped task")
        }
        XCTAssertTrue(today.exists, "no Today button on Slipped")
        let before = app.otherElements["today-list"].firstMatch.descendants(matching: .staticText).count
        today.tap()
        sleep(2)
        let after = app.otherElements["today-list"].firstMatch.descendants(matching: .staticText).count
        XCTAssertGreaterThan(after, before, "the slipped task didn't join today's list")
        shot("look-today-slipped-moved")
    }

    /// A promise due today that someone else owes him (`-NexusTestDueFromOthers`: Ms K owes the essay outline) stays theirs: one
    /// quiet button in Also today with its list, not a row of his own (round 6, the laptop's TodayAlso.tsx).
    func testDueFromOthers() {
        launch(dark: false, extra: ["-NexusTestDueFromOthers"])
        openAlso("others", in: app)
        // (by the open list's own id: the list's inner one, today-due-others, is lost under it)
        let it = el("also-open").descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Ms K: Send the essay outline")).firstMatch
        reach(it, "Due from others")
        XCTAssertTrue(it.exists, "the promise isn't on the Due from others line")
        // a row of his own would say the bare title (the line says "Ms K: …")
        let texts = el("today-list").descendants(matching: .staticText)
        let mine = texts.matching(NSPredicate(format: "label == %@", "Send the essay outline")).count
        XCTAssertEqual(mine, 0, "the promise shows as a row of his own")
        shot("look-today-due-from-others")
    }
}

final class TodayLookPhoneTests: TodayLookTests {
    /// The iPhone's other Today (`todayArc`, off until he picks it): the day as an arc, then what's next and the list. Shown beside
    /// today's page for him to choose; screenshots "phone-today-arc-…".
    func testArcToday() {
        for dark in [false, true] {
            launch(dark: dark, extra: ["-todayArc", "<true/>"])
            XCTAssertTrue(el("day-arc").waitForExistence(timeout: 8), "no arc over the list")
            sleep(1)
            shot("today-arc-\(dark ? "dark" : "light")")
            reach(el("key-date"), "the key dates under the list")
            shot("today-arc-lower-\(dark ? "dark" : "light")")
        }
    }

    override class var forPhone: Bool { true }
}

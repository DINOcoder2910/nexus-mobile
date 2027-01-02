// covers: Sources/Shell/{PersonDates,PersonOverview}.swift, Sources/Calendar/{CalendarStore,EventSheets,EventMenu}.swift, NC/PeopleDates.swift
import XCTest

/// A person's yearly dates, dark, on the sample person Ms Lee (`-NexusTestPerson`): a birthday added on her page stands among the
/// facts and in the Dates list, the fact opens the Calendar on its day, where the all-day row opens her page again, and it is changed
/// and removed, with Undo. Screenshots are "dates-…" (iPad) and "phone-dates-…" (iPhone, PersonDatesPhoneTests).
class PersonDatesPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestPerson", "-NexusTestDark", "-NexusTestSlowToast"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 30), "Today isn't up")
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-dates-" : "dates-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    func row(_ id: String, _ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", id, words)).firstMatch
    }

    func press(_ e: XCUIElement, _ what: String) {
        XCTAssertTrue(e.waitForExistence(timeout: 12), "no \(what)")
        for _ in 0..<10 where !e.isHittable { usleep(300_000) }
        e.tap()
    }

    /// drags the page until the element is well inside the screen
    func reveal(_ e: XCUIElement, _ what: String) {
        for _ in 0..<16 {
            if e.exists && e.isHittable && e.frame.midY < app.frame.height * 0.75 && e.frame.minY > app.frame.height * 0.14 { return }
            let back = e.exists && e.frame.midY < app.frame.height * 0.4
            // (on the iPad the list stands in the column on the right)
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: phone ? 0.5 : 0.85, dy: back ? 0.4 : 0.65))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: phone ? 0.5 : 0.85, dy: back ? 0.7 : 0.35)))
            usleep(500_000)
        }
        XCTAssertTrue(e.exists && e.isHittable, "\(what) isn't on the page")
    }

    /// picks from one of the form's menus
    func pick(_ id: String, _ choice: String) {
        press(el(id), id)
        let c = app.buttons[choice].firstMatch
        XCTAssertTrue(c.waitForExistence(timeout: 6), "no \(choice) in \(id)")
        for _ in 0..<8 where !c.isHittable { c.swipeUp(velocity: .slow) }
        usleep(600_000)
        c.tap()
        usleep(600_000)
    }

    func testABirthday() {
        // ten days from now, and its words
        let day = Calendar.current.date(byAdding: .day, value: 10, to: Date())!
        let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
        let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        let month = months[c.month! - 1], born = c.year! - 40

        XCTAssertTrue(app.goStraight(to: "nexus://subject/ms-lee", until: el("ws-person")), "her page didn't open")
        reveal(el("person-date-add"), "Add a date")
        el("person-date-add").tap()
        XCTAssertTrue(el("person-date-month").waitForExistence(timeout: 8), "the form didn't open")
        XCTAssertFalse(app.buttons["person-date-save"].firstMatch.isEnabled, "it can be added with no day")
        pick("person-date-month", month)
        pick("person-date-day", "\(c.day!)")
        if !(c.month == 2 && c.day == 29) {
            press(el("person-date-year"), "Year")
            el("person-date-year").typeText("\(born)")
        }
        shot("1-form")
        press(app.buttons["person-date-save"].firstMatch, "Add")
        let listed = row("person-date", "\(c.day!) \(month)")
        XCTAssertTrue(listed.waitForExistence(timeout: 15), "the date isn't in the list")
        XCTAssertTrue(listed.label.contains("reminder 3 days before"), "the row says: \(listed.label)")
        shot("2-list")
        reveal(el("person-date-next"), "the birthday among the facts")
        XCTAssertTrue(el("person-date-next").label.contains("in 10 days"), "the fact says: \(el("person-date-next").label)")
        shot("3-page")

        // the Calendar on that day, and back to her page from the row
        el("person-date-next").tap()
        let allDay = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Ms Lee's birthday")).firstMatch
        XCTAssertTrue(allDay.waitForExistence(timeout: 15), "the birthday isn't in the Calendar")
        usleep(800_000)
        shot("4-calendar")
        press(allDay, "the birthday")
        XCTAssertTrue(el("ws-person").waitForExistence(timeout: 12), "the row didn't open her page")

        // changed, then removed, then back with Undo
        let mine = row("person-date", "\(c.day!) \(month)")
        reveal(mine, "the date")
        mine.tap()
        pick("person-date-remind", "7 days before")
        shot("5-edit")
        press(app.buttons["person-date-save"].firstMatch, "Save")
        XCTAssertTrue(row("person-date", "reminder 7 days before").waitForExistence(timeout: 15), "the change isn't on the row")
        reveal(row("person-date", "reminder 7 days before"), "the date")
        row("person-date", "reminder 7 days before").tap()
        press(el("person-date-remove"), "Remove")
        XCTAssertTrue(row("person-date", month).waitForNonExistence(timeout: 15), "Remove left the date")
        press(app.buttons["toast-undo-date"].firstMatch, "Undo")
        XCTAssertTrue(row("person-date", "reminder 7 days before").waitForExistence(timeout: 15), "Undo didn't bring it back")
    }
}

final class PersonDatesPhoneTests: PersonDatesPadTests {
    override class var forPhone: Bool { true }
}

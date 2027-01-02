// covers: Sources/Trips/**, Sources/Money/SpendSheet.swift, Sources/Money/SpendIn.swift, Sources/Travel/TravelView.swift, Sources/Common/TestHooks+Trips.swift, NC/TripRules.swift, NC/Spending.swift
import XCTest

/// A trip's page on a made-up week in Osaka (`-NexusTestTrips`, the Wallet's and Mail's pretend ones): its days and parts, a packing list
/// started, ticked and taken back, the change sheet, Today's line, the ways to and from it, and no trips yet. Screenshots are "trips-…"
/// (iPad) and "phone-trips-…" (iPhone, TripsPhoneTests), dark but for the page in light.
class TripsTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestTrips", "-NexusTestTravel", "-NexusTestWallet", "-NexusTestMail", "-NexusTestSlowToast"]
            + (name.contains("Light") ? [] : ["-NexusTestDark"]) + (name.contains("NoTrips") ? ["-NexusTestTripsNone"] : [])
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-trips-" : "trips-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func press(_ id: String, _ what: String, timeout: TimeInterval = 12) {
        let e = el(id)
        XCTAssertTrue(e.waitForExistence(timeout: timeout), "no \(what)")
        for _ in 0..<10 where !e.isHittable { usleep(300_000) }
        e.tap()
    }

    func wait(_ e: XCUIElement, says words: String, _ why: String) {
        let p = NSPredicate(format: "exists == true AND label CONTAINS %@", words)
        let got = XCTWaiter.wait(for: [expectation(for: p, evaluatedWith: e)], timeout: 20)
        XCTAssertEqual(got, .completed, "\(why): \(e.exists ? e.label : "not there")")
    }

    /// scrolls the parts with short held drags until the element is well inside the screen
    func reveal(_ e: XCUIElement) {
        for _ in 0..<16 {
            if e.exists && e.isHittable && e.frame.midY < app.frame.height * 0.75 && e.frame.minY > app.frame.height * 0.15 { return }
            let up = !e.exists || e.frame.midY > app.frame.height * 0.5
            // (the iPad's right column; the iPhone's edge, clear of the rows)
            let x = phone ? 0.03 : 0.985
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: up ? 0.65 : 0.4))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: up ? 0.35 : 0.7)))
            usleep(500_000)
        }
    }

    /// Go anywhere's box, open, with these words in it
    func type(anywhere words: String) {
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 30), "no Go tab")
            tab.tap(); usleep(400_000); tab.tap()
            press("launch-search", "Find on Go")
        } else {
            press("go-anywhere", "Go anywhere button over the sidebar", timeout: 30)
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the box didn't open")
        field.tap()
        field.typeText(words)
    }

    func openTrips() {
        type(anywhere: "trips")
        press("go-p-trips", "Trips in the box")
        wait(el("trips-standing"), says: "Day 4 of 8", "the trip he is on")
    }

    func event(_ words: String) -> XCUIElement {
        app.buttons.matching(identifier: "trips-event").matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    func look(_ name: String) {
        openTrips()
        XCTAssertTrue(el("trips-clocks").exists, "both clocks")
        XCTAssertTrue(el("trips-today").waitForExistence(timeout: 10), "today isn't marked")
        XCTAssertTrue(el("trips-pass").waitForExistence(timeout: 30), "the Wallet's passes")
        wait(event("Market breakfast"), says: "8am", "its time over there")
        shot(name)
    }

    func testThePage() {
        look("page")
        if phone {
            XCTAssertFalse(event("Deer park").exists, "the days before aren't folded")
            reveal(el("trips-earlier"))
            press("trips-earlier", "the days before")
            XCTAssertTrue(event("Deer park").waitForExistence(timeout: 5), "the days before didn't open")
            press("trips-earlier", "the days before again")
        }
        let mail = app.buttons.matching(identifier: "trips-mail").matching(NSPredicate(format: "label CONTAINS %@", "jazz")).firstMatch
        reveal(mail)
        shot("bookings")
        app.buttons["Not this trip’s: hide Your ticket for the Osaka jazz newsletter draw"].firstMatch.tap()
        XCTAssertTrue(mail.waitForNonExistence(timeout: 15), "the draw is still there")
        press("toast-undo-action", "Undo")
        XCTAssertTrue(mail.waitForExistence(timeout: 15), "Undo didn't bring the mail back")
        reveal(el("trips-travel"))
        XCTAssertTrue(el("trips-total").exists, "what it cost")
        shot("spent")
    }

    func testThePageLight() { look("light") }

    func testPacking() {
        openTrips()
        reveal(el("trips-pack-start"))
        press("trips-pack-start", "Start a packing list")
        let line = app.descendants(matching: .any).matching(identifier: "check-line").firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 20), "the list's lines")
        reveal(line)
        let rings = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Mark"))
        let side = el("trips-packing").buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Mark")).firstMatch
        let ring = side.exists ? side : rings.firstMatch
        if ring.exists { ring.tap() } else { line.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: -17, dy: 0)).tap() }
        let fact = phone ? el("fold-trips-packing") : el("trips-packing-fact")
        wait(fact, says: "1 of", "one is packed")
        shot("packing")
        press("trips-packing-go", "The task")
        XCTAssertTrue(el("trip-back").waitForExistence(timeout: 15), "the task doesn't say which trip it packs for")
        shot("packing-task")
    }

    func testPackingTakenBack() {
        openTrips()
        reveal(el("trips-pack-start"))
        press("trips-pack-start", "Start a packing list")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "check-line").firstMatch.waitForExistence(timeout: 20), "the list's lines")
        press("toast-undo-action", "Undo")
        XCTAssertTrue(el("trips-pack-start").waitForExistence(timeout: 20), "the button isn't back")
    }

    func testTheChangeSheet() {
        openTrips()
        press("trips-more", "the page's menu")
        press("trips-edit", "Change the trip")
        XCTAssertTrue(app.textFields["trip-name"].firstMatch.waitForExistence(timeout: 10), "the sheet")
        let words = app.textFields["trip-words"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 5), "the words in its booking mails")
        XCTAssertEqual(words.value as? String, "Kyoto, Hotel Example")
        XCTAssertTrue(el("trip-zone").exists, "its clock")
        shot("change")
        let name = app.textFields["trip-name"].firstMatch
        name.tap()
        name.typeText(" and Nara")
        press("trip-save", "Save")
        wait(el("trips-name"), says: "Nara", "its new name")
        press("toast-undo-action", "Undo")
    }

    func testTodaysLineAndTravel() {
        let tab = app.tabBars.buttons["Today"].firstMatch
        if phone { XCTAssertTrue(tab.waitForExistence(timeout: 30), "no Today tab"); tab.tap() } else {
            type(anywhere: "today")
            press("go-p-today", "Today in the box")
        }
        let line = el("today-trip")
        wait(line, says: "Osaka, day 4 of 8", "Today's line")
        shot("today")
        line.tap()
        XCTAssertTrue(el("trips-standing").waitForExistence(timeout: 15), "the line didn't open the trip")
        reveal(el("trips-travel"))
        press("trips-travel", "Travel")
        wait(el("trip-back"), says: "Osaka", "Travel's way back")
        press("trip-back", "the way back")
        XCTAssertTrue(el("trips-standing").waitForExistence(timeout: 15), "the way back didn't open the trip")
    }

    func testNoTrips() {
        type(anywhere: "trips")
        press("go-p-trips", "Trips in the box")
        XCTAssertTrue(el("trips-none").waitForExistence(timeout: 20), "the empty page")
        shot("none")
        press("trips-add", "Add a trip")
        XCTAssertTrue(app.textFields["trip-name"].firstMatch.waitForExistence(timeout: 10), "the sheet")
    }
}

/// The same on the iPhone.
final class TripsPhoneTests: TripsTests {
    override class var forPhone: Bool { true }
}

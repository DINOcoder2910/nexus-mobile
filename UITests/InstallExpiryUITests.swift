// covers: Sources/Common/ThisInstall.swift, NC/InstallExpiry.swift, Sources/Screens/{HomeView,TodayView}.swift
import XCTest
import UIKit

/// The reinstall warning (Dec 7 2026): Nexus is sideloaded on a free Apple ID, so an install stops 7 days after it was signed. With
/// `-NexusTestExpiryDays 2` (ThisInstall.faked: it stops at 23:59 two days from now; sample data, an earlier Not now forgotten) Today
/// and Home show the calm card "Nexus on this iPad stops on <weekday>: reinstall it from the G14 with Sideloadly before then.", Not
/// now puts it away for the day, and Settings › About says "This install works until …". Screenshots "install-expiry-…".
final class InstallExpiryPadTests: XCTestCase {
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

    /// iOS's "Would Like to Send You Notifications" over the screen takes the taps (ci-lessons, Dec 3): answer it from springboard.
    func answerAlert() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for name in ["Allow", "Don\u{2019}t Allow", "Don't Allow"] {
            let b = springboard.buttons[name].firstMatch
            if b.waitForExistence(timeout: 2) { b.tap(); print("UISTEP answered the notifications alert"); return }
        }
    }

    func sidebar(_ name: String) {
        let b = app.buttons[name].firstMatch.exists ? app.buttons[name].firstMatch : app.staticTexts[name].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 10), "the sidebar has no \(name)")
        b.tap()
    }

    /// The weekday two days from now, as the card says it.
    func weekdayInTwo() -> String {
        let c = Calendar.current
        let day: Date = c.date(byAdding: .day, value: 2, to: Date()) ?? Date()
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEEE"
        return f.string(from: day)
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestExpiryDays", "2"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        answerAlert()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the sidebar isn't up")
        sidebar("Today")
        let words = el("install-expiry-text")
        XCTAssertTrue(words.waitForExistence(timeout: 20), "Today has no reinstall card two days before the install stops")
        XCTAssertTrue(words.isHittable, "the reinstall card is off the screen")
        let expected = "Nexus on this iPad stops on \(weekdayInTwo()): reinstall it from the G14 with Sideloadly before then."
        XCTAssertEqual(words.label, expected)
        sleep(1)
        shot("install-expiry-today-\(mode)")

        sidebar("Home")
        XCTAssertTrue(el("install-expiry-text").waitForExistence(timeout: 15), "Home has no reinstall card")
        sleep(1)
        shot("install-expiry-home-\(mode)")

        // Not now: away for the rest of the day, on Home and Today both
        let notNow = el("install-expiry-dismiss")
        XCTAssertTrue(notNow.waitForExistence(timeout: 5), "the reinstall card has no Not now")
        answerAlert()
        notNow.tap()
        // a tap while Today is still settling can miss (train 12 run 3): press again once if the card stays
        if XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: el("install-expiry"))], timeout: 4) != .completed, notNow.exists {
            print("UINOTE the reinstall card stayed after Not now; pressing it again")
            notNow.tap()
        }
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: el("install-expiry"))
        waitForExpectations(timeout: 10)
        sidebar("Today")
        sleep(2)
        XCTAssertFalse(el("install-expiry").exists, "the card came back on Today after Not now")

        // Settings › About says until when, always
        let settings = app.buttons["sidebar-Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10), "no Settings icon at the sidebar's foot")
        settings.tap()
        let field = app.searchFields["Find a setting"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "Settings has no find field")
        field.tap()
        field.typeText("install")
        let line = el("settings-install-until")
        XCTAssertTrue(line.waitForExistence(timeout: 10), "Settings › About has no This install works until")
        XCTAssertTrue(line.label.hasPrefix("This install works until "), "the line says \(line.label)")
        XCTAssertTrue(line.label.hasSuffix(" at 23:59"), "the line doesn't give the time it stops: \(line.label)")
        sleep(1)
        shot("install-expiry-settings-\(mode)")
    }

    func testInstallExpiryLight() { run(dark: false) }
    func testInstallExpiryDark() { run(dark: true) }
}

/// The same on the iPhone: the card at the top of Today, Not now, and Settings › About's line. Screenshots "phone-install-expiry-…".
final class InstallExpiryPhoneTests: XCTestCase {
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

    /// iOS's "Would Like to Send You Notifications" over the screen takes the taps (ci-lessons, Dec 3): answer it from springboard.
    func answerAlert() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for name in ["Allow", "Don\u{2019}t Allow", "Don't Allow"] {
            let b = springboard.buttons[name].firstMatch
            if b.waitForExistence(timeout: 2) { b.tap(); print("UISTEP answered the notifications alert"); return }
        }
    }

    func weekdayInTwo() -> String {
        let c = Calendar.current
        let day: Date = c.date(byAdding: .day, value: 2, to: Date()) ?? Date()
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEEE"
        return f.string(from: day)
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestExpiryDays", "2"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        answerAlert()
        let today = app.tabBars.buttons["Today"].firstMatch
        if today.waitForExistence(timeout: 30) { today.tap() }
        let words = el("install-expiry-text")
        XCTAssertTrue(words.waitForExistence(timeout: 20), "Today has no reinstall card two days before the install stops")
        XCTAssertTrue(words.isHittable, "the reinstall card is off the screen")
        let expected = "Nexus on this iPhone stops on \(weekdayInTwo()): reinstall it from the G14 with Sideloadly before then."
        XCTAssertEqual(words.label, expected)
        sleep(1)
        shot("phone-install-expiry-today-\(mode)")

        let notNow = el("install-expiry-dismiss")
        XCTAssertTrue(notNow.waitForExistence(timeout: 5), "the reinstall card has no Not now")
        answerAlert()
        notNow.tap()
        // a tap while Today is still settling can miss (train 12 run 3): press again once if the card stays
        if XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: el("install-expiry"))], timeout: 4) != .completed, notNow.exists {
            print("UINOTE the reinstall card stayed after Not now; pressing it again")
            notNow.tap()
        }
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: el("install-expiry"))
        waitForExpectations(timeout: 10)

        // More › Settings: find "install" (About alone), else drag the list up near its left edge until the line shows
        app.tabBars.buttons["Go"].tap()
        let row = app.buttons["Settings"].firstMatch
        var tries = 0
        while !(row.exists && row.isHittable) && tries < 8 { (app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app as XCUIElement).swipeUp(); tries += 1 }
        XCTAssertTrue(row.waitForExistence(timeout: 10), "More has no Settings")
        row.tap()
        sleep(2)
        let field = app.searchFields["Find a setting"].firstMatch
        if field.waitForExistence(timeout: 5) && field.isHittable {
            field.tap()
            field.typeText("install")
            sleep(1)
        }
        let line = el("settings-install-until")
        var drags = 0
        while !(line.exists && line.isHittable) && drags < 40 {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: line.exists ? 0.6 : 0.75))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.25)))
            drags += 1
        }
        XCTAssertTrue(line.exists, "Settings › About has no This install works until")
        XCTAssertTrue(line.label.hasPrefix("This install works until "), "the line says \(line.label)")
        sleep(1)
        shot("phone-install-expiry-settings-\(mode)")
    }

    func testInstallExpiryPhoneLight() { run(dark: false) }
    func testInstallExpiryPhoneDark() { run(dark: true) }
}

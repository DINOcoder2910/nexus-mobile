// covers: Sources/Web/StrongPasswordSheet.swift, Sources/Web/BrowserView.swift, NC/StrongPassword.swift
import XCTest
import UIKit

/// The Browser's ⋯ › Strong password… on the iPad (this class) and the iPhone (StrongPasswordPhoneTests), on a pretend sign-up page
/// (-NexusTestBrowser, PagePassword.testPage) and a Keychain list of its own, emptied at each launch: the password goes in the new
/// and the repeat box and not the sign-in's, is in Made lately, and a page without such a box says so.
class StrongPasswordPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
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

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func waitLabel(_ e: XCUIElement, _ text: String, _ timeout: TimeInterval = 10) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if e.exists && e.label.contains(text) { return true }
            usleep(250_000)
        }
        return false
    }

    /// The Browser (the sidebar's foot, or Go on the iPhone; as BrowserTests), the sign-up page, and the sheet over it.
    func openSheet(dark: Bool) {
        app.launchArguments = ["-NexusTestBrowser", "-NexusTestMail"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 5) { sample.tap() }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "sample data didn't open on Today")
        if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 20), "no Go tab")
            more.tap()
        }
        let row = el("sidebar-browser")
        _ = row.waitForExistence(timeout: phone ? 4 : 15)
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 8 {
            if app.tables.firstMatch.exists { app.tables.firstMatch.swipeUp() }
            else if app.collectionViews.firstMatch.exists { app.collectionViews.firstMatch.swipeUp() }
            else { app.swipeUp() }
            swipes += 1
        }
        XCTAssertTrue(row.exists, "no Browser in the sidebar")
        row.tap()
        let address = el("browser-address")
        XCTAssertTrue(address.waitForExistence(timeout: 15), "no address bar")
        app.typeAddress("https://signup.example/join\n")
        XCTAssertTrue(count("0, 0 and 0").waitForExistence(timeout: 15), "the sign-up page didn't open")
        fromTheMenu()
    }

    func fromTheMenu() {
        let menu = el("browser-menu")
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "no ⋯ beside the address")
        if UIDevice.current.userInterfaceIdiom != .phone { menu.tap() }
        let item = app.browserTool("browser-strong-password")
        XCTAssertTrue(item.waitForExistence(timeout: 5), "no Strong password in ⋯")
        item.tap()
        XCTAssertTrue(el("strong-password").waitForExistence(timeout: 10), "the sheet didn't open")
    }

    /// the pretend page's own line on how many characters its boxes hold: new, repeat and the sign-in's
    func count(_ words: String) -> XCUIElement {
        app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Boxes hold " + words)).firstMatch
    }

    func testStrongPassword() {
        openSheet(dark: false)
        let first = el("strong-password").label
        XCTAssertEqual(first.count, 20, "not three groups of six: \(first.count) characters")
        XCTAssertEqual(first.filter { $0 == "-" }.count, 2, "no dashes between the groups")
        el("strong-another").tap()
        XCTAssertNotEqual(el("strong-password").label, first, "Another made the same one")
        let used = el("strong-password").label
        shot("strong-password-sheet")
        el("strong-put").tap()
        XCTAssertTrue(waitLabel(el("strong-note"), "2 new-password boxes"), "it didn't say both boxes have it")
        // Made lately, below the buttons
        let site = el("strong-made-site")
        let form = app.collectionViews.containing(NSPredicate(format: "identifier == 'strong-put'")).firstMatch
        if !(site.waitForExistence(timeout: 5) && site.isHittable), form.exists { form.swipeUp() }
        XCTAssertTrue(site.waitForExistence(timeout: 5), "it isn't in Made lately")
        XCTAssertEqual(site.label, "signup.example")
        let show = el("strong-made-show")
        XCTAssertTrue(show.waitForExistence(timeout: 5), "no Show in Made lately")
        if !show.isHittable, form.exists { form.swipeUp() }
        show.tap()
        XCTAssertTrue(el("strong-made-password").waitForExistence(timeout: 5), "Show didn't show it")
        XCTAssertEqual(el("strong-made-password").label, used, "Made lately has another password")
        shot("strong-password-made-lately")
        el("strong-done").tap()
        XCTAssertTrue(count("20, 20 and 0").waitForExistence(timeout: 10), "the new and repeat boxes don't both have it, or the sign-in's does")
        shot("strong-password-in-the-page")
        // a page with no such box says so
        app.browserTool("browser-start").tap()
        let pinned = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Chemguide")).firstMatch
        XCTAssertTrue(pinned.waitForExistence(timeout: 10), "the start page didn't come back")
        pinned.tap()
        XCTAssertTrue(app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "A page on")).firstMatch.waitForExistence(timeout: 15), "the pinned site didn't open")
        fromTheMenu()
        el("strong-put").tap()
        XCTAssertTrue(waitLabel(el("strong-note"), "no box for a new password"), "it didn't say the page has no box")
        shot("strong-password-no-box")
    }

    func testStrongPasswordDark() {
        openSheet(dark: true)
        el("strong-put").tap()
        XCTAssertTrue(waitLabel(el("strong-note"), "2 new-password boxes"), "it didn't say both boxes have it")
        shot("strong-password-sheet-dark")
    }
}

final class StrongPasswordPhoneTests: StrongPasswordPadTests {
    override class var forPhone: Bool { true }
}

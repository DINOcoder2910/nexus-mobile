// covers: Sources/WeekFilm/*.swift, Resources/Tools/weekfilm.html
import XCTest
import UIKit

/// Your week as a film (Dec 24 2026, the laptop's own player in a web view): from Planner's Plan tools it opens over the screen, plays or
/// says what a film needs, and Done closes it; Go anywhere opens it too. The film itself is tested in nexus (desktop/tests/weekfilm.mjs,
/// dev/unit-weekfilm.mjs). Screenshots are "week-film-…" (iPad) and "phone-week-film-…" (iPhone).
class WeekFilmPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        // sample data in a folder of its own, with five weeks of tracked time (TestHooks timeWeeks)
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestTimeWeeks"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up")
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-week-film-" : "week-film-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// something on the page whose words hold these (the web view gives each its own kind)
    func onPage(_ words: String) -> XCUIElement {
        app.webViews.firstMatch.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    func openFromGoAnywhere() {
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            if tab.waitForExistence(timeout: 5) { tab.tap() }
            let row = app.buttons["launch-search"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8), "no Find on Go")
            row.tap()
        } else {
            let button = app.buttons["go-anywhere"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 8), "no Go anywhere button over the sidebar")
            button.tap()
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText("week as a film")
        let b = app.buttons["go-cmd-weekFilm"].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), "the box doesn't list the film")
        b.tap()
    }

    func testTheFilmPlays() {
        openFromGoAnywhere()
        XCTAssertTrue(el("week-film-ready").waitForExistence(timeout: 20), "the film's page didn't come up")
        // Save video is there only once the numbers are in: the shared core answered both reads
        XCTAssertTrue(onPage("Save video").waitForExistence(timeout: 20), "the film has no numbers")
        sleep(6)
        shot("1-playing")
        sleep(8)
        shot("2-later")
        el("week-film-done").tap()
        XCTAssertTrue(el("week-film-ready").waitForNonExistence(timeout: 8), "Done didn't close it")
    }
}

final class WeekFilmPhoneTests: WeekFilmPadTests {
    override class var forPhone: Bool { true }
}

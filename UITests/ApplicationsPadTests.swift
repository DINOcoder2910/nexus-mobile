// covers: Sources/Applications/**, NC/{Apps,AppsModel,AppsYaml,Unis,SchoolProfile,SiteFacts}.swift, Resources/Data/**
import XCTest

/// Applications on the iPad (Nov 16 2026): from the sidebar, the Tracker side by side, a school's page in two columns with its menu and
/// the site check, and Research as a table. The screenshots ("pad-apps-…") are printed in the phone-check log. Skips itself on the iPhone.
final class ApplicationsPadTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func testApplicationsOnTheIPad() {
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) {
            sample.tap()
            // train 3 run 1: the first tap, right at launch, was lost and the app stayed on "No data folder yet"
            if sample.waitForExistence(timeout: 3) { sample.tap() }
        }
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 15), "the sidebar isn't up")
        let row = app.buttons["Applications"].firstMatch.exists ? app.buttons["Applications"].firstMatch : app.staticTexts["Applications"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the sidebar has no Applications")
        row.tap()

        XCTAssertTrue(app.descendants(matching: .any)["apps-tab"].waitForExistence(timeout: 10), "Applications didn't open")
        sleep(2)
        shot("pad-apps-tracker")
        // an essay's written tick on the board (Dec 4): marks it, then back
        let tick = app.buttons.matching(identifier: "essay-written").firstMatch
        XCTAssertTrue(tick.waitForExistence(timeout: 10), "the essay board has no written tick")
        if tick.isHittable {
            tick.tap()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'essay-written' AND label == 'Written'")).firstMatch.waitForExistence(timeout: 8), "the tick didn't mark it written")
            sleep(1)
            shot("pad-apps-essay-written")
            app.buttons.matching(NSPredicate(format: "identifier == 'essay-written' AND label == 'Written'")).firstMatch.tap()
            sleep(1)
        }

        let nw = app.descendants(matching: .any)["apps-school-northwestern"].firstMatch
        XCTAssertTrue(nw.waitForExistence(timeout: 10), "the tracker has no Northwestern")
        nw.tap()
        let menu = app.descendants(matching: .any)["school-more"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "the school's page didn't open")
        sleep(2)
        shot("pad-apps-school")
        menu.tap()
        sleep(1)
        shot("pad-apps-school-menu")
        let check = app.buttons["Check the school's site"].firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 5), "the menu has no site check")
        check.tap()
        // a tap on the menu's first row can land while the menu is still settling and do nothing (Nov 23): tap again
        let cancel = app.buttons["Cancel"].firstMatch
        if !cancel.waitForExistence(timeout: 5), check.exists { check.tap() }
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "the site check didn't open")
        sleep(1)
        shot("pad-apps-sitecheck")
        cancel.tap()
        sleep(1)

        let back = app.buttons["Applications"].firstMatch
        back.tap()
        sleep(1)
        let research = app.buttons["Research"].firstMatch
        XCTAssertTrue(research.waitForExistence(timeout: 10), "no Research switch")
        research.tap()
        sleep(5)
        shot("pad-apps-research")
    }
}

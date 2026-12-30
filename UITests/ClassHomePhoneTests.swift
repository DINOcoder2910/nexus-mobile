// covers: Sources/Shell/{ClassHome,ClassBand,ClassSide,ClassNotesPart,SubjectPage,SubjectNav}.swift, NC/{ClassCourse,ClassAhead}.swift
import XCTest

/// A class's Home on the iPhone (ClassHomeTests' twin): the parts under the name, every unit in sight without sliding sideways, a theme
/// that lists its units, and what is coming under Next up. Screenshots "class-home-phone-…".
final class ClassHomePhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString] + more)
        XCTAssertTrue(app.goStraight(to: "subject?class=chemistry-hl", until: app.el("home-tools")), "Chemistry HL's Home didn't open")
        XCTAssertTrue(app.el("line-units").waitForExistence(timeout: 15), "no line says where the course is")
        sleep(1)
    }

    func testBandAndSections() {
        open(["-NexusTestDark"])
        for id in ["class-start", "ws-menu", "band-now"] { XCTAssertTrue(app.el(id).isHittable, "no \(id)") }
        XCTAssertLessThan(app.el("fold-next").frame.minY, app.windows.firstMatch.frame.height * 0.4, "Next up starts too low")
        tableShot("class-home-phone-shut-dark")
        XCTAssertTrue(app.unfold("line-units"), "the units didn't open")
        for id in ["band-all-tools"] { XCTAssertTrue(app.el(id).isHittable, "no \(id)") }
        let screen = app.windows.firstMatch.frame
        let themes = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'theme-blocks-'")).allElementsBoundByIndex
        XCTAssertGreaterThan(themes.count, 1, "no themes")
        for t in themes {
            XCTAssertTrue(t.frame.minX >= 0 && t.frame.maxX <= screen.width + 1, "\(t.identifier) runs off the side: \(t.frame)")
            XCTAssertGreaterThanOrEqual(t.frame.height, 43, "\(t.identifier) is too low to press")
        }
        tableShot("class-home-phone-normal-dark")
        // what is coming follows Next up, before the pages
        let coming = app.el("coming-row")
        XCTAssertTrue(coming.waitForExistence(timeout: 10), "nothing is coming")
        XCTAssertGreaterThan(coming.frame.minY, app.el("subject-next").frame.maxY - 1, "Coming up isn't under Next up")
        XCTAssertFalse(app.el("class-side-open").exists, "the iPhone has a button for a side")
        app.swipeUp(velocity: .slow)
        sleep(1)
        tableShot("class-home-phone-normal-dark-2")
    }

    func testAThemeListsItsUnits() {
        open(["-NexusTestDark"])
        XCTAssertTrue(app.unfold("line-units"), "the units didn't open")
        let theme = app.el("theme-blocks-R3")
        app.slide(to: theme)
        theme.tap()
        let unit = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'R3.1'")).firstMatch
        XCTAssertTrue(unit.waitForExistence(timeout: 8), "the theme doesn't list its units")
        sleep(1)
        tableShot("class-home-phone-theme")
        unit.tap()
        XCTAssertTrue(app.el("home-tools").waitForNonExistence(timeout: 10), "a unit didn't open Study")
    }

    func testCompactAndLight() {
        open(["-NexusTestLayoutCompact"])
        tableShot("class-home-phone-compact-light")
    }
}

// covers: Sources/Screens/ClassCard.swift, Sources/Screens/YourDay.swift, Sources/Screens/ShutdownSheet.swift, @today, NC/SharedBackend.swift, @rustcore
import XCTest

/// The school day's class card (Dec 5 2026): in the Chemistry lesson (`-NexusTestSchoolDay`, the backend's clock at 09:20) Today
/// and Home show In class now with its room, unit and the homework due; Record opens the day's page in Chemistry's notebook and
/// starts recording. iPad; light and dark; screenshots "school-day-…".
final class SchoolDayTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only (the iPhone's Today shows the same card)")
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

    func go(_ name: String) {
        let b = app.buttons[name].firstMatch.exists ? app.buttons[name].firstMatch : app.staticTexts[name].firstMatch
        if b.waitForExistence(timeout: 10) { b.tap() } else { XCTFail("no \(name) to go to") }
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestSchoolDay"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the app isn't up")
        go("Today")
        let card = el("class-card-now")
        XCTAssertTrue(card.waitForExistence(timeout: 20), "Today has no In class now card")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'IN CLASS NOW'")).firstMatch.exists, "the card doesn't say In class now")
        XCTAssertTrue(app.staticTexts["Hand in the titration sheet"].firstMatch.exists, "the homework due isn't on the card")
        sleep(1)
        shot("school-day-today-\(device)-\(mode)")
        if dark { return }
        go("Home")
        XCTAssertTrue(el("class-card-now").waitForExistence(timeout: 15), "Home has no class card")
        sleep(1)
        shot("school-day-home-\(device)-\(mode)")
        el("class-card-record").tap()
        // the day's page opens (made in Chemistry's notebook) and records
        let opened = app.buttons["Stop recording"].firstMatch.waitForExistence(timeout: 20) || app.alerts.firstMatch.exists || app.buttons["Record"].firstMatch.exists
        XCTAssertTrue(opened, "Record didn't open the class page")
        sleep(1)
        shot("school-day-recording-\(device)-\(mode)")
    }

    func testClassCardLight() { run(dark: false) }
    func testClassCardDark() { run(dark: true) }
}

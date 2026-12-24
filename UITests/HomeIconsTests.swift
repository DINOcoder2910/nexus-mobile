// covers: Sources/HomeIcons/HomeIconsView.swift, Sources/HomeIcons/HomeIconServer.swift, Sources/Intents/OpenPlaceIntent.swift, NC/HomeIcons.swift, Resources/HomeIcons/**
import XCTest

/// Settings › Home screen icons (Dec 24 2026): places are chosen by their pictures and Add to Home Screen makes the profile and
/// serves it on this device. With -NexusTestHomeIcons the app fetches it itself, as Safari would, and says what came. Then the
/// links the icons open (nexus://mail, nexus://calendar): over an opened task, over the one box, and as Nexus starts.
class HomeIconsTests: XCTestCase {
    class var forPhone: Bool { false }
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        if phone != Self.forPhone { throw XCTSkip(Self.forPhone ? "iPhone only" : "iPad only") }
        if !phone { XCUIDevice.shared.orientation = .landscapeLeft }
        app.launchArguments = ["-NexusTestHomeIcons"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = (Self.forPhone ? "phone-homeicons-" : "homeicons-") + name
        a.lifetime = .keepAlways
        add(a)
    }

    func testChooseAndAdd() {
        XCTAssertTrue(app.goStraight(to: "settings", until: app.navigationBars["Settings"]), "Settings didn't open")
        // This app is the part with the icons, a short page
        let part = app.buttons["settings-part-This app"].firstMatch
        XCTAssertTrue(part.waitForExistence(timeout: 10), "no This app in Settings")
        part.tap()
        let row = app.buttons["settings-homeicons"].firstMatch
        _ = row.waitForExistence(timeout: 5)
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(row.exists, "Settings has no Home screen icons")
        // up from the screen's foot first, where a tap can miss
        let bar = app.navigationBars["Settings"].firstMatch
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 5)))
        sleep(1)
        shot("1-settings")
        row.tap()
        XCTAssertTrue(app.navigationBars["Home screen icons"].waitForExistence(timeout: 10), "the icons' page didn't open")

        // Mail and Time chosen, whatever was chosen before
        for id in ["mail", "calendar", "tasks", "study", "recordings", "claude", "browser", "time"] {
            let tile = app.buttons["homeicon-" + id].firstMatch
            XCTAssertTrue(tile.waitForExistence(timeout: 5), "no \(id) among the icons")
            let wanted = id == "mail" || id == "time"
            if tile.isSelected != wanted { tile.tap() }
            let set = NSPredicate(format: "selected == %@", NSNumber(value: wanted))
            XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: set, object: tile)], timeout: 5), .completed, "\(id) didn't change")
        }
        shot("2-chosen")
        let add = app.buttons["homeicons-add"].firstMatch
        XCTAssertTrue(add.isEnabled, "Add to Home Screen is off with two chosen")
        add.tap()
        let note = app.staticTexts["homeicons-note"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 20), "nothing was served")
        XCTAssertEqual(note.label, "Served 2 icons, 200, application/x-apple-aspen-config, elsewhere 404")
        shot("3-served")
    }

    func testIconLinksLandOnTheirPlace() {
        let openAs = app.descendants(matching: .any)["open-as"].firstMatch
        XCTAssertTrue(app.goStraight(to: "nexus://task/smp8", until: openAs), "the task didn't open")
        XCTAssertTrue(app.goStraight(to: "nexus://mail", until: app.navigationBars["Mail"]), "nexus://mail didn't open Mail")
        // the iPhone's task is over the page, so it goes (the iPad's is beside it and stays)
        if Self.forPhone { XCTAssertTrue(openAs.waitForNonExistence(timeout: 10), "the task still covers Mail") }
        shot("4-mail")

        XCTAssertTrue(app.goStraight(to: "nexus://calendar", until: app.navigationBars["Calendar"]), "nexus://calendar didn't open the Calendar")
        // the place already showing, under the one box: the box goes
        app.openGoAnywhere()
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the one box didn't open")
        XCTAssertTrue(app.goStraight(to: "nexus://calendar", until: app.navigationBars["Calendar"]), "the Calendar isn't there")
        // (the Calendar's bar is in the tree under the box, so goStraight may be done before iOS asks "Open in Nexus?")
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"].firstMatch
        if ask.waitForExistence(timeout: 2) { ask.tap() }
        XCTAssertTrue(field.waitForNonExistence(timeout: 15), "the one box still covers the Calendar")
        shot("5-calendar")

        // as Nexus starts
        app.terminate()
        XCTAssertTrue(app.goStraight(to: "nexus://mail", until: app.navigationBars["Mail"]), "nexus://mail didn't open Mail as Nexus started")
        shot("6-cold-mail")
    }
}

final class HomeIconsPhoneTests: HomeIconsTests {
    override class var forPhone: Bool { true }
}

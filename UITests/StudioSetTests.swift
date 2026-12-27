// covers: Sources/Studio/*.swift, Sources/Common/TestHooks+Studio.swift, NC/Studio.swift, NC/StudioSet.swift, UITests/StudioSet/*
import XCTest
import UIKit

/// Launch films and ads (Dec 23 2026): Studio's page with what waits, a storyboard (a way picked, "Make the film" and taking it back, a
/// note for Claude), a launch that is made (its sizes, store pictures, words), an ad (its sizes, Good, its words changed) and asking for a
/// new one. -NexusTestStudioSets (TestHooks+Studio.swift) puts them there from this bundle. Screenshots are "studioset-…" (iPad) and
/// "phone-studioset-…" (iPhone); the made launch is in dark.
class StudioSetTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    override func tearDown() {
        XCUIDevice.shared.appearance = .light
        super.tearDown()
    }

    private func start(sets: Bool = true, dark: Bool = false) {
        var args: [String] = ["-NexusTestStudio", "none"]
        if sets { args += ["-NexusTestStudioSets", Bundle(for: StudioSetTests.self).bundlePath] }
        if dark { args.append("-NexusTestDark") }
        app.launchArguments = args
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
        openStudio()
    }

    private func openStudio() {
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            if tab.waitForExistence(timeout: 8) { tab.tap(); usleep(400_000); tab.tap() }
            let row = app.buttons["launch-search"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8), "no Find on Go")
            row.tap()
        } else {
            let button = app.buttons["go-anywhere"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 12), "no Go anywhere button over the sidebar")
            button.tap()
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText("studio")
        let b = app.buttons["go-p-studio"].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), "the box doesn't list Studio")
        b.tap()
    }

    private func shot(_ name: String) {
        let full: String = (phone ? "phone-studioset-" : "studioset-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    private func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }

    /// Up the page until it is in sight, clear of a bar at the foot (what is far down isn't made yet).
    @discardableResult private func reach(_ e: XCUIElement, _ why: String) -> XCUIElement {
        let window: CGRect = app.windows.firstMatch.frame
        for _ in 0..<14 {
            if e.exists && e.isHittable && e.frame.maxY < window.maxY - 150 { return e }
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: phone ? 0.97 : 0.72, dy: 0.7))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: phone ? 0.97 : 0.72, dy: 0.4)))
        }
        XCTAssertTrue(e.exists, why)
        return e
    }

    private func open(_ id: String) {
        let tile = button("studio-set-\(id)")
        XCTAssertTrue(tile.waitForExistence(timeout: 12), "\(id) isn't on Studio's page")
        reach(tile, "\(id) can't be reached").tap()
    }

    func testAStoryboardHeSaysYesTo() {
        start()
        let tile = button("studio-set-stide")
        XCTAssertTrue(tile.waitForExistence(timeout: 12), "the launch film isn't on Studio's page")
        XCTAssertTrue(tile.label.contains("Storyboard waiting for your yes"), "its tile doesn't say what waits: \(tile.label)")
        sleep(2)
        shot("1-page")
        tile.tap()
        let make = button("studio-make")
        XCTAssertTrue(make.waitForExistence(timeout: 12), "a draft has no Make the film")
        sleep(2)
        shot("2-storyboard")
        make.tap()
        XCTAssertTrue(make.waitForNonExistence(timeout: 8), "his yes isn't kept")
        let back = app.buttons["Take back"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 8), "his yes can't be taken back")
        shot("3-said-yes")
        back.tap()
        XCTAssertTrue(make.waitForExistence(timeout: 8), "taken back, the button isn't there again")

        let sea = button("studio-way-open-sea")
        reach(sea, "the ways to pick between aren't shown")
        XCTAssertTrue(sea.isSelected, "the way chosen isn't marked")
        let other = button("studio-way-open-phone")
        other.tap()
        XCTAssertTrue(app.staticTexts["Tides, now"].firstMatch.waitForExistence(timeout: 8), "the way he picked isn't shown on the beat")
        XCTAssertTrue(other.isSelected, "his pick isn't marked")
        reach(button("studio-tell-beat:open"), "no note for Claude on a beat").tap()
        // (a field over several lines is a text view to the test)
        let box = app.descendants(matching: .any)["studio-tell-box-beat:open"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 8), "the note's box didn't open")
        box.tap()
        box.typeText("Hold it a little longer")
        button("studio-tell-send-beat:open").tap()
        XCTAssertTrue(app.staticTexts["Hold it a little longer"].firstMatch.waitForExistence(timeout: 8), "the note isn't shown")
        sleep(1)
        shot("4-pick-and-note")
    }

    func testALaunchThatIsMadeInDark() {
        start(dark: true)
        open("stidemade")
        XCTAssertTrue(button("studio-piece-story").waitForExistence(timeout: 12), "the film isn't shown")
        XCTAssertFalse(button("studio-make").exists, "a made film still asks for his yes")
        sleep(2)
        shot("5-made-dark")
        button("studio-size-square").tap()
        let square = button("studio-piece-square")
        XCTAssertTrue(square.waitForExistence(timeout: 8), "the other size isn't shown")
        XCTAssertTrue(square.label.contains("on its way"), "a film that isn't here yet doesn't say so: \(square.label)")
        button("studio-size-wide").tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Made before the last changes")).firstMatch.waitForExistence(timeout: 8), "an old film doesn't say so")
        let store = button("studio-piece-store1")
        reach(store, "no store pictures").tap()
        let close = button("studio-large-close")
        XCTAssertTrue(close.waitForExistence(timeout: 8), "a store picture doesn't open large")
        sleep(1)
        shot("6-large")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 8))
        shot("7-store-pictures-dark")
        let copy = button("studio-copy-words-0")
        reach(copy, "no words to copy").tap()
        XCTAssertTrue(app.buttons["Copied"].firstMatch.waitForExistence(timeout: 3), "Copy doesn't say it has")
        shot("8-words-dark")
    }

    func testAnAd() {
        start()
        open("sleaf")
        XCTAssertTrue(button("studio-ad-size-tin-story").waitForExistence(timeout: 12), "the ad has no sizes")
        XCTAssertTrue(button("studio-piece-tin-story-film").exists, "the size with a film doesn't show the film")
        sleep(2)
        shot("9-ad")
        button("studio-ad-size-tin-square").tap()
        XCTAssertTrue(button("studio-piece-tin-square-pic").waitForExistence(timeout: 8), "a size without a film doesn't show its picture")
        let good = button("studio-ad-good-tin")
        reach(good, "no Good").tap()
        XCTAssertTrue(app.staticTexts["studio-ad-waits-tin"].firstMatch.waitForExistence(timeout: 8), "his Good doesn't wait for the laptop")
        XCTAssertTrue(good.isSelected, "Good isn't marked")
        reach(button("studio-ad-edit-tin"), "its words can't be changed").tap()
        let box = app.descendants(matching: .any)["studio-ad-box-headline-tin"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 8), "the words' boxes didn't open")
        box.tap()
        box.typeText(" now")
        reach(button("studio-ad-save-tin"), "no Save").tap()
        let said = app.staticTexts.matching(NSPredicate(format: "label == %@", "Headline, waiting for your laptop")).firstMatch
        XCTAssertTrue(said.waitForExistence(timeout: 8), "the changed words don't wait for the laptop")
        shot("10-ad-words")
    }

    func testAskingForANewOne() {
        start(sets: false)
        XCTAssertTrue(app.descendants(matching: .any)["studio-sets-empty"].firstMatch.waitForExistence(timeout: 12), "an empty part doesn't say how one gets here")
        button("studio-new").tap()
        let link = app.textFields["studio-ask-link"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 8), "New didn't open")
        let send = button("studio-ask-send")
        XCTAssertFalse(send.isEnabled, "it can be asked for without a link")
        link.tap()
        link.typeText("tide.example")
        XCTAssertTrue(send.isEnabled, "a link isn't taken")
        sleep(1)
        shot("11-new")
        let keys = app.keyboards.firstMatch
        XCTAssertTrue(keys.exists, "no keyboard to check the button against")
        XCTAssertLessThanOrEqual(send.frame.maxY, keys.frame.minY + 1, "the keyboard covers the button that sends it")
        send.tap()
        let state = app.staticTexts["studio-ask-state"].firstMatch
        XCTAssertTrue(state.waitForExistence(timeout: 8), "what he asked for isn't shown")
        XCTAssertEqual(state.label, "Waiting for your laptop")
        shot("12-asked")
        button("studio-ask-back").tap()
        XCTAssertTrue(state.waitForNonExistence(timeout: 8), "it can't be taken back")
    }
}

class StudioSetPhoneTests: StudioSetTests {
    override class var forPhone: Bool { true }
}

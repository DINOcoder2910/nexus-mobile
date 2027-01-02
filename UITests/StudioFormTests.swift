// covers: Sources/Studio/{StudioForms,StudioFormView,StudioFormFill,StudioView,StudioSetView}.swift, Sources/Common/TestHooks+Studio.swift, NC/StudioForm.swift, NC/StudioFormCore.swift, Resources/Tools/form-fill.html, UITests/StudioForm/*, Packages/NexusCore/Sources/NexusCore/Resources/formcore.js
import XCTest
import UIKit

/// Studio's forms (Dec 26 2026): their cards with the new answers, a form's results and one person's answers, its link with the QR code
/// (alone on the screen too), filling a form in and handing it on, a form not shared yet, one with no answers and one whose answers can't
/// be read. -NexusTestStudioForms (TestHooks+Studio.swift) puts them there from this bundle. Screenshots are "studioform-…" (iPad) and
/// "phone-studioform-…" (iPhone).
class StudioFormPadTests: XCTestCase {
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

    private func start(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestStudio", "none", "-NexusTestStudioForms", Bundle(for: StudioFormPadTests.self).bundlePath] + more
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            if tab.waitForExistence(timeout: 8) { tab.tap(); usleep(400_000); tab.tap() }
            let row = button("launch-search")
            XCTAssertTrue(row.waitForExistence(timeout: 8), "no Find on Go")
            row.tap()
        } else {
            let go = button("go-anywhere")
            XCTAssertTrue(go.waitForExistence(timeout: 12), "no Go anywhere button over the sidebar")
            go.tap()
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText("studio")
        let b = button("go-p-studio")
        XCTAssertTrue(b.waitForExistence(timeout: 8), "the box doesn't list Studio")
        b.tap()
    }

    private func shot(_ name: String) {
        let full: String = (phone ? "phone-studioform-" : "studioform-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    private func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Up the page until it is in sight, clear of a bar at the foot (what is far down isn't made yet).
    @discardableResult private func reach(_ e: XCUIElement, _ why: String) -> XCUIElement {
        let window: CGRect = app.windows.firstMatch.frame
        for _ in 0..<16 {
            if e.exists && e.isHittable && e.frame.maxY < window.maxY - 110 && e.frame.minY > 100 { return e }
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: phone ? 0.97 : 0.72, dy: 0.7))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: phone ? 0.97 : 0.72, dy: 0.4)))
        }
        XCTAssertTrue(e.exists, why)
        return e
    }

    private func open(_ folder: String) -> XCUIElement {
        let tile = button("studio-form-\(folder)")
        // (a lazy grid's tiles are in the tree only once scrolled to: reach looks for it)
        _ = tile.waitForExistence(timeout: 6)
        return reach(tile, "\(folder) can't be reached")
    }

    private func back() { app.navigationBars.buttons.firstMatch.tap() }

    func testAnswersAndLink() {
        start()
        let tile = open("f-club")
        XCTAssertTrue(tile.label.contains("8 answers") && tile.label.contains("4 new answers"), "its card says: \(tile.label)")
        sleep(1)
        shot("1-page")
        tile.tap()
        XCTAssertTrue(any("form-count").waitForExistence(timeout: 12), "no count of answers")
        XCTAssertTrue(any("form-count").label.contains("8"), any("form-count").label)
        XCTAssertTrue(any("form-link-line").label.contains("while Nexus is open on your laptop"), any("form-link-line").label)
        sleep(1)
        shot("2-answers")
        reach(any("form-card-want"), "no result of the second question")
        shot("3-results")
        for _ in 0..<8 where !button("form-link").isHittable { app.swipeDown() }

        app.buttons["One by one"].firstMatch.tap()
        let one = button("form-person-link7")
        XCTAssertTrue(one.waitForExistence(timeout: 8), "the newest answer isn't listed")
        reach(one, "the newest answer can't be reached").tap()
        XCTAssertTrue(any("form-person").waitForExistence(timeout: 8), "one person's answers didn't open")
        XCTAssertTrue(app.staticTexts["Thursdays clash with choir"].firstMatch.waitForExistence(timeout: 5), "what they wrote isn't there")
        shot("4-one-person")
        button("form-older").tap()
        XCTAssertTrue(app.staticTexts["Thursdays clash with choir"].firstMatch.waitForNonExistence(timeout: 5), "Older stays on the same person")
        button("form-person-done").tap()

        for _ in 0..<8 where !button("form-link").isHittable { app.swipeDown() }
        button("form-link").tap()
        let code = button("form-qr")
        XCTAssertTrue(code.waitForExistence(timeout: 8), "no QR code")
        XCTAssertTrue(button("form-share").exists, "no Share")
        XCTAssertEqual(any("form-link-on").label, "Taking answers")
        shot("5-link")
        button("form-copy").tap()
        XCTAssertTrue(app.buttons["Copied"].firstMatch.waitForExistence(timeout: 5), "Copy says nothing")
        code.tap()
        XCTAssertTrue(button("form-qr-close").waitForExistence(timeout: 8), "the code doesn't fill the screen")
        sleep(1)
        shot("6-code")
        button("form-qr-close").tap()
        XCTAssertTrue(button("form-link-done").waitForExistence(timeout: 8))
        button("form-link-done").tap()

        // looked at, they are not new any more
        back()
        let again = open("f-club")
        XCTAssertFalse(again.label.contains("new answer"), "still new after he looked: \(again.label)")
    }

    func testFillItIn() {
        start()
        open("f-quiz").tap()
        XCTAssertTrue(button("form-fill").waitForExistence(timeout: 12), "no Fill it in")
        XCTAssertTrue(any("form-link-line").label.contains("Not shared yet"), any("form-link-line").label)
        shot("7-quiz")
        button("form-link").tap()
        XCTAssertTrue(any("form-not-shared").waitForExistence(timeout: 8), "a form without a link doesn't say so")
        button("form-link-done").tap()
        button("form-fill").tap()
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout: 20), "the form's page didn't open")
        XCTAssertTrue(web.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Circuits'")).firstMatch.waitForExistence(timeout: 20), "the form isn't in it")
        XCTAssertEqual(any("form-fill-count").label, "3 answers so far")
        sleep(1)
        shot("8-fill")
        let half = web.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'half the resistance'")).firstMatch
        XCTAssertTrue(half.waitForExistence(timeout: 8), "no answers to choose from")
        half.tap()
        // half done, Done asks first
        button("form-fill-done").tap()
        let stay = app.alerts.buttons["Go on with it"].firstMatch
        XCTAssertTrue(stay.waitForExistence(timeout: 8), "it lets go of what was filled in without a word")
        shot("9-unfinished")
        stay.tap()
        let send = web.buttons.matching(NSPredicate(format: "label == 'Send'")).firstMatch
        reach(send, "no Send at the end").tap()
        let next = web.buttons.matching(NSPredicate(format: "label == 'Next person'")).firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 12), "no end, or nothing to hand it on with")
        XCTAssertTrue(app.staticTexts["4 answers so far"].firstMatch.waitForExistence(timeout: 8), "the answer isn't kept: \(any("form-fill-count").label)")
        shot("10-thanks")
        next.tap()
        XCTAssertTrue(send.waitForExistence(timeout: 12), "the next person gets no form")
        button("form-fill-done").tap()
        XCTAssertTrue(button("form-fill").waitForExistence(timeout: 8), "Done doesn't go back when nothing is filled in")
        XCTAssertTrue(any("form-count").label.contains("4"), any("form-count").label)
    }

    func testNoneAndBrokenInDark() {
        start(["-NexusTestDark"])
        open("f-none").tap()
        XCTAssertTrue(any("form-none").waitForExistence(timeout: 12), "no words for a form nobody answered")
        XCTAssertTrue(button("form-fill").exists)
        shot("11-none-dark")
        back()
        let broken = open("f-half")
        XCTAssertTrue(broken.label.contains("can’t be read"), broken.label)
        broken.tap()
        XCTAssertTrue(any("form-answers-broken").waitForExistence(timeout: 12), "a broken file isn't said")
        XCTAssertFalse(button("form-fill").exists, "it takes answers for a form whose answers can't be read")
        back()
        open("f-club").tap()
        XCTAssertTrue(any("form-count").waitForExistence(timeout: 12))
        shot("12-answers-dark")
    }

    func testLargeText() {
        start(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        open("f-club").tap()
        XCTAssertTrue(any("form-count").waitForExistence(timeout: 12))
        shot("13-large-text")
        reach(any("form-card-come"), "no results at large text")
        shot("14-large-results")
    }
}

final class StudioFormPhoneTests: StudioFormPadTests {
    override class var forPhone: Bool { true }
}

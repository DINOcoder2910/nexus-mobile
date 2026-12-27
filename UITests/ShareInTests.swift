// covers: Sources/Intents/ShareInSheet.swift, Sources/Intents/ShareIntent.swift, Sources/Intents/ShareSettings.swift
import XCTest
import UIKit

/// Share to Nexus (Dec 10 2026): as if the Share Sheet's Shortcut had handed over a photo and a Safari link (-NexusTestShareIn,
/// Sources/Common/TestHooks.swift), Nexus opens on them and asks where they go: Capture (the one Capture box with the photo and the
/// link, for a note), a notebook (boards), or a place (a class's files and tasks). iPad here, iPhone in ShareInPhoneTests below;
/// screenshots "share-…" / "phone-share-…" in the ui-check log.
class ShareInTests: XCTestCase {
    var app = XCUIApplication()
    class var forPhone: Bool { false }
    var device: String { Self.forPhone ? "phone-" : "" }

    override func setUpWithError() throws {
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = Self.forPhone ? .portrait : .landscapeLeft
    }

    func open() {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestShareIn", "-NexusClaudeDemo"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 8) { sample.tap() }
        XCTAssertTrue(el("share-item").waitForExistence(timeout: 15), "Share to Nexus didn't open on what was shared")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func shot(_ name: String) {
        let full = device + "share-" + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func testShareToNexus() {
        // what was shared, and the three ways on
        open()
        XCTAssertGreaterThanOrEqual(app.descendants(matching: .any).matching(identifier: "share-item").count, 2, "not both shared things listed")
        XCTAssertTrue(el("share-capture").exists, "no Capture")
        XCTAssertTrue(el("share-notebook").exists, "no Add to a notebook")
        // (under the other ways on, which fill the sheet: a row below the foot isn't there until scrolled to)
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)), to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        for _ in 0..<5 where !(el("share-place").exists && el("share-place").isHittable) { from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.1) }
        XCTAssertTrue(el("share-place").exists, "no Put it in a place")
        shot("1-choices")

        // a place: the photo into a class's files, the link one of its tasks
        el("share-place").tap()
        XCTAssertTrue(el("share-place-drop").waitForExistence(timeout: 5), "no Drop in the places")
        let place = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'share-place-' AND identifier != 'share-place-drop'")).firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 5), "no class or project to put it in")
        shot("2-places")
        place.tap()
        // (the id lands on the List row, whose label is its state, "Selected": the result's words are read as a static text)
        XCTAssertTrue(el("share-done").waitForExistence(timeout: 8), "putting it in a place said nothing")
        let put = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Put ")).firstMatch
        XCTAssertTrue(put.waitForExistence(timeout: 5), "the place didn't take it")
        shot("3-put-in-place")

        // a notebook: the photo becomes a board
        open()
        el("share-notebook").tap()
        let nb = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'share-nb-'")).firstMatch
        XCTAssertTrue(nb.waitForExistence(timeout: 5), "no notebook to pick")
        shot("4-notebooks")
        nb.tap()
        XCTAssertTrue(el("share-done").waitForExistence(timeout: 8), "adding to a notebook said nothing")
        let saved = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Saved")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5), "no board was made")

        // Capture: the one Capture box, with the photo and the link, for a note
        open()
        el("share-capture").tap()
        let field = el("capture-field")
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Capture didn't open the Capture box")
        XCTAssertTrue(el("capture-photo").waitForExistence(timeout: 5), "the Capture box has no photo")
        XCTAssertTrue((field.value as? String ?? "").contains("example.com"), "the Capture box doesn't start from the link")
        field.tap()
        field.typeText("for the redox revision")
        shot("5-capture-with-note")
    }
}

final class ShareInPhoneTests: ShareInTests {
    override class var forPhone: Bool { true }
}

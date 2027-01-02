// covers: Sources/DryRun/*.swift, NC/DryRun.swift, Sources/Workshop/BuildPage.swift, Resources/Tools/dryrun.html
import XCTest

/// Dry run on the iPad: a build with an empty bench, the engine's own example put on it, the finding, its fix tried and kept, a wire pulled
/// off, and everything that could go wrong. `-NexusTestDryRun` writes the made-up build. Screenshots are "dryrun-…" and "phone-dryrun-…"
/// (DryRunPhoneTests).
class DryRunPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestDryRun", "-NexusTestSlowToast", "-NexusTestDark"]
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-dryrun-" : "dryrun-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// taps it once it is there, moved up to where a finger reaches it
    func press(_ id: String, _ what: String, wait: TimeInterval = 15) {
        let e = el(id)
        _ = e.waitForExistence(timeout: wait)
        for _ in 0..<10 where !e.exists || !e.isHittable {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: phone ? 0.5 : 0.85, dy: 0.85))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -140)))
            usleep(400_000)
        }
        XCTAssertTrue(e.exists && e.isHittable, "no \(what)")
        e.tap()
    }

    /// to the build's Dry run, and the example on its bench
    func open(example: Bool = true) {
        app.open(URL(string: "nexus://workshop")!)
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workshop-card-' AND label BEGINSWITH 'Wake-up shaker'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 30), "the build's card")
        for _ in 0..<8 where !card.isHittable { app.swipeUp(velocity: .slow) }
        card.tap()
        press("build-dry", "the way in on the build's page", wait: 30)
        XCTAssertTrue(el("dry-example-weak").waitForExistence(timeout: 30), "the examples")
        guard example else { return }
        press("dry-example-weak", "the example with the weak battery")
        XCTAssertTrue(el("dry-title").waitForExistence(timeout: 30), "what the run came to")
    }

    func testNoBenchYet() {
        open(example: false)
        shot("empty")
    }

    func testTheRestartAndItsFix() {
        open()
        XCTAssertTrue(el("dry-title").label.contains("motor"), "the finding: \(el("dry-title").label)")
        XCTAssertTrue(el("dry-line").exists, "the run over time")
        shot("restart")
        press("dry-show-line", "Show the line")
        XCTAssertTrue(el("dry-code-lit").waitForExistence(timeout: 8), "the line lit")
        shot("line")
        press("dry-code-done", "Done")
        press("dry-fix", "Try that fix")
        XCTAssertTrue(app.staticTexts["That mends it"].waitForExistence(timeout: 15), "the fix mends it")
        shot("fixed")
        press("dry-keep", "Keep")
        XCTAssertTrue(el("dry-trial").waitForNonExistence(timeout: 15), "kept, nothing is being tried")
        XCTAssertFalse(app.staticTexts["That mends it"].exists)
    }

    func testAWirePulledAndWhatCouldGoWrong() {
        open()
        press("dry-wrong-go", "Try them all")
        let row = el("dry-wrong-row")
        XCTAssertTrue(row.waitForExistence(timeout: 40), "what stops it")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'stop it'")).firstMatch.waitForExistence(timeout: 60), "how many stop it")
        shot("wrong")
        let wire = app.buttons.matching(NSPredicate(format: "identifier == 'dry-wrong-row' AND label CONTAINS 'comes off'")).firstMatch
        XCTAssertTrue(wire.waitForExistence(timeout: 5), "a wire that stops it")
        wire.tap()
        XCTAssertTrue(el("dry-mend").waitForExistence(timeout: 15), "the wire is off")
        for _ in 0..<8 where !el("dry-mend").isHittable { app.coordinate(withNormalizedOffset: CGVector(dx: phone ? 0.5 : 0.85, dy: 0.6)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: phone ? 0.5 : 0.85, dy: 0.95))) }
        shot("wire")
        press("dry-mend", "Mend it")
        XCTAssertTrue(el("dry-mend").waitForNonExistence(timeout: 15), "mended")
    }
}

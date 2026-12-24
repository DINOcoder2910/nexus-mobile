// covers: Sources/Screens/{WhatsNewView,G14PartsRows}.swift, Sources/Common/TestHooks+G14Parts.swift, NC/G14Parts.swift
import XCTest

/// The G14 in What's new › What you're on (Dec 24 2026): each part's version, Update and Update all, a try that failed and came back,
/// the Update by itself switch, and everything current. -NexusTestG14PartsMixed / -NexusTestG14PartsCurrent write what the G14 says
/// (TestHooks+G14Parts). The screenshots ("g14parts-pad-…") are the preview; the iPhone's are G14UpdatesPhoneTests.
class G14UpdatesTests: XCTestCase {
    let app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// opens What's new from its row, with the G14's word there
    func open(_ state: String, _ more: [String] = []) {
        app.terminate()
        app.launchArguments = ["-NexusTestWhatsNew", "-NexusTestG14Parts\(state)"] + more
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        if UIDevice.current.userInterfaceIdiom == .phone {
            let go = app.tabBars.buttons["Go"].firstMatch
            XCTAssertTrue(go.waitForExistence(timeout: 30), "no Go tab")
            sleep(1)
            go.tap()
        }
        let row = el("whatsnew-row")
        XCTAssertTrue(row.waitForExistence(timeout: 30), "no What's new row after an update")
        row.tap()
        XCTAssertTrue(el("whatsnew-on-me").waitForExistence(timeout: 10), "What's new didn't open")
    }

    /// drags the page up, from the middle of its list, until `id` is well on screen
    @discardableResult
    func show(_ id: String) -> XCUIElement {
        let bar = app.navigationBars["What's new"].firstMatch, e = el(id)
        for _ in 0..<14 {
            let top = bar.frame.maxY
            if e.exists, e.frame.minY >= top, e.frame.minY < top + 380 { return e }
            let from = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1)).withOffset(CGVector(dx: 0, dy: 380))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -180)))
        }
        XCTAssertTrue(e.exists && e.isHittable, "\(id) can't be reached on What's new")
        return e
    }

    /// `id` says `words` (within a few seconds)
    func says(_ id: String, _ words: String) {
        let e = app.descendants(matching: .any).matching(identifier: id).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: 8), "\(id) doesn't say “\(words)”: \(el(id).exists ? el(id).label : "not there")")
    }

    func mixed(_ prefix: String) {
        open("Mixed")
        show("g14parts-head")
        says("g14parts-head", "Updating the Claude connector…")
        says("g14parts-head", "Search by meaning couldn’t update: the old version is back and works · 3 updates ready · 1 version not known yet")
        XCTAssertTrue(el("g14parts-all").exists, "no Update all with three ready")
        shot(prefix + "mixed")

        // by itself unless he turns it off; the words under the parts say what that means
        show("g14parts-auto")
        let auto = app.switches["g14parts-auto"].firstMatch
        XCTAssertEqual(auto.value as? String, "1", "Update by itself isn't on without a file")
        flip(auto, to: "0")
        flip(auto, to: "1")

        show("g14part-hub")
        says("g14part-says-hub", "4 changes newer, ")
        show("g14part-says-connector")
        says("g14part-says-connector", "Building the new version…")
        XCTAssertFalse(el("g14part-update-connector").exists, "a button while it updates")
        show("g14part-update-search")
        says("g14part-says-search", "Couldn’t update: it didn’t answer within a minute.")
        XCTAssertEqual(el("g14part-update-search").label, "Try again: Search by meaning")
        shot(prefix + "mixed-parts")

        // Update: asked for, the button gone, and when it goes in
        el("g14part-update-search").tap()
        says("g14part-says-search", "Asked for.")
        show("g14part-update-nexus").tap()
        says("g14part-says-nexus", "Asked for. Goes in the next time Nexus is closed on the G14.")
        XCTAssertFalse(el("g14part-update-nexus").exists, "still a button once asked for")
        shot(prefix + "asked")

        show("g14part-keepalive")
        says("g14part-keepalive", "Not known")
        show("g14part-says-queue")
        says("g14part-says-queue", "Updates itself")
        XCTAssertFalse(el("g14part-update-queue").exists, "a button on what updates itself")
        shot(prefix + "mixed-end")
    }

    func flip(_ toggle: XCUIElement, to value: String) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -30, dy: 0)).tap()
        expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: toggle)
        waitForExpectations(timeout: 8)
    }

    func current(_ prefix: String) {
        open("Current")
        show("g14parts-head")
        says("g14parts-head", "Everything is up to date")
        XCTAssertFalse(el("g14parts-all").exists, "Update all with nothing newer")
        show("g14part-hub")
        says("g14part-hub", "3e35d70")
        XCTAssertFalse(el("g14part-update-hub").exists, "an Update with nothing newer")
        shot(prefix + "current")
    }

    /// the mixed state once more, only for its picture
    func look(_ name: String, _ args: [String]) {
        open("Mixed", args)
        show("g14parts-head")
        show("g14part-hub")
        shot(name)
    }

    func testG14UpdatesPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        mixed("g14parts-pad-")
        current("g14parts-pad-")
        look("g14parts-pad-dark", ["-NexusTestDark"])
    }
}

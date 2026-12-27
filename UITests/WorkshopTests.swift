// covers: Sources/Workshop/*.swift, Sources/Common/ModelView.swift, NC/Workshop.swift, Sources/Screens/ProjectPart.swift
import XCTest

/// The Workshop on the iPad: the front's card, a build's 3D model with its parts in Where it stands, a part marked ready, a step opened,
/// the print files and the log. `-NexusTestWorkshop` writes a made-up build ("Desk crank"). Screenshots are "workshop-…" (iPad) and
/// "phone-workshop-…" (iPhone, WorkshopPhoneTests).
class WorkshopTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestWorkshop", "-NexusTestSlowToast"] + (name.contains("testPhotosInTheLog") ? ["-NexusTestLogPhoto"] : [])
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-workshop-" : "workshop-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// taps a control once it is there and stopped moving
    func press(_ id: String, _ what: String) {
        let e = el(id)
        XCTAssertTrue(e.waitForExistence(timeout: 12), "no \(what)")
        for _ in 0..<10 where !e.isHittable { usleep(300_000) }
        e.tap()
    }

    /// a control in the strip under the model: on the iPhone the strip is wider than the screen, so it is dragged along until the control is on it
    func bringIn(_ id: String) {
        let e = el(id)
        guard e.waitForExistence(timeout: 12) else { return }
        for _ in 0..<4 where e.frame.maxX > app.frame.maxX - 8 {
            let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width * 0.95, dy: e.frame.midY))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: -app.frame.width * 0.6, dy: 0)))
            usleep(600_000)
        }
    }

    /// Go anywhere, as PrinterTests does: the iPhone's Find on Go, the iPad's button over the sidebar
    func openWorkshop() {
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 30), "no Go tab")
            tab.tap(); usleep(400_000); tab.tap()
            press("launch-search", "Find on Go")
        } else {
            let b = app.buttons["go-anywhere"].firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: 30), "no Go anywhere button over the sidebar")
            b.tap()
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the box didn't open")
        field.tap()
        field.typeText("workshop")
        press("go-p-workshop", "Workshop in the box")
        XCTAssertTrue(el("workshop-lede").waitForExistence(timeout: 20), "the Workshop's front")
    }

    func card() -> XCUIElement { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workshop-card-'")).firstMatch }

    func testABuildItsPartsAndSteps() {
        openWorkshop()
        XCTAssertTrue(card().waitForExistence(timeout: 10), "the build's card")
        XCTAssertTrue(card().label.contains("1 of 5 parts ready"), "how far it is: \(card().label)")
        card().tap()
        XCTAssertTrue(el("model-stage").waitForExistence(timeout: 30), "the 3D model")
        XCTAssertTrue(el("build-sum").waitForExistence(timeout: 10), "what is still needed")
        XCTAssertFalse(el("problem").exists, "a problem is shown: \(el("problem").label)")
        sleep(2)
        shot("build")

        // where it stands: the model in the colours of what is ready
        press("build-stands", "Where it stands")
        XCTAssertTrue(el("build-legend").waitForExistence(timeout: 5), "what the colours mean")
        sleep(1)
        shot("stands")
        press("build-stands", "Where it stands")

        // a part picked in the list: its card, its newest file, one more ready
        press("part-row-Wheel", "the wheel's row")
        XCTAssertTrue(el("part-card").waitForExistence(timeout: 5), "the picked part's card")
        XCTAssertEqual(app.buttons["part-file"].firstMatch.label, "Wheel_v2.stl", "the newest version is the one to print")
        sleep(1)
        shot("part")
        press("part-more", "One more ready")
        let ready = app.staticTexts["part-ready"].firstMatch
        let now = NSPredicate(format: "label == '1 of 1'")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: now, evaluatedWith: ready)], timeout: 15), .completed, "the wheel is ready: \(ready.label)")
        XCTAssertTrue(el("toast-undo-action").waitForExistence(timeout: 5), "the change can be undone")
        press("part-close", "the card's close")

        // the steps: one opened shows what to do and only its parts
        app.buttons["Steps"].firstMatch.tap()
        press("step-row-s2", "the second step")
        XCTAssertTrue(app.staticTexts["The flat side faces out. It should spin freely before you go on."].firstMatch.waitForExistence(timeout: 5), "what the step says")
        sleep(1)
        shot("step")

        app.buttons["Print files"].firstMatch.tap()
        XCTAssertTrue(el("print-row-Crank").waitForExistence(timeout: 5), "the crank arm's print file")
        shot("prints")

        app.buttons["Log"].firstMatch.tap()
        XCTAssertTrue(el("build-log-box").waitForExistence(timeout: 5), "a line to log")

        // back on the front the build has its picture
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(card().waitForExistence(timeout: 10), "back on the front")
        XCTAssertTrue(card().label.contains("2 of 5 parts ready"), "the front counts the wheel: \(card().label)")
        sleep(1)
        shot("front")
    }

    /// a photo on a one-line entry: small on its row and in the strip over time, whole when pressed; where a part is bought; and the
    /// parts' cost on the project's own page
    func testPhotosInTheLog() {
        openWorkshop()
        XCTAssertTrue(card().waitForExistence(timeout: 10), "the build's card")
        card().tap()
        XCTAssertTrue(el("model-stage").waitForExistence(timeout: 30), "the 3D model")
        press("part-row-bearing", "the bearing's row")
        XCTAssertTrue(el("part-card").waitForExistence(timeout: 5), "the picked part's card")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Corner Hardware'")).firstMatch.waitForExistence(timeout: 5), "where it is bought")
        shot("supplier")
        press("part-close", "the card's close")

        app.buttons["Log"].firstMatch.tap()
        XCTAssertTrue(el("log-photo-waiting").waitForExistence(timeout: 10), "the photo beside the line")
        XCTAssertTrue(el("log-photo-add").exists, "the camera button")
        let strip = app.buttons.matching(identifier: "log-strip-photo")
        XCTAssertTrue(strip.firstMatch.waitForExistence(timeout: 10), "the photos over time")
        XCTAssertEqual(strip.count, 2)
        shot("log-waiting")
        let box = el("build-log-box")
        box.tap()
        box.typeText("Wheel fitted")
        press("build-log-save", "Log it")
        XCTAssertTrue(el("toast-undo-log").waitForExistence(timeout: 30), "logged, with Undo")
        XCTAssertFalse(el("log-photo-waiting").exists, "it no longer waits")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: NSPredicate(format: "count == 3"), evaluatedWith: strip)], timeout: 20), .completed, "the new photo joins the strip")
        shot("log-photos")
        XCTAssertLessThan(orange(), 0.015, "the wheel is small on the page")
        strip.element(boundBy: 2).tap()
        // Quick Look's bar and Done are in its own process, out of XCTest's reach (docs/ci-lessons.md, Nov 22): the screen itself says
        // that the photo fills it, and a swipe down closes it
        for _ in 0..<15 where orange() < 0.02 { sleep(1) }
        XCTAssertGreaterThan(orange(), 0.02, "the photo full size")
        shot("photo-full")
        app.swipeDown(velocity: .fast)
        for _ in 0..<10 where orange() > 0.015 { sleep(1) }
        XCTAssertLessThan(orange(), 0.015, "back on the page")
        XCTAssertTrue(strip.firstMatch.isHittable, "the strip is there again")
    }

    /// how much of the screen is the orange of the photographed wheel (0 to 1)
    private func orange() -> Double {
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return 0 }
        let w = 200, h = 200
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var n = 0
        for i in stride(from: 0, to: px.count, by: 4) where px[i] > 200 && px[i + 1] > 90 && px[i + 1] < 165 && px[i + 2] < 100 { n += 1 }
        return Double(n) / Double(w * h)
    }

    /// a part he asked to have changed: Claude's version beside the old one, kept with Undo; and a new one asked for
    func testAChangedPartBeforeAndAfter() {
        openWorkshop()
        XCTAssertTrue(card().waitForExistence(timeout: 10), "the build's card")
        XCTAssertTrue(card().label.contains("A changed part to look at"), "the front says one waits: \(card().label)")
        card().tap()
        XCTAssertTrue(el("model-stage").waitForExistence(timeout: 30), "the 3D model")
        press("change-row-c1", "the change in the list")
        XCTAssertTrue(el("change-keep").waitForExistence(timeout: 10), "Keep it")
        XCTAssertTrue(app.buttons["Both"].firstMatch.waitForExistence(timeout: 20), "the two shapes")
        sleep(1)
        shot("change-both")
        app.buttons["Before"].firstMatch.tap()
        sleep(1)
        shot("change-before")
        press("change-keep", "Keep it")
        XCTAssertTrue(el("toast-undo-action").waitForExistence(timeout: 15), "kept, with Undo")
        XCTAssertFalse(el("change-row-c1").exists, "it no longer waits")
        press("part-row-Crank", "the crank arm's row")
        XCTAssertTrue(app.buttons["part-change"].firstMatch.waitForExistence(timeout: 5), "its before and after stay on the part")
        press("part-ask", "Change it")
        let words = app.descendants(matching: .any)["change-words"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 5), "a box for what should change")
        words.tap()
        words.typeText("Round the end")
        shot("change-ask")
        press("change-save", "Ask for it")
        XCTAssertTrue(el("change-row-c2").waitForExistence(timeout: 15), "it is on the list")
    }

    /// the model taken apart, moved by its joint, and a part tapped off the list added to it
    func testTheModelMovesAndAPartIsAdded() {
        openWorkshop()
        XCTAssertTrue(card().waitForExistence(timeout: 10), "the build's card")
        card().tap()
        XCTAssertTrue(el("model-stage").waitForExistence(timeout: 30), "the 3D model")
        bringIn("build-move")
        press("build-move", "Move it")
        let handle = app.sliders["build-joint-Handle"].firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 5), "the crank's slider: its joints file wasn't read")
        handle.adjust(toNormalizedSliderPosition: 0.3)
        app.sliders["build-apart"].firstMatch.adjust(toNormalizedSliderPosition: 0.6)
        sleep(1)
        shot("moved")
        press("build-add-part", "Add a part")
        let name = app.textFields["part-f-name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5), "the part's form")
        name.tap()
        name.typeText("Rubber feet")
        shot("form")
        app.buttons["part-save"].firstMatch.tap()
        XCTAssertTrue(el("toast-undo-action").waitForExistence(timeout: 15), "the part was added, with Undo")
    }
}

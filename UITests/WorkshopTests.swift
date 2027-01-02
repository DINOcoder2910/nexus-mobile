// covers: Sources/Workshop/*.swift, Sources/Common/ModelView.swift, NC/Workshop.swift, Sources/Screens/{ProjectPart,ProjectPage}.swift, Sources/Printer/PrinterPart.swift, Sources/Printer/PrintQueueList.swift, NC/Printer.swift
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

    /// a tool on the model: a word where there is room, else a row of the menu that holds the three
    func tool(_ id: String, _ words: String) {
        XCTAssertTrue(el("build-wide").waitForExistence(timeout: 12), "the model's tools")
        if app.buttons[id].firstMatch.exists { press(id, words); return }
        press("build-tools", "the menu of the model's tools")
        let row = app.buttons[words].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "no \(words) in the menu")
        row.tap()
        usleep(500_000)
    }

    /// a row of the list beside the model (under it on the iPhone, where few rows show at once): the list is moved up to it
    func row(_ id: String, _ what: String) {
        let e = el(id)
        _ = e.waitForExistence(timeout: phone ? 3 : 12)
        for _ in 0..<8 where !e.exists || !e.isHittable {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: phone ? 0.5 : 0.85, dy: 0.8))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -120)))
            usleep(500_000)
        }
        press(id, what)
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
        XCTAssertTrue(el("workshop-front").waitForExistence(timeout: 20), "the Workshop's front")
    }

    func card() -> XCUIElement { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workshop-card-' AND label BEGINSWITH 'Desk crank'")).firstMatch }

    func testABuildItsPartsAndSteps() {
        openWorkshop()
        XCTAssertTrue(card().waitForExistence(timeout: 10), "the build's card")
        XCTAssertTrue(card().label.contains("1 of 5 parts ready"), "how far it is: \(card().label)")
        card().tap()
        XCTAssertTrue(el("model-stage").waitForExistence(timeout: 30), "the 3D model")
        XCTAssertTrue(el("build-sum").waitForExistence(timeout: 10), "how many parts are ready")
        XCTAssertTrue(el("build-sum").label.contains("1 of 5 parts ready"), "the head of the list: \(el("build-sum").label)")
        XCTAssertFalse(el("problem").exists, "a problem is shown: \(el("problem").label)")
        sleep(2)
        shot("build")

        // where it stands: the model in the colours of what is ready
        tool("build-stands", "Where it stands")
        XCTAssertTrue(el("build-legend").waitForExistence(timeout: 5), "what the colours mean")
        sleep(1)
        shot("stands")
        tool("build-stands", "Where it stands")

        // a part picked in the list: its card, its newest file, one more ready
        row("part-row-Wheel", "the wheel's row")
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

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Print '")).firstMatch.tap()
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

    /// a photo on a one-line entry: small on its row and in the strip over time, whole when pressed; and where a part is bought
    func testPhotosInTheLog() {
        openWorkshop()
        XCTAssertTrue(card().waitForExistence(timeout: 10), "the build's card")
        card().tap()
        XCTAssertTrue(el("model-stage").waitForExistence(timeout: 30), "the 3D model")
        row("part-row-bearing", "the bearing's row")
        XCTAssertTrue(el("part-card").waitForExistence(timeout: 5), "the picked part's card")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Corner Hardware'")).firstMatch.waitForExistence(timeout: 5), "where it is bought")
        shot("supplier")
        press("part-close", "the card's close")

        app.buttons["Log"].firstMatch.tap()
        XCTAssertTrue(el("log-photo-waiting").waitForExistence(timeout: 10), "the photo beside the line")
        XCTAssertTrue(el("log-photo-add").exists, "the camera button")
        let strip = app.buttons.matching(identifier: "log-strip-photo")
        // (on the iPhone the strip is under the box, past the little that shows of a list there)
        if !phone {
            XCTAssertTrue(strip.firstMatch.waitForExistence(timeout: 10), "the photos over time")
            XCTAssertEqual(strip.count, 2)
        }
        shot("log-waiting")
        let box = el("build-log-box")
        box.tap()
        box.typeText("Wheel fitted")
        shot("log-typing")
        press("build-log-save", "Log it")
        XCTAssertTrue(el("toast-undo-log").waitForExistence(timeout: 30), "logged, with Undo")
        XCTAssertFalse(el("log-photo-waiting").exists, "it no longer waits")
        for _ in 0..<6 where !strip.firstMatch.exists || !strip.firstMatch.isHittable {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: phone ? 0.5 : 0.85, dy: 0.8))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -120)))
            usleep(500_000)
        }
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: NSPredicate(format: "count == 3"), evaluatedWith: strip)], timeout: 20), .completed, "the new photo joins the strip")
        shot("log-photos")
        // (the model over the list has colours of its own, so the page as it stands is the measure)
        let small = orange()
        strip.element(boundBy: 2).tap()
        // Quick Look's bar and Done are in its own process, out of XCTest's reach (docs/ci-lessons.md, Nov 22): the screen itself says
        // that the photo fills it, and a swipe down closes it
        for _ in 0..<15 where orange() < small + 0.015 { sleep(1) }
        XCTAssertGreaterThan(orange(), small + 0.015, "the photo full size")
        shot("photo-full")
        app.swipeDown(velocity: .fast)
        for _ in 0..<10 where orange() > small + 0.01 { sleep(1) }
        XCTAssertLessThan(orange(), small + 0.01, "back on the page")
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

    /// the model from its sides, the whole page for it and back, the picked part's name on it, and Ready folded away
    func testTheModelsSidesTheWholePageAndReadyFolded() {
        openWorkshop()
        XCTAssertTrue(card().waitForExistence(timeout: 10), "the build's card")
        card().tap()
        let stage = el("model-stage")
        XCTAssertTrue(stage.waitForExistence(timeout: 30), "the 3D model")
        for side in ["Front", "Side", "Top"] {
            let b = app.buttons[side].firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: 5), "no \(side)")
            b.tap()
            XCTAssertTrue(b.isSelected, "\(side) is the side looked from")
            sleep(1)
            shot("side-\(side.lowercased())")
        }
        app.buttons["Whole"].firstMatch.tap()

        // the whole page for the model, and the list back as it was
        let small = stage.frame
        press("build-wide", "the whole page")
        sleep(1)
        XCTAssertGreaterThan(stage.frame.width * stage.frame.height, small.width * small.height * 1.2, "the model didn't grow")
        XCTAssertFalse(el("build-sum").exists && el("build-sum").isHittable, "the list is still there")
        shot("full")
        press("build-wide", "the list back")
        sleep(1)
        XCTAssertEqual(stage.frame.width, small.width, accuracy: 2, "the model has its own place again")
        XCTAssertEqual(stage.frame.height, small.height, accuracy: 2, "the model has its own place again")

        // picked in the list: its name is on the model, and goes with it
        row("part-row-Wheel", "the wheel's row")
        XCTAssertTrue(el("part-card").waitForExistence(timeout: 5), "the picked part")
        let named = NSPredicate(format: "value BEGINSWITH 'Wheel'")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: named, evaluatedWith: stage)], timeout: 8), .completed, "its name on the model: \(String(describing: stage.value))")
        if !phone { XCTAssertTrue(el("part-row-Wheel").isHittable, "the list stays over the picked part") }
        press("part-close", "its close")
        XCTAssertTrue(el("part-card").waitForNonExistence(timeout: 5), "it closed")

        // Ready folds and opens
        row("parts-ready-fold", "Ready")
        XCTAssertTrue(el("part-row-Base").waitForNonExistence(timeout: 5), "Ready folded away")
        shot("ready-folded")
        press("parts-ready-fold", "Ready again")
        row("part-row-Base", "the base, ready")
        XCTAssertTrue(el("part-card").waitForExistence(timeout: 5), "the base picked")
    }

    /// a part he asked to have changed: Claude's version beside the old one, kept with Undo; and a new one asked for
    func testAChangedPartBeforeAndAfter() {
        openWorkshop()
        XCTAssertTrue(card().waitForExistence(timeout: 10), "the build's card")
        XCTAssertTrue(card().label.contains("A changed part to look at"), "the front says one waits: \(card().label)")
        card().tap()
        XCTAssertTrue(el("model-stage").waitForExistence(timeout: 30), "the 3D model")
        row("change-row-c1", "the change in the list")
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
        // (the Undo bar lies over the iPhone's rows, and one under it still says it can be pressed)
        if phone { _ = el("toast-undo-action").waitForNonExistence(timeout: 20) }
        row("part-row-Crank", "the crank arm's row")
        XCTAssertTrue(app.buttons["part-change"].firstMatch.waitForExistence(timeout: 5), "its before and after stay on the part")
        press("part-ask", "Change this part")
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
        tool("build-move", "Move it")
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

    /// scrolls the page until it is on the screen
    func reach(_ e: XCUIElement) {
        for _ in 0..<6 where !(e.exists && e.isHittable) {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.75))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.4)))
            usleep(500_000)
        }
    }

    func buildCard(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workshop-card-' AND label BEGINSWITH %@", name)).firstMatch
    }

    /// the front: the build touched last is large, the paused one is apart, the printer and its queue are there
    func testTheFrontShowsWhatIsBeingBuilt() {
        openWorkshop()
        XCTAssertTrue(card().waitForExistence(timeout: 10), "the large card")
        XCTAssertTrue(card().label.contains("Next: Slide the wheel onto its axle"), "its next step: \(card().label)")
        XCTAssertFalse(buildCard("Marble run").exists, "the paused build is apart")
        sleep(3)
        shot("front-large")
        let other = buildCard("Phone stand")
        reach(other)
        XCTAssertTrue(other.exists, "the other build")
        XCTAssertGreaterThan(card().frame.height, other.frame.height, "the one touched last is the large one")
        let more = el("printer-q-more-w3")
        reach(more)
        XCTAssertTrue(more.exists, "the queue in the printer part")
        XCTAssertTrue(el("printer-part-now").exists, "what prints now")
        XCTAssertFalse(el("printer-q-w1").exists, "the running print isn't queued too")
        shot("front-printer")
        let rest = app.buttons["Done or paused 1"].firstMatch
        for _ in 0..<6 where !(rest.exists && rest.isHittable) { app.swipeDown(); usleep(400_000) }
        rest.tap()
        XCTAssertTrue(buildCard("Marble run").waitForExistence(timeout: 5), "the paused build")
        XCTAssertFalse(card().exists, "only what rests")
        shot("front-rest")
    }

    /// dark, in Normal and in Compact: pictures of the front and of a build
    func testDarkAndCompact() {
        for (name, more) in [("dark", ["-NexusTestDark"]), ("compact-dark", ["-NexusTestDark", "-NexusTestLayoutCompact"])] {
            app.terminate()
            app.launchArguments = ["-NexusTestWorkshop", "-NexusTestSlowToast"] + more
            app.launch()
            openWorkshop()
            XCTAssertTrue(card().waitForExistence(timeout: 10), "the large card, \(name)")
            sleep(3)
            shot("front-\(name)")
            card().tap()
            XCTAssertTrue(el("model-stage").waitForExistence(timeout: 30), "the 3D model, \(name)")
            XCTAssertTrue(el("build-sum").waitForExistence(timeout: 10), "its list, \(name)")
            sleep(2)
            shot("build-\(name)")
        }
    }

    func testFindAPart() {
        openWorkshop()
        if phone { press("workshop-find-open", "Find") }
        let box = phone ? app.textFields["workshop-find"].firstMatch : app.searchFields.firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 10), "Find a build or part")
        box.tap()
        box.typeText("arm crank")
        let part = app.buttons["workshop-found-part"].firstMatch
        XCTAssertTrue(part.waitForExistence(timeout: 15), "the crank arm")
        XCTAssertTrue(part.label.contains("Crank arm") && part.label.contains("Desk crank"), "the part and its build: \(part.label)")
        shot("find")
        part.tap()
        XCTAssertTrue(el("build-sum").waitForExistence(timeout: 30), "its build opens")
    }
}

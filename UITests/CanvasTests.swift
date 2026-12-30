// covers: Sources/Study/{CanvasFeed,Courses}.swift, Sources/Common/TestHooks+Canvas.swift, NC/{CanvasPage,SharedBackend}.swift, @rustcore
import XCTest

/// Courses › From Canvas (Dec 27 2026), the iPad's half of the laptop's page: what waits for him is settled here (a moved day taken and
/// undone, one gone from Canvas removed, one thrown away added again, a new course placed), nothing here takes over the checking, and
/// before Canvas is set up the page says where to do it. Made-up courses (TestHooks+Canvas). The screenshots are "pad-canvas-…" and
/// "phone-canvas-…". The iPad runs this class; the iPhone CanvasPhoneTests.
class CanvasPadTests: XCTestCase {
    let app = XCUIApplication()
    class var forPhone: Bool { false }
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        XCUIDevice.shared.appearance = .light
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = (phone ? "phone-" : "pad-") + name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(a.name ?? name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    func words(_ part: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch }

    /// Courses by its link, then its From Canvas row
    func openCanvas(_ arg: String, until sign: String) {
        app.launchArguments = [arg]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        let row = el("courses-canvas")
        XCTAssertTrue(app.goStraight(to: "courses", until: row), "no From Canvas row in Courses")
        shot("canvas-row")
        row.tap()
        XCTAssertTrue(el(sign).waitForExistence(timeout: 15), "From Canvas didn't open")
    }

    /// Drags the page (by its own right side, clear of the iPad's sidebar) until this is where a tap reaches it.
    func reach(_ e: XCUIElement, _ why: String) {
        let win = app.windows.firstMatch
        for _ in 0..<12 {
            if e.exists && e.isHittable && e.frame.minY > win.frame.height * 0.15 && e.frame.maxY < win.frame.height * 0.8 { return }
            let up = !(e.exists && e.frame.minY <= win.frame.height * 0.15)
            win.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: up ? 0.7 : 0.35))
                .press(forDuration: 0.05, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: up ? 0.4 : 0.65)))
            usleep(600_000)
        }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }

    func testSettleWhatWaits() {
        openCanvas("-NexusTestCanvas", until: "canvas-lede")
        XCTAssertTrue(el("canvas-lede").label.contains("3 things for you to pick"), "the page says \(el("canvas-lede").label)")
        XCTAssertTrue(el("canvas-elsewhere").label.contains("zephyrus-duo"), "it doesn't say which computer keeps it")
        shot("canvas-status")

        // the new course, its subject proposed from its code
        let go = el("canvas-course-go")
        reach(go, "no Use it on the new course")
        go.tap()
        XCTAssertTrue(words("makes the tasks at its next check").waitForExistence(timeout: 8), "it doesn't say when the tasks come")
        XCTAssertTrue(go.waitForNonExistence(timeout: 8), "the course still waits")
        XCTAssertTrue(el("canvas-elsewhere").label.contains("zephyrus-duo"), "the iPad took over keeping Canvas")

        // Canvas's day taken, then undone
        let take = el("canvas-take")
        reach(take, "no Take it")
        take.tap()
        let undo = el("canvas-undo")
        XCTAssertTrue(undo.waitForExistence(timeout: 8), "no Undo after Take it")
        XCTAssertTrue(take.waitForNonExistence(timeout: 8), "the moved day still waits")
        shot("canvas-taken")
        undo.tap()
        XCTAssertTrue(words("Undone").waitForExistence(timeout: 8), "Undo said nothing")

        // gone from Canvas: kept as a task
        let keep = el("canvas-gone-keep")
        reach(keep, "no Keep it")
        keep.tap()
        XCTAssertTrue(keep.waitForNonExistence(timeout: 8), "it still waits after Keep it")

        // thrown away here, made again
        let again = el("canvas-again")
        reach(again, "no Add again")
        shot("canvas-lower")
        again.tap()
        XCTAssertTrue(again.waitForNonExistence(timeout: 8), "Add again left it in the list")
    }

    func testBeforeItIsSetUp() {
        openCanvas("-NexusTestNoCanvas", until: "canvas-off")
        XCTAssertTrue(el("canvas-off").label.contains("On your laptop"), "it doesn't say where to set it up")
        shot("canvas-off")
    }
}

final class CanvasPhoneTests: CanvasPadTests {
    override class var forPhone: Bool { true }
}

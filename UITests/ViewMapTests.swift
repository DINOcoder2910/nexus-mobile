// covers: Sources/Screens/{ViewMapView,ViewMapPicture,GuideView}.swift, Sources/Guide/{MapParts,GuideRows}.swift, Resources/Tools/guide/viewmap*.json, tools/viewmap/**, NC/{MapStatus,GuideMaps}.swift
import XCTest

/// How Nexus works › View map as redrawn (Dec 28 2026): a row for every screen, the picked one at the side (the iPhone's page) with
/// where its buttons lead, the device and filter in one menu, the suggestions under it, and the same as a Picture. ViewMapPhoneTests
/// runs the same on the iPhone. Screenshots "viewmap-pad-…", "viewmap-phone-…".
class ViewMapTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    private var pre: String { phone ? "viewmap-phone-" : "viewmap-pad-" }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, "the other device's class")
        continueAfterFailure = false
        if !phone { XCUIDevice.shared.orientation = .landscapeLeft }
    }
    override func tearDown() { if !phone { XCUIDevice.shared.orientation = .landscapeLeft } }

    /// (the map opens as it was left: a run may have left it on the other look)
    private func open(_ look: String = "List", _ arguments: [String] = []) {
        app.openHowNexusWorks(arguments)
        app.turnGuideTab("View map")
        let choice = app.buttons[look].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 10), "the View map didn't open")
        choice.tap()
        sleep(1)
    }
    private func part(_ id: String) {
        let row = app.buttons["vm-part-" + id].firstMatch
        if !row.exists { app.buttons["vm-parts"].firstMatch.tap() }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "nothing goes to \(id)")
        row.tap()
        sleep(2)
    }
    private func filter(_ id: String) {
        app.buttons["vm-view"].firstMatch.tap()
        app.pickInMenu(id)
        sleep(1)
    }
    private func find(_ words: String) {
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no Find in the bar")
        field.tap()
        field.typeText(words)
    }
    private var picked: String { app.el("detail-title").label }

    func testPickAScreenAndWhereItLeads() {
        open("List", ["-NexusTestDark"])
        XCTAssertTrue(app.el("vm-sum").waitForExistence(timeout: 8), "the map doesn't open with its counts")
        tableShot(pre + "list-dark")
        // found with the find, so nothing scrolls
        find("Today")
        let today = app.el("vm-row-screen/today")
        XCTAssertTrue(today.waitForExistence(timeout: 5), "Today isn't on the map")
        today.tap()
        XCTAssertTrue(app.el("vm-presses").waitForExistence(timeout: 8), "a tap didn't open the presses to it")
        let link = app.buttons["vm-link"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 5), "it doesn't say where its buttons lead")
        sleep(1)
        tableShot(pre + "list-dark-picked")
        // a button's screen opens in its place
        let was = picked
        link.tap()
        let turned = expectation(for: NSPredicate(format: "label != %@", was), evaluatedWith: app.el("detail-title"))
        wait(for: [turned], timeout: 8)
        tableShot(pre + "list-dark-led")
    }

    func testTheLaptopsMapAndAFilter() {
        open()
        filter("vm-dev-laptop")
        // (the filter before the find: while he finds, the iPhone's bar is away)
        filter("vm-show-deep")
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'vm-row-'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5), "no screen is three presses away")
        XCTAssertFalse(["always there", "0 presses", "1 press,", "2 presses"].contains { first.label.hasPrefix($0) }, "the filter kept a nearer one: \(first.label)")
        tableShot(pre + "laptop-deep-light")
        filter("vm-show-all")
        find("Home")
        XCTAssertTrue(app.el("vm-row-place/home").waitForExistence(timeout: 8), "the laptop's screens aren't there")
        app.searchFields.firstMatch.typeText(" zzqqxx")
        XCTAssertTrue(app.el("vm-none").waitForExistence(timeout: 5), "a find that matches nothing still shows screens")
    }

    func testWhereThingsCouldMove() {
        open()
        part("ideas")
        let idea = app.buttons["vm-idea"].firstMatch
        XCTAssertTrue(idea.waitForExistence(timeout: 5) && idea.isHittable, "the suggestions aren't under the map")
        tableShot(pre + "ideas-light")
        idea.tap()
        XCTAssertTrue(app.el("vm-idea-status").waitForExistence(timeout: 8), "a suggestion doesn't say where it stands")
        sleep(1)
        tableShot(pre + "idea-light-picked")
    }

    /// a tapped box lights its way in and says the rest at the side; In the list goes to its row
    func testPicture() {
        open("Picture", ["-NexusTestDark"])
        let today = app.el("vm-box-screen/today")
        XCTAssertTrue(today.waitForExistence(timeout: 10) && today.isHittable, "Today isn't a box on the picture")
        tableShot(pre + "picture-dark")
        today.tap()
        let back = app.buttons["vm-pic-tolist"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 8), "a box didn't open at the side")
        sleep(1)
        tableShot(pre + "picture-dark-picked")
        if phone {
            app.navigationBars.buttons.element(boundBy: 0).tap()
            sleep(1)
            tableShot(pre + "picture-dark-lit")
            today.tap()
            XCTAssertTrue(back.waitForExistence(timeout: 8), "a lit box doesn't open again")
        }
        back.tap()
        XCTAssertTrue(app.el("vm-row-screen/today").waitForExistence(timeout: 10), "In the list didn't go to its row")
    }

    func testPictureInLight() {
        open("Picture")
        let today = app.el("vm-box-screen/today")
        XCTAssertTrue(today.waitForExistence(timeout: 10) && today.isHittable)
        today.tap()
        XCTAssertTrue(app.buttons["vm-pic-tolist"].firstMatch.waitForExistence(timeout: 8))
        sleep(1)
        tableShot(pre + "picture-light-picked")
    }

    func testCompact() {
        open("List", ["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot(pre + "compact-dark")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'vm-row-'")).firstMatch.tap()
        XCTAssertTrue(app.el("vm-presses").waitForExistence(timeout: 8))
        sleep(1)
        tableShot(pre + "compact-dark-picked")
    }

    func testUprightItComesOverTheList() throws {
        try XCTSkipIf(phone, "iPad only")
        open("List", ["-NexusTestDark"])
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'vm-row-'")).firstMatch.tap()
        XCTAssertTrue(app.el("vm-presses").waitForExistence(timeout: 8))
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssertTrue(app.el("vm-presses").exists, "turning the iPad lost what he picked")
        tableShot(pre + "portrait-dark-picked")
    }
}

final class ViewMapPhoneTests: ViewMapTests {
    override class var forPhone: Bool { true }
}

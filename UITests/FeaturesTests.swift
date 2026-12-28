// covers: Sources/Screens/{GuideView,FeaturesView}.swift, Sources/Guide/**, Sources/Kit/Panes.swift, Resources/Tools/guide/features.json, NC/{GuideFeatures,PanesPlan}.swift
import XCTest

extension XCUIApplication {
    /// How Nexus works, by its link.
    func openHowNexusWorks(_ arguments: [String] = []) {
        launchForTables(arguments)
        XCTAssertTrue(goStraight(to: "guide", until: el("guide-tabs")), "How Nexus works didn't open")
        sleep(1)
    }

    /// Another of its five tabs: across the bar where they fit, in one menu elsewhere.
    func turnGuideTab(_ name: String) {
        let called = NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, name + " ")
        let across = segmentedControls["guide-tabs"].firstMatch
        if across.exists { across.buttons.matching(called).firstMatch.tap(); sleep(1); return }
        buttons["guide-tabs"].firstMatch.tap()
        let item = buttons.matching(called).matching(NSPredicate(format: "identifier != 'guide-tabs'")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "the tabs' menu has no \(name)")
        item.tap()
        sleep(1)
    }
}

/// How Nexus works as redrawn (Dec 28 2026): Features with what he picked beside it, the Guide with a chapter's features, the tabs, Find
/// and Compact. FeaturesPhoneTests runs the same on the iPhone, where what is picked is a page. Screenshots "guide-pad-…", "guide-phone-…".
class FeaturesTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    private var pre: String { phone ? "guide-phone-" : "guide-pad-" }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, "the other device's class")
        continueAfterFailure = false
        if !phone { XCUIDevice.shared.orientation = .landscapeLeft }
    }
    override func tearDown() { if !phone { XCUIDevice.shared.orientation = .landscapeLeft } }

    /// a kind or an area: in the left column, or in its menu over the list
    private func show(_ key: String) {
        let row = app.buttons["feat-show-" + key].firstMatch
        if !row.exists { app.buttons["feat-show"].firstMatch.tap() }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "nothing shows \(key)")
        row.tap()
        sleep(1)
    }
    private func back() { app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(1) }
    private func find(_ words: String) {
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no Find in the bar")
        field.tap()
        field.typeText(words)
    }
    private func card(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'feat-card' AND label CONTAINS %@", name)).firstMatch
    }

    func testPickAFeatureAndTryIt() {
        app.openHowNexusWorks(["-NexusTestDark"])
        show("all")
        XCTAssertTrue(app.el("feat-card").waitForExistence(timeout: 8), "no features")
        tableShot(pre + "features-dark")
        if !phone { XCTAssertTrue(app.el("feat-idle").exists, "nothing says what is worth trying next") }
        show("star")
        app.buttons["feat-card"].firstMatch.tap()
        XCTAssertTrue(app.el("feat-what").waitForExistence(timeout: 8), "a tap didn't open what it does")
        XCTAssertTrue(app.el("feat-star").exists, "one worth trying has no star")
        tableShot(pre + "features-dark-picked")
        // I've tried it marks it, and is taken back
        let tried = app.buttons["feat-tried"].firstMatch
        let was = tried.value as? String
        tried.tap()
        sleep(1)
        XCTAssertNotEqual(tried.value as? String, was, "I've tried it didn't mark it")
        tried.tap()
        sleep(1)
        XCTAssertEqual(tried.value as? String, was, "it can't be taken back")
        // Read more: its chapter of the guide
        app.buttons["feat-more"].firstMatch.tap()
        XCTAssertTrue(app.el("guide-title").waitForExistence(timeout: 8), "Read more didn't open the guide")
    }

    func testFindAndADevice() {
        app.openHowNexusWorks()
        // only this device's: every row left says so
        app.buttons["feat-device"].firstMatch.tap()
        app.pickInMenu(phone ? "feat-dev-iphone" : "feat-dev-ipad")
        sleep(1)
        show("all")
        let first = app.buttons["feat-card"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5) && first.label.contains(phone ? "iPhone" : "iPad"), "the device filter kept another device's: \(first.label)")
        find("flashcard")
        XCTAssertTrue(card("lashcard").waitForExistence(timeout: 8), "Find doesn't find flashcards")
        tableShot(pre + "features-find-light")
        app.searchFields.firstMatch.typeText(" zzqqxx")
        XCTAssertTrue(app.el("feat-none").waitForExistence(timeout: 5), "a find that matches nothing still shows features")
    }

    func testTakeMeThere() {
        app.openHowNexusWorks()
        find("habits")
        let habit = app.buttons.matching(NSPredicate(format: "identifier == 'feat-card' AND label CONTAINS %@ AND label CONTAINS %@", "abit", phone ? "iPhone" : "iPad")).firstMatch
        XCTAssertTrue(habit.waitForExistence(timeout: 8), "no habits feature on this device")
        habit.tap()
        XCTAssertTrue(app.el("feat-what").waitForExistence(timeout: 8))
        tableShot(pre + "features-light-picked")
        let there = app.buttons["feat-open"].firstMatch
        guard there.exists else { return } // (which habits feature comes first is the laptop's list)
        there.tap()
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.el("feat-what"))
        wait(for: [gone], timeout: 10)
        tableShot(pre + "taken-there")
    }

    func testGuideAndAChaptersFeatures() {
        app.openHowNexusWorks(["-NexusTestDark"])
        app.turnGuideTab("Guide")
        if phone { tableShot(pre + "chapters-dark") }
        let study = app.buttons["guide-chapter-study"].firstMatch
        if !study.exists { app.buttons["guide-chapters"].firstMatch.tap() }
        XCTAssertTrue(study.waitForExistence(timeout: 5), "no Study chapter")
        study.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == 'guide-title' AND label == 'Study'")).firstMatch.waitForExistence(timeout: 8), "Study didn't open")
        sleep(1)
        tableShot(pre + "guide-dark")
        // one of its features opens in Features, picked
        let feature = app.buttons["guide-feature"].firstMatch
        XCTAssertTrue(feature.waitForExistence(timeout: 5), "the chapter has no features")
        feature.tap()
        XCTAssertTrue(app.el("feat-what").waitForExistence(timeout: 10), "the feature didn't open in Features")
        sleep(1)
        tableShot(pre + "feature-from-guide")
    }

    func testFindInTheGuide() {
        app.openHowNexusWorks()
        app.turnGuideTab("Guide")
        find("sticky zz")
        XCTAssertTrue(app.el("guide-none").waitForExistence(timeout: 5), "words the guide hasn't still show chapters")
        app.searchFields.firstMatch.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 9) + "Undo")
        XCTAssertTrue((phone ? app.buttons["guide-chapter-tasks"].firstMatch : app.el("guide-words")).waitForExistence(timeout: 5), "Find doesn't find Undo")
        tableShot(pre + "guide-find-light")
    }

    func testTabsAndWhatsNew() {
        app.openHowNexusWorks(["-NexusTestDark"])
        app.turnGuideTab("Feature map")
        app.turnGuideTab("View map")
        XCTAssertTrue(app.el("vm-sum").waitForExistence(timeout: 10) || app.buttons["Picture"].firstMatch.exists, "the View map isn't in its tab")
        app.turnGuideTab("Flow map")
        XCTAssertTrue(app.el("fm-device").waitForExistence(timeout: 10), "the Flow map isn't in its tab")
        tableShot(pre + "flow-map-hosted")
        app.buttons["guide-more"].firstMatch.tap()
        app.pickInMenu("guide-whatsnew")
        XCTAssertTrue(app.el("whatsnew-lede").waitForExistence(timeout: 8), "What's new isn't under More")
        app.buttons["whatsnew-done"].firstMatch.tap()
        sleep(1)
        app.turnGuideTab("Features")
        XCTAssertTrue(app.el("feat-card").waitForExistence(timeout: 8))
    }

    func testCompact() {
        app.openHowNexusWorks(["-NexusTestDark", "-NexusTestLayoutCompact"])
        show("all")
        tableShot(pre + "features-compact-dark")
        app.buttons["feat-card"].firstMatch.tap()
        XCTAssertTrue(app.el("feat-what").waitForExistence(timeout: 8))
        sleep(1)
        tableShot(pre + "features-compact-dark-picked")
        if phone { back() }
        app.turnGuideTab("Guide")
        tableShot(pre + "guide-compact-dark")
    }

    func testUprightItComesOverTheList() throws {
        try XCTSkipIf(phone, "iPad only")
        app.openHowNexusWorks(["-NexusTestDark"])
        show("all")
        app.buttons["feat-card"].firstMatch.tap()
        XCTAssertTrue(app.el("feat-what").waitForExistence(timeout: 8))
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssertTrue(app.el("feat-what").exists, "turning the iPad lost what he picked")
        tableShot(pre + "features-portrait-dark-picked")
        app.buttons["detail-close"].firstMatch.tap()
        app.turnGuideTab("Guide")
        tableShot(pre + "guide-portrait-dark")
    }
}

final class FeaturesPhoneTests: FeaturesTests {
    override class var forPhone: Bool { true }
}

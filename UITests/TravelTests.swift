// covers: Sources/Travel/TravelView.swift, Sources/Travel/TravelMoneyPart.swift, Sources/Travel/TravelRates.swift, Sources/Travel/TravelTalkPart.swift, Sources/Travel/TravelTranslator.swift, Sources/Travel/TravelVoice.swift, Sources/Travel/TravelCamera.swift, Sources/Travel/TravelPhrasesPart.swift, Sources/Common/TestHooks+Travel.swift, NC/TravelMoney.swift, NC/TravelWords.swift
import XCTest

/// Travel (Sources/Travel): money both ways, a talk of two turns with Show, the phrases, the camera's photo way, and an amount typed in
/// Go anywhere. `-NexusTestTravel` makes up the rates, the translations and what is heard. Real speech, the live camera and Apple's own
/// translation can't run on a simulator. Screenshots "travel-…", dark first.
class TravelTests: XCTestCase {
    class var forPhone: Bool { false }
    var app = XCUIApplication()

    override func setUpWithError() throws {
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = Self.forPhone ? .portrait : .landscapeLeft
    }

    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    private func shot(_ name: String) {
        let full = "travel-\(Self.forPhone ? "phone" : "ipad")-\(name)"
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    private func launch(_ more: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestTravel"] + more
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 8) { sample.tap() }
    }

    private func open(_ more: [String] = []) {
        launch(more)
        app.openPlace("travel", "go-p-travel")
        XCTAssertTrue(el("travel-tab-money").waitForExistence(timeout: 15), "Travel didn't open")
    }

    private func tap(_ id: String, _ why: String) {
        let e = el(id)
        XCTAssertTrue(e.waitForExistence(timeout: 10), why)
        e.tap()
    }

    private func amount(_ side: String, is want: String) -> Bool {
        let e = app.textFields["travel-amount-" + side].firstMatch
        let p = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", want), object: e)
        return XCTWaiter.wait(for: [p], timeout: 8) == .completed
    }

    private func says(_ words: String, _ wait: TimeInterval = 20) -> Bool {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.waitForExistence(timeout: wait)
    }

    private func twoTurns() {
        tap("travel-tab-translate", "no Translate tab")
        tap("travel-mic-mine", "no microphone for English")
        XCTAssertTrue(says("駅はどこですか"), "what was said wasn't put into Japanese")
        tap("travel-mic-theirs", "no microphone for Japanese")
        XCTAssertTrue(says("Please go straight ahead"), "what was heard wasn't put into English")
        sleep(1)
    }

    func testMoney() {
        open(["-NexusTestDark"])
        XCTAssertTrue(amount("bottom", is: "575.38"), "1,000 yen isn't 575.38 rupees")
        XCTAssertTrue(says("Rate from 29 Dec"), "the rate's day isn't said")
        shot("money")

        // a round amount fills the first box
        app.bringIntoPage(el("travel-round-5000"), "Travel", "no 5,000 yen")
        el("travel-round-5000").tap()
        for _ in 0..<3 where !app.textFields["travel-amount-top"].firstMatch.isHittable { app.slidePage("Travel", up: false) }
        XCTAssertTrue(amount("top", is: "5,000"), "a round amount didn't fill the box")
        XCTAssertTrue(amount("bottom", is: "2,876.92"), "5,000 yen isn't 2,876.92 rupees")

        // the other way round, then another currency by its everyday word
        tap("travel-swap", "no swap")
        XCTAssertTrue(amount("bottom", is: "8,690"), "5,000 rupees isn't 8,690 yen")
        tap("travel-currency-bottom", "no currency to change")
        let find = app.searchFields.firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 8), "no search in the currencies")
        find.tap()
        find.typeText("dirham")
        tap("travel-pick-AED", "dirham doesn't find AED")
        XCTAssertTrue(amount("bottom", is: "196.39"), "5,000 rupees isn't 196.39 dirhams")
    }

    func testTranslate() {
        open(["-NexusTestDark"])
        twoTurns()
        shot("translate")
        // the iPad's feedback button stands clear of the camera and the microphones
        if !Self.forPhone {
            let feedback = el("feedback-button").frame
            for id in ["travel-camera", "travel-mic-theirs"] { XCTAssertFalse(el(id).frame.intersects(feedback), "the feedback button is over \(id)") }
        }

        // held up to someone
        let show = app.buttons.matching(identifier: "travel-turn-show")
        XCTAssertGreaterThan(show.count, 0, "no Show on a turn")
        show.element(boundBy: show.count - 1).tap()
        XCTAssertTrue(el("travel-show-text").waitForExistence(timeout: 8), "Show didn't open")
        shot("show")
        el("travel-show-close").tap()

        // typed: the language is found by itself
        let box = el("travel-type")
        XCTAssertTrue(box.waitForExistence(timeout: 8), "no box to type in")
        box.tap()
        box.typeText("Thank you")
        tap("travel-send", "nothing to send it with")
        XCTAssertTrue(says("ありがとうございます"), "the typed words weren't translated")

        // the simulator has no camera: the photo way
        tap("travel-camera", "no camera button")
        XCTAssertTrue(el("travel-camera-photo-only").waitForExistence(timeout: 10), "without a scanner the photo way isn't offered")
        el("travel-camera-close").tap()

        tap("travel-more", "no menu")
        tap("travel-clear", "no Clear")
        XCTAssertTrue(says("Press a language and speak"), "Clear left what was said")
    }

    func testPhrases() {
        open(["-NexusTestDark"])
        tap("travel-tab-phrases", "no Phrases tab")
        XCTAssertTrue(says("すみません"), "the phrases didn't come")
        shot("phrases")
        app.buttons.matching(identifier: "travel-show").firstMatch.tap()
        XCTAssertTrue(el("travel-show-text").waitForExistence(timeout: 8), "Show didn't open")
        el("travel-show-close").tap()
    }

    func testLight() {
        open()
        XCTAssertTrue(amount("bottom", is: "575.38"))
        shot("money-light")
        twoTurns()
        shot("translate-light")
        tap("travel-tab-phrases", "no Phrases tab")
        XCTAssertTrue(says("すみません"), "the phrases didn't come")
        shot("phrases-light")
    }

    func testGoAnywhere() {
        launch()
        app.openGoAnywhere()
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15), "Go anywhere didn't open")
        field.tap()
        field.typeText("5000 rupees in yen")
        XCTAssertTrue(app.buttons["go-tool-currency-go"].firstMatch.waitForExistence(timeout: 10), "no answer for an amount of money")
        XCTAssertTrue(app.buttons["go-tool-currency-go"].firstMatch.label.contains("¥8,690"), "5,000 rupees isn't 8,690 yen")
        shot("go")
    }
}

final class TravelPhoneTests: TravelTests {
    override class var forPhone: Bool { true }
}

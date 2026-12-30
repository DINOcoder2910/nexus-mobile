// covers: Sources/Studio/StudioDesigns.swift, Sources/Studio/StudioDesignView.swift, Sources/Messages/{MsgRoomsFake,MsgRelayFake,MessagesService}.swift, Sources/Mail/MailLinks.swift, Resources/Tools/studio-design.html, NC/{StudioRooms,MsgCrypto,NexusLinks}.swift
import UIKit
import XCTest

/// Shared Studio designs on the iPad (this class) and the iPhone (StudioDesignPhoneTests), with the pretend relay's room
/// (Sources/Messages/MsgRoomsFake.swift): a deck of three pages Kyra shares, really sealed, opened by the real page in WebKit. The list
/// shows it, it opens, words changed on it reach her sealed and hers arrive, a comment is answered, a link opens it, and what shows
/// without a connection and without Messages. A failure says what the page's console said (`design-page-errors`).
class StudioDesignPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }
    /// MsgRoomsFake.link
    let tail = "5d0c0ffee0ddba11.kyrasharedthisdeckwithyou_-01234"

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func launch(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestMessages", "-NexusTestStudioDesigns"] + more
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
    }

    func shot(_ base: String) {
        let name: String = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// What the page's console said, for a failure's words.
    func said() -> String {
        let e = app.staticTexts["design-page-errors"].firstMatch
        let words: String = e.exists ? e.label : "the page isn't open"
        print("STUDIO PAGE SAID \(words)")
        return "the page's console: \(words)"
    }

    /// Words on the slide itself: the small pictures of the slides say the same, so the widest.
    func onSlide(_ words: String, _ seconds: Double = 40) -> XCUIElement? {
        let all = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words))
        guard all.firstMatch.waitForExistence(timeout: seconds) else { return nil }
        var best: XCUIElement?
        var width: CGFloat = 0
        for e in all.allElementsBoundByIndex {
            let w: CGFloat = e.frame.width
            if w > width { best = e; width = w }
        }
        return best
    }

    func pageButton(_ name: String) -> XCUIElement {
        app.webViews.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    /// With the keyboard's own keys: words typed in a web page's own editor have no element XCTest can type into.
    func pressKeys(_ words: String) {
        let board = app.keyboards.firstMatch
        guard board.waitForExistence(timeout: 8) else { app.typeText(words); return }
        // the keyboard's own first-time tip lies over its keys on a new simulator
        let tip = app.buttons["Continue"].firstMatch
        if tip.waitForExistence(timeout: 1) { tip.tap(); usleep(600_000) }
        for c in words {
            let small = String(c)
            if small == " " { pressSpace(board); continue }
            let key = board.keys[small]
            if key.exists { key.tap() } else { board.keys[small.uppercased()].tap() }
        }
    }

    /// The iPad's space bar has another name than the iPhone's: by its place when neither is there.
    private func pressSpace(_ board: XCUIElement) {
        for name in ["space", " "] where board.keys[name].exists { board.keys[name].tap(); return }
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
    }

    func heard(_ words: String, _ seconds: Double = 20) -> Bool {
        let e = app.staticTexts.matching(identifier: "design-relay-heard").matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
        return e.waitForExistence(timeout: seconds)
    }

    /// The page is uncovered, and drawn.
    func seen() {
        XCTAssertTrue(app.descendants(matching: .any)["design-opening"].firstMatch.waitForNonExistence(timeout: 15), "it stays at Opening the design; " + said())
        sleep(1)
    }

    func openFromTheList() {
        let row = app.buttons["design-row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 25), "the shared deck is listed")
        let named = app.buttons.matching(identifier: "design-row").matching(NSPredicate(format: "label CONTAINS 'Winter show'")).firstMatch
        XCTAssertTrue(named.waitForExistence(timeout: 5), "its title opened with this device's key: \(row.label)")
        XCTAssertTrue(named.label.contains("Kyra"), "whose it is: \(named.label)")
        shot("designs-list")
        named.tap()
        XCTAssertNotNil(onSlide("Winter show", 60), "the deck opens in its editor; " + said())
        seen()
    }

    func testOpenChangeAndComment() {
        launch()
        openFromTheList()
        shot("design-open")
        guard let title = onSlide("Winter show") else { XCTFail("no title on the slide; " + said()); return }
        let spot = title.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5))
        spot.tap()
        usleep(600_000)
        spot.doubleTap()
        pressKeys(" live")
        XCTAssertTrue(heard("edit"), "my change reaches the others, sealed so that she can open it; " + said())
        XCTAssertNotNil(onSlide("Doors at eight", 20), "her change arrives on the page; " + said())
        shot("design-typing")
        let done = pageButton("Done")
        if done.exists { done.tap() }
        // a comment on a spot of the slide, and her answer
        let comments = pageButton("Comments")
        XCTAssertTrue(comments.waitForExistence(timeout: 8), "Comments in the page's bar; " + said())
        comments.tap()
        let new = pageButton("New")
        XCTAssertTrue(new.waitForExistence(timeout: 8), "New in Comments; " + said())
        new.tap()
        guard let line = onSlide("Doors at eight", 8) else { XCTFail("the slide went; " + said()); return }
        line.coordinate(withNormalizedOffset: CGVector(dx: 1.6, dy: 3)).tap()
        let send = pageButton("Comment")
        XCTAssertTrue(send.waitForExistence(timeout: 8), "a box for the comment; " + said())
        pressKeys("bigger")
        pageButton("Comment").tap()
        XCTAssertTrue(heard("note"), "the comment reaches the others; " + said())
        let answer = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS 'much better'")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 20), "her answer arrives; " + said())
        shot("design-comment")
        // Back: everything went, so it closes without a word
        app.buttons["design-back"].firstMatch.tap()
        XCTAssertTrue(app.buttons["design-row"].firstMatch.waitForExistence(timeout: 15), "back at the list")
        XCTAssertFalse(app.alerts.firstMatch.exists, "nothing was left unsent")
    }

    /// (only its row: the page the app carries shows a film once it is the one that knows films)
    func testASharedFilmInTheList() {
        launch(["-NexusTestSharedFilm"])
        let film = app.buttons.matching(identifier: "design-row").matching(NSPredicate(format: "label CONTAINS 'Our summer film'")).firstMatch
        XCTAssertTrue(film.waitForExistence(timeout: 25), "the shared film isn't listed")
        XCTAssertTrue(film.label.contains("Film from Kyra"), "it doesn't say it is a film, and whose: \(film.label)")
        XCTAssertTrue(film.label.contains("you can comment"), "it doesn't say what he may do: \(film.label)")
        let deck = app.buttons.matching(identifier: "design-row").matching(NSPredicate(format: "label CONTAINS 'Winter show'")).firstMatch
        XCTAssertTrue(deck.label.contains("Deck from Kyra"), "the deck beside it isn't one any more: \(deck.label)")
        shot("designs-list-film")
    }

    func testDark() {
        launch(["-NexusTestDark"])
        openFromTheListDark()
        shot("design-open-dark")
    }

    private func openFromTheListDark() {
        let row = app.buttons["design-row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 25), "the shared deck is listed")
        shot("designs-list-dark")
        row.tap()
        XCTAssertNotNil(onSlide("Winter show", 60), "the deck opens in the dark; " + said())
        seen()
    }

    func testALinkOpensIt() {
        launch()
        let link = app.buttons["designs-link"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 25), "Open a link")
        link.tap()
        let box = app.textFields["designs-link-box"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 5), "a box for the link")
        box.tap()
        box.typeText("nexus://design#" + tail)
        app.buttons["designs-link-go"].firstMatch.tap()
        XCTAssertNotNil(onSlide("Winter show", 60), "a pasted link opens it; " + said())
        seen()
        app.buttons["design-back"].firstMatch.tap()
        XCTAssertTrue(app.buttons["design-row"].firstMatch.waitForExistence(timeout: 15), "back at the list")
        // another website's address
        link.tap()
        XCTAssertTrue(box.waitForExistence(timeout: 5), "the box again")
        box.tap()
        box.typeText("https://example.com/design")
        app.buttons["designs-link-go"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["designs-link-wrong"].firstMatch.waitForExistence(timeout: 5), "another link says so")
        // a link pressed somewhere else that starts the app (app.open starts it again): the same way every link in the app goes,
        // nexus://design#… and the website's address alike
        guard let url = URL(string: "nexus://design#" + tail) else { XCTFail("the link"); return }
        app.open(url)
        XCTAssertNotNil(onSlide("Winter show", 60), "the link opens it in the app; " + said())
        seen()
        XCTAssertTrue(app.buttons["design-share"].firstMatch.exists, "Share link, since there is one")
        shot("design-from-link")
    }

    func testWithoutAConnectionAndWithoutMessages() {
        launch(["-NexusTestRelayOffline"])
        XCTAssertTrue(app.staticTexts["designs-trouble"].firstMatch.waitForExistence(timeout: 25), "it says it can't be reached")
        XCTAssertTrue(app.buttons["designs-again"].firstMatch.exists, "Try again")
        shot("designs-offline")
        app.terminate()
        launch(["-NexusTestStudioOut"])
        let set = app.buttons["designs-setup"].firstMatch
        XCTAssertTrue(set.waitForExistence(timeout: 25), "without Messages it offers to set it up")
        shot("designs-signed-out")
        set.tap()
        XCTAssertTrue(app.textFields["msg-setup-name"].firstMatch.waitForExistence(timeout: 8), "Messages' own set-up")
    }
}

final class StudioDesignPhoneTests: StudioDesignPadTests {
    override class var forPhone: Bool { true }
}

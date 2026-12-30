// covers: Sources/Pdf/PdfCards.swift, Sources/Pdf/PdfCardsViews.swift, Sources/Pdf/PdfSide.swift, Sources/Common/TestHooks+PdfCards.swift, NC/PdfHighlight.swift, NC/CardDrag.swift, NC/CardCalls.swift
import XCTest
import UIKit

/// A PDF's highlights as cards, on the iPad (this class) and the iPhone (PdfCardsPhoneTests), on "Redox notes" with three highlights and
/// an empty board "Redox map" (-NexusTestPdfCards): a card made from a highlight in Comments, one put on the board, the rest made at
/// once, and a card's page leading back to its place. "pdf-cards-…" / "phone-pdf-cards-…" screenshots.
class PdfCardsPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    private func start(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestPdfCards", "-NexusTestSlowToast"] + more
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 5) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
        XCTAssertTrue(app.descendants(matching: .any)["pdf-pages"].firstMatch.waitForExistence(timeout: 25), "Nexus PDF didn't open Redox notes")
        sleep(1)
    }

    private func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func press(_ id: String, _ why: String, timeout: TimeInterval = 10) {
        let b = app.buttons.matching(identifier: id).firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: timeout), why)
        b.tap()
    }

    private func says(_ words: String) {
        let bar = app.staticTexts.matching(NSPredicate(format: "identifier == 'undo-bar-words' AND label CONTAINS %@", words)).firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "the bar never said “\(words)”")
    }

    /// Comments beside the PDF (over it on the iPhone, at its full height)
    private func comments() {
        let pane = app.segmentedControls["pdf-side-pane"]
        if !pane.exists { app.descendants(matching: .any)["pdf-side-toggle"].firstMatch.tap() }
        XCTAssertTrue(pane.waitForExistence(timeout: 8), "no side")
        pane.buttons["Comments"].tap()
        XCTAssertTrue(app.buttons.matching(identifier: "pdf-comment-row").firstMatch.waitForExistence(timeout: 8), "no highlights in Comments")
        if phone { pane.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -0.4)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05))) }
    }

    func testHighlightsBecomeCardsOnABoardAndLeadBack() {
        start()
        comments()
        let more = app.buttons.matching(identifier: "pdf-comment-more")
        XCTAssertTrue(more.firstMatch.waitForExistence(timeout: 15), "no card menu at a highlight: does this core know the cards?")
        XCTAssertEqual(more.count, 3, "a highlight over two lines is one row")

        // one card, from the first highlight
        more.firstMatch.tap()
        press("pdf-make-card", "no Make a card")
        says("Card made")
        let marks = app.buttons.matching(identifier: "pdf-card-mark")
        XCTAssertTrue(marks.firstMatch.waitForExistence(timeout: 10), "no card mark at the highlight")
        shot("pdf-cards-made")

        // the second one straight onto the board
        more.firstMatch.tap()
        press("pdf-put-board", "no Put on a board")
        let board = app.buttons.matching(NSPredicate(format: "identifier == 'pdf-board-row' AND label CONTAINS 'Redox map'")).firstMatch
        // (the iPhone's sheet is half the screen: boards other tests opened stand first, and the list draws the rest as it is scrolled to)
        for _ in 0..<4 where phone && !board.waitForExistence(timeout: 3) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(board.waitForExistence(timeout: 15), "Redox map isn't among the boards")
        shot("pdf-cards-boards")
        board.tap()
        says("Card on Redox map")
        XCTAssertTrue(app.buttons["pdf-card-toast-open"].exists, "no Open beside Undo")

        // the rest at once
        press("pdf-comments-more", "no menu over Comments")
        press("pdf-cards-all", "no Make cards from all highlights")
        says("1 card made")
        shot("pdf-cards-list")

        // a card on no board: its choices, its page, and back to its place
        marks.firstMatch.tap()
        press("pdf-card-open", "no way to the card", timeout: 15)
        XCTAssertTrue(app.buttons["pdf-card-source"].waitForExistence(timeout: 10), "the card doesn't say where it was read")
        shot("pdf-cards-card")
        app.buttons["pdf-card-source"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["pdf-flash"].firstMatch.waitForExistence(timeout: 9), "the card's words weren't shown on the page")
        shot("pdf-cards-back")
    }

    func testDark() {
        start(["-NexusTestDark"])
        comments()
        let more = app.buttons.matching(identifier: "pdf-comment-more").firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 15), "no card menu at a highlight")
        more.tap()
        press("pdf-make-card", "no Make a card")
        says("Card made")
        shot("pdf-cards-dark")
    }
}

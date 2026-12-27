// covers: Sources/Books/*, Sources/Common/WebPageHost.swift, Sources/Screens/FilesView.swift, NC/BookPage.swift
import XCTest
import UIKit

/// Books (Dec 26 2026) on two small books in Books/ (-NexusTestBooks): one opens from Files, its bar has a button each, Contents opens, a
/// page turns, the place is kept after leaving, and the shelf shows how far he is. It skips itself while the built core or the app
/// can't read books. Screenshots "pad-books-…" (iPad, dark ones too) and "phone-books-…" (iPhone).
class BooksTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func start(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestBooks"] + more
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 5) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "sample data didn't open on Today")
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-books-" : "pad-books-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    var web: XCUIElement { app.webViews["book-web"].firstMatch }

    func holds(_ words: String) -> XCUIElement {
        web.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words)).firstMatch
    }

    /// "42%" or "Read" at the end of what VoiceOver says of a book on the shelf; nil for one not begun.
    func isBegun(_ row: XCUIElement) -> Bool { row.label.hasSuffix("read") }

    func openShelf() throws {
        XCTAssertTrue(app.goStraight(to: "books", until: app.navigationBars["Books"].firstMatch), "the shelf didn't open")
        let first = app.buttons["book-Alice in Wonderland.epub"].firstMatch
        if !first.waitForExistence(timeout: 15) {
            try XCTSkipIf(el("books-old").exists, "the built core can't read books yet: rebuild it from a nexus main with books.rs")
            XCTFail("the shelf doesn't show the book")
        }
    }

    /// The reader is up with the book's words.
    func waitForBook() throws {
        try XCTSkipIf(el("book-failed").waitForExistence(timeout: 2), "this build has no book.html, or its core no books yet")
        XCTAssertTrue(web.waitForExistence(timeout: 15), "the reader didn't open")
        XCTAssertTrue(holds("Alice").waitForExistence(timeout: 30), "the book's words aren't on the page")
    }

    func back() {
        app.navigationBars.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label IN {'Back', 'Books'}")).firstMatch.tap()
        XCTAssertTrue(web.waitForNonExistence(timeout: 10), "Back didn't leave the book")
    }

    /// A finger from right to left turns the page.
    func turn() {
        web.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: web.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)))
        sleep(1)
    }

    func testReadAndComeBack() throws {
        start()
        try openShelf()
        XCTAssertTrue(app.buttons["book-Looking-Glass.epub"].firstMatch.exists, "the book without a cover isn't on the shelf")
        XCTAssertFalse(isBegun(app.buttons["book-Alice in Wonderland.epub"].firstMatch), "a book not opened yet says he is in it")
        XCTAssertTrue(app.buttons["books-add"].firstMatch.exists, "no Add a book")
        sleep(1)
        shot("shelf")

        app.buttons["book-Alice in Wonderland.epub"].firstMatch.tap()
        try waitForBook()
        sleep(1)
        shot("reader")

        // the bar
        let bar = phone ? ["book-contents", "book-look", "tool-more"] : ["book-contents", "book-marks", "book-find", "book-listen", "book-look", "book-ask"]
        for id in bar { XCTAssertTrue(app.buttons[id].firstMatch.exists, "no \(id) in the bar") }
        if phone {
            app.buttons["tool-more"].firstMatch.tap()
            XCTAssertTrue(app.buttons["book-find"].firstMatch.waitForExistence(timeout: 5), "Find isn't in the ⋯ menu")
            for id in ["book-marks", "book-listen", "book-ask"] { XCTAssertTrue(app.buttons[id].firstMatch.exists, "no \(id) in the ⋯ menu") }
            shot("more")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7)).tap()
            sleep(1)
            // (the tap that closes the menu reaches the page too, and a tap on the page puts the bars away: another brings them back)
            if !app.buttons["book-contents"].firstMatch.exists {
                web.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap()
                XCTAssertTrue(app.buttons["book-contents"].firstMatch.waitForExistence(timeout: 5), "a tap on the page didn't bring the bars back")
            }
        }

        // Contents: its button lights and it leads to a chapter
        let contents = app.buttons["book-contents"].firstMatch
        contents.tap()
        // (not the last chapter: at the book's end it is Read, and no longer under Continue reading)
        let pool = holds("The Pool of Tears")
        XCTAssertTrue(pool.waitForExistence(timeout: 10), "Contents doesn't list the chapters")
        let open = expectation(for: NSPredicate(format: "label ENDSWITH ', open'"), evaluatedWith: contents)
        wait(for: [open], timeout: 5)
        shot("contents")
        pool.tap()
        XCTAssertTrue(holds("opening out like the largest telescope").waitForExistence(timeout: 10), "a chapter in Contents didn't open")
        // (the iPad may keep Contents open beside the page)
        if holds("A Mad Tea-Party").exists && holds("A Mad Tea-Party").isHittable { contents.tap(); sleep(1) }
        turn()
        // (the chapter is one page on the iPad, so there the turn is on into the next)
        let place = holds("A Mad Tea-Party").exists ? "A Mad Tea-Party" : "The Pool of Tears"
        shot("turned")

        // back to the shelf: how far he is; and in again where he stopped
        back()
        let row = app.buttons["book-Alice in Wonderland.epub"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Back didn't come to the shelf")
        let begun = expectation(for: NSPredicate { [self] _, _ in isBegun(row) }, evaluatedWith: nil)
        wait(for: [begun], timeout: 15)
        XCTAssertTrue(app.staticTexts["Continue reading"].exists, "the book isn't under Continue reading")
        shot("shelf-begun")
        row.tap()
        try waitForBook()
        XCTAssertTrue(holds(place).waitForExistence(timeout: 10), "the book didn't open where he stopped (\(place))")
    }

    func testFromFiles() throws {
        start()
        XCTAssertTrue(app.goStraight(to: "files", until: el("file-Books")), "Files doesn't list Books")
        el("file-Books").tap()
        let book = el("file-Alice in Wonderland.epub")
        XCTAssertTrue(book.waitForExistence(timeout: 10), "Files doesn't list the book")
        book.tap()
        try waitForBook()
        // back in the folder it came from
        back()
        XCTAssertTrue(book.waitForExistence(timeout: 10), "Back didn't come to the folder")
    }

    func testDark() throws {
        start(["-NexusTestDark"])
        try openShelf()
        sleep(1)
        shot("shelf-dark")
        app.buttons["book-Alice in Wonderland.epub"].firstMatch.tap()
        try waitForBook()
        sleep(1)
        shot("reader-dark")
    }
}

final class BooksPhoneTests: BooksTests {
    override class var forPhone: Bool { true }
}

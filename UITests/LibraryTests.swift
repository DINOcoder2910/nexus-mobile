// covers: Sources/Study/LibraryView.swift, NC/PaperCite.swift, Sources/Study/StudyViews.swift, Sources/Study/PageSources.swift
import XCTest
import UIKit

/// Research library (Dec 11 2026, the laptop's Library.tsx, Roadmap i5zfjxh8): two papers seeded as papers.rs keeps them
/// (-NexusTestLibrary), opened from Go anywhere, found by a tag and by words, a paper's APA reference, and its reading status
/// changed and taken back with Undo. Screenshots "pad-library-…" (iPad) and "phone-library-…" (iPhone).
class LibraryPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestLibrary"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 5) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "sample data didn't open on Today")
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-library-" : "pad-library-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func openGo(_ words: String, row id: String) {
        if phone {
            let tab = app.tabBars.buttons["Subjects"].firstMatch
            if tab.waitForExistence(timeout: 5) { tab.tap() }
            let row = app.buttons["go-anywhere-row"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8), "no Go anywhere row on Subjects")
            row.tap()
        } else {
            let button = app.buttons["go-anywhere"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 8), "no Go anywhere button over the sidebar")
            button.tap()
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Go anywhere didn't open")
        field.tap()
        field.typeText(words)
        let row = app.buttons[id].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "Go anywhere doesn't list \(id)")
        row.tap()
    }

    /// An IA's page lists the library papers that are for it (Dec 12 2026, the laptop's PageSources.tsx): the seeded article is
    /// "for" Chemistry IA, so the Chemistry IA project's page has Sources with it, its reading status a tap away.
    func testIAPageListsItsSources() {
        openGo("chemistry ia", row: "go-s-chemistry-ia")
        let sources = el("page-sources")
        for _ in 0..<6 where !sources.exists { app.swipeUp(); sleep(1) }
        XCTAssertTrue(sources.waitForExistence(timeout: 10), "the IA's page has no Sources")
        XCTAssertTrue(el("page-source").exists, "Sources lists no paper")
        let count = app.staticTexts["page-sources-count"].firstMatch
        XCTAssertTrue(count.exists && count.label == "0 of 1 read", "Sources doesn't say 0 of 1 read: \(count.exists ? count.label : "none")")
        shot("ia-sources")
        let read = app.buttons["page-source-read"].firstMatch
        XCTAssertTrue(read.exists, "no reading status on the source")
        read.tap()
        XCTAssertTrue(app.buttons["page-source-read"].firstMatch.label == "Reading" || app.staticTexts["Reading"].waitForExistence(timeout: 6),
                      "a tap didn't move it to Reading")
        // and back to To read for the next run (the folder is shared): reading → read → to read
        app.buttons["page-source-read"].firstMatch.tap()
        sleep(1)
        app.buttons["page-source-read"].firstMatch.tap()
    }

    func openLibrary() {
        if phone {
            let tab = app.tabBars.buttons["Subjects"].firstMatch
            if tab.waitForExistence(timeout: 5) { tab.tap() }
            let row = app.buttons["go-anywhere-row"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8), "no Go anywhere row on Subjects")
            row.tap()
        } else {
            let button = app.buttons["go-anywhere"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 8), "no Go anywhere button over the sidebar")
            button.tap()
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Go anywhere didn't open")
        field.tap()
        field.typeText("research library")
        let row = app.buttons["go-p-library"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "Go anywhere doesn't list the Research library")
        row.tap()
    }

    func testLibraryFindCiteAndReading() {
        openLibrary()
        let article = app.buttons["lib-paper-smith2021rates"].firstMatch
        XCTAssertTrue(article.waitForExistence(timeout: 10), "the library doesn't list the seeded article")
        XCTAssertTrue(app.buttons["lib-paper-atkins2018physical"].firstMatch.exists, "the library doesn't list the seeded book")
        shot("list")

        // a tag narrows it
        let ia = app.buttons["lib-tag-IA"].firstMatch
        XCTAssertTrue(ia.waitForExistence(timeout: 5), "no IA tag")
        ia.tap()
        XCTAssertTrue(app.buttons["lib-paper-atkins2018physical"].firstMatch.waitForNonExistence(timeout: 5), "the IA tag still lists the textbook")
        ia.tap()

        // the paper's page: its APA reference and reading status with Undo
        article.tap()
        let apa = el("lib-cite-apa")
        XCTAssertTrue(apa.waitForExistence(timeout: 8), "the paper's page has no APA reference")
        let ref = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Smith, J. A., & Rao, P. (2021).")).firstMatch
        XCTAssertTrue(ref.waitForExistence(timeout: 5), "the APA reference isn't Smith, J. A., & Rao, P. (2021)…")
        shot("paper")
        let read = el("lib-read").buttons["Read"].firstMatch
        XCTAssertTrue(read.waitForExistence(timeout: 5), "no Read in the reading switch")
        read.tap()
        let undo = app.buttons["lib-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 8), "marking it read gave no Undo")
        shot("marked-read")
        undo.tap()
        XCTAssertTrue(el("lib-read").buttons["To read"].firstMatch.waitForExistence(timeout: 5), "no To read after Undo")
        sleep(1)
        XCTAssertTrue(el("lib-read").buttons["To read"].firstMatch.isSelected, "Undo didn't put it back to To read")
    }
}

class LibraryPhoneTests: LibraryPadTests {
    override class var forPhone: Bool { true }
}

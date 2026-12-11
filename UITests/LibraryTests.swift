// covers: Sources/Study/LibraryView.swift, NC/PaperCite.swift, Sources/Study/StudyViews.swift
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

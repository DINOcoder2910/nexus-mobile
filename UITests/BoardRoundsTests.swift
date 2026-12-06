// covers: Sources/Boards/BoardBar+Modes.swift, Sources/Boards/BoardController+Pages.swift, Sources/Boards/LastBoard.swift, Sources/Boards/BoardShortcuts.swift
import XCTest

/// The Dec 5 2026 canvas review rounds on the iPad's board: ‹ 1 of 2 › beside Close (the notebook folder's previous and next page
/// one tap away, + on the last), Recent in the title menu (a board opened last anywhere, without closing this one), and the board
/// you had open coming back when Nexus starts again (iPadOS closing it in the background used to land on Today). On the nested
/// notebooks of `-NexusTestNestedNotebooks`: Week 1 holds Calorimetry and Enthalpy of combustion. `-NexusTestReopenBoard` lets
/// this test use the reopening (other tests never see a board from an earlier one). Screenshots "board-rounds-…" in the log.
final class BoardRoundsTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("the iPad's board bar") }
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    var title: XCUIElement { app.buttons["board-title"].firstMatch }

    func waitTitle(_ name: String, _ why: String) {
        let e = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", name), object: title)
        XCTAssertEqual(XCTWaiter().wait(for: [e], timeout: 20), .completed, why)
    }

    func launch(dark: Bool) {
        app.launchArguments = ["-NexusTestNestedNotebooks", "-NexusTestReopenBoard"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        launch(dark: dark)
        // (a board from an earlier run may come back first: close it)
        if title.waitForExistence(timeout: 8) { app.buttons["Close the board"].firstMatch.tap(); sleep(1) }
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 20), "the sidebar isn't up")
        sleep(1)

        let field = app.textFields["notebook-find"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no find field at the top of the sidebar")
        field.tap()
        field.typeText("calor")
        let calorimetry = app.collectionViews.firstMatch.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Calorimetry")).firstMatch
        XCTAssertTrue(calorimetry.waitForExistence(timeout: 20), "Calorimetry wasn't found")
        calorimetry.tap()
        waitTitle("Calorimetry", "Calorimetry didn't open")
        sleep(1)

        // ‹ 1 of 2 ›: › goes to the next page in its place; on the last page › is + (New page)
        let place = app.buttons["board-page-place"].firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 10), "no page arrows beside Close")
        XCTAssertEqual(place.label, "Page 1 of 2")
        XCTAssertFalse(app.buttons["board-page-prev"].firstMatch.isEnabled, "‹ on the first page should be off")
        shot("board-rounds-arrows-\(mode)")
        // (train 2, Dec 5: the first › tapped a second after the board opened did nothing once, the bar still settling;
        // a second tap tells a lost tap from a broken arrow, and the toast says why when there is one)
        app.buttons["board-page-next"].firstMatch.tap()
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "Enthalpy of combustion"), object: title)
        if XCTWaiter().wait(for: [moved], timeout: 8) != .completed {
            shot("board-rounds-next-lost-\(mode)")
            app.buttons["board-page-next"].firstMatch.tap()
        }
        let toast = app.descendants(matching: .any)["board-toast"].firstMatch
        waitTitle("Enthalpy of combustion", "› didn't open the next page (toast: \(toast.exists ? toast.label : "none"))")
        XCTAssertTrue(app.buttons["board-page-new"].firstMatch.waitForExistence(timeout: 10), "no + on the last page")
        XCTAssertEqual(app.buttons["board-page-place"].firstMatch.label, "Page 2 of 2")
        sleep(1)
        shot("board-rounds-last-page-\(mode)")

        // the title menu's Recent: the board before, one tap away
        title.tap()
        let recent = app.buttons["Recent"].firstMatch
        if !recent.waitForExistence(timeout: 5) { title.tap() }
        XCTAssertTrue(recent.waitForExistence(timeout: 5), "no Recent in the title menu")
        recent.tap()
        let back = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Calorimetry")).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 10), "Calorimetry isn't in Recent")
        sleep(1)
        shot("board-rounds-recent-\(mode)")
        back.tap()
        waitTitle("Calorimetry", "Recent didn't open Calorimetry")

        // Nexus closed with the board open (as iPadOS does in the background): it comes back at the next start
        sleep(1)
        app.terminate()
        launch(dark: dark)
        waitTitle("Calorimetry", "the board open when Nexus closed didn't come back")
        sleep(1)
        shot("board-rounds-reopened-\(mode)")

        // closed on purpose: the next start is on Today
        app.buttons["Close the board"].firstMatch.tap()
        sleep(1)
        app.terminate()
        launch(dark: dark)
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 20), "the sidebar isn't up")
        sleep(3)
        XCTAssertFalse(title.exists, "a board closed on purpose came back")
    }

    func testBoardRoundsLight() { run(dark: false) }
}

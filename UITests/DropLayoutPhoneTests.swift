// covers: Sources/Screens/{DropView,DropDesk,DropRow,DropSide,DropBand}.swift, Sources/Habits/SortIt.swift, Sources/Kit/Panes.swift, NC/{DropPlace,DropMap,PanesPlan}.swift
import XCTest

/// Drop as redrawn on the iPhone (DropLayoutTests' twin): the list, and a file as a page that asks and undoes from there. Screenshots
/// "drop-phone-…".
final class DropLayoutPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    private func item(_ name: String) -> XCUIElement { app.buttons["drop-item-\(name)"].firstMatch }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestDrop"] + more)
        app.openPlace("drop", "go-p-drop")
        XCTAssertTrue(app.buttons["drop-choose"].firstMatch.waitForExistence(timeout: 15), "Drop didn't open")
    }
    /// the list builds only the rows on screen: short held drags down to it
    private func reach(_ e: XCUIElement) {
        var tries = 0
        while !(e.exists && e.isHittable) && tries < 8 {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
            tries += 1
        }
        XCTAssertTrue(e.exists && e.isHittable, "\(e) isn't in the list")
    }
    private func pick(_ name: String) {
        reach(item(name))
        item(name).tap()
        XCTAssertTrue(app.buttons["drop-open"].firstMatch.waitForExistence(timeout: 8), "a tap didn't open \(name)'s page")
        sleep(1)
    }

    func testListPageAndUndo() {
        open(["-NexusTestDark"])
        tableShot("drop-phone-normal-dark")
        reach(item("Redox notes.pdf"))
        tableShot("drop-phone-normal-dark-rows")
        pick("Physics data.csv")
        tableShot("drop-phone-normal-dark-picked")
        // a question asked on the file's page comes up over it
        let task = app.buttons["drop-task-btn"].firstMatch
        reach(task)
        task.tap()
        XCTAssertTrue(app.alerts.textFields.firstMatch.waitForExistence(timeout: 8), "A new task didn't ask on the file's page")
        app.alerts.buttons["Cancel"].firstMatch.tap()
        // one press puts it in its class: the page closes, and Undo brings the file back into the list
        app.buttons["drop-guess"].firstMatch.tap()
        XCTAssertTrue(app.buttons["drop-open"].firstMatch.waitForNonExistence(timeout: 8), "the page stayed open on a file that went")
        let undo = app.buttons["toast-drop-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "putting it in its class has no Undo")
        undo.tap()
        reach(item("Physics data.csv"))
        XCTAssertFalse(app.buttons["drop-open"].firstMatch.exists, "Undo opened the page by itself")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        reach(item("Redox notes.pdf"))
        tableShot("drop-phone-compact-dark-rows")
    }

    func testPhotoLight() {
        open()
        pick("IMG_0042.jpg")
        tableShot("drop-phone-normal-light-photo")
        XCTAssertTrue(app.buttons["drop-copy"].firstMatch.exists && app.buttons["drop-delete"].firstMatch.exists, "the photo's page has no Copy or Delete at its foot")
    }
}

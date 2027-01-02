// covers: Sources/Common/{ChecklistSheets,ChecklistStore,PanelChecklist,CaptureSheet}.swift, NC/Checklists.swift
import XCTest
import UIKit

/// Checklists he keeps (Jan 2 2027, the laptop's): a task captured with Exam bag has its items as subtasks; its panel's Checklist adds
/// Packing once, saves the steps under a name, and the editor changes that list and deletes it. Each run makes a task and a list of its
/// own (the sample folder is shared by the tests on one simulator). Screenshots "checklists-…" ("phone-" on the iPhone, where
/// `ChecklistsKeptPhoneTests` runs it).
class ChecklistsKeptTests: XCTestCase {
    var app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func openTasks(dark: Bool) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestLongToast"] + (dark ? ["-NexusTestDark"] : [])
        if phone { app.launchArguments += PhoneFolds.open }
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
        if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
            more.tap()
            let row = app.buttons["Tasks"].firstMatch
            var tries = 0
            while !row.waitForExistence(timeout: 2) && tries < 6 { app.swipeUp(); tries += 1 }
            row.tap()
        } else {
            let row = app.staticTexts["Tasks"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 20), "the sidebar isn't up")
            row.tap()
        }
        XCTAssertTrue(el("tasks").waitForExistence(timeout: 15), "the Tasks screen isn't up")
        sleep(2)
    }

    /// A menu's row by how its words start (its ids can go missing, and a second line joins its label).
    func choose(_ words: String) {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6), "no “\(words)” in the menu")
        row.tap()
        sleep(1)
    }

    func bar(_ words: String) {
        let said = app.staticTexts.matching(NSPredicate(format: "identifier == 'undo-bar-words' AND label CONTAINS %@", words)).firstMatch
        XCTAssertTrue(said.waitForExistence(timeout: 10), "the bar doesn't say “\(words)”")
    }

    func openMenu() {
        // the bar of the step before lies over the panel's foot: a tap meant for Checklist pressed its Undo
        let shut = app.buttons["Dismiss"].firstMatch
        if el("undo-bar-words").exists && shut.exists { shut.tap() }
        let menu = el("panel-checklists")
        XCTAssertTrue(slideTask(to: menu, in: app), "no Checklist beside the add line")
        menu.tap()
        sleep(1)
    }

    /// Captures a task with Exam bag picked, and opens it.
    func captured(_ title: String, _ mode: String) {
        app.tapNewTask()
        let field = el("capture-field")
        XCTAssertTrue(field.waitForExistence(timeout: 8), "capture didn't open")
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 8) // (coming up, it closed the menu just opened)
        sleep(1)
        let pick = el("capture-checklist")
        XCTAssertTrue(pick.waitForExistence(timeout: 5), "no Checklist among capture's options")
        pick.tap()
        choose("Exam bag")
        XCTAssertTrue(el("capture-checklist-chip").waitForExistence(timeout: 5), "the picked list has no chip")
        field.tap()
        field.typeText(title)
        sleep(1)
        XCTAssertTrue(el("capture-checklist-chip").exists, "typing took the picked list off")
        shot("checklists-capture-\(mode)")
        app.buttons["Add"].firstMatch.tap()
        bar("with Exam bag")
        let close = app.buttons["Close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "capture has no Close")
        close.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 8), "capture didn't close")
        sleep(1)
        let open = el("toast-added-open")
        XCTAssertTrue(open.waitForExistence(timeout: 8), "the bar has no Open")
        open.tap()
        XCTAssertTrue(el("panel-title").waitForExistence(timeout: 8), "the task didn't open")
        XCTAssertTrue(app.staticTexts["0 of 7 done"].firstMatch.waitForExistence(timeout: 8), "the list's 7 items aren't its steps")
    }

    func testAddSaveEditAndDelete() {
        openTasks(dark: false)
        let title = "Goa trip \(Int(Date().timeIntervalSince1970) % 100000)"
        captured(title, "light")

        // Packing from the panel, then again: nothing twice
        openMenu()
        shot("checklists-menu-light")
        choose("Packing")
        bar("Added 8 from Packing")
        XCTAssertTrue(app.staticTexts["0 of 15 done"].firstMatch.waitForExistence(timeout: 8), "Packing's 8 top items didn't join the 7")
        shot("checklists-added-light")
        openMenu()
        choose("Packing")
        bar("Packing is already on this task")

        // the steps saved as a list of his own
        openMenu()
        choose("Save these as")
        XCTAssertTrue(el("checklist-save-name").waitForExistence(timeout: 8), "no name asked")
        shot("checklists-save-light")
        el("checklist-save").tap()
        XCTAssertTrue(el("checklist-save-name").waitForNonExistence(timeout: 8), "it didn't save")

        // the editor: a line added, then the list deleted
        openMenu()
        choose("Edit checklists")
        let row = app.buttons.matching(NSPredicate(format: "identifier == 'checklist-row' AND label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "the saved list isn't among them")
        shot("checklists-lists-light")
        row.tap()
        let items = app.textViews["checklist-items"].firstMatch
        XCTAssertTrue(items.waitForExistence(timeout: 8), "the list's page didn't open")
        shot("checklists-editor-light")
        items.tap()
        items.typeText("Sunglasses (5m)\n")
        el("checklist-save").tap()
        bar("Changed the checklist")
        XCTAssertTrue(row.waitForExistence(timeout: 8), "saving didn't go back to the lists")
        row.tap()
        XCTAssertTrue(items.waitForExistence(timeout: 8), "the list's page didn't open again")
        XCTAssertTrue(((items.value as? String) ?? "").contains("Sunglasses"), "the added line wasn't kept")
        let delete = el("checklist-delete")
        var tries = 0
        while !(delete.exists && delete.isHittable) && tries < 5 {
            app.textFields["checklist-name"].firstMatch.swipeUp(velocity: .slow)
            tries += 1
        }
        delete.tap()
        bar("Deleted the checklist")
        XCTAssertTrue(row.waitForNonExistence(timeout: 8), "the deleted list is still there")
        el("checklists-done").tap()
    }

    func testDark() {
        openTasks(dark: true)
        captured("Exam day \(Int(Date().timeIntervalSince1970) % 100000)", "dark")
        openMenu()
        shot("checklists-menu-dark")
        choose("Packing")
        bar("Added 8 from Packing")
        shot("checklists-added-dark")
        openMenu()
        choose("Edit checklists")
        let row = app.buttons.matching(NSPredicate(format: "identifier == 'checklist-row' AND label BEGINSWITH 'Packing'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "no Packing among the lists")
        row.tap()
        XCTAssertTrue(el("checklist-items").waitForExistence(timeout: 8), "Packing's page didn't open")
        shot("checklists-editor-dark")
    }
}

final class ChecklistsKeptPhoneTests: ChecklistsKeptTests {
    override class var forPhone: Bool { true }
}

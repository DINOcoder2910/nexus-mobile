// covers: Sources/Shell/FilePicker.swift, Sources/Shell/NotebookPage.swift, Sources/Common/PdfPage.swift, NC/PdfSharpness.swift, Sources/Boards/BoardImage.swift, @notebooks, @boardbar
import XCTest

/// The Files picker for a PDF must open and close without freezing the app (Nov 12: pressing a PDF button showed an empty picker
/// and the whole app hung). Each test opens one of the app's PDF pickers, waits, cancels it, and checks the app still answers.
/// The cloud run (ui-check.yml) samples the app's main thread while this runs, so a hang shows where it is stuck.
final class PdfPickerTests: XCTestCase {
    let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launch()
        step("launched")
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap(); step("sample data made") }
    }

    func step(_ s: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(s)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = s
        a.lifetime = .keepAlways
        add(a)
    }

    /// A notebook to work in, opened on its page.
    func openNotebook(_ name: String) {
        let make = app.buttons["New notebook…"]
        var tries = 0
        // clear of the sidebar's foot: under its two rows of places a row can still say it is hittable, and the tap opens one of them
        let foot = app.buttons["sidebar-History"].firstMatch
        func clear() -> Bool { make.isHittable && (!foot.exists || make.frame.maxY < foot.frame.minY - 60) }
        while !clear() && tries < 10 { app.collectionViews.firstMatch.swipeUp(); tries += 1 }
        XCTAssertTrue(make.waitForExistence(timeout: 10), "no New notebook… row")
        make.tap()
        let alert = app.alerts.firstMatch
        // a tap while the sidebar is still moving can be lost: once more
        if !alert.waitForExistence(timeout: 5) { make.tap() }
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.textFields.firstMatch.typeText(name)
        alert.buttons["Make"].tap()
        let row = app.staticTexts[name].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the new notebook isn't in the sidebar")
        row.tap()
        step("notebook page")
    }

    /// The picker is up: wait a little, cancel it, and the app must answer again.
    func pickerCloses(_ what: String) {
        step(what + ": asked")
        sleep(6)
        step(what + ": after 6 s")
        let cancel = app.buttons["Cancel"].firstMatch
        let shown = cancel.waitForExistence(timeout: 20)
        step(what + ": cancel shown \(shown)")
        XCTAssertTrue(shown, "the picker never showed its Cancel button")
        let t0 = Date()
        cancel.tap()
        step(what + ": cancelled after \(Int(Date().timeIntervalSince(t0))) s")
    }

    /// The freeze recorder writes a report (the cloud run prints it from the simulator's data folder).
    func testZFreezeIsRecorded() {
        app.terminate()
        app.launchArguments = ["-NexusTestStall"]
        app.launch()
        sleep(20)
        step("after the test stall")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
    }

    func testNotebookFromAPdf() {
        openNotebook("PDF test")
        let new = app.buttons["New"].firstMatch
        XCTAssertTrue(new.waitForExistence(timeout: 10))
        new.tap()
        app.buttons["From a PDF…"].firstMatch.tap()
        pickerCloses("From a PDF")
        XCTAssertTrue(new.waitForExistence(timeout: 10))
        XCTAssertTrue(new.isHittable, "the notebook page doesn't answer after the picker")
        new.tap()
        XCTAssertTrue(app.buttons["Blank board"].firstMatch.waitForExistence(timeout: 10), "the New menu doesn't open after the picker")
        step("New menu works after")
    }

    /// New › From a PDF… makes a board from the PDF picked in Files (Dec 12: "no way to put PDFs in" on the iPad): the picked
    /// file comes from -NexusTestPickFile (FilePicker.swift), and its board opens with the PDF on it.
    func testNotebookFromAPdfMakesABoard() {
        app.terminate()
        app.launchArguments = ["-NexusTestPickFile"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        openNotebook("Picked PDFs")
        let new = app.buttons["New"].firstMatch
        XCTAssertTrue(new.waitForExistence(timeout: 10))
        new.tap()
        app.buttons["From a PDF…"].firstMatch.tap()
        step("From a PDF picked")
        let insert = app.buttons["Insert"].firstMatch
        XCTAssertTrue(insert.waitForExistence(timeout: 20), "the board made from the picked PDF didn't open")
        step("board from the picked PDF")
    }

    func testBoardPdfPrintout() {
        openNotebook("Printout test")
        let new = app.buttons["New"].firstMatch
        XCTAssertTrue(new.waitForExistence(timeout: 10))
        new.tap()
        app.buttons["Blank board"].firstMatch.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.textFields.firstMatch.typeText("Board one")
        alert.buttons["Make"].tap()
        let insert = app.buttons["Insert"].firstMatch
        XCTAssertTrue(insert.waitForExistence(timeout: 15), "the board's Insert button isn't there")
        step("board open")
        insert.tap()
        app.buttons["PDF printout…"].firstMatch.tap()
        pickerCloses("PDF printout")
        XCTAssertTrue(insert.waitForExistence(timeout: 10))
        insert.tap()
        XCTAssertTrue(app.buttons["PDF printout…"].firstMatch.waitForExistence(timeout: 10), "the Insert menu doesn't open after the picker")
        step("Insert menu works after")
    }
}

// covers: Sources/Reports/*.swift, Resources/Tools/reports.html
import XCTest
import UIKit

/// Reports (Dec 22 2026, the laptop's live reports): the empty start, the sample, a report made from a picked sheet (FilePicker hands an
/// invented tea shop's CSV over under -NexusTestPickFile), its report as a page and slides, the list's line about it, and Put away with
/// Undo. The page itself is tested in nexus (desktop/tests/reports.mjs "reports pad"). Screenshots are "reports-…" (iPad) and
/// "phone-reports-…" (iPhone).
class ReportsPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestPickFile"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up after the sample data")
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-reports-" : "reports-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// something on the page, by its words (a tab, a button: the web view gives each its own kind)
    func onPage(_ words: String) -> XCUIElement {
        app.webViews.firstMatch.descendants(matching: .any).matching(NSPredicate(format: "label == %@", words)).firstMatch
    }

    func openReports() {
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            if tab.waitForExistence(timeout: 5) { tab.tap() }
            let row = app.buttons["launch-search"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8), "no Find on Go")
            row.tap()
        } else {
            let button = app.buttons["go-anywhere"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 8), "no Go anywhere button over the sidebar")
            button.tap()
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText("reports")
        let b = app.buttons["go-p-reports"].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), "the box doesn't list Reports")
        b.tap()
        XCTAssertTrue(el("report-sample").waitForExistence(timeout: 12), "Reports didn't open")
    }

    /// back to the list, by the bar's own button (the first one in it that is left of the title)
    func back() {
        let b = app.navigationBars.buttons["Reports"].firstMatch
        if b.waitForExistence(timeout: 4) { b.tap() } else { app.navigationBars.buttons["Back"].firstMatch.tap() }
    }

    func testAReportFromASheet() {
        openReports()
        shot("1-start")
        el("report-sample").tap()
        XCTAssertTrue(onPage("Dashboard").waitForExistence(timeout: 20), "the sample didn't draw")
        sleep(2)
        shot("2-sample")
        back()
        let new = el("report-new")
        XCTAssertTrue(new.waitForExistence(timeout: 8), "not back on the list")
        new.tap()
        // the page says which report it made once the sheet is read
        let at = app.staticTexts.matching(NSPredicate(format: "identifier == 'report-at' AND label BEGINSWITH 'report tea-shop'")).firstMatch
        XCTAssertTrue(at.waitForExistence(timeout: 20), "the sheet didn't become a report")
        let id = String(at.label.dropFirst("report ".count))
        XCTAssertTrue(onPage("Report").waitForExistence(timeout: 10), "its dashboard didn't draw")
        sleep(2)
        shot("3-dashboard")
        onPage("Report").tap()
        XCTAssertTrue(onPage("Slides").waitForExistence(timeout: 8), "the month's report didn't open")
        sleep(2)
        shot("4-report")
        onPage("Slides").tap()
        sleep(3)
        shot("5-slides")
        back()
        let row = el("report-row-\(id)")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the new report isn't in the list")
        XCTAssertTrue(row.label.contains("October 2026"), "its row doesn't say its month: \(row.label)")
        shot("6-list")
        row.tap()
        XCTAssertTrue(onPage("Numbers").waitForExistence(timeout: 20), "it didn't open again")
        onPage("Numbers").tap()
        let away = onPage("Put this report away")
        XCTAssertTrue(away.waitForExistence(timeout: 8), "no Put away under Numbers")
        shot("7-numbers")
        // it is the page's last row: on the iPhone it can lie under the bar of tabs, and the tap then opens Today (Dec 24)
        app.swipeUp()
        shot("8-put-away")
        away.tap()
        XCTAssertTrue(el("report-sample").waitForExistence(timeout: 10), "Put away didn't go back to the list")
        XCTAssertTrue(row.waitForNonExistence(timeout: 8), "it is still in the list")
        let undo = el("report-away-undo")
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo")
        undo.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Undo didn't put it back")
    }
}

class ReportsPhoneTests: ReportsPadTests {
    override class var forPhone: Bool { true }
}

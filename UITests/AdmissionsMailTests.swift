// covers: Sources/Applications/AdmissionsMail.swift, Sources/Applications/ApplicationsView.swift, Sources/Screens/TodayView.swift
import XCTest

/// Admissions mail on the iPad (Dec 9 2026, the laptop's AppsMail.tsx): every school's email as dated
/// cards under the schools with Add task (Undo in the toast), and one school's own on its page with its decision day. The mail is the
/// G14's, asked through the hub: `-NexusTestMail` answers from the pretend mailbox. Screenshots "pad-admissions-…" are for the ship
/// it. Skips itself on the iPhone.
final class AdmissionsMailTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func testAdmissionsMailCardsAndDecisionDay() {
        app.launchArguments = ["-NexusTestMail"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the sidebar isn't up")
        // (no decision-day card on Today: his Dec 9 no, "I want to check it myself on the portal")
        let row = app.buttons["Applications"].firstMatch.exists ? app.buttons["Applications"].firstMatch : app.staticTexts["Applications"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the sidebar has no Applications")
        row.tap()
        // it stands under the schools
        let list = el("apps-schools")
        XCTAssertTrue(list.waitForExistence(timeout: 15), "Applications didn't open")
        var looks = 0
        while !el("apps-mail").waitForExistence(timeout: 3) && looks < 6 { list.swipeUp(); looks += 1 }
        XCTAssertTrue(el("apps-mail").exists, "no Admissions mail under the schools")
        XCTAssertTrue(el("am-card-missing").exists, "no Something missing card")
        XCTAssertTrue(el("am-news").exists, "news isn't folded under one line")
        sleep(1)
        shot("pad-admissions-tracker")
        let add = app.buttons.matching(identifier: "am-add").firstMatch
        XCTAssertTrue(add.exists, "the missing card offers no Add task")
        var down = 0
        while !add.isHittable && down < 4 { list.swipeUp(); sleep(1); down += 1 }
        add.tap()
        XCTAssertTrue(el("am-added").waitForExistence(timeout: 10), "Add didn't make it a task")
        shot("pad-admissions-added")

        app.openSchoolPage("northwestern")
        let mail = el("school-mail")
        var n = 0
        while !mail.waitForExistence(timeout: 3) && n < 4 { app.swipeUp(); n += 1 }
        XCTAssertTrue(mail.exists, "Northwestern's page has no Admissions mail")
        XCTAssertTrue(el("school-decides").exists || el("school-results-day").exists || el("school-results-set").exists, "no decision day on the school's page")
        if !mail.isHittable { app.swipeUp() }
        sleep(1)
        shot("pad-admissions-school")
    }
}

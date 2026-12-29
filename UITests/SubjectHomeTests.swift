// covers: Sources/Shell/SubjectHome.swift, Sources/Shell/SubjectPage.swift, Sources/Shell/ClassHome.swift, Sources/Shell/ClassSide.swift, Packages/NexusCore/Sources/NexusCore/SubjectFeed.swift, Sources/Mail/MailService.swift
import XCTest

/// A class's Home on the iPad (Dec 12 2026, the laptop's "Rethink the subject pages", his pick "A: Class home"): the first part is
/// called Home and has, beside its tasks and pages, what its teachers sent (mail, school mail, the class chat) and its files in Drive, read on
/// the G14 through the hub: `-NexusTestMail` answers from the pretend mailbox and Drive. A Drive file's + makes a task from it.
/// Screenshots "pad-subject-home…" are for the ship it. Skips itself on the iPhone.
final class SubjectHomeTests: XCTestCase {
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

    func testClassHomeShowsTeachersAndDrive() {
        app.launchArguments = ["-NexusTestMail"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the sidebar isn't up")
        let sidebar = app.collectionViews["Sidebar"].exists ? app.collectionViews["Sidebar"] : app.collectionViews.firstMatch
        let name = sidebar.staticTexts["Chemistry HL"].firstMatch
        var n = 0
        while !(name.exists && name.isHittable) && n < 10 { sidebar.swipeUp(velocity: .slow); n += 1 }
        XCTAssertTrue(name.waitForExistence(timeout: 10) && name.isHittable, "can't reach Chemistry HL in the sidebar")
        name.tap()
        // the first part is Home on a class
        XCTAssertTrue(app.buttons["Home"].firstMatch.waitForExistence(timeout: 15) || app.staticTexts["Home"].firstMatch.exists,
                      "a class's first part isn't called Home")
        let feed = app.descendants(matching: .any).matching(identifier: "feed-row")
        XCTAssertTrue(feed.firstMatch.waitForExistence(timeout: 20), "no From your teachers rows on Chemistry HL's Home")
        XCTAssertEqual(feed.count, 3, "the teachers' mail, school mail and the class chat should all show")
        XCTAssertTrue(app.staticTexts["Redox practice set"].firstMatch.exists, "Ms Rao's mail isn't in From your teachers")
        let drive = app.descendants(matching: .any).matching(identifier: "drive-file")
        XCTAssertTrue(drive.firstMatch.waitForExistence(timeout: 15), "no In Drive files on Chemistry HL's Home")
        XCTAssertTrue(el("drive-folder").exists, "the class's Drive folder isn't offered")
        sleep(1)
        shot("pad-subject-home")
        // a file's +: make a task from it
        let more = app.buttons.matching(identifier: "drive-more").firstMatch
        n = 0
        while !more.isHittable && n < 8 { app.swipeUp(velocity: .slow); n += 1 }
        more.tap()
        let make = app.buttons["Make a task from it"].firstMatch
        XCTAssertTrue(make.waitForExistence(timeout: 10), "a Drive file's + has no Make a task from it")
        sleep(1)
        shot("pad-subject-home-drive-menu")
        make.tap()
        XCTAssertTrue(app.staticTexts["Added “Go through R3.1 Proton transfer slides” to Chemistry HL"].firstMatch.waitForExistence(timeout: 10),
                      "Make a task didn't say it added one")
        shot("pad-subject-home-task-made")
    }
}

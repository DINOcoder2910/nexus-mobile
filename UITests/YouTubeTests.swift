// covers: Sources/YouTube/**, NC/YouTube.swift
import XCTest
import UIKit

/// YouTube on the iPad (this class) and the iPhone (YouTubePhoneTests), on the page `-NexusTestYouTube` opens instead of youtube.com
/// (Sources/YouTube/YouTubeView.swift YouTubeFake, shaped as YouTube's watch page): the video's title, its transcript read from
/// the page's own panel, a line tapped going to its second, Snap saving the frame onto the subject's Videos board, picked lines
/// added as one block, the description with its chapters, and the board opened. "youtube-…" / "phone-youtube-…" screenshots are
/// in ui-check's log, light and dark.
class YouTubeTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func launch(dark: Bool) {
        app.launchArguments = ["-NexusTestYouTube"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 5) { sample.tap() }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "sample data didn't open on Today")
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// YouTube from the sidebar's foot (the iPad) or More (the iPhone).
    func openYouTube() {
        if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 20), "no Go tab")
            more.tap()
        }
        let row = el("sidebar-youtube")
        // Go's grid builds its tiles only as they scroll near: swipe before asking for it
        _ = (phone ? app.buttons["launch-search"] : row).waitForExistence(timeout: 15)
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 8 {
            if app.tables.firstMatch.exists { app.tables.firstMatch.swipeUp() } else { (app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app as XCUIElement).swipeUp() }
            swipes += 1
        }
        XCTAssertTrue(row.exists, "no YouTube in the sidebar")
        row.tap()
    }

    /// Waits until `e`'s label holds `text`.
    func waitLabel(_ e: XCUIElement, _ text: String, _ timeout: TimeInterval = 10) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if e.exists && e.label.contains(text) { return true }
            usleep(250_000)
        }
        return false
    }

    func testYouTube() { flow(dark: false) }
    func testYouTubeDark() { flow(dark: true) }

    func flow(dark: Bool) {
        let tag = dark ? "dark" : "light"
        launch(dark: dark)
        openYouTube()
        let title = el("yt-title")
        XCTAssertTrue(waitLabel(title, "Vectors in 3D", 20), "the video's title isn't beside it")
        // the transcript from the page's own panel
        let line = el("yt-line-2")
        XCTAssertTrue(line.waitForExistence(timeout: 20), "no transcript")
        XCTAssertTrue(el("yt-line-3").exists, "the transcript's last line is missing")
        line.tap()
        let snap = el("yt-snap")
        XCTAssertTrue(waitLabel(snap, "2:16", 30), "tapping a line didn't go to its second (\(snap.label))")
        sleep(1)
        shot("youtube-1-transcript-\(tag)")
        if dark { return }

        // Snap: the frame onto Chemistry HL's Videos board
        snap.tap()
        let said = el("yt-said")
        // (the page's web view makes each query slow: generous waits)
        XCTAssertTrue(waitLabel(said, "saved to Vectors in 3D", 40), "Snap didn't save (\(said.exists ? said.label : "nothing said"))")
        // the strip of this visit's frames (the iPad: the iPhone leaves it out for room)
        if !phone { XCTAssertTrue(el("yt-snaps").waitForExistence(timeout: 10), "the snapped frame isn't in the strip") }

        // two lines picked and added as one block (the iPhone's shorter list scrolled back to its top first)
        if phone { el("yt-lines").swipeDown() }
        let pick0 = el("yt-pick-0"), pick1 = el("yt-pick-1")
        XCTAssertTrue(pick0.waitForExistence(timeout: 10), "no + on the first line")
        pick0.tap()
        // the list redraws after the first pick: let it settle, and tap the second again if the count stays at one
        _ = waitLabel(el("yt-picked"), "1 picked", 10)
        XCTAssertTrue(pick1.waitForExistence(timeout: 10), "no + on the second line")
        pick1.tap()
        if !waitLabel(el("yt-picked"), "2 picked", 8) && pick1.exists { pick1.tap() }
        XCTAssertTrue(waitLabel(el("yt-picked"), "2 picked", 30), "the picks aren't counted")
        el("yt-add-lines").tap()
        XCTAssertTrue(waitLabel(said, "2 lines added to Vectors in 3D", 40), "the lines weren't added (\(said.label))")
        shot("youtube-2-saved")

        // the description and its chapters
        let about = app.segmentedControls.buttons["Description"].firstMatch
        XCTAssertTrue(about.waitForExistence(timeout: 5), "no Description tab")
        about.tap()
        XCTAssertTrue(el("yt-chapter-1").waitForExistence(timeout: 15), "no chapters")
        XCTAssertTrue(waitLabel(el("yt-desc"), "Lines and planes", 30), "no description")
        el("yt-chapter-2").tap()
        XCTAssertTrue(waitLabel(snap, "10:02", 30), "a chapter didn't go to its second")
        shot("youtube-3-description")

        // the board the frame and the lines went on
        let open = el("yt-open-board")
        XCTAssertTrue(open.waitForExistence(timeout: 15), "no Open for the board")
        open.tap()
        sleep(3)
        shot("youtube-4-board")
    }
}

final class YouTubePhoneTests: YouTubeTests {
    override class var forPhone: Bool { true }
}

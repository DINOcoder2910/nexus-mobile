// covers: Sources/Studio/*.swift, Sources/Common/TestHooks+Studio.swift, NC/Studio.swift, UITests/StudioFilm/*
import XCTest
import UIKit

/// Studio's films (Dec 22 2026): the list, a film watched, a comment at a moment, a clip picked and trimmed by its end, one taken out,
/// Undo and Put back, the whole screen, and a vertical film. -NexusTestStudio (TestHooks+Studio.swift) puts the films there from this
/// bundle. What was written to this device's notes file is read back by the app itself and said in "studio-lines". Screenshots are
/// "studio-…" (iPad) and "phone-studio-…" (iPhone).
class StudioPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    override func tearDown() {
        XCUIDevice.shared.appearance = .light
        super.tearDown()
    }

    func start(_ films: String, dark: Bool = false, friend: Bool = false) {
        app.launchArguments = ["-NexusTestStudio", films] + (dark ? ["-NexusTestDark"] : []) + (friend ? ["-NexusTestStudioFriend"] : [])
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-studio-" : "studio-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func openStudio() {
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            if tab.waitForExistence(timeout: 8) { tab.tap(); usleep(400_000); tab.tap() }
            let row = app.buttons["launch-search"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8), "no Find on Go")
            row.tap()
        } else {
            let button = app.buttons["go-anywhere"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 12), "no Go anywhere button over the sidebar")
            button.tap()
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText("studio")
        let b = app.buttons["go-p-studio"].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), "the box doesn't list Studio")
        b.tap()
    }

    /// waits for what an element says
    func says(_ id: String, _ words: String, _ why: String, timeout: TimeInterval = 8) {
        let hit = app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", id, words)).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: timeout), "\(why); it says: \(app.staticTexts[id].firstMatch.exists ? app.staticTexts[id].firstMatch.label : "nothing")")
    }

    /// what is cut on screen, and what the notes file has
    func cuts() -> (shown: String, saved: String) {
        let line = app.staticTexts["studio-lines"].firstMatch
        guard line.waitForExistence(timeout: 5) else { return ("none", "nothing") }
        let words: String = line.label
        let parts: [String] = words.components(separatedBy: " saved ")
        guard parts.count == 2 else { return (words, "") }
        let shown: String = parts[0].replacingOccurrences(of: "cuts", with: "").trimmingCharacters(in: .whitespaces)
        let saved: String = parts[1].components(separatedBy: "comments")[0].trimmingCharacters(in: .whitespaces)
        return (shown, saved)
    }

    func testAFilmWatchedCommentedOnAndTrimmed() {
        start(Bundle(for: StudioPadTests.self).bundlePath)
        openStudio()
        let film = app.buttons["studio-film-harbour"].firstMatch
        XCTAssertTrue(film.waitForExistence(timeout: 12), "the film isn't in the list")
        XCTAssertTrue(film.label.contains("1 open comment"), "its tile doesn't say what waits: \(film.label)")
        // (on the iPhone it is below the screen, and not made yet)
        if !phone { XCTAssertTrue(app.buttons["studio-film-rehearsal"].firstMatch.label.contains("on its way"), "a film without its picture doesn't say so") }
        sleep(2)
        shot("1-list")
        film.tap()
        XCTAssertTrue(app.buttons["studio-piece-c1@0"].firstMatch.waitForExistence(timeout: 15), "the film didn't open")
        says("studio-length", "0:12 long", "it doesn't say how long it is")
        sleep(2)
        shot("2-film")

        // into the film by the strip, then a frame on
        let strip = app.buttons["studio-piece-c2@90"].firstMatch
        let grip = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(CGVector(dx: -60, dy: 0)))
        sleep(1)
        let time = app.staticTexts["studio-time"].firstMatch
        XCTAssertFalse(time.label.hasPrefix("0:00.0"), "the strip didn't move the film: \(time.label)")
        app.buttons["studio-on"].firstMatch.tap()

        // a comment there
        let say = el("studio-say")
        XCTAssertTrue(say.waitForExistence(timeout: 5), "no box for a comment")
        say.tap()
        say.typeText("Hold this a little longer")
        shot("3-comment")
        app.buttons["studio-say-send"].firstMatch.tap()
        says("studio-lines", "comments 2", "the comment wasn't written")
        sleep(1)

        // the first clip, its end dragged in
        app.buttons["studio-piece-c1@0"].firstMatch.tap()
        let end = el("studio-trim-end")
        XCTAssertTrue(end.waitForExistence(timeout: 5), "no ends on the picked clip")
        says("studio-picked", "Morning harbour, 3.0 s", "it doesn't say which clip is picked")
        shot("4-picked")
        let hold = end.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        hold.press(forDuration: 0.2, thenDragTo: hold.withOffset(CGVector(dx: -40, dy: 0)))
        says("studio-length", "shorter", "the drag didn't trim it")
        let trimmed = cuts()
        XCTAssertTrue(trimmed.shown.hasSuffix("-90"), "the end of the first clip isn't what was cut: \(trimmed.shown)")
        XCTAssertEqual(trimmed.shown, trimmed.saved, "the notes file has something else")
        says("studio-waiting", "Your laptop makes the same cuts", "it doesn't say what the laptop does")
        shot("5-trimmed")

        // the second one out, back by Undo, out again
        app.buttons["studio-piece-c2@90"].firstMatch.tap()
        app.buttons["studio-remove"].firstMatch.tap()
        let back = app.buttons["studio-back-c2@90"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 6), "what was taken out isn't there to put back")
        XCTAssertTrue(cuts().saved.hasSuffix("-180"), "the notes file doesn't have the clip taken out: \(cuts().saved)")
        sleep(1)
        shot("6-removed")
        app.buttons["tool-undo"].firstMatch.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 6), "Undo didn't bring it back")
        XCTAssertEqual(cuts().saved, trimmed.saved, "Undo isn't in the notes file")
        app.buttons["tool-redo"].firstMatch.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 6), "Redo did nothing")
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 6), "Put back did nothing")

        app.buttons["studio-full"].firstMatch.tap()
        let close = app.buttons["studio-full-close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 6), "the whole screen didn't open")
        sleep(1)
        shot("8-full")
        close.tap()
        XCTAssertTrue(app.buttons["studio-play"].firstMatch.waitForExistence(timeout: 6), "not back on the film's page")
        app.buttons["studio-play"].firstMatch.tap()
        let was: String = time.label
        sleep(2)
        XCTAssertNotEqual(time.label, was, "it doesn't play")
    }

    /// a friend's comment points at something in the picture, and so can his
    func testAFriendsCommentPointsAndSoDoesHis() {
        start(Bundle(for: StudioPadTests.self).bundlePath, friend: true)
        openStudio()
        let film = app.buttons["studio-film-harbour"].firstMatch
        XCTAssertTrue(film.waitForExistence(timeout: 12), "the film isn't in the list")
        film.tap()
        XCTAssertTrue(app.buttons["studio-piece-c1@0"].firstMatch.waitForExistence(timeout: 15), "the film didn't open")
        sleep(2)
        let screen = el("studio-screen"), pin = el("studio-pin")
        XCTAssertFalse(pin.exists, "a pin before any comment was picked")
        let hers = app.buttons["studio-comment-kyra1"].firstMatch
        XCTAssertTrue(hers.waitForExistence(timeout: 6), "her comment isn't there")
        XCTAssertTrue(hers.label.contains("Kyra"), "it doesn't say who said it: \(hers.label)")
        if phone { app.swipeUp() }
        // her words are hers: only Answer
        app.buttons["studio-comment-more-kyra1"].firstMatch.tap()
        let answer = app.buttons["Answer"].firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 5), "no Answer for a friend's comment")
        XCTAssertFalse(app.buttons["Edit"].firstMatch.exists, "a friend's words can be changed")
        XCTAssertFalse(app.buttons["Delete"].firstMatch.exists, "a friend's comment can be deleted")
        answer.tap()
        let cancel = app.buttons["studio-say-cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "no box for the answer")
        sleep(1)
        cancel.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "the keyboard stays")
        hers.tap()
        XCTAssertTrue(pin.waitForExistence(timeout: 5), "no pin where her comment points")
        if phone { app.swipeDown() }
        sleep(1)
        let box = screen.frame
        XCTAssertEqual(pin.frame.midX, box.minX + box.width * 0.25, accuracy: 4, "the pin isn't where she pointed, across")
        XCTAssertEqual(pin.frame.midY, box.minY + box.height * 0.75, accuracy: 4, "the pin isn't where she pointed, down")
        shot("11-friend-pin")

        // his own: written, and the picture pressed
        let say = el("studio-say")
        say.tap()
        XCTAssertTrue(app.staticTexts["studio-point"].firstMatch.waitForExistence(timeout: 5), "it doesn't say that he can point")
        say.typeText("Crop this out")
        sleep(1)
        screen.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.4)).tap()
        XCTAssertTrue(app.buttons["studio-point-off"].firstMatch.waitForExistence(timeout: 5), "the press on the picture didn't point")
        XCTAssertEqual(app.buttons["studio-play"].firstMatch.label, "Play", "the press played the film")
        shot("12-pointing")
        app.buttons["studio-say-send"].firstMatch.tap()
        says("studio-lines", "comments 3", "the comment wasn't written")
        let line: String = app.staticTexts["studio-lines"].firstMatch.label
        let spots: [String] = (line.components(separatedBy: " spots ").last ?? "").components(separatedBy: " ")
        XCTAssertEqual(spots.count, 2, "the notes file doesn't have both spots: \(line)")
        XCTAssertTrue(spots.contains { $0.hasPrefix("0.6") || $0.hasPrefix("0.59") }, "his spot isn't where he pressed: \(line)")

        // not writing any more: a press plays, and no pin stays over a film that plays
        sleep(1)
        screen.tap()
        XCTAssertTrue(pin.waitForNonExistence(timeout: 5), "the pin stays while it plays")
        XCTAssertEqual(app.buttons["studio-play"].firstMatch.label, "Stop", "a press on the picture doesn't play it any more")
    }

    func testAVerticalFilmAndNoneAtAll() {
        start(Bundle(for: StudioPadTests.self).bundlePath)
        openStudio()
        let film = app.buttons["studio-film-story"].firstMatch
        XCTAssertTrue(film.waitForExistence(timeout: 12), "the vertical film isn't in the list")
        film.tap()
        XCTAssertTrue(app.buttons["studio-piece-s1@0"].firstMatch.waitForExistence(timeout: 15), "it didn't open")
        sleep(2)
        shot("9-vertical")
        app.terminate()
        start(Bundle(for: StudioPadTests.self).bundlePath, dark: true)
        openStudio()
        let harbour = app.buttons["studio-film-harbour"].firstMatch
        XCTAssertTrue(harbour.waitForExistence(timeout: 12), "the film isn't in the list in the dark")
        harbour.tap()
        let clip = app.buttons["studio-piece-c1@0"].firstMatch
        XCTAssertTrue(clip.waitForExistence(timeout: 15), "it didn't open in the dark")
        clip.tap()
        // (nothing of the app's own over the box for a comment: Feedback sat on its send button)
        let send = app.buttons["studio-say-send"].firstMatch, feedback = app.buttons["feedback-button"].firstMatch
        if feedback.exists { XCTAssertFalse(feedback.frame.intersects(send.frame), "Feedback covers the comment's send button") }
        sleep(2)
        shot("7-dark")
        app.terminate()
        start("none")
        openStudio()
        XCTAssertTrue(app.staticTexts["No films here yet"].firstMatch.waitForExistence(timeout: 10), "an empty Studio doesn't say how a film gets here")
        shot("10-empty")
    }
}

class StudioPhoneTests: StudioPadTests {
    override class var forPhone: Bool { true }
}

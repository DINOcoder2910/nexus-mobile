import XCTest
@testable import NexusCore

final class DayPageWordsTests: XCTestCase {
    func testTheFileAndItsCheckIn() throws {
        let v = try JSONValue.parse(##"{"day":"2026-12-05","path":"journal/2026-12-05.md","words":"Ideas","checkin":"# 2026-12-05\n\nA good day.\nQuiet.\n\nMood: calm"}"##)
        let p = try XCTUnwrap(DayPageFile(v))
        XCTAssertEqual(p.words, "Ideas")
        XCTAssertEqual(p.checkin, "A good day.\nQuiet.\n\nMood: calm")
        XCTAssertEqual(p.summary, "A good day.\nQuiet.")
        let none = try XCTUnwrap(DayPageFile(JSONValue.parse(#"{"day":"2026-12-06","words":"","checkin":null}"#)))
        XCTAssertNil(none.checkin)
        XCTAssertEqual(none.path, "journal/2026-12-06.md")
        XCTAssertNil(try DayPageFile(JSONValue.parse("{}")))
    }

    func testTheDaysWithAPageAndALink() throws {
        let v = try JSONValue.parse(#"{"days":[{"day":"2026-12-05","page":true,"checkin":false},{"day":"2026-12-04","page":false,"checkin":true}]}"#)
        XCTAssertEqual(DayPageFile.days(v), ["2026-12-05"])
        XCTAssertEqual(DayPageFile.link("2025-12-26"), "[Fri 26 Dec 2025](nexus-date:2025-12-26)")
        XCTAssertEqual(WrittenWords.url("nexus-date:2025-12-26").flatMap { NexusLinkTarget.read($0.absoluteString) }, .dayPage("2025-12-26"))
    }

    func testASaveSaysWhatItBeganFrom() throws {
        var w = DayPageWords("one")
        XCTAssertNil(w.begin())
        w.text = "one\n"
        XCTAssertNil(w.begin(), "an empty line at the end is nothing to save")
        w.text = "one two"
        let s = try XCTUnwrap(w.begin())
        XCTAssertEqual([s.words, s.was], ["one two", "one"])
        w.landed(sent: s.words, now: "one two")
        XCTAssertFalse(w.unsaved)
    }

    func testAnotherDevicesWordsComeInWithASave() {
        var w = DayPageWords("one")
        w.text = "one two"
        _ = w.begin()
        w.landed(sent: "one two", now: "zero\none two")
        XCTAssertEqual(w.text, "zero\none two")
        XCTAssertFalse(w.unsaved)
        // typed on while it was saved: his words stay, and the next save began from what was sent
        w.text += "!"
        _ = w.begin()
        w.text += "?"
        w.landed(sent: "zero\none two!", now: "theirs\nzero\none two!")
        XCTAssertEqual(w.text, "zero\none two!?")
        XCTAssertEqual(w.begin()?.was, "zero\none two!")
    }

    func testReadAgain() {
        var w = DayPageWords("one")
        w.take("theirs", asked: w.turn)
        XCTAssertEqual(w.text, "theirs")
        XCTAssertFalse(w.unsaved)
        w.text = "mine"
        w.take("other", asked: w.turn)
        XCTAssertEqual(w.text, "mine", "what is typed and not saved stays")
        let asked = w.turn
        _ = w.begin()
        w.take("other", asked: asked)
        w.landed(sent: "mine", now: "mine")
        w.take("theirs", asked: asked)
        XCTAssertEqual(w.text, "mine", "a reading from before the save is old")
    }

    func testAFailedSaveKeepsTheWords() {
        var w = DayPageWords("one")
        w.text = "two"
        _ = w.begin()
        w.failed()
        XCTAssertTrue(w.unsaved)
        XCTAssertEqual(w.begin()?.was, "one")
    }
}

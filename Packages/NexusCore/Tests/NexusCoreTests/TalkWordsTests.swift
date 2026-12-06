import XCTest
@testable import NexusCore

/// Talk to Claude's own words, as the laptop's talkwords.ts reads them (nexus desktop/tests/cases: talk).
final class TalkWordsTests: XCTestCase {
    func testASendWordCountsOnlyAlone() {
        XCTAssertEqual(TalkWords.read("Go."), .send(rest: ""))
        XCTAssertEqual(TalkWords.read("Okay, send it please."), .send(rest: ""))
        XCTAssertEqual(TalkWords.read("What's due for my IA? Go."), .send(rest: "What's due for my IA?"))
        XCTAssertEqual(TalkWords.read("I need to go to the shop"), .words("I need to go to the shop"))
        XCTAssertEqual(TalkWords.read("Over.", words: ["done"]), .words("Over."))
        XCTAssertEqual(TalkWords.read("Done", words: ["done"]), .send(rest: ""))
    }

    func testTheCommands() {
        XCTAssertEqual(TalkWords.read("Scratch that."), .scratch)
        XCTAssertEqual(TalkWords.read("OK start over"), .clear)
        XCTAssertEqual(TalkWords.read("Stop listening."), .stop)
        XCTAssertEqual(TalkWords.read("  "), .words(""))
        XCTAssertEqual(TalkWords.join(["Plan my  week", " around the mock "]), "Plan my week around the mock")
    }

    func testWhatIsReadAloud() {
        XCTAssertEqual(TalkWords.speakable("## Today\n- **Redox** set, see [the sheet](https://x.example)\n```\ncode\n```\nDone."),
                       "Today Redox set, see the sheet Done.")
    }
}

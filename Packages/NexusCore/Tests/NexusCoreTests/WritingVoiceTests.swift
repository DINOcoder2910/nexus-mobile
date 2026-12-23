import XCTest
@testable import NexusCore

final class WritingVoiceTests: XCTestCase {
    private let page = """
    ---
    updated: "2026-12-07T08:00"
    learned: 2
    ---
    # My writing voice

    Short and warm.

    ## Formal
    To teachers.
    - Opens with "Hi Ms Rao,"
    > I'll send the lab tomorrow.

    ## Casual
    To friends.

    ## Never
    - "delve"

    ## Learned from
    - Lab email

    """

    private func parsed(tones: [String] = ["Formal", "Casual"]) -> WritingVoice.Page {
        WritingVoice.Page(.object([("text", .string(page)), ("intro", .string("Short and warm.")),
                                   ("tones", .array(tones.map { .object([("name", .string($0)), ("text", .string("To someone."))]) })),
                                   ("never", .array([.string("delve")])), ("learned", .number(2)), ("updated", .string("2026-12-07T08:00")),
                                   ("habits", .object([("words", .number(400)), ("sentence", .number(11.2)), ("contractions", .number(2)), ("dashes", .number(0)), ("exclaims", .null)]))]))
    }

    func testOneToneChangesAndTheRestStays() throws {
        let t = try XCTUnwrap(WritingVoice.setTone(page, "Formal", to: "To colleges.\n## Not a tone"))
        XCTAssertEqual(t, page.replacingOccurrences(of: "To teachers.\n- Opens with \"Hi Ms Rao,\"\n> I'll send the lab tomorrow.", with: "To colleges.\n### Not a tone"))
        XCTAssertNil(WritingVoice.setTone(page, "School", to: "x"))
    }

    func testAToneIsAddedBeforeNeverAndTakenOffAgain() {
        let t = WritingVoice.addTone(page, " School ", "Essays.")
        XCTAssertTrue(t.contains("To friends.\n\n## School\nEssays.\n\n## Never\n"), t)
        XCTAssertEqual(WritingVoice.removeTone(t, "School"), page)
        XCTAssertNil(WritingVoice.removeTone(page, "Never"), "the Never list isn't a tone")
        XCTAssertTrue(WritingVoice.addTone("# My writing voice\n", "School", "Essays.").hasSuffix("\n\n## School\nEssays.\n"))
    }

    func testNames() {
        XCTAssertNil(WritingVoice.nameProblem("School", in: parsed()))
        XCTAssertNotNil(WritingVoice.nameProblem(" ", in: parsed()))
        XCTAssertNotNil(WritingVoice.nameProblem("formal", in: parsed()))
        XCTAssertNotNil(WritingVoice.nameProblem("never", in: parsed()))
    }

    func testNeverList() {
        XCTAssertEqual(WritingVoice.setNever(page, ["delve", "kindly"]), page.replacingOccurrences(of: "- \"delve\"", with: "- \"delve\"\n- \"kindly\""))
        let none = page.replacingOccurrences(of: "## Never\n- \"delve\"\n\n", with: "")
        XCTAssertEqual(WritingVoice.setNever(none, ["delve"]), page)
    }

    func testThePageInWords() {
        let p = parsed()
        XCTAssertEqual(p.learnedLine, "Learned from 2 pieces · 2026-12-07 · about 11 words a sentence · contractions often · no long dashes")
        XCTAssertTrue(p.forClaude.contains("## Never\n- \"delve\"") && p.forClaude.hasPrefix("Short and warm.\n\n## Formal\n"))
        XCTAssertFalse(WritingVoice.Page(.object([("none", .bool(true)), ("tones", .array([]))])).ready)
        XCTAssertEqual(WritingVoice.Tone(name: "x", text: "To a.\n\n- b\n> c").lines, [.plain("To a."), .bullet("b"), .quote("c")])
    }

    func testFirstTicks() {
        let p = (0..<20).map { WritingVoice.Piece(id: "m\($0)", title: "", kind: .email, sub: "") } + [.init(id: "b", title: "", kind: .board, sub: "")]
        XCTAssertEqual(WritingVoice.firstTicks(p).count, 12)
        XCTAssertEqual(WritingVoice.firstTicks([p[0], p[20]]), ["m0", "b"], "board text when there is little else")
    }

    func testOwnWordsLeaveOutTheMailUnderIt() {
        func words(_ k: String, _ t: String) -> String { WritingVoice.ownWords(.object([(k, .string(t))])) }
        XCTAssertEqual(words("text", "Hi, thanks!\n> quoted\n\nOn Mon, Ben wrote:\n> old"), "Hi, thanks!")
        XCTAssertEqual(words("html", "<p>Hi</p>See you &amp; Ben<br>Soon"), "Hi\n\nSee you & Ben\nSoon")
    }

    func testCheckMarksByScalars() throws {
        let v = try JSONValue.parse(#"{"flags":[{"words":"delve","start":2,"end":7,"why":"On your Never list","kind":"never"},{"words":"truly","start":8,"end":13,"why":"Empty","kind":"praise"}],"fits":false,"aiTells":1}"#)
        let c = WritingVoice.Check(v)
        XCTAssertEqual(c.line, "1 thing reads as AI · 1 isn't like you")
        let m = WritingVoice.marked("👍 delve truly.", c.flags)
        XCTAssertEqual(m.map(\.text), ["👍 ", "delve", " ", "truly", "."])
        XCTAssertEqual(m.map(\.marked), [false, true, false, true, false])
        XCTAssertTrue(WritingVoice.fixPrompt(parsed(), tone: "Formal", text: "x", flags: c.flags).contains("- \"delve\" (On your Never list)"))
    }
}

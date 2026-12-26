import XCTest
@testable import NexusCore

/// English Paper 1 (EnglishPaper1.swift): a text type guide read as the laptop reads it (nexus englishtypes.rs, its
/// every_guide_reads_whole and a_kind_finds_its_guide cases), the Paper 1 texts in practice.yaml, a checked plan, and the board a
/// text is annotated on.
final class EnglishPaper1Tests: XCTestCase {
    let speech = """
    ---
    title: "Speech: the spoken word"
    group: persuade
    matches: [speech, address, talk]
    ---
    ## In short
    A text written to be heard. It moves a crowd towards a view.

    ## Look for
    ### Voice
    - The inclusive "we"
    - Direct address
    ### Shape
    - Repetition and the rule of three

    ## Questions to ask
    - Who is in the room, and who is not?

    ## Terms
    - anaphora · a phrase repeated at the start of lines · builds momentum
    - tricolon · a list of three · feels complete and memorable
    """

    func testAGuideReadsWhole() {
        let g = EnglishP1.parse(slug: "speech", text: speech)
        XCTAssertEqual(g.title, "Speech: the spoken word")
        XCTAssertEqual(g.group, "persuade")
        XCTAssertEqual(g.matches, ["speech", "address", "talk"])
        XCTAssertEqual(g.look.map(\.title), ["Voice", "Shape"])
        XCTAssertEqual(g.look[0].items, ["The inclusive \"we\"", "Direct address"])
        XCTAssertEqual(g.questions, ["Who is in the room, and who is not?"])
        XCTAssertEqual(g.terms.map(\.term), ["anaphora", "tricolon"])
        XCTAssertEqual(g.terms[0].effect, "builds momentum")
        XCTAssertEqual(g.sections.map(\.title), ["In short"], "the read sections aren't shown twice")
        XCTAssertEqual(g.lede, "A text written to be heard.")
        let own = EnglishP1.parse(slug: "my-zine", text: "## In short\nMine.\n")
        XCTAssertEqual(own.group, "other")
        XCTAssertEqual(own.title, "my zine")
    }

    func testAKindFindsItsGuide() {
        let gs = EnglishP1.sorted([
            EnglishP1.parse(slug: "my-zine", text: "---\ntitle: Zine\n---\n"),
            EnglishP1.parse(slug: "speech", text: speech),
            EnglishP1.parse(slug: "approach", text: "---\ntitle: \"Any text: the approach\"\ngroup: method\nmatches: []\n---\n"),
        ])
        XCTAssertEqual(gs.map(\.slug), ["approach", "speech", "my-zine"], "the laptop's order, then his own")
        XCTAssertEqual(EnglishP1.guideFor("Speech", gs)?.slug, "speech")
        XCTAssertEqual(EnglishP1.guideFor("A speech to the city council", gs)?.slug, "speech")
        XCTAssertNil(EnglishP1.guideFor("speeches", gs), "a whole word only")
        XCTAssertNil(EnglishP1.guideFor("", gs))
        let terms = EnglishP1.allTerms(gs + [EnglishP1.parse(slug: "x", text: "---\ntitle: X\n---\n## Terms\n- Anaphora · again · more\n")])
        XCTAssertEqual(terms.map(\.term), ["anaphora", "tricolon"])
        XCTAssertEqual(terms[0].guides, ["Speech: the spoken word", "X"])
        XCTAssertEqual(EnglishP1.find(terms, "memorable").map(\.term), ["tricolon"])
    }

    func testTheTextsAPlanAndTheBoard() throws {
        let yaml = """
        # English practice
        tasks:
          - id: t-20261201-1
            paper: 2
            text: How do two works show power?
          - id: t-20261201-2
            paper: 1
            title: A mayor's speech
            kind: speech
            literary: false
            passage: "Friends, we rebuild.\\nTogether."
            guiding: How does the speaker unite the city?
            source: "Found by Claude: J. Doe, City Post, 2025"
            url: https://example.test/rebuild
            added: 2026-12-01
          - id: t-20261202-1
            paper: 1
            title: "An appeal: clean water"
            kind: appeal
            images: [classes/english-sl/study/english/paper1/2026-12-02 appeal/1.png]
            added: 2026-12-02
          - id: t-20261202-2
            paper: 1
            title: empty
            added: 2026-12-02
        """
        let ts = try EnglishP1.parseTexts(yaml)
        XCTAssertEqual(ts.map(\.id), ["t-20261202-1", "t-20261201-2"], "Paper 1 only, newest first, an empty one left out")
        XCTAssertEqual(ts[1].passage, "Friends, we rebuild.\nTogether.")
        XCTAssertEqual(ts[1].url, "https://example.test/rebuild")
        XCTAssertFalse(ts[1].literary)
        XCTAssertEqual(ts[0].images.count, 1)
        XCTAssertThrowsError(try EnglishP1.parseTexts("tasks: [unclosed"))
        let old = EnglishP1.Question(id: "t-20261201-1", text: "How do two works show power?", added: "")
        XCTAssertEqual(EnglishP1.parseQuestions(yaml), [old], "the file's one Paper 2 question")
        let p2 = EnglishP1.parseQuestions(yaml + "\n  - id: q1\n    paper: 2\n    text: How do two works present power?\n    added: 2026-12-03\n  - id: q2\n    paper: 2\n    text: \"\"\n")
        XCTAssertEqual(p2, [EnglishP1.Question(id: "q1", text: "How do two works present power?", added: "2026-12-03"), old], "Paper 2 with words only, newest first")
        XCTAssertEqual(EnglishP1.parseQuestions("tasks: [unclosed"), [])

        XCTAssertEqual(EnglishP1.boardName(ts[0]), "t-20261202-1 An appeal  clean water.board".replacingOccurrences(of: "  ", with: " "))
        XCTAssertEqual(EnglishP1.boardFor(ts[1], names: ["t-20261201-2 a-mayor-s-speech.board", "t-20261201-20 other.board"]), "t-20261201-2 a-mayor-s-speech.board")
        XCTAssertNil(EnglishP1.boardFor(ts[0], names: ["t-20261202-10 x.board"]))
        XCTAssertEqual(EnglishP1.boardText(ts[1]), "**A mayor's speech** (speech)\n\n*How does the speaker unite the city?*\n\nFriends, we rebuild.  \nTogether.")

        let plan = EnglishP1.parsePlan("---\ntask: t-20261201-2\npaper: 1\nwritten: 2026-12-02\nminutes: 14\nverdict: strong\n---\n\n# A mayor's speech\n\n## Plan\nLine.\n", path: "p/2026-12-02 A mayor's speech.md")
        XCTAssertEqual(plan?.verdict, "strong")
        XCTAssertEqual(plan?.minutes, 14)
        XCTAssertEqual(plan?.title, "2026-12-02 A mayor's speech")
        XCTAssertTrue(plan?.body.hasPrefix("# A mayor's speech") ?? false)
    }
}

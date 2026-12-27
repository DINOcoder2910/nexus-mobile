import XCTest
@testable import NexusCore

/// English A on the iPhone and iPad (English.swift): the laptop's files read as the laptop reads them (nexus desktop/backend/src/
/// english.rs and englishskills.rs), the quote bank filtered and mapped, the Quotes deck made as the laptop makes it, a skill's
/// standing by the laptop's rule (its own unit test's cases), and the focus written back.
final class EnglishTests: XCTestCase {
    let works = """
    # English A: the works you study.
    course: language and literature
    level: SL
    works:
      - id: white-tiger
        title: The White Tiger
        author: Aravind Adiga
        parts: Night
        themes: [the Rooster Coop, servitude, light and darkness]
        characters: [Balram, Ashok]
      - id: reluctant-fundamentalist
        title: The Reluctant Fundamentalist
        author: Mohsin Hamid
        parts: Chapter
        themes: [identity, belonging]
        characters: [Changez, Erica]
    """
    let quotes = """
    quotes:
      - id: q1
        work: white-tiger
        text: The coop keeps every hen watching the blade, and none of them tries the door.
        where: Night 2
        page: 15
        speaker: Balram
        themes: [the Rooster Coop, servitude]
        characters: [Balram]
        techniques: [metaphor]
      - id: q2
        work: white-tiger
        text: In the city the lights never go out, and the dark is only moved somewhere else.
        where: Night 3
        themes: [light and darkness]
        characters: [Balram]
        learn: false
      - id: q3
        work: reluctant-fundamentalist
        text: I was never a fundamentalist, only a reluctant one
        where: Chapter 2
        cue: what Changez says he is
        themes: [identity]
        characters: [Changez]
    """

    func testWorksAndQuotesReadAsTheLaptopWritesThem() throws {
        let h = try XCTUnwrap(English.parseWorks(works))
        XCTAssertEqual(h.courseName, "English A: Language and Literature SL")
        XCTAssertEqual(h.works.map(\.id), ["white-tiger", "reluctant-fundamentalist"])
        XCTAssertEqual(h.works[1].parts, "Chapter")
        XCTAssertEqual(h.works[0].characters, ["Balram", "Ashok"])
        let qs = try English.parseQuotes(quotes)
        XCTAssertEqual(qs.count, 3)
        XCTAssertEqual(qs[0].page, "15")
        XCTAssertEqual(qs[0].place, "Night 2")
        XCTAssertEqual(qs[1].learn, false)
        XCTAssertEqual(qs[2].learn, true)
        XCTAssertThrowsError(try English.parseQuotes("quotes: [a, b"))
    }

    func testTheBankFilteredAndMapped() throws {
        let h = try XCTUnwrap(English.parseWorks(works))
        let qs = try English.parseQuotes(quotes)
        XCTAssertEqual(English.filter(qs, .init(work: "white-tiger")).map(\.id), ["q1", "q2"])
        XCTAssertEqual(English.filter(qs, .init(theme: "identity")).map(\.id), ["q3"])
        XCTAssertEqual(English.filter(qs, .init(character: "Balram", words: "BLADE")).map(\.id), ["q1"])
        XCTAssertEqual(English.filter(qs, .init(words: "metaphor")).map(\.id), ["q1"], "its techniques are searched too")
        let m = English.map(h.works[0], qs)
        XCTAssertEqual(m.columns, ["Night 1", "Night 2", "Night 3"])
        XCTAssertEqual(m.rows.first { $0.name == "Balram" }?.counts, [0, 1, 1])
        XCTAssertEqual(m.rows.first { $0.name == "servitude" }?.counts, [0, 1, 0])
        XCTAssertEqual(m.rows.filter(\.character).map(\.name), ["Balram", "Ashok"])
        XCTAssertEqual(English.partNumber("Chapter 12"), 12)
    }

    func testTheQuotesDeckAsTheLaptopMakesIt() throws {
        let h = try XCTUnwrap(English.parseWorks(works))
        let text = try XCTUnwrap(English.deckText(try English.parseQuotes(quotes), works: h.works))
        let p = StudyDeck.parse(text, fileId: English.deckId)
        let deck = try XCTUnwrap(p.deck, p.error ?? "")
        XCTAssertEqual(deck.id, "english-quotes")
        XCTAssertEqual(deck.title, "Quotes")
        XCTAssertEqual(deck.cards.map(\.id), ["q1", "q3"], "a quote taken out of the deck isn't a card")
        XCTAssertEqual(deck.cards[0].front, "The White Tiger · Night 2 · Balram on the Rooster Coop, servitude")
        XCTAssertEqual(deck.cards[0].back, "The coop keeps every hen watching the blade, and none of them tries the door.")
        XCTAssertEqual(deck.cards[1].front, "The Reluctant Fundamentalist · what Changez says he is", "the cue is the front when there is one")
        XCTAssertEqual(deck.groups.map(\.title), ["The White Tiger", "The Reluctant Fundamentalist"])
        XCTAssertNil(English.deckText([], works: h.works))
    }

    func testAMarkedEssayReadFromItsFrontMatter() throws {
        let text = """
        ---
        task: q-abc
        paper: 2
        written: 2026-11-25
        words: 812
        minutes: 98
        marks:
          A: 7
          B: 6
          C: 3
          D: 4
          total: 20
          max: 30
        ---

        # Paper 2

        **20/30**
        """
        let e = try XCTUnwrap(English.parseEssay(text, path: "classes/english-sl/study/english/essays/2026-11-25 Paper 2 In what ways.md"))
        XCTAssertEqual(e.paper, 2)
        XCTAssertEqual(e.total, 20)
        XCTAssertEqual(e.max, 30)
        XCTAssertEqual(e.minutes, 98)
        XCTAssertEqual(e.title, "2026-11-25 Paper 2 In what ways")
        XCTAssertTrue(e.body.hasPrefix("# Paper 2"))
        XCTAssertNil(English.parseEssay("no front matter", path: "x.md"))
    }

    // englishskills.rs a_skill_stands_by_its_recent_evidence_the_teacher_counting_twice, case for case
    func testASkillStandsByItsRecentEvidenceTheTeacherCountingTwice() {
        func o(_ kind: String, _ source: String) -> English.Evidence { .init(skill: "effects", kind: kind, source: source) }
        XCTAssertEqual(English.standing([]), .none)
        XCTAssertEqual(English.standing([o("strength", "claude")]), .mixed)
        XCTAssertEqual(English.standing([o("strength", "claude"), o("strength", "claude")]), .strength)
        XCTAssertEqual(English.standing([o("strength", "teacher")]), .strength, "the teacher counts twice")
        XCTAssertEqual(English.standing([o("weakness", "claude")]), .work)
        XCTAssertEqual(English.standing([o("strength", "claude"), o("strength", "claude"), o("weakness", "claude"), o("weakness", "claude")]), .work, "the last two weak")
        XCTAssertEqual(English.standing([o("strength", "claude"), o("strength", "claude"), o("weakness", "teacher")]), .mixed)
        XCTAssertEqual(English.standing(Array(repeating: o("weakness", "claude"), count: 12) + Array(repeating: o("strength", "claude"), count: 10)), .strength, "only the last 10 count")
    }

    func testTheSkillsPageAndTheFocus() throws {
        let fb = """
        # English skills
        items:
          - date: 2026-11-25
            source: claude
            piece: classes/english-sl/study/english/essays/a.md
            skill: question
            kind: weakness
            note: Answer the question in your first paragraph.
          - date: 2026-11-25
            source: claude
            piece: classes/english-sl/study/english/essays/b.md
            skill: question
            kind: weakness
            note: Answer the question in your first paragraph.
          - date: 2026-11-26
            source: teacher
            piece: classes/english-sl/study/english/samples/c.md
            skill: balance
            kind: weakness
            quote: ""
            note: Give Hamid as much depth as Adiga.
          - date: 2026-11-26
            source: teacher
            piece: classes/english-sl/study/english/samples/c.md
            skill: register
            kind: strength
            note: A clear, formal style.
        """
        let obs = try English.parseFeedback(fb)
        XCTAssertEqual(obs.count, 4)
        let focus = English.parseFocus("# English skills you are working on\nfocus:\n  - question\n  - made-up\n")
        XCTAssertEqual(focus, ["question"], "a skill Nexus doesn't know is dropped")
        let v = English.skillsView(obs, focus: focus)
        XCTAssertEqual(v.next, ["question", "balance"], "the focus first, then the newest")
        XCTAssertEqual(v.pieces, 3)
        let q = try XCTUnwrap(v.rows.first { $0.id == "question" })
        XCTAssertEqual(q.standing, .work)
        XCTAssertEqual(q.latest, ["Answer the question in your first paragraph."], "the same advice twice shows once")
        XCTAssertTrue(q.focus)
        XCTAssertEqual(v.rows.first { $0.id == "register" }?.standing, .strength)
        XCTAssertEqual(v.rows.first { $0.id == "balance" }?.fromTeacher, 1)
        XCTAssertEqual(v.rows.count, 13)
        XCTAssertEqual(English.toggled(["a", "b"], "c"), ["a", "b", "c"])
        XCTAssertNil(English.toggled(["a", "b", "c"], "d"), "at most three")
        XCTAssertEqual(English.toggled(["a", "b", "c"], "b"), ["a", "c"])
        XCTAssertEqual(English.parseFocus(English.focusText(["effects", "register"])), ["effects", "register"])
        XCTAssertTrue(English.focusText([]).contains("focus: []"))
    }

    /// The one table's columns and views, as the laptop's English.tsx has them.
    func testQuotesAsATable() throws {
        let home = try XCTUnwrap(English.parseWorks("works:\n  - id: tiger\n    title: The White Tiger\n    themes: [power]\n    characters: [Balram]\n  - id: persepolis\n    title: Persepolis\n"))
        let quotes = try English.parseQuotes("""
        quotes:
          - { id: q1, work: persepolis, text: one, where: Chapter 2, themes: [identity], learn: false }
          - { id: q2, work: tiger, text: two, where: Night 4, themes: [power, identity], characters: [Balram], speaker: Ashok, added: 2026-12-01 }
          - { id: q3, work: tiger, text: three, where: Night 2, page: 41, speaker: Balram }
        """)
        let rows = English.inOrder(quotes, home.works), columns = English.columns(rows, home.works)
        XCTAssertEqual(rows.map(\.id), ["q3", "q2", "q1"])
        XCTAssertEqual(columns.map(\.id), ["text", "work", "part", "themes", "characters", "learn", "note", "techniques", "speaker", "page", "added"])
        let ctx = TableRules.ready(columns, rows, today: "2026-12-26") { $0 }
        func shown(_ f: TableFilter) -> [String] { TableRules.look(rows, TableLook(filter: f), ctx).rows.map(\.id) }
        let views = Dictionary(uniqueKeysWithValues: English.views.map { ($0.id, TableRules.look(rows, $0.look, ctx)) })
        XCTAssertEqual(views["learning"]?.rows.map(\.id), ["q3", "q2"])
        XCTAssertEqual(views["theme"]?.groups?.map(\.name), ["power", "identity", "No theme"])
        // a square of the map; who says it is a character too
        XCTAssertEqual(shown(English.rules(.init(work: "tiger", theme: "power"))), ["q2"])
        XCTAssertEqual(shown(English.rules(.init(character: "Balram"))), ["q3", "q2"])
        XCTAssertEqual(rows.map { q in columns.last?.get(q) }, [TableValue.none, .text("2026-12-01"), TableValue.none])
    }
}

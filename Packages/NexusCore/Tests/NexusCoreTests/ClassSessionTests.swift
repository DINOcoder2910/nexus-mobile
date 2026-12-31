import XCTest
@testable import NexusCore

/// A class's review: every deck with cards due in one session (the laptop's Review with no deck).
final class ClassSessionTests: XCTestCase {
    private let T0: Int64 = 1_793_696_400_000
    private let MIN: Int64 = 60_000, DAY: Int64 = 86_400_000

    /// Two decks that use the same card ids, the second reversible, and a flip deck.
    private func decks() throws -> [StudySession.Asked] {
        let acids = "id: acids\ntitle: Acids\ncards:\n- {id: a, front: HCl, back: strong}\n- {id: b, front: HF, back: weak}\n- {id: new, front: HI, back: strong}\n"
        let ions = "id: ions\ntitle: Ions\nreversible: true\ncards:\n- {id: a, front: sulfate, back: SO₄²⁻}\n- {id: b, front: nitrate, back: NO₃⁻}\n"
        let es = "id: es\nflip: true\nreversible: true\ncards:\n- {id: a, front: la casa, back: the house, tags: [home]}\n- {id: b, front: el perro, back: the dog}\n"
        return [
            .init(try XCTUnwrap(StudyDeck.parse(acids).deck), mode: .flip),
            .init(try XCTUnwrap(StudyDeck.parse(ions).deck), mode: .type),
            .init(try XCTUnwrap(StudyDeck.parse(es).deck), mode: .type, show: .en)
        ]
    }
    private func card(_ inDays: Int64) -> SRSCard {
        SRSCard(state: .review, due: T0 + inDays * DAY, s: 6, d: 5, reps: 3, lapses: 0, last: T0 - 9 * DAY)
    }
    private func book() -> ReviewBook {
        var b = ReviewBook()
        b["acids", .forward, "a"] = card(-1); b["acids", .forward, "b"] = card(-3)
        b["ions", .forward, "a"] = card(-1); b["ions", .forward, "b"] = card(4); b["ions", .reverse, "a"] = card(-2)
        b["es", .forward, "b"] = card(-1)
        return b
    }
    /// "ions reverse a", the card he is at
    private func at(_ s: StudySession) -> String { "\(s.deck.id) \(s.dir.rawValue) \(s.card?.id ?? "-")" }
    private func next(_ s: inout StudySession, _ g: Int, _ now: Int64) {
        if s.cardMode == .type { s.submit("x") } else { s.reveal() }
        s.grade(g, now: now)
    }

    func testDeckByDeckEachItsOwnWay() throws {
        let decks = try decks(), book = book()
        var s = try XCTUnwrap(StudySession(dueIn: decks, book: book, now: T0))
        XCTAssertTrue(s.wholeClass)
        XCTAssertEqual(s.total, 5, "due cards only, no new ones")
        XCTAssertEqual(s.total, decks.reduce(0) { $0 + StudySession.due($1.deck, book, now: T0) }, "the round isn't the number on the button")
        XCTAssertEqual(Set(s.queue + [s.current ?? ""]).count, 5, "two cards share a key")
        var seen: [String] = []
        while s.phase != .end {
            seen.append(at(s) + " " + s.cardMode.rawValue)
            if s.deck.id == "ions" { XCTAssertEqual(s.side?.prompt, s.dir == .forward ? "sulfate" : "SO₄²⁻") }
            if s.deck.id == "es" { XCTAssertEqual(s.side?.prompt, "the dog") }
            next(&s, 4, T0)
        }
        XCTAssertEqual(seen, ["acids forward b flip", "acids forward a flip", "ions forward a type", "ions reverse a type", "es forward b flip"])
        XCTAssertEqual([s.done, s.right], [5, 5])
        XCTAssertEqual(s.deck.id, "es", "the end has no deck")
        XCTAssertNil(s.card)
        XCTAssertFalse(s.hasMore(T0), "new cards are no reason for another round of the class")
        XCTAssertEqual(s.nextDue(T0), "Next card due in 4 days.")
    }

    /// Each grade is the card's own: the same id in another deck, or the other way round, keeps its schedule.
    func testGradesStayApart() throws {
        var s = try XCTUnwrap(StudySession(dueIn: try decks(), book: book(), now: T0))
        next(&s, 4, T0); next(&s, 4, T0)
        XCTAssertEqual(at(s), "ions forward a")
        XCTAssertEqual(s.states["a"], card(-1), "acids' a changed ions' a")
        s.submit("SO4 2-")
        XCTAssertEqual(s.result, .right)
        let kept = try XCTUnwrap(s.grade(3, now: T0))
        XCTAssertEqual(kept.card, "a", "the card's own id is what is written")
        XCTAssertEqual(kept.state.log.last?.mode, "type")
        XCTAssertEqual(at(s), "ions reverse a")
        XCTAssertEqual(s.states["a"], card(-2), "forward changed reverse")
    }

    func testAgainComesBackBeforeTheEnd() throws {
        var s = try XCTUnwrap(StudySession(dueIn: try decks(), book: book(), now: T0))
        next(&s, 1, T0)
        XCTAssertEqual(at(s), "acids forward a")
        for _ in 0..<4 { next(&s, 4, T0 + MIN) }
        XCTAssertEqual(at(s), "acids forward b", "the missed card isn't asked again")
        XCTAssertEqual(s.cardMode, .flip)
        next(&s, 4, T0 + 12 * MIN)
        XCTAssertEqual(s.phase, .end)
        XCTAssertEqual([s.done, s.right], [6, 4])
    }

    /// With the queue empty, a learning card of the deck just graded that comes within 20 minutes is asked; another deck's is not.
    func testComingBackIsTheDeckJustGraded() throws {
        var soon = card(0); soon.state = .learning; soon.due = T0 + 10 * MIN
        var b = ReviewBook()
        b["acids", .forward, "a"] = card(-1); b["acids", .forward, "b"] = soon
        b["ions", .forward, "a"] = card(-1); b["ions", .forward, "b"] = soon
        var s = try XCTUnwrap(StudySession(dueIn: try decks(), book: b, now: T0))
        XCTAssertEqual(s.total, 2)
        next(&s, 4, T0); next(&s, 4, T0)
        XCTAssertEqual(at(s), "ions forward b")
        next(&s, 4, T0)
        XCTAssertEqual(s.phase, .end)
        XCTAssertFalse(s.hasMore(T0)); XCTAssertTrue(s.hasMore(T0 + 11 * MIN), "acids' b is due by then")
    }

    func testUndoGoesBackAcrossDecks() throws {
        var s = try XCTUnwrap(StudySession(dueIn: try decks(), book: book(), now: T0))
        let start = s
        var round = CardRound(s, now: T0)
        XCTAssertEqual(round.place(at: s.current, s.queue), "1 of 5")
        for _ in 0..<2 {
            let was = try XCTUnwrap(s.current)
            next(&s, 4, T0)
            round.answered(was, grade: 4, next: s.current, now: T0)
        }
        XCTAssertEqual(at(s), "ions forward a"); XCTAssertEqual(round.place(at: s.current, s.queue), "3 of 5")
        let back = try XCTUnwrap(s.undo())
        round.undo(now: T0)
        XCTAssertEqual([back.card, s.deck.id, s.dir.rawValue], ["a", "acids", "forward"], "the state would be put back in another deck")
        XCTAssertEqual(back.state, card(-1))
        XCTAssertEqual(s.cardMode, .flip); XCTAssertEqual(s.phase, .ask); XCTAssertEqual(round.place(at: s.current, s.queue), "2 of 5")
        s.undo()
        XCTAssertEqual(s.current, start.current); XCTAssertEqual(s.queue, start.queue); XCTAssertEqual(s.states, start.states)
        XCTAssertFalse(s.canUndo)
        // and from the end
        for _ in 0..<5 { next(&s, 4, T0) }
        XCTAssertEqual(s.phase, .end)
        s.undo()
        XCTAssertEqual(at(s), "es forward b")
    }

    /// Answer by is the deck's, both ways round, and no other deck's.
    func testAnswerByIsTheDecks() throws {
        var s = try XCTUnwrap(StudySession(dueIn: try decks(), book: book(), now: T0))
        next(&s, 4, T0)
        s.reveal(); s.answer(by: .mcq)
        XCTAssertEqual(s.mode, .flip); XCTAssertEqual(s.chosenMode, .mcq)
        s.grade(4, now: T0)
        XCTAssertEqual(at(s), "ions forward a"); XCTAssertEqual([s.mode, s.chosenMode], [.type, .type], "acids' choice went to ions")
        s.submit("x"); s.answer(by: .flip); s.grade(4, now: T0)
        XCTAssertEqual(at(s), "ions reverse a"); XCTAssertEqual(s.mode, .flip)
    }

    func testNothingDue() throws {
        XCTAssertNil(StudySession(dueIn: try decks(), book: ReviewBook(), now: T0))
        XCTAssertNil(StudySession(dueIn: [], book: book(), now: T0))
    }

    /// One deck's session keeps plain card ids, also one with a slash.
    func testOneDeckKeepsItsIds() throws {
        let d = try XCTUnwrap(StudyDeck.parse("id: d\ncards:\n- {id: 0/a, front: A, back: one}\n- {id: b, front: B, back: two}\n").deck)
        var s = try XCTUnwrap(StudySession(deck: d, dir: .forward, mode: .flip, newLimit: 5, states: [:], now: T0))
        XCTAssertFalse(s.wholeClass)
        XCTAssertEqual(s.current, "0/a"); XCTAssertEqual(s.card?.id, "0/a"); XCTAssertEqual(s.queue, ["b"])
        s.reveal()
        XCTAssertEqual(s.grade(4, now: T0)?.card, "0/a")
        XCTAssertTrue(s.hasMore(T0), "a new card is left")
    }
}

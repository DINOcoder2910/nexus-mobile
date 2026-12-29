import XCTest
@testable import NexusCore

final class CardRoundTests: XCTestCase {
    private let deck = """
    id: ions
    title: Ions
    reversible: true
    cards:
      - {id: a, front: A, back: "1"}
      - {id: b, front: B, back: "2"}
      - {id: c, front: C, back: "3"}
      - {id: d, front: D, back: "4"}
    """
    private func session(practise: Bool = false) throws -> StudySession {
        let d = try XCTUnwrap(StudyDeck.parse(deck, fileId: "ions").deck)
        return try XCTUnwrap(StudySession(deck: d, dir: .forward, mode: .flip, newLimit: 20, practise: practise, states: [:], now: 1_790_000_000_000))
    }

    /// A miss counts its card once: the place goes on, its piece is wrong, and it is said to come again.
    func testAMissCountsOnce() {
        var r = CardRound(cards: ["a", "b", "c"], now: 0)
        XCTAssertEqual(r.place(at: "a", ["b", "c"]), "1 of 3")
        XCTAssertEqual(r.pieces(at: "a"), [.now, .ahead, .ahead])
        r.answered("a", grade: 1, next: "b", now: 5_000)
        XCTAssertEqual(r.place(at: "b", ["c", "a"]), "2 of 3")
        XCTAssertEqual(r.again(at: "b", ["c", "a"]), 1)
        XCTAssertEqual(r.pieces(at: "b"), [.wrong, .now, .ahead])
        r.answered("b", grade: 3, next: "c", now: 9_000)
        r.answered("c", grade: 4, next: "a", now: 12_000)
        XCTAssertEqual(r.place(at: "a", []), "1 to see again")
        XCTAssertEqual(r.pieces(at: "a"), [.now, .right, .right])
        // right the second time: still a miss for the round
        r.answered("a", grade: 3, next: nil, now: 14_000)
        XCTAssertEqual([r.met, r.right, r.missed], [3, 2, 1])
        XCTAssertEqual(r.pieces(at: nil), [.wrong, .right, .right])
    }

    func testPace() {
        var r = CardRound(cards: (0..<20).map(String.init), now: 0)
        XCTAssertEqual(r.minutes(left: 20), 5)
        XCTAssertEqual(r.minutes(left: 1), 1)
        r.answered("0", grade: 3, next: "1", now: 60_000)
        r.answered("1", grade: 3, next: "2", now: 120_000)
        XCTAssertEqual(r.minutes(left: 18), 5, "two answers don't make a pace")
        // left lying for an hour: 90 seconds
        r.answered("2", grade: 3, next: "3", now: 120_000 + 3_600_000)
        XCTAssertEqual(r.minutes(left: 17), 20, "70 s a card")
        XCTAssertEqual(r.says(at: "3", (4..<20).map(String.init)), "4 of 20, about 20 minutes left")
    }

    func testUndo() {
        var r = CardRound(cards: ["a", "b"], now: 0)
        r.answered("a", grade: 1, next: "b", now: 1_000)
        r.undo(now: 2_000)
        XCTAssertEqual(r.place(at: "a", ["b"]), "1 of 2")
        XCTAssertEqual(r.met, 0)
        XCTAssertEqual(r.again(at: "a", ["b"]), 0)
    }

    /// A card learned earlier that comes due while he reviews joins the round.
    func testOneComesBack() {
        var r = CardRound(cards: ["a"], now: 0)
        r.answered("a", grade: 4, next: "z", now: 1_000)
        XCTAssertEqual(r.cards, ["a", "z"])
        XCTAssertEqual(r.place(at: "z", []), "2 of 2")
    }

    /// With the session that asks the cards.
    func testWithASession() throws {
        var s = try session()
        let now: Int64 = 1_790_000_000_000
        var r = CardRound(s, now: now)
        XCTAssertEqual(r.cards.count, 4)
        let missed = try XCTUnwrap(s.current)
        s.reveal()
        s.grade(1, now: now + 4_000)
        r.answered(missed, grade: 1, next: s.current, now: now + 4_000)
        XCTAssertEqual(r.says(at: s.current, s.queue), "2 of 4, about 1 minute left")
        XCTAssertEqual(r.again(at: s.current, s.queue), 1)
    }

    /// Typing or choosing from this card on; with the answer showing, from the next one.
    func testAnswerBy() throws {
        var s = try session(practise: true)
        XCTAssertNil(s.choices)
        s.answer(by: .mcq)
        XCTAssertEqual(s.mode, .mcq)
        XCTAssertNotNil(s.choices)
        s.pick(0)
        s.answer(by: .type)
        XCTAssertEqual(s.mode, .mcq)
        XCTAssertEqual(s.chosenMode, .type)
        s.grade(3, now: 1_790_000_005_000)
        XCTAssertEqual(s.mode, .type)
        XCTAssertNil(s.choices)
        XCTAssertFalse(s.cram)
    }

    func testPast() {
        XCTAssertNil(CardRound.seen(nil))
        XCTAssertNil(CardRound.seen(SRSCard()))
        XCTAssertEqual(CardRound.seen(SRSCard(state: .review, reps: 1)), "once")
        let c = SRSCard(state: .review, reps: 4, lapses: 1, log: [.init(at: 1, grade: 1, mode: "flip"), .init(at: 2, grade: 3, mode: "flip")])
        XCTAssertEqual(CardRound.seen(c), "4 times, forgotten once")
        XCTAssertEqual(CardRound.lastGrade(c), "good")
    }

    /// What is said about the deck folds before the decks do.
    func testColumns() {
        XCTAssertEqual(CardColumns.decks(1050, slim: false), CardColumns(decks: 264, about: 320))
        XCTAssertEqual(CardColumns.decks(880, slim: false), CardColumns(decks: 264, about: nil))
        XCTAssertEqual(CardColumns.decks(600, slim: false), CardColumns(decks: nil, about: nil))
        XCTAssertEqual(CardColumns.decks(1050, slim: true), CardColumns(decks: nil, about: nil))
        XCTAssertNil(CardColumns.review(834, slim: false).about)
        XCTAssertNotNil(CardColumns.review(1194, slim: false).about)
    }
}

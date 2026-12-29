import XCTest
@testable import NexusCore

final class CardStandTests: XCTestCase {
    private func card(_ state: SRSCard.Phase, s: Double = 0, due: Int64 = 0) -> SRSCard { SRSCard(state: state, due: due, s: s) }

    func testSteps() {
        XCTAssertEqual(CardStand.steps(nil), 0)
        XCTAssertEqual(CardStand.steps(card(.new)), 0)
        XCTAssertEqual(CardStand.steps(card(.learning, s: 30)), 1)
        XCTAssertEqual(CardStand.steps(card(.relearning, s: 30)), 1)
        XCTAssertEqual(CardStand.steps(card(.review, s: 6.9)), 2)
        XCTAssertEqual(CardStand.steps(card(.review, s: 7)), 3)
        XCTAssertEqual(CardStand.steps(card(.review, s: 21)), 4)
    }

    func testSplit() {
        let states = ["a": card(.review, s: 40), "b": card(.review, s: 3), "c": card(.learning)]
        XCTAssertEqual(CardStand.split(["a", "b", "c", "d", "e"], states), .init(well: 1, learning: 2, fresh: 2))
    }

    /// Overdue counts today, a day's start belongs to that day, and what is past the last day isn't counted.
    func testAhead() throws {
        let text = """
        id: ions
        title: Ions
        reversible: true
        cards:
          - {id: a, front: A, back: "1"}
          - {id: b, front: B, back: "2"}
          - {id: c, front: C, back: "3"}
        """
        let deck = try XCTUnwrap(StudyDeck.parse(text, fileId: "ions").deck)
        var book = ReviewBook()
        book["ions", .forward, "a"] = card(.review, s: 3, due: 5)
        book["ions", .forward, "b"] = card(.review, s: 3, due: 200)
        book["ions", .forward, "c"] = card(.review, s: 3, due: 400)
        book["ions", .forward, "gone"] = card(.review, s: 3, due: 5)
        book["ions", .reverse, "a"] = card(.learning, due: 299)
        XCTAssertEqual(CardStand.ahead([deck], book, edges: [100, 200, 300, 400]), [1, deck.reversible ? 2 : 1, 0])
        XCTAssertTrue(deck.reversible)
    }
}

import Foundation

/// How a class's cards stand, for its Study tab and Flashcards (Dec 28 2026; nexus desktop/backend/src/study.rs `steps`, `week_ahead`,
/// and study/cardparts.tsx): worked out here from review.yaml, so it needs nothing new from the laptop's core.
public enum CardStand {
    /// How well a card is held, in four small steps. 0: not started; 1: still being learned; then by how many days it holds:
    /// 2 under a week, 3 under three, 4 longer.
    public static func steps(_ c: SRSCard?) -> Int {
        guard let c, c.state != .new else { return 0 }
        if c.state != .review { return 1 }
        return c.s < 7 ? 2 : c.s < 21 ? 3 : 4
    }

    /// A deck's cards by how well they are held (the one bar of a deck's row).
    public struct Split: Equatable, Sendable {
        /// step 4, steps 1 to 3, step 0
        public var well = 0, learning = 0, fresh = 0
        public var total: Int { well + learning + fresh }
        public init(well: Int = 0, learning: Int = 0, fresh: Int = 0) { self.well = well; self.learning = learning; self.fresh = fresh }
    }

    public static func split(_ ids: [String], _ states: [String: SRSCard]) -> Split {
        var out = Split()
        for id in ids {
            switch steps(states[id]) {
            case 0: out.fresh += 1
            case 4: out.well += 1
            default: out.learning += 1
            }
        }
        return out
    }

    /// The cards coming due on each day between `edges` (each a day's start in ms, one more than there are days). The first day counts
    /// what is due now, overdue included. Both ways where a deck goes both ways; a picture card goes one way only.
    public static func ahead(_ decks: [StudyDeck], _ book: ReviewBook, edges: [Int64]) -> [Int] {
        guard edges.count > 1 else { return [] }
        var n = [Int](repeating: 0, count: edges.count - 1)
        for deck in decks {
            for dir in deck.reversible ? StudyDeck.Direction.allCases : [.forward] {
                let states = book.states(deck.id, dir)
                for card in deck.cards where !(dir == .reverse && card.isPicture) {
                    guard let c = states[card.id], c.state != .new else { continue }
                    if c.due < edges[1] { n[0] += 1; continue }
                    if let i = n.indices.dropFirst().first(where: { c.due < edges[$0 + 1] }) { n[i] += 1 }
                }
            }
        }
        return n
    }

    /// The same for today and the days after it.
    public static func ahead(_ decks: [StudyDeck], _ book: ReviewBook, days: Int, now: Int64) -> [Int] {
        ahead(decks, book, edges: (0...max(1, days)).map { FSRS.dueOnDay(now, $0) })
    }
}

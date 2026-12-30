import Foundation

/// How a round of cards goes, for the page that reviews them (Dec 28 2026, the laptop's study/Review.tsx): its line of pieces, "3 of 12",
/// the minutes left at his own pace. A card counts once however often it comes; one he missed is "to see again". It only counts:
/// which card comes next and what a grade does are StudySession's.
public struct CardRound: Sendable {
    public enum Piece: Sendable, Equatable { case ahead, now, right, wrong }

    /// one piece per card up to here, one bar above it
    public static let mostPieces = 40
    /// seconds a card takes, until he has answered enough to know
    static let firstPace = 15.0
    static let enough = 3
    /// a card left lying counts this long at most (ms)
    static let longest: Int64 = 90_000

    struct Answer: Sendable { var card: String; var good: Bool; var took: Int64 }

    public private(set) var cards: [String]
    private var answers: [Answer] = []
    /// when the card he is at came up
    private var from: Int64

    public init(_ session: StudySession, now: Int64) {
        self.init(cards: (session.current.map { [$0] } ?? []) + session.queue, now: now)
    }
    init(cards: [String], now: Int64) {
        self.cards = cards
        from = now
    }

    /// He graded `card`; `next` is the one that comes now (a card learned a moment ago can come back into the round).
    public mutating func answered(_ card: String, grade: Int, next: String?, now: Int64) {
        answers.append(Answer(card: card, good: grade >= 3, took: min(Self.longest, max(0, now - from))))
        if let next, !cards.contains(next) { cards.append(next) }
        from = now
    }

    /// The last grade was taken back.
    public mutating func undo(now: Int64) {
        _ = answers.popLast()
        from = now
    }

    // MARK: what it comes to

    /// Each card's first answer: right (Good or Easy) or not.
    private var first: [String: Bool] {
        var out: [String: Bool] = [:]
        for a in answers where out[a.card] == nil { out[a.card] = a.good }
        return out
    }
    /// Cards answered at least once, and how many of them right the first time.
    public var met: Int { first.count }
    public var right: Int { first.values.filter { $0 }.count }
    public var missed: Int { met - right }
    /// How long he was at it, in whole minutes (at least one).
    public var minutesSpent: Int { max(1, Int((Double(answers.reduce(0) { $0 + $1.took }) / 60_000).rounded())) }

    public func pieces(at current: String?) -> [Piece] {
        let first = first
        return cards.map { c in
            if c == current { return .now }
            guard let good = first[c] else { return .ahead }
            return good ? .right : .wrong
        }
    }

    /// The cards still to come that he already met this round.
    public func again(at current: String?, _ queue: [String]) -> Int {
        let first = first
        return Set(queue + (current.map { [$0] } ?? [])).filter { first[$0] != nil }.count
    }

    /// "3 of 12", or "2 to see again" at a card he already met.
    public func place(at current: String?, _ queue: [String]) -> String {
        if let current, first[current] != nil { return "\(again(at: current, queue)) to see again" }
        return "\(min(cards.count, met + 1)) of \(cards.count)"
    }

    /// Minutes for `left` more cards: 15 seconds each until three are answered, then his own pace.
    public func minutes(left: Int) -> Int {
        var pace = Self.firstPace
        if answers.count >= Self.enough {
            let took = answers.reduce(Int64(0)) { $0 + $1.took }
            pace = Double(took) / Double(answers.count) / 1000
        }
        return max(1, Int((Double(left) * pace / 60).rounded()))
    }

    /// "3 of 12, about 2 minutes left"
    public func says(at current: String?, _ queue: [String]) -> String {
        let m = minutes(left: queue.count + (current == nil ? 0 : 1))
        return "\(place(at: current, queue)), about \(m) \(m == 1 ? "minute" : "minutes") left"
    }

    // MARK: a card's past

    /// "4 times, forgotten once"; nil for a card he hasn't seen.
    public static func seen(_ c: SRSCard?) -> String? {
        guard let c, c.state != .new, c.reps > 0 else { return nil }
        let times = c.reps == 1 ? "once" : "\(c.reps) times"
        if c.lapses == 0 { return times }
        return times + ", forgotten " + (c.lapses == 1 ? "once" : "\(c.lapses) times")
    }

    /// The word for his last answer: "good".
    public static func lastGrade(_ c: SRSCard?) -> String? {
        guard let g = c?.log.last?.grade else { return nil }
        return FSRS.grades.first { $0.g == g }?.label.lowercased()
    }
}

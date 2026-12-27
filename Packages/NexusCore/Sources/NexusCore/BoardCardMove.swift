import Foundation

/// A finger on a card that isn't picked: it lifts the card when it rests a moment and then moves. One that moves at once scrolls the
/// board, one that goes on resting opens the card's menu (the board's own touch and hold, at 0.45 s). Points and seconds of the touch.
public struct CardLift: Equatable, Sendable {
    public enum Next: Equatable, Sendable { case waits, lifts, scrolls }
    /// how long it rests
    public static let rest: Double = 0.2
    /// how far a resting finger may roll, and how far it then goes before it counts as moving
    public static let still: Double = 5
    public static let go: Double = 6

    private var x, y: Double
    private let from: Double
    private var rested = false
    private var lastX, lastY: Double

    public init(x: Double, y: Double, at: Double) { self.x = x; self.y = y; from = at; lastX = x; lastY = y }

    public mutating func moved(x nx: Double, y ny: Double, at: Double) -> Next {
        if !rested {
            if at - from < CardLift.rest {
                if CardLift.far(nx - x, ny - y) > CardLift.still { return .scrolls }
                lastX = nx
                lastY = ny
                return .waits
            }
            // where it lay as the moment passed (a finger at rest sends nothing until it moves)
            rested = true
            x = lastX
            y = lastY
        }
        return CardLift.far(nx - x, ny - y) > CardLift.go ? .lifts : .waits
    }

    private static func far(_ dx: Double, _ dy: Double) -> Double { (dx * dx + dy * dy).squareRoot() }
}

/// A card on the move: the board scrolling under it, the lines it finds, where it lands.
public extension BoardCards {
    /// How far the board scrolls in a sixtieth of a second with the finger at `at` between `lo` and `hi` (points): nothing in the middle,
    /// faster the nearer an edge. Below 0 is towards `lo`.
    static func edgePush(_ at: Double, from lo: Double, to hi: Double) -> Double {
        let zone: Double = min(56, (hi - lo) / 4)
        guard zone > 0 else { return 0 }
        let most: Double = 14
        if at < lo + zone { return -most * min(1, (lo + zone - at) / zone) }
        if at > hi - zone { return most * min(1, (at - hi + zone) / zone) }
        return 0
    }

    /// It lines up with something it didn't line up with a moment ago.
    static func linesUp(_ now: [Guide], since was: [Guide]) -> Bool {
        now.contains { g in !was.contains { $0.vertical == g.vertical && abs($0.at - g.at) < 0.5 } }
    }

    /// Where a moved card is kept: whole units read better, but lined up with something it stays exactly there.
    static func landed(_ v: Double, linedUp: Bool) -> Double { linedUp ? (v * 100).rounded() / 100 : v.rounded() }
}

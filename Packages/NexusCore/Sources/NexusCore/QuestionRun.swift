import Foundation

/// The questions a board was opened from (Dec 24 2026): Previous and Next question on the board itself, and which question is being
/// worked on. The bank's page used to be the only way on: close the board, next, wait for the picture, open the board again.
public struct QuestionRun: Equatable, Sendable {
    public struct Stop: Equatable, Hashable, Sendable {
        public var paper: String
        public var q: String
        public init(paper: String, q: String) { self.paper = paper; self.q = q }
        /// as a bank row's id
        public var id: String { paper + "#" + q }
    }

    /// Where a question is on this board: its parts, each x0, y0, x1, y1 (board units).
    public typealias Rects = [[Double]]

    /// the subject whose bank they are in
    public var workstream: String
    public var stops: [Stop]
    public private(set) var at: Int

    /// Nil when `now` isn't among the questions.
    public init?(workstream: String, stops: [Stop], now: Stop) {
        guard let i = stops.firstIndex(of: now) else { return nil }
        self.workstream = workstream
        self.stops = stops
        at = i
    }

    public var now: Stop { stops[at] }
    public var hasNext: Bool { at + 1 < stops.count }
    public var hasPrevious: Bool { at > 0 }

    public mutating func go(to i: Int) { if stops.indices.contains(i) { at = i } }

    /// The question written on at a place: the one there now when the place is on it too (a whole question holds its parts), else the
    /// smallest one it is on. Nil when it is on none, or the question stays as it is.
    public func written(x: Double, y: Double, places: [String: Rects]) -> Int? {
        func on(_ i: Int) -> Double? {
            (places[stops[i].id] ?? []).filter { $0.count >= 4 && x >= $0[0] && x <= $0[2] && y >= $0[1] && y <= $0[3] }
                .map { ($0[2] - $0[0]) * ($0[3] - $0[1]) }.min()
        }
        if on(at) != nil { return nil }
        return stops.indices.compactMap { i in on(i).map { (i: i, size: $0) } }.min { ($0.size, $0.i) < ($1.size, $1.i) }?.i
    }

    /// The questions' places once `by` more room is open just before `line` (Room to work): what ends past it grows, what starts at or
    /// past it moves down.
    public static func opened(_ places: [String: Rects], line: Double, by: Double) -> [String: Rects] {
        places.mapValues { $0.map { r in
            guard r.count >= 4, r[3] > line else { return r }
            return [r[0], r[1] > line ? r[1] + by : r[1], r[2], r[3] + by]
        } }
    }

    /// The question looked at after scrolling: the one there now while any of it is in the upper two thirds of the view, else the first
    /// one down that has something there. Nil when the question stays as it is.
    public func seen(top: Double, bottom: Double, places: [String: Rects]) -> Int? {
        let foot = top + (bottom - top) * 2 / 3
        func start(_ i: Int) -> Double? {
            (places[stops[i].id] ?? []).filter { $0.count >= 4 && $0[3] > top && $0[1] < foot }.map { $0[1] }.min()
        }
        if start(at) != nil { return nil }
        return stops.indices.compactMap { i in start(i).map { (i: i, y: $0) } }.min { ($0.y, $0.i) < ($1.y, $1.i) }?.i
    }
}

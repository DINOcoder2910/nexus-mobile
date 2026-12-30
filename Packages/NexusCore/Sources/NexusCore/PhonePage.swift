import Foundation

/// What the iPhone's screens decide without drawing (Dec 30 2026, Sources/Kit/PhonePage.swift): when the foot steps aside, which days
/// the week strip needs the numbers of, and the words of the Calendar's one quiet line.
public enum PhonePage {
    /// Where a section's or a line's being open is kept. (`TestSpeed` clears what starts with `foldPrefix` for a fresh test.)
    public static let foldPrefix = "fold."
    public static func foldKey(_ page: String, _ id: String) -> String { "\(foldPrefix)\(page).\(id)" }

    /// The days to count for the strip and the grid at once: from the first of both to the last.
    public static func reach(_ shown: [String], _ week: [String]) -> [String] {
        let all = shown + week
        guard let first = all.min(), let last = all.max() else { return [] }
        return (0...max(0, Days.between(first, last))).map { Days.add(first, $0) }
    }
}

/// Whether the foot (the tab bar and the +) has stepped aside, from how far down the page is. It goes after a little way down and
/// comes back after a little way up, so a finger that trembles doesn't make it jump; at the top of the page it is always back.
public struct FootScroll: Equatable, Sendable {
    public private(set) var low = false
    /// How far down the page was at its furthest since it last turned (nil: not known yet).
    private var turn: Double?

    static let down: Double = 24, up: Double = 16, top: Double = 12

    public init() {}

    /// The page is `y` points down of the `end` it can go. The bounce past either end is not a scroll.
    public mutating func moved(to y: Double, end: Double) {
        let at: Double = min(max(0, y), max(0, end))
        if at <= Self.top || end < Self.down * 2 { low = false; turn = at; return }
        let from: Double = turn ?? at
        let far: Double = low ? max(from, at) : min(from, at)
        let turned: Bool = low ? far - at >= Self.up : at - far >= Self.down
        if turned { low.toggle() }
        turn = turned ? at : far
    }

    /// Another tab or page: the foot is back, and counts from wherever that page stands.
    public mutating func reset() { low = false; turn = nil }
}

/// The Calendar's one line on the iPhone for what has no time that day: "Winter Holiday · 4 projects on". What is due is named first.
public struct AllDayLine: Equatable, Sendable {
    /// The thing named, and how many more all-day things there are after it ("+2").
    public var name: String
    public var more: Int
    /// "1 due", "4 projects on"
    public var rest: [String]

    /// Nil when there is nothing: then there is no line.
    public init?(due: [String], events: [String], projects: [String]) {
        let on: String = projects.count == 1 ? "1 project on" : "\(projects.count) projects on"
        let named = due + events
        if let first = named.first {
            name = first
            more = named.count - 1
            rest = (due.isEmpty ? [] : ["\(due.count) due"]) + (projects.isEmpty ? [] : [on])
        } else if projects.count == 1 {
            name = projects[0]; more = 0; rest = ["working on"]
        } else if !projects.isEmpty {
            name = on; more = 0; rest = []
        } else {
            return nil
        }
    }

    public var words: String { ([more > 0 ? "\(name) +\(more)" : name] + rest).joined(separator: " · ") }
}

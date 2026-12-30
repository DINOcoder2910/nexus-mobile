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

/// Which days of the iPhone's Planner are open (Dec 30 2026). A day opens by itself or stays shut (`byThemselves`) until he presses
/// it; what he pressed is kept with its date, for two weeks after the day has gone by, so old days don't pile up.
public struct DayFolds: Equatable, Sendable {
    private var kept: [String: Bool]
    static let keeps = 14

    /// From `text`; anything that isn't a day is left out.
    public init(text: String) {
        kept = [:]
        for part in text.split(separator: ",") {
            let day = String(part.dropFirst())
            if Days.isIso(day), let sign = part.first, sign == "+" || sign == "-" { kept[day] = sign == "+" }
        }
    }

    /// "+2026-12-29,-2026-12-30": open, shut.
    public var text: String { kept.keys.sorted().map { (kept[$0] == true ? "+" : "-") + $0 }.joined(separator: ",") }

    /// What he left it as; nil: he never pressed it.
    public func open(_ day: String) -> Bool? { kept[day] }

    public mutating func set(_ day: String, open: Bool, today: String) {
        kept[day] = open
        let oldest = Days.add(today, -Self.keeps)
        kept = kept.filter { $0.key >= oldest }
    }

    /// Today, and the next day with something on it. Days gone by stay shut.
    public static func byThemselves(_ days: [(day: String, something: Bool)], today: String) -> Set<String> {
        var out: Set<String> = days.contains { $0.day == today } ? [today] : []
        if let next = days.filter({ $0.day > today && $0.something }).map(\.day).min() { out.insert(next) }
        return out
    }
}

/// What a day of the iPhone's Planner says beside its name: open "2h of 6h", shut "45m, 1 task", and what it has when it has no
/// task of its own.
public enum DayLine {
    /// `load` and `free` in words, `load` empty when nothing planned has a length.
    public static func words(load: String, free: String, tasks: Int, repeats: Int, due: Int, events: Int, open: Bool) -> String {
        if open && !load.isEmpty { return "\(load) of \(free)" }
        let what: String? = tasks > 0 ? (tasks == 1 ? "1 task" : "\(tasks) tasks")
            : due > 0 ? "\(due) due" : repeats > 0 ? comesBack(repeats) : events > 0 ? (events == 1 ? "1 event" : "\(events) events") : nil
        let said = [load.isEmpty ? nil : load, what].compactMap { $0 }
        return said.isEmpty ? "nothing yet" : said.joined(separator: ", ")
    }

    public static func comesBack(_ n: Int) -> String { n == 1 ? "1 that comes back" : "\(n) that come back" }

    /// "4 events, first 8:30": `first` is empty when they all last the whole day.
    public static func events(_ n: Int, first: String) -> String { "\(n) events, " + (first.isEmpty ? "all day" : "first \(first)") }

    /// The one line for the week's goals and what he works on: "1 of 3 goals met · working on 2".
    public static func week(goals: Int, met: Int, working: Int) -> String {
        let g: String? = goals == 0 ? nil : "\(met) of \(goals) \(goals == 1 ? "goal" : "goals") met"
        let w: String? = working == 0 ? nil : "\(g == nil ? "Working" : "working") on \(working)"
        let said = [g, w].compactMap { $0 }
        return said.isEmpty ? "Goals for the week" : said.joined(separator: " · ")
    }
}

/// Which sections he opened or shut on a page whose sections come and go. The ones pressed last are kept.
public struct PressedFolds: Equatable, Sendable {
    private var kept: [(id: String, open: Bool)]
    static let keeps = 60

    public init(text: String) {
        kept = text.split(separator: "\n").compactMap { line in
            guard let sign = line.first, sign == "+" || sign == "-", line.count > 1 else { return nil }
            return (String(line.dropFirst()), sign == "+")
        }
    }

    public var text: String { kept.map { ($0.open ? "+" : "-") + $0.id }.joined(separator: "\n") }

    /// What he left it as; nil: he never pressed it.
    public func open(_ id: String) -> Bool? { kept.last { $0.id == id }?.open }

    public mutating func set(_ id: String, open: Bool) {
        let one = id.replacingOccurrences(of: "\n", with: " ")
        kept.removeAll { $0.id == one }
        kept.append((one, open))
        if kept.count > Self.keeps { kept.removeFirst(kept.count - Self.keeps) }
    }

    public static func == (a: PressedFolds, b: PressedFolds) -> Bool { a.text == b.text }
}

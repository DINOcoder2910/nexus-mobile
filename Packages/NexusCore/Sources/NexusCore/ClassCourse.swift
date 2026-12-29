import Foundation

/// Where a class's course stands, for the band on its Home (the laptop's ClassPage.tsx `Band`): the unit he is on, how many are done,
/// what comes after it, and every unit as a block under its theme.
public struct ClassCourse: Equatable, Sendable {
    public enum Fill: Equatable, Sendable {
        case full, half, empty
        public var words: String {
            switch self {
            case .full: return "done"
            case .half: return "partly done"
            case .empty: return "not yet"
            }
        }
    }

    public struct Block: Equatable, Sendable, Identifiable {
        /// (its place in the course: two units may share a code)
        public let id: Int
        public let code: String
        public let title: String
        public let fill: Fill
        /// the one he is on
        public let now: Bool
        public var name: String { code.isEmpty ? title : title.isEmpty ? code : code + " " + title }
        /// what VoiceOver says of it
        public var spoken: String { name + ", " + fill.words + (now ? ", the unit you’re on" : "") }
    }

    public struct Theme: Equatable, Sendable, Identifiable {
        public let id: String
        /// "Structure 1 · Models of the particulate nature of matter" is told by its second half
        public let name: String
        public let blocks: [Block]
        public var now: Bool { blocks.contains { $0.now } }
        public var done: Int { blocks.filter { $0.fill == .full }.count }
        public var spoken: String { "\(name), \(done) of \(blocks.count) done" + (now ? ", the unit you’re on is here" : "") }
    }

    public let themes: [Theme]
    public let done: Int
    public let total: Int
    public let now: Block?
    /// the next unit of the course that isn't done
    public let after: Block?

    public init(_ units: [StudyUnits.Unit]) {
        let on = StudyUnits.current(units)
        var marked = false
        var all: [Block] = []
        for (i, u) in units.enumerated() {
            let here = !marked && on == u.code && u.status != "done"
            if here { marked = true }
            let fill: Fill = u.status == "done" ? .full : u.status == "partial" ? .half : .empty
            all.append(Block(id: i, code: u.code, title: u.title, fill: fill, now: here))
        }
        // the blocks go under their themes in the order the course names them (StudyUnits.themesOf's own grouping, kept by place)
        var places: [String: [Block]] = [:]
        for (u, b) in zip(units, all) { places[Self.theme(u), default: []].append(b) }
        themes = StudyUnits.themesOf(units).map { t in
            Theme(id: t.code, name: t.name.sub ?? t.name.main, blocks: places[t.code] ?? [])
        }
        total = all.count
        done = all.filter { $0.fill == .full }.count
        now = all.first { $0.now }
        if let n = now { after = all.first { $0.id > n.id && $0.fill != .full } } else { after = nil }
    }

    private static func theme(_ u: StudyUnits.Unit) -> String { u.code.isEmpty ? "" : u.code.components(separatedBy: ".")[0] }

    /// "You're on R3.2, 10 of 22 units done"
    public var line: String {
        let count = "\(done) of \(total) \(total == 1 ? "unit" : "units") done"
        guard let now, !now.code.isEmpty else { return count }
        return "You’re on \(now.code), \(count)"
    }

    /// "R3.3 Electron sharing reactions comes after it", or the next lesson when that is in the unit he is on
    public func next(lesson: String?) -> String? {
        guard now != nil else { return nil }
        if let lesson, !lesson.isEmpty { return "Next lesson: \(lesson)" }
        return after.map { "\($0.name) comes after it" }
    }

    // MARK: how the blocks stand in the width there is

    /// The themes in rows. `single`: a block is wide enough to be pressed by itself; else the whole theme is, and lists its units.
    public struct Plan: Equatable, Sendable {
        public let rows: [[Int]]
        public let single: Bool
    }

    /// a block narrower than this can't be hit
    static let leastBlock: CGFloat = 30
    public static let blockGap: CGFloat = 4
    public static let themeGap: CGFloat = 16

    /// `slim`: an iPhone, or an iPad's slim split: two themes beside each other, a long one by itself.
    public func plan(_ width: CGFloat, slim: Bool) -> Plan {
        if slim { return Plan(rows: pairs, single: false) }
        for n in 1...3 where n <= max(1, themes.count) {
            let rows = split(n)
            if rows.allSatisfy({ Self.block(width, $0.map { themes[$0].blocks.count }) >= Self.leastBlock }) { return Plan(rows: rows, single: true) }
        }
        return Plan(rows: split(min(2, max(1, themes.count))), single: false)
    }

    /// how wide one block is in a row of themes with so many units each
    public static func block(_ width: CGFloat, _ counts: [Int]) -> CGFloat {
        let units = counts.reduce(0, +)
        guard units > 0 else { return width }
        let gaps = CGFloat(units - counts.count) * blockGap + CGFloat(counts.count - 1) * themeGap
        return max(2, (width - gaps) / CGFloat(units))
    }

    private var pairs: [[Int]] {
        var rows: [[Int]] = []
        var open: [Int] = []
        for i in themes.indices {
            if themes[i].blocks.count > 12 {
                if !open.isEmpty { rows.append(open); open = [] }
                rows.append([i])
                continue
            }
            open.append(i)
            if open.count == 2 { rows.append(open); open = [] }
        }
        if !open.isEmpty { rows.append(open) }
        return rows
    }

    /// the themes in `n` rows of about as many units, in the course's order
    private func split(_ n: Int) -> [[Int]] {
        guard n > 1 else { return themes.isEmpty ? [] : [Array(themes.indices)] }
        var rows: [[Int]] = [[]]
        var seen = 0
        for i in themes.indices {
            let c = themes[i].blocks.count
            // (a theme goes to the row its middle falls in)
            let middle = Double(seen) + Double(c) / 2
            let row = min(n - 1, Int(middle * Double(n) / Double(max(1, total))))
            while rows.count <= row { rows.append([]) }
            rows[row].append(i)
            seen += c
        }
        return rows.filter { !$0.isEmpty }
    }
}

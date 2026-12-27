import Foundation

/// A PDF as a mind map (the laptop's desktop/src/pdf/maptree.ts): the points and their pages, changing them, the outline in words, and
/// where every point goes, so the iPad draws the same map. Claude's question and the reading of its answer are the laptop's own
/// code (Resources/PdfEdit, `mapAsk` and `mapRead`), whose answer decodes into `PdfMindMap`.
public struct PdfMindMap: Codable, Equatable, Sendable {
    public struct Node: Codable, Equatable, Sendable, Identifiable {
        public var id: Int
        public var text: String
        public var page: Int?
        public var kids: [Node]
        public init(id: Int, text: String, page: Int? = nil, kids: [Node] = []) {
            self.id = id
            self.text = text
            self.page = page
            self.kids = kids
        }
    }

    public var root: Node
    /// when it was made (milliseconds), the pages it read (1 to `read`) and how many the PDF has
    public var at: Double
    public var read: Int
    public var of: Int
    /// points folded by hand
    public var folded: [Int]?

    public init(root: Node, at: Double = 0, read: Int = 0, of: Int = 0, folded: [Int]? = nil) {
        self.root = root
        self.at = at
        self.read = read
        self.of = of
        self.folded = folded
    }

    // MARK: reading and changing it

    /// every point, top to bottom, with how deep it is
    public func every() -> [(node: Node, level: Int)] {
        var out: [(node: Node, level: Int)] = []
        func walk(_ n: Node, _ level: Int) {
            out.append((n, level))
            for k in n.kids { walk(k, level + 1) }
        }
        walk(root, 0)
        return out
    }

    public func find(_ id: Int) -> (node: Node, level: Int)? { every().first { $0.node.id == id } }

    private static func swap(_ n: Node, _ id: Int, _ f: (Node) -> Node?) -> Node? {
        if n.id == id { return f(n) }
        var m = n
        m.kids = n.kids.compactMap { swap($0, id, f) }
        return m
    }

    public func rewording(_ id: Int, _ text: String) -> PdfMindMap {
        var m = self
        m.root = Self.swap(root, id) { var n = $0; n.text = text; return n } ?? root
        return m
    }

    /// without the point and all under it; the subject itself stays
    public func removing(_ id: Int) -> PdfMindMap {
        if id == root.id { return self }
        var m = self
        m.root = Self.swap(root, id) { _ in nil } ?? root
        return m
    }

    /// a new, empty point under another, on its page
    public func adding(under: Int) -> (map: PdfMindMap, id: Int) {
        let id = (every().map(\.node.id).max() ?? 0) + 1
        var m = self
        m.root = Self.swap(root, under) { var n = $0; n.kids.append(Node(id: id, text: "", page: n.page)); return n } ?? root
        return (m, id)
    }

    /// as words: a heading and points set in, each with its page
    public func outline() -> String {
        var out = ["# \(root.text)", ""]
        for (n, level) in every() where level > 0 {
            out.append(String(repeating: "  ", count: level - 1) + "- \(n.text)" + (n.page.map { " (p. \($0))" } ?? ""))
        }
        return out.joined(separator: "\n")
    }

    // MARK: where each point goes

    /// how each level is written: letters, weight (100 to 900), the widest a line gets, the room round it, the gap below, the gap to
    /// its points, the height of a line
    public struct Style: Sendable {
        public let size, weight, max, px, py, gap, out, lead: Double
    }
    public static let styles: [Style] = [
        Style(size: 19, weight: 650, max: 200, px: 22, py: 15, gap: 0, out: 58, lead: 1.25),
        Style(size: 15, weight: 600, max: 178, px: 14, py: 9, gap: 20, out: 40, lead: 1.28),
        Style(size: 13.5, weight: 500, max: 210, px: 11, py: 6, gap: 9, out: 30, lead: 1.32),
        Style(size: 13, weight: 400, max: 230, px: 6, py: 3, gap: 4, out: 0, lead: 1.35),
    ]
    public static func style(_ level: Int) -> Style { styles[min(level, 3)] }

    public struct Spot: Equatable, Sendable, Identifiable {
        public let id: Int
        public let text: String
        public let page: Int?
        public let level: Int
        /// 1 right of the subject, -1 left
        public let side: Double
        public let colour: Int
        public let x, y, w, h: Double
        public let lines: [String]
        public let folded: Bool
        /// how many points are under it
        public let hides: Int
        public var tag: String { page != nil && level > 0 ? "p. \(page ?? 0)" : "" }
    }
    public struct Line: Equatable, Sendable {
        public let from, to, colour, level: Int
        public let x0, y0, x1, y1: Double
    }
    public struct Laid: Equatable, Sendable {
        public let spots: [Spot]
        public let lines: [Line]
        public let x, y, w, h: Double
    }
    /// how wide words are at a size and weight
    public typealias Measure = (String, Double, Double) -> Double

    static func wrap(_ text: String, _ most: Double, _ w: (String) -> Double) -> [String] {
        var out: [String] = [], line = ""
        for part in text.split(whereSeparator: \.isWhitespace) {
            var word = String(part)
            let next = line.isEmpty ? word : line + " " + word
            if w(next) <= most { line = next; continue }
            if !line.isEmpty { out.append(line) }
            // a word longer than the label, or a script without spaces
            while w(word) > most, word.count > 1 {
                var k = word.count - 1
                while k > 1, w(String(word.prefix(k))) > most { k -= 1 }
                out.append(String(word.prefix(k)))
                word = String(word.dropFirst(k))
            }
            line = word
        }
        if !line.isEmpty || out.isEmpty { out.append(line) }
        return out
    }

    private struct Box { var w = 0.0, h = 0.0, tall = 0.0, lines: [String] = [] }

    public func laid(folded: Set<Int>, measure: Measure) -> Laid {
        var size: [Int: Box] = [:]
        var spots: [Spot] = [], lines: [Line] = []
        func count(_ n: Node) -> Int { n.kids.reduce(0) { $0 + 1 + count($1) } }

        @discardableResult
        func fit(_ n: Node, _ level: Int) -> Double {
            let s = Self.style(level)
            let ls = Self.wrap(n.text, s.max) { measure($0, s.size, s.weight) }
            let tag = n.page != nil && level > 0 ? measure("p. \(n.page ?? 0)", 11, 500) + 8 : 0
            let widest = ls.map { measure($0, s.size, s.weight) }.max() ?? 0
            let w = (max(28, widest) + tag + s.px * 2).rounded(.up)
            let h = (Double(ls.count) * s.size * s.lead + s.py * 2).rounded(.up)
            let below = folded.contains(n.id) ? [] : n.kids
            var kids = Double(max(0, below.count - 1)) * Self.style(level + 1).gap
            for k in below { kids += fit(k, level + 1) }
            let tall = max(h, level > 0 ? kids : 0)
            size[n.id] = Box(w: w, h: h, tall: tall, lines: ls)
            return tall
        }
        fit(root, 0)

        func tall(_ n: Node) -> Double { size[n.id]?.tall ?? 0 }
        func stack(_ kids: [Node], _ level: Int, _ side: Double, _ colour: (Int) -> Int, _ edge: Double, _ mid: Double, _ parent: Spot) {
            let gap = Self.style(level).gap
            let all = kids.reduce(0) { $0 + tall($1) } + Double(max(0, kids.count - 1)) * gap
            var y = mid - all / 2
            for (i, k) in kids.enumerated() {
                let t = tall(k)
                put(k, level, side, colour(i), edge, y + t / 2, parent)
                y += t + gap
            }
        }
        @discardableResult
        func put(_ n: Node, _ level: Int, _ side: Double, _ colour: Int, _ edge: Double, _ mid: Double, _ parent: Spot?) -> Spot {
            let z = size[n.id] ?? Box()
            let x = level == 0 ? -z.w / 2 : side > 0 ? edge : edge - z.w
            let me = Spot(id: n.id, text: n.text, page: n.page, level: level, side: side, colour: colour, x: x, y: mid - z.h / 2, w: z.w, h: z.h,
                          lines: z.lines, folded: folded.contains(n.id) && !n.kids.isEmpty, hides: count(n))
            spots.append(me)
            if let p = parent {
                let x0 = p.level == 0 ? p.x + p.w / 2 + side * (p.w / 2 - 6) : side > 0 ? p.x + p.w : p.x
                lines.append(Line(from: p.id, to: n.id, colour: colour, level: level, x0: x0, y0: p.y + p.h / 2, x1: side > 0 ? x : x + z.w, y1: mid))
            }
            if level > 0, !folded.contains(n.id) {
                let out = Self.style(level).out
                stack(n.kids, level + 1, side, { _ in colour }, side > 0 ? x + z.w + out : x - out, mid, me)
            }
            return me
        }
        let me = put(root, 0, 1, 0, 0, 0, nil)
        if !folded.contains(root.id), !root.kids.isEmpty {
            // the first branches on the right, the rest on the left, about as tall as each other
            let talls = root.kids.map { tall($0) + Self.style(1).gap }
            let all = talls.reduce(0, +)
            var cut = 1, best = Double.infinity, t = 0.0
            for i in 1...root.kids.count {
                t += talls[i - 1]
                let off = abs(all - 2 * t)
                if off < best { best = off; cut = i }
            }
            let o = me.w / 2 + Self.style(0).out
            stack(Array(root.kids[..<cut]), 1, 1, { $0 }, o, 0, me)
            stack(Array(root.kids[cut...]), 1, -1, { $0 + cut }, -o, 0, me)
        }
        let x0 = (spots.map(\.x).min() ?? 0) - 26, x1 = (spots.map { $0.x + $0.w }.max() ?? 0) + 26
        let y0 = spots.map(\.y).min() ?? 0, y1 = spots.map { $0.y + $0.h }.max() ?? 0
        return Laid(spots: spots, lines: lines, x: x0, y: y0, w: x1 - x0, h: y1 - y0)
    }

    private func at(_ level: Int) -> Set<Int> { Set(every().filter { $0.level == level && !$0.node.kids.isEmpty }.map(\.node.id)) }

    /// what starts folded so the map can be read at once in a view of this size: the details first, then the points
    public func startFolded(measure: Measure, w: Double, h: Double) -> Set<Int> {
        func scale(_ f: Set<Int>) -> Double {
            let l = laid(folded: f, measure: measure)
            return min((w - 60) / l.w, (h - 110) / l.h)
        }
        if scale([]) >= 0.72 { return [] }
        let details = at(2)
        if scale(details) >= 0.58 { return details }
        return at(1).union(details)
    }
}

/// The order of a booklet's pages (the laptop's backend printing.rs `booklet`): two a side, right once the sheets are printed on both
/// sides, folded in the middle and stapled.
public enum PdfBooklet {
    public struct Side: Equatable, Sendable {
        public let sheet: Int
        public let back: Bool
        /// the pages (from 0) on its left and right, nil where it stays blank
        public let left, right: Int?
    }

    /// `fold` sheets in each fold (0: all in one); `right`: bound on the right, for a book read from the right
    public static func sides(_ n: Int, right: Bool = false, fold: Int = 0) -> [Side] {
        let sheets = (n + 3) / 4
        let each = fold <= 0 ? max(1, sheets) : fold
        var out: [Side] = [], first = 0
        while first < sheets {
            let inFold = min(each, sheets - first)
            let from = first * 4, last = inFold * 4 - 1
            for s in 0..<inFold {
                func side(_ back: Bool, _ a: Int, _ b: Int) -> Side {
                    let l = from + (right ? b : a), r = from + (right ? a : b)
                    return Side(sheet: first + s, back: back, left: l < n ? l : nil, right: r < n ? r : nil)
                }
                out.append(side(false, last - 2 * s, 2 * s))
                out.append(side(true, 2 * s + 1, last - 2 * s - 1))
            }
            first += inFold
        }
        return out
    }
}

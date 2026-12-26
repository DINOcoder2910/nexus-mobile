import Foundation

/// Where a mind map's nodes go, in board units from its root's top left corner, and what follows from it: the arrow keys and where a
/// dragged branch lands. Pure: how big a node is comes from the view.
extension MindMap {
    /// a node's size, by its level (0 the root)
    public typealias Size = (_ node: MapNode, _ level: Int) -> (w: Double, h: Double)

    public struct Box: Equatable, Sendable {
        public var left, top, right, bottom: Double
    }
    public struct Spot: Equatable {
        public var id: String
        public var node: MapNode
        public var up: String?
        public var level: Int
        public var color: String?
        public var x, y, w, h: Double
        /// how many nodes its fold hides (0: open)
        public var hides: Int
        /// it has branches
        public var more: Bool
        public var midX: Double { x + w / 2 }
        public var midY: Double { y + h / 2 }
    }
    public enum Stroke: Equatable, Sendable {
        case move(Double, Double)
        case line(Double, Double)
        case curve(Double, Double, Double, Double, Double, Double)
    }
    public struct Line: Equatable, Sendable {
        public var from: String
        public var to: String
        public var color: String?
        public var width: Double
        public var strokes: [Stroke]
        /// as an SVG path (the shared cases)
        var d: String {
            func p(_ n: Double...) -> String { n.map { JSONValue.format(r2($0)) }.joined(separator: " ") }
            return strokes.map { s in
                switch s {
                case .move(let x, let y): return "M" + p(x, y)
                case .line(let x, let y): return "L" + p(x, y)
                case .curve(let a, let b, let c, let d, let x, let y): return "C" + p(a, b, c, d, x, y)
                }
            }.joined()
        }
    }
    public struct Laid: Equatable {
        public var way: Way
        public var spots: [Spot]
        public var lines: [Line]
        public var box: Box
        /// before anything is laid out
        public static let empty = Laid(way: .right, spots: [], lines: [], box: Box(left: 0, top: 0, right: 0, bottom: 0))
        public func spot(_ id: String) -> Spot? { spots.first { $0.id == id } }
    }

    /// a node's text is no wider than this
    public static let textMax = 260.0
    /// room for a fold's count, right of its node
    public static let dot = 26.0
    static let ahead = [56.0, 40, 32], beside = [22.0, 10, 6], indent = 22.0, row = 8.0, drop = 44.0, column = 28.0
    private static func by(_ l: [Double], _ i: Int) -> Double { l[min(i, l.count - 1)] }
    static func r2(_ n: Double) -> Double { whole(n * 100) / 100 + 0 }

    /// Way right: each node's branches stand in a column to its right, the node level with the middle of them. Way down: the main
    /// branches stand in a row under the root and what is under each is listed below it, indented by level.
    public static func layout(_ root: MapNode, _ way: Way, size: Size) -> Laid {
        var spots: [Spot] = []
        let main: [String: String] = colors(root)
        func add(_ n: MapNode, _ up: String?, _ level: Int, _ color: String?, _ x: Double, _ y: Double) -> (at: Int, kids: [MapNode]) {
            let s = size(n, level)
            let kids: [MapNode] = n.kids
            spots.append(Spot(id: n.id, node: n, up: up, level: level, color: color, x: x, y: y, w: s.w, h: s.h,
                              hides: n.isFolded && !kids.isEmpty ? under(n) : 0, more: !kids.isEmpty))
            return (spots.count - 1, kids)
        }
        func tint(_ k: MapNode, _ level: Int, _ color: String?) -> String? { level == 1 ? main[k.id] : k.color ?? color }
        // a branch laid from `top` down; gives the middle of its node and its lower edge
        func right(_ n: MapNode, _ up: String?, _ level: Int, _ color: String?, _ x: Double, _ top: Double) -> (mid: Double, end: Double) {
            let (i, kids) = add(n, up, level, color, x, top)
            let h: Double = spots[i].h
            if spots[i].hides > 0 || kids.isEmpty { return (top + h / 2, top + h) }
            let next: Double = x + spots[i].w + by(ahead, level)
            var y: Double = top
            var mids: [Double] = []
            for k in kids {
                let b = right(k, n.id, level + 1, tint(k, level + 1, color), next, y)
                mids.append(b.mid)
                y = b.end + by(beside, level)
            }
            spots[i].y = (mids[0] + mids[mids.count - 1]) / 2 - h / 2
            var end: Double = max(y - by(beside, level), spots[i].y + h)
            let low: Double = top - spots[i].y
            if low > 0 {
                for j in i..<spots.count { spots[j].y += low }
                end += low
            }
            return (spots[i].midY, end)
        }
        func listed(_ n: MapNode, _ up: String, _ level: Int, _ color: String?, _ x: Double, _ y: Double) -> Double {
            let (i, kids) = add(n, up, level, color, x, y)
            var end: Double = y + spots[i].h
            if spots[i].hides == 0 {
                for k in kids { end = listed(k, n.id, level + 1, tint(k, level + 1, color), x + indent, end + row) }
            }
            return end
        }
        if way == .right {
            _ = right(root, nil, 0, root.color, 0, 0)
        } else {
            let (_, kids) = add(root, nil, 0, root.color, 0, 0)
            var x: Double = 0
            var heads: [Int] = []
            if spots[0].hides == 0 {
                for k in kids {
                    let first: Int = spots.count
                    _ = listed(k, root.id, 1, tint(k, 1, nil), x, spots[0].h + drop)
                    heads.append(first)
                    x = (spots[first...].map { $0.x + $0.w + ($0.hides > 0 ? dot : 0) }.max() ?? x) + column
                }
            }
            if let a = heads.first, let z = heads.last { spots[0].x = (spots[a].midX + spots[z].midX) / 2 - spots[0].w / 2 }
        }
        let ox: Double = spots[0].x, oy: Double = spots[0].y
        var box = Box(left: 0, top: 0, right: 0, bottom: 0)
        var at: [String: Int] = [:]
        for i in spots.indices {
            spots[i].x = r2(spots[i].x - ox)
            spots[i].y = r2(spots[i].y - oy)
            let s: Spot = spots[i]
            if at[s.id] == nil { at[s.id] = i }
            box.left = min(box.left, s.x)
            box.top = min(box.top, s.y)
            box.right = max(box.right, s.x + s.w + (s.hides > 0 ? dot : 0))
            box.bottom = max(box.bottom, s.y + s.h)
        }
        var lines: [Line] = []
        for s in spots.dropFirst() {
            guard let up = s.up, let a = at[up] else { continue }
            lines.append(Line(from: up, to: s.id, color: s.color, width: s.level == 1 ? 3 : s.level == 2 ? 2 : 1.5,
                              strokes: curve(from: spots[a], to: s, way)))
        }
        box = Box(left: r2(box.left), top: r2(box.top), right: r2(box.right), bottom: r2(box.bottom))
        return Laid(way: way, spots: spots, lines: lines, box: box)
    }

    /// A branch's line: a soft curve out of the node before it (in a list: down its side and in).
    private static func curve(from a: Spot, to b: Spot, _ way: Way) -> [Stroke] {
        if way == .right {
            let x0: Double = a.x + a.w, m: Double = (x0 + b.x) / 2
            return [.move(x0, a.midY), .curve(m, a.midY, m, b.midY, b.x, b.midY)]
        }
        let y0: Double = a.y + a.h
        if a.level == 0 {
            let m: Double = (y0 + b.y) / 2
            return [.move(a.midX, y0), .curve(a.midX, m, b.midX, m, b.midX, b.y)]
        }
        let x0: Double = a.x + indent / 2, y1: Double = b.midY
        return [.move(x0, y0), .line(x0, y1 - 8), .curve(x0, y1 - 3, x0 + 3, y1, x0 + 8, y1), .line(b.x, y1)]
    }

    // MARK: the arrow keys

    public enum Arrow: String, Sendable { case left = "ArrowLeft", right = "ArrowRight", up = "ArrowUp", down = "ArrowDown" }

    /// The node an arrow goes to from `id`, by where they are: the nearest that way, a branch's own line first.
    public static func step(_ l: Laid, _ id: String, _ key: Arrow) -> String? {
        guard let i = l.spots.firstIndex(where: { $0.id == id }) else { return nil }
        let s: Spot = l.spots[i]
        if l.way == .right, key == .left { return s.up }
        let flat: Bool = key == .left || key == .right
        let sign: Double = key == .right || key == .down ? 1 : -1
        if l.way == .down {
            let heads: [Spot] = l.spots.filter { $0.level == 1 }
            let first: String? = l.spots.first { $0.up == id }?.id
            if s.level == 0 { return key == .down ? heads.min { abs($0.midX - s.midX) < abs($1.midX - s.midX) }?.id : nil }
            if key == .up, s.level == 1 { return s.up }
            if s.level == 1 {
                if key == .down { return first }
                let to: Int = (heads.firstIndex { $0.id == id } ?? 0) + (key == .right ? 1 : -1)
                return heads.indices.contains(to) ? heads[to].id : nil
            }
            // (down a list: the line above or below, which is the order they were laid in)
            if key == .up || key == .down {
                let to: Int = i + (key == .down ? 1 : -1)
                guard l.spots.indices.contains(to) else { return nil }
                let o: Spot = l.spots[to]
                return o.level > 0 && (key == .up || o.level > 1) ? o.id : nil
            }
            if key == .left { return s.up }
            if let first { return first }
        }
        let kin: [Spot] = l.way == .right && key == .right ? l.spots.filter { $0.up == id } : l.spots
        var best: String?
        var least = Double.infinity
        for o in kin where o.id != id {
            let dx: Double = o.midX - s.midX, dy: Double = o.midY - s.midY
            // how far on along the key's way, edge to edge, and how far off to the side
            let on: Double, off: Double, askew: Double
            if flat {
                on = sign > 0 ? o.x - s.x - s.w : s.x - o.x - o.w
                off = max(0, abs(dy) - (s.h + o.h) / 2)
                askew = abs(dy)
            } else {
                on = sign > 0 ? o.y - s.y - s.h : s.y - o.y - o.h
                off = max(0, max(s.x, o.x) - min(s.x + s.w, o.x + o.w))
                askew = abs(o.x - s.x)
            }
            if (flat ? dx : dy) * sign <= 0 || on < -4 { continue }
            let far: Double = max(0, on) + off * 2.5 + askew * 0.2 + (o.level == s.level ? 0 : 6)
            if far < least { least = far; best = o.id }
        }
        return best
    }

    // MARK: a branch dragged

    public struct Drop: Equatable, Sendable {
        public var parent: String
        public var before: String?
        /// the line to show
        public var x, y, w, h: Double
        /// how near the finger is
        public var far: Double
    }

    /// Where a branch let go at x, y would go; `skip`: the nodes being dragged. Nil: out on the board, a map of its own.
    public static func dropAt(_ l: Laid, x: Double, y: Double, skip: Set<String>, reach: Double = 64) -> Drop? {
        var near: Spot?
        var far = Double.infinity
        for s in l.spots where !skip.contains(s.id) {
            let d: Double = hypot(max(s.x - x, 0, x - s.x - s.w), max(s.y - y, 0, y - s.y - s.h))
            if d < far { far = d; near = s }
        }
        guard let n = near, far <= reach else { return nil }
        func kids(_ id: String) -> [Spot] { l.spots.filter { $0.up == id && !skip.contains($0.id) } }
        func inRow(_ up: Spot) -> Bool { l.way == .down && up.id == l.spots[0].id }
        func slot(_ up: Spot, _ i: Int) -> Drop {
            let ks: [Spot] = kids(up.id)
            let a: Spot? = ks.indices.contains(i - 1) ? ks[i - 1] : nil
            let b: Spot? = ks.indices.contains(i) ? ks[i] : nil
            let bar: (Double, Double, Double, Double)
            if let c = a ?? b {
                if inRow(up) {
                    let at: Double = b.map { b in a.map { ($0.x + $0.w + b.x) / 2 - 2 } ?? b.x - 14 } ?? c.x + c.w + 10
                    bar = (at, c.y, 4, c.h)
                } else {
                    let at: Double
                    if let b {
                        // (between two: half way)
                        at = a.map { (l.way == .down ? b.y - row / 2 : ($0.y + $0.h + b.y) / 2) - 2 } ?? b.y - 6
                    } else {
                        // (past the last one of a list: under all that is in it)
                        let foot: [Double] = l.way == .down ? l.spots.filter { within(l, $0, c.id) }.map { $0.y + $0.h } : []
                        at = max(c.y + c.h, foot.max() ?? -.infinity) + 2
                    }
                    bar = (c.x, at, min(120, max(56, c.w)), 4)
                }
            } else if inRow(up) {
                bar = (up.midX - 28, up.y + up.h + 20, 56, 4)
            } else if l.way == .right {
                bar = (up.x + up.w + (up.hides > 0 ? dot : 0) + 14, up.midY - 2, 56, 4)
            } else {
                bar = (up.x + indent, up.y + up.h + 3, 56, 4)
            }
            return Drop(parent: up.id, before: b?.id, x: r2(bar.0), y: r2(bar.1), w: r2(bar.2), h: r2(bar.3), far: far)
        }
        func inside(_ up: Spot) -> Drop {
            let ks: [Spot] = kids(up.id)
            return slot(up, ks.firstIndex { inRow(up) ? x < $0.midX : y < $0.midY } ?? ks.count)
        }
        guard let up = n.up.flatMap({ l.spot($0) }) else { return inside(n) }
        func place(after: Bool) -> Drop { slot(up, (kids(up.id).firstIndex { $0.id == n.id } ?? 0) + (after ? 1 : 0)) }
        if inRow(up) {
            let f: Double = (x - n.x) / n.w
            return y > n.y + n.h || (f > 0.3 && f < 0.7) ? inside(n) : place(after: f > 0.5)
        }
        if x > n.x + n.w * 0.62 { return inside(n) }
        return place(after: y > n.midY)
    }
    private static func within(_ l: Laid, _ s: Spot, _ id: String) -> Bool {
        var p: Spot? = s
        while let q = p {
            if q.id == id { return true }
            p = q.up.flatMap { l.spot($0) }
        }
        return false
    }
}

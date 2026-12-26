import Foundation

/// Arrows on a board (nexus docs/data-format.md "Arrow": a `link` with `show: arrow`), without the screen; the laptop's board/arrows.ts.
/// An arrow goes from a side of one thing to the facing side of the other; several on one side share it out in the order of where they
/// go, so they don't cross or lie on each other. The sides and the places on them are the laptop's (Fixtures/shared/arrows).
public enum BoardArrows {
    public typealias Box = BoardSections.Box
    public enum Side: String, CaseIterable, Sendable { case l, r, t, b }
    public enum Line: String, CaseIterable, Sendable { case curve, elbow, straight }
    public enum Heads: String, CaseIterable, Sendable { case end, both, none }

    public struct Pt: Hashable, Sendable {
        public var x, y: Double
        public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    }
    /// A thing an arrow ends at. `key` is what shares its sides: the thing's id; a spot on a page has its own.
    public struct End: Sendable {
        public var key: String
        public var box: Box
        public init(key: String, box: Box) { self.key = key; self.box = box }
    }
    /// Where an arrow leaves its first thing and reaches its second.
    public struct Ends: Equatable, Sendable {
        public var from: Side, to: Side
        public var p = Pt(0, 0), q = Pt(0, 0)
    }

    /// the room between a thing and an arrow's end, the most between two on one side, the head's length
    public static let gap = 5.0, step = 36.0, head = 9.0

    private static func middle(_ b: Box) -> Pt { let m = b.middle; return Pt(m.x, m.y) }

    // MARK: the item

    /// A link drawn as an arrow: both ends are on this board.
    public static func isArrow(_ it: BoardItem) -> Bool {
        guard it.type == "link", it.json["show"]?.string == "arrow" else { return false }
        for s in ["a", "b"] {
            guard let e = it.json[s], let on = e["on"]?.string, !on.isEmpty, (e["board"]?.string ?? "").isEmpty else { return false }
        }
        return true
    }
    public static func line(_ it: BoardItem) -> Line { Line(rawValue: it.string("line") ?? "") ?? .curve }
    public static func heads(_ it: BoardItem) -> Heads { Heads(rawValue: it.string("heads") ?? "") ?? .end }
    public static func label(_ it: BoardItem) -> String { (it.string("label") ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Its colour, when that is one of the palette's (a link's colour is stored as a hex).
    public static func color(_ it: BoardItem) -> CardColor? {
        let c: String = (it.string("color") ?? "").uppercased()
        return CardColor.allCases.first { $0.hex == c }
    }
    /// Its own hex, when it isn't the palette's.
    public static func ownHex(_ it: BoardItem) -> String? {
        guard color(it) == nil, let c = it.string("color"), c.range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil else { return nil }
        return c
    }

    /// A new one between two ends, `from` the first thing's box.
    public static func item(id: String, a: JSONValue, b: JSONValue, from: Box, color: CardColor?, line: Line, by: String, now: Date = Date()) -> BoardItem {
        var f: [(String, JSONValue)] = [("show", .string("arrow")), ("a", a), ("b", b)]
        if let color { f.append(("color", .string(color.hex))) }
        if line != .curve { f.append(("line", .string(line.rawValue))) }
        f.append(("made", .string(BoardLinks.iso(now))))
        if !by.isEmpty { f.append(("by", .string(by))) }
        return BoardItem(id: id, type: "link", x: (from.x1 + 4).rounded(), y: (from.y0 - 22).rounded(), fields: f)
    }

    // MARK: spots on a printout

    /// The end at a point of a page (what a tap of the laptop's Link tool gives).
    public static func pageEnd(_ pdf: String, _ s: BoardFiles.PdfSegment, x: Double, y: Double) -> JSONValue {
        let fx: Double = (x - s.x) / s.w, fy: Double = s.top + ((y - s.y) / s.h) * (s.bottom - s.top)
        return .object([("on", .string(pdf)), ("page", .number(Double(s.page + 1))), ("fx", .number(BoardLinks.r4(fx))), ("fy", .number(BoardLinks.r4(fy)))])
    }

    /// Where such an end is, and what shares its sides; nil when the page isn't there.
    public static func pageSpot(_ e: JSONValue, _ segments: [BoardFiles.PdfSegment]) -> End? {
        guard let on = e["on"]?.string, let page = e["page"]?.number else { return nil }
        func part(_ k: String) -> Double { e[k].flatMap(BoardLinks.numeric) ?? 0 }
        let fx: Double = part("fx"), fy: Double = part("fy")
        let there = segments.filter { Double($0.page + 1) == page }
        guard let s = there.first(where: { fy >= $0.top && fy <= $0.bottom }) ?? there.first else { return nil }
        let span: Double = s.bottom > s.top ? s.bottom - s.top : 1
        let x: Double = s.x + fx * s.w, y: Double = s.y + (fy - s.top) / span * s.h
        let w: Double = part("fw") * s.w, h: Double = part("fh") / span * s.h
        let b: Box = w > 0 || h > 0 ? Box(x, y, x + w, y + h) : Box(x - 4, y - 4, x + 4, y + 4)
        return End(key: "\(on)#\(page),\(fx),\(fy)", box: b)
    }

    // MARK: its ends

    /// The sides that face each other: left and right when the room between the two is wider than it is high, else top and bottom.
    public static func sides(_ a: Box, _ b: Box) -> (from: Side, to: Side) {
        let m = middle(a), n = middle(b)
        let gx: Double = max(b.x0 - a.x1, a.x0 - b.x1), gy: Double = max(b.y0 - a.y1, a.y0 - b.y1)
        if gx >= gy { return n.x >= m.x ? (.r, .l) : (.l, .r) }
        return n.y >= m.y ? (.b, .t) : (.t, .b)
    }

    /// A point on a side, `off` along from its middle, `gap` outside it.
    static func onSide(_ b: Box, _ s: Side, _ off: Double, gap: Double = gap) -> Pt {
        let m = middle(b)
        switch s {
        case .l: return Pt(b.x0 - gap, m.y + off)
        case .r: return Pt(b.x1 + gap, m.y + off)
        case .t: return Pt(m.x + off, b.y0 - gap)
        case .b: return Pt(m.x + off, b.y1 + gap)
        }
    }

    /// Every arrow's two ends, by its id.
    public static func ends(_ arrows: [(id: String, a: End, b: End)]) -> [String: Ends] {
        struct Place: Hashable { var key: String; var side: Side }
        struct One { var id: String; var first: Bool; var box: Box; var to: Double }
        var out: [String: Ends] = [:]
        var sides: [Place: [One]] = [:]
        for r in arrows {
            let s = BoardArrows.sides(r.a.box, r.b.box)
            let ca = middle(r.a.box), cb = middle(r.b.box)
            out[r.id] = Ends(from: s.from, to: s.to)
            func put(_ e: End, _ side: Side, _ first: Bool, _ far: Pt) {
                let to: Double = side == .l || side == .r ? far.y : far.x
                sides[Place(key: e.key, side: side), default: []].append(One(id: r.id, first: first, box: e.box, to: to))
            }
            put(r.a, s.from, true, cb)
            put(r.b, s.to, false, ca)
        }
        for (place, all) in sides {
            let list: [One] = all.count > 1 ? all.sorted { $0.to == $1.to ? $0.id < $1.id : $0.to < $1.to } : all
            let box: Box = all[0].box
            let len: Double = place.side == .l || place.side == .r ? box.h : box.w
            let apart: Double = min(step, len / Double(list.count + 1))
            for (i, e) in list.enumerated() {
                let at: Pt = onSide(e.box, place.side, (Double(i) - Double(list.count - 1) / 2) * apart)
                if e.first { out[e.id]?.p = at } else { out[e.id]?.q = at }
            }
        }
        return out
    }

    // MARK: its line

    public enum Step: Equatable, Sendable {
        case move(Pt), line(Pt), quad(Pt, to: Pt), curve(Pt, Pt, to: Pt), close
    }
    public struct HeadAt: Equatable, Sendable {
        public var at: Pt
        /// the way it looks, in degrees (0: to the right)
        public var turn: Double
    }
    public struct Drawn: Sendable {
        /// the line, stopping inside the heads
        public var path: [Step]
        public var heads: [HeadAt]
        /// the middle of the line, where its label is
        public var mid: Pt
        /// points along it, for what is near it, and the box round them
        public var pts: [Pt]
        public var box: Box
    }

    private static func normal(_ s: Side) -> Pt {
        switch s {
        case .l: return Pt(-1, 0)
        case .r: return Pt(1, 0)
        case .t: return Pt(0, -1)
        case .b: return Pt(0, 1)
        }
    }
    private static func out(_ p: Pt, _ s: Side, _ d: Double) -> Pt { let n = normal(s); return Pt(p.x + n.x * d, p.y + n.y * d) }
    private static func half(_ a: Pt, _ b: Pt) -> Pt { Pt((a.x + b.x) / 2, (a.y + b.y) / 2) }

    /// An arrow's line between its ends. `k`: how much bigger the heads are drawn (the board zoomed out).
    public static func drawn(_ e: Ends, _ line: Line, _ heads: Heads, k: Double = 1) -> Drawn {
        let back: Double = head * 0.7 * k
        var ta: Pt = normal(e.from), tb: Pt = normal(e.to)
        let shape: (path: [Step], pts: [Pt], mid: Pt)
        switch line {
        case .straight:
            let dx: Double = e.q.x - e.p.x, dy: Double = e.q.y - e.p.y
            let long: Double = hypot(dx, dy) > 0 ? hypot(dx, dy) : 1
            let u = Pt(dx / long, dy / long), b: Double = min(back, long / 3)
            ta = u
            tb = Pt(-u.x, -u.y)
            let from: Pt = heads == .both ? Pt(e.p.x + u.x * b, e.p.y + u.y * b) : e.p
            let to: Pt = heads == .none ? e.q : Pt(e.q.x - u.x * b, e.q.y - u.y * b)
            shape = ([.move(from), .line(to)], [e.p, e.q], half(e.p, e.q))
        case .elbow: shape = elbow(e, heads, back)
        case .curve: shape = curve(e, heads, back)
        }
        func turn(_ v: Pt) -> Double { (atan2(-v.y, -v.x) * 180 / .pi * 10).rounded() / 10 + 0 }
        var hs: [HeadAt] = []
        if heads != .none { hs.append(HeadAt(at: e.q, turn: turn(tb))) }
        if heads == .both { hs.append(HeadAt(at: e.p, turn: turn(ta))) }
        var b = Box(e.p.x, e.p.y, e.p.x, e.p.y)
        for p in shape.pts { b = Box(min(b.x0, p.x), min(b.y0, p.y), max(b.x1, p.x), max(b.y1, p.y)) }
        return Drawn(path: shape.path, heads: hs, mid: shape.mid, pts: shape.pts, box: b)
    }

    /// How far on the second thing is, the way the first side looks, and where the line itself starts and stops.
    private static func inside(_ e: Ends, _ heads: Heads, _ back: Double) -> (flat: Bool, far: Double, p: Pt, q: Pt) {
        let flat: Bool = e.from == .l || e.from == .r, n: Pt = normal(e.from)
        let far: Double = flat ? (e.q.x - e.p.x) * n.x : (e.q.y - e.p.y) * n.y
        let b: Double = min(back, max(far / 3, 1))
        return (flat, far, heads == .both ? out(e.p, e.from, b) : e.p, heads == .none ? e.q : out(e.q, e.to, b))
    }

    private static func elbow(_ e: Ends, _ heads: Heads, _ back: Double) -> (path: [Step], pts: [Pt], mid: Pt) {
        let i = inside(e, heads, back), flat: Bool = i.flat, p: Pt = e.p, q: Pt = e.q
        let m: Double = flat ? (p.x + q.x) / 2 : (p.y + q.y) / 2
        let c1: Pt = flat ? Pt(m, p.y) : Pt(p.x, m), c2: Pt = flat ? Pt(m, q.y) : Pt(q.x, m)
        let side: Double = flat ? q.y - p.y : q.x - p.x
        let pts: [Pt] = [p, c1, c2, q], mid: Pt = half(c1, c2)
        // (as good as level: one line)
        if abs(side) < 1.5 { return ([.move(i.p), .line(i.q)], pts, mid) }
        let r: Double = min(12, abs(side) / 2, abs(m - (flat ? i.p.x : i.p.y)), abs(m - (flat ? i.q.x : i.q.y)))
        let ahead: Double = m - (flat ? p.x : p.y)
        let go: Double = ahead > 0 ? 1 : ahead < 0 ? -1 : 0, s: Double = side > 0 ? 1 : -1
        func v(_ c: Pt, _ along: Double, _ across: Double) -> Pt { flat ? Pt(c.x + along, c.y + across) : Pt(c.x + across, c.y + along) }
        return ([.move(i.p), .line(v(c1, -go * r, 0)), .quad(c1, to: v(c1, 0, s * r)), .line(v(c2, 0, -s * r)),
                 .quad(c2, to: v(c2, go * r, 0)), .line(i.q)], pts, mid)
    }

    /// Out of each side at a right angle; a long way across bends more gently.
    private static func curve(_ e: Ends, _ heads: Heads, _ back: Double) -> (path: [Step], pts: [Pt], mid: Pt) {
        let i = inside(e, heads, back), p: Pt = e.p, q: Pt = e.q
        let across: Double = abs(i.flat ? q.y - p.y : q.x - p.x)
        let h: Double = i.far > 0 ? max(i.far / 2, min(50, across * 0.3)) : 50 + min(60, -i.far / 2)
        let a: Pt = out(p, e.from, h), c: Pt = out(q, e.to, h)
        let pts: [Pt] = (0...16).map { n in
            let t: Double = Double(n) / 16, u: Double = 1 - t
            let w0: Double = u * u * u, w1: Double = 3 * u * u * t, w2: Double = 3 * u * t * t, w3: Double = t * t * t
            return Pt(w0 * p.x + w1 * a.x + w2 * c.x + w3 * q.x, w0 * p.y + w1 * a.y + w2 * c.y + w3 * q.y)
        }
        return ([.move(i.p), .curve(a, c, to: i.q)], pts, pts[8])
    }

    /// A head's shape at its place, turned and sized.
    public static func headPath(_ h: HeadAt, k: Double = 1) -> [Step] {
        let a: Double = h.turn * .pi / 180, c: Double = cos(a) * k, s: Double = sin(a) * k
        func p(_ x: Double, _ y: Double) -> Pt { Pt(h.at.x + x * c - y * s, h.at.y + x * s + y * c) }
        return [.move(p(0, 0)), .line(p(-9, -4.4)), .quad(p(-7.2, 0), to: p(-9, 4.4)), .close]
    }

    // MARK: along it

    /// How far a point is from a line through points.
    public static func away(_ pts: [Pt], _ x: Double, _ y: Double) -> Double {
        var best = Double.infinity
        for (a, b) in zip(pts, pts.dropFirst()) {
            let dx: Double = b.x - a.x, dy: Double = b.y - a.y, l: Double = dx * dx + dy * dy
            let t: Double = l > 0 ? max(0, min(1, ((x - a.x) * dx + (y - a.y) * dy) / l)) : 0
            best = min(best, hypot(x - a.x - t * dx, y - a.y - t * dy))
        }
        return best
    }

    /// The point a part of the way along a line through points.
    public static func along(_ pts: [Pt], _ part: Double) -> Pt {
        let steps = Array(zip(pts, pts.dropFirst()))
        let len: [Double] = steps.map { hypot($1.x - $0.x, $1.y - $0.y) }
        var left: Double = part * len.reduce(0, +)
        for (s, l) in zip(steps, len) {
            if left <= l, l > 0 { return Pt(s.0.x + (s.1.x - s.0.x) * left / l, s.0.y + (s.1.y - s.0.y) * left / l) }
            left -= l
        }
        return pts.last ?? Pt(0, 0)
    }

    public struct Label: Sendable {
        public var id: String, pts: [Pt], mid: Pt, w: Double, h: Double
        public init(id: String, pts: [Pt], mid: Pt, w: Double, h: Double) { self.id = id; self.pts = pts; self.mid = mid; self.w = w; self.h = h }
    }
    /// Where each label goes: the middle of its line, or a little along it when another label is there already. One that isn't in the
    /// answer isn't shown: zoomed out (`k` over 1) it would hide the whole of a short arrow.
    public static func labelSpots(_ labels: [Label], k: Double = 1) -> [String: Pt] {
        var put: [Box] = []
        var spots: [String: Pt] = [:]
        for l in labels {
            guard let a = l.pts.first, let b = l.pts.last else { continue }
            let w: Double = l.w * k / 2 + 2, h: Double = l.h * k / 2 + 2
            if k > 1, abs(b.x - a.x) < 2 * w + 12 * k, abs(b.y - a.y) < 2 * h + 12 * k { continue }
            func free(_ p: Pt) -> Bool { put.allSatisfy { p.x + w <= $0.x0 || p.x - w >= $0.x1 || p.y + h <= $0.y0 || p.y - h >= $0.y1 } }
            var p: Pt = l.mid
            if !free(p) { p = [0.4, 0.6, 0.3, 0.7, 0.22, 0.78].lazy.map { along(l.pts, $0) }.first(where: free) ?? p }
            put.append(Box(p.x - w, p.y - h, p.x + w, p.y + h))
            spots[l.id] = p
        }
        return spots
    }

    /// The counter-scale of what keeps readable as the board is zoomed out (labels never under 11 points, heads, the line): in steps, so
    /// a zoom draws the arrows again a few times and not on every frame.
    public static func keepK(_ zoom: Double) -> Double {
        let want: Double = 11 / 12 / max(zoom, 0.01)
        return want <= 1 ? 1 : (pow(1.08, (log(want) / log(1.08)).rounded(.up)) * 1000).rounded() / 1000
    }
    /// labels are gone under this zoom
    public static let labelsFrom = 0.3

    // MARK: making one

    /// Where a new block at the end of an arrow let go at x, y on empty board goes: the side it is reached by is there.
    public static func newAt(_ from: Box, _ x: Double, _ y: Double, w: Double, h: Double) -> Pt {
        let to: Side = sides(from, Box(x, y, x, y)).to
        let nx: Double = to == .l ? x + gap : to == .r ? x - w - gap : x - w / 2
        let ny: Double = to == .t ? y + gap : to == .b ? y - h - gap : y - h / 2
        return Pt(nx.rounded(), ny.rounded())
    }

    /// Two ends that are one thing (two spots on one printout are two).
    public static func same(_ a: JSONValue, _ b: JSONValue) -> Bool {
        guard a["on"]?.string == b["on"]?.string else { return false }
        guard let p = a["page"]?.number, let q = b["page"]?.number else { return true }
        return p == q && a["fx"]?.number == b["fx"]?.number && a["fy"]?.number == b["fy"]?.number
    }

    /// The dots at a thing's sides, `out` from it (screen points): dragged, each starts an arrow.
    public static func dots(_ b: Box, out: Double) -> [(side: Side, at: Pt)] { [.t, .r, .b, .l].map { ($0, onSide(b, $0, 0, gap: out)) } }

    /// The dot a finger at `p` is on. A finger on the thing or right at its edge moves or sizes it, and so does one nearer to `handle`.
    public static func dot(at p: Pt, _ b: Box, out: Double, reach: Double, handle: Pt?) -> Side? {
        let off: Double = max(b.x0 - p.x, p.x - b.x1, b.y0 - p.y, p.y - b.y1)
        guard off > 12 else { return nil }
        func far(_ q: Pt) -> Double { hypot(q.x - p.x, q.y - p.y) }
        guard let best = dots(b, out: out).min(by: { far($0.at) < far($1.at) }), far(best.at) <= reach else { return nil }
        if let handle, far(handle) < far(best.at) { return nil }
        return best.side
    }
}

extension CardColor {
    /// The board's palette (nexus desktop board/things.css): the one place its hues are written.
    public var hex: String {
        switch self {
        case .yellow: return "#E2B007"
        case .green: return "#3FA45B"
        case .blue: return "#3D7BE0"
        case .pink: return "#DE5C9D"
        case .orange: return "#E8833A"
        case .purple: return "#8A63D2"
        case .red: return "#D9483B"
        case .grey: return "#77776F"
        }
    }
}

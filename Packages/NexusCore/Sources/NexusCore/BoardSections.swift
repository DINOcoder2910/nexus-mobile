import Foundation

/// Sections on a board (nexus docs/data-format.md "Section"; the laptop's desktop/src/board/sections.ts): the geometry, without the
/// screen. A thing is in the smallest section its middle is in. Nothing stored says so, so the laptop, its core and this give the same
/// answers (the shared cases in Fixtures/shared/sections).
public enum BoardSections {
    public static let type = "section"
    public static let minW: Double = 120, minH: Double = 80
    /// what a tap makes instead of a drag
    public static let usual: (w: Double, h: Double) = (560, 360)

    public struct Box: Equatable, Sendable {
        public var x0, y0, x1, y1: Double
        public init(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) { self.x0 = x0; self.y0 = y0; self.x1 = x1; self.y1 = y1 }
        public var w: Double { x1 - x0 }
        public var h: Double { y1 - y0 }
        public var area: Double { w * h }
        public var middle: (x: Double, y: Double) { ((x0 + x1) / 2, (y0 + y1) / 2) }
        public func moved(_ dx: Double, _ dy: Double) -> Box { Box(x0 + dx, y0 + dy, x1 + dx, y1 + dy) }
        public func holds(_ x: Double, _ y: Double) -> Bool { x >= x0 && x <= x1 && y >= y0 && y <= y1 }
        public static func round(_ all: [Box]) -> Box? {
            guard var b = all.first else { return nil }
            for o in all.dropFirst() { b = Box(min(b.x0, o.x0), min(b.y0, o.y0), max(b.x1, o.x1), max(b.y1, o.y1)) }
            return b
        }
    }

    /// Something on the board as drawn (a printout: the line along its top). `section`: it is one itself.
    public struct Thing: Equatable, Sendable {
        public var id: String
        public var box: Box
        public var section: Bool
        public init(id: String, box: Box, section: Bool = false) { self.id = id; self.box = box; self.section = section }
    }

    /// A side or a corner of a box: which edges move with the finger.
    public enum Edge: String, CaseIterable, Sendable {
        case n, s, e, w, ne, nw, se, sw
        public func moves(_ side: Character) -> Bool { rawValue.contains(side) }
    }

    public static func isSection(_ it: BoardItem) -> Bool { it.type == type }
    public static func isFolded(_ it: BoardItem) -> Bool { isSection(it) && it.json["fold"]?.bool == true }
    public static func color(_ it: BoardItem) -> CardColor? { it.string("color").flatMap { CardColor(rawValue: $0) } }
    public static func title(_ it: BoardItem) -> String { (it.string("title") ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    public static func box(_ it: BoardItem) -> Box { Box(it.x, it.y, it.x + (it.w ?? 0), it.y + (it.h ?? 0)) }

    /// A new one, as the laptop writes it.
    public static func item(id: String, box b: Box, color: CardColor?) -> BoardItem {
        var f: [(String, JSONValue)] = [("w", .number(b.w)), ("h", .number(b.h)), ("title", .string(""))]
        if let color { f.append(("color", .string(color.rawValue))) }
        return BoardItem(id: id, type: type, x: b.x0, y: b.y0, fields: f)
    }

    // MARK: what is in what

    /// The section a thing is in: the smallest its middle is in (the same size: the later one); a section only in a bigger one.
    public static func home(of b: Box, section: Bool = false, in sections: [Thing]) -> String? {
        let m = b.middle
        var best: Thing?
        for s in sections {
            if !s.box.holds(m.x, m.y) || (section && s.box.area <= b.area) { continue }
            if let had = best, s.box.area > had.box.area { continue }
            best = s
        }
        return best?.id
    }

    /// Each thing's section (the ones in none are left out).
    public static func homes(_ things: [Thing]) -> [String: String] {
        let secs: [Thing] = things.filter(\.section)
        guard !secs.isEmpty else { return [:] }
        var out: [String: String] = [:]
        for t in things { if let h = home(of: t.box, section: t.section, in: secs) { out[t.id] = h } }
        return out
    }

    /// Whether something whose section is `home` is in one of `ids`, however deep.
    public static func within(_ home: String?, _ ids: Set<String>, homes: [String: String]) -> Bool {
        // (a section is only ever in a bigger one, so this ends)
        var h: String? = home
        while let at = h {
            if ids.contains(at) { return true }
            h = homes[at]
        }
        return false
    }

    /// Everything in the sections `ids`, and in the sections in them (not `ids` themselves).
    public static func inside(_ ids: Set<String>, homes: [String: String]) -> Set<String> {
        guard !ids.isEmpty else { return [] }
        return Set(homes.keys.filter { !ids.contains($0) && within(homes[$0], ids, homes: homes) })
    }

    /// The sections things would land in, moved by dx, dy, that aren't theirs now (`moving` ones don't count).
    public static func landing(_ things: [Thing], dx: Double, dy: Double, sections: [Thing], was: [String: String], moving: Set<String>) -> Set<String> {
        let still: [Thing] = sections.filter { !moving.contains($0.id) }
        guard !still.isEmpty else { return [] }
        var out = Set<String>()
        for t in things {
            if let h = home(of: t.box.moved(dx, dy), section: t.section, in: still), h != was[t.id] { out.insert(h) }
        }
        return out
    }

    /// The folded section a point is in: what is put there would vanish into it, so it opens.
    public static func folded(atX x: Double, y: Double, sections: [Thing], homes: [String: String], shut: Set<String>) -> String? {
        var h: String? = home(of: Box(x, y, x, y), in: sections)
        while let at = h {
            if shut.contains(at) { return at }
            h = homes[at]
        }
        return nil
    }

    /// "3 things + ink", a folded section's own count.
    public static func countWords(things n: Int, ink: Int) -> String {
        if n > 0 { return "\(n) \(n == 1 ? "thing" : "things")" + (ink > 0 ? " + ink" : "") }
        return ink > 0 ? "ink" : "empty"
    }

    // MARK: its shape

    // (as JavaScript rounds: a half goes up, below 0 too)
    private static func whole(_ v: Double) -> Double { (v + 0.5).rounded(.down) }

    /// A box with one of its edges or corners dragged by dx, dy; whole numbers, never smaller than `min`.
    public static func resized(_ b: Box, _ edge: Edge, _ dx: Double, _ dy: Double, min least: (w: Double, h: Double) = (minW, minH)) -> Box {
        var r = b
        if edge.moves("w") { r.x0 = Swift.min(whole(b.x0 + dx), b.x1 - least.w) }
        if edge.moves("e") { r.x1 = Swift.max(whole(b.x1 + dx), b.x0 + least.w) }
        if edge.moves("n") { r.y0 = Swift.min(whole(b.y0 + dy), b.y1 - least.h) }
        if edge.moves("s") { r.y1 = Swift.max(whole(b.y1 + dy), b.y0 + least.h) }
        return r
    }

    /// A new section's box round things. `onSections`: room for the title of a section among them too.
    public static func around(_ b: Box, onSections: Bool = false, pad: Double = 28) -> Box {
        let x0: Double = (b.x0 - pad).rounded(.down)
        let y0: Double = (b.y0 - pad - (onSections ? 30 : 0)).rounded(.down)
        return Box(x0, y0, max((b.x1 + pad).rounded(.up), x0 + minW), max((b.y1 + pad).rounded(.up), y0 + minH))
    }

    /// What was dragged out as a new section's box: whole numbers, never too small.
    public static func drawn(_ b: Box) -> Box {
        let x0: Double = whole(b.x0), y0: Double = whole(b.y0)
        return Box(x0, y0, max(whole(b.x1), x0 + minW), max(whole(b.y1), y0 + minH))
    }

    // MARK: Tidy up

    /// Things as they are read: row by row, each row from the left (a thing whose top is above the row's middle is in that row).
    public static func readingOrder(_ things: [Thing]) -> [Thing] {
        var left: [Thing] = things.enumerated().sorted { a, b in
            (a.element.box.y0, a.element.box.x0, a.offset) < (b.element.box.y0, b.element.box.x0, b.offset)
        }.map(\.element)
        var out: [Thing] = []
        while let first = left.first {
            let m: Double = first.box.middle.y
            var row: [Thing] = left.filter { $0.box.y0 <= m }
            // (a box of no sense, its foot above its top, is a row of its own)
            if row.isEmpty { row = [first] }
            let ids = Set(row.map(\.id))
            left.removeAll { ids.contains($0.id) }
            out += row.enumerated().sorted { a, b in (a.element.box.x0, a.offset) < (b.element.box.x0, b.offset) }.map(\.element)
        }
        return out
    }

    /// Where each thing goes in a neat grid from `x`, `y`, no wider than `width` when that can be, in reading order. Things of about one
    /// width stand in columns, each under the shortest; mixed ones in rows. Each thing's move, and the grid's far corner.
    public static func tidied(_ things: [Thing], x atX: Double, y atY: Double, width: Double, gap: Double = 24)
        -> (moves: [String: (dx: Double, dy: Double)], endX: Double, endY: Double) {
        let list: [Thing] = readingOrder(things)
        var moves: [String: (dx: Double, dy: Double)] = [:]
        let wide: Double = max(1, list.map(\.box.w).max() ?? 1)
        let cols: Int = min(list.count, max(1, Int(((width + gap) / (wide + gap)).rounded(.down))))
        var ex: Double = atX, ey: Double = atY
        func put(_ t: Thing, _ x: Double, _ y: Double) {
            moves[t.id] = (dx: whole(x) - t.box.x0, dy: whole(y) - t.box.y0)
            ex = max(ex, x + t.box.w)
            ey = max(ey, y + t.box.h)
        }
        if cols > 1 {
            var tops = [Double](repeating: atY, count: cols)
            for t in list {
                var c = 0
                for i in tops.indices where tops[i] < tops[c] - 1 { c = i }
                put(t, atX + Double(c) * (wide + gap), tops[c])
                tops[c] += t.box.h + gap
            }
        } else {
            var x: Double = atX, y: Double = atY, tall: Double = 0
            for t in list {
                if x > atX, x + t.box.w > atX + max(width, wide) {
                    x = atX
                    y += tall + gap
                    tall = 0
                }
                put(t, x, y)
                x += t.box.w + gap
                tall = max(tall, t.box.h)
            }
        }
        return (moves, ex.rounded(.up), ey.rounded(.up))
    }

    // MARK: ink a fold hides

    /// The board's strokes in the files' order again: `shown` as the canvas has them now, `held` the ones a fold keeps off it, each back
    /// where it was in `order` (as last drawn). New ones come after all of that.
    public static func merged(shown: [String], held: Set<String>, order: [String]) -> [String] {
        let known = Set(order)
        let back: [String] = order.filter(held.contains)
        guard !back.isEmpty else { return shown }
        var place: [String: Int] = [:]
        for (i, id) in order.enumerated() { place[id] = i }
        var out: [String] = []
        out.reserveCapacity(shown.count + back.count)
        var k = 0
        for id in shown {
            let at: Int = known.contains(id) ? place[id] ?? order.count : order.count
            while k < back.count, (place[back[k]] ?? 0) < at { out.append(back[k]); k += 1 }
            out.append(id)
        }
        out += back[k...]
        return out
    }
}

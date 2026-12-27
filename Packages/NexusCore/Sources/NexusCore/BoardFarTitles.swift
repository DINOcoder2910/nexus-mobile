import Foundation

/// Which titles show when a board is zoomed out, and where: no two cover each other (nexus desktop/src/board/farplace.ts, by the cases
/// of its dev/unit-boardfar.mjs). Everything is in screen points from the board's origin at the zoom asked for.
public enum BoardFarTitles {
    public typealias Box = BoardSections.Box

    /// Under this zoom the titles show.
    public static let from = 0.45

    /// A thing with something to call it. `at`: the part the title goes on (a printout's first page). `head`: it is called so, not
    /// only its first words. `over`: a mind map, whose title goes over it and not on it.
    public struct Named: Equatable, Sendable {
        public var id, text: String
        public var box: Box
        public var at: Box?
        public var head, over: Bool
        public init(id: String, text: String, box: Box, at: Box? = nil, head: Bool = true, over: Bool = false) {
            self.id = id; self.text = text; self.box = box; self.at = at; self.head = head; self.over = over
        }
    }
    /// `rest`: the second of two lines, where it takes two.
    public struct Placed: Equatable, Sendable {
        public var id, text, rest: String
        public var x, y, w, h, font: Double
        public var head: Bool
        var box: Box { Box(x, y, x + w, y + h) }
    }

    private static let least = 40.0, pad = 5.0
    private static func meets(_ a: Box, _ b: Box) -> Bool { a.x0 < b.x1 && a.x1 > b.x0 && a.y0 < b.y1 && a.y1 > b.y0 }

    /// The titles shown at zoom `z`. `taken`: where the sections' titles are, in screen points too (they win over all). `wide`: how
    /// wide words are at 1 point. Bigger things win over smaller ones, a title over first words.
    public static func place(_ things: [Named], z: Double, taken: [Box], wide: (String) -> Double) -> [Placed] {
        var out: [Placed] = []
        var used: [Box] = taken
        let order: [Named] = things.filter { $0.box.w * z >= least }.sorted { a, b in
            if a.head != b.head { return a.head }
            if a.box.area != b.box.area { return a.box.area > b.box.area }
            return a.id < b.id
        }
        for t in order {
            guard let p = fit(t, z: z, taken: taken, used: used, wide: wide) else { continue }
            used.append(p.box)
            out.append(p)
        }
        return out
    }

    private static func fit(_ t: Named, z: Double, taken: [Box], used: [Box], wide: (String) -> Double) -> Placed? {
        let at: Box = t.at ?? t.box
        let x: Double = at.x0 * z, y: Double = at.y0 * z
        let w: Double = t.box.w * z - max(0, at.x0 - t.box.x0) * z, tall: Double = t.box.h * z
        guard w >= least else { return nil }
        let room: Double = w - pad * 2
        let words: [String] = t.text.components(separatedBy: " ")
        let longest: Double = words.map(wide).max() ?? 0
        // (a little smaller where its longest word would not fit; one that still doesn't is cut short, never broken over two lines)
        let full: Double = !t.head || w < 120 ? 12 : w < 260 ? 13 : 15
        let small: Double = longest > 0 ? (room / longest * 2).rounded(.down) / 2 : full
        let font: Double = small < full && small >= 10.5 ? small : full
        let line: Double = (font * 1.25).rounded()
        // (first words only where there is room for two lines of them in the thing itself)
        if !t.head && (w < 90 || tall < line * 2 + 6) { return nil }
        let need: Double = wide(t.text) * font
        let full1: Double = need.rounded(.up) + pad * 2 + 1
        // (a mind map's: over the map, so its branches can still be made out)
        if t.over {
            let h: Double = line + 4
            let p = Placed(id: t.id, text: t.text, rest: "", x: t.box.x0 * z, y: t.box.y0 * z - h - 2, w: min(t.box.w * z, full1), h: h, font: font, head: t.head)
            return used.contains { meets($0, p.box) } ? nil : p
        }
        var n: Int = words.count
        if need > room { while n > 1 && wide(words.prefix(n).joined(separator: " ")) * font > room { n -= 1 } }
        let rest: String = words.dropFirst(n).joined(separator: " ")
        for two in rest.isEmpty ? [false] : [true, false] {
            let h: Double = two ? line * 2 + 2 : line + 4
            // at its top; where a section's title lies there, right under that
            let across = Box(x, y, x + w, y + h)
            var top: Double = y
            if let over = taken.first(where: { meets(across, $0) }), over.y1 + h <= y + max(tall, h) { top = over.y1 + 1 }
            let p = Placed(id: t.id, text: two ? words.prefix(n).joined(separator: " ") : t.text, rest: two ? rest : "",
                           x: x, y: top, w: min(w, full1), h: h, font: font, head: t.head)
            if !used.contains(where: { meets($0, p.box) }) { return p }
        }
        return nil
    }

    /// A line cut short with a … where it is wider than `room` (`wide`: how wide words are at 1 point).
    public static func cut(_ text: String, font: Double, room: Double, wide: (String) -> Double) -> String {
        if wide(text) * font <= room { return text }
        let all = Array(text)
        func short(_ n: Int) -> String {
            var s = String(all.prefix(n))
            while s.last?.isWhitespace == true { s.removeLast() }
            return s + "…"
        }
        var lo = 0, hi = all.count
        while lo < hi {
            let m: Int = (lo + hi + 1) / 2
            if wide(short(m)) * font <= room { lo = m } else { hi = m - 1 }
        }
        return lo > 0 ? short(lo) : ""
    }
}

import Foundation

/// What sits where in a board's toolbar on this device (Murtaza, Dec 24 2026: "i can choose from the app what goes where"): the top
/// bar's buttons and the drawing row's tools, each on the bar in an order of his or in the ⋯ menu. Nothing can be lost: whatever is
/// off the bar is in the menu. The edit screen is BoardBarEditor.swift; BoardBar draws from this.
public struct BarLayout: Codable, Equatable, Sendable {
    /// One of the two rows: what is on it, in order, and what isn't, in the menu's order.
    public struct Row: Codable, Equatable, Sendable {
        public var on: [String]
        public var off: [String]
        public init(on: [String], off: [String]) { self.on = on; self.off = off }

        public func has(_ id: String) -> Bool { on.contains(id) }

        /// Onto the bar's end, or to the top of the menu. The last one on the bar stays when `keepOne` (a drawing row needs a tool).
        public mutating func set(_ id: String, on want: Bool, keepOne: Bool = false) {
            if want, let i = off.firstIndex(of: id) {
                off.remove(at: i)
                on.append(id)
            } else if !want, let i = on.firstIndex(of: id), !(keepOne && on.count == 1) {
                on.remove(at: i)
                off.insert(id, at: 0)
            }
        }

        /// As a list's onMove gives it: the ones at `from` to before what was at `to`.
        public mutating func move(from: IndexSet, to: Int) {
            let moved = from.filter { on.indices.contains($0) }.map { on[$0] }
            guard !moved.isEmpty else { return }
            let at = max(0, min(to, on.count) - from.filter { $0 < to }.count)
            on.removeAll { moved.contains($0) }
            on.insert(contentsOf: moved, at: min(at, on.count))
        }

        /// Every one the app knows once, and nothing else: one that is new to a saved layout goes where `standard` has it.
        func settled(_ standard: Row, keepOne: Bool) -> Row {
            let known = standard.on + standard.off
            var seen = Set<String>()
            var out = Row(on: on.filter { known.contains($0) && seen.insert($0).inserted }, off: [])
            out.off = off.filter { known.contains($0) && seen.insert($0).inserted }
            for id in known where !seen.contains(id) {
                if standard.on.contains(id) { out.on.append(id) } else { out.off.append(id) }
            }
            if keepOne, out.on.isEmpty { out.on = standard.on; out.off.removeAll { standard.on.contains($0) } }
            return out
        }
    }

    public var top: Row
    public var draw: Row
    /// How many of the pen's colours and sizes the drawing row shows (nil: all of them). The picked one always shows.
    public var colors: Int?
    public var sizes: Int?
    /// ‹ 3 of 12 › beside Close is off the bar (nil: on it).
    public var noArrows: Bool?

    public init(top: Row, draw: Row, colors: Int? = nil, sizes: Int? = nil, noArrows: Bool? = nil) {
        self.top = top; self.draw = draw; self.colors = colors; self.sizes = sizes; self.noArrows = noArrows
    }

    /// As the bar comes: Study tools, Syllabus, Read aloud and the two link buttons in the menu (his pick, Dec 24).
    public static func standard(phone: Bool) -> BarLayout {
        BarLayout(top: Row(on: ["page", "zoom", "undo", "redo", "record", "sit", "markscheme", "booklet", "tutor"],
                           off: ["tools", "syllabus", "read", "link", "links",
                                 "card", "section", "arrow", "mindmap", "board", "image", "pdf", "scan", "question", "cards", "blank", "newpage", "focus", "contents", "options", "minimap", "far-titles", "line-up", "grid", "cards-panel", "ruler", "ring"]),
                  draw: phone ? Row(on: ["pen", "highlighter", "eraser", "lasso", "text", "shapes", "hand"], off: ["pencil", "space"])
                              : Row(on: ["hand", "pen", "pencil", "highlighter", "eraser", "lasso", "shapes", "text", "space"], off: []))
    }

    /// Off the bar, these are where they always were (Insert's and View's rows), so the menu doesn't list them again.
    public static let elsewhere: Set<String> = ["card", "section", "arrow", "mindmap", "board", "image", "pdf", "scan", "question", "cards", "blank", "newpage", "focus", "contents", "options", "minimap", "far-titles", "line-up", "grid", "cards-panel", "ruler", "ring"]

    /// A layout as saved, mended for this version of the app; the standard one for nothing or nonsense.
    public static func read(_ data: Data?, phone: Bool) -> BarLayout {
        let std = standard(phone: phone)
        guard let data, var l = try? JSONDecoder().decode(BarLayout.self, from: data) else { return std }
        l.top = l.top.settled(std.top, keepOne: false)
        l.draw = l.draw.settled(std.draw, keepOne: true)
        return l
    }

    public func data() -> Data? { try? JSONEncoder().encode(self) }

    /// Which of `count` dots show when `limit` do: the first ones, the picked one in place of the last when it isn't among them.
    public static func shown(_ limit: Int?, of count: Int, picked: Int) -> [Int] {
        guard let limit, limit < count else { return Array(0..<max(0, count)) }
        guard limit > 0 else { return [] }
        var out = Array(0..<limit)
        if picked >= limit, picked < count { out[limit - 1] = picked }
        return out
    }

    /// What the board's name keeps of the top row: a long one is shortened in its middle, and this much is enough to know it by.
    public static let nameRoom = 110.0

    /// What is left of a top row `row` wide for his buttons: beside `lead` (Close, Sidebar, the page arrows), the ⋯, the board's
    /// name where it shows, and the Draw, Insert, View switch (`modes` wide; nil: none).
    public static func room(row: Double, lead: Double, name: Bool = false, modes: Double? = nil) -> Double {
        row - lead - 44 - (name ? nameRoom : 0) - (modes.map { $0 + 16 } ?? 0)
    }

    /// How many of the bar's buttons fit, in order, when each is `widths` wide and `room` is left: the rest go to the menu for now.
    public static func fitting(_ widths: [Double], room: Double) -> Int {
        var used = 0.0
        for (i, w) in widths.enumerated() {
            used += w
            if used > room { return i }
        }
        return widths.count
    }
}

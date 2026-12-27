import Foundation

/// What Contents lists of a board, and what Focus leaves clear: the laptop's contents.ts and focus.ts (shared cases: contents.json).
public enum BoardContents {
    public typealias Box = BoardSections.Box

    /// A thing on the board as it is now.
    public struct Thing: Equatable, Sendable {
        public var id, type, title: String
        public var box: Box
        public var color: String?
        public init(id: String, type: String, title: String, box: Box, color: String? = nil) {
            self.id = id; self.type = type; self.title = title; self.box = box; self.color = color
        }
    }
    public struct Row: Identifiable, Equatable, Sendable {
        public var id, type, title: String
        public var box: Box
        public var color: String?
        /// what is in it, for a section
        public var kids: [Row]?
    }

    private static let plain: [String: String] = ["section": "Section", "image": "Picture", "card": "Card", "pdf": "Printout", "board": "Board",
                                                  "mindmap": "Mind map", "tool": "Study tool"]
    /// marks, arrows, shapes and tape are on things, not things to go to
    private static let never: Set<String> = ["link", "mark", "shape", "tape"]

    public static func name(_ t: Thing) -> String {
        let s: String = t.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? plain[t.type] ?? "" : s
    }

    /// As one reads a page: rows from the top, each from the left.
    static func reading(_ list: [Thing]) -> [Thing] {
        var left: [Thing] = sorted(list) { ($0.box.y0, $0.box.x0) < ($1.box.y0, $1.box.x0) }
        var out: [Thing] = []
        while let f = left.first?.box {
            let line: Double = f.y0 + min(120, f.h / 2)
            let n: Int = max(1, left.prefix { $0.box.y0 <= line }.count)
            out += sorted(Array(left.prefix(n))) { $0.box.x0 < $1.box.x0 }
            left.removeFirst(n)
        }
        return out
    }
    /// (those that come level keep their order, as the laptop's sort does)
    private static func sorted(_ l: [Thing], _ less: (Thing, Thing) -> Bool) -> [Thing] {
        l.enumerated().sorted { a, b in less(a.element, b.element) || (!less(b.element, a.element) && a.offset < b.offset) }.map(\.element)
    }

    /// The sections in reading order with what is in each, and what is in none. `homes`: the section each thing is in.
    public static func tree(_ things: [Thing], homes: [String: String]) -> (sections: [Row], loose: [Row]) {
        var under: [String: [Thing]] = [:]
        for t in things where !never.contains(t.type) && !name(t).isEmpty { under[homes[t.id] ?? "", default: []].append(t) }
        func rows(_ home: String) -> [Row] {
            reading(under[home] ?? []).map { t in
                Row(id: t.id, type: t.type, title: name(t), box: t.box, color: t.color, kids: t.type == BoardSections.type ? rows(t.id) : nil)
            }
        }
        let top: [Row] = rows("")
        return (top.filter { $0.kids != nil }, top.filter { $0.kids == nil })
    }

    /// The lines whose words hold `q`, with the sections they are in; a section that holds it keeps all of its own.
    public static func filtered(_ rows: [Row], _ q: String) -> [Row] {
        let w: String = q.trimmingCharacters(in: .whitespaces).lowercased()
        guard !w.isEmpty else { return rows }
        return rows.compactMap { r in
            if r.title.lowercased().contains(w) { return r }
            let kids: [Row] = filtered(r.kids ?? [], w)
            guard !kids.isEmpty else { return nil }
            var r = r
            r.kids = kids
            return r
        }
    }

    /// The section being looked at: the smallest the middle of the view is in, else the one that takes most of the view.
    public static func lookedAt(_ rows: [Row], view v: Box) -> String? {
        let m = v.middle
        var hit: String?, size = Double.infinity, most: String?, seen = 0.0
        func go(_ list: [Row]) {
            for r in list {
                guard let kids = r.kids else { continue }
                let b: Box = r.box
                if b.holds(m.x, m.y), b.area <= size { hit = r.id; size = b.area }
                let w: Double = min(b.x1, v.x1) - max(b.x0, v.x0), h: Double = min(b.y1, v.y1) - max(b.y0, v.y0)
                if w > 0, h > 0, w * h > seen { most = r.id; seen = w * h }
                go(kids)
            }
        }
        go(rows)
        return hit ?? most
    }

    /// What a text block is called: its heading or its bold first line (`head`), else its first words.
    public static func called(_ md: String) -> (text: String, head: Bool)? {
        for raw in md.components(separatedBy: "\n") {
            let line: String = raw.trimmingCharacters(in: .whitespaces), said: String = BoardCards.plain(line.replacingOccurrences(of: "==", with: ""))
            if said.isEmpty { continue }
            let bold: Bool = line.count > 4 && line.hasPrefix("**") && line.hasSuffix("**")
            if line.range(of: #"^#{1,6}\s"#, options: .regularExpression) != nil || bold { return (said, true) }
            let words: [Substring] = said.split(whereSeparator: \.isWhitespace)
            return (words.prefix(7).joined(separator: " ") + (words.count > 7 ? "…" : ""), false)
        }
        return nil
    }
    public static func blockTitle(_ md: String) -> String { called(md)?.text ?? "" }

    // MARK: focus

    /// The ids that stay clear: what is picked, what is in a picked section (`holds`), and one step along the arrows and links.
    public static func focus(_ picked: Set<String>, joins: [(id: String, ends: [String])], holds: (String) -> Set<String>) -> (core: Set<String>, all: Set<String>) {
        var core = Set<String>()
        for id in picked { core.insert(id); core.formUnion(holds(id)) }
        var all: Set<String> = core
        for j in joins {
            if core.contains(j.id) {
                for e in j.ends { all.insert(e); all.formUnion(holds(e)) }
            } else if j.ends.contains(where: core.contains) {
                all.insert(j.id)
                for e in j.ends where !core.contains(e) { all.insert(e); all.formUnion(holds(e)) }
            }
        }
        return (core, all)
    }
}

import Foundation

/// A line of Nexus PDF's Layers panel (the laptop's layerpdf.ts LayerRow): a layer (its id), or a heading that only groups others.
public struct PdfLayerRow: Equatable, Sendable {
    public let id: String?
    public let name: String
    /// the PDF keeps this layer as it is
    public let locked: Bool
    public let kids: [PdfLayerRow]

    public init(id: String?, name: String, locked: Bool = false, kids: [PdfLayerRow] = []) {
        self.id = id
        self.name = name
        self.locked = locked
        self.kids = kids
    }

    /// the engine's rows (JSON)
    public static func read(_ v: Any?) -> [PdfLayerRow] {
        (v as? [[String: Any]] ?? []).map { r in
            PdfLayerRow(id: r["id"] as? String, name: r["name"] as? String ?? "Layer without a name", locked: r["locked"] as? Bool ?? false, kids: read(r["kids"]))
        }
    }
}

/// The layers of an open PDF and which are hidden now (the laptop's Layers.tsx). An id is only good for the bytes it was read from, so
/// what he hid himself goes over to a changed PDF by each layer's place and name.
public struct PdfLayers: Equatable, Sendable {
    public struct Line: Equatable, Sendable, Identifiable {
        public let id: Int
        public let row: PdfLayerRow
        public let depth: Int
    }

    public let rows: [PdfLayerRow]
    /// the layers that start hidden
    public let start: Set<String>
    public var hidden: Set<String>

    public init(rows: [PdfLayerRow], start: Set<String>) {
        self.rows = rows
        self.start = start
        hidden = start
    }

    /// every row, headings too, down the panel
    public var lines: [Line] {
        var out: [Line] = []
        func walk(_ rs: [PdfLayerRow], _ depth: Int) {
            for r in rs {
                out.append(Line(id: out.count, row: r, depth: depth))
                walk(r.kids, depth + 1)
            }
        }
        walk(rows, 0)
        return out
    }

    /// what a row's eye turns on and off: its own layer, or everything under a heading that isn't locked
    public func own(_ r: PdfLayerRow) -> [String] {
        if let id = r.id { return [id] }
        func under(_ rs: [PdfLayerRow]) -> [String] {
            rs.flatMap { k in (k.locked ? [] : [k.id].compactMap { $0 }) + under(k.kids) }
        }
        return under(r.kids)
    }
    public func lit(_ r: PdfLayerRow) -> Bool { own(r).contains { !hidden.contains($0) } }
    public func stuck(_ r: PdfLayerRow) -> Bool { r.id != nil ? r.locked : own(r).isEmpty }

    public mutating func flip(_ r: PdfLayerRow) {
        guard !stuck(r) else { return }
        let on = !lit(r)
        for id in own(r) { if on { hidden.remove(id) } else { hidden.insert(id) } }
    }

    /// Show all, Hide all: every layer the PDF doesn't lock
    public mutating func all(_ on: Bool) {
        for l in lines where !l.row.locked {
            guard let id = l.row.id else { continue }
            if on { hidden.remove(id) } else { hidden.insert(id) }
        }
    }
    public var allShown: Bool { !lines.contains { !$0.row.locked && $0.row.id.map(hidden.contains) == true } }
    public var allHidden: Bool { !lines.contains { !$0.row.locked && $0.row.id.map(hidden.contains) == false } }

    /// shown otherwise than the PDF starts
    public var changed: Bool { hidden != start }
    /// PDFKit's own drawing may be used only when nothing starts hidden and nothing is hidden: it can't be told what to show
    public var plain: Bool { hidden.isEmpty && start.isEmpty }

    /// what he showed or hid himself, by each layer's place and name (true: shown)
    public var his: [String: Bool] {
        var out: [String: Bool] = [:]
        for l in lines {
            guard let id = l.row.id, hidden.contains(id) != start.contains(id) else { continue }
            out[Self.key(l)] = !hidden.contains(id)
        }
        return out
    }
    /// the same put onto these layers (the PDF after a change in it)
    public mutating func take(_ his: [String: Bool]) {
        for l in lines {
            guard let id = l.row.id, let on = his[Self.key(l)] else { continue }
            if on { hidden.remove(id) } else { hidden.insert(id) }
        }
    }
    private static func key(_ l: Line) -> String { "\(l.id):\(l.row.name)" }

    /// the hidden layers' ids in other bytes of the same PDF, whose rows are `other`; nil when they aren't the same layers. `off`: those
    /// that start hidden there, as one the PDF doesn't list has no row and stays hidden
    public func ids(in other: [PdfLayerRow], hidden off: [String] = []) -> [String]? {
        let mine = lines, theirs = PdfLayers(rows: other, start: []).lines
        guard mine.count == theirs.count else { return nil }
        let listed = Set(theirs.compactMap(\.row.id))
        var out = off.filter { !listed.contains($0) }
        for (a, b) in zip(mine, theirs) {
            guard a.row.name == b.row.name, (a.row.id == nil) == (b.row.id == nil) else { return nil }
            if let id = a.row.id, hidden.contains(id), let there = b.row.id { out.append(there) }
        }
        return out
    }

    /// what Flatten asks first
    public var flattenWords: String {
        let off = lines.filter { $0.row.id.map(hidden.contains) == true }.map(\.row.name)
        guard !off.isEmpty else { return "Everything is shown, so it all becomes the page itself: nothing is taken out, and there are no layers any more." }
        let names = off.prefix(3).joined(separator: ", ") + (off.count > 3 ? " and \(off.count - 3) more" : "")
        return "What is shown becomes the page itself, and what is hidden (\(names)) is taken out of the PDF. Undo brings it back until you close it."
    }
}

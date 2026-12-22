import Foundation

/// A board's files, the same as the laptop's `renderer/src/board/format.js` (nexus docs/data-format.md "Boards"):
///
///     Cells.board/
///       board.json            {"format": "nexus-board/1", "created": "...", "tile": 1024}
///       tiles/<tx>_<ty>.json  what is in one 1024-unit square: strokes (PencilKit's points) and items, one per line
///       text/<id>.md          a typed block's markdown
///       files/                images put on the board
///
/// Units are iPad points, y down, any sign. Saving rewrites only the tiles whose text changed.
public enum BoardFormat {
    public static let format = "nexus-board/1"
    public static let tileFormat = "nexus-board-tile/1"
    public static let tile: Double = 1024
    public static let pdfWidth: Double = 820
    public static let pdfGap: Double = 24
    public static let pointFields = ["x", "y", "force", "azimuth", "altitude", "t", "w", "h", "opacity"]
    /// The item types this app draws and edits; any other type (made by a newer Nexus) is kept as it is and shown as a placeholder.
    public static let itemTypes: Set<String> = ["text", "image", "pdf", "shape", "tool", "link"]
    /// The board redesign's features this app understands (nexus docs/data-format.md "Features"): a board.json naming one not here
    /// opens read-only. Add a name in the same change that makes the app read and write that feature.
    public static let features: Set<String> = ["writing", "space", "drafts", "marks", "tape", "tool", BoardLinks.feature]
    /// A placeholder's size when a foreign item has none.
    public static let foreignSize = (w: 200.0, h: 80.0)

    /// board.json with `name` added to its features (the first time this app writes that feature); the same when it is there already.
    public static func withFeature(_ meta: JSONValue, _ name: String) -> JSONValue {
        var f = meta["features"]?.array ?? []
        if f.contains(where: { $0.string == name }) { return meta }
        f.append(.string(name))
        return meta.setting("features", .array(f))
    }

    /// board.json's text as the laptop writes it (`JSON.stringify(meta, null, 2)` and a newline).
    public static func metaText(_ meta: JSONValue) -> String { meta.pretty + "\n" }

    /// The features a board.json names that this app doesn't know, in the order named.
    public static func unknownFeatures(_ meta: JSONValue?, known: Set<String> = features) -> [String] {
        var out: [String] = []
        for f in meta?["features"]?.array?.compactMap(\.string) ?? [] where !known.contains(f) && !out.contains(f) { out.append(f) }
        return out
    }
    public static let shapes: Set<String> = ["rect", "ellipse", "line", "arrow"]
    public static let notebooks = "notebooks"
    /// A typed block wraps at this width until it is given its own (the laptop's TEXT_W).
    public static let textWidth: Double = 560
    public static let defaultTextSize: Double = 16

    public static func tileKey(_ x: Double, _ y: Double, size: Double = tile) -> String {
        "\(Int(floor(x / size)))_\(Int(floor(y / size)))"
    }
    public static func tileFile(_ key: String) -> String { "tiles/\(key).json" }
    public static func keyOfFile(_ name: String) -> String? {
        guard name.hasSuffix(".json") else { return nil }
        let k = String(name.dropLast(5))
        let parts = k.split(separator: "_", omittingEmptySubsequences: false)
        guard parts.count == 2, Int(parts[0]) != nil, Int(parts[1]) != nil else { return nil }
        return k
    }
    public static func textFile(_ id: String) -> String { "text/\(id).md" }

    static let idChars = Array("abcdefghijkmnopqrstuvwxyz23456789")
    /// A new id for a stroke or item: 5 or more of a-z2-9, not in `taken`.
    public static func newId(taken: Set<String>) -> String {
        var n = 5
        while true {
            for _ in 0..<20 {
                let s = String((0..<n).map { _ in idChars.randomElement()! })
                if !taken.contains(s) { return s }
            }
            n += 1
        }
    }

    /// A folder or board name that isn't taken (compared without case), cleaned of characters Windows can't hold.
    public static func freeName(_ want: String, taken: Set<String>, suffix: String = "") -> String {
        let low = Set(taken.map { $0.lowercased() })
        var clean = want.replacingOccurrences(of: #"[\\/:*?"<>|]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        while clean.hasSuffix(".") || clean.hasSuffix(" ") { clean.removeLast() }
        if clean.isEmpty { clean = "Untitled" }
        if !low.contains((clean + suffix).lowercased()) { return clean + suffix }
        var i = 2
        while low.contains("\(clean) \(i)\(suffix)".lowercased()) { i += 1 }
        return "\(clean) \(i)\(suffix)"
    }

    /// "2026-11-11T09:30Z", as the laptop writes `created`.
    public static func boardJSON(created: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return "{\n  \"format\": \"\(format)\",\n  \"created\": \"\(f.string(from: created))Z\",\n  \"tile\": 1024\n}\n"
    }
}

/// One stroke as the files keep it: PencilKit's ink id, `#RRGGBBAA`, and its control points (`pointFields` order).
public struct BoardStroke: Equatable {
    public var id: String
    public var ink: String
    public var color: String
    public var points: [[Double]]
    /// Parts kept of a partly erased stroke (parametric), or nil.
    public var ranges: [[Double]]?
    /// The stroke as it was read (unknown keys kept); nil for a new one.
    public var raw: JSONValue?

    public init(id: String, ink: String, color: String, points: [[Double]], ranges: [[Double]]? = nil) {
        self.id = id; self.ink = ink; self.color = color; self.points = points; self.ranges = ranges
    }

    public var tileKey: String { points.first.map { BoardFormat.tileKey($0[0], $0[1]) } ?? "0_0" }

    /// The JSON written for it: the stroke as it was read when nothing changed, else its fields in the laptop's order.
    public var json: JSONValue {
        if let raw, BoardStroke(raw, fields: nil)?.sameContent(self) == true { return raw }
        var o: [(String, JSONValue)] = [("id", .string(id)), ("ink", .string(ink)), ("color", .string(color)),
                                        ("points", .array(points.map { .array($0.map { .number($0) }) }))]
        if let ranges { o.append(("ranges", .array(ranges.map { .array($0.map { .number($0) }) }))) }
        if case .object(let extra)? = raw {
            for (k, v) in extra where !["id", "ink", "color", "points", "ranges"].contains(k) { o.append((k, v)) }
        }
        return .object(o)
    }

    func sameContent(_ o: BoardStroke) -> Bool { id == o.id && ink == o.ink && color == o.color && points == o.points && ranges == o.ranges }

    /// Reads a stroke; `fields` is the tile's pointFields (a tile written with another order is remapped).
    public init?(_ v: JSONValue, fields: [String]?) {
        guard let pts = v["points"]?.array else { return nil }
        var points: [[Double]] = []
        let order = fields ?? BoardFormat.pointFields
        let same = order == BoardFormat.pointFields
        let dflt: [String: Double] = ["force": 1, "azimuth": 0, "altitude": Double.pi / 2, "t": 0, "w": 2, "h": 2, "opacity": 1]
        for p in pts {
            guard let a = p.array?.map({ $0.number }), a.count >= 2, let x = a[0], let y = a[1], x.isFinite, y.isFinite else { continue }
            if same {
                points.append(a.map { $0 ?? 0 })
            } else {
                points.append(BoardFormat.pointFields.map { f in
                    if let i = order.firstIndex(of: f), i < a.count, let n = a[i] { return n }
                    return dflt[f] ?? 0
                })
            }
        }
        guard !points.isEmpty else { return nil }
        id = v["id"]?.string ?? ""
        ink = v["ink"]?.string ?? "com.apple.ink.pen"
        let c = v["color"]?.string ?? ""
        color = c.range(of: #"^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$"#, options: .regularExpression) != nil ? c : "#000000FF"
        self.points = points
        ranges = v["ranges"]?.array?.compactMap { $0.array?.compactMap(\.number) }
        raw = v
    }
}

/// An item on a board: typed text, an image, a PDF printout, a shape. Kept as its JSON object so fields the iPad doesn't know survive.
public struct BoardItem: Equatable, Identifiable {
    public var json: JSONValue

    public init?(_ v: JSONValue) {
        guard let id = v["id"]?.string, !id.isEmpty, let t = v["type"]?.string, !t.isEmpty,
              let x = v["x"]?.number, let y = v["y"]?.number, x.isFinite, y.isFinite else { return nil }
        json = v
        if t == "shape", !BoardFormat.shapes.contains(v["shape"]?.string ?? "") { json = json.setting("shape", .string("rect")) }
    }

    public init(id: String, type: String, x: Double, y: Double, fields: [(String, JSONValue)] = []) {
        json = .object([("id", .string(id)), ("type", .string(type)), ("x", .number(x)), ("y", .number(y))] + fields)
    }

    public var id: String { json["id"]?.string ?? "" }
    public var type: String { json["type"]?.string ?? "" }
    public var x: Double { json["x"]?.number ?? 0 }
    public var y: Double { json["y"]?.number ?? 0 }
    public var w: Double? { json["w"]?.number }
    public var h: Double? { json["h"]?.number }
    public var src: String? { json["src"]?.string }
    public var shape: String? { json["shape"]?.string }
    public var tileKey: String { BoardFormat.tileKey(x, y) }
    /// Made by a newer Nexus: a type this app doesn't draw. Kept and written back unchanged.
    public var isForeign: Bool { !BoardFormat.itemTypes.contains(type) }
    /// A blank-out: a white rectangle shape marked `blank` (nexus canvas.ts addBlank), to write over part of a sheet.
    public var isBlank: Bool { type == "shape" && json["blank"]?.bool == true }
    public func number(_ k: String) -> Double? { json[k]?.number }
    public func string(_ k: String) -> String? { json[k]?.string }

    public func with(_ key: String, _ value: JSONValue?) -> BoardItem {
        var c = self; c.json = json.setting(key, value); return c
    }

    /// As the laptop writes an item: numbers to 2 decimals, fields starting with `_` left out.
    public var cleanJSON: JSONValue {
        guard case .object(let o) = json else { return json }
        return .object(o.filter { !$0.0.hasPrefix("_") }.map { k, v in
            if case .number(let n) = v { return (k, .number((n * 100).rounded() / 100)) }
            return (k, v)
        })
    }
}

/// A whole board read from its folder.
public struct BoardContent {
    public var strokes: [BoardStroke] = []
    public var items: [BoardItem] = []
    /// A typed block's markdown by item id.
    public var texts: [String: String] = [:]
    /// What each tile file held when read (or last written), to write only what changed.
    public var tilesOnDisk: [String: String] = [:]
    public var textsOnDisk: [String: String] = [:]
    /// Each block's `text/<id>.jsonl` as read or last written, and the words it stands for (RichWords: the laptop's rich-text file).
    public var docsOnDisk: [String: String] = [:]
    public var docWords: [String: String] = [:]
    /// Blocks whose .jsonl is missing or behind their words: written with the board's next save.
    public var docsStale: Set<String> = []
    /// board.json as read (unknown keys kept), and what it was on disk: save writes it when the two differ (paper, features, ...).
    /// Change it with `BoardFormat.withFeature` or `setting`; nil for an ink test board until its first save.
    public var meta: JSONValue?
    public var metaOnDisk: JSONValue?
    /// A newer format: shown, never written.
    public var readOnly: String?
    public var created: String?
    /// Each tile's text for what it holds, so a save writes out only the tiles that changed (BoardFiles.changes).
    public var tileMemo = TileMemo()

    public init() {}
}

/// Remembers each tile's text with a fingerprint of what it was made from (its strokes' fields and every point, its items), so
/// `BoardFiles.changes` turns only the tiles that changed into text. It turned every stroke of the board into JSON three times a
/// save (600 ms after each stroke), which on a long lesson's board took the iPad seconds and held up the Pencil.
public final class TileMemo {
    private var memo: [String: (sig: Sig, text: String)] = [:]
    private let lock = NSLock()

    public init() {}

    struct Sig: Equatable { var a: UInt64; var b: UInt64; var n: Int }
    struct Print: Equatable { var a: UInt64; var b: UInt64 }

    /// Each stroke's line of the tile, with a fingerprint of the stroke it was made from: a tile with one new stroke among a
    /// thousand (a page of writing) is the old lines plus one, not a thousand strokes turned into text again.
    private var lines: [String: (print: Print, line: String)] = [:]

    /// The tile's text, made again only when what it holds changed.
    public func text(_ key: String, strokes: [BoardStroke], items: [BoardItem]) -> String {
        lock.lock()
        defer { lock.unlock() }
        return textLocked(key, strokes: strokes, items: items)
    }

    private func textLocked(_ key: String, strokes: [BoardStroke], items: [BoardItem]) -> String {
        var prints: [Print] = []
        prints.reserveCapacity(strokes.count)
        let want = sig(strokes, items, &prints)
        if let m = memo[key], m.sig == want { return m.text }
        if lines.count > 150_000 { lines = [:] }
        var strokeLines: [String] = []
        strokeLines.reserveCapacity(strokes.count)
        for (s, p) in zip(strokes, prints) {
            if let l = lines[s.id], l.print == p { strokeLines.append(l.line); continue }
            let line = s.json.text
            lines[s.id] = (p, line)
            strokeLines.append(line)
        }
        let text = BoardFiles.tileJSON(strokeLines: strokeLines, items: items)
        memo[key] = (want, text)
        return text
    }

    /// Makes every tile's text ahead of the first save (on a board just opened, that save would otherwise turn every stroke into
    /// text, seconds on a long lesson). Run it away from the main thread; a save meanwhile waits for one tile at most.
    /// True once `prime` has made every tile (the UI check's bench waits for it).
    public private(set) var primed = false

    public func prime(_ c: BoardContent) {
        var byKey: [String: (s: [BoardStroke], i: [BoardItem])] = [:]
        for s in c.strokes { byKey[s.tileKey, default: ([], [])].s.append(s) }
        for it in c.items { byKey[it.tileKey, default: ([], [])].i.append(it) }
        for (key, t) in byKey {
            lock.lock()
            _ = textLocked(key, strokes: t.s, items: t.i)
            lock.unlock()
        }
        primed = true
    }

    /// Each stroke's points hashed once: keyed by the points' storage, which an unchanged stroke shares from one save to the next
    /// (the entry holds the points, so that storage can't be reused for other points while it is here).
    private var pointPrints: [UInt: (points: [[Double]], a: UInt64, b: UInt64)] = [:]

    /// Two 64-bit hashes (FNV-1a and a multiply-rotate one) of everything that goes into the tile's text.
    /// `prints`: each stroke's own fingerprint, in order.
    private func sig(_ strokes: [BoardStroke], _ items: [BoardItem], _ prints: inout [Print]) -> Sig {
        var ta: UInt64 = 0xcbf2_9ce4_8422_2325, tb: UInt64 = 0x9e37_79b9_7f4a_7c15
        var a: UInt64 = 0, b: UInt64 = 0
        var n = 0
        @inline(__always) func mix(_ v: UInt64, _ a: inout UInt64, _ b: inout UInt64) {
            a = (a ^ v) &* 0x0000_0100_0000_01b3
            b = (b ^ v) &* 0xff51_afd7_ed55_8ccd
            b = (b << 31) | (b >> 33)
        }
        func addU(_ v: UInt64) { mix(v, &a, &b); n &+= 1 }
        func addS(_ s: String) { for u in s.utf8 { addU(UInt64(u)) }; addU(0xff) }
        if pointPrints.count > 60_000 { pointPrints = [:] }
        for s in strokes {
            a = 0xcbf2_9ce4_8422_2325; b = 0x9e37_79b9_7f4a_7c15
            addS(s.id); addS(s.ink); addS(s.color)
            addU(UInt64(s.points.count))
            let at = s.points.withUnsafeBufferPointer { UInt(bitPattern: $0.baseAddress) }
            if at != 0, let p = pointPrints[at], p.points.count == s.points.count {
                addU(p.a); addU(p.b)
            } else {
                var pa: UInt64 = 0x84222325cbf29ce4, pb: UInt64 = 0x7f4a7c159e3779b9
                for p in s.points { mix(UInt64(p.count), &pa, &pb); for v in p { mix(v.bitPattern, &pa, &pb) } }
                if at != 0 { pointPrints[at] = (s.points, pa, pb) }
                addU(pa); addU(pb)
            }
            if let r = s.ranges { addU(1); for x in r { addU(UInt64(x.count)); for v in x { addU(v.bitPattern) } } } else { addU(2) }
            // a stroke as it was read is written back as it was (its key order, keys this app doesn't know)
            if case .object(let o)? = s.raw {
                addU(3)
                for (k, v) in o { addS(k); if !["id", "ink", "color", "points", "ranges"].contains(k) { addS(v.text) } }
            } else { addU(4) }
            prints.append(Print(a: a, b: b))
            mix(a, &ta, &tb); mix(b, &ta, &tb)
        }
        a = ta; b = tb
        addU(0xfe)
        for it in items { addS(it.cleanJSON.text) }
        return Sig(a: a, b: b, n: n)
    }
}

/// Work over the device's cores, the results in order (a board's tiles as it opens).
public enum Parallel {
    /// `body` for each item at once over the cores, the results in the items' order. `body` must touch nothing shared.
    public static func map<T, R>(_ items: [T], _ body: (T) -> R) -> [R] {
        guard items.count > 1 else { return items.map(body) }
        var out = [R?](repeating: nil, count: items.count)
        out.withUnsafeMutableBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            DispatchQueue.concurrentPerform(iterations: items.count) { i in base[i] = body(items[i]) }
        }
        return out.map { $0! }
    }
}

public enum BoardFiles {
    public enum Failure: Error, CustomStringConvertible {
        case notABoard(String)
        public var description: String { if case .notABoard(let m) = self { return m }; return "" }
    }

    /// A tile's text, exactly as the laptop's `tileJson`: strokes in drawing order, items by id, one per line.
    public static func tileJSON(strokes: [BoardStroke], items: [BoardItem]) -> String {
        tileJSON(strokeLines: strokes.map { $0.json.text }, items: items)
    }

    /// The same, from each stroke's line already made.
    static func tileJSON(strokeLines s: [String], items: [BoardItem]) -> String {
        let its = items.sorted { $0.id < $1.id }.map { $0.cleanJSON.text }
        let fields = JSONValue.array(BoardFormat.pointFields.map { .string($0) }).text
        // (put together in steps: the Intel Macs' compiler gave up on it as one expression)
        func lines(_ l: [String]) -> String { l.isEmpty ? "" : "\n" + l.joined(separator: ",\n") + "\n" }
        var out = "{\"format\":\"\(BoardFormat.tileFormat)\",\"pointFields\":\(fields),\n"
        out += "\"strokes\":[\(lines(s))],\n"
        out += "\"items\":[\(lines(its))]}\n"
        return out
    }

    public static func parseTile(_ text: String) throws -> (strokes: [BoardStroke], items: [BoardItem]) {
        let v = try JSONValue.parse(text)
        let fields = v["pointFields"]?.array?.compactMap(\.string)
        let strokes = (v["strokes"]?.array ?? []).compactMap { BoardStroke($0, fields: fields) }
        let items = (v["items"]?.array ?? []).compactMap { BoardItem($0) }
        return (strokes, items)
    }

    /// Reads a `<name>.board` folder. A tile that doesn't parse is skipped (and never written over: it stays in `tilesOnDisk` as is).
    public static func load(_ board: URL) throws -> BoardContent {
        var c = BoardContent()
        let fm = FileManager.default
        guard let metaData = try? Data(contentsOf: board.appendingPathComponent("board.json")) else {
            throw Failure.notABoard("\(board.lastPathComponent) has no board.json")
        }
        let meta = try? JSONValue.parse(String(decoding: metaData, as: UTF8.self))
        let fmt = meta?["format"]?.string ?? ""
        c.created = meta?["created"]?.string
        if fmt == BoardFormat.format { c.meta = meta; c.metaOnDisk = meta }
        if fmt != BoardFormat.format {
            if fmt.hasPrefix("nexus-board/") { c.readOnly = "This board was made by a newer Nexus (\(fmt))." }
            else if fmt == "nexus-board-test/1" { return legacy(board, meta: meta) }
            else { throw Failure.notABoard("board.json is not a Nexus board") }
        }
        let unknown = BoardFormat.unknownFeatures(meta)
        if c.readOnly == nil, !unknown.isEmpty {
            c.readOnly = "This board uses \(unknown.joined(separator: ", ")) from a newer Nexus. Update the iPad app to edit it."
        }
        let tiles = board.appendingPathComponent("tiles")
        let names = ((try? fm.contentsOfDirectory(atPath: tiles.path)) ?? []).sorted()
        // every tile read and parsed at once over the cores (a long lesson's board has dozens, and parsing them one after another
        // was most of the seconds a big board took to open, Dec 4 2026); taken in below in name order, as before
        let read: [(key: String, text: String, tile: (strokes: [BoardStroke], items: [BoardItem])?)?] = Parallel.map(names) {
            (name: String) -> (key: String, text: String, tile: (strokes: [BoardStroke], items: [BoardItem])?)? in
            guard let key = BoardFormat.keyOfFile(name),
                  let d = try? Data(contentsOf: tiles.appendingPathComponent(name)) else { return nil }
            let text = String(decoding: d, as: UTF8.self)
            return (key: key, text: text, tile: try? parseTile(text))
        }
        var seen = Set<String>()
        for r in read {
            guard let r else { continue }
            c.tilesOnDisk[r.key] = r.text
            guard let t = r.tile else { continue }
            for s in t.strokes where s.id.isEmpty || !seen.contains(s.id) { seen.insert(s.id); c.strokes.append(s) }
            for it in t.items where !seen.contains(it.id) { seen.insert(it.id); c.items.append(it) }
        }
        for it in c.items where it.type == "text" {
            readWords(&c, board: board, id: it.id)
            // its other drafts and their snapshots (docs/data-format.md "Drafts")
            for key in BlockDrafts.fileKeys(it) {
                guard let d = try? Data(contentsOf: board.appendingPathComponent(BoardFormat.textFile(key))) else { continue }
                let md = String(decoding: d, as: UTF8.self)
                c.texts[key] = md
                c.textsOnDisk[key] = md
            }
        }
        // strokes with no id (an old export) get one, so they can be written
        var taken = seen
        for i in c.strokes.indices where c.strokes[i].id.isEmpty {
            let id = BoardFormat.newId(taken: taken); taken.insert(id); c.strokes[i].id = id
        }
        return c
    }

    /// A block's words from its two files (nexus docs/rich-text.md): the .jsonl is what Nexus keeps and the .md its readable copy. Read as the
    /// laptop reads them (RichWords.read): a copy edited outside Nexus is brought into the doc, a block from before the switch converted.
    /// A .jsonl written after its copy (the hub's Google Docs bridge, which writes only the .jsonl) gives the words, and the copy is
    /// written again with the next save. `textsOnDisk` keeps the copy as it is on disk, so a save writes it when the words differ.
    static func readWords(_ c: inout BoardContent, board: URL, id: String) {
        let mdURL = board.appendingPathComponent(BoardFormat.textFile(id)), docURL = board.appendingPathComponent(RichWords.docFile(id))
        let file = (try? Data(contentsOf: mdURL)).map { String(decoding: $0, as: UTF8.self) }
        let jsonl = RichWords.enabled ? (try? Data(contentsOf: docURL)).map { String(decoding: $0, as: UTF8.self) } : nil
        if let file { c.textsOnDisk[id] = RichWords.body(file) }
        guard let jsonl else {
            c.texts[id] = file.map(RichWords.body) ?? ""
            if file != nil, RichWords.enabled { c.docsStale.insert(id) }
            return
        }
        let r = RichWords.shared.read(jsonl: jsonl, file: file, jsonlNewer: file != nil && newer(docURL, than: mdURL))
        c.texts[id] = r.md
        c.docsOnDisk[id] = jsonl
        // the words the .jsonl stands for: its own, unless the read brought a hand edit of the copy in (then it is behind)
        if r.how == "json" || r.how == "jsonl" { c.docWords[id] = r.md } else if let w = RichWords.shared.words(jsonl) { c.docWords[id] = w }
        if r.stale || r.how == "outside" || r.how == "converted" { c.docsStale.insert(id) }
    }

    /// `a` was modified more than two seconds after `b` (a save writes the two together).
    static func newer(_ a: URL, than b: URL) -> Bool {
        let k: Set<URLResourceKey> = [.contentModificationDateKey]
        guard let ta = (try? a.resourceValues(forKeys: k))?.contentModificationDate, let tb = (try? b.resourceValues(forKeys: k))?.contentModificationDate else { return false }
        return ta.timeIntervalSince(tb) > 2
    }

    /// The .jsonl to write for block `id` now (its words in `c.texts`), or nil when the one on disk already says them.
    public static func docToWrite(_ c: BoardContent, id: String) -> String? {
        guard RichWords.enabled else { return nil }
        let md = c.texts[id] ?? ""
        if c.docWords[id] == md, c.docsOnDisk[id] != nil, !c.docsStale.contains(id) { return nil }
        guard let jsonl = RichWords.shared.write(md: md, prevJsonl: c.docsOnDisk[id], prevMd: c.docWords[id]) else { return nil }
        return jsonl == c.docsOnDisk[id] ? nil : jsonl
    }

    /// An ink test board (board.json `nexus-board-test/1` + strokes.json + its PDF): read as it is; the first save writes the new format.
    static func legacy(_ board: URL, meta: JSONValue?) -> BoardContent {
        var c = BoardContent()
        if let d = try? Data(contentsOf: board.appendingPathComponent("strokes.json")), let v = try? JSONValue.parse(String(decoding: d, as: UTF8.self)) {
            let fields = v["pointFields"]?.array?.compactMap(\.string)
            // ids as the laptop gives them (`i<index>`), so both read an ink test board the same way
            for (i, s) in (v["strokes"]?.array ?? []).enumerated() {
                guard var st = BoardStroke(s, fields: fields) else { continue }
                st.raw = nil
                if st.id.isEmpty { st.id = "i\(i)" }
                c.strokes.append(st)
            }
        }
        if let pdf = meta?["pdf"]?.string, !pdf.isEmpty {
            c.items.append(BoardItem(id: "pdf1", type: "pdf", x: meta?["originX"]?.number ?? 60, y: meta?["originY"]?.number ?? 60,
                                     fields: [("src", .string(pdf)), ("w", .number(BoardFormat.pdfWidth)), ("gap", .number(BoardFormat.pdfGap))]))
        }
        return c
    }

    /// The files to write for the board as it is now: every tile whose text differs from what is on disk (a tile left empty is
    /// written empty, as the laptop does), changed text blocks, and the text files of removed blocks to delete.
    public static func changes(_ c: BoardContent) -> (tiles: [String: String], texts: [String: String], removedTexts: [String], docs: [String]) {
        var byKey: [String: (s: [BoardStroke], i: [BoardItem])] = [:]
        for s in c.strokes { byKey[s.tileKey, default: ([], [])].s.append(s) }
        for it in c.items { byKey[it.tileKey, default: ([], [])].i.append(it) }
        var tiles: [String: String] = [:]
        for key in Set(byKey.keys).union(c.tilesOnDisk.keys) {
            let t = byKey[key] ?? ([], [])
            let text = c.tileMemo.text(key, strokes: t.s, items: t.i)
            if c.tilesOnDisk[key] != text {
                // a tile on disk that doesn't parse is never written over unless something now lives in it
                // (asked only of a tile left empty: parsing a page of writing on every save cost as much as writing it)
                if t.s.isEmpty, t.i.isEmpty, let old = c.tilesOnDisk[key], (try? parseTile(old)) == nil { continue }
                tiles[key] = text
            }
        }
        var texts: [String: String] = [:]
        let textItems = c.items.filter { $0.type == "text" }
        let textIds = Set(textItems.map(\.id))
        for id in textIds { let md = c.texts[id] ?? ""; if c.textsOnDisk[id] != md { texts[id] = md } }
        // other drafts and snapshots: written when held, kept while their block lists them
        let draftKeys = Set(textItems.flatMap(BlockDrafts.fileKeys))
        for key in draftKeys { if let md = c.texts[key], c.textsOnDisk[key] != md { texts[key] = md } }
        let removed = c.textsOnDisk.keys.filter { !textIds.contains($0) && !draftKeys.contains($0) }
        // blocks whose .jsonl may need writing: their words changed, or it is missing or behind them
        let docs = RichWords.enabled ? textIds.filter { id in texts[id] != nil || c.docsStale.contains(id) || (c.docWords[id] != nil && c.docWords[id] != (c.texts[id] ?? "")) }.sorted() : []
        return (tiles, texts, removed.sorted(), docs)
    }

    /// Writes what changed; returns the content with its on-disk record brought up to date. `write` does an atomic write of one file.
    public static func save(_ c: BoardContent, to board: URL, write: (URL, String) throws -> Void,
                            remove: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }) throws -> BoardContent {
        guard c.readOnly == nil else { return c }
        var out = c
        let fm = FileManager.default
        let metaURL = board.appendingPathComponent("board.json")
        if let d = try? Data(contentsOf: metaURL), (try? JSONValue.parse(String(decoding: d, as: UTF8.self)))?["format"]?.string != BoardFormat.format {
            let text = BoardFormat.boardJSON() // an ink test board becomes a real one on its first save
            try write(metaURL, text)
            out.meta = try? JSONValue.parse(text)
            out.metaOnDisk = out.meta
        } else if !fm.fileExists(atPath: metaURL.path) {
            try write(metaURL, c.meta.map(BoardFormat.metaText) ?? BoardFormat.boardJSON())
            out.metaOnDisk = c.meta
        } else if let m = c.meta, m != c.metaOnDisk {
            try write(metaURL, BoardFormat.metaText(m))
            out.metaOnDisk = m
        }
        let ch = changes(c)
        for (key, text) in ch.tiles {
            try write(board.appendingPathComponent(BoardFormat.tileFile(key)), text)
            out.tilesOnDisk[key] = text
        }
        for (id, md) in ch.texts {
            // a block's own copy ends with its checksum line, beside its .jsonl (drafts keep plain words, as on the laptop)
            let file = RichWords.isMain(id) && RichWords.enabled ? (RichWords.shared.copyText(md) ?? md) : md
            try write(board.appendingPathComponent(BoardFormat.textFile(id)), file)
            out.textsOnDisk[id] = md
        }
        // each block's .jsonl beside its copy (drafts keep only their .md, as on the laptop)
        for id in ch.docs {
            guard let jsonl = docToWrite(c, id: id) else { out.docsStale.remove(id); continue }
            try write(board.appendingPathComponent(RichWords.docFile(id)), jsonl)
            out.docsOnDisk[id] = jsonl
            out.docWords[id] = c.texts[id] ?? ""
            out.docsStale.remove(id)
        }
        for id in ch.removedTexts {
            try? remove(board.appendingPathComponent(BoardFormat.textFile(id)))
            out.textsOnDisk[id] = nil
            if RichWords.isMain(id), out.docsOnDisk[id] != nil || fm.fileExists(atPath: board.appendingPathComponent(RichWords.docFile(id)).path) {
                try? remove(board.appendingPathComponent(RichWords.docFile(id)))
                out.docsOnDisk[id] = nil
                out.docWords[id] = nil
            }
        }
        return out
    }

    /// A PDF printout's page frames on the board: each `w` wide, `gap` apart, from the page sizes (rotation applied).
    /// Each page's frame on the board, from its top to its bottom (a page opened in two spans the room between its parts).
    public static func pdfFrames(_ item: BoardItem, sizes: [(w: Double, h: Double)]) -> [(x: Double, y: Double, w: Double, h: Double)] {
        var out = sizes.map { _ in (x: item.x, y: Double.nan, w: 0.0, h: 0.0) }
        for s in pdfSegments(item, sizes: sizes) {
            let f = out[s.page]
            if f.y.isNaN { out[s.page] = (s.x, s.y, s.w, s.h) } else { out[s.page].h = s.y + s.h - f.y }
        }
        return out
    }

    /// One drawn piece of a page: the whole page, or one part of a page opened in two (`top`, `bottom`: fractions of its height).
    public struct PdfSegment: Equatable {
        public var page: Int // from 0
        public var x, y, w, h: Double
        public var top, bottom: Double

        /// The whole page this part is cut from, where it would sit for this part to show in place: a part is drawn as its slice of
        /// the page at the page's own shape, clipped to the part. Drawing the page into its frame (`pdfFrames`, which spans the
        /// room Insert space opened) stretched the question bank's picture of a question by the room (Murtaza, Dec 15 2026).
        public var wholePage: (x: Double, y: Double, w: Double, h: Double) {
            let full = bottom > top ? h / (bottom - top) : h
            return (x, y - top * full, w, full)
        }
    }

    /// Room in a printout (the pdf item's `space`, nexus docs/data-format.md "Space in a PDF"), cleaned: pages from 1, `at` 0...1,
    /// `gap` > 0, sorted by page then at.
    public static func pdfSpace(_ item: BoardItem) -> [(page: Int, at: Double, gap: Double)] {
        (item.json["space"]?.array ?? []).compactMap { v -> (page: Int, at: Double, gap: Double)? in
            guard let p = v["page"]?.number, p >= 1, let g = v["gap"]?.number, g > 0 else { return nil }
            return (Int(p), min(1, max(0, v["at"]?.number ?? 1)), g)
        }.sorted { ($0.page, $0.at) < ($1.page, $1.at) }
    }

    /// The pages laid down the board from the item's x, y, each `w` wide and `gap` apart, with the room in `space`: `at` 0 opens room
    /// above the page, 1 after it, and in between opens the page in two there (the lower part moves down by `gap`).
    public static func pdfSegments(_ item: BoardItem, sizes: [(w: Double, h: Double)]) -> [PdfSegment] {
        let w = item.w ?? BoardFormat.pdfWidth, gap = item.number("gap") ?? BoardFormat.pdfGap
        let space = pdfSpace(item)
        var y = item.y
        var out: [PdfSegment] = []
        for (i, s) in sizes.enumerated() {
            let h = w * (s.h / max(1, s.w))
            var top = 0.0
            for sp in space where sp.page == i + 1 {
                if sp.at <= 0 { y += sp.gap; continue }
                if sp.at >= 1 { continue }
                guard sp.at > top else { y += sp.gap; continue }
                out.append(PdfSegment(page: i, x: item.x, y: y, w: w, h: h * (sp.at - top), top: top, bottom: sp.at))
                y += h * (sp.at - top) + sp.gap
                top = sp.at
            }
            out.append(PdfSegment(page: i, x: item.x, y: y, w: w, h: h * (1 - top), top: top, bottom: 1))
            y += h * (1 - top) + gap
            for sp in space where sp.page == i + 1 && sp.at >= 1 { y += sp.gap }
        }
        return out
    }

    /// A path relative to the board ("files/a.png", "../Book.pdf") as a URL, or nil when it leaves `root` (the data folder).
    public static func resolve(_ rel: String, board: URL, root: URL) -> URL? {
        guard !rel.isEmpty, !rel.hasPrefix("/"), !rel.contains("\\"), rel.range(of: #"^[a-zA-Z]+:"#, options: .regularExpression) == nil else { return nil }
        var parts = board.standardizedFileURL.pathComponents
        for s in rel.split(separator: "/") {
            if s == "." { continue }
            if s == ".." { if parts.count > 1 { parts.removeLast() } else { return nil } } else { parts.append(String(s)) }
        }
        let path = NSString.path(withComponents: parts)
        let rootPath = root.standardizedFileURL.path
        guard path == rootPath || path.hasPrefix(rootPath + "/") else { return nil }
        return URL(fileURLWithPath: path)
    }
}

/// The notebooks, as the laptop's `notebookTree` (nexus docs/data-format.md "The board redesign's additions", Notebooks): every plain
/// folder under `notebooks/` is a notebook, to any depth; a `<name>.board` folder in one is a board. Each list is by name.
public struct Notebook: Identifiable, Hashable {
    public struct BoardRef: Identifiable, Hashable {
        public var name: String
        public var path: String
        public var id: String { path }
        public init(name: String, path: String) { self.name = name; self.path = path }
    }
    public var name: String
    public var path: String
    /// 0 for a top-level notebook.
    public var depth: Int
    /// Its colour from `notebook.json` (`#RRGGBB`), or nil.
    public var color: String?
    public var boards: [BoardRef]
    public var notebooks: [Notebook]
    public var id: String { path }

    /// Every board in it and in the notebooks inside it (any depth), with where each sits ("Chem › R3").
    public var allBoards: [(board: BoardRef, place: String)] {
        boards.map { ($0, name) } + notebooks.flatMap { nb in nb.allBoards.map { ($0.board, name + " › " + $0.place) } }
    }
    /// Itself and every notebook inside it, depth first.
    public var allNotebooks: [Notebook] { [self] + notebooks.flatMap(\.allNotebooks) }
    /// How many boards it holds, in the notebooks inside it too.
    public var boardTotal: Int { boards.count + notebooks.reduce(0) { $0 + $1.boardTotal } }

    /// The notebook at `path` in a tree, or nil.
    public static func find(_ tree: [Notebook], _ path: String) -> Notebook? {
        for nb in tree { if nb.path == path { return nb }; if let f = find(nb.notebooks, path) { return f } }
        return nil
    }

    public init(name: String, path: String, depth: Int, color: String? = nil, boards: [BoardRef] = [], notebooks: [Notebook] = []) {
        self.name = name; self.path = path; self.depth = depth; self.color = color; self.boards = boards; self.notebooks = notebooks
    }

    /// Reads `notebooks/` of a data folder: every notebook, to any depth (a walk of every notebook folder; the sidebar reads only
    /// the levels it shows, `level`).
    public static func list(_ root: URL) -> [Notebook] {
        top(root).map { read(root, $0) }
    }

    /// The top-level notebooks' paths ("notebooks/Chem"), by name.
    public static func top(_ root: URL) -> [String] {
        let base = BoardFormat.notebooks
        return folders(root, base).filter { !$0.lowercased().hasSuffix(".board") }.map { base + "/" + $0 }
    }

    /// The notebook at `rel` and every notebook inside it (any depth).
    public static func read(_ root: URL, _ rel: String) -> Notebook {
        let l = level(root, rel)
        return Notebook(name: l.name, path: rel, depth: l.depth, color: l.color, boards: l.boards,
                        notebooks: l.notebooks.map { read(root, $0) })
    }

    /// One notebook folder on its own: its colour and order (`notebook.json`), the notebooks in it and its boards, in the notebook
    /// page's order (notebook.json `order`, then by name). One listing of one folder: nothing inside the notebooks in it is read.
    public static func level(_ root: URL, _ rel: String) -> NotebookLevel {
        let meta = try? String(contentsOf: root.appendingPathComponent(rel).appendingPathComponent(NotebookMeta.file), encoding: .utf8)
        let kids = NotebookMeta.ordered(folders(root, rel), NotebookMeta.order(meta))
        return NotebookLevel(path: rel, color: NotebookMeta.color(meta),
                             notebooks: kids.filter { !$0.lowercased().hasSuffix(".board") }.map { rel + "/" + $0 },
                             boards: kids.filter { $0.lowercased().hasSuffix(".board") }.map { BoardRef(name: String($0.dropLast(6)), path: rel + "/" + $0) })
    }

    /// The folders in `rel` (not hidden ones), by name.
    static func folders(_ root: URL, _ rel: String) -> [String] {
        let url = root.appendingPathComponent(rel)
        let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        return items.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }.map(\.lastPathComponent)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// May `from` (a notebook or a board) move into the notebook `to`? Not into itself, below itself, or where it already is.
    public static func canMove(_ from: String, into to: String) -> Bool {
        let parent = (from as NSString).deletingLastPathComponent
        return !from.isEmpty && to != parent && to != from && !to.hasPrefix(from + "/")
    }
}

/// `notebook.json` in a notebook folder: `{"format": "nexus-notebook/1", "color": "#RRGGBB"}` (the colour shows for top-level
/// notebooks; other fields are kept).
public enum NotebookMeta {
    public static let format = "nexus-notebook/1"
    public static let file = "notebook.json"
    /// The ten colours the laptop offers for workstreams and notebooks (its light values), in its order.
    public static let colors: [(name: String, hex: String)] = [
        ("Blue", "#2769B7"), ("Amber", "#9A5600"), ("Green", "#007F43"), ("Rose", "#A14174"), ("Violet", "#6A57B3"),
        ("Olive", "#6F6E00"), ("Teal", "#007F88"), ("Coral", "#AA442B"), ("Pink", "#94468F"), ("Slate", "#556B82"),
    ]

    public static func color(_ text: String?) -> String? {
        guard let text, let v = try? JSONValue.parse(text), let c = v["color"]?.string,
              c.range(of: #"^#[0-9a-fA-F]{6}$"#, options: .regularExpression) != nil else { return nil }
        return c
    }

    /// `order`: the folder's notebooks and boards (folder names, "<name>.board") in the order they were made in, as the laptop's
    /// OneNote import writes it (OneNote's order of sections and pages); empty when there is none.
    public static func order(_ text: String?) -> [String] {
        guard let text, let v = try? JSONValue.parse(text), let a = v["order"]?.array else { return [] }
        return a.compactMap(\.string)
    }

    /// `names` (sorted by name) with the ones in `order` first, in that order (case-blind, as Windows names are); the rest after, as they were.
    public static func ordered(_ names: [String], _ order: [String]) -> [String] {
        guard !order.isEmpty else { return names }
        var rank: [String: Int] = [:]
        for (i, n) in order.enumerated() where rank[n.lowercased()] == nil { rank[n.lowercased()] = i }
        return names.enumerated().sorted { a, b in
            let ra = rank[a.element.lowercased()] ?? Int.max, rb = rank[b.element.lowercased()] ?? Int.max
            return ra != rb ? ra < rb : a.offset < b.offset
        }.map(\.element)
    }

    /// The file's text with `order` set (the folder names, sections first, as the laptop's notebookOrder writes it), keeping the
    /// other fields (2-space JSON).
    public static func json(_ old: String?, order: [String]) -> String {
        var v: JSONValue = .object((old.flatMap { try? JSONValue.parse($0) }?.object) ?? [])
        if v["format"] == nil { v = v.setting("format", .string(format)) }
        v = v.setting("order", .array(order.map { JSONValue.string($0) }))
        let body = (v.object ?? []).map { "  " + JSONValue.string($0.0).text + ": " + $0.1.text }.joined(separator: ",\n")
        return "{\n" + body + "\n}\n"
    }

    /// The file's text with `color` set (nil removes it), keeping the other fields; as the laptop writes it (2-space JSON).
    public static func json(_ old: String?, color: String?) -> String {
        var v: JSONValue = .object((old.flatMap { try? JSONValue.parse($0) }?.object) ?? [])
        v = v.setting("format", .string(format)).setting("color", color.map { .string($0) })
        let body = (v.object ?? []).map { "  " + JSONValue.string($0.0).text + ": " + $0.1.text }.joined(separator: ",\n")
        return "{\n" + body + "\n}\n"
    }
}

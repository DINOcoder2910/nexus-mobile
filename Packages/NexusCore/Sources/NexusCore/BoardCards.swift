import Foundation

/// A card's note as the backend hands it out (nexus desktop/backend/src/cards.rs): the words, title and source are the note's own file's
/// (`brain/<day> <title>.md`, or any other .md); a board only points at it, so one card on five boards is one file.
public struct CardNote: Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var path: String
    public var title: String
    public var text: String
    public var topics: [String]
    /// where it was read: a file in the data folder or a web address, its page (from 1) or second, and the highlight it came from
    public var source: String?
    public var page: Int?
    public var at: Double?
    public var mark: String?
    public var color: String?
    /// a picture in the data folder
    public var pic: String?
    public var url: String?
    /// something to watch, hear or read (SourceCard.swift): its kind, who it is by, its seconds, an episode's own sound, the place in words
    public var kind: String?
    public var by: String?
    public var length: Double?
    public var sound: String?
    public var place: String?
    /// on how many boards it is (nil: not asked for, or still being read)
    public var boards: Int?
    public var missing: Bool
    /// the title of the note that kept another device's words, when a save met a change it couldn't merge
    public var other: String?

    public init(id: String, path: String, title: String, text: String = "", topics: [String] = [], source: String? = nil, page: Int? = nil,
                at: Double? = nil, mark: String? = nil, color: String? = nil, pic: String? = nil, url: String? = nil, boards: Int? = nil,
                missing: Bool = false, other: String? = nil, kind: String? = nil, by: String? = nil, length: Double? = nil, sound: String? = nil,
                place: String? = nil) {
        self.id = id; self.path = path; self.title = title; self.text = text; self.topics = topics; self.source = source; self.page = page
        self.at = at; self.mark = mark; self.color = color; self.pic = pic; self.url = url; self.boards = boards; self.missing = missing
        self.other = other
        self.kind = kind; self.by = by; self.length = length; self.sound = sound; self.place = place
    }

    /// From `cardNotes`, `cardNew`, `cardSave` and `cardsFrom`; a `cards` row has `excerpt` in place of `text`.
    public init?(_ v: JSONValue) {
        guard v.object != nil else { return nil }
        func s(_ k: String) -> String? { v[k]?.string.flatMap { $0.isEmpty ? nil : $0 } }
        let pic: String? = s("pic") ?? s("file").flatMap { f in Self.pictures.contains((f as NSString).pathExtension.lowercased()) ? f : nil }
        self.init(id: s("id") ?? "", path: s("path") ?? "", title: s("title") ?? "", text: s("text") ?? s("excerpt") ?? "",
                  topics: (v["topics"]?.array ?? []).compactMap(\.string), source: s("source"), page: v["page"]?.number.map { Int($0) },
                  at: v["at"]?.number, mark: s("mark"), color: s("color"), pic: pic, url: s("url"),
                  boards: v["boards"]?.number.map { Int($0) }, missing: v["missing"]?.bool == true, other: s("other"),
                  kind: s("kind"), by: s("by"), length: v["length"]?.number, sound: s("sound"), place: s("where"))
    }

    static let pictures: Set<String> = ["jpg", "jpeg", "png", "webp", "gif", "heic"]

    /// "Redox, page 3" · "Lecture 4, 12:34": where it was read ("" when nowhere)
    public var sourceWords: String {
        guard let s = source ?? url, !s.isEmpty else { return "" }
        var name = (s as NSString).lastPathComponent
        if isWeb(s) {
            name = URL(string: s)?.host ?? s
            if name.hasPrefix("www.") { name = String(name.dropFirst(4)) }
        } else if (1...5).contains((name as NSString).pathExtension.count) {
            name = (name as NSString).deletingPathExtension
        }
        if let place { return isWeb(s) ? "\(place), \(name)" : "\(name), \(place)" }
        if let page { return "\(name), page \(page)" }
        if let at { return "\(name), \(Self.clock(at))" }
        return name
    }

    /// Where its source opens: a web page (a YouTube video at its second), else a file of the data folder.
    public var sourceURL: URL? {
        guard let s = source ?? url, isWeb(s) else { return nil }
        guard let at, var c = URLComponents(string: s), let h = c.host, h.hasSuffix("youtube.com") || h == "youtu.be" else { return URL(string: s) }
        c.queryItems = (c.queryItems ?? []).filter { $0.name != "t" } + [URLQueryItem(name: "t", value: "\(Int(at))s")]
        return c.url
    }
    public var sourceFile: String? { source.flatMap { isWeb($0) ? nil : $0 } }

    private func isWeb(_ s: String) -> Bool { s.lowercased().hasPrefix("http://") || s.lowercased().hasPrefix("https://") }
    static func clock(_ s: Double) -> String {
        let n = max(0, Int(s)), h = n / 3600, m = (n / 60) % 60
        let sec = String(format: "%02d", n % 60)
        return h > 0 ? "\(h):" + String(format: "%02d", m) + ":" + sec : "\(m):" + sec
    }

    /// The words the board draws under the title. A short highlight's card has the passage as its title: it isn't said twice.
    public var shownText: String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard BoardCards.sameWords(BoardCards.bareEnds(BoardCards.quoteOf(t)), BoardCards.bareEnds(title)) else { return t }
        return t.components(separatedBy: "\n").drop { $0.hasPrefix(">") }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// how many lines `shownText` starts after `text`'s own first line (a checkbox drawn on line n is ticked on line n + this)
    public var shownFrom: Int {
        let shown = shownText
        guard !shown.isEmpty else { return 0 }
        let all = text.components(separatedBy: "\n"), n = shown.components(separatedBy: "\n").count
        let blankEnd = all.reversed().prefix { $0.trimmingCharacters(in: .whitespaces).isEmpty }.count
        return max(0, all.count - blankEnd - n)
    }
}

/// A card's colour: a name of the board's palette, never a hex (docs/data-format.md), so each look and a dark board draw their own.
public enum CardColor: String, CaseIterable, Sendable {
    case yellow, green, blue, pink, orange, purple, red, grey

    public var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    /// the laptop's cards.css, light and dark
    public var light: String {
        switch self {
        case .yellow: return "#FFF8DB"
        case .green: return "#E9F6EA"
        case .blue: return "#E8F2FD"
        case .pink: return "#FDECF3"
        case .orange: return "#FFF0E1"
        case .purple: return "#F2EDFC"
        case .red: return "#FDEBE9"
        case .grey: return "#F2F2F0"
        }
    }
    public var dark: String {
        switch self {
        case .yellow: return "#3A3423"
        case .green: return "#26372B"
        case .blue: return "#243341"
        case .pink: return "#3C2A33"
        case .orange: return "#3D3025"
        case .purple: return "#322C41"
        case .red: return "#3F2A28"
        case .grey: return "#363638"
        }
    }
    public static let plainLight = "#FFFFFF", plainDark = "#2B2B2D"

    /// The palette's nearest name for a highlight's colour (the laptop's lights.ts colourName).
    public static func nearest(_ hex: String?) -> CardColor? {
        var h = hex ?? ""
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count >= 6, let n = Int(h.prefix(6), radix: 16) else { return nil }
        let r = Double((n >> 16) & 255) / 255, g = Double((n >> 8) & 255) / 255, b = Double(n & 255) / 255
        let hi = max(r, g, b), lo = min(r, g, b), d = hi - lo
        if d < 0.08 { return .grey }
        var turn: Double
        if hi == r { turn = (g - b) / d } else if hi == g { turn = 2 + (b - r) / d } else { turn = 4 + (r - g) / d }
        turn = (60 * turn + 360).truncatingRemainder(dividingBy: 360)
        if turn < 16 || turn >= 345 { return (hi + lo) / 2 > 0.78 ? .pink : .red }
        if turn < 42 { return .orange }
        if turn < 72 { return .yellow }
        if turn < 172 { return .green }
        if turn < 255 { return .blue }
        return turn < 292 ? .purple : .pink
    }
}

/// Cards on a board: the item, the words around one, and where one lands when it is moved or several are tidied. The same rules as the
/// laptop's board/cards.ts, cardsui.tsx and pdf/lights.ts; the backend's calls are CardCalls.swift.
public enum BoardCards {
    public static let type = "card"
    public static let width: Double = 320
    public static let minWidth: Double = 160
    public static let minHeight: Double = 60
    /// between cards set in a column, a row or a grid
    public static let gap: Double = 28

    public static func isCard(_ it: BoardItem) -> Bool { it.type == type }
    public static func isFolded(_ it: BoardItem) -> Bool { it.json["fold"]?.bool == true }

    /// A new item for a note, on `board` ("notebooks/Chemistry/Redox.board").
    public static func item(id: String, note: CardNote, board: String, x: Double, y: Double) -> BoardItem {
        var f: [(String, JSONValue)] = [("w", .number(width)), ("src", .string(BoardLinks.rel(from: board, to: note.path)))]
        if !note.id.isEmpty { f.append(("card", .string(note.id))) }
        if let c = note.color, CardColor(rawValue: c) != nil { f.append(("color", .string(c))) }
        return BoardItem(id: id, type: type, x: x.rounded(), y: y.rounded(), fields: f)
    }

    // MARK: words

    static func replace(_ s: String, _ pattern: String, _ with: String) -> String {
        s.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
    }
    static func matches(_ s: String, _ pattern: String) -> Bool { s.range(of: pattern, options: .regularExpression) != nil }
    static func squeezed(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    /// words without the marks and spaces at their ends
    public static func bareEnds(_ s: String) -> String {
        replace(replace(s, #"^[\s"“‘'(•-]+"#, ""), #"[\s"”’'.,;:(–—-]+$"#, "")
    }
    public static func sameWords(_ a: String, _ b: String) -> Bool {
        func bare(_ s: String) -> String { String(s.lowercased().unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) && $0.value != 0xAD }) }
        let x = bare(a)
        return !x.isEmpty && x == bare(b)
    }
    /// the passage a card was made from: its words' first quote
    public static func quoteOf(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        guard let from = lines.firstIndex(where: { $0.hasPrefix(">") }) else { return "" }
        let q = lines[from...].prefix { $0.hasPrefix(">") }.map { replace($0, #"^>\s?"#, "") }.joined(separator: "\n")
        return squeezed(replace(q, #"\\([^\w\s])"#, "$1"))
    }
    /// a highlight's words, then what was noted on it
    public static func words(quote: String, note: String? = nil) -> String {
        let q = squeezed(quote), n = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return [q.isEmpty ? "" : "> " + q, n].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
    /// a card's title from a passage: its first phrase, short; no Claude
    public static func shortTitle(_ quote: String) -> String {
        let q = squeezed(quote)
        func or(_ s: String, _ other: String) -> String { s.isEmpty ? other : s }
        if q.count <= 80, !matches(q, #"[.!?…;]\s"#) { return or(bareEnds(q), q) }
        var t = q
        if let r = q.range(of: #"^.{12,44}?(?=[.,;:!?…](\s|$)|\s[–—-]\s)"#, options: .regularExpression) { t = String(q[r]) }
        if t.count > 44 {
            t = String(t.prefix(44))
            if let sp = t.lastIndex(of: " ") { t = String(t.prefix(max(20, t.distance(from: t.startIndex, to: sp)))) }
            t = replace(t, #"(?i)(?:\s+(?:in|on|at|of|to|for|by|with|from|as|and|or|but|that|which|is|are|the|an?))+$"#, "")
        }
        return or(bareEnds(t), String(q.prefix(44)))
    }
    /// what a list shows of a card's words: no marks, no pictures, bullets as dots
    public static func plain(_ s: String) -> String {
        var t = replace(SourceCard.plainTimes(s), #"!\[[^\]]*\]\([^)]*\)\s*"#, "")
        t = replace(t, #"[*_`#>]|\[[ xX]\]|\\"#, "")
        t = replace(t, #"^-\s+"#, "")
        t = replace(t, #"\s-\s+"#, " · ")
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// a new card's title and words from a text block: a short first line is its title
    public static func splitTitle(_ md: String) -> (title: String, text: String) {
        let t = md.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = t.components(separatedBy: "\n")
        let first = lines.first ?? ""
        let head = replace(plain(first), #"^(?:[-•]|\d+[.)])\s+"#, "").trimmingCharacters(in: .whitespaces)
        if head.isEmpty || head.count > 80 || matches(first, #"^\s*(?:[-*+]|\d+[.)])\s|^\s*[|$!]|^```"#) { return ("", t) }
        return (head, lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: arranging

    public struct Box: Equatable, Sendable {
        public var x, y, w, h: Double
        public init(x: Double, y: Double, w: Double, h: Double) { self.x = x; self.y = y; self.w = w; self.h = h }
        public var maxX: Double { x + w }
        public var maxY: Double { y + h }
        public func moved(_ dx: Double, _ dy: Double) -> Box { Box(x: x + dx, y: y + dy, w: w, h: h) }
    }
    /// a line shown while something lines up: `at` across, from `from` to `to`
    public struct Guide: Equatable, Sendable {
        public var vertical: Bool
        public var at, from, to: Double
        public init(vertical: Bool, at: Double, from: Double, to: Double) { self.vertical = vertical; self.at = at; self.from = from; self.to = to }
    }

    /// The lines of a moved box that may stop somewhere: all of them, or those of the side it is sized by.
    public struct Sides: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let left = Sides(rawValue: 1), midX = Sides(rawValue: 2), right = Sides(rawValue: 4)
        public static let top = Sides(rawValue: 8), midY = Sides(rawValue: 16), bottom = Sides(rawValue: 32)
        public static let all: Sides = [.left, .midX, .right, .top, .midY, .bottom]
    }

    /// A box being dragged, eased onto its neighbours' edges, middles, or the usual gap from one it stands beside, when it is within
    /// `reach` of them (board units: a few screen points over the zoom). Only the nearest of each direction counts. `can`: the sides
    /// that move, when it is being sized. `grid`: where nothing is in reach, it goes by this many units.
    public static func snap(_ b: Box, to others: [Box], reach: Double, can: Sides = .all, grid: Double? = nil) -> (dx: Double, dy: Double, guides: [Guide]) {
        var bestX: (d: Double, at: Double, o: Box)?, bestY: (d: Double, at: Double, o: Box)?
        let l: Bool = can.contains(.left), r: Bool = can.contains(.right), t: Bool = can.contains(.top), f: Bool = can.contains(.bottom)
        for o in others {
            let level = b.y < o.maxY && b.maxY > o.y, above = b.x < o.maxX && b.maxX > o.x
            var xs: [(Double, Double)] = [], ys: [(Double, Double)] = []
            if l { xs.append((b.x, o.x)) }
            if can.contains(.midX) { xs.append((b.x + b.w / 2, o.x + o.w / 2)) }
            if r { xs.append((b.maxX, o.maxX)) }
            if t { ys.append((b.y, o.y)) }
            if can.contains(.midY) { ys.append((b.y + b.h / 2, o.y + o.h / 2)) }
            if f { ys.append((b.maxY, o.maxY)) }
            if level && l { xs.append((b.x, o.maxX + gap)) }
            if level && r { xs.append((b.maxX, o.x - gap)) }
            if above && t { ys.append((b.y, o.maxY + gap)) }
            if above && f { ys.append((b.maxY, o.y - gap)) }
            for (mine, theirs) in xs {
                let d = theirs - mine
                if abs(d) <= reach, abs(d) < abs(bestX?.d ?? .infinity) { bestX = (d, theirs, o) }
            }
            for (mine, theirs) in ys {
                let d = theirs - mine
                if abs(d) <= reach, abs(d) < abs(bestY?.d ?? .infinity) { bestY = (d, theirs, o) }
            }
        }
        func onGrid(_ v: Double) -> Double { grid.map { (v / $0).rounded() * $0 - v } ?? 0 }
        let dx: Double = bestX?.d ?? (l ? onGrid(b.x) : r ? onGrid(b.maxX) : 0)
        let dy: Double = bestY?.d ?? (t ? onGrid(b.y) : f ? onGrid(b.maxY) : 0)
        // (where it lies then: sized, only that side went)
        let x0: Double = b.x + (l ? dx : 0), x1: Double = b.maxX + (r ? dx : 0), y0: Double = b.y + (t ? dy : 0), y1: Double = b.maxY + (f ? dy : 0)
        var guides: [Guide] = []
        if let x = bestX { guides.append(Guide(vertical: true, at: x.at, from: min(y0, x.o.y), to: max(y1, x.o.maxY))) }
        if let y = bestY { guides.append(Guide(vertical: false, at: y.at, from: min(x0, y.o.x), to: max(x1, y.o.maxX))) }
        return (dx, dy, guides)
    }

    public enum Layout: String, CaseIterable, Sendable {
        case column, row, grid
        public var title: String {
            switch self {
            case .column: return "In a column"
            case .row: return "In a row"
            case .grid: return "In a grid"
            }
        }
        public var icon: String {
            switch self {
            case .column: return "rectangle.grid.1x2"
            case .row: return "rectangle.split.3x1"
            case .grid: return "square.grid.2x2"
            }
        }
    }

    /// Several things set out from their own top left, in the order they are read in (rows from the top, left to right); each keeps
    /// its size. A grid's columns fill so that they end about level.
    public static func arrange(_ boxes: [(id: String, box: Box)], _ how: Layout) -> [String: (x: Double, y: Double)] {
        guard let x0 = boxes.map(\.box.x).min(), let y0 = boxes.map(\.box.y).min() else { return [:] }
        let list = readingOrder(boxes)
        var out: [String: (x: Double, y: Double)] = [:]
        switch how {
        case .column:
            var y = y0
            for b in list { out[b.id] = (x0, y); y += b.box.h + gap }
        case .row:
            var x = x0
            for b in list { out[b.id] = (x, y0); x += b.box.w + gap }
        case .grid:
            let n = max(1, Int(Double(list.count).squareRoot().rounded(.up)))
            let w = list.map(\.box.w).max() ?? width
            var foot = [Double](repeating: y0, count: n)
            for b in list {
                let c = foot.indices.min { foot[$0] < foot[$1] } ?? 0
                out[b.id] = (x0 + Double(c) * (w + gap), foot[c])
                foot[c] += b.box.h + gap
            }
        }
        return out
    }

    /// rows from the top, each left to right: a thing is in the row of the topmost one when it starts above that one's middle
    static func readingOrder(_ boxes: [(id: String, box: Box)]) -> [(id: String, box: Box)] {
        var left = boxes.sorted { ($0.box.y, $0.box.x, $0.id) < ($1.box.y, $1.box.x, $1.id) }
        var out: [(id: String, box: Box)] = []
        while let top = left.first {
            let row = left.filter { $0.id == top.id || $0.box.y < top.box.y + min(top.box.h, $0.box.h) / 2 }
            out += row.sorted { ($0.box.x, $0.id) < ($1.box.x, $1.id) }
            let ids = Set(row.map(\.id))
            left.removeAll { ids.contains($0.id) }
        }
        return out
    }
}

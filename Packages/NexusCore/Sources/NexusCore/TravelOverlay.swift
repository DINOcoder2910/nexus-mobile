import Foundation

/// The translation drawn over the words themselves (Dec 30 2026; Sources/Travel/TravelPhoto.swift, TravelCamera.swift): which lines read
/// off a picture belong together, how many of them go in one request, and where each translation is put. Boxes are in points or pixels
/// with y downwards, never 0...1: a line's height is compared with distances across.
public enum TravelOverlay {
    public struct Line: Equatable, Sendable {
        public var text: String
        public var box: CGRect
        public init(text: String, box: CGRect) { self.text = text; self.box = box }
    }

    /// Lines that are translated as one.
    public struct Block: Equatable, Identifiable, Sendable {
        public var id: Int
        public var text: String
        public var box: CGRect
        /// how tall one of its lines is: its translation is written no larger
        public var line: CGFloat
        public var lines: Int
        /// written from top to bottom
        public var upright: Bool { box.height > box.width * 2.5 && text.count > 1 }
    }

    public struct Answer: Equatable, Sendable {
        public var text: String
        public var engine: TravelWords.Turn.Engine
        public init(text: String, engine: TravelWords.Turn.Engine) { self.text = text; self.engine = engine }
    }

    // MARK: which words

    private enum Script { case latin, han, kana, hangul, devanagari, arabic, other }

    private static func script(_ u: Unicode.Scalar) -> Script? {
        guard u.properties.isAlphabetic else { return nil }
        switch u.value {
        case 0x3040...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F: return .kana
        case 0x3005...0x3007, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x323AF: return .han
        case 0x1100...0x11FF, 0x3130...0x318F, 0xAC00...0xD7AF: return .hangul
        case 0x0900...0x097F: return .devanagari
        case 0x0600...0x06FF, 0x0750...0x077F, 0xFB50...0xFDFF, 0xFE70...0xFEFF: return .arabic
        case 0..<0x0250, 0x1E00...0x1EFF, 0xFF21...0xFF5A: return .latin
        default: return .other
        }
    }

    private static func writes(_ code: String) -> Set<Script> {
        switch code {
        case "ja": return [.han, .kana]
        case "zh-CN": return [.han]
        case "ko": return [.hangul, .han]
        case "hi": return [.devanagari]
        case "ar": return [.arabic]
        default: return [.latin]
        }
    }

    /// Whether these words need no translation: nothing in them is written the way the other language is, or they are plainly his own.
    /// Two languages with the same letters can't be told apart here.
    public static func already(_ text: String, mine: String, theirs: String) -> Bool {
        let found = Set(text.unicodeScalars.compactMap(script))
        if found.isDisjoint(with: writes(theirs)) { return true }
        // Japanese beside Chinese: kana is only Japanese
        return mine == "ja" && theirs == "zh-CN" && found.contains(.kana)
    }

    public static func wanted(_ text: String, mine: String, theirs: String) -> Bool {
        TravelWords.worth(text) && !price(text) && !already(text, mine: mine, theirs: theirs)
    }

    private static func spaced(_ code: String) -> Bool { code != "ja" && code != "zh-CN" }

    // MARK: lines into blocks

    private static let currency = Set("円圓元원$€£¥￥₩₹")

    /// "950円", "¥1,100", "680": what a menu's right column holds
    static func price(_ text: String) -> Bool {
        let bare = text.filter { !$0.isWhitespace }
        return bare.contains(where: \.isNumber) && bare.allSatisfy { $0.isNumber || $0.isPunctuation || currency.contains($0) || $0.isSymbol || "税込抜".contains($0) }
    }

    /// "味噌ラーメン 950円": a row that says its own price
    static func endsInPrice(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard let last = t.last else { return false }
        if currency.contains(last) { return t.dropLast().last?.isNumber == true }
        let tail = t.reversed().prefix { $0.isNumber || $0 == "," || $0 == "." || $0 == "，" }
        guard tail.contains(where: \.isNumber), let before = t.dropLast(tail.count).last else { return false }
        return currency.contains(before)
    }

    private static func bullet(_ text: String) -> Bool {
        guard let first = text.first else { return false }
        if "・•●○■□◆◇★☆※*-–▪▶→◎".contains(first) || ("①"..."⑳").contains(first) { return true }
        let digits = text.prefix { $0.isNumber }
        return !digits.isEmpty && digits.count < 3 && text.dropFirst(digits.count).first.map { ".)．）、".contains($0) } == true
    }

    /// Whether `b` goes on where `a` stopped: the same size of letters, close under it, from the same edge, and `a` full, since a paragraph
    /// only turns to a new line when there is no room. A menu's rows and its prices fail one of these.
    private static func goesOn(_ a: Line, _ b: Line, priced: (Line) -> Bool) -> Bool {
        let h = min(a.box.height, b.box.height), tall = max(a.box.height, b.box.height)
        guard h > 0, tall / h < 1.4 else { return false }
        let gap = b.box.minY - a.box.maxY
        guard gap > -0.5 * h, gap < 0.8 * h else { return false }
        if bullet(b.text) || priced(a) || priced(b) { return false }
        // too short to be a full line: a list's entry
        guard a.box.width >= 5 * h else { return false }
        let left = abs(a.box.minX - b.box.minX) < 1.5 * h || (a.box.minX - b.box.minX > 0 && a.box.minX - b.box.minX < 2.5 * h)
        let middle = abs(a.box.midX - b.box.midX) < 0.6 * h && gap < 0.5 * h
        return (left && a.box.maxX > b.box.maxX - 1.5 * h) || middle
    }

    /// The blocks to translate, from the top. Lines that need none are left out; they still say which rows have a price.
    public static func blocks(_ lines: [Line], mine: String, theirs: String, isMine: (String) -> Bool = { _ in false }) -> [Block] {
        let prices = lines.filter { price($0.text) }
        func priced(_ l: Line) -> Bool {
            endsInPrice(l.text) || prices.contains { min($0.box.maxY, l.box.maxY) - max($0.box.minY, l.box.minY) > 0.5 * min($0.box.height, l.box.height) }
        }
        let these = lines.filter { wanted($0.text, mine: mine, theirs: theirs) && !isMine($0.text) }
            .sorted { ($0.box.minY, $0.box.minX) < ($1.box.minY, $1.box.minX) }
        var groups: [[Line]] = []
        for l in these {
            // (of several it could go on from, the one closest above)
            var best: (at: Int, far: CGFloat)?
            let standing = l.box.height > l.box.width * 2.5
            for (i, g) in groups.enumerated() where !standing {
                guard let last = g.last, goesOn(last, l, priced: priced) else { continue }
                let far = abs(l.box.minY - last.box.maxY) + abs(l.box.minX - last.box.minX)
                if far < best?.far ?? .infinity { best = (i, far) }
            }
            if let best { groups[best.at].append(l) } else { groups.append([l]) }
        }
        let glue = spaced(theirs) ? " " : ""
        return groups.enumerated().map { i, g in
            Block(id: i, text: g.map(\.text).joined(separator: glue), box: g.dropFirst().reduce(g[0].box) { $0.union($1.box) },
                  line: g.map(\.box.height).reduce(0, +) / CGFloat(g.count), lines: g.count)
        }
    }

    /// The live scanner gives a block of lines without saying what it is: lines about as long as each other are one paragraph, others (a
    /// menu, a list) are translated a line at a time.
    public static func parts(_ seen: String, theirs: String) -> [String] {
        let lines = seen.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.count > 1, let last = lines.last, let longest = lines.map(\.count).max() else { return lines }
        let full = lines.dropLast().allSatisfy { Double($0.count) >= 0.75 * Double(longest) && !endsInPrice($0) && !price($0) }
        return full && longest >= 8 && !bullet(last) && !endsInPrice(last) ? [lines.joined(separator: spaced(theirs) ? " " : "")] : lines
    }

    // MARK: many in one request

    /// Each different text once, in requests of at most `most` characters (one longer than that goes alone).
    public static func batches(_ texts: [String], most: Int = 1800) -> [[String]] {
        var out: [[String]] = [], now: [String] = [], size = 0, had = Set<String>()
        for t in texts where !t.isEmpty && had.insert(t).inserted {
            if !now.isEmpty, size + t.count + 1 > most { out.append(now); now = []; size = 0 }
            now.append(t)
            size += t.count + 1
        }
        return now.isEmpty ? out : out + [now]
    }

    /// An answer's lines when there are as many as were asked for.
    static func split(_ answer: String, _ count: Int) -> [String]? {
        let lines = answer.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return lines.count == count ? lines : nil
    }

    /// Every text's translation in as few requests as will do. When an answer hasn't a line for each, its halves are asked for, down to one by
    /// one: a single awkward row costs a few requests more, not one for every row.
    public static func translate(_ texts: [String], most: Int = 1800,
                                 ask: @Sendable (String) async throws -> Answer) async throws -> [String: Answer] {
        var out: [String: Answer] = [:]
        // (a text is a line of the request, so it may hold none of its own)
        var left = Array(batches(texts, most: most).reversed())
        while let these = left.popLast() {
            try Task.checkCancellation()
            let r = try await ask(these.map { $0.split(whereSeparator: \.isNewline).joined(separator: " ") }.joined(separator: "\n"))
            if these.count == 1 {
                out[these[0]] = Answer(text: r.text.trimmingCharacters(in: .whitespacesAndNewlines), engine: r.engine)
            } else if let lines = split(r.text, these.count) {
                for (t, l) in zip(these, lines) { out[t] = Answer(text: l, engine: r.engine) }
            } else {
                let half = these.count / 2
                left.append(Array(these[half...]))
                left.append(Array(these[..<half]))
            }
        }
        return out
    }

    // MARK: the live camera

    /// What the live camera has seen and what it has in his language. Words that stood still for two looks are asked for, each once.
    public struct Looks: Sendable {
        public private(set) var known: [String: Answer] = [:]
        private var before: Set<String> = []
        public init() {}

        /// The texts of this look that are ready to be asked for.
        public mutating func look(_ texts: [String]) -> [String] {
            let still = before
            before = Set(texts)
            var had = Set<String>()
            return texts.filter { still.contains($0) && known[$0] == nil && had.insert($0).inserted }
        }

        public mutating func learn(_ answers: [String: Answer]) { known.merge(answers) { $1 } }

        /// A block's translation once all of it is known; a part that `stays` (a price) is said as it is.
        public func said(_ parts: [String], stays: (String) -> Bool = { _ in false }) -> Answer? {
            var out: [String] = [], engine: TravelWords.Turn.Engine?
            for p in parts {
                if let k = known[p] { out.append(k.text); engine = engine ?? k.engine } else if stays(p) { out.append(p) } else { return nil }
            }
            return engine.map { Answer(text: out.joined(separator: "\n"), engine: $0) }
        }
    }

    /// The `most` boxes nearest a point, nearest first.
    public static func nearest(_ boxes: [CGRect], to p: CGPoint, most: Int) -> [Int] {
        func far(_ b: CGRect) -> CGFloat { let x = b.midX - p.x, y = b.midY - p.y; return x * x + y * y }
        return Array(boxes.indices.sorted { far(boxes[$0]) < far(boxes[$1]) }.prefix(most))
    }

    // MARK: where a translation goes

    public struct Place: Equatable, Sendable {
        public var frame: CGRect
        public var font: CGFloat
    }

    /// Where each translation stands: over its own words, and where readable letters don't fit there, a little over the empty picture beside or
    /// under them. Never over another translation, other words or a price (`keep`). `fits(i, size)` is the largest letters the i-th fits in
    /// that size with.
    public static func places(_ boxes: [CGRect], keep: [CGRect], within: CGRect, least: CGFloat, fits: (Int, CGSize) -> CGFloat) -> [Place] {
        // two boxes a little into each other (a tilted picture) each give way by half
        var frames = boxes
        for i in frames.indices {
            for j in frames.indices where j > i {
                let over = frames[i].intersection(frames[j])
                guard !over.isNull, over.width > 0, over.height > 0 else { continue }
                if over.height <= over.width {
                    let up = frames[i].midY <= frames[j].midY ? i : j, down = up == i ? j : i
                    let cut = over.height / 2
                    frames[up].size.height -= cut
                    frames[down].origin.y += cut
                    frames[down].size.height -= cut
                } else {
                    let west = frames[i].midX <= frames[j].midX ? i : j, east = west == i ? j : i
                    let cut = over.width / 2
                    frames[west].size.width -= cut
                    frames[east].origin.x += cut
                    frames[east].size.width -= cut
                }
            }
        }
        var out: [Place] = []
        for i in frames.indices {
            var f = frames[i], font = fits(i, f.size)
            if font < least {
                let others = frames.indices.filter { $0 != i }.map { frames[$0] } + keep.filter { !$0.intersects(boxes[i]) }
                // to the right, down, to the left, up: each as far as is free, and only as far as is needed
                for side in 0..<4 where font < least {
                    let room = free(f, side, others, within)
                    guard room > 0.5 else { continue }
                    for step in 1...6 {
                        let g = grown(f, side, room * CGFloat(step) / 6)
                        let s = fits(i, g.size)
                        if s >= least || step == 6 {
                            if s > font { f = g; font = s }
                            break
                        }
                    }
                }
                frames[i] = f
            }
            out.append(Place(frame: f, font: font))
        }
        return out
    }

    /// The free picture on one side of a box, at most a few lines of it: a translation stays by its words.
    private static func free(_ f: CGRect, _ side: Int, _ others: [CGRect], _ within: CGRect) -> CGFloat {
        let across = side == 0 || side == 2
        var room: CGFloat
        switch side {
        case 0: room = within.maxX - f.maxX
        case 1: room = within.maxY - f.maxY
        case 2: room = f.minX - within.minX
        default: room = f.minY - within.minY
        }
        for o in others {
            let beside = across ? o.minY < f.maxY && o.maxY > f.minY : o.minX < f.maxX && o.maxX > f.minX
            guard beside else { continue }
            let far: CGFloat
            switch side {
            case 0: far = o.midX > f.midX ? o.minX - f.maxX : .infinity
            case 1: far = o.midY > f.midY ? o.minY - f.maxY : .infinity
            case 2: far = o.midX < f.midX ? f.minX - o.maxX : .infinity
            default: far = o.midY < f.midY ? f.minY - o.maxY : .infinity
            }
            room = min(room, far - 2)
        }
        return max(0, min(room, across ? 160 : 48))
    }

    private static func grown(_ f: CGRect, _ side: Int, _ by: CGFloat) -> CGRect {
        switch side {
        case 0: return CGRect(x: f.minX, y: f.minY, width: f.width + by, height: f.height)
        case 1: return CGRect(x: f.minX, y: f.minY, width: f.width, height: f.height + by)
        case 2: return CGRect(x: f.minX - by, y: f.minY, width: f.width + by, height: f.height)
        default: return CGRect(x: f.minX, y: f.minY - by, width: f.width, height: f.height + by)
        }
    }

    // MARK: reading

    /// The languages to tell the reader, the other one first and English after it (most signs mix them), as this device names them. Empty when
    /// it can't read that language.
    public static func reading(_ theirs: String, supported: [String]) -> [String] {
        let short = TravelWords.apple(theirs)
        guard let first = supported.first(where: { $0 == short || $0.hasPrefix(short + "-") }) else { return [] }
        guard theirs != "en", let en = supported.first(where: { $0.hasPrefix("en") }) else { return [first] }
        return [first, en]
    }
}

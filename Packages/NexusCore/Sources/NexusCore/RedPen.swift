import Foundation

/// Red pen: an answer of his marked line by line against the markscheme (nexus desktop/backend redpen.rs, marked.rs; the record is
/// docs/data-format.md "Marked answers"). Here: the record as the app reads it, the words it says about it, its totals after one mark
/// is changed, and where each red mark goes on a board so that it never covers ink. The marking itself is the shared backend's.
public enum RedPen {
    /// One line of the markscheme and what it got.
    public struct Point: Equatable, Sendable {
        public var need: String
        public var of: Double
        public var got: Double
        public var said: String
        public var why: String
        public var slip: String
        /// an error carried forward: a later step that keeps its mark
        public var follows: Bool
        /// Claude couldn't read it for certain
        public var unsure: Bool
        /// the written line it is about (ink only), from 1
        public var line: Int?
        /// the piece of that line that is wrong, as he wrote it, and its strokes (none when Red pen can't tell them from the rest)
        public var wrong: String
        public var ids: [String]
        public init(need: String, of: Double = 1, got: Double = 0, said: String = "", why: String = "", slip: String = "", follows: Bool = false,
                    unsure: Bool = false, line: Int? = nil, wrong: String = "", ids: [String] = []) {
            self.need = need; self.of = of; self.got = got; self.said = said; self.why = why; self.slip = slip
            self.follows = follows; self.unsure = unsure; self.line = line; self.wrong = wrong; self.ids = ids
        }
        public var lost: Double { Swift.max(0, of - got) }
        public var right: Bool { got >= of }
        /// a mark he lost for what he wrote: a line that couldn't be read isn't wrong
        public var ringed: Bool { !right && !unsure }
    }

    public struct Line: Equatable, Sendable {
        public var n: Int
        public var ids: [String]
        public init(n: Int, ids: [String]) { self.n = n; self.ids = ids }
    }

    public struct Record: Equatable, Sendable {
        public var key: String
        public var title: String
        /// ink, photo, voice or typed
        public var via: String
        /// claude, rough or me
        public var by: String
        /// paper, lesson or claude (no markscheme existed)
        public var scheme: String
        public var at: String
        public var got: Double
        public var of: Double
        public var points: [Point]
        public var note: String
        public var answer: String
        public var units: [String]
        /// a bank question: its paper and number
        public var paper: String?
        public var q: String?
        /// any other question, in words
        public var text: String
        public var board: String?
        public var lines: [Line]
        /// the first photo, from the class's study folder ("marked/<id>-1.jpg")
        public var photo: String?
        /// the mistake that keeps coming back, and how often it has cost a mark
        public var slip: Slip?
        /// Claude's points don't add up to the question's marks (asked twice)
        public var off: Bool

        public init?(_ v: JSONValue) {
            guard let key = v["key"]?.string, !key.isEmpty, let of = v["of"]?.number, let got = v["got"]?.number else { return nil }
            self.key = key; self.of = of; self.got = got
            func s(_ k: String) -> String { v[k]?.string ?? "" }
            title = s("title"); via = s("via"); by = s("by").isEmpty ? "claude" : s("by"); scheme = s("scheme"); at = s("at")
            note = s("note"); answer = s("answer")
            units = (v["units"]?.array ?? []).compactMap(\.string)
            points = (v["points"]?.array ?? []).map { p in
                func t(_ k: String) -> String { p[k]?.string ?? "" }
                return Point(need: t("need"), of: p["of"]?.number ?? 1, got: p["got"]?.number ?? 0, said: t("said"), why: t("why"), slip: t("slip"),
                             follows: p["follows"]?.bool == true, unsure: p["unsure"]?.bool == true, line: p["line"]?.number.map { Int($0) },
                             wrong: t("wrong"), ids: (p["ids"]?.array ?? []).compactMap(\.string))
            }
            text = v["question"]?["text"]?.string ?? ""
            if let bank = v["question"]?["bank"]?.string, let cut = bank.range(of: "#", options: .backwards) {
                paper = String(bank[..<cut.lowerBound]); q = String(bank[cut.upperBound...])
            }
            board = v["board"]?["path"]?.string
            lines = (v["board"]?["lines"]?.array ?? []).compactMap { (l: JSONValue) -> Line? in
                guard let n = l["n"]?.number else { return nil }
                return Line(n: Int(n), ids: (l["ids"]?.array ?? []).compactMap(\.string))
            }
            photo = s("photo").isEmpty ? nil : s("photo")
            slip = Slip(v["slip"])
            off = v["off"]?["points"] != nil
        }

        public var full: Bool { got >= of }
        public var lost: Double { Swift.max(0, of - got) }

        /// What the page is called: the question's number, its title, or its words.
        public var name: String {
            if let q, !q.isEmpty { return QuestionName.title(q) }
            if !title.isEmpty { return title }
            return text.isEmpty ? "Marked answer" : text
        }

        /// The sentence under the marks: Claude's, else one from the numbers.
        public var sentence: String {
            if !note.isEmpty && by != "me" { return note }
            if full { return "Full marks." }
            let carried = points.contains { $0.follows && $0.right }
            return RedPen.lostWords(lost) + "." + (carried ? " Your later steps follow on correctly, so they keep their marks." : "")
        }

        /// What it was marked against, in a few words.
        public var against: String {
            let base = scheme == "paper" ? "Marked against the markscheme" : scheme == "lesson" ? "Marked against the lesson" : "No markscheme: Claude wrote the points"
            return by == "me" ? base + ", changed by you" : by == "rough" ? "A rough check" : base
        }

        /// The record as it is once the mark at `point` is changed, before the file says so: that point, and the totals (never over the
        /// question's marks, as markedFix counts them).
        public func changed(point i: Int, got n: Double) -> Record {
            guard points.indices.contains(i) else { return self }
            var r = self
            r.points[i].got = Swift.min(Swift.max(0, n), points[i].of)
            r.got = Swift.min(of, r.points.reduce(0) { $0 + $1.got })
            r.by = "me"
            return r
        }

        /// The photo's pages that may exist, in order (the record names the first).
        public func pages(most: Int = RedPen.photosMax) -> [String] {
            guard let photo else { return [] }
            guard let cut = photo.range(of: "-1.", options: .backwards) else { return [photo] }
            return (1...most).map { photo.replacingCharacters(in: cut, with: "-\($0).") }
        }
    }

    public struct Slip: Equatable, Sendable {
        public var tag: String
        public var times: Int
        public init(tag: String, times: Int) { self.tag = tag; self.times = times }
        public init?(_ v: JSONValue?) {
            guard let tag = v?["tag"]?.string, !tag.isEmpty, let n = v?["times"]?.number else { return nil }
            self.tag = tag; times = Int(n)
        }

        /// "Third time a volume change cost you a mark", from the second time on.
        public var words: String? {
            guard times >= 2 else { return nil }
            let names = ["Second", "Third", "Fourth", "Fifth", "Sixth", "Seventh", "Eighth", "Ninth", "Tenth"]
            let nth = times - 2 < names.count ? names[times - 2] + " time" : "\(times) times now"
            return "\(nth) \(Self.thing(tag)) cost you a mark"
        }

        /// A tag as a thing: "a volume change", "units", "rounding", "no state symbols", "an early rounding".
        static func thing(_ tag: String) -> String {
            let words = tag.split(separator: "-").map(String.init)
            let plain = words.joined(separator: " ")
            guard let first = words.first, let last = words.last else { return plain }
            let bare = ["no", "missing", "wrong", "not", "a", "an", "the"].contains(first) || last.hasSuffix("s") || last.hasSuffix("ing") || words.count > 3
            if bare { return plain }
            return ("aeiou".contains(first.prefix(1)) ? "an " : "a ") + plain
        }
    }

    public static let photosMax = 4

    /// 1, 2.5: marks as they are said.
    public static func marks(_ n: Double) -> String { n.rounded() == n ? String(Int(n)) : String(n) }
    public static func lostWords(_ n: Double) -> String { "\(marks(n)) mark\(n == 1 ? "" : "s") lost" }

    /// A question on a board that can be marked (`redPenLook`).
    public struct Question: Equatable, Sendable, Identifiable {
        public var paper: String
        public var q: String
        public var label: String
        public var strokes: Int
        public var marks: Int
        /// the key of its marked answer, if it has one
        public var marked: String?
        public var id: String { paper + "#" + q }
    }
    public struct Look: Equatable, Sendable {
        public var id: String
        public var paper: String?
        public var questions: [Question]
        public init(_ v: JSONValue) {
            id = v["id"]?.string ?? ""
            paper = v["paper"]?.string.flatMap { $0.isEmpty ? nil : $0 }
            questions = (v["questions"]?.array ?? []).compactMap { (x: JSONValue) -> Question? in
                guard let q = x["q"]?.string, let p = x["paper"]?.string ?? v["paper"]?.string else { return nil }
                let n: Int = (x["strokes"]?.array?.count) ?? Int(x["strokes"]?.number ?? 0)
                return Question(paper: p, q: q, label: x["label"]?.string ?? QuestionName.of(q), strokes: n, marks: Int(x["marks"]?.number ?? 0), marked: x["marked"]?.string)
            }
        }
    }

    // MARK: the marks on the board

    /// What a point says beside its line. The sign stands for the rest.
    public static func beside(_ p: Point) -> String {
        if p.unsure { return "I couldn\u{2019}t read this line" }
        if !p.right { return p.why.isEmpty ? p.need : p.why }
        if p.follows { return "follows on" }
        let first = p.need.prefix { !$0.isWhitespace && $0 != ":" }
        return first.first == "M" && first.dropFirst().allSatisfy(\.isNumber) && p.need.count > first.count ? "method right" : ""
    }

    /// What a mark says to VoiceOver. A line that couldn't be read never says a mark was lost.
    public static func says(_ p: Point) -> String {
        let words = beside(p)
        if p.unsure { return words }
        return p.right ? (words.isEmpty ? "Right" : "Right, " + words) : lostWords(p.lost) + ": " + words
    }

    /// One point's mark on the board, in board units: beside its line, with what is ringed: the wrong pieces of the line, else all of it
    /// (the line's first lost mark carries its rings).
    public struct Spot: Equatable, Sendable {
        public var point: Int
        public var box: CGRect
        public var rings: [CGRect]
        public init(point: Int, box: CGRect, rings: [CGRect] = []) { self.point = point; self.box = box; self.rings = rings }
    }

    /// Where the marks go. `line` is a written line's box now (nil when its ink is gone: that mark is only in the list), `piece` the box of
    /// a point's own strokes (nil when it names none, or they are gone: then the whole line is ringed, as on the laptop), `ink` every box
    /// that may not be covered, `size` how big a point's mark is, `right` the page's edge. A mark stands right of its line, past
    /// whatever is written there; when that would leave the page it goes under the line if that is free; else past the edge, never on ink.
    public static func spots(_ points: [Point], line: (Int) -> CGRect?, piece: (Point) -> CGRect? = { _ in nil }, ink: [CGRect], right: CGFloat, gap: CGFloat = 14, size: (Int) -> CGSize) -> [Spot] {
        var out: [Spot] = []
        var ringed: Set<Int> = []
        let lines: [(at: Int, n: Int, box: CGRect)] = points.enumerated().compactMap { i, p in p.line.flatMap { n in line(n).map { (i, n, $0) } } }
        // a ring is a mark too: no words on top of one
        var rings: [Int: [CGRect]] = [:]
        for l in lines where points[l.at].ringed && rings[l.n] == nil {
            let pieces: [CGRect?] = lines.filter { $0.n == l.n && points[$0.at].ringed }.map { piece(points[$0.at]) }
            var round: [CGRect] = []
            for p in pieces.contains(where: { $0 == nil }) ? [l.box] : pieces.compactMap({ $0 }) where !round.contains(p) { round.append(p) }
            rings[l.n] = round.map { $0.insetBy(dx: -8, dy: -6) }
        }
        let solid: [CGRect] = ink + rings.values.flatMap { $0 }
        for l in lines {
            let want = size(l.at)
            let others: [CGRect] = solid + out.map(\.box)
            func free(_ r: CGRect) -> Bool { !others.contains { $0.intersects(r) } }
            var r = CGRect(x: l.box.maxX + gap, y: l.box.midY - want.height / 2, width: want.width, height: want.height)
            while let block = others.filter({ $0.intersects(r) }).map(\.maxX).max() { r.origin.x = Swift.max(block + gap, r.minX + 1) }
            if r.maxX > right {
                let under = CGRect(x: Swift.max(l.box.minX, Swift.min(l.box.maxX, right) - want.width), y: l.box.maxY + 8, width: want.width, height: want.height)
                if under.maxX <= Swift.max(right, l.box.minX + want.width), free(under) { r = under }
            }
            // one ring a line, however many marks it lost
            let round: [CGRect] = points[l.at].ringed && ringed.insert(l.n).inserted ? rings[l.n] ?? [] : []
            out.append(Spot(point: l.at, box: r, rings: round))
        }
        return out
    }

    /// Where the board goes so that `answer` (the writing and its notes, board units) comes out from under the panel. `from`: the board's
    /// point at the screen's top left, `room`: the part of the screen the panel leaves, in points. Nil when it is clear of the panel
    /// already. Too wide for the room: a little smaller, at most to 0.6 of the zoom.
    public static func reveal(_ answer: CGRect, from: CGPoint, zoom z: CGFloat, room: CGRect) -> (zoom: CGFloat, from: CGPoint)? {
        let wide = (answer.maxX - from.x) * z > room.maxX, low = (answer.maxY - from.y) * z > room.maxY
        // (the iPad's sidebar lies over the board's left)
        let under = room.minX > 0 && (answer.minX - from.x) * z < room.minX
        guard wide || low || under else { return nil }
        let fit = Swift.min(z, Swift.max(z * 0.6, (room.width - 40) / Swift.max(1, answer.width)))
        var to = from
        if fit < z { to.x = answer.minX - (room.minX + 20) / fit } else if under { to.x = answer.minX - (room.minX + 24) / z } else if wide {
            to.x = Swift.max(from.x, Swift.min(answer.maxX - room.maxX / z, answer.minX - (room.minX + 24) / z))
        }
        // its top stays in sight: smaller, it would slide up under the bar
        let seen = (answer.minY - from.y) * z >= room.minY
        if (answer.maxY - from.y) * fit > room.maxY { to.y = answer.maxY - room.maxY / fit }
        if seen || to.y != from.y { to.y = Swift.min(to.y, answer.minY - (room.minY + 24) / fit) }
        return (fit, to)
    }

    // MARK: words to Claude

    /// Ask why: the chat's first message, with the marked answer in front of it.
    public static func askWhy(_ r: Record) -> String {
        var s = "Explain my marked answer"
        if let p = r.paper, let q = r.q { s += " to \(QuestionName.of(q)) in \(p)" } else if !r.title.isEmpty { s += " to \u{201C}\(r.title)\u{201D}" }
        s += ". I got \(marks(r.got)) of \(marks(r.of))."
        for p in r.points where !p.right {
            s += "\nLost: \(p.need)." + (p.said.isEmpty ? "" : " I wrote: \(p.said).") + (p.why.isEmpty ? "" : " The marking says: \(p.why)")
        }
        if !r.answer.isEmpty { s += "\nMy whole answer:\n\(r.answer)" }
        return s + "\nTell me why each mark was lost in simple words, then how to see it next time."
    }
}

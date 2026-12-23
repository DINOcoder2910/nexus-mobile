import Foundation

/// An opened recording as one line (Dec 23 2026; the laptop's desktop/src/screens/RecTrack.tsx, same answers): who spoke when, how
/// much was said, where each thing was heard, and which pins join because a finger couldn't tell them apart.
public enum RecordingTrack {
    /// a paragraph of the transcript: when it begins, its words, and its voice ("" when the transcript doesn't say)
    public struct Para: Equatable, Sendable {
        public var start: Double
        public var text: String
        public var who: String
        public init(start: Double, text: String, who: String = "") { self.start = start; self.text = text; self.who = who }
    }

    // MARK: where things were heard

    /// The words of a text a match counts: letters and digits, longer than three, small.
    static func words(_ s: String) -> Set<String> {
        var out: Set<String> = []
        var cur = String.UnicodeScalarView()
        func end() { let w = String(cur); if w.utf16.count > 3 { out.insert(w) }; cur = String.UnicodeScalarView() }
        for u in s.lowercased().unicodeScalars {
            switch u.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber, .letterNumber, .otherNumber: cur.append(u)
            default: end()
            }
        }
        end()
        return out
    }

    /// The transcript's words, read once: a long recording is asked about every decision and date in it.
    public struct Index: Sendable {
        let paras: [(start: Double, words: Set<String>)]
        public init(_ ps: [Para]) { paras = ps.map { ($0.start, RecordingTrack.words($0.text)) } }

        /// Where something written without a time (a decision) was heard: the paragraph sharing most of its words, or nil when none
        /// shares three and most of them. Never a guess.
        public func heardAt(_ text: String) -> Double? {
            let want = RecordingTrack.words(text)
            guard want.count >= 3 else { return nil }
            var best: Double?, most = 0
            for p in paras {
                let n = want.reduce(0) { $0 + (p.words.contains($1) ? 1 : 0) }
                if n > most { most = n; best = p.start }
            }
            return most >= 3 && Double(most) >= Double(want.count) * 0.6 ? best : nil
        }
    }

    /// The recording's length: as recorded (whole seconds), or as far as anything in it reaches.
    public static func length(_ duration: Double, _ ps: [Para], marks: [Double] = []) -> Double {
        ([1, duration.rounded(.down)] + (ps.last.map { [$0.start + 1] } ?? []) + marks).max() ?? 1
    }

    /// The paragraph being said at a time (the last one begun, a second's grace), or nil before the first.
    public static func said(at t: Double, starts: [Double]) -> Int? {
        var lo = 0, hi = starts.count
        while lo < hi { let mid = (lo + hi) / 2; if starts[mid] <= t + 1 { lo = mid + 1 } else { hi = mid } }
        return lo == 0 ? nil : lo - 1
    }

    // MARK: voices

    public struct Voice: Equatable, Sendable {
        public var who: String
        public var percent: Int
        /// a workstream colour's name, "faint" past the five, or nil for the one who talks most (the subject's own colour)
        public var tint: String?
        public init(who: String, percent: Int, tint: String?) { self.who = who; self.percent = percent; self.tint = tint }
    }
    static let tints = ["amber", "violet", "teal", "rose", "olive"]

    /// Each voice's share of the words, most first; the one who talks most has the subject's colour (`subject`: its colour's name).
    public static func voices(_ ps: [Para], subject: String?) -> [Voice] {
        var order: [String] = [], by: [String: Int] = [:]
        for p in ps where !p.who.isEmpty {
            if by[p.who] == nil { order.append(p.who) }
            by[p.who, default: 0] += p.text.split(whereSeparator: \.isWhitespace).count
        }
        let total = max(1, by.values.reduce(0, +))
        let rest = tints.filter { $0 != subject }
        let sorted = order.enumerated().sorted { a, b in
            let x = by[a.element] ?? 0, y = by[b.element] ?? 0
            return x == y ? a.offset < b.offset : x > y
        }
        return sorted.enumerated().map { i, v in
            let share = Double((by[v.element] ?? 0) * 100) / Double(total)
            return Voice(who: v.element, percent: Int((share + 0.5).rounded(.down)), tint: i == 0 ? nil : i <= rest.count ? rest[i - 1] : "faint")
        }
    }

    // MARK: the bars

    /// One slice of the recording: whose voice (nil: nothing said yet), and how much was said in it (0 to 1).
    public struct Bar: Equatable, Sendable {
        public var who: String?
        public var height: Double
        public init(who: String?, height: Double) { self.who = who; self.height = height }
    }

    public static func bars(_ ps: [Para], total: Double, count: Int = 150) -> [Bar] {
        guard count > 0, total > 0 else { return [] }
        var who = [String?](repeating: nil, count: count), n = [Int](repeating: 0, count: count)
        func at(_ t: Double) -> Int { max(0, min(count - 1, Int((t / total * Double(count)).rounded(.down)))) }
        for (i, p) in ps.enumerated() {
            let end = max(p.start + 1, i + 1 < ps.count ? ps[i + 1].start : total)
            let first = at(p.start), last = at(end - 0.01)
            if first <= last { for b in first...last where who[b] == nil || b > first { who[b] = p.who } }
            let words = p.text.split(whereSeparator: \.isWhitespace)
            for (k, w) in words.enumerated() { n[at(p.start + (end - p.start) * Double(k) / Double(words.count))] += w.utf16.count }
        }
        let said = n.filter { $0 > 0 }.sorted()
        let top = said.isEmpty ? 1 : said[Int(Double(said.count) * 0.9)]
        return (0..<count).map { Bar(who: who[$0], height: who[$0] == nil ? 0 : 0.22 + 0.78 * min(1, Double(n[$0]) / Double(top)).squareRoot()) }
    }

    // MARK: pins

    public enum MarkKind: String, Sendable { case task, wait, decision, date, moment, picture }

    /// Something pinned on the line where it was heard.
    public struct Mark: Equatable, Identifiable, Sendable {
        public var id: String
        public var kind: MarkKind
        public var at: Double
        /// what it is ("Task", "Ms Rivera promised", "Lost me")
        public var label: String
        public var text: String
        /// a moment's kind (important, lost …), for its own sign
        public var moment: String?
        public var picture: String?
        public init(id: String, kind: MarkKind, at: Double, label: String, text: String, moment: String? = nil, picture: String? = nil) {
            self.id = id; self.kind = kind; self.at = at; self.label = label; self.text = text; self.moment = moment; self.picture = picture
        }
    }

    /// Pins under one finger: where they sit across the line, and what they are, in the order they were heard.
    public struct Pin: Equatable, Identifiable, Sendable {
        public var id: String { marks.first?.id ?? "" }
        public var x: Double
        public var marks: [Mark]
        public init(x: Double, marks: [Mark]) { self.x = x; self.marks = marks }
    }

    /// The pins for a line `width` wide: each at its share of the width (whole inside its ends), one nearer than `size` to the pin
    /// before it joined into that one, so two pins never share a finger's width.
    public static func pins(_ marks: [Mark], total: Double, width: Double, size: Double = 44) -> [Pin] {
        guard total > 0, width > 0 else { return [] }
        let half = min(size, width) / 2
        var out: [Pin] = []
        for m in marks.enumerated().sorted(by: { $0.element.at == $1.element.at ? $0.offset < $1.offset : $0.element.at < $1.element.at }).map(\.element) {
            let x = max(half, min(width - half, m.at / total * width))
            if let last = out.last, x - last.x < size { out[out.count - 1].marks.append(m) } else { out.append(Pin(x: x, marks: [m])) }
        }
        return out
    }
}

import Foundation

/// Sit it: a paper done as in the exam on its board, as on the laptop (nexus desktop/src/board/sitting.tsx, backend bank.rs
/// `bankSit` / `bankScore` / `bankSitting`): a clock from the time on its cover, the markscheme shut until Finish, then Mark it
/// question by question into a score. The sitting and the marks live in the subject's `study/question-marks.yaml`, so the
/// laptop, the iPad and the connector see the same one.
public struct PaperSitting: Equatable {
    public struct Clock: Equatable {
        public var minutes: Int
        public var started: Double
        public var used: Double // seconds
        public var left: Double // seconds (below 0 once over)
        public var running: Bool
        public var done: Bool
        /// what names this sitting for "put the score away" (the laptop's `${started}:${used}`)
        public var key: String { "\(Int(started)):\(Int(used))" }
    }
    public struct Question: Equatable {
        public var q: String
        public var marks: Double?
        public var got: Double?
        public var of: Double?
        public var from: (page: Int, y: Double)
        public static func == (a: Question, b: Question) -> Bool {
            a.q == b.q && a.marks == b.marks && a.got == b.got && a.of == b.of && a.from.page == b.from.page && a.from.y == b.from.y
        }
    }
    public struct Unit: Equatable {
        public var title: String
        public var got: Double
        public var of: Double
    }

    public var clock: Clock?
    public var questions: [Question]
    public var marked: Int
    public var got: Double
    public var of: Double
    /// the units that lost the most marks first
    public var units: [Unit]

    /// `bankSitting`'s answer.
    public init?(_ v: JSONValue?) {
        guard let v, v["questions"]?.array != nil || v["sitting"] != nil else { return nil }
        if let s = v["sitting"], let m = s["minutes"]?.number {
            let done = s["done"].map { if case .null = $0 { return false } else { return true } } ?? false
            let started: Double = s["started"]?.number ?? 0
            let used: Double = s["used"]?.number ?? 0
            let whole: Double = m * 60
            let left: Double = s["left"]?.number ?? whole
            let running: Bool = s["running"]?.bool ?? false
            clock = Clock(minutes: Int(m), started: started, used: used, left: left, running: running, done: done)
        }
        var qs: [Question] = []
        for q in v["questions"]?.array ?? [] {
            guard let k = q["q"]?.string else { continue }
            let page: Double = q["from"]?["page"]?.number ?? 0
            let y: Double = q["from"]?["y"]?.number ?? 0
            qs.append(Question(q: k, marks: q["marks"]?.number, got: q["got"]?.number, of: q["of"]?.number, from: (Int(page), y)))
        }
        questions = qs
        marked = Int(v["marked"]?.number ?? 0)
        got = v["score"]?["got"]?.number ?? 0
        of = v["score"]?["of"]?.number ?? 0
        var us: [Unit] = []
        for u in v["units"]?.array ?? [] {
            let got: Double = u["got"]?.number ?? 0
            let of: Double = u["of"]?.number ?? 0
            us.append(Unit(title: u["title"]?.string ?? u["code"]?.string ?? "", got: got, of: of))
        }
        units = us
    }

    /// "3 / 5 · 60%"
    public var total: String {
        let pc = of > 0 ? " · \(Int((got / of * 100).rounded()))%" : ""
        return "\(Self.num(got)) / \(Self.num(of))\(pc)"
    }
    /// "Lost most: Redox (3), Rates (1)", nil when nothing was lost
    public var lostMost: String? {
        var parts: [String] = []
        for u in units where u.got < u.of && parts.count < 2 {
            let lost: Double = u.of - u.got
            parts.append("\(u.title) (\(Self.num(lost)))")
        }
        return parts.isEmpty ? nil : "Lost most: " + parts.joined(separator: ", ")
    }
    /// the first question not marked yet, else the first
    public var firstToMark: Int { questions.firstIndex { $0.got == nil } ?? 0 }

    public static func num(_ d: Double) -> String { d == d.rounded() ? String(Int(d)) : String(format: "%.1f", d) }

    /// 5025 -> "1:23:45", 300 -> "5:00" (the clock)
    public static func hms(_ secs: Double) -> String {
        let s = max(0, Int(secs.rounded(.down)))
        let h = s / 3600, m = (s % 3600) / 60, r = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, r) : String(format: "%d:%02d", m, r)
    }
    /// 84 min -> "1h 24m", 45 -> "45m"
    public static func hm(_ secs: Double) -> String {
        let m = Int((secs / 60).rounded())
        return m >= 60 ? "\(m / 60)h" + (m % 60 > 0 ? " \(m % 60)m" : "") : "\(m)m"
    }

    /// The marks typed in Mark it: (got, of), nil got to take the mark back; nil when they don't make sense.
    public static func typed(got: String, of: String) -> (got: Double?, of: Double?)? {
        let g = got.trimmingCharacters(in: .whitespaces), o = of.trimmingCharacters(in: .whitespaces)
        if g.isEmpty { return (nil, nil) }
        guard let gv = Double(g.replacingOccurrences(of: ",", with: ".")), let ov = Double(o.replacingOccurrences(of: ",", with: ".")),
              ov > 0, gv >= 0 else { return nil }
        return (gv, ov)
    }

    /// Where a place on the paper (its page, how far down it 0 to 1) is on the board: the piece of that page holding it (the
    /// inverse of MarkschemeAt.spot; the laptop's `showQuestion`).
    public static func boardPoint(_ segments: [BoardFiles.PdfSegment], page: Int, y: Double) -> (x: Double, y: Double)? {
        let on = segments.filter { $0.page == page }
        guard let s = on.first(where: { y >= $0.top && y <= $0.bottom }) ?? on.first else { return nil }
        return (s.x, s.y + (y - s.top) / max(1e-6, s.bottom - s.top) * s.h)
    }

    /// A question's answer in the markscheme, from `sheetMap`'s answer (its `paper` row with the same key).
    public static func answer(_ map: JSONValue?, q: String) -> MarkschemeAt.Answer? {
        guard let map, let path = map["ms"]?["path"]?.string,
              let row = map["paper"]?.array?.first(where: { $0["q"]?.string == q }),
              let m = row["ms"], let p = m["page"]?.number, let y = m["y"]?.number else { return nil }
        return MarkschemeAt.Answer(path: path, page: Int(p), y: y, q: m["q"]?.string ?? q)
    }
}

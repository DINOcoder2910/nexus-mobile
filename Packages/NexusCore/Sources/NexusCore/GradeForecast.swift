import Foundation

/// The grade forecast per class subject, as the laptop's backend answers it (nexus desktop/backend/src/forecast.rs
/// `gradeForecast`): where it is heading on the IB 1 to 7 scale from Schoology, paper marks and unit mastery, and the unit that
/// would move it most. Read for the Exams page; the words are the laptop's Forecast.tsx.
public enum GradeForecast {
    public struct Part: Equatable {
        /// schoology, papers or mastery
        public var kind: String
        public var pct: Double
        public var note: String
        public init(kind: String, pct: Double, note: String = "") { self.kind = kind; self.pct = pct; self.note = note }
    }

    public struct Move: Equatable {
        public var code: String
        public var title: String
        public var why: String
        /// where to start on it ("3 questions on R2.2", "Learn: Rates")
        public var start: String
        public init(code: String, title: String, why: String = "", start: String = "") { self.code = code; self.title = title; self.why = why; self.start = start }
    }

    public struct Row: Identifiable, Equatable {
        public var id: String
        public var name: String
        public var grade: Int?
        public var low: Int?
        public var high: Int?
        public var pct: Double?
        public var sure: Bool
        public var parts: [Part]
        public var nextGrade: Int?
        public var nextBy: Double?
        public var move: Move?
        public init(id: String, name: String, grade: Int? = nil, low: Int? = nil, high: Int? = nil, pct: Double? = nil, sure: Bool = false,
                    parts: [Part] = [], nextGrade: Int? = nil, nextBy: Double? = nil, move: Move? = nil) {
            self.id = id; self.name = name; self.grade = grade; self.low = low; self.high = high; self.pct = pct; self.sure = sure
            self.parts = parts; self.nextGrade = nextGrade; self.nextBy = nextBy; self.move = move
        }
    }

    private static func int(_ v: JSONValue?) -> Int? {
        guard let d = v?.number, d.isFinite else { return nil }
        return Int(d)
    }

    /// What `gradeForecast` answered, every class subject in its order.
    public static func read(_ v: JSONValue) -> [Row] {
        var out: [Row] = []
        for s in v["subjects"]?.array ?? [] {
            guard let id = s["id"]?.string else { continue }
            var parts: [Part] = []
            for p in s["parts"]?.array ?? [] {
                guard let k = p["kind"]?.string, let pct = p["pct"]?.number else { continue }
                parts.append(Part(kind: k, pct: pct, note: p["note"]?.string ?? ""))
            }
            var move: Move? = nil
            if let m = s["move"], let code = m["code"]?.string {
                move = Move(code: code, title: m["title"]?.string ?? "", why: m["why"]?.string ?? "", start: m["start"]?["label"]?.string ?? "")
            }
            out.append(Row(id: id, name: s["name"]?.string ?? id, grade: int(s["grade"]), low: int(s["low"]), high: int(s["high"]),
                           pct: s["pct"]?.number, sure: s["sure"]?.bool == true, parts: parts,
                           nextGrade: int(s["next"]?["grade"]), nextBy: s["next"]?["by"]?.number, move: move))
        }
        return out
    }

    /// The forecast's range: "5 to 6", or the grade alone when it is sure of one.
    public static func range(_ r: Row) -> String {
        if let l = r.low, let h = r.high, l != h { return "\(l) to \(h)" }
        return r.grade.map { "\($0)" } ?? ""
    }

    /// The short line a subject's Cram shows (the laptop's Forecast.tsx `likelyLine`): "Likely 6 (5 to 6)", "Likely 7"; nil with no
    /// grade.
    public static func likelyLine(_ r: Row) -> String? {
        guard let g = r.grade else { return nil }
        let span: String = range(r)
        return span == "\(g)" ? "Likely \(g)" : "Likely \(g) (\(span))"
    }

    /// "Schoology 72% · Papers 64% · Mastery 58%"
    public static func partsLine(_ r: Row) -> String {
        var bits: [String] = []
        for p in r.parts {
            let word: String
            switch p.kind {
            case "schoology": word = "Schoology"
            case "papers": word = "Papers"
            case "mastery": word = "Mastery"
            default: word = p.kind.capitalized
            }
            bits.append("\(word) \(Int(p.pct.rounded()))%")
        }
        return bits.joined(separator: " · ")
    }

    /// "0.5 points below a 7", or nil at the top.
    public static func nextLine(_ r: Row) -> String? {
        guard let g = r.nextGrade, let by = r.nextBy else { return nil }
        return "\(JSONValue.format(by)) point\(by == 1 ? "" : "s") below a \(g)"
    }

    /// "No marks kept yet for Physics, Spanish.", or nil when every subject has a forecast.
    public static func noneLine(_ rows: [Row]) -> String? {
        var names: [String] = []
        for r in rows where r.grade == nil { names.append(r.name.split(separator: " ").first.map(String.init) ?? r.name) }
        return names.isEmpty ? nil : "No marks kept yet for \(names.joined(separator: ", "))."
    }
}

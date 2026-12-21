import Foundation

/// The question bank's Practise and its practice sets, as the laptop's backend answers them (nexus desktop/backend/src/banksets.rs:
/// `bankPractise`, `bankSetMake`, `bankSet`, `bankSetScore`), and what the screens work out from them (the laptop's Practise.tsx and
/// PracticeSet.tsx): what fits as you pick, how each unit stands, the quick starts, exam pace, how a set went.
public enum PracticeSets {
    /// The sets of a subject, one line each (the marks themselves stay in the bank's question-marks.yaml).
    public static let file = "study/sets.yaml"

    /// How a whole question stands: in full, lost marks, to review, written on but not marked, not tried.
    public enum Standing: String, CaseIterable, Sendable {
        case right, wrong, later, started
        case fresh = "new"
        public var words: String {
            switch self {
            case .right: return "right"
            case .wrong: return "lost marks"
            case .later: return "to review"
            case .started: return "started"
            case .fresh: return "not tried"
            }
        }
    }

    /// A whole question in a few letters: its units' places in the list, its kind's, how it stands, its marks and difficulty.
    public struct Lite: Equatable, Sendable {
        public var units: [Int]
        public var kind: Int?
        public var standing: Standing
        public var marks: Int
        public var difficulty: Double
    }

    public struct Unit: Equatable, Sendable {
        public var code: String
        public var title: String
        public init(code: String, title: String) { self.code = code; self.title = title }
    }

    public struct Kind: Equatable, Sendable {
        public var key: String
        public var label: String
    }

    /// A set in the lists: how far it is and what it got.
    public struct Line: Identifiable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var made: String
        public var ended: String?
        public var count: Int
        public var marked: Int
        public var got: Double
        public var of: Double
        public var going: Bool { ended == nil && marked < count }
    }

    public struct Day: Equatable, Sendable {
        public var day: String
        public var n: Int
        public var got: Double
        public var of: Double
    }

    /// The Practise tab (`bankPractise`).
    public struct Home: Equatable, Sendable {
        public var today: String
        public var units: [Unit]
        public var themes: [Unit]
        public var kinds: [Kind]
        public var pool: [Lite]
        public var due: Int
        public var days: [Day]
        public var sets: [Line]

        public init(_ v: JSONValue) {
            today = v["today"]?.string ?? ""
            units = PracticeSets.units(v["units"])
            themes = PracticeSets.units(v["themes"])
            var ks: [Kind] = []
            for k in v["kinds"]?.array ?? [] {
                let key: String = k["kind"]?.string ?? ""
                ks.append(Kind(key: key, label: k["label"]?.string ?? key))
            }
            kinds = ks
            var qs: [Lite] = []
            for q in v["pool"]?.array ?? [] {
                var us: [Int] = []
                for u in q["u"]?.array ?? [] { if let n = u.number { us.append(Int(n)) } }
                qs.append(Lite(units: us, kind: q["k"]?.number.map { Int($0) }, standing: Standing(rawValue: q["s"]?.string ?? "") ?? .fresh,
                               marks: Int(q["m"]?.number ?? 1), difficulty: q["d"]?.number ?? 0))
            }
            pool = qs
            due = Int(v["due"]?.number ?? 0)
            var ds: [Day] = []
            for d in v["days"]?.array ?? [] {
                ds.append(Day(day: d["day"]?.string ?? "", n: Int(d["n"]?.number ?? 0), got: d["got"]?.number ?? 0, of: d["of"]?.number ?? 0))
            }
            days = ds
            var ls: [Line] = []
            for s in v["sets"]?.array ?? [] { ls.append(PracticeSets.line(s)) }
            sets = ls
        }

        /// the sets not finished, to carry on with (the last two), and the last ones with marks in them
        public var going: [Line] { Array(sets.filter(\.going).prefix(2)) }
        public var past: [Line] {
            let now = Set(going.map(\.id))
            return Array(sets.filter { $0.marked > 0 && !now.contains($0.id) }.prefix(6))
        }
        /// the questions marked, right or not
        public var tried: Int { pool.filter { $0.standing == .right || $0.standing == .wrong }.count }
    }

    static func units(_ v: JSONValue?) -> [Unit] {
        var out: [Unit] = []
        for u in v?.array ?? [] { out.append(Unit(code: u["code"]?.string ?? "", title: u["title"]?.string ?? "")) }
        return out
    }

    static func line(_ s: JSONValue) -> Line {
        Line(id: s["id"]?.string ?? "", title: s["title"]?.string ?? "", made: s["made"]?.string ?? "", ended: s["ended"]?.string,
             count: Int(s["n"]?.number ?? 0), marked: Int(s["marked"]?.number ?? 0), got: s["got"]?.number ?? 0, of: s["of"]?.number ?? 0)
    }

    // MARK: what to practise

    public enum Pick: String, CaseIterable, Sendable {
        case fresh = "new"
        case mistakes, any
    }

    public enum Level: String, CaseIterable, Sendable {
        case any = ""
        case easy, medium, hard
        /// as banksets.rs `level`
        public static func of(_ d: Double) -> Level { d < 3.5 ? .easy : d < 6.5 ? .medium : .hard }
    }

    /// What is asked for: how many, which ones, how hard, and the units and kinds ticked (none: all of them).
    public struct Ask: Equatable, Sendable {
        public var n = 10
        public var pick: Pick = .fresh
        public var level: Level = .any
        public var units: [String] = []
        public var kinds: [String] = []
        /// a name of its own ("Due mistakes"); empty: named after its units
        public var title = ""
        public init(n: Int = 10, pick: Pick = .fresh, level: Level = .any, units: [String] = [], kinds: [String] = [], title: String = "") {
            self.n = n; self.pick = pick; self.level = level; self.units = units; self.kinds = kinds; self.title = title
        }

        /// what `bankSetMake` takes
        public var args: [(String, JSONValue)] {
            var a: [(String, JSONValue)] = [("n", .number(Double(n))), ("pick", .string(pick.rawValue))]
            if level != .any { a.append(("level", .string(level.rawValue))) }
            if !units.isEmpty { a.append(("units", .array(units.map { .string($0) }))) }
            if !kinds.isEmpty { a.append(("kinds", .array(kinds.map { .string($0) }))) }
            if !title.isEmpty { a.append(("title", .string(title))) }
            return a
        }
    }

    /// The questions that fit what is asked for.
    public static func fit(_ h: Home, _ a: Ask) -> [Lite] {
        var us = Set<Int>(), ks = Set<Int>()
        for (i, u) in h.units.enumerated() where a.units.contains(u.code) { us.insert(i) }
        for (i, k) in h.kinds.enumerated() where a.kinds.contains(k.key) { ks.insert(i) }
        return h.pool.filter { q in
            if !a.units.isEmpty && !q.units.contains(where: { us.contains($0) }) { return false }
            if !a.kinds.isEmpty && !(q.kind.map { ks.contains($0) } ?? false) { return false }
            if a.level != .any && Level.of(q.difficulty) != a.level { return false }
            switch a.pick {
            case .any: return true
            case .fresh: return q.standing == .fresh
            case .mistakes: return q.standing == .wrong || q.standing == .later
            }
        }
    }

    /// Exam pace: about 1.2 minutes a mark, whole minutes (the laptop's paceMin).
    public static func pace(_ marks: Int) -> Int { Int((Double(marks) * 1.2).rounded(.up)) }

    /// About how long `n` of these take at exam pace, in minutes.
    public static func minutes(_ fit: [Lite], _ n: Int) -> Int {
        guard !fit.isEmpty, n > 0 else { return 0 }
        var t = 0
        for q in fit { t += pace(q.marks) }
        let each: Double = Double(t) / Double(fit.count)
        return max(1, Int((each * Double(n)).rounded()))
    }

    // MARK: how each unit stands

    public struct UnitRow: Equatable, Identifiable, Sendable {
        public var code: String
        public var title: String
        public var counts: [Standing: Int]
        public var n: Int
        public var id: String { code }
        public func count(_ s: Standing) -> Int { counts[s] ?? 0 }
        public var tried: Int { count(.right) + count(.wrong) }
        public var lost: Double { Double(count(.wrong)) / Double(max(1, tried)) }
        /// "3 right, 1 lost marks, 6 not tried"
        public var words: String {
            Standing.allCases.filter { count($0) > 0 }.map { "\(count($0)) \($0.words)" }.joined(separator: ", ")
        }
    }

    /// The units that have questions, each question counted under its first unit.
    public static func unitRows(_ h: Home) -> [UnitRow] {
        var rows: [UnitRow] = h.units.map { UnitRow(code: $0.code, title: $0.title, counts: [:], n: 0) }
        for q in h.pool {
            guard let i = q.units.first, rows.indices.contains(i) else { continue }
            rows[i].n += 1
            rows[i].counts[q.standing, default: 0] += 1
        }
        return rows.filter { $0.n > 0 }
    }

    public struct Theme: Equatable, Identifiable, Sendable {
        public var code: String
        public var title: String
        public var units: [UnitRow]
        public var id: String { code + "|" + title }
        public var n: Int { units.reduce(0) { $0 + $1.n } }
        public var name: String { [code, title].filter { !$0.isEmpty }.joined(separator: " ") }
    }

    /// The units under the syllabus' themes (one list when the subject has none), what is under no theme last.
    public static func themes(_ h: Home) -> [Theme] {
        let rows = unitRows(h)
        let heads: [Unit] = h.themes.isEmpty ? [Unit(code: "", title: "Units")] : h.themes
        var out: [Theme] = []
        var seen = Set<String>()
        for t in heads {
            let mine = rows.filter { !seen.contains($0.code) && (t.code.isEmpty || $0.code.hasPrefix(t.code)) }
            guard !mine.isEmpty else { continue }
            for u in mine { seen.insert(u.code) }
            out.append(Theme(code: t.code, title: t.title, units: mine))
        }
        let rest = rows.filter { !seen.contains($0.code) }
        if !rest.isEmpty { out.append(Theme(code: "", title: "Other", units: rest)) }
        return out
    }

    /// The units that lose the most marks, three at most.
    public static func weakest(_ rows: [UnitRow]) -> [UnitRow] {
        let bad = rows.filter { $0.count(.wrong) > 0 }.sorted { a, b in
            a.lost != b.lost ? a.lost > b.lost : a.count(.wrong) > b.count(.wrong)
        }
        return Array(bad.prefix(3))
    }

    /// One press to a set: due mistakes, the weakest units, multiple choice, data questions, a bit of each (four at most).
    public struct Quick: Identifiable, Equatable, Sendable {
        public var id: String
        public var icon: String
        public var title: String
        public var sub: String
        public var ask: Ask
    }

    public static func quick(_ h: Home) -> [Quick] {
        var out: [Quick] = []
        if h.due > 0 {
            out.append(Quick(id: "due", icon: "arrow.counterclockwise", title: "Due mistakes", sub: "\(h.due) to try again",
                             ask: Ask(n: min(20, h.due), pick: .mistakes, title: "Due mistakes")))
        }
        let weak = weakest(unitRows(h)).map(\.code)
        if !weak.isEmpty {
            out.append(Quick(id: "weak", icon: "flag", title: "Weakest units", sub: weak.joined(separator: ", "),
                             ask: Ask(n: 10, pick: .any, units: weak, title: "Weakest units")))
        }
        func fresh(_ word: String) -> (Kind, Int)? {
            guard let i = h.kinds.firstIndex(where: { $0.label.range(of: word, options: .caseInsensitive) != nil }) else { return nil }
            return (h.kinds[i], h.pool.filter { $0.kind == i && $0.standing == .fresh }.count)
        }
        if let (k, n) = fresh("multiple choice"), n >= 5 {
            let m = min(10, n)
            out.append(Quick(id: "mcq", icon: "clock", title: "Multiple choice", sub: "\(m), about \(m * 2) min", ask: Ask(n: 10, kinds: [k.key], title: "Multiple choice")))
        }
        if let (k, n) = fresh("data"), n >= 1 {
            out.append(Quick(id: "data", icon: "chart.xyaxis.line", title: "Data questions", sub: "\(min(3, n)) with graphs",
                             ask: Ask(n: 3, kinds: [k.key], title: "Data questions")))
        }
        out.append(Quick(id: "mix", icon: "square.grid.2x2", title: "A bit of each", sub: "5 from 5 units", ask: Ask(n: 5, pick: .any, title: "A bit of each")))
        return Array(out.prefix(4))
    }

    public static func percent(_ got: Double, _ of: Double) -> Int { of > 0 ? Int((got / of * 100).rounded()) : 0 }
    /// "3" or "2.5"
    public static func num(_ n: Double) -> String { n == n.rounded() ? String(Int(n)) : String(format: "%.1f", n) }
    /// "4:07"
    public static func clock(_ secs: Int) -> String { "\(secs / 60):" + String(format: "%02d", secs % 60) }
}

/// A practice set as it is worked through (`bankSet`).
public struct PracticeSet: Equatable, Sendable {
    public struct Spot: Equatable, Sendable {
        public var page: Int
        public var y: Double
        public init(page: Int, y: Double) { self.page = page; self.y = y }
        public init?(_ v: JSONValue?) {
            guard let v, let y = v["y"]?.number else { return nil }
            self.init(page: Int(v["page"]?.number ?? 0), y: y)
        }
    }

    /// How a part is marked in the bank now.
    public struct Part: Equatable, Sendable, Identifiable {
        public var q: String
        public var of: Double
        public var got: Double?
        public var why: String?
        public var id: String { q }
    }

    public enum State: String, Sendable {
        case open, right, some, wrong
        public var words: String {
            switch self {
            case .open: return "not marked yet"
            case .right: return "full marks"
            case .some: return "some marks"
            case .wrong: return "no marks"
            }
        }
    }

    /// One whole question: its parts together, where it is, and what it got in this set.
    public struct Item: Equatable, Sendable, Identifiable {
        public var n: Int
        public var paper: String
        public var key: String
        public var topics: [String]
        public var title: String
        public var type: String
        public var board: String?
        public var rects: [[Double]]
        public var from: Spot?
        public var to: Spot?
        public var strokes: Int
        public var parts: [Part]
        public var got: Double?
        public var of: Double?
        public var secs: Int?
        /// no longer in the bank
        public var gone: Bool
        public var id: Int { n }

        /// a multiple choice question: a letter to pick
        public var mcq: Bool { type == "mcq" && parts.count == 1 }
        public var marks: Int { Int(parts.reduce(0) { $0 + $1.of }) }
        public var marked: Bool { got != nil }
        /// its number as the bank names it: its one part's, else the whole question's
        public var number: String { parts.count == 1 ? parts[0].q : key }
        public var state: State {
            guard let got, let of else { return .open }
            return got >= of ? .right : got > 0 ? .some : .wrong
        }
        /// the parts that lost marks
        public var lost: [Part] { marked ? parts.filter { p in p.got.map { $0 < p.of } ?? false } : [] }

        init(_ v: JSONValue) {
            n = Int(v["n"]?.number ?? 0)
            paper = v["paper"]?.string ?? ""
            key = v["key"]?.string ?? ""
            topics = v["topics"]?.array?.compactMap(\.string) ?? []
            title = v["title"]?.string ?? ""
            type = v["type"]?.string ?? ""
            board = v["place"]?["board"]?.string
            rects = v["place"]?["rects"]?.array?.map { $0.array?.compactMap(\.number) ?? [] } ?? []
            from = Spot(v["from"])
            to = Spot(v["to"])
            strokes = Int(v["strokes"]?.number ?? 0)
            let now: [JSONValue] = v["now"]?.array ?? []
            let marks: [JSONValue] = v["marks"]?.array ?? []
            var ps: [Part] = []
            for (i, q) in (v["parts"]?.array ?? []).enumerated() {
                guard let q = q.string else { continue }
                let row = now.first { $0["q"]?.string == q }
                let of: Double = marks.indices.contains(i) ? (marks[i].number ?? 1) : 1
                ps.append(Part(q: q, of: max(1, of), got: row?["got"]?.number, why: row?["why"]?.string))
            }
            parts = ps
            let res = v["res"]
            got = res?["got"]?.number
            of = res?["of"]?.number
            secs = res?["secs"]?.number.map { Int($0) }
            gone = v["gone"]?.bool ?? false
        }
    }

    public var title: String
    public var ended: Bool
    public var at: Int
    public var used: Int
    public var got: Double
    public var of: Double
    public var fromUnits: [String]
    public var items: [Item]
    public var units: [PracticeSets.Unit]

    public init(_ v: JSONValue) {
        title = v["title"]?.string ?? "Practice set"
        ended = v["ended"]?.string != nil
        at = Int(v["at"]?.number ?? 0)
        used = Int(v["used"]?.number ?? 0)
        got = v["got"]?.number ?? 0
        of = v["of"]?.number ?? 0
        fromUnits = v["from"]?["units"]?.array?.compactMap(\.string) ?? []
        items = v["items"]?.array?.map(Item.init) ?? []
        units = PracticeSets.units(v["units"])
    }

    public func unitTitle(_ code: String) -> String? { units.first { $0.code == code }?.title }
    public var left: Int { items.filter { !$0.marked }.count }

    // MARK: how it went

    public struct UnitScore: Equatable, Identifiable, Sendable {
        public var code: String
        public var title: String
        public var got: Double
        public var of: Double
        public var id: String { code }
    }

    /// Each unit's marks in this set, the weakest first.
    public var byUnit: [UnitScore] {
        var out: [UnitScore] = []
        for x in items {
            guard let g = x.got, let o = x.of else { continue }
            let code = x.topics.first ?? ""
            if let i = out.firstIndex(where: { $0.code == code }) {
                out[i].got += g
                out[i].of += o
            } else {
                out.append(UnitScore(code: code, title: unitTitle(code) ?? "No unit yet", got: g, of: o))
            }
        }
        return out.sorted { a, b in a.got / max(1, a.of) < b.got / max(1, b.of) }
    }

    /// The units to go on with: those that lost marks, three at most.
    public var weakest: [String] { Array(byUnit.filter { $0.got < $0.of && !$0.code.isEmpty }.prefix(3).map(\.code)) }

    /// "81% of the marks over 7 questions, in 9:12. Exam pace is 14:00, so you were 4:48 under."
    public var summary: String {
        let done = items.filter(\.marked)
        var s = "\(PracticeSets.percent(got, of))% of the marks over \(done.count) question\(done.count == 1 ? "" : "s")"
        var took = 0, pace = 0
        for x in done { if let t = x.secs, t > 0 { took += t; pace += PracticeSets.pace(x.marks) * 60 } }
        guard took > 0 else { return s + "." }
        let by = took <= pace ? "\(PracticeSets.clock(pace - took)) under" : "\(PracticeSets.clock(took - pace)) over"
        s += ", in \(PracticeSets.clock(took)). Exam pace is \(PracticeSets.clock(pace)), so you were \(by)."
        return s
    }

    /// Where a question's answer is in its markscheme: from its first part's to its last part's end; a multiple choice one's letter.
    public struct Answer: Equatable, Sendable {
        public var path: String
        public var from: Spot?
        public var to: Spot?
        public var letter: String?

        /// `first` and `last`: `bankQuestion`'s answers for the question's first and last part (`last` nil: it has one part)
        public init?(first: JSONValue?, last: JSONValue?) {
            guard let m = first?["markscheme"], let path = m["path"]?.string else { return nil }
            self.path = path
            let start: Spot? = m["page"]?.number.map { Spot(page: Int($0), y: m["y"]?.number ?? 0) }
            from = start
            to = Spot(m["to"])
            letter = first?["answer"]?.string
            guard let start, let e = last?["markscheme"], e["path"]?.string == path, let page = e["page"]?.number else { return }
            // the last part's end, when it is after the first part's start
            let ey: Double = e["y"]?.number ?? 0
            if Int(page) > start.page || (Int(page) == start.page && ey >= start.y) { to = Spot(e["to"]) }
        }
    }
}

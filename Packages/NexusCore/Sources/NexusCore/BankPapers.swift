import Foundation

/// The question bank's papers (Dec 28 2026, the laptop's study/paperfilter.ts and PapersTable.tsx): what a paper says of itself (its
/// unit, where he is with it, when he last practised it), and the papers as rows of the one table, page "bank-papers", with the
/// laptop's column ids and views, so a view saved on one device is on the other.
public enum BankPapers {
    public static let page = "bank-papers"

    /// A paper as its columns and filters ask, read once from the bank's answer (bank.rs `bankHome`'s papers).
    public struct Row: Identifiable, Equatable, Sendable {
        public let path: String, title: String, name: String
        public let unitCode: String?, unitLabel: String?
        public let markscheme: Bool, sorted: Bool, pinned: Bool, working: Bool, hidden: Bool, duplicate: Bool, printout: Bool
        public let questions: Int, done: Int, written: Int
        public let origin: [String], covers: [String]
        public let kind: String?, era: String?, level: String?, bookmark: String?, folder: String?
        /// the days it was last written on, last marked and added (nil: never, or not known)
        public let lastWritten: String?, lastMarked: String?, added: String?
        public var id: String { path }

        public init(_ v: JSONValue) {
            func some(_ k: String) -> String? { v[k]?.string.flatMap { $0.isEmpty ? nil : $0 } }
            func list(_ k: String) -> [String] { v[k]?.array?.compactMap(\.string) ?? [] }
            func count(_ k: String) -> Int { Int(v[k]?.number ?? 0) }
            func there(_ k: String) -> Bool { v[k].map { $0 != .null } ?? false }
            func day(_ k: String) -> String? { some(k).map { String($0.prefix(10)) } }
            path = v["path"]?.string ?? ""
            title = v["title"]?.string ?? ""
            name = v["name"]?.string ?? ""
            unitCode = v["unit"]?["code"]?.string
            unitLabel = v["unit"]?["label"]?.string ?? v["unit"]?.string
            markscheme = some("markscheme") != nil
            sorted = v["sorted"]?.bool ?? false
            pinned = there("pinned")
            working = v["working"]?.bool ?? there("pinned")
            hidden = v["facts"]?["hidden"]?.bool ?? false
            duplicate = there("duplicateOf")
            printout = v["printout"]?.bool ?? there("printout")
            questions = count("questions")
            done = count("done")
            written = count("written")
            origin = list("origin")
            covers = list("covers")
            kind = some("kind")
            era = some("era")
            level = some("level")
            bookmark = some("bookmark")
            folder = some("where")
            lastWritten = day("lastWritten")
            lastMarked = day("lastMarked")
            added = day("added")
        }

        /// how much of it is done, in percent; nil while it is not sorted
        public var share: Int? { sorted && questions > 0 ? Int((100 * Double(done) / Double(questions)).rounded()) : nil }
    }

    // MARK: what a paper says of itself

    public static let places: [(id: String, name: String)] = [("working", "Working on"), ("new", "Not started"), ("part", "Part done"), ("all", "All done")]

    /// a unit code and a code a paper covers are the same unit, or one is inside the other ("R3.2" and "R3.2.1")
    public static func sameUnit(_ u: String, _ c: String) -> Bool { c == u || c.hasPrefix(u + ".") || u.hasPrefix(c + ".") }
    /// pinned, or written on lately and not all done
    public static func isWorking(_ p: Row) -> Bool { p.working }
    /// nothing done or written yet, some of it, or every question marked Done
    public static func whereOf(_ p: Row) -> String {
        if p.questions > 0 && p.done >= p.questions { return "all" }
        return p.done > 0 || p.written > 0 ? "part" : "new"
    }
    /// the day a paper was last marked or written on, whichever is later; nil never
    public static func practisedOn(_ p: Row) -> String? { [p.lastMarked, p.lastWritten].compactMap { $0 }.max() }

    /// a day as the table says it: "Yesterday", "Thu 24 Dec"
    public static func dayWord(_ day: String, today: String) -> String {
        guard Days.isIso(day), Days.isIso(today) else { return day }
        switch Days.between(today, day) {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        default: return Days.label(day)
        }
    }
    /// the same for a day behind him: written on at one in the morning is the day he is still in (his day starts later than midnight)
    public static func lastWord(_ day: String, today: String) -> String { dayWord(min(day, today), today: today) }

    /// a theme's name without its number said twice: "Structure 1 · Models of the particulate nature of matter" beside "S1"
    public static func shortTheme(_ t: String) -> String {
        guard let r = t.range(of: #"^[A-Za-z]+ [0-9]+ *[·:.-] *"#, options: .regularExpression) else { return t }
        return String(t[r.upperBound...])
    }

    /// A subject's units in the syllabus' order, and their themes.
    public struct Syllabus {
        let units: [(code: String, title: String)]
        let themes: [(code: String, title: String)]
        public init(units: [(code: String, title: String)], themes: [(code: String, title: String)]) {
            self.units = units
            self.themes = themes
        }

        fileprivate func theme(_ code: String) -> String {
            guard let t = themes.first(where: { $0.code == code }), !t.title.isEmpty else { return "" }
            return t.code + " " + BankPapers.shortTheme(t.title)
        }
        fileprivate func at(_ code: String) -> Int? { units.firstIndex { code == $0.code || code.hasPrefix($0.code + ".") } }
    }

    /// What a paper is about, in words, and where that comes in the syllabus: its unit, the theme when all its units are in one
    /// ("R3 Mechanisms"), else "Several units".
    public static func unitOf(_ p: Row, _ s: Syllabus) -> (words: String, at: Double) {
        let codes = !p.covers.isEmpty ? p.covers : [p.unitCode].compactMap { $0 }.filter { !$0.isEmpty }
        let idx = Set(codes.compactMap(s.at)).sorted()
        if let first = idx.first {
            if idx.count == 1 {
                let u = s.units[first]
                return ((u.code + " " + u.title).trimmingCharacters(in: .whitespaces), Double(first))
            }
            let over = Set(idx.map { String(s.units[$0].code.split(separator: ".").first ?? "") })
            let one = over.count == 1 ? s.theme(over.first ?? "") : ""
            return one.isEmpty ? ("Several units", 9000) : (one, Double(first) - 0.5)
        }
        if codes.count > 1 { return ("Several units", 9000) }
        if let code = codes.first {
            let only = s.theme(code)
            if !only.isEmpty { return (only, Double(s.units.firstIndex { $0.code.hasPrefix(code + ".") } ?? -1) - 0.5) }
        }
        guard let label = p.unitLabel, !label.isEmpty else { return ("", 9999) }
        return (label, 9100)
    }

    /// The paper the table opens on (its first view: working on first, then practised last), before it is there to say so.
    public static func firstOf(_ papers: [Row]) -> Row? {
        func at(_ p: Row) -> String { (isWorking(p) ? "1" : "0") + (practisedOn(p) ?? "") }
        return papers.reduce(nil) { b, p in b.map { at(p) > at($0) } ?? true ? p : b }
    }

    // MARK: the table

    /// The columns. `origins` and `kinds` are where the papers are from and what they are, by key.
    public static func columns(_ rows: [Row], _ s: Syllabus, origins: [TableOption], kinds: [TableOption]) -> [DataColumn<Row>] {
        typealias C = DataColumn<Row>
        var words: [String: String] = [:], order: [String: Double] = [:]
        for p in rows {
            let u = unitOf(p, s)
            guard !u.words.isEmpty else { continue }
            words[p.path] = u.words
            order[u.words] = u.at
        }
        let units = order.sorted { ($0.value, $0.key) < ($1.value, $1.key) }.map { TableOption($0.key, $0.key) }
        let mine = rows.contains { isWorking($0) && !$0.hidden && !$0.duplicate }
        func number(_ n: Int?) -> TableValue { n.map { .number(Double($0)) } ?? .none }
        func said(_ n: Double) -> String { "\(Int(n.rounded()))%" }

        var done = C("done", "Done", .number, none: "Not sorted", width: 118, show: doneWords) { number($0.share) }
        done.say = said
        let shown: [C] = [
            C("title", "Paper", .text, width: 170) { .text($0.title) },
            C("unit", "Unit", .choice, options: units, none: "No unit yet", width: 164) { .text(words[$0.path]) },
            done,
            C("practised", "Practised", .date, none: "Never", width: 98) { .text(practisedOn($0)) },
        ]
        let facts: [C] = [
            C("questions", "Questions", .number, hide: true, width: 100) { number($0.sorted ? $0.questions : nil) },
            C("ms", "Markscheme", .yesno, hide: true, width: 110) { .bool($0.markscheme) },
            C("origin", "Where it's from", .many, options: origins, none: "Not known", hide: true, width: 150) { .many($0.origin) },
            C("kind", "What it is", .choice, options: kinds, none: "Not known", hide: true, width: 130) { .text($0.kind) },
            C("state", "Where you are", .choice, options: places.dropFirst().map { TableOption($0.id, $0.name) }, hide: true, width: 120) { .text(whereOf($0)) },
            C("added", "Added", .date, none: "Day added not known", hide: true, width: 100) { .text($0.added) },
        ]
        var share = C("share", "% done", .number, hide: true, width: 90) { number($0.share) }
        share.say = said
        let more: [C] = [
            C("level", "Level", .choice, none: "Not said", hide: true, width: 90) { .text($0.level) },
            C("era", "Syllabus", .choice, options: [TableOption("2025", "New (2025)"), TableOption("pre-2025", "Old (before 2025)")], none: "Not said", hide: true, width: 130) { .text($0.era) },
            C("folder", "Folder", .choice, hide: true, width: 160) { .text($0.printout ? $0.folder ?? "Notebooks" : "Practice sheets") },
            C("file", "File name", .text, hide: true, width: 180) { .text($0.name) },
            share,
            C("place", "Working on", .choice, options: [TableOption("working", "Working on"), TableOption("rest", mine ? "Other papers" : "Papers")], hide: true, width: 120) {
                .text(isWorking($0) ? "working" : "rest")
            },
        ]
        return shown + facts + more
    }

    /// "6/8", "Not sorted", "No questions"
    public static func doneWords(_ p: Row) -> String {
        guard p.sorted else { return "Not sorted" }
        return p.questions > 0 ? "\(p.done)/\(p.questions)" : "No questions"
    }

    public static let views: [(id: String, name: String, look: TableLook)] = {
        let latest = [TableSort("practised", desc: true)]
        return [
            ("papers", "Working on first", TableLook(sort: latest, group: [TableGroup("place")])),
            ("unit", "By unit", TableLook(sort: latest, group: [TableGroup("unit")])),
            ("source", "By source", TableLook(sort: latest, group: [TableGroup("origin")])),
            ("folder", "By folder", TableLook(sort: latest, group: [TableGroup("folder")])),
            ("added", "Recently added", TableLook(sort: [TableSort("added", desc: true)], group: [TableGroup("added", desc: true, by: "day")])),
        ]
    }()

    // MARK: its questions, at the side

    /// A question of the picked paper, as its side counts it.
    public struct Question: Equatable, Sendable {
        public let q: String, mark: String?
        /// a worked example: never in a set
        public let worked: Bool
        public let got: Double?, of: Double?
        public init(q: String, mark: String?, worked: Bool = false, got: Double? = nil, of: Double? = nil) {
            self.q = q; self.mark = mark; self.worked = worked; self.got = got; self.of = of
        }

        /// "10b" for its square: no part of the PDF, no "c" of a board's own
        public var short: String {
            var s = q.replacingOccurrences(of: #"^P[0-9]+ "#, with: "", options: .regularExpression)
            s = s.replacingOccurrences(of: #"^c([0-9]+)$"#, with: "$1", options: .regularExpression)
            return s.replacingOccurrences(of: #"^([0-9]+)([a-h])\("#, with: "$1$2 (", options: .regularExpression)
        }
        /// the whole question it is a part of
        var whole: String { q.range(of: #"^(P[0-9]+ )?[0-9]+"#, options: .regularExpression).map { String(q[$0]) } ?? q }
    }

    /// the most questions one set holds (banksets.rs MOST)
    public static let most = 60

    /// How a paper's questions stand: what its side says and its main button does.
    public struct Standing: Equatable, Sendable {
        public let all: Int, done: Int, left: Int
        /// the marks there are, in the legend's order (nil: not marked)
        public let marks: [String?]
        /// "9 of 10 marks on the 10 you scored"; nil when none was
        public let scored: String?
        /// "Practise the 4 left"; nil when there is nothing to practise
        public let practise: String?

        public init(_ qs: [Question]) {
            all = qs.count
            done = qs.filter { $0.mark == "done" }.count
            let rest = qs.filter { $0.mark != "done" && !$0.worked }
            left = rest.count
            marks = (["done", "hard", "review", nil] as [String?]).filter { m in qs.contains { $0.mark == m } }
            let marked = qs.filter { $0.got != nil && ($0.of ?? 0) > 0 }
            func sum(_ k: (Question) -> Double?) -> String { JSONValue.format((10 * marked.reduce(0) { $0 + (k($1) ?? 0) }).rounded() / 10) }
            scored = marked.isEmpty ? nil : "\(sum(\.got)) of \(sum(\.of)) marks on the \(marked.count) you scored"
            if qs.isEmpty {
                practise = nil
            } else if rest.isEmpty {
                practise = "Practise it again"
            } else if Set(rest.map(\.whole)).count > BankPapers.most {
                practise = "Practise the next \(BankPapers.most)"
            } else if rest.count == qs.count {
                practise = rest.count == 1 ? "Practise its question" : "Practise its \(rest.count) questions"
            } else {
                practise = "Practise the \(rest.count) left"
            }
        }
    }
}

/// What the bank's papers are filtered to (the laptop's PFilter): each list's choices joined by "|".
public struct PaperFilter: Equatable, Hashable, Sendable {
    public var find = "", origin = "", kind = "", unit = "", level = "", ms = "", era = ""
    /// Where you are: "working", "new", "part", "all" (BankPapers.whereOf)
    public var state = ""
    /// Added, Any / All per list and Match any, as BankFilter's
    public var added = "", addedFrom = "", addedTo = "", all = "", match = ""
    /// single papers and exam papers as the source, and the Or filters (as BankFilter's)
    public var src = "", or = "", not = ""

    public init(find: String = "") { self.find = find }

    public var any: Bool { !find.isEmpty || !setKeys.isEmpty }
    public var setKeys: [String] {
        let l: [(String, String)] = [("origin", origin + src), ("kind", kind), ("unit", unit), ("state", state), ("level", level), ("ms", ms), ("era", era), ("added", addedFrom + addedTo)]
        return l.filter { !$0.1.isEmpty }.map(\.0)
    }
    public var setCount: Int { setKeys.count }
    public var orKeys: String { match == "any" ? setKeys.joined(separator: "|") : or }

    static func has(_ list: String, _ k: String) -> Bool { list.split(separator: "|").contains { $0 == k } }

    /// `exam`: the papers whose questions carry an exam paper's tag ("t:…").
    public func keeps(_ p: BankPapers.Row, exam: [String: [String]] = [:]) -> Bool {
        let f = find.trimmingCharacters(in: .whitespaces).lowercased()
        if !f.isEmpty && !"\(p.title) \(p.folder ?? "") \(p.unitLabel ?? "")".lowercased().contains(f) { return false }
        // each list's choices joined by "|": a paper passes a list when it matches any of them (all of them on All), and the
        // filters set when it passes all of them (any one on Match any), as the laptop's `keepPaper`
        var got: [(String, Bool)] = []
        func list(_ k: String, _ v: String, _ ok: (String) -> Bool) {
            guard !v.isEmpty else { return }
            let picks = v.split(separator: "|").map(String.init)
            got.append((k, Self.has(all, k) ? picks.allSatisfy(ok) : picks.contains(where: ok)))
        }
        if src.isEmpty {
            list("origin", origin) { p.origin.contains($0) }
        } else {
            // the places picked or a single paper (p:) or exam paper (t:), any one
            let picks = origin.split(separator: "|").map { "o:\($0)" } + src.split(separator: "|").map(String.init)
            got.append(("origin", picks.contains { x in
                if x.hasPrefix("o:") { return p.origin.contains(String(x.dropFirst(2))) }
                if x.hasPrefix("p:") { return String(x.dropFirst(2)) == p.path }
                return x.hasPrefix("t:") && (exam[x]?.contains(p.path) ?? false)
            }))
        }
        list("kind", kind) { p.kind == $0 }
        list("unit", unit) { u in p.unitCode == u || p.covers.contains { BankPapers.sameUnit(u, $0) } }
        list("state", state) { $0 == "working" ? BankPapers.isWorking(p) : BankPapers.whereOf(p) == $0 }
        list("level", level) { (p.level ?? "").contains($0) }
        list("ms", ms) { $0 == "with" ? p.markscheme : !p.markscheme }
        list("era", era) { $0 == "unknown" ? p.era == nil : p.era == $0 }
        if !addedFrom.isEmpty || !addedTo.isEmpty {
            let a = p.added ?? ""
            got.append(("added", !a.isEmpty && (addedFrom.isEmpty || a >= addedFrom) && (addedTo.isEmpty || a <= addedTo)))
        }
        // a filter on Except keeps what it would have left out; every And filter must pass, and one of the Or ones (bank.rs `joined`)
        got = got.map { ($0.0, Self.has(not, $0.0) ? !$0.1 : $0.1) }
        let ors = orKeys
        let orGot = got.filter { Self.has(ors, $0.0) }
        return got.filter { !Self.has(ors, $0.0) }.allSatisfy(\.1) && (orGot.isEmpty || orGot.contains(where: \.1))
    }
}

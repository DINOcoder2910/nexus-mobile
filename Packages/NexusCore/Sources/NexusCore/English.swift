import Foundation

/// English A on the iPhone and iPad: the laptop's English study (nexus desktop/backend/src/english.rs and englishskills.rs; nexus
/// docs/guide.md "English") read from the same plain files in `<workstream>/study/english/`: the works (works.yaml), the quote bank
/// (quotes.yaml), the marked essays (essays/*.md, their marks in the front matter), and the skills: every piece of evidence
/// (feedback.yaml, from the laptop's marking and the teacher's feedback) and the focus (skills.yaml). The laptop's own rules read them, make
/// the Quotes deck for Memorise and work out a skill's standing (SharedRules.english); Swift's own are the screens': the bank's filter and
/// map. The focus is the one thing written. Writing and marking stay on the laptop.
public enum English {
    public static let dir = "study/english"
    public static let works = "study/english/works.yaml"
    public static let quotes = "study/english/quotes.yaml"
    public static let feedback = "study/english/feedback.yaml"
    public static let skillsFile = "study/english/skills.yaml"
    public static let essays = "study/english/essays"
    static let rules = SharedRules.english, facts = rules.ask("facts")
    /// the Quotes deck's id in review.yaml (english.rs DECK_ID)
    public static let deckId = facts.said("deckId")
    /// how many skills can be the focus at once (englishskills.rs FOCUS_MAX)
    public static let focusMax = facts.int("focusMax") ?? 3

    // MARK: the works

    public struct Work: Equatable, Sendable, Identifiable {
        public var id, title, author: String
        /// what the work's parts are called (Night, Chapter)
        public var parts: String
        public var themes, characters: [String]
    }

    public struct Home: Equatable, Sendable {
        public var course = "language and literature"
        public var level = "SL"
        public var works: [Work] = []
        public init() {}
        public var courseName: String {
            "English A" + (course == "language and literature" ? ": Language and Literature" : course == "literature" ? ": Literature" : "") + " " + level
        }
    }

    /// works.yaml (nil when it doesn't parse)
    public static func parseWorks(_ text: String) -> Home? {
        guard let v = try? rules.attempt("works", .object([("text", .string(text))])) else { return nil }
        var h = Home()
        h.course = v.said("course"); h.level = v.said("level")
        h.works = v.rows("works").map { w in
            Work(id: w.said("id"), title: w.said("title"), author: w.said("author"), parts: w.said("parts"), themes: w.saidAll("themes"), characters: w.saidAll("characters"))
        }
        return h
    }
    /// the things under a file's one key (`quotes:`); throws the laptop's words when the file doesn't parse
    static func list(_ text: String, _ key: String, _ file: String) throws -> [JSONValue] {
        try rules.attempt("list", .object([("text", .string(text)), ("key", .string(key)), ("file", .string(file))])).array ?? []
    }

    // MARK: the quote bank

    public struct Quote: Equatable, Sendable, Identifiable {
        public var id, work, text: String
        /// the Night or chapter ("Night 2")
        public var place: String
        public var page, speaker, note, cue: String
        public var themes, characters, techniques: [String]
        /// in the Quotes deck (the laptop's Learn it; on unless `learn: false`)
        public var learn: Bool
    }

    /// quotes.yaml's `quotes:` list. Throws a message in words when the file doesn't parse.
    public static func parseQuotes(_ text: String) throws -> [Quote] {
        try list(text, "quotes", "quotes.yaml").map { q in
            Quote(id: q.said("id").trimmed, work: q.said("work").trimmed, text: q.said("text").trimmed, place: q.said("where").trimmed, page: q.said("page").trimmed,
                  speaker: q.said("speaker").trimmed, note: q.said("note").trimmed, cue: q.said("cue").trimmed,
                  themes: q.saidAll("themes"), characters: q.saidAll("characters"), techniques: q.saidAll("techniques"), learn: q["learn"] != .bool(false))
        }
    }

    public struct Filter: Equatable, Sendable {
        public var work = "", theme = "", character = "", words = ""
        public init(work: String = "", theme: String = "", character: String = "", words: String = "") {
            self.work = work; self.theme = theme; self.character = character; self.words = words
        }
        public var isEmpty: Bool { work.isEmpty && theme.isEmpty && character.isEmpty && words.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// the quotes a filter keeps: its work, theme and character, and its words anywhere in the quote, its place, speaker, note or tags
    public static func filter(_ qs: [Quote], _ f: Filter) -> [Quote] {
        let w = f.words.trimmingCharacters(in: .whitespaces).lowercased()
        return qs.filter { q in
            (f.work.isEmpty || q.work == f.work) && (f.theme.isEmpty || q.themes.contains(f.theme)) && (f.character.isEmpty || q.characters.contains(f.character))
                && (w.isEmpty || ([q.text, q.place, q.speaker, q.note] + q.themes + q.characters + q.techniques).contains { $0.lowercased().contains(w) })
        }
    }

    /// the number in a place ("Night 3" → 3)
    public static func partNumber(_ place: String) -> Int? {
        guard let r = place.range(of: #"\d+"#, options: .regularExpression) else { return nil }
        return Int(place[r])
    }

    /// The map of a work: each theme and character (rows) by Night or chapter (columns, 1 to the last one a quote is in), the
    /// number of quotes in each square.
    public struct MapRow: Equatable, Sendable { public var name: String; public var character: Bool; public var counts: [Int] }
    public static func map(_ w: Work, _ qs: [Quote]) -> (columns: [String], rows: [MapRow]) {
        let mine = qs.filter { $0.work == w.id }
        let last = mine.compactMap { partNumber($0.place) }.max() ?? 0
        guard last > 0 else { return ([], []) }
        let columns = (1...last).map { "\(w.parts) \($0)" }
        func counts(_ keep: (Quote) -> Bool) -> [Int] {
            var c = Array(repeating: 0, count: last)
            for q in mine where keep(q) { if let n = partNumber(q.place), n >= 1, n <= last { c[n - 1] += 1 } }
            return c
        }
        let rows = w.themes.map { t in MapRow(name: t, character: false, counts: counts { $0.themes.contains(t) }) }
            + w.characters.map { ch in MapRow(name: ch, character: true, counts: counts { $0.characters.contains(ch) }) }
        return (columns, rows)
    }

    /// The Quotes deck in Memorise, as the laptop makes it (english.rs quote_deck_text): a card for each quote kept in it, the cue
    /// (or its work, part, speaker and themes) on the front and the words on the back. nil when no quote is in it.
    public static func deckText(_ qs: [Quote], works: [Work]) -> String? {
        let quotes = qs.map { q -> JSONValue in
            .object([("id", .string(q.id)), ("work", .string(q.work)), ("text", .string(q.text)), ("where", .string(q.place)), ("speaker", .string(q.speaker)),
                     ("note", .string(q.note)), ("cue", .string(q.cue)), ("themes", .texts(q.themes)), ("learn", .bool(q.learn))])
        }
        return rules.ask("quoteDeck", ["quotes": .array(quotes), "works": .array(works.map { .words(["id": $0.id, "title": $0.title]) })]).string
    }

    // MARK: the marked essays

    public struct Essay: Equatable, Sendable, Identifiable {
        public var path, task, written: String
        public var paper: Int
        public var words, minutes: Int?
        public var total, max: Double?
        public var body: String
        public var id: String { path }
        public var title: String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
    }

    public static func parseEssay(_ text: String, path: String) -> Essay? {
        let e = rules.ask("essay", ["text": .string(text)])
        guard e.object != nil else { return nil }
        return Essay(path: path, task: e.said("task"), written: e.said("written"), paper: e.int("paper") ?? 0, words: e.int("words"), minutes: e.int("minutes"),
                     total: e["total"]?.number, max: e["max"]?.number, body: e.said("body"))
    }

    // MARK: skills

    public struct Skill: Equatable, Sendable, Identifiable {
        public var id, name, criterion: String
        public var papers: [Int]
        public var what: String
        public var how: [String]
    }

    /// the laptop's skills (englishskills.rs ALL), in its order
    public static let skills: [Skill] = facts.rows("skills").map { k in
        Skill(id: k.said("id"), name: k.said("name"), criterion: k.said("criterion"), papers: k.rows("papers").compactMap { $0.number.map { Int($0) } }, what: k.said("what"), how: k.saidAll("how"))
    }
    public static let criteria: [(id: String, name: String)] = [("A", "Knowledge, understanding and interpretation"), ("B", "Analysis and evaluation"), ("C", "Focus and organisation"), ("D", "Language")]
    public static func skill(_ id: String) -> Skill? { skills.first { $0.id == id } }

    /// a piece of evidence about a skill (feedback.yaml)
    public struct Evidence: Equatable, Sendable {
        public var skill, kind, quote, note, source, piece, date: String
        public var strong: Bool { kind == "strength" }
        public var teacher: Bool { source == "teacher" }
        public init(skill: String, kind: String, quote: String = "", note: String = "", source: String = "claude", piece: String = "", date: String = "") {
            self.skill = skill; self.kind = kind; self.quote = quote; self.note = note; self.source = source; self.piece = piece; self.date = date
        }
    }

    /// feedback.yaml's `items:`, oldest first. Throws a message in words when the file doesn't parse.
    public static func parseFeedback(_ text: String) throws -> [Evidence] { try list(text, "items", "feedback.yaml").map { evidence($0, skill: $0.said("skill").trimmed) } }
    private static func evidence(_ o: JSONValue, skill: String) -> Evidence {
        Evidence(skill: skill, kind: o.said("kind").trimmed, quote: o.said("quote").trimmed, note: o.said("note").trimmed, source: o.said("source").trimmed, piece: o.said("piece").trimmed, date: o.said("date").trimmed)
    }
    private static func json(_ obs: [Evidence]) -> JSONValue {
        .array(obs.map { .words(["skill": $0.skill, "kind": $0.kind, "quote": $0.quote, "note": $0.note, "source": $0.source, "piece": $0.piece, "date": $0.date]) })
    }

    public enum Standing: String, Sendable { case none, work, mixed, strength
        public var label: String {
            switch self { case .none: return "No evidence yet"; case .work: return "Work on it"; case .mixed: return "Mixed"; case .strength: return "Strength" }
        }
    }

    /// a skill's standing from its evidence, oldest first (englishskills.rs standing): the last 10, the teacher's counting twice;
    /// strength when it is mostly strengths and the latest is one, work on it when it is mostly weaknesses or the last two were
    public static func standing(_ obs: [Evidence]) -> Standing { Standing(rawValue: rules.text("standing", ["evidence": json(obs)])) ?? .none }

    /// skills.yaml's `focus:` (known skills only)
    public static func parseFocus(_ text: String) -> [String] { rules.ask("focus", ["text": .string(text)]).array?.map(\.asText) ?? [] }
    /// skills.yaml as the laptop writes it, in place of what it holds (`old`); throws when that doesn't parse, so it is never written over
    public static func focusText(_ focus: [String], over old: String = "") throws -> String {
        try rules.attempt("focusText", .object([("text", .string(old)), ("focus", .texts(focus))])).string ?? ""
    }

    /// One skill as the Skills page shows it.
    public struct SkillRow: Equatable, Sendable, Identifiable {
        public var skill: Skill
        public var standing: Standing
        public var strengths, weaknesses, fromTeacher: Int
        /// the latest two different notes on what to do, newest first
        public var latest: [String]
        /// up to 8, newest first
        public var evidence: [Evidence]
        public var focus: Bool
        public var id: String { skill.id }
    }

    public struct Skills: Equatable, Sendable {
        public var rows: [SkillRow]
        /// the skills to work on, the focus first, then the one with the newest evidence (up to 3)
        public var next: [String]
        /// how many pieces the evidence comes from
        public var pieces: Int
        public var focus: [String]
    }

    public static func skillsView(_ obs: [Evidence], focus: [String]) -> Skills {
        let v = rules.ask("skills", ["evidence": json(obs), "focus": .texts(focus)])
        let rows = v.rows("skills").compactMap { r -> SkillRow? in
            guard let k = skill(r.said("id")) else { return nil }
            return SkillRow(skill: k, standing: Standing(rawValue: r.said("status")) ?? .none, strengths: r.int("strengths") ?? 0, weaknesses: r.int("weaknesses") ?? 0,
                            fromTeacher: r.int("teacher") ?? 0, latest: r.saidAll("latest"), evidence: r.rows("evidence").map { evidence($0, skill: k.id) }, focus: r["focus"]?.bool ?? false)
        }
        return Skills(rows: rows, next: v.saidAll("next"), pieces: v.int("pieces") ?? 0, focus: focus)
    }

    /// the focus with one skill turned on or off; nil when it would be more than focusMax
    public static func toggled(_ focus: [String], _ id: String) -> [String]? {
        if focus.contains(id) { return focus.filter { $0 != id } }
        return focus.count >= focusMax ? nil : focus + [id]
    }
}

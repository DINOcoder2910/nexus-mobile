import Foundation

/// English A on the iPhone and iPad: the laptop's English study (nexus desktop/backend/src/english.rs and englishskills.rs; nexus
/// docs/guide.md "English") read from the same plain files in `<workstream>/study/english/`: the works (works.yaml), the quote bank
/// (quotes.yaml), the marked essays (essays/*.md, their marks in the front matter), and the skills: every piece of evidence
/// (feedback.yaml, from the laptop's marking and the teacher's feedback) and the focus (skills.yaml). Here they are read, the quote
/// bank is filtered and mapped, the Quotes deck for Memorise is made as the laptop makes it, a skill's standing is worked out by the
/// laptop's rule, and the focus is the one thing written. Writing and marking stay on the laptop.
public enum English {
    public static let dir = "study/english"
    public static let works = "study/english/works.yaml"
    public static let quotes = "study/english/quotes.yaml"
    public static let feedback = "study/english/feedback.yaml"
    public static let skillsFile = "study/english/skills.yaml"
    public static let essays = "study/english/essays"
    /// the Quotes deck's id in review.yaml (english.rs DECK_ID)
    public static let deckId = "english-quotes"
    /// how many skills can be the focus at once (englishskills.rs FOCUS_MAX)
    public static let focusMax = 3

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
        guard let v = try? YValue.parse(text), v.map != nil else { return nil }
        var h = Home()
        if let c = v["course"]?.str, !c.isEmpty { h.course = c }
        if let l = v["level"]?.str, !l.isEmpty { h.level = l }
        h.works = (v["works"]?.list ?? []).compactMap { w in
            let id = w["id"]?.str ?? ""
            guard !id.isEmpty else { return nil }
            let title = w["title"]?.str ?? ""
            let parts = w["parts"]?.str ?? ""
            return Work(id: id, title: title.isEmpty ? id : title, author: w["author"]?.str ?? "", parts: parts.isEmpty ? "Part" : parts,
                        themes: w["themes"]?.strings ?? [], characters: w["characters"]?.strings ?? [])
        }
        return h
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
        /// the day it was added, when the file says
        public var added: String? = nil
    }

    /// quotes.yaml's `quotes:` list. Throws a message in words when the file doesn't parse.
    public static func parseQuotes(_ text: String) throws -> [Quote] {
        let v = try YValue.parse(text)
        return (v["quotes"]?.list ?? []).compactMap { q in
            let text = (q["text"]?.str ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let learn: Bool = { if case .bool(false)? = q["learn"] { return false }; return true }()
            return Quote(id: q["id"]?.str ?? "", work: q["work"]?.str ?? "", text: text, place: q["where"]?.str ?? "", page: q["page"]?.str ?? "",
                         speaker: q["speaker"]?.str ?? "", note: q["note"]?.str ?? "", cue: q["cue"]?.str ?? "",
                         themes: q["themes"]?.strings ?? [], characters: q["characters"]?.strings ?? [], techniques: q["techniques"]?.strings ?? [], learn: learn,
                         added: q["added"]?.str)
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
        func title(_ id: String) -> String { works.first { $0.id == id }.map(\.title) ?? id }
        let cards: [YValue] = qs.filter { $0.learn && !$0.id.isEmpty }.map { q in
            let front: String
            if !q.cue.isEmpty { front = "\(title(q.work)) · \(q.cue)" } else {
                var f = [title(q.work)]
                if !q.place.isEmpty { f.append(q.place) }
                f.append((q.speaker.isEmpty ? "" : q.speaker + " ") + (q.themes.isEmpty ? "…" : "on " + q.themes.joined(separator: ", ")))
                front = f.joined(separator: " · ")
            }
            return .map([.init("id", .string(q.id)), .init("front", .string(front)), .init("back", .string(q.text)), .init("note", .string(q.note)),
                         .init("tags", .list(q.themes.map { .string($0) })), .init("group", .string(q.work))])
        }
        guard !cards.isEmpty else { return nil }
        let groups: [YValue] = works.map { .map([.init("id", .string($0.id)), .init("title", .string($0.title))]) }
        return YValue.map([.init("id", .string(deckId)), .init("title", .string("Quotes")),
                           .init("description", .string("Your quote bank (Study › English): say the quote, then check it.")),
                           .init("language", .string("english")), .init("groups", .list(groups)), .init("cards", .list(cards))]).yaml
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

    /// a file's front matter (between the first two `---` lines) and what follows
    public static func frontMatter(_ text: String) -> (YValue, String)? {
        let t = text.replacingOccurrences(of: "\r\n", with: "\n")
        guard t.hasPrefix("---\n") else { return nil }
        let rest = t.dropFirst(4)
        guard let end = rest.range(of: "\n---") else { return nil }
        guard let fm = try? YValue.parse(String(rest[..<end.lowerBound])) else { return nil }
        var body = rest[end.upperBound...]
        if let nl = body.firstIndex(of: "\n") { body = body[body.index(after: nl)...] } else { body = "" }
        return (fm, String(body))
    }

    public static func parseEssay(_ text: String, path: String) -> Essay? {
        guard let parts = frontMatter(text) else { return nil }
        let fm = parts.0, body = parts.1
        let m = fm["marks"]
        return Essay(path: path, task: fm["task"]?.str ?? "", written: fm["written"]?.str ?? "", paper: Int(fm["paper"]?.number ?? 0),
                     words: fm["words"]?.number.map { Int($0) }, minutes: fm["minutes"]?.number.map { Int($0) },
                     total: m?["total"]?.number, max: m?["max"]?.number, body: body.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: skills

    public struct Skill: Equatable, Sendable, Identifiable {
        public var id, name, criterion: String
        public var papers: [Int]
        public var what: String
        public var how: [String]
    }

    /// the laptop's skills (englishskills.rs ALL), in its order
    public static let skills: [Skill] = [
        Skill(id: "question", name: "Answering the question", criterion: "A", papers: [1, 2], what: "Every paragraph answers the question (or the guiding question) asked, using its key words, rather than writing about the book or text in general.",
              how: ["Underline the question's key words and define what they mean for these works before you plan.", "End each paragraph with a sentence that links its point back to the question's words."]),
        Skill(id: "argument", name: "A clear line of argument", criterion: "C", papers: [1, 2], what: "A thesis in the introduction that the essay develops step by step, so the reader always knows where it is going.",
              how: ["Write your thesis as one arguable sentence before you start, and check each paragraph serves it.", "Order paragraphs so each builds on the last (from the obvious to the subtle), not as a list of features."]),
        Skill(id: "summary", name: "Analysis, not retelling", criterion: "A", papers: [1, 2], what: "Saying what the writing means and does, not what happens in it: no plot summary or paraphrase standing in for analysis.",
              how: ["Allow yourself one clause of context before a quotation, never a sentence of story.", "After each quotation ask 'so what?' and write the answer, not what happens next."]),
        Skill(id: "evidence", name: "Choosing and embedding quotations", criterion: "A", papers: [1, 2], what: "Short, precise quotations (a word or a phrase) woven into your own sentences, chosen because they carry the point.",
              how: ["Quote the fewest words that prove the point, and build your sentence around them.", "Use two or three short quotations from different places rather than one long one."]),
        Skill(id: "effects", name: "Analysing effects", criterion: "B", papers: [1, 2], what: "Saying what a writer's choice does: to the reader, to the meaning, to how a character or idea is seen; not only naming the technique.",
              how: ["For each technique you name, write what it makes the reader feel, think or notice, and why that matters for the question.", "Zoom in on single words: their connotations and why this word and not another."]),
        Skill(id: "terms", name: "Terms of analysis", criterion: "B", papers: [1, 2], what: "Naming techniques accurately (narrative voice, irony, juxtaposition, register…) and only when the name helps the point.",
              how: ["Keep a short list of terms you use well; check one new one per essay against a definition.", "Never let a term stand alone: term, example, effect."]),
        Skill(id: "evaluation", name: "Evaluating the writer's choices", criterion: "B", papers: [1, 2], what: "Judging why the writer made a choice and how well it works, and weighing other readings, not only describing it.",
              how: ["Add a sentence that asks why the writer chose this rather than something else.", "Offer a second reading where the words allow it, and say which you find stronger and why."]),
        Skill(id: "purpose", name: "Audience, purpose and context", criterion: "A", papers: [1], what: "Reading a text for who it is for, what it wants, and the context it was made in, and tying the features to that.",
              how: ["Open your plan with the text type, its audience and its purpose, and test each feature against them.", "Say how the context (time, place, publication) shapes what the text can do."]),
        Skill(id: "visual", name: "Visual and layout features", criterion: "B", papers: [1], what: "Analysing images, layout, typography and colour in a non-literary text as choices with effects, together with the words.",
              how: ["Describe where the eye goes first and why, then link the image to the words beside it.", "Treat a picture as you would a quotation: a detail, its effect, why it matters."]),
        Skill(id: "comparison", name: "Comparing the two works", criterion: "B", papers: [2], what: "Comparison and contrast woven through the essay: how both writers handle the question, alike and differently, and why.",
              how: ["Plan paragraphs by idea, each discussing both works, rather than one work and then the other.", "Use comparative connectives that make a point (whereas, similarly, unlike…) and explain the difference they show."]),
        Skill(id: "balance", name: "Balance between the works", criterion: "C", papers: [2], what: "Giving both works fair weight and depth, so neither becomes an afterthought.",
              how: ["Count your quotations from each work in the plan; aim for about the same.", "Check each paragraph's analysis goes as deep on the second work as the first."]),
        Skill(id: "structure", name: "Paragraphs and structure", criterion: "C", papers: [1, 2], what: "Topic sentences that make a point, paragraphs that develop one idea, links between them, and a conclusion that adds rather than repeats.",
              how: ["Start each paragraph with a claim about the question, not a quotation or a fact.", "Make the conclusion answer 'so what?' for the whole essay, not list the points again."]),
        Skill(id: "register", name: "Academic register and clarity", criterion: "D", papers: [1, 2], what: "Clear, precise, formal sentences: accurate grammar, varied vocabulary, no vague or casual words.",
              how: ["Swap vague verbs (shows, uses) for precise ones (implies, exposes, undercuts).", "Read your answer once only for sentences that could be shorter or clearer."]),
    ]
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
    public static func parseFeedback(_ text: String) throws -> [Evidence] {
        let v = try YValue.parse(text)
        return (v["items"]?.list ?? []).map { o in
            Evidence(skill: o["skill"]?.str ?? "", kind: o["kind"]?.str ?? "", quote: o["quote"]?.str ?? "", note: o["note"]?.str ?? "",
                     source: o["source"]?.str ?? "", piece: o["piece"]?.str ?? "", date: o["date"]?.str ?? "")
        }
    }

    public enum Standing: String, Sendable { case none, work, mixed, strength
        public var label: String {
            switch self { case .none: return "No evidence yet"; case .work: return "Work on it"; case .mixed: return "Mixed"; case .strength: return "Strength" }
        }
    }

    /// a skill's standing from its evidence, oldest first (englishskills.rs standing): the last 10, the teacher's counting twice;
    /// strength when it is mostly strengths and the latest is one, work on it when it is mostly weaknesses or the last two were
    public static func standing(_ obs: [Evidence]) -> Standing {
        guard !obs.isEmpty else { return .none }
        let recent = Array(obs.suffix(10))
        let score = recent.reduce(0) { $0 + ($1.teacher ? 2 : 1) * ($1.strong ? 1 : -1) }
        let lastTwoWeak = recent.count >= 2 && recent.suffix(2).allSatisfy { !$0.strong }
        let lastStrong = recent.last?.strong == true
        if score <= -1 || lastTwoWeak { return .work }
        if score >= 2 && lastStrong { return .strength }
        return .mixed
    }

    /// skills.yaml's `focus:` (known skills only)
    public static func parseFocus(_ text: String) -> [String] {
        guard let v = try? YValue.parse(text) else { return [] }
        return (v["focus"]?.strings ?? []).filter { skill($0) != nil }
    }
    /// skills.yaml as the laptop writes it
    public static func focusText(_ focus: [String]) -> String {
        "# English skills you are working on (at most three): shown while you write, and looked at closely in the marking.\n"
            + YValue.map([.init("focus", .list(focus.map { .string($0) }))]).yaml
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
        var rows: [SkillRow] = [], work: [(id: String, last: Int)] = []
        for k in skills {
            let mine = obs.filter { $0.skill == k.id }
            let st = standing(mine)
            if st == .work { work.append((k.id, obs.lastIndex { $0.skill == k.id } ?? 0)) }
            var latest: [String] = []
            for n in mine.reversed().filter({ !$0.strong }).map(\.note) where !n.isEmpty && !latest.contains(n) {
                if latest.count == 2 { break }
                latest.append(n)
            }
            rows.append(SkillRow(skill: k, standing: st, strengths: mine.filter(\.strong).count, weaknesses: mine.filter { !$0.strong }.count,
                                 fromTeacher: mine.filter(\.teacher).count, latest: latest, evidence: Array(mine.reversed().prefix(8)), focus: focus.contains(k.id)))
        }
        work.sort { a, b in
            let fa = focus.contains(a.id), fb = focus.contains(b.id)
            return fa != fb ? fa : a.last > b.last
        }
        return Skills(rows: rows, next: work.prefix(3).map { $0.id }, pieces: Set(obs.map(\.piece).filter { !$0.isEmpty }).count, focus: focus)
    }

    /// the focus with one skill turned on or off; nil when it would be more than focusMax
    public static func toggled(_ focus: [String], _ id: String) -> [String]? {
        if focus.contains(id) { return focus.filter { $0 != id } }
        return focus.count >= focusMax ? nil : focus + [id]
    }
}

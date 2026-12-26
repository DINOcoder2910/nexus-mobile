import Foundation

/// Spanish › the sentence checker. Three layers meet here: the device's Spanish dictionary and LanguageTool give marks at once (the
/// iPad's and iPhone's own: `spellMarks`, `ltMarks`, `merge`), and Claude's answer (Haiku) adds what rules miss (ser/estar, the tense for
/// the meaning, a real word in the wrong place), the structures used and every word's meaning; where they disagree, Claude wins.
/// What Claude is asked, how its answer is read, the log (study/spanish/log/<month>.yaml) and the numbers per skill (stats.yaml) are the
/// laptop's rules (SpanishRules: nexus desktop/backend/src/spanish.rs). Places in the sentence are UTF-16 offsets.
public enum SpanishCheck {
    public static func onlyAccents(_ a: String, _ b: String) -> Bool {
        a != b && JS.strip(a).lowercased() == JS.strip(b).lowercased() && a.lowercased() != b.lowercased()
    }

    static let notVerb = #"^(aqui|alli|ahi|asi|si|mi|ti|adios|mama|papa|bebe|cafe|sofa|menu|tambien|despues|alla|aca|jamas|ademas|detras|atras|quiza)$"#
    /// Which accent skill a fix is: a question word, a word the accent changes, a verb ending, else the stress rule.
    static func accentSkill(_ wrong: String, _ right: String) -> String {
        let r = right.lowercased(), s = JS.strip(r)
        if JS.test("^(que|como|donde|cuando|cuanto|quien|cual)$", s, ci: true) { return "accent.question" }
        if JS.test("^(el|tu|mi|si|mas|se|te|esta|de|solo)$", s, ci: true) { return "accent.diacritic" }
        let n = JS.len(r)
        let verbish = JS.test("^est(á|ás|án)$", r) || (JS.test("(ió|ó)$", r) && n >= 4) || (JS.test("é$", r) && n >= 5) || (JS.test("[^aeiou]í$", r) && n >= 4) || (JS.test("(rá|rás|rán|ré)$", r) && n >= 5)
        return verbish && !JS.test(notVerb, s, ci: true) && JS.test("(e|o|i|as|a|an|s)$", wrong.lowercased()) ? "accent.verb" : "accent.stress"
    }
    public static func kindOf(_ skill: String) -> String { skill.hasPrefix("accent.") ? "accent" : "error" }

    // MARK: marks

    /// One mark over the sentence: a mistake ("error"), an accent ("accent") or something done well ("good"). `s` is -1 for a mistake
    /// whose words are not in the sentence (listed, not placed).
    public struct Mark: Equatable, Sendable, Identifiable {
        public var s: Int
        public var e: Int
        public var wrong: String
        public var right: String
        public var skill: String
        public var kind: String
        public var why: String
        /// dictionary | languagetool | claude
        public var by: String
        public var id: String { "\(s):\(e):\(kind):\(wrong)" }
        public init(s: Int, e: Int, wrong: String, right: String, skill: String, kind: String, why: String, by: String) {
            self.s = s; self.e = e; self.wrong = wrong; self.right = right; self.skill = skill; self.kind = kind; self.why = why; self.by = by
        }
    }

    /// A word the dictionary does not know: where it is, the same word with its accents right (cafe -> café), its suggestions.
    public struct SpellWord: Equatable, Sendable {
        public var word: String
        public var start: Int
        public var end: Int
        public var accent: String?
        public var suggestions: [String]
        public init(word: String, start: Int, end: Int, accent: String?, suggestions: [String]) {
            self.word = word; self.start = start; self.end = end; self.accent = accent; self.suggestions = suggestions
        }
    }

    public static let wordPattern = "[A-Za-zÁÉÍÓÚÜÑáéíóúüñ]+"
    /// The words of a sentence, with where each starts (UTF-16).
    public static func words(_ text: String) -> [(word: String, at: Int)] { JS.all(wordPattern, text).map { (word: $0.text, at: $0.at) } }

    /// The words a misspelling could have been with its accents right: one acute accent added (or moved), ü for u, ñ for n, a wrong
    /// accent taken off (lang-service.js accentVariants).
    public static func accentVariants(_ word: String) -> [String] {
        let vowelAccent: [Character: Character] = ["a": "á", "e": "é", "i": "í", "o": "ó", "u": "ú"]
        let unaccent: [Character: Character] = ["á": "a", "é": "e", "í": "i", "ó": "o", "ú": "u", "ü": "u"]
        let lo = word.lowercased()
        let bare = Array(String(lo.map { unaccent[$0] ?? $0 }))
        var out: [String] = [], seen = Set<String>()
        func add(_ s: String) { if seen.insert(s).inserted { out.append(s) } }
        if String(bare) != lo { add(String(bare)) }
        for i in bare.indices {
            if let a = vowelAccent[bare[i]] { var x = bare; x[i] = a; add(String(x)) }
            if bare[i] == "u" { var x = bare; x[i] = "ü"; add(String(x)) }
            if bare[i] == "n" {
                var y = bare; y[i] = "ñ"; add(String(y))
                for j in bare.indices { if let a = vowelAccent[bare[j]] { var x = bare; x[i] = "ñ"; x[j] = a; add(String(x)) } }
            }
        }
        out.removeAll { $0 == lo }
        let cap = word.first.map { String($0) == String($0).uppercased() && String($0) != String($0).lowercased() } ?? false
        return out.map { cap ? $0.prefix(1).uppercased() + $0.dropFirst() : $0 }
    }

    /// The dictionary's marks: an accent fix with its skill, or a word it does not know.
    public static func spellMarks(_ words: [SpellWord]) -> [Mark] {
        words.filter { !$0.word.isEmpty }.map { w in
            if let a = w.accent {
                let sk = accentSkill(w.word, a)
                return Mark(s: w.start, e: w.end, wrong: w.word, right: a, skill: sk, kind: "accent", why: "Missing or wrong accent: \(a).", by: "dictionary")
            }
            let why = w.suggestions.isEmpty ? "Not a Spanish word." : "Not a Spanish word; did you mean \(w.suggestions.prefix(3).joined(separator: ", "))?"
            return Mark(s: w.start, e: w.end, wrong: w.word, right: w.suggestions.first ?? "", skill: "spelling", kind: "error", why: why, by: "dictionary")
        }
    }

    /// One LanguageTool match ({ offset, length, message, replacements: [{ value }], rule: { id, category: { id } } }).
    public struct LTMatch: Equatable, Sendable {
        public var offset: Int
        public var length: Int
        public var message: String
        public var replacements: [String]
        public var ruleId: String
        public var category: String
        public init(offset: Int, length: Int, message: String, replacements: [String], ruleId: String, category: String) {
            self.offset = offset; self.length = length; self.message = message; self.replacements = replacements; self.ruleId = ruleId; self.category = category
        }
        /// LanguageTool's answer (POST /v2/check): its matches, at most 3 replacements each.
        public static func list(_ json: JSONValue) -> [LTMatch] {
            (json["matches"]?.array ?? []).compactMap { m in
                guard let o = m["offset"]?.number, let l = m["length"]?.number else { return nil }
                return LTMatch(offset: Int(o), length: Int(l), message: m["message"]?.string ?? "",
                               replacements: (m["replacements"]?.array ?? []).prefix(3).compactMap { $0["value"]?.string },
                               ruleId: m["rule"]?["id"]?.string ?? "", category: m["rule"]?["category"]?["id"]?.string ?? "")
            }
        }
    }

    public static func ltMarks(_ text: String, _ matches: [LTMatch]) -> [Mark] {
        var out: [Mark] = []
        for m in matches {
            let wrong = JS.slice(text, m.offset, m.offset + m.length), right = m.replacements.first ?? ""
            let cat = m.category.uppercased(), rid = m.ruleId
            var skill = "word-choice"
            if !right.isEmpty && onlyAccents(wrong, right) { skill = accentSkill(wrong, right) }
            else if cat == "TYPOS" || JS.test("MORFOLOGIK|SPELL", rid, ci: true) { skill = "spelling" }
            else if cat == "PUNCTUATION" || cat == "TYPOGRAPHY" || JS.test("PUNT|INTERROG|EXCLAM", rid, ci: true) { skill = "punctuation" }
            else if JS.test("CONCORD|AGREEMENT|GEN", rid, ci: true) { skill = JS.test("NUM|PLURAL", rid, ci: true) ? "agree.number" : "agree.gender" }
            else if cat == "GRAMMAR" { skill = Spanish.toSkill(rid + " " + m.message) }
            if cat == "STYLE" || cat == "REDUNDANCY" || (cat == "CASING" && right.isEmpty) { continue } // style advice is not a mistake
            out.append(Mark(s: m.offset, e: m.offset + m.length, wrong: wrong, right: right, skill: skill, kind: kindOf(skill), why: m.message.trimmed, by: "languagetool"))
        }
        return out
    }

    // MARK: Claude: the prompt, the answer's shape, reading it

    public struct AI: Equatable, Sendable {
        public struct Mistake: Equatable, Sendable {
            public var wrong, right, skill, why: String
            public init(wrong: String, right: String, skill: String, why: String) { self.wrong = wrong; self.right = right; self.skill = skill; self.why = why }
        }
        public struct Good: Equatable, Sendable { public var text, skill, why: String }
        public struct Structure: Equatable, Sendable { public var name, text: String }
        public struct Word: Equatable, Sendable {
            public var word, lemma, form, meaning: String
            public init(word: String, lemma: String = "", form: String = "", meaning: String = "") { self.word = word; self.lemma = lemma; self.form = form; self.meaning = meaning }
        }
        public var corrected: String
        public var mistakes: [Mistake]
        public var good: [Good]
        public var structures: [Structure]
        public var words: [Word]
        public init(corrected: String, mistakes: [Mistake] = [], good: [Good] = [], structures: [Structure] = [], words: [Word] = []) {
            self.corrected = corrected; self.mistakes = mistakes; self.good = good; self.structures = structures; self.words = words
        }
    }
    public static let system = SpanishRules.facts.said("checkSystem")

    /// What Claude is asked: the laptop's prompt, with what the device's own checkers found (the laptop has none).
    public static func prompt(text: String, question: String = "", found: [Mark] = [], taught: [String: String] = [:]) -> String {
        SpanishRules.text("checkPrompt", ["text": .string(text), "question": .string(question), "status": .words(taught),
                                          "found": .array(found.map { .object([("wrong", .string($0.wrong)), ("right", .string($0.right)), ("why", .string($0.why))]) })])
    }

    /// The answer, made safe: known skill ids, only usable entries.
    public static func readCheck(_ text: String, _ ans: JSONValue?) -> AI? {
        guard let ans, ans.object != nil else { return nil }
        let r = SpanishRules.ask("readCheck", ["text": .string(text), "answer": ans])
        let marks = r.rows("marks")
        return AI(corrected: r.said("corrected"),
                  mistakes: marks.filter { $0.said("kind") != "good" }.map { AI.Mistake(wrong: $0.said("wrong"), right: $0.said("right"), skill: $0.said("skill"), why: $0.said("why")) },
                  good: marks.filter { $0.said("kind") == "good" }.map { AI.Good(text: $0.said("wrong"), skill: $0.said("skill"), why: $0.said("why")) },
                  structures: r.rows("structures").map { AI.Structure(name: $0.said("name"), text: $0.said("text")) }, words: r.rows("words").map(AI.Word.init))
    }

    /// A fenced or bare JSON object in a reply.
    public static func jsonFrom(_ text: String) -> JSONValue? {
        let v = SpanishRules.ask("jsonIn", ["text": .string(text)])
        return v == .null ? nil : v
    }

    // MARK: one list of marks (the iPad's own: the device's marks and Claude's)

    static func place(_ text: String, _ needle: String, _ used: [(Int, Int)]) -> Int {
        SpanishRules.ask("place", ["text": .string(text), "needle": .string(needle), "used": .array(used.map { .array([.int($0.0), .int($0.1)]) })]).number.map { Int($0) } ?? -1
    }

    /// The AI's mistakes placed where their words are, then the algorithm's where nothing overlaps (before the AI answers, `ai` is nil and
    /// the algorithm's marks stand alone). An algorithm mark the AI did not make is dropped, unless it is a plain accent fix it missed.
    public static func merge(_ text: String, _ algo: [Mark], _ ai: AI?) -> [Mark] {
        var marks: [Mark] = [], used: [(Int, Int)] = []
        if let ai {
            for m in ai.mistakes {
                let s = place(text, m.wrong, used)
                if s < 0 { marks.append(Mark(s: -1, e: -1, wrong: m.wrong, right: m.right, skill: m.skill, kind: kindOf(m.skill), why: m.why, by: "claude")); continue }
                let e = s + JS.len(m.wrong)
                used.append((s, e))
                marks.append(Mark(s: s, e: e, wrong: JS.slice(text, s, e), right: m.right, skill: m.skill, kind: kindOf(m.skill), why: m.why, by: "claude"))
            }
            for a in algo where a.kind == "accent" && a.by == "dictionary" && !used.contains(where: { a.s < $0.1 && a.e > $0.0 })
                && JS.strip(ai.corrected).contains(JS.strip(a.right)) && !ai.corrected.contains(a.wrong + " ") {
                used.append((a.s, a.e)); marks.append(a)
            }
            for g in ai.good {
                let s = place(text, g.text, used)
                if s >= 0 { let e = s + JS.len(g.text); used.append((s, e)); marks.append(Mark(s: s, e: e, wrong: g.text, right: "", skill: g.skill, kind: "good", why: g.why, by: "claude")) }
            }
        } else {
            for a in algo {
                if used.contains(where: { a.s < $0.1 && a.e > $0.0 }) { continue }
                used.append((a.s, a.e)); marks.append(a)
            }
        }
        return marks.enumerated().sorted { $0.element.s != $1.element.s ? $0.element.s < $1.element.s : $0.offset < $1.offset }.map(\.element)
    }

    /// The sentence as runs, for drawing: the text and its mark (nil for plain words).
    public static func runs(_ text: String, _ marks: [Mark]) -> [(text: String, mark: Mark?)] {
        var out: [(text: String, mark: Mark?)] = [], at = 0
        let placed = marks.filter { $0.s >= 0 }.enumerated().sorted { $0.element.s != $1.element.s ? $0.element.s < $1.element.s : $0.offset < $1.offset }.map(\.element)
        for m in placed {
            if m.s < at { continue }
            if m.s > at { out.append((text: JS.slice(text, at, m.s), mark: nil)) }
            out.append((text: JS.slice(text, m.s, m.e), mark: m))
            at = m.e
        }
        if at < JS.len(text) { out.append((text: JS.slice(text, at), mark: nil)) }
        return out
    }

    /// The corrected sentence from the marks alone (before Claude's own corrected text arrives).
    public static func corrected(_ text: String, _ marks: [Mark]) -> String {
        var out = "", at = 0
        let fixes = marks.filter { $0.s >= 0 && $0.kind != "good" && !$0.right.isEmpty }.enumerated()
            .sorted { $0.element.s != $1.element.s ? $0.element.s < $1.element.s : $0.offset < $1.offset }.map(\.element)
        for m in fixes {
            if m.s < at { continue }
            out += JS.slice(text, at, m.s) + m.right
            at = m.e
        }
        return out + JS.slice(text, at)
    }
    public static func mistakesOf(_ marks: [Mark]) -> [Mark] { marks.filter { $0.kind != "good" } }

    // MARK: the log: study/spanish/log/<YYYY-MM>.yaml

    public struct LogMistake: Equatable, Sendable {
        public var skill, wrong, right, why: String
        public init(skill: String, wrong: String = "", right: String = "", why: String = "") { self.skill = skill; self.wrong = wrong; self.right = right; self.why = why }
    }
    public struct Entry: Equatable, Sendable, Identifiable {
        public var at: String
        public var source: String
        public var text: String
        public var fixed: String
        public var question: String
        public var chat: String
        public var mistakes: [LogMistake]
        public var good: [String]
        public var structures: [String]
        public var words: [AI.Word]
        /// Claude did not answer: only the algorithm checked it.
        public var partial: Bool
        public var id: String { at }
        public init(at: String, source: String = "checker", text: String, fixed: String = "", question: String = "", chat: String = "", mistakes: [LogMistake] = [], good: [String] = [],
                    structures: [String] = [], words: [AI.Word] = [], partial: Bool = false) {
            self.at = at; self.source = source; self.text = text; self.fixed = fixed.isEmpty ? text : fixed; self.question = question; self.chat = chat
            self.mistakes = mistakes; self.good = good; self.structures = structures; self.words = words; self.partial = partial
        }
    }

    /// A finished check, for the log.
    public struct Result: Equatable, Sendable {
        public var marks: [Mark]
        public var corrected: String
        public var structures: [AI.Structure]
        public var words: [AI.Word]
        public var partial: Bool
        public init(marks: [Mark], corrected: String, structures: [AI.Structure] = [], words: [AI.Word] = [], partial: Bool = false) {
            self.marks = marks; self.corrected = corrected; self.structures = structures; self.words = words; self.partial = partial
        }
    }

    public static func logEntry(at: String, source: String = "checker", text: String, question: String = "", result: Result, chat: String = "") -> Entry {
        let marks = result.marks
        return Entry(at: at, source: source, text: text, fixed: result.corrected.isEmpty ? corrected(text, marks) : result.corrected, question: question, chat: chat,
                     mistakes: mistakesOf(marks).map { LogMistake(skill: $0.skill, wrong: $0.wrong, right: $0.right, why: $0.why) },
                     good: marks.filter { $0.kind == "good" }.map(\.skill), structures: result.structures.map(\.name), words: result.words, partial: result.partial)
    }

    /// The log file read: ok false when it does not parse (then nothing is written over it).
    public static func parseLog(_ text: String?) -> (ok: Bool, entries: [Entry]) {
        guard let text else { return (true, []) }
        guard let list = SpanishRules.ask("parseLog", ["text": .string(text)]).array else { return (false, []) }
        return (true, list.map { e in
            let source = e.said("source"), t = e.said("text"), fixed = e.said("fixed")
            return Entry(at: e.said("at"), source: source.isEmpty ? "checker" : source, text: t, fixed: fixed, question: e.said("question"), chat: e.said("chat"),
                         mistakes: e.rows("mistakes").map(LogMistake.init), good: e.saidAll("good"), structures: e.saidAll("structures"), words: e.rows("words").map(AI.Word.init),
                         partial: e["partial"]?.bool == true)
        })
    }

    public static func serializeLog(_ entries: [Entry]) -> String { SpanishRules.text("serializeLog", ["entries": .array(entries.map(\.json))]) }

    /// The log file with one more entry at its end: the lines, comments and keys already there stay (so a sync merge sees only an
    /// addition). nil when the file does not parse.
    public static func appendToLog(_ text: String?, _ e: Entry) -> String? { SpanishRules.ask("logAdd", ["text": .string(text ?? ""), "entry": e.json]).string }

    /// A conflict copy's checks that the month's log hasn't, put in by their time: the new text, nil when it has them all; ok false when
    /// either does not parse.
    public static func mergeLog(_ text: String, copy: String) -> (ok: Bool, text: String?) {
        let r = SpanishRules.ask("logMerge", ["text": .string(text), "copy": .string(copy)])
        return (r != .null, r["text"]?.string)
    }

    public static func monthOf(_ iso: String) -> String { String(iso.prefix(7)) }

    // MARK: the numbers per skill, from the log

    public struct Stat: Equatable, Sendable {
        public var tries: Int
        public var mistakes: Int
        public var accuracy: Int
        public var last: String
        /// new | weak | improving | solid
        public var status: String
        /// 0-1: how much it needs practice now.
        public var due: Double
    }
    public static let statWords = Dictionary(uniqueKeysWithValues: SpanishRules.pairs("statWords"))

    static func json(_ stats: [(id: String, stat: Stat)]) -> JSONValue {
        .object(stats.map { r in
            (r.id, .object([("tries", .int(r.stat.tries)), ("mistakes", .int(r.stat.mistakes)), ("accuracy", .int(r.stat.accuracy)), ("last", .string(r.stat.last)),
                            ("status", .string(r.stat.status)), ("due", .number(r.stat.due))]))
        })
    }

    /// Tries, mistakes, accuracy over the last 20 tries, last seen, status, a due score; in the order each skill was first seen.
    public static func skillStats(_ entries: [Entry], now: Double) -> [(id: String, stat: Stat)] {
        // (the log's times are local, read as they stand: now on the same clock)
        let local = now + Double(TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: now / 1000))) * 1000
        let slim: [JSONValue] = entries.map { e in
            .object([("at", .string(e.at)), ("mistakes", .array(e.mistakes.map { .object([("skill", .string($0.skill))]) })), ("good", .texts(e.good))])
        }
        return (SpanishRules.ask("stats", ["entries": .array(slim), "now": .number(local)]).object ?? []).map { id, v in
            (id: id, stat: Stat(tries: v.int("tries") ?? 0, mistakes: v.int("mistakes") ?? 0, accuracy: v.int("accuracy") ?? 0, last: v.said("last"), status: v.said("status"), due: v["due"]?.number ?? 0))
        }
    }

    /// The skills that need practice most, first.
    public static func weakest(_ stats: [(id: String, stat: Stat)], _ n: Int = 5) -> [(id: String, stat: Stat)] {
        let by = Dictionary(stats.map { ($0.id, $0.stat) }, uniquingKeysWith: { a, _ in a })
        return (SpanishRules.ask("byNeed", ["stats": json(stats)]).array ?? []).prefix(n).compactMap { x in x.string.flatMap { id in by[id].map { (id: id, stat: $0) } } }
    }

    public static func serializeStats(_ stats: [(id: String, stat: Stat)], nowIso: String) -> String {
        SpanishRules.text("serializeStats", ["stats": json(stats), "now": .string(nowIso)])
    }

    /// Clean sentences in a row, newest back (the checker's counter).
    public static func streak(_ entries: [Entry]) -> Int {
        SpanishRules.ask("streak", ["entries": .array(entries.map { .object([("mistakes", .texts($0.mistakes.map(\.skill)))]) })]).number.map { Int($0) } ?? 0
    }

    /// The share of taught skills that are solid.
    public static func solidShare(_ stats: [(id: String, stat: Stat)], _ status: [String: String]) -> (solid: Int, of: Int) {
        let taught = Spanish.skills.filter { status[$0.id] != "not-yet" }
        let solid = taught.filter { s in stats.first { $0.id == s.id }?.stat.status == "solid" }
        return (solid: solid.count, of: taught.count)
    }

    // MARK: Move to chat, and the checker's result as the tutor reads it

    public static func moveToChatText(_ entries: [Entry]) -> String {
        var lines = ["Here are some sentences I checked. Look at what went wrong across them, explain it, and then give me practice on it.", ""]
        for (i, e) in entries.enumerated() {
            lines.append("\(i + 1). I wrote: \(e.text)")
            if !e.question.isEmpty { lines.append("   (answering: \(e.question))") }
            if !e.mistakes.isEmpty {
                lines.append("   Fixed: \(e.fixed)")
                for m in e.mistakes { lines.append("   - \(m.wrong) -> \(m.right) [\(m.skill)] \(m.why)".trimEnd) }
            } else { lines.append("   No mistakes.") }
        }
        return lines.joined(separator: "\n")
    }

    public static func resultForTutor(_ e: Entry) -> String {
        let t = SpanishRules.text("resultForTutor", ["entry": e.json])
        return e.partial ? t + "\n(Only the spell and grammar checkers ran; Claude could not check it.)" : t
    }
}

extension SpanishCheck.LogMistake {
    init(_ m: JSONValue) { self.init(skill: m.said("skill"), wrong: m.said("wrong"), right: m.said("right"), why: m.said("why")) }
    var json: JSONValue { .object([("skill", .string(skill)), ("wrong", .string(wrong)), ("right", .string(right)), ("why", .string(why))]) }
}
extension SpanishCheck.AI.Word {
    init(_ w: JSONValue) { self.init(word: w.said("word"), lemma: w.said("lemma"), form: w.said("form"), meaning: w.said("meaning")) }
}
extension SpanishCheck.Entry {
    var json: JSONValue {
        .object([("at", .string(at)), ("source", .string(source)), ("text", .string(text)), ("fixed", .string(fixed)), ("question", .string(question)), ("chat", .string(chat)),
                 ("mistakes", .array(mistakes.map(\.json))), ("good", .texts(good)), ("structures", .texts(structures)),
                 ("words", .array(words.map { .object([("word", .string($0.word)), ("lemma", .string($0.lemma)), ("form", .string($0.form)), ("meaning", .string($0.meaning))]) })),
                 ("partial", .bool(partial))])
    }
}

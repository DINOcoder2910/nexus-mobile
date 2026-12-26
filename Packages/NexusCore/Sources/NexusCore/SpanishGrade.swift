import Foundation

/// Spanish › Writing: the tutor's prompts (study/spanish/prompts.yaml), the word count the IB way, and marking a piece exactly as an IB
/// Language ab initio Paper 1 task: A Language /6, B Message /6, C Conceptual understanding /3, with the examiners' rules applied in code
/// after the model's reading, so a mark can never break them. All of it is the laptop's (SpanishRules: nexus
/// desktop/backend/src/spanishtutor.rs); this file only carries it to the screens' types and back.
public enum SpanishGrade {
    // MARK: the rubric (a close paraphrase of the official descriptors)

    public struct Band: Sendable { public let lo, hi: Int; public let text: String }
    public struct Criterion: Sendable { public let key, name: String; public let max: Int; public let bands: [Band] }
    public static let criteria: [Criterion] = SpanishRules.facts.rows("criteria").map { c in
        Criterion(key: c.said("key"), name: c.said("name"), max: c.int("max") ?? 0, bands: c.rows("bands").compactMap(\.array).map { b in
            let n = b[0].asText.split(separator: "-").compactMap { Int($0) }
            return Band(lo: n.first ?? 0, hi: n.last ?? 0, text: b[1].asText)
        })
    }

    // MARK: the word count the IB way

    public struct Count: Equatable, Sendable {
        public struct Skipped: Equatable, Sendable { public var line, why: String; public var words: Int }
        public var counted: Int
        public var total: Int
        public var skipped: [Skipped]
        public var paragraphs: Int
        /// short | ok | long
        public var band: String
        public init(counted: Int, total: Int = 0, skipped: [Skipped] = [], paragraphs: Int, band: String = "ok") {
            self.counted = counted; self.total = total; self.skipped = skipped; self.paragraphs = paragraphs; self.band = band
        }
        var json: JSONValue {
            .object([("counted", .int(counted)), ("total", .int(total)), ("paragraphs", .int(paragraphs)), ("band", .string(band)),
                     ("skipped", .array(skipped.map { .object([("line", .string($0.line)), ("why", .string($0.why)), ("words", .int($0.words))]) }))])
        }
    }

    public static func wordCount(_ text: String) -> Count {
        let c = SpanishRules.ask("wordCount", ["text": .string(text)])
        return Count(counted: c.int("counted") ?? 0, total: c.int("total") ?? 0, skipped: c.rows("skipped").map { .init(line: $0.said("line"), why: $0.said("why"), words: $0.int("words") ?? 0) },
                     paragraphs: c.int("paragraphs") ?? 0, band: c.said("band"))
    }

    // MARK: prompts.yaml: prompts: [{ id, text, unit, types, task, source, added, by }]

    public struct Prompt: Equatable, Sendable, Identifiable {
        public var id, text, unit: String
        public var types: [String]
        public var task, source, added: String
        /// "claude" for Claude's practice prompts (the laptop's spanishAskPrompts, or this app's), else empty
        public var by: String
        public init(id: String, text: String, unit: String = "", types: [String] = [], task: String = "", source: String = "", added: String = "", by: String = "") {
            self.id = id; self.text = text; self.unit = unit; self.types = types; self.task = task; self.source = source; self.added = added; self.by = by
        }
        init(_ p: JSONValue) {
            self.init(id: p.said("id"), text: p.said("text"), unit: p.said("unit"), types: p.saidAll("types"), task: p.said("task"), source: p.said("source"), added: p.said("added"), by: p.said("by"))
        }
        /// (in the file's order)
        var json: JSONValue {
            .object([("id", .string(id)), ("text", .string(text)), ("unit", .string(unit)), ("types", .texts(types)), ("task", .string(task)), ("source", .string(source)),
                     ("added", .string(added)), ("by", .string(by))])
        }
    }

    public static func parsePrompts(_ text: String?) -> (ok: Bool, error: String?, prompts: [Prompt]) {
        do { return (true, nil, (try SpanishRules.attempt("parsePrompts", .object([("text", .string(text ?? ""))])).array ?? []).map(Prompt.init)) }
        catch { return (false, "\(error)", []) }
    }

    public static func serializePrompts(_ prompts: [Prompt]) -> String { SpanishRules.text("serializePrompts", ["prompts": .array(prompts.map(\.json))]) }

    public static func newPromptId(_ prompts: [Prompt], day: String) -> String {
        SpanishRules.text("nextId", ["prompts": .array(prompts.map(\.json)), "base": .string("p-" + day.replacingOccurrences(of: "-", with: ""))])
    }

    /// The text types a prompt offers, read from its text when the user did not list them.
    public static func typesIn(_ text: String) -> [String] { (SpanishRules.ask("typesIn", ["text": .string(text)]).array ?? []).map(\.asText) }

    // MARK: marking: the prompt, the answer with the caps applied in code

    public static let system = SpanishRules.facts.said("gradeSystem")

    public struct Sample: Equatable, Sendable {
        public var A, B, C: Double
        public var comment, prompt, text: String
    }

    /// `guide`: the conventions of the text type the student says they wrote (SpanishTextTypes.conventions), judged under C.
    public static func gradePrompt(prompt: Prompt, text: String, count: Count, samples: [Sample] = [], guide: String = "", course: String = "") -> String {
        SpanishRules.text("gradePrompt", ["prompt": prompt.json, "text": .string(text), "count": count.json, "guide": .string(guide), "course": .string(course),
                                          "samples": .array(samples.map { .object([("A", .number($0.A)), ("B", .number($0.B)), ("C", .number($0.C)), ("comment", .string($0.comment)), ("text", .string($0.text))]) })])
    }

    public struct Mark: Equatable, Sendable {
        public var mark: Int
        public var met, missed, evidence, next: [String]
        init(_ m: JSONValue) { mark = m.int("mark") ?? 0; met = m.saidAll("met"); missed = m.saidAll("missed"); evidence = m.saidAll("evidence"); next = m.saidAll("next") }
        var json: JSONValue { .object([("mark", .int(mark)), ("met", .texts(met)), ("missed", .texts(missed)), ("evidence", .texts(evidence)), ("next", .texts(next))]) }
    }
    public struct Grade: Equatable, Sendable {
        public var A, B, C: Mark
        public var textType, overall: String
        public var applied: [String]
        public var mistakes: [SpanishCheck.LogMistake]
        public var total: Int
        public func mark(_ key: String) -> Mark { key == "A" ? A : key == "B" ? B : C }
        var json: JSONValue {
            .object([("A", A.json), ("B", B.json), ("C", C.json), ("textType", .string(textType)), ("overall", .string(overall)), ("applied", .texts(applied)),
                     ("mistakes", .array(mistakes.map(\.json))), ("total", .int(total))])
        }
    }

    /// The model's reading, with the examiners' caps and deductions applied (each one noted).
    public static func readGrade(_ ans: JSONValue?, count: Count?) -> Grade? {
        // (no count: nothing to say about its paragraphs)
        let g = SpanishRules.ask("readGrade", ["answer": ans ?? .null, "count": (count ?? Count(counted: 0, paragraphs: 2)).json])
        guard let a = g["A"], let b = g["B"], let c = g["C"] else { return nil }
        return Grade(A: Mark(a), B: Mark(b), C: Mark(c), textType: g.said("textType"), overall: g.said("overall"), applied: g.saidAll("applied"),
                     mistakes: g.rows("mistakes").map(SpanishCheck.LogMistake.init), total: g.int("total") ?? 0)
    }

    // MARK: a teacher-marked sample: samples/<name>.md, front matter A, B, C, comment; the piece below

    public static func parseSample(_ text: String) -> Sample? {
        let x = SpanishRules.ask("sample", ["text": .string(text)])
        guard let a = x["A"]?.number, let b = x["B"]?.number, let c = x["C"]?.number else { return nil }
        return Sample(A: a, B: b, C: c, comment: x.said("comment"), prompt: "", text: x.said("text"))
    }

    // MARK: a piece: writing/<YYYY-MM-DD> <slug>.md, the marks in front matter, the text, then the feedback

    /// `guide`: the text type guide it was marked against (its slug); `paper`: the practice paper the piece was one task of (its id, "A"
    /// or "B", the minutes it took)
    public static func pieceFile(prompt: Prompt, text: String, count: Count, grade: Grade, day: String, guide: String = "", paper: (id: String, task: String, minutes: Int?)? = nil) -> String {
        let p: JSONValue = paper.map { .object([("id", .string($0.id)), ("task", .string($0.task)), ("minutes", $0.minutes.map { .int($0) } ?? .null)]) } ?? .null
        return SpanishRules.text("pieceFile", ["prompt": prompt.json, "text": .string(text), "count": count.json, "grade": grade.json, "day": .string(day), "guide": .string(guide), "paper": p])
    }

    /// A piece's front matter, for the list of pieces under a prompt.
    public struct PieceInfo: Equatable, Sendable {
        public var path, prompt, written: String
        public var words: Int
        public var total: Int?
        /// a practice paper's piece: the paper's id, its task (A or B) and the minutes the paper took
        public var paper = "", task = ""
        public var minutes: Int?
        public init(path: String, prompt: String, written: String, words: Int, total: Int?, paper: String = "", task: String = "", minutes: Int? = nil) {
            self.path = path; self.prompt = prompt; self.written = written; self.words = words; self.total = total; self.paper = paper; self.task = task; self.minutes = minutes
        }
    }
    public static func pieceInfo(_ text: String, path: String) -> PieceInfo? {
        let x = SpanishRules.ask("pieceHead", ["text": .string(text), "path": .string(path)])
        guard x.object != nil else { return nil }
        return PieceInfo(path: path, prompt: x.said("prompt"), written: x.said("written"), words: x.int("words") ?? 0, total: x.int("total"), paper: x.said("paper"), task: x.said("task"), minutes: x.int("minutes"))
    }
}

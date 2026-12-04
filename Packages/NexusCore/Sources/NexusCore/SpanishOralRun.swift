import Foundation

/// A practice oral with the examiner on the iPad and iPhone: the pure half (the app's half is Sources/Spanish/OralPracticeView). The
/// same oral as the laptop's (nexus `desktop/src/screens/study/OralRun.tsx`, its rules in `renderer/src/spanishoral.js` and
/// `spanishoralgrade.js`, ported here word for word): two pictures from the themes the units covered, the preset's timings, the
/// examiner's question prompt (Haiku), the questions Nexus asks when no model answers, and the oral.yaml the laptop reads. Marking
/// is the laptop's own `oralMark`, run here through the backend.
public enum OralRun {
    /// The timings in seconds: the teacher's summative and the IB's.
    public struct Preset: Equatable, Sendable {
        public let id, label: String
        public let prep: Int
        public let p1, p2, p3: (min: Int, max: Int)
        public func part(_ n: Int) -> (min: Int, max: Int) { n == 1 ? p1 : n == 2 ? p2 : p3 }
        public static func == (a: Preset, b: Preset) -> Bool { a.id == b.id }
    }
    public static let presets: [Preset] = [
        Preset(id: "missk", label: "Miss K's summative", prep: 600, p1: (60, 90), p2: (120, 180), p3: (120, 180)),
        Preset(id: "ib", label: "IB oral", prep: 900, p1: (60, 120), p2: (180, 240), p3: (180, 240)),
    ]
    public static func preset(_ id: String) -> Preset { presets.first { $0.id == id } ?? presets[0] }
    public static let notesMax = 10

    /// A picture in the bank (the backend's `oral` answer's `bank`).
    public struct Pic: Equatable, Sendable, Identifiable {
        public var file, path, theme, topic, label, about: String
        public var uses: Int
        public var tagged: Bool
        public var id: String { file }
        public init(file: String, path: String = "", theme: String = "", topic: String = "", label: String = "", about: String = "", uses: Int = 0, tagged: Bool = false) {
            self.file = file; self.path = path; self.theme = theme; self.topic = topic; self.label = label; self.about = about; self.uses = uses; self.tagged = tagged
        }
    }
    /// One of the questions in questions.yaml: part "2", "3" or "any"; source teacher or claude.
    public struct BankQ: Equatable, Sendable {
        public var id, text, theme, part, source: String
        public init(id: String, text: String, theme: String = "", part: String = "any", source: String = "teacher") { self.id = id; self.text = text; self.theme = theme; self.part = part; self.source = source }
    }
    /// A question asked: its words, the English, its aim, the teacher's question it came from, and who wrote it (teacher, claude, nexus).
    public struct Q: Equatable, Sendable {
        public var q, gloss, aim, from, by: String
        public init(q: String, gloss: String = "", aim: String = "", from: String = "", by: String = "nexus") { self.q = q; self.gloss = gloss; self.aim = aim; self.from = from; self.by = by }
    }
    public struct Turn: Equatable, Sendable { public var q, a: String; public init(q: String, a: String) { self.q = q; self.a = a } }
    /// One answer's recording: part, file (beside oral.yaml), length, the question it answers, who asked, and what was heard.
    public struct Seg: Equatable, Sendable {
        public var part: Int; public var file: String; public var ms: Int; public var q, by, heard: String
        public init(part: Int, file: String, ms: Int, q: String = "", by: String = "", heard: String = "") { self.part = part; self.file = file; self.ms = ms; self.q = q; self.by = by; self.heard = heard }
    }

    public static func label(_ p: Pic) -> String { SpanishOral.labelFor(.init(file: p.file, theme: p.theme, topic: p.topic, label: p.label, about: p.about)) }

    /// The two pictures an oral offers: tagged ones from the covered themes, two different themes when it can, the least used first
    /// (the theme taught now a little ahead; ties broken by `rand`). Fewer than two candidates: what there is.
    public static func pickTwo(_ pics: [Pic], covered: [(id: String, now: Bool)], rand: () -> Double = { Double.random(in: 0..<1) }) -> [Pic] {
        let ok = Set(covered.map(\.id)), now = Set(covered.filter(\.now).map(\.id))
        let cand = pics.filter { $0.tagged && (ok.isEmpty || ok.contains($0.theme)) }
        let sorted = cand.map { p in (Double(p.uses * 10) - (now.contains(p.theme) ? 3 : 0) + rand(), p) }.sorted { $0.0 < $1.0 }.map(\.1)
        guard let first = sorted.first else { return [] }
        let second = sorted.first { $0 != first && $0.theme != first.theme } ?? sorted.first { $0 != first }
        return second.map { [first, $0] } ?? [first]
    }

    /// Part 3's theme: a covered theme that isn't the picture's (rand breaks ties); none covered: any other.
    public static func otherTheme(covered: [String], not theme: String, rand: () -> Double = { Double.random(in: 0..<1) }) -> String {
        let all = SpanishOral.themes.map(\.id)
        let pool = (covered.isEmpty ? all : covered).filter { $0 != theme }
        guard !pool.isEmpty else { return all.first { $0 != theme } ?? "experiencias" }
        return pool.map { ($0, rand()) }.min { $0.1 < $1.1 }!.0
    }

    /// The questions for a theme and part, the teacher's first.
    public static func questionsFor(_ qs: [BankQ], theme: String, part: Int) -> [BankQ] {
        let fit = qs.filter { (theme.isEmpty || $0.theme.isEmpty || $0.theme == theme) && ($0.part == "any" || $0.part == String(part)) }
        return fit.filter { $0.source == "teacher" } + fit.filter { $0.source != "teacher" }
    }
    /// Where questions come from: the setting, unless the teacher has none (then Claude's own).
    public static func sourceFor(_ want: String, teacherCount: Int) -> String {
        let s = ["pick", "teacher", "style", "claude"].contains(want) ? want : "pick"
        return teacherCount > 0 ? s : "claude"
    }

    public static let examinerSystem = "You are the examiner in an IB Spanish ab initio individual oral, talking to a student in his last year of school. You ask one short, clear question at a time in simple Spanish (tú), the way a friendly teacher would, and never correct or praise the student mid-oral."
    public static let questionSchema = #"{"type":"object","additionalProperties":false,"required":["question","gloss","aim","from"],"properties":{"question":{"type":"string","description":"The question, in Spanish, one sentence, at ab initio level."},"gloss":{"type":"string","description":"The same question in English (shown only if the student asks)."},"aim":{"type":"string","enum":["simple","challenging","follow-up","opinion","culture"]},"from":{"type":"string","description":"The id of the teacher's question it uses, or \"\" for a new one."}}}"#
    static let partAim = [
        2: "Part 2: questions about the picture and its theme. Start from something the student said or missed in the presentation (an implicit detail, the culture link, an opinion), then go from simple questions to more challenging ones (why, compare, what would you do).",
        3: "Part 3: a general conversation on another theme, unrelated to the picture. Start simple (their own life), then move to opinions, comparisons, the past and the future.",
    ]

    /// The examiner's next question, asked of Haiku (the laptop's words), with the schema its answer follows.
    public static func questionPrompt(part: Int, picture: Pic?, theme: String, otherTheme: String, presentation: String, turns: [Turn], questions: [BankQ],
                                      source: String, taught: [String], followUp: Bool) -> String {
        let t = part == 3 ? otherTheme : theme
        let hers = questions.filter { $0.source == "teacher" }
        let name = SpanishOral.themeName(t)
        var lines = ["(Nexus Spanish oral question)", "", "Ask the next question of Part \(part) of the oral.", partAim[part] ?? partAim[3]!, "",
                     "The theme for this part: \(name.isEmpty ? "any theme the student has studied" : name).",
                     picture.map { "The picture: \(label($0))\($0.about.isEmpty ? "" : " (what is in it: \($0.about))")." } ?? "",
                     taught.isEmpty ? "" : "Grammar the student has been taught (keep questions to these tenses): \(taught.joined(separator: ", ")).",
                     presentation.isEmpty ? "" : "## The presentation (Part 1, as heard)\n\(presentation)",
                     turns.isEmpty ? "" : "## The conversation so far\n" + turns.map { "Examiner: \($0.q)\nStudent: \($0.a.isEmpty ? "(no answer)" : $0.a)" }.joined(separator: "\n"),
                     followUp ? "Ask a follow-up to the student's last answer: about something they said, to get them to develop it (why, an example, more detail)." : "Ask a new question that moves the conversation on; do not repeat an earlier question."]
        if (source == "pick" || source == "teacher") && !hers.isEmpty {
            lines.append("## The teacher's questions (use one of these, by id; you may adapt its wording to follow on from the answer)")
            lines += hers.map { "\($0.id): \($0.text)" }
        } else if source == "style" && !hers.isEmpty {
            lines.append("## The teacher's questions (write a NEW question in the same style and level; do not reuse these)")
            lines += hers.map { "- \($0.text)" }
        } else {
            lines.append("Write your own question (from: \"\").")
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n") + "\n\nAnswer with only one JSON object shaped by this JSON schema:\n" + questionSchema
    }

    /// The first JSON object in a reply.
    public static func jsonIn(_ reply: String) -> JSONValue? {
        guard let a = reply.firstIndex(of: "{"), let b = reply.lastIndex(of: "}"), a < b else { return nil }
        return try? JSONValue.parse(String(reply[a...b]))
    }

    /// Haiku's answer as a question: made a question in Spanish punctuation; its teacher's question kept only when it is one.
    public static func readQuestion(_ ans: JSONValue?, questions: [BankQ]) -> Q? {
        guard var q = ans?["question"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty else { return nil }
        q = q.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”"))
        if !q.contains("?") && !q.contains("¿") {
            if q.hasSuffix(".") || q.hasSuffix("!") { q.removeLast() }
            q = "¿" + q + "?"
        } else if q.hasSuffix("?") && !q.contains("¿") { q = "¿" + q }
        let from = questions.contains { $0.id == ans?["from"]?.string } ? ans?["from"]?.string ?? "" : ""
        return Q(q: q, gloss: ans?["gloss"]?.string ?? "", aim: ans?["aim"]?.string ?? "", from: from, by: from.isEmpty ? "claude" : "teacher")
    }

    /// Source teacher: the next of her questions for the part and theme not yet asked; none left: nil (Claude is asked).
    public static func teacherQuestion(_ qs: [BankQ], theme: String, part: Int, asked: [String]) -> Q? {
        let c = qs.first { $0.source == "teacher" && !asked.contains($0.id) && ($0.part == "any" || $0.part == String(part)) && ($0.theme.isEmpty || theme.isEmpty || $0.theme == theme) }
        return c.map { Q(q: $0.text, from: $0.id, by: "teacher") }
    }

    static let fallback: [String: [String]] = [
        "2": ["¿Por qué elegiste esta foto?", "¿Qué crees que pasa justo antes de la foto?", "¿Te gustaría estar en este lugar? ¿Por qué?", "¿Hay algo parecido en tu país?", "¿Qué hiciste la última vez que estuviste en un lugar así?"],
        "identidades": ["¿Cómo eres tú?", "¿Qué haces para estar sano?", "¿Cuál es tu comida favorita y por qué?", "¿Cómo es tu mejor amigo?"],
        "experiencias": ["¿Qué haces normalmente los fines de semana?", "¿Adónde fuiste de vacaciones el año pasado?", "¿Cuál es tu fiesta favorita?", "¿Qué vas a hacer este verano?"],
        "ingenio": ["¿Cuántas horas usas el móvil cada día?", "¿Qué tipo de películas te gustan?", "¿Cómo vas al colegio?", "¿La tecnología es buena para los jóvenes?"],
        "organizacion": ["¿Cómo es tu colegio?", "¿Qué quieres estudiar en el futuro?", "¿Cómo es tu barrio?", "¿Te gustaría trabajar en otro país?"],
        "planeta": ["¿Qué haces para proteger el medio ambiente?", "¿Qué tiempo hace hoy?", "¿Prefieres la ciudad o el campo?"],
    ]
    /// When no model can be reached: plain questions by part and theme, so the oral goes on.
    public static func fallbackQuestion(part: Int, theme: String, asked: [String]) -> Q {
        let pool = part == 2 ? fallback["2"]! : fallback[theme] ?? fallback["experiencias"]!
        return Q(q: pool.first { !asked.contains($0) } ?? pool[0], by: "nexus")
    }

    /// The oral's file name for one answer: part1, part2-1, part3-2… (.m4a)
    public static func file(part: Int, n: Int) -> String { part == 1 ? "part1.m4a" : "part\(part)-\(n).m4a" }

    /// oral.yaml for a practice oral done here, as the laptop writes one (marks come later, from oralMark).
    public static func oralYAML(id: String, kind: String, preset: String, mode: String, started: String, image: String, theme: String, otherTheme: String,
                                offered: [String], notes: String, source: String, segments: [Seg], device: String) -> String {
        var pairs: [YValue.YPair] = [.init("id", .string(id)), .init("kind", .string(kind)), .init("preset", .string(preset)), .init("mode", .string(mode)), .init("started", .string(started))]
        if !image.isEmpty { pairs.append(.init("image", .string(image))) }
        if !theme.isEmpty { pairs.append(.init("theme", .string(theme))) }
        if !otherTheme.isEmpty { pairs.append(.init("otherTheme", .string(otherTheme))) }
        if !offered.isEmpty { pairs.append(.init("offered", .list(offered.map { .string($0) }))) }
        if !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { pairs.append(.init("notes", .string(notes))) }
        pairs.append(.init("source", .string(source)))
        if !segments.isEmpty {
            pairs.append(.init("segments", .list(segments.map { s in
                var p: [YValue.YPair] = [.init("part", .int(s.part)), .init("file", .string(s.file)), .init("ms", .int(s.ms))]
                if !s.q.isEmpty { p.append(.init("q", .string(s.q))) }
                if !s.by.isEmpty { p.append(.init("by", .string(s.by))) }
                if !s.heard.isEmpty { p.append(.init("heard", .string(s.heard))) }
                return .map(p)
            })))
        }
        pairs.append(.init("from", .string(device)))
        return "# A practice oral (Spanish › Oral), done on the \(device). segments: what you said in each part (heard: what you meant, as the\n"
            + "# \(device)'s own speech recognition wrote it); marks and the feedback come from the marking (feedback.md beside this file).\n"
            + YValue.map(pairs).yaml
    }
}

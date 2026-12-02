import Foundation

/// A practice Paper 1, as the laptop sits it (nexus desktop/backend/src/spanishtutor.rs `draw_paper`, `prompts_ask`,
/// `add_claude_prompts`, `course_line`): three prompts for Task A and three for Task B drawn from prompts.yaml, Claude's practice
/// prompts (marked `by: claude`), and the line that keeps the marking's advice to what has been taught.
public enum SpanishPaper {
    /// The kinds of text a prompt offers, from the text type guides whose names it uses: (personal, professional or mass media).
    /// A prompt that names none could be either.
    public static func kinds(_ p: SpanishGrade.Prompt, guides: [SpanishTextTypes.Guide]) -> (personal: Bool, media: Bool) {
        let types = p.types.map { $0.lowercased() }
        let groups = guides.filter { g in
            (g.matches + [g.title]).contains { m in
                let m = m.lowercased()
                return !m.isEmpty && types.contains { $0.contains(m) || m.contains($0) }
            }
        }.map(\.group)
        if groups.isEmpty { return (true, true) }
        return (groups.contains("personal"), groups.contains { $0 != "personal" })
    }

    /// A number from the seed for each place, to shuffle by (splitmix64, as the laptop's).
    public static func mix(_ seed: UInt64, _ i: UInt64) -> UInt64 {
        var z = seed &+ ((i &+ 1) &* 0x9E37_79B9_7F4A_7C15)
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Three prompts for Task A and three for Task B, none in both: the ones not written yet first, then the teacher's before
    /// Claude's, shuffled by the seed; Task A wants personal texts and Task B professional or mass media ones, from different units
    /// (each rule let go in turn when there are too few).
    public static func draw(_ prompts: [SpanishGrade.Prompt], pieces: [SpanishGrade.PieceInfo], guides: [SpanishTextTypes.Guide], seed: UInt64) -> (a: [SpanishGrade.Prompt], b: [SpanishGrade.Prompt]) {
        let written = Set(pieces.map(\.prompt))
        let order = prompts.enumerated().map { (i, p) in (w: written.contains(p.id), c: p.by == "claude", r: mix(seed, UInt64(i)), p: p) }
            .sorted { ($0.w ? 1 : 0, $0.c ? 1 : 0, $0.r) < ($1.w ? 1 : 0, $1.c ? 1 : 0, $1.r) }
        var taken = Set<String>()
        func pick(_ want: ((personal: Bool, media: Bool)) -> Bool) -> [SpanishGrade.Prompt] {
            var out: [SpanishGrade.Prompt] = []
            for pass in 0..<3 {
                for x in order where out.count < 3 {
                    let p = x.p
                    if taken.contains(p.id) { continue }
                    let sameUnit = !p.unit.isEmpty && out.contains { $0.unit == p.unit }
                    if (pass < 2 && !want(kinds(p, guides: guides))) || (pass == 0 && sameUnit) { continue }
                    taken.insert(p.id)
                    out.append(p)
                }
            }
            return out
        }
        let a = pick { $0.personal }
        let b = pick { $0.media }
        return (a, b)
    }

    /// What the course has and hasn't taught, for the advice in a marking (the marks stay the examiner's).
    public static func courseLine(_ status: [String: String]) -> String {
        let of = { (id: String) in status[id] ?? Spanish.courseStatus[id] ?? "taught" }
        let notYet = Spanish.skills.filter { of($0.id) == "not-yet" }.map(\.name)
        let again = Spanish.skills.filter { of($0.id) == "reteach" }.map(\.name)
        var l = ["## What the student has been taught", "Mark exactly as an examiner would: the marks do not change for what was or wasn't taught. But every \"next\" step and the overall advice use only grammar the student has been taught, so they can act on it in the exam."]
        if !notYet.isEmpty { l.append("Not taught yet (never suggest them; mark them only when they are used and wrong): \(notYet.joined(separator: ", ")).") }
        if !again.isEmpty { l.append("Being taught again (suggest only in simple forms): \(again.joined(separator: ", ")).") }
        return l.joined(separator: "\n")
    }

    public static let promptsSystem = "You write practice prompts for IB Language ab initio Paper 1 (writing) in Spanish, exactly in the style of the real papers: a short situation the student can relate to, what to write and for whom, and the text types they may choose from. You never write the answer."

    /// What Claude is asked for n practice prompts: on the units covered, half personal and half professional or mass media.
    public static func promptsAsk(n: Int, prompts: [SpanishGrade.Prompt], units: [Spanish.Unit], guides: [SpanishTextTypes.Guide], course: String) -> String {
        let covered = units.filter { $0.status != "not-yet" }.map { "\($0.code) \($0.title)" }
        let mine = prompts.filter { $0.by != "claude" }
        var l = ["(Nexus Spanish prompts)", "",
                 "Write \(n) new practice prompts for IB Spanish ab initio Paper 1. Half are for personal texts (Task A style: an email or letter to a friend, a blog, a diary, a message…), half for professional or mass media texts (Task B style: a formal email or letter, an article, a brochure, a speech, an interview, a review…).",
                 "Each prompt: two to four short sentences in Spanish, as the IB writes them (the situation, what to write and to whom, two or three things to include), in Spanish a student at the end of ab initio reads easily. Three text types offered for each, the IB way, as a list at the end (\"Tipos de texto: …\").",
                 "Every prompt on a different unit below; no prompt like one already set. Each must be answerable well in 70 to 150 words with the grammar the student has been taught.", "",
                 "## The units covered\n" + (covered.isEmpty ? "(none listed: use the IB themes identities, experiences, human ingenuity, social organisation)" : covered.joined(separator: "\n")), "",
                 "## The text types (use these names)\n" + guides.map { "- \($0.title) (\($0.group))" }.joined(separator: "\n"), ""]
        if !course.isEmpty { l += [course, ""] }
        if !mine.isEmpty { l.append("## The teacher's prompts (match their style and level)\n" + mine.prefix(6).map { "- " + $0.text }.joined(separator: "\n") + "\n") }
        if !prompts.isEmpty { l.append("## Already set (do not repeat)\n" + prompts.map { "- " + ($0.text.components(separatedBy: "\n").first ?? "") }.joined(separator: "\n") + "\n") }
        l.append(#"Answer with one ```json block: {"prompts": [{"text": "the prompt, with its Tipos de texto line", "unit": "the unit's code", "kind": "personal | professional or mass media"}]}"#)
        return l.joined(separator: "\n")
    }

    /// Claude's prompts as new entries for prompts.yaml (by: claude, the text types read off the words): ids c-<day>-<n>.
    public static func claudePrompts(_ ans: JSONValue?, existing: [SpanishGrade.Prompt], day: String) -> [SpanishGrade.Prompt] {
        let base = "c-" + day.replacingOccurrences(of: "-", with: "")
        var all = existing, out: [SpanishGrade.Prompt] = []
        for p in ans?["prompts"]?.array ?? [] {
            let text = (p["text"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if text.count < 20 || all.contains(where: { $0.text == text }) { continue }
            var n = 1
            while all.contains(where: { $0.id == "\(base)-\(n)" }) { n += 1 }
            let q = SpanishGrade.Prompt(id: "\(base)-\(n)", text: text, unit: p["unit"]?.string ?? "", types: SpanishGrade.typesIn(text), source: "Claude's practice prompt", added: day, by: "claude")
            all.append(q); out.append(q)
        }
        return out
    }
}

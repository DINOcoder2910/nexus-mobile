import Foundation

/// A practice Paper 1, as the laptop sits it (SpanishRules: nexus desktop/backend/src/spanishtutor.rs `draw_paper`, `prompts_ask`,
/// `add_claude_prompts`, `course_line`): three prompts for Task A and three for Task B drawn from prompts.yaml, Claude's practice
/// prompts (marked `by: claude`), and the line that keeps the marking's advice to what has been taught.
public enum SpanishPaper {
    static func json(_ guides: [SpanishTextTypes.Guide]) -> JSONValue {
        .array(guides.map { .object([("slug", .string($0.slug)), ("title", .string($0.title)), ("group", .string($0.group)), ("matches", .texts($0.matches))]) })
    }

    /// Three prompts for Task A and three for Task B, none in both: the ones not written yet first, then the teacher's before
    /// Claude's, shuffled by the seed; Task A wants personal texts and Task B professional or mass media ones, from different units
    /// (each rule let go in turn when there are too few).
    public static func draw(_ prompts: [SpanishGrade.Prompt], pieces: [SpanishGrade.PieceInfo], guides: [SpanishTextTypes.Guide], seed: UInt64) -> (a: [SpanishGrade.Prompt], b: [SpanishGrade.Prompt]) {
        let r = SpanishRules.ask("drawPaper", ["prompts": .array(prompts.map(\.json)), "pieces": .array(pieces.map { .object([("prompt", .string($0.prompt))]) }),
                                               "guides": json(guides), "seed": .string(String(seed))]).array ?? []
        let of = { (i: Int) in r.count > i ? (r[i].array ?? []).map(SpanishGrade.Prompt.init) : [] }
        return (of(0), of(1))
    }

    /// What the course has and hasn't taught, for the advice in a marking (the marks stay the examiner's).
    public static func courseLine(_ status: [String: String]) -> String { SpanishRules.text("courseLine", ["status": .words(status)]) }

    public static let promptsSystem = SpanishRules.facts.said("promptsSystem")

    /// What Claude is asked for n practice prompts: on the units covered, half personal and half professional or mass media.
    public static func promptsAsk(n: Int, prompts: [SpanishGrade.Prompt], units: [Spanish.Unit], guides: [SpanishTextTypes.Guide], course: String) -> String {
        SpanishRules.text("promptsAsk", ["n": .int(n), "prompts": .array(prompts.map(\.json)), "guides": json(guides), "course": .string(course),
                                         "units": .array(units.map { .object([("code", .string($0.code)), ("title", .string($0.title)), ("status", .string($0.status))]) })])
    }

    /// Claude's prompts as new entries for prompts.yaml (by: claude, the text types read off the words): ids c-<day>-<n>.
    public static func claudePrompts(_ ans: JSONValue?, existing: [SpanishGrade.Prompt], day: String) -> [SpanishGrade.Prompt] {
        (SpanishRules.ask("claudePrompts", ["answer": ans ?? .null, "prompts": .array(existing.map(\.json)), "day": .string(day)]).array ?? []).map(SpanishGrade.Prompt.init)
    }
}

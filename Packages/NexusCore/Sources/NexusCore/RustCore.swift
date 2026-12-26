import Foundation
import NexusRust

/// The shared Rust core (nexus `core/`, the code the laptop's new app runs) as NexusCore uses it. Packages/NexusCore/Rust holds a copy
/// (tools/rust-core/copy.sh) that CI builds for the iPad, the simulator and the Mac; NexusRust is the Swift UniFFI wrote for it. Most
/// answers cross as JSON text, the same shapes the laptop's backend hands its screens, and are read into NexusCore's types here.
public enum RustCore {
    /// Which core this build carries, e.g. "nexus-core 0.1.0 (d82054f)".
    public static var version: String { coreVersion() }

    static func json(_ text: String) -> JSONValue? { try? JSONValue.parse(text) }

    /// The core's `[{"problem", "text"}]`.
    static func problems(_ text: String) -> [(problem: String, text: String)] {
        (json(text)?.array ?? []).map { ($0["problem"]?.string ?? "", $0["text"]?.string ?? "") }
    }

    /// The core's events (a JSON array of `{"say", "n"}`, `{"step"}` and `{"drawing"}`) as TutorEvents. A step the core passed is read into a
    /// TutorStep by TutorSteps.check, which keeps a clean step as it is; one the iPad can't draw goes to `refused`.
    static func events(_ text: String, refused: inout [(problem: String, text: String)]) -> [TutorEvent] {
        var out: [TutorEvent] = []
        for e in json(text)?.array ?? [] {
            if let s = e["say"]?.string { out.append(.say(s, n: Int(e["n"]?.number ?? 0))); continue }
            if let t = e["drawing"]?.string { out.append(.drawing(t)); continue }
            guard let raw = e["step"] else { continue }
            let r = TutorSteps.check(raw)
            if let s = r.step { out.append(.step(s)) } else { refused.append((r.problem ?? "refused", String(raw.text.prefix(200)))) }
        }
        return out
    }

    // MARK: the tutor

    /// One drawing step as Claude wrote it: the clean step (the laptop's shape) or why it is left out.
    public static func checkStep(_ raw: JSONValue) -> (step: JSONValue?, problem: String?) {
        let r = tutorCheckStep(raw: raw.text)
        return (r.step.flatMap { json($0) }, r.problem)
    }

    /// What the voice says for one piece of prose (markdown taken out).
    public static func speakable(_ text: String) -> String { tutorSpeakable(text: text) }

    /// The drawing steps' guide, as the laptop sends it.
    public static var stepsPrompt: String { tutorStepsPrompt() }

    /// The iPad's and iPhone's drawing guide: the plain steps, the widgets, the live cards, `<draw>` and the quality rules.
    public static var iPadStepsPrompt: String { tutorIpadStepsPrompt() }
    /// Their tutor's whole system prompt (nexus core tutor/prompt.rs), and the laptop's.
    public static func iPadSystemPrompt(name: String) -> String { tutorIpadSystemPrompt(name: name) }
    public static func systemPrompt(name: String, stepsGuide: String?) -> String { tutorSystemPrompt(name: name, stepsGuide: stepsGuide) }
    /// A turn's `<live-models>` block, of the lines the live page gives of its models: the subject's own ("" for none).
    public static func liveModels(_ lines: [String], subject: String?) -> String { tutorLiveModels(lines: lines, subject: subject) }
    /// What Claude is asked to mend a drawing it wrote, and the code in its answer (nil when there is none in it).
    public static func drawFixPrompt(code: String, problem: String) -> (system: String, ask: String) {
        let p = tutorDrawFixPrompt(code: code, problem: problem)
        return (p.first ?? "", p.last ?? "")
    }
    public static func drawFixed(_ reply: String) -> String? { tutorDrawFixed(reply: reply) }
    /// The Spanish tutor's opening (who it is, how it teaches) and how its message is drawn, the laptop's words.
    public static let spanishTutor: (lead: String, parts: String) = { let p = tutorSpanishPrompt(); return (p.first ?? "", p.last ?? "") }()
    /// The recipes kept in the data folder: `keepRecipes` tells the core of the file's text, and Demos and the turn's list have them.
    public static let recipesFile = ToolCatalog.dir + "/tutor-recipes.json"
    public static func keepRecipes(_ file: String?) { tutorRecipesKept(file: file ?? "") }

    /// Which model answers on Auto (the laptop's rule, dev/shared/tutor autoModel): Opus for a worked solution, an exam question,
    /// Check my work or a picture of a question; else Sonnet.
    public static func autoModel(words: String, check: Bool, image: Bool) -> String { tutorAutoModel(words: words, check: check, image: image) }

    // MARK: the recipe banks (nexus core tutor/recipes.rs: the laptop's built-in recipes, less any with a 3D model file, and the kept ones)

    /// One recipe as Demos lists it.
    public struct Recipe: Equatable, Identifiable {
        public var name: String
        public var about: String
        /// chemistry, maths, physics, engineering or economics
        public var subject: String?
        public var id: String { name }
    }
    /// The bank a board belongs to by its path (a folder named for a subject: "Chemistry HL/…" chemistry), nil for none.
    public static func recipeSubject(path: String) -> String? { tutorRecipeSubject(path: path) }
    /// What Demos lists: the recipes the iPad plays, the subject's banks first.
    public static func recipeDemos(subject: String?) -> [Recipe] {
        (json(tutorRecipeDemos(subject: subject))?["recipes"]?.array ?? []).compactMap { r in
            guard let n = r["name"]?.string else { return nil }
            return Recipe(name: n, about: r["about"]?.string ?? "", subject: r["subject"]?.string)
        }
    }
    /// A turn's `<recipes>` block: the board's subject's recipes (all of them for none).
    public static func recipeListing(subject: String?) -> String { tutorRecipeListing(subject: subject) }
    /// Text of a reply with its whole recipe steps written out as their sentences and steps.
    public static func expandRecipes(_ text: String) -> String { text.contains("\"recipe\"") ? tutorRecipeExpand(text: text) : text }
    /// A recipe played as a reply would have written it ("" when there is none of that name).
    public static func playRecipe(_ name: String, id: String) -> String { tutorRecipePlay(name: name, id: id, args: "") }

    // MARK: Check my maths

    /// Lines of working checked by the computer (the core's tutor/maths.rs), never guessed by a model: each written line against the
    /// one before, the first slip, and the first equation's solutions.
    public struct Maths: Equatable {
        public struct Line: Equatable {
            /// true follows from the line before, false the slip, nil not read or nothing to compare with
            public var ok: Bool?
            /// in words, for the tutor and the screen
            public var why: String
        }
        /// one a line as written; nil for a blank line
        public var lines: [Line?]
        /// the first slip's line (counting blank ones), or nil when every line follows
        public var first: Int?
        /// the first equation's solutions, e.g. "x = 0 or x = 4"
        public var answer: String?

        /// The first slip counted as the student counts lines (blank ones left out), from 1.
        public var firstWritten: Int? { first.map { f in lines.prefix(f + 1).filter { $0 != nil }.count } }
        /// Something was read and compared.
        public var compared: Bool { lines.contains { $0?.ok != nil } }
    }

    public static func checkMaths(_ lines: [String]) -> Maths {
        let m = mathsCheck(lines: lines)
        return Maths(lines: m.lines.map { l in l.map { Maths.Line(ok: $0.ok, why: $0.why) } }, first: m.first.map { Int($0) }, answer: m.answer)
    }

    // MARK: capture and study cards

    /// The capture line as the laptop reads it (the core's capture.rs): `{kind, ok, title, facts, subtasks, flags, match, spans}`,
    /// positions in UTF-16 units. `ignore`: JSON `[{start, end, kind}]`, the parts taken back; `commands` false: / and > are text.
    public static func capture(_ text: String, today: String, plan: String? = nil, workstreamTags: [String] = [], ignore: String = "[]",
                               commands: Bool = true) -> JSONValue {
        json(captureParse(text: text, today: today, plan: plan, workstreamTags: workstreamTags, ignore: ignore, commands: commands)) ?? .null
    }

    /// A study card (`{state, due, s, d, reps, lapses, last}`) after a grade, 1 Again .. 4 Easy, the day starting at `dayStart`.
    public static func review(card: JSONValue, grade: Int, now: Int64, dayStart: Int) -> JSONValue {
        useZone(FSRS.timeZone)
        return json(fsrsReview(card: card.text, grade: UInt8(max(1, min(4, grade))), nowMs: now, dayStart: UInt32(max(0, dayStart)))) ?? .null
    }

    /// What each grade would do now: `[{g, label, due, in}]`.
    public static func preview(card: JSONValue, now: Int64, dayStart: Int) -> JSONValue {
        useZone(FSRS.timeZone)
        return json(fsrsPreview(card: card.text, nowMs: now, dayStart: UInt32(max(0, dayStart)))) ?? .null
    }

    // MARK: the device's time zone

    /// Foundation's zone, for the core to count days in (it can't count on finding the system's zone files on iOS).
    final class Zone: HostZone, @unchecked Sendable {
        let tz: TimeZone
        init(_ tz: TimeZone) { self.tz = tz }
        func offsetAt(utcSeconds: Int64) -> Int32 { Int32(tz.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval(utcSeconds)))) }
    }
    static let zoneLock = NSLock()
    static var zoneNow: TimeZone?
    /// Hands the core `tz` when it isn't the one it has (FSRS.timeZone can change: the tests set it).
    public static func useZone(_ tz: TimeZone) {
        zoneLock.lock(); defer { zoneLock.unlock() }
        if zoneNow == tz { return }
        setZone(zone: Zone(tz)); zoneNow = tz
    }
}

/// The tutor's reply, read as it streams in by the shared Rust core (tutor/reply.rs, what the laptop's new app runs). Claude writes
/// what it says as plain prose and each drawing step as `<step>{json}</step>` right after the sentence it goes with; `push` takes the
/// text in any pieces and hands back events in order (a sentence to say, or a clean step to draw), `end()` the rest. A step that
/// doesn't parse or that the core refuses is dropped and listed in `problems`. Not thread-safe on its own (BoardTutor locks it).
public final class TutorReader {
    let core = ReplyReader()
    var refused: [(problem: String, text: String)] = []

    public init() {}

    /// The steps left out and why: the core's, then any the iPad couldn't draw.
    public var problems: [(problem: String, text: String)] { RustCore.problems(core.problems()) + refused }
    /// How many sentences have been handed out.
    public var sentences: Int { Int(core.sentences()) }

    /// More of the reply -> the events it completes.
    public func push(_ piece: String) -> [TutorEvent] {
        held += piece
        let cut = Self.safeEnd(held)
        let ready = String(held[..<cut])
        held = String(held[cut...])
        return ready.isEmpty ? [] : RustCore.events(core.push(piece: RustCore.expandRecipes(ready)), refused: &refused)
    }

    /// The reply is complete: the rest of it. A step cut off by the end is dropped.
    public func end() -> [TutorEvent] {
        let rest = held
        held = ""
        let more = rest.isEmpty ? [] : RustCore.events(core.push(piece: RustCore.expandRecipes(rest)), refused: &refused)
        return more + RustCore.events(core.end(), refused: &refused)
    }

    /// Text not yet handed to the core: a step still being written (it may be a recipe, written out only once it is whole) or a tag
    /// cut off part way.
    var held = ""
    /// Where the text that can go to the core now ends: before an open `<step>`, else before a `<` with no `>` after it.
    static func safeEnd(_ s: String) -> String.Index {
        if let open = s.range(of: "<step>", options: .backwards), s.range(of: "</step>", range: open.upperBound..<s.endIndex) == nil { return open.lowerBound }
        if let lt = s.lastIndex(of: "<"), s[lt...].firstIndex(of: ">") == nil { return lt }
        return s.endIndex
    }

    /// What the voice should say for one piece of prose.
    public static func speakable(_ s: String) -> String { RustCore.speakable(s) }

    /// The UTF-16 offset just past the end of the first full sentence in `s`, or -1 (NexusCore's Swift port).
    public static func sentenceEnd(_ s: String, final: Bool = false) -> Int { SwiftTutorReader.sentenceEnd(s, final: final) }

    /// A whole reply at once.
    public static func read(_ text: String) -> (events: [TutorEvent], said: [String], steps: [TutorStep], problems: [(problem: String, text: String)]) {
        let r = TutorReader()
        let events = r.push(text) + r.end()
        let said = events.compactMap { e -> String? in if case .say(let s, _) = e { return s }; return nil }
        let steps = events.compactMap { e -> TutorStep? in if case .step(let s) = e { return s }; return nil }
        return (events, said, steps, r.problems)
    }

    /// What was spoken of a reply as written.
    public static func spoken(_ text: String) -> String { read(text).said.joined(separator: " ") }
}

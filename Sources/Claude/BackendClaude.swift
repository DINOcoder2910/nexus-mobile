import Foundation
import NexusCore

/// Claude for the laptop's backend running here (SharedBackend): its one-question jobs (englishMark, englishPlanCheck, oralMark) ask
/// through this app's own ClaudeClient, so the plan-or-API switch, the key and the hub are the same as the chat's. Installed once at
/// first use (a screen whose job asks Claude calls `install()` before starting it; the second call does nothing). In the UI check
/// (-NexusEnglishDemo, -NexusSpanishDemo, -NexusVoiceDemo) it answers made-up JSON and never calls Claude.
enum BackendClaude {
    static func install() { _ = once }
    private static let once: Void = { SharedBackend.useClaude { system, blocks, model in answer(system, blocks, model) } }()

    /// One question, blocking the backend job's thread until Claude has answered: `{"text", "model"}` or `{"error"}`.
    static func answer(_ system: String, _ blocks: String, _ model: String) -> String {
        let content: [ClaudeBlock] = ((try? JSONValue.parse(blocks))?.array ?? []).compactMap(ClaudeBlock.from)
        let box = Box()
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                let (text, used) = try await ask(system: system, content: content, model: model, part: Engines.part(ofSystem: system))
                box.out = JSONValue.object([("text", .string(text)), ("model", .string(used))]).text
            } catch {
                box.out = JSONValue.object([("error", .string((error as? ClaudeError)?.message ?? error.localizedDescription))]).text
            }
            done.signal()
        }
        done.wait()
        return box.out
    }

    /// One question from Swift (the oral's examiner) or the backend: the reply's text and the model that answered.
    static func ask(system: String, content: [ClaudeBlock], model: String, maxTokens: Int = 8192, part: String? = nil, fileID: String = #fileID) async throws -> (String, String) {
        let prompt = content.compactMap { if case .text(let t) = $0 { return t }; return nil }.joined(separator: "\n")
        if prompt.hasPrefix(MyToolTurn.mark) { return try await MyToolTurn.shared.ask(system: system, content: content, model: model) }
        if let marked = TestHooks.redPenReply(system + prompt) { return (marked, "demo") }
        if demo {
            try? await Task.sleep(for: .milliseconds(600))
            return (demoReply(prompt), "demo")
        }
        // "sonnet+web": the backend's job may search and read the web (Econ's Find examples): the API's web tools, or the relay's
        let web = model.hasSuffix("+web")
        let name = web ? String(model.dropLast(4)) : model
        var req = ClaudeRequest(model: name, system: system, messages: [ClaudeMessage(role: "user", content: content)], maxTokens: maxTokens, web: web, fileID: fileID)
        req.part = part
        let r = try await ClaudeClient.shared.stream(req, onText: { _ in })
        if r.stopped { throw ClaudeError("Claude stopped before it finished.") }
        return (r.text, r.model)
    }

    private final class Box: @unchecked Sendable { var out = "" }

    static var demo: Bool { EnglishDemo.active || SpanishDemo.active || VoiceDemo.active || SyllabusDemo.active }

    /// The UI check's answers, by the first line of the backend's prompt.
    static func demoReply(_ prompt: String) -> String {
        if let listening = ListenDemo.reply(prompt) { return listening }
        func crit(_ m: Int, _ next: String) -> String { "{\"mark\": \(m), \"met\": [\"Clear and relevant\"], \"missed\": [\"Needs more on effects\"], \"evidence\": [], \"next\": [\"\(next)\"]}" }
        if let voice = VoiceDemo.reply(prompt) { return voice }
        if prompt.contains("(Nexus syllabus)") { return SyllabusDemo.reply }
        if prompt.contains("(Nexus English grade)") {
            return "{\"A\": \(crit(4, "Say what the text means for its reader, not only what it says.")), \"B\": \(crit(3, "Name the effect of each choice you quote.")), \"C\": \(crit(4, "Group points by idea, building to the strongest.")), \"D\": \(crit(4, "Vary sentence openings.")), \"overall\": \"A focused answer with a clear line; the analysis names techniques more than it explains their effects.\", \"notes\": [], \"skills\": []}"
        }
        if prompt.contains("(Nexus English quotes)") {
            // one quote that is in the demo copy, one that isn't (the backend drops it)
            return "{\"quotes\": [{\"text\": \"They do not rebel. They do not try to get out of the coop.\", \"why\": \"The servants see what happens and still stay.\", \"themes\": [\"the Rooster Coop\"], \"characters\": [\"Balram\"], \"techniques\": [\"extended metaphor\"], \"speaker\": \"Balram\"}, {\"text\": \"Words that are not in the book at all.\", \"why\": \"x\"}]}"
        }
        if prompt.contains("(Nexus English plan check)") {
            return "{\"line\": {\"verdict\": \"workable\", \"comment\": \"The plan has a line, but say how and why the text moves the reader.\"}, \"caught\": [\"The direct address to the reader\", \"The contrast between the image and the words\"], \"missed\": [], \"shape\": \"Group by idea rather than by feature, and end on the strongest point.\", \"next\": \"Write the line as one sentence before the sections.\", \"overall\": \"A workable plan to build on.\"}"
        }
        if prompt.contains("(Nexus Spanish oral grade)") {
            return "{\"A\": \(crit(8, "Use the past tense in at least two answers.")), \"B1\": \(crit(4, "Link the picture to the culture of a Spanish-speaking country.")), \"B2\": \(crit(4, "Give a reason and an example in each answer.")), \"C\": \(crit(4, "Keep going after a short answer: add a second sentence.")), \"overall\": \"A clear presentation and short but relevant answers; develop each answer with a reason.\", \"mistakes\": [], \"sounds\": [], \"wentWell\": [\"Clear description of the picture\"], \"wentWrong\": [\"Very short answers in Part 3\"], \"drills\": [], \"skills\": [], \"parts\": []}"
        }
        if prompt.contains("(Nexus Spanish live)") {
            // a piece with "yo es" has one mistake; saying "soy" again later puts it right
            let piece = (prompt.components(separatedBy: "The new piece").last ?? "").components(separatedBy: "\n").first ?? ""
            let bad = piece.range(of: "yo es", options: .caseInsensitive) != nil
            let fixes = !bad && piece.contains("soy") && prompt.contains("should be \"soy\"")
            let marks = bad ? "[{\"said\": \"es\", \"right\": \"soy\", \"fix\": \"yo soy de\", \"skill\": \"agree.verb\", \"why\": \"yo takes soy.\"}]" : "[]"
            return "{\"english\": false, \"corrected\": \"\", \"marks\": \(marks), \"fixed\": \(fixes ? "[1]" : "[]")}"
        }
        if prompt.contains("(Nexus Spanish oral question)") {
            let qs = ["¿Por qué elegiste esta foto?", "¿Qué hiciste el fin de semana pasado?", "¿Te gustaría visitar este lugar?", "¿Qué vas a hacer este verano?"]
            let n = prompt.components(separatedBy: "Examiner:").count - 1
            return "{\"question\": \"\(qs[n % qs.count])\", \"gloss\": \"(demo)\", \"aim\": \"simple\", \"from\": \"\"}"
        }
        return "{}"
    }
}

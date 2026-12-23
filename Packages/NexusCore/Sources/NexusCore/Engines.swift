import Foundation

// What runs where, the pure half (his ask, Dec 2026: "every part picks its own engine"; the laptop's desktop/backend/src/engines.rs):
// each part of Nexus that uses Claude runs as the Plan / API switch says, or on its own pick: his plan, the API, or a model installed
// on the G14, reached through the hub. Here: the picks as they are kept, which engine a part runs on, the hub's requests to Ollama and
// what comes back. The app's Sources/Claude/EnginePicks.swift keeps the picks and lists the models; ClaudeClient asks.

/// One part's pick, as the laptop's preference `engines` has it: `{"on": "plan"|"api"|"g14", "model": "…"}`.
public struct EnginePick: Equatable, Sendable {
    public enum Place: String, Sendable { case plan, api, g14 }
    public var on: Place
    /// The G14's model by its name there; for plan and API one of Claude's (haiku, sonnet, opus), or empty: the part's own.
    public var model: String
    public init(on: Place, model: String = "") { self.on = on; self.model = model }
}

/// What one question runs on. `model` nil: the one the feature asks for.
public enum Engine: Equatable, Sendable {
    case plan(model: String?)
    case api(model: String?)
    case g14(model: String)
}

public enum Engines {
    public struct Part: Equatable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let hint: String
    }
    /// The rows of Settings › Claude › What runs where, by the laptop's ids. A new part is one line here and its id in `ClaudeRequest.part`.
    public static let parts: [Part] = [
        Part(id: "ask", name: "Quick answers", hint: "What you ask Claude, and about a PDF"),
        Part(id: "explain", name: "Tutor", hint: "Explains and draws on your board"),
        Part(id: "dictation", name: "Clean dictation", hint: "Tidies what you say"),
    ]

    /// The picks as they are kept (JSON text). A part or a place this app doesn't know is left out: that part runs as before.
    public static func read(_ text: String?) -> [String: EnginePick] {
        var out: [String: EnginePick] = [:]
        guard let text, let v = try? JSONValue.parse(text) else { return out }
        for (part, e) in v.object ?? [] {
            guard let on = EnginePick.Place(rawValue: e["on"]?.string ?? "") else { continue }
            out[part] = EnginePick(on: on, model: e["model"]?.string ?? "")
        }
        return out
    }

    public static func write(_ picks: [String: EnginePick]) -> String {
        var rows: [(String, JSONValue)] = []
        for part in picks.keys.sorted() {
            guard let p = picks[part] else { continue }
            var e: [(String, JSONValue)] = [("on", .string(p.on.rawValue))]
            if !p.model.isEmpty { e.append(("model", .string(p.model))) }
            rows.append((part, .object(e)))
        }
        return JSONValue.object(rows).text
    }

    /// The engine `part` runs on; with no part, or no pick for it, the app-wide switch.
    public static func engine(for part: String?, picks: [String: EnginePick], mode: ClaudeMode) -> Engine {
        guard let part, let p = picks[part] else { return mode == .api ? .api(model: nil) : .plan(model: nil) }
        let model: String? = p.model.isEmpty ? nil : p.model
        switch p.on {
        case .plan: return .plan(model: model)
        case .api: return .api(model: model)
        case .g14: return .g14(model: p.model)
        }
    }

    /// A pick in a row's few words.
    public static func words(_ p: EnginePick?) -> String {
        guard let p else { return "Same as above" }
        switch p.on {
        case .plan: return p.model.isEmpty ? "Plan" : "Plan · \(p.model.capitalized)"
        case .api: return p.model.isEmpty ? "API" : "API · \(p.model.capitalized)"
        case .g14: return "G14 · \(p.model)"
        }
    }

    /// The part a question from the shared backend belongs to, read from its system prompt: the backend's `dictationClean`
    /// (nexus cleanwords.rs `prompt`) asks through the app with only that and the words.
    public static func part(ofSystem system: String) -> String? {
        system.hasPrefix("You tidy dictated speech.") ? "dictation" : nil
    }
}

/// The G14's models: Ollama there, through the hub's `/v2/local` (nexus hub server.rs `LOCAL_ROUTES`).
public enum HubModels {
    public static let tagsPath = "v2/local/api/tags"
    public static let chatPath = "v2/local/api/chat"
    public static let update = "Update Nexus on the G14 to use its models."
    public static let none = "No models on the G14 yet."

    public struct Model: Equatable, Identifiable, Sendable {
        public let name: String
        public let bytes: Double
        public var id: String { name }
        public init(name: String, bytes: Double) { self.name = name; self.bytes = bytes }
        /// "3.4 GB", "14 GB"; empty when the server gives none.
        public var size: String {
            guard bytes > 0 else { return "" }
            let gb = bytes / 1e9
            return String(format: gb >= 10 ? "%.0f GB" : "%.1f GB", gb)
        }
    }

    /// The models in Ollama's answer to `/api/tags`, without those that only make embeddings; nil when it isn't such an answer.
    public static func parse(_ body: String) -> [Model]? {
        guard let v = try? JSONValue.parse(body), let list = v["models"]?.array else { return nil }
        var out: [Model] = []
        for m in list {
            guard let name = m["name"]?.string, !name.isEmpty else { continue }
            let family = m["details"]?["family"]?.string ?? ""
            if name.lowercased().contains("embed") || family.contains("bert") { continue }
            out.append(Model(name: name, bytes: m["size"]?.number ?? 0))
        }
        return out
    }

    /// Why the hub or Ollama refused, in one line. `model`: the one asked (Ollama answers 404 too, for a model it hasn't got).
    public static func problem(status: Int, body: String, model: String? = nil) -> String {
        let said = (try? JSONValue.parse(body))?["error"]?.string ?? ""
        if let model, status == 404, said.contains("model"), said.contains("not found") {
            return "\(model) isn't on the G14. Pick another in Settings › Claude."
        }
        if status == 404 || status == 403 { return update }
        if status == 401 { return "The hub refused this device's token. Check it in Settings › Sync." }
        let line = said.split(separator: "\n").first.map(String.init) ?? ""
        return line.isEmpty ? "The G14 answered with an error (\(status))." : line
    }

    /// The body of a question to `/api/chat`; throws for what Ollama can't take. `think` false: no thinking first (clean dictation).
    public static func chatBody(_ r: ClaudeRequest, model: String, stream: Bool, think: Bool? = nil) throws -> JSONValue {
        guard !model.isEmpty else { throw ClaudeError("No G14 model is picked. Pick one in Settings › Claude.") }
        if r.web { throw ClaudeError("The G14's models can't search the web. Pick your plan or the API in Settings › Claude.") }
        var messages: [JSONValue] = []
        var size = r.system.count
        var pictures = 0
        if !r.system.isEmpty { messages.append(.object([("role", .string("system")), ("content", .string(r.system))])) }
        for m in r.messages {
            var images: [JSONValue] = []
            for b in m.content {
                switch b {
                case .text: break
                case .image(_, let data): images.append(.string(data))
                case .document: throw ClaudeError("The G14's models can't read a PDF. Pick your plan or the API in Settings › Claude.")
                }
            }
            var o: [(String, JSONValue)] = [("role", .string(m.role)), ("content", .string(m.text))]
            if !images.isEmpty { o.append(("images", .array(images))) }
            messages.append(.object(o))
            size += m.text.count
            pictures += images.count
        }
        var out: [(String, JSONValue)] = [("model", .string(model)), ("messages", .array(messages)), ("stream", .bool(stream))]
        if let think { out.append(("think", .bool(think))) }
        out.append(("keep_alive", .string("30m")))
        out.append(("options", .object([("temperature", .number(0.2)), ("num_ctx", .number(Double(context(characters: size, pictures: pictures, answer: r.maxTokens))))])))
        return .object(out)
    }

    /// The room a question needs, in tokens. Ollama's own is small, and it cuts a longer question's start off without a word. In few
    /// steps, as the model loads again when it changes.
    static func context(characters: Int, pictures: Int, answer: Int) -> Int {
        let need = characters / 3 + pictures * 1500 + answer
        for step in [8192, 16_384, 32_768] where need <= step { return step }
        return 65_536
    }

    /// One line of Ollama's answer (the whole of it when it wasn't streamed).
    public enum Event: Equatable, Sendable {
        case text(String)
        case done(text: String, model: String?)
        case error(String)
        case other
    }
    public static func event(_ line: String) -> Event {
        guard let v = try? JSONValue.parse(line) else { return .other }
        if let e = v["error"]?.string { return .error(e) }
        let said = v["message"]?["content"]?.string ?? ""
        if v["done"]?.bool == true { return .done(text: said, model: v["model"]?.string) }
        return said.isEmpty ? .other : .text(said)
    }

    /// An answer without a thinking model's own notes (`<think>…</think>`; one that hasn't ended yet too).
    public static func withoutThinking(_ text: String) -> String {
        var rest = Substring(text)
        var out = ""
        if let close = rest.range(of: "</think>") {
            let open = rest.range(of: "<think>")
            if open == nil || open!.lowerBound > close.lowerBound { rest = rest[close.upperBound...] }
        }
        while let open = rest.range(of: "<think>") {
            out += rest[..<open.lowerBound]
            guard let close = rest.range(of: "</think>", range: open.upperBound..<rest.endIndex) else { return trimmed(out) }
            rest = rest[close.upperBound...]
        }
        return trimmed(out + rest)
    }
    private static func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Dictated words without a model: what is left when a tidy failed or took too long (the short of nexus cleanwords.rs `rules`).
public enum DictatedWords {
    private static let stutters: Set<String> = ["the", "a", "an", "i", "i'm", "i'll", "i've", "i'd", "it", "it's", "we", "we're", "he", "she", "they", "my", "your", "our", "their",
        "his", "this", "these", "to", "of", "and", "but", "or", "if", "for", "with", "at", "on", "in", "from", "by", "are", "was", "were", "because", "when", "where", "how", "let's"]
    /// "um" is a word in German and Portuguese: words that say the text isn't English
    private static let foreign: Set<String> = ["der", "das", "und", "ich", "ist", "nicht", "uhr", "wir", "ein", "eine", "mit", "je", "nous", "vous", "les", "des", "est", "une",
        "el", "los", "las", "una", "que", "por", "para", "uma", "não", "com", "che", "di", "sono"]

    /// um, uh, erm, hmm and doubled small words gone; every other word stays as it was said.
    public static func rules(_ text: String) -> String {
        let tokens = text.split(whereSeparator: \.isWhitespace).map(String.init)
        for t in tokens where foreign.contains(core(t)) || t.unicodeScalars.contains(where: { $0.properties.isAlphabetic && !$0.isASCII }) {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var out: [String] = []
        var capital = false
        for t in tokens {
            let c = core(t)
            if isFiller(t, c) {
                let end = t.last { ".?!".contains($0) }
                if let last = out.last, let lastEnd = last.last, !".?!".contains(lastEnd) {
                    if let end { out[out.count - 1] = (lastEnd == "," ? String(last.dropLast()) : last) + String(end) }
                } else { capital = true }
                continue
            }
            if let last = out.last, stutters.contains(c), core(last) == c, last.last?.isPunctuation == false || last.hasSuffix(",") {
                out[out.count - 1] = (last.hasSuffix(",") ? String(last.dropLast()) : last) + trail(t)
                continue
            }
            out.append(capital ? t.prefix(1).uppercased() + t.dropFirst() : t)
            capital = false
        }
        // (only an "um": the words as they were said rather than nothing)
        return out.isEmpty ? text.trimmingCharacters(in: .whitespacesAndNewlines) : out.joined(separator: " ")
    }

    private static func core(_ t: String) -> String {
        t.trimmingCharacters(in: CharacterSet.alphanumerics.inverted).lowercased().replacingOccurrences(of: "’", with: "'")
    }
    private static func trail(_ t: String) -> String { String(t.reversed().prefix { !$0.isLetter && !$0.isNumber }.reversed()) }
    /// um, umm, uh, uhm, erm, hm, hmm; not UM or HMM, which are names
    private static func isFiller(_ t: String, _ c: String) -> Bool {
        if t.contains("UM") || t.contains("HM") || t.contains("ERM") { return false }
        return c.range(of: #"^(u+m+|u+h+m*|erm+|hm+)$"#, options: .regularExpression) != nil
    }
}

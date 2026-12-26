import Foundation

/// Spanish › the tutor's memory and its conversation. Five layers, all plain files in study/spanish/, linked by skill id: the profile
/// (labelled blocks, always read), a note per skill (skills/<id>.md, linked with [[...]] to the chats where it came up), episodes (the log
/// and the chats, never rewritten), the numbers per skill (stats.yaml) and the content (decks, prompts, pieces). After a chat, one call
/// writes its summary, the skill notes it touched and the new profile; the profile's changes are worked out block by block, so the user
/// sees exactly what moved. The rules are the laptop's (SpanishRules: nexus desktop/backend/src/spanishtutor.rs).
///
/// One difference from the laptop: there the tutor opens and searches the memory files itself (Claude Code's Read, Glob and Grep). On the
/// iPhone and iPad Claude has no tools (the API, or the plan through the hub), so the chat starts with more of the memory already in it:
/// the course, the notes on the skills that need practice most, and the recent mistakes from the log.
public enum SpanishMemory {
    /// Told with a turn while Hints only is on (nexus desktop/backend/src/spanishtutor.rs spanishSay).
    public static let hintsOnly = "<hints>Hints only: the one next hint, never the answer.</hints>"

    // MARK: the profile: "## <block title>" sections

    public static func parseProfile(_ text: String) -> [String: String] { SpanishRules.ask("parseProfile", ["text": .string(text)]).asWords }

    public static func serializeProfile(_ blocks: [String: String]) -> String { SpanishRules.text("serializeProfile", ["blocks": .words(blocks)]) }

    public struct Change: Equatable, Sendable, Identifiable {
        public var block, title: String
        public var added, removed: [String]
        public var before, after: String
        public var id: String { block }
    }
    public static func profileChanges(_ before: [String: String], _ after: [String: String]) -> [Change] {
        (SpanishRules.ask("profileChanges", ["before": .words(before), "after": .words(after)]).array ?? []).map { c in
            let k = c.said("block")
            return Change(block: k, title: c.said("title"), added: c.saidAll("added"), removed: c.saidAll("removed"), before: before[k] ?? "", after: after[k] ?? "")
        }
    }

    /// A block over its size cap keeps its first lines (the newest are written first).
    public static func capBlock(_ key: String, _ text: String) -> String { SpanishRules.text("capBlock", ["key": .string(key), "text": .string(text)]) }

    // MARK: the tutor: its rules and what a chat starts with

    /// how the tutor's reply is drawn (SpanishChatView: MarkdownView for its words, ClaudeReplyView for its ```ui parts), the core's words
    /// as the laptop has them. Left out when Settings › Claude chat › Answers with Nexus parts is off.
    public static var tutorParts: String { RustCore.spanishTutor.parts }

    public static func tutorSystem(base: String, model: String, parts: Bool = true) -> String {
        SpanishRules.text("tutorSystem", ["folder": .string(base), "model": .string(model), "parts": .bool(parts)])
    }

    public struct ChatInfo: Equatable, Sendable {
        public var path, title, summary: String
        public init(path: String, title: String, summary: String) { self.path = path; self.title = title; self.summary = summary }
    }
    public struct DeckInfo: Equatable, Sendable {
        public var id, title: String
        public var cards: Int
        public init(id: String, title: String, cards: Int) { self.id = id; self.title = title; self.cards = cards }
    }

    /// The first message's context: the profile, the course status, the numbers, the last chats, the decks and prompts; on the iPhone and
    /// iPad also the course file, the notes on the weakest skills and the recent mistakes (what the laptop's tutor would open itself).
    public static func tutorIndex(base: String, profile: String, status: [String: String], stats: [(id: String, stat: SpanishCheck.Stat)], chats: [ChatInfo] = [],
                                  decks: [DeckInfo] = [], prompts: Int = 0, unit: String = "", today: String = "",
                                  course: String = "", notes: [(id: String, text: String)] = [], recent: [SpanishCheck.Entry] = []) -> String {
        var more: [String] = []
        if !course.trimmed.isEmpty { more += ["", "## The course (\(base)/\(Spanish.P.course))", String(course.trimmed.prefix(4000))] }
        if !notes.isEmpty {
            more += ["", "## Your notes on the skills that need practice most (\(base)/\(Spanish.P.notes)/)"]
            for n in notes { more += ["### \(n.id)", String(n.text.trimmed.prefix(1500))] }
        }
        let wrong = recent.filter { !$0.mistakes.isEmpty }.suffix(25)
        if !wrong.isEmpty {
            more += ["", "## Their recent mistakes (from the log, oldest first)"]
            for e in wrong { more.append("- \(e.at.prefix(10)): \(e.text) -> \(e.fixed) [\(e.mistakes.map(\.skill).joined(separator: ", "))]") }
        }
        return SpanishRules.text("tutorIndex", [
            "folder": .string(base), "today": .string(today), "unit": .string(unit), "profile": .string(profile), "status": .words(status), "stats": SpanishCheck.json(stats),
            "chats": .array(chats.map { .object([("path", .string($0.path)), ("title", .string($0.title)), ("summary", .string($0.summary))]) }),
            "decks": .array(decks.map { .object([("id", .string($0.id)), ("title", .string($0.title)), ("n", .int($0.cards))]) }),
            "prompts": .int(prompts), "more": .string(more.joined(separator: "\n")),
        ])
    }

    // MARK: the tutor's reply: its text, a check block (the question for the checker card), card offers

    public struct Reply: Equatable, Sendable {
        public var text: String
        public var check: String?
        public var cards: [SpanishCards.Draft]
    }
    public static func parseReply(_ text: String) -> Reply {
        let r = SpanishRules.ask("parseReply", ["text": .string(text)]), check = r.said("check")
        // (a check block still being written has no question yet)
        return Reply(text: r.said("text"), check: check.isEmpty ? nil : check,
                     cards: r.rows("cards").map { SpanishCards.Draft(front: $0.said("front"), back: $0.said("back"), deck: $0.said("deck"), tags: $0.saidAll("tags"), example: $0.said("example")) })
    }

    // MARK: a chat's file: chats/<YYYY-MM-DD HHMM> <title>.md, front matter + the conversation

    public struct Message: Equatable, Sendable {
        /// user | tutor | check
        public var role: String
        public var text: String
        public init(role: String, text: String) { self.role = role; self.text = text }
    }
    public struct Chat: Equatable, Sendable {
        public var path = ""
        public var title = "Tutor chat"
        public var started = ""
        public var model = "sonnet"
        public var session = ""
        public var summary = ""
        public var skills: [String] = []
        public var taught: [String] = []
        public var messages: [Message] = []
        public init(path: String = "", title: String = "Tutor chat", started: String = "", model: String = "sonnet", session: String = "", summary: String = "",
                    skills: [String] = [], taught: [String] = [], messages: [Message] = []) {
            self.path = path; self.title = title; self.started = started; self.model = model; self.session = session; self.summary = summary
            self.skills = skills; self.taught = taught; self.messages = messages
        }
    }

    /// words as a file's name
    public static func slug(_ s: String) -> String { SpanishRules.text("slug", ["text": .string(s)]) }
    public static func chatPath(base: String, started: String, title: String) -> String {
        SpanishRules.text("chatPath", ["folder": .string(base), "started": .string(started), "title": .string(title)])
    }

    static func json(_ messages: [Message]) -> JSONValue { .array(messages.map { .object([("role", .string($0.role)), ("text", .string($0.text))]) }) }

    public static func serializeChat(_ c: Chat) -> String {
        SpanishRules.text("serializeChat", ["chat": .object([
            ("title", .string(c.title)), ("started", .string(c.started)), ("model", .string(c.model)), ("session", .string(c.session)), ("summary", .string(c.summary)),
            ("skills", .texts(c.skills)), ("taught", .texts(c.taught)), ("messages", json(c.messages)),
        ])])
    }

    public static func parseChat(_ text: String, path: String = "") -> Chat {
        let c = SpanishRules.ask("parseChat", ["text": .string(text), "path": .string(path)])
        return Chat(path: path, title: c.said("title"), started: c.said("started"), model: c.said("model"), session: c.said("session"), summary: c.said("summary"),
                    skills: c.saidAll("skills"), taught: c.saidAll("taught"), messages: c.rows("messages").map { Message(role: $0.said("role"), text: $0.said("text")) })
    }

    // MARK: after a chat: one call writes the summary, the skill notes it touched and the new profile

    public static let memorySystem = SpanishRules.facts.said("memorySystem")

    public static func memoryPrompt(profile: [String: String], chat: Chat, stats: [(id: String, stat: SpanishCheck.Stat)], status: [String: String], feedback: String = "") -> String {
        SpanishRules.text("memoryAsk", ["profile": .words(profile), "messages": json(chat.messages), "stats": SpanishCheck.json(stats), "status": .words(status), "feedback": .string(feedback)])
    }

    public struct Memory: Equatable, Sendable {
        public var title, summary: String
        public var skills: [String]
        public var taught: [(skill: String, what: String)]
        public var profile: [String: String]
        public var notes: [(skill: String, lines: [String])]
        public static func == (a: Memory, b: Memory) -> Bool {
            a.title == b.title && a.summary == b.summary && a.skills == b.skills && a.profile == b.profile
                && a.taught.map { $0.skill + "\u{1}" + $0.what } == b.taught.map { $0.skill + "\u{1}" + $0.what }
                && a.notes.map { $0.skill + "\u{1}" + $0.lines.joined(separator: "\u{2}") } == b.notes.map { $0.skill + "\u{1}" + $0.lines.joined(separator: "\u{2}") }
        }
    }

    /// Claude's answer; `profile`: its blocks (never "My notes"), each cut to its size.
    public static func readMemory(_ ans: JSONValue?) -> Memory? {
        let r = SpanishRules.ask("readMemory", ["answer": ans ?? .null, "profile": .object([])])
        guard let m = r["mem"] else { return nil }
        let title = m.said("title")
        return Memory(title: title.isEmpty ? "Tutor chat" : title, summary: m.said("summary"), skills: m.saidAll("skills"),
                      taught: m.rows("taught").map { (skill: $0.said("skill"), what: $0.said("what")) }, profile: (r["after"]?.asWords ?? [:]).filter { $0.key != "mine" },
                      notes: m.rows("notes").map { (skill: $0.said("skill"), lines: $0.saidAll("lines")) })
    }

    // MARK: a skill's note: skills/<id>.md, its rule and status, then dated lines, each linking to where it came from

    /// The note with new lines added under "## Notes" (newest first), each "- <day>: <line> ([[chat]])".
    public static func addToNote(_ existing: String, id: String, status: String, lines: [String], day: String, link: String = "") -> String {
        SpanishRules.text("note", ["text": .string(existing), "skill": .string(id), "status": .string(status), "lines": .texts(lines), "day": .string(day), "link": .string(link)])
    }

    public static func linkName(_ path: String) -> String { JS.replace(#"\.md$"#, JS.replace("^.*/", path, ""), "", ci: true) }
}

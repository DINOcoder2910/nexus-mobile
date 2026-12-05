import Foundation

/// "Say it" (the laptop's dock pill, nexus `desktop/src/voice/sayit.ts`): a few things said out loud at once become tasks (each in
/// capture words, under its subject) and ideas, from one call to Claude. The same prompt and reading as the laptop.
public enum SayIt {
    public struct Todo: Equatable, Sendable {
        public var line: String
        public var subject: String
        public init(line: String, subject: String) {
            self.line = line
            self.subject = subject
        }
    }

    public struct Plan: Equatable, Sendable {
        public var say: String
        public var tasks: [Todo]
        public var ideas: [String]
        public var rest: String
        public init(say: String, tasks: [Todo], ideas: [String], rest: String) {
            self.say = say
            self.tasks = tasks
            self.ideas = ideas
            self.rest = rest
        }
    }

    public static let system = "You turn what the user said out loud into captures for Nexus, their planner. Reply with JSON only."

    /// The one message to Claude: what was said, today, and the subjects to file tasks under (the laptop's `sayPrompt`).
    public static func prompt(said: String, today: String, subjects: [(id: String, name: String)]) -> String {
        let list: String = subjects.isEmpty ? "(none)" : subjects.map { "- \($0.id): \($0.name)" }.joined(separator: "\n")
        return """
        (Nexus say it) Today is \(today). The user said this out loud (written down by speech recognition, so expect small mistakes):

        \"\"\"\(said)\"\"\"

        Turn it into captures. Reply with JSON: {"say": one short sentence of what you did, "tasks": [{"line", "subject"}], "ideas": [text], "rest": ""}.
        - tasks: each thing to do. "line" is the task in Nexus's capture words: a short title, then any of: "by <day>" for a deadline ("by fri", "by dec 12"), "on <day> <time>" to plan it, an estimate ("45m", "2h"), "!" for a key date, "; <subtask>" for each subtask. Keep the user's own names. "subject" is the id of the subject below it belongs to, or "" for the Inbox.
        - ideas: loose thoughts, maybes and things to think about that aren't tasks, each as one line in the user's words.
        - rest: anything else, in the user's words: a question, or a change to something already in Nexus (moving, finishing or editing existing tasks). Leave it "" when there is none. Never invent tasks.

        Subjects:
        \(list)
        """
    }

    /// Claude's reply read (JSON in the text, or in a fenced block), or nil (the laptop's `readPlan`).
    public static func read(_ text: String) -> Plan? {
        guard let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b else { return nil }
        guard let j = try? JSONValue.parse(String(text[a...b])) else { return nil }
        func str(_ v: JSONValue?) -> String { (v?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        var tasks: [Todo] = []
        for t in j["tasks"]?.array ?? [] {
            let line = str(t["line"])
            if !line.isEmpty { tasks.append(Todo(line: line, subject: str(t["subject"]))) }
        }
        var ideas: [String] = []
        for i in j["ideas"]?.array ?? [] {
            let s = str(i)
            if !s.isEmpty { ideas.append(s) }
        }
        return Plan(say: str(j["say"]), tasks: tasks, ideas: ideas, rest: str(j["rest"]))
    }
}

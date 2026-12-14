import Foundation

/// What every Claude remembers about you (nexus desktop/backend/src/claudemem.rs, `claude/memory/`): the index `MEMORY.md`, one
/// markdown file per topic ("# Title" then "- fact (YYYY-MM-DD)" lines) and `log.md`. The laptop's Settings › Claude › What Claude
/// remembers and Brain › What Claude knows (desktop/src/claude/MemoryCard.tsx factsOf) read a topic file as its title and its facts;
/// a change or a removal rewrites the file with that one line changed, so it keeps its place.
public enum ClaudeMemory {
    public static let dir = "claude/memory"

    public struct Fact: Equatable, Sendable {
        /// the line's index in the file
        public var at: Int
        public var text: String
        public var day: String?
    }

    public struct Topic: Identifiable, Equatable, Sendable {
        public var name: String
        public var text: String
        public var id: String { name }
        public var title: String { ClaudeMemory.facts(text).title.isEmpty ? String(name.dropLast(name.hasSuffix(".md") ? 3 : 0)) : ClaudeMemory.facts(text).title }
        public var facts: [Fact] { ClaudeMemory.facts(text).facts }
    }

    /// a topic file's title and its facts (its "- " lines, the date at the end apart)
    public static func facts(_ text: String) -> (title: String, facts: [Fact]) {
        let lines = text.components(separatedBy: "\n")
        let head = lines.first { $0.hasPrefix("# ") || $0 == "#" } ?? ""
        let title = String(head.drop { $0 == "#" }).trimmingCharacters(in: .whitespaces)
        var out: [Fact] = []
        for (i, l) in lines.enumerated() where l.hasPrefix("- ") {
            let body = String(l.dropFirst(2))
            if let r = body.range(of: #"\s*\((\d{4}-\d{2}-\d{2})\)\s*$"#, options: .regularExpression) {
                let day = body[r].filter { $0.isNumber || $0 == "-" }
                out.append(Fact(at: i, text: String(body[..<r.lowerBound]), day: String(day)))
            } else {
                out.append(Fact(at: i, text: body, day: nil))
            }
        }
        return (title, out)
    }

    /// the file with line `at` changed to `to`, or taken out (nil)
    public static func lineSet(_ text: String, at: Int, to: String?) -> String {
        var lines = text.components(separatedBy: "\n")
        guard lines.indices.contains(at) else { return text }
        if let to { lines[at] = to } else { lines.remove(at: at) }
        return lines.joined(separator: "\n")
    }

    /// a fact as its line: "- text (day)", spaces squeezed
    public static func line(_ text: String, day: String) -> String {
        "- " + text.split(whereSeparator: \.isWhitespace).joined(separator: " ") + (day.isEmpty ? "" : " (\(day))")
    }

    /// the topic files in the folder (not the index, not the log, only those that start with a heading), by name
    public static func topics(in root: URL) -> [Topic] {
        let dir = root.appendingPathComponent(Self.dir, isDirectory: true)
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { $0.hasSuffix(".md") && $0 != "MEMORY.md" && $0 != "log.md" && !$0.hasPrefix(".") }.sorted()
        return names.compactMap { n in
            guard let t = try? String(contentsOf: dir.appendingPathComponent(n), encoding: .utf8), t.hasPrefix("#") else { return nil }
            return Topic(name: n, text: t)
        }
    }
}

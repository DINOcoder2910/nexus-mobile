import Foundation

/// What every Claude remembers about you (nexus desktop/backend/src/claudemem.rs, `claude/memory/`): the index `MEMORY.md`, one
/// markdown file per topic ("# Title" then "- fact (YYYY-MM-DD)" lines) and `log.md`. The laptop's Settings › Claude › What Claude
/// remembers and Brain › What Claude knows (desktop/src/claude/MemoryCard.tsx factsOf) read a topic file as its title and its facts;
/// a change or a removal rewrites the file with that one line changed, so it keeps its place.
/// Where each fact came from (Dec 14 2026, nexus Roadmap i998y2km): the lines indented under a fact are its sources,
/// "  - <kind>: [<title>](<ref>) (<day>)" or "  - <kind>: <title> (<day>)", the first where Claude learned it, each later one a time
/// it was seen again (the rule: nexus dev/shared/memory-evidence, run in SharedCasesTests). Forgetting a fact takes them with it.
public enum ClaudeMemory {
    public static let dir = "claude/memory"
    /// what a source may be (backend claudemem.rs KINDS)
    public static let kinds = ["told", "chat", "mail", "message", "recording", "note", "file", "web", "other"]

    public struct Source: Equatable, Sendable {
        public var kind: String
        public var title: String
        /// a link (https://, nexus://) or a data-folder path, as written (spaces and brackets %-escaped)
        public var ref: String?
        public var day: String
        public init(kind: String, title: String, ref: String?, day: String) { self.kind = kind; self.title = title; self.ref = ref; self.day = day }
    }

    public struct Fact: Equatable, Sendable {
        /// the line's index in the file
        public var at: Int
        public var text: String
        public var day: String?
        /// the line after the lines indented under it
        public var upto: Int
        /// where it came from, oldest first
        public var sources: [Source]
        /// how often it was seen: its sources
        public var seen: Int { sources.count }
        public init(at: Int, text: String, day: String?, upto: Int? = nil, sources: [Source] = []) {
            self.at = at; self.text = text; self.day = day; self.upto = upto ?? at + 1; self.sources = sources
        }
    }

    public struct Topic: Identifiable, Equatable, Sendable {
        public var name: String
        public var text: String
        public var id: String { name }
        public var title: String { ClaudeMemory.facts(text).title.isEmpty ? String(name.dropLast(name.hasSuffix(".md") ? 3 : 0)) : ClaudeMemory.facts(text).title }
        public var facts: [Fact] { ClaudeMemory.facts(text).facts }
    }

    /// "text (YYYY-MM-DD)" -> (text, day)
    static func splitDay(_ s: String) -> (String, String?) {
        let t = String(s.reversed().drop { $0 == " " || $0 == "\t" }.reversed())
        if let r = t.range(of: #"\s*\((\d{4}-\d{2}-\d{2})\)$"#, options: .regularExpression) {
            let day = t[r].filter { $0.isNumber || $0 == "-" }
            return (String(t[..<r.lowerBound]), String(day))
        }
        return (t, nil)
    }

    /// one indented line under a fact read as a source, or nil when it isn't one
    static func source(_ line: String) -> Source? {
        let body = line.drop { $0 == " " || $0 == "\t" }
        guard body.hasPrefix("- "), let colon = body.range(of: ": ") else { return nil }
        let kind = String(body[body.index(body.startIndex, offsetBy: 2)..<colon.lowerBound])
        guard kinds.contains(kind) else { return nil }
        let (rest, day) = splitDay(String(body[colon.upperBound...]))
        guard let day else { return nil }
        if rest.hasPrefix("["), rest.hasSuffix(")"), let mid = rest.range(of: "](") {
            return Source(kind: kind, title: String(rest[rest.index(after: rest.startIndex)..<mid.lowerBound]),
                          ref: String(rest[mid.upperBound..<rest.index(before: rest.endIndex)]), day: day)
        }
        return Source(kind: kind, title: rest, ref: nil, day: day)
    }

    /// a topic file's title and its facts (its "- " lines, the date at the end apart), each with the lines indented under it and
    /// the sources among them
    public static func facts(_ text: String) -> (title: String, facts: [Fact]) {
        let lines = text.components(separatedBy: "\n")
        let head = lines.first { $0.hasPrefix("# ") || $0 == "#" } ?? ""
        let title = String(head.drop { $0 == "#" }).trimmingCharacters(in: .whitespaces)
        var out: [Fact] = []
        var i = 0
        while i < lines.count {
            guard lines[i].hasPrefix("- ") else { i += 1; continue }
            let (t, day) = splitDay(String(lines[i].dropFirst(2)))
            var j = i + 1
            var sources: [Source] = []
            while j < lines.count, lines[j].hasPrefix(" ") || lines[j].hasPrefix("\t"), !lines[j].trimmingCharacters(in: .whitespaces).isEmpty {
                if let s = source(lines[j]) { sources.append(s) }
                j += 1
            }
            out.append(Fact(at: i, text: t, day: day, upto: j, sources: sources))
            i = j
        }
        return (title, out)
    }

    /// the file with a fact's line and the lines under it taken out (its sources go with it)
    public static func without(_ text: String, at: Int, upto: Int) -> String {
        text.components(separatedBy: "\n").enumerated().filter { $0.offset < at || $0.offset >= upto }.map(\.element).joined(separator: "\n")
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

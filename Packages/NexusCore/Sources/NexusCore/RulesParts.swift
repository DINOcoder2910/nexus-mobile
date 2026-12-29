import Foundation

/// Claude's rules (NEXUS.md) as text to read, by heading: the twin of the laptop's `rulesParts` (nexus desktop/src/claude/Rules.tsx).
/// A line the file wraps joins the one before it, so a paragraph or a list item reads whole at any width.
public enum RulesParts {
    public struct Block: Equatable, Sendable {
        public enum Kind: Equatable, Sendable { case words, item, heading, code }
        public var kind: Kind
        public var text: String
        public init(_ kind: Kind, _ text: String) { self.kind = kind; self.text = text }

        /// "**Be brief.** Short replies" as its name and its words; nil when it has no bold name in front
        public var named: (name: String, words: String)? {
            guard kind == .words || kind == .item, text.hasPrefix("**") else { return nil }
            let rest = text.dropFirst(2)
            guard let end = rest.range(of: "**") else { return nil }
            var name = String(rest[..<end.lowerBound])
            if name.hasSuffix(".") { name.removeLast() }
            let words = rest[end.upperBound...].trimmingCharacters(in: .whitespaces)
            return name.isEmpty || words.isEmpty ? nil : (name, words)
        }
    }

    public struct Part: Equatable, Sendable {
        /// "" for what stands before the first "## "
        public var name: String
        public var blocks: [Block]
        public init(name: String, blocks: [Block]) { self.name = name; self.blocks = blocks }
    }

    public static func of(_ text: String) -> [Part] {
        var parts = [Part(name: "", blocks: [])]
        var code = false, gap = true
        func add(_ b: Block) { parts[parts.count - 1].blocks.append(b) }
        func join(_ with: String, _ words: String) {
            let p = parts.count - 1, b = parts[p].blocks.count - 1
            parts[p].blocks[b].text += (parts[p].blocks[b].text.isEmpty ? "" : with) + words
        }
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                code.toggle()
                if code { add(Block(.code, "")) }
                gap = true
            } else if code {
                join("\n", raw)
            } else if line.isEmpty {
                gap = true
            } else {
                if let h = heading(raw) {
                    if h.level == 2 { parts.append(Part(name: h.words, blocks: [])) } else if h.level > 2 { add(Block(.heading, h.words)) }
                } else if let words = item(line) {
                    add(Block(.item, words))
                } else if gap || parts[parts.count - 1].blocks.last.map({ $0.kind == .heading }) ?? true {
                    add(Block(.words, line))
                } else {
                    join(" ", line)
                }
                gap = false
            }
        }
        return parts.filter { !$0.name.isEmpty || !$0.blocks.isEmpty }
    }

    private static func heading(_ line: String) -> (level: Int, words: String)? {
        let level = line.prefix { $0 == "#" }.count
        let rest = line.dropFirst(level)
        guard (1...6).contains(level), rest.first == " " else { return nil }
        return (level, rest.trimmingCharacters(in: .whitespaces))
    }

    /// the words of a list line ("- ", "* ", "3. ")
    private static func item(_ line: String) -> String? {
        let mark = line.first == "-" || line.first == "*" ? 1 : line.prefix { $0.isNumber }.count + 1
        let head = line.prefix(mark), rest = line.dropFirst(mark)
        guard rest.first == " ", mark == 1 ? "-*".contains(head) : head.last == "." else { return nil }
        return rest.trimmingCharacters(in: .whitespaces)
    }
}

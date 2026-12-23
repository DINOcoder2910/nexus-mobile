import Foundation

/// Sticky notes, as the laptop's (nexus `desktop/backend/src/stickies.rs`, the desktop widgets of Dec 21 2026): one note a file,
/// `sticky/<id>.md`, a small head with its colour and then the words as typed.
///
///     ---
///     color: blue
///     ---
///     Buy milk
public enum StickyNotes {
    public static let dir = "sticky"
    /// The colours, as the laptop's COLORS (the first is the one a note without a head gets).
    public static let colors = ["yellow", "blue", "green", "pink", "purple", "grey"]

    public struct Note: Identifiable, Equatable, Sendable {
        public var id: String
        public var text: String
        public var color: String
        /// when the file last changed
        public var at: Date
        public init(id: String, text: String, color: String, at: Date) {
            self.id = id
            self.text = text
            self.color = color
            self.at = at
        }
        /// The first line with words, without its markdown, for a title.
        public var title: String {
            StickyNotes.lines(text).first { !$0.words.isEmpty }?.words ?? ""
        }
    }

    /// A note file's colour and words (a missing head or a colour it doesn't know reads as yellow).
    public static func parse(_ file: String) -> (color: String, text: String) {
        let file = file.replacingOccurrences(of: "\r\n", with: "\n")
        var color = colors[0]
        var text = Substring(file)
        if file.hasPrefix("---\n") {
            let rest = file.dropFirst(4)
            var head: Substring?
            if let r = rest.range(of: "\n---\n") {
                head = rest[rest.startIndex..<r.lowerBound]
                text = rest[r.upperBound...]
            } else if rest.hasSuffix("\n---") {
                head = rest.dropLast(4)
                text = ""
            }
            for line in (head ?? "").split(separator: "\n") where line.hasPrefix("color:") {
                let c = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                if colors.contains(c) { color = c }
            }
        }
        var words = String(text)
        while words.hasSuffix("\n") { words.removeLast() }
        return (color, words)
    }

    /// The file for a note's colour and words.
    public static func render(color: String, text: String) -> String {
        var words = text.replacingOccurrences(of: "\r\n", with: "\n")
        while words.hasSuffix("\n") { words.removeLast() }
        return "---\ncolor: \(colors.contains(color) ? color : colors[0])\n---\n\(words)\n"
    }

    /// One line of a note as the laptop draws it (nexus `desktop/src/widget/notemd.tsx`: a line of the file is a line of the note).
    public struct Line: Equatable, Sendable, Identifiable {
        public enum Kind: Equatable, Sendable {
            case body
            /// 1 is `# `, the biggest
            case heading(Int)
            case bullet
            /// its number as counted ("2.")
            case number(String)
            case check(Bool)
            case quote
            case rule
        }
        /// its place in the note, from 0
        public var id: Int
        public var kind: Kind
        /// how far a list line is set in
        public var level: Int
        /// the words after the list or heading mark, their inline markdown kept
        public var words: String
        public init(id: Int, kind: Kind, level: Int, words: String) {
            self.id = id
            self.kind = kind
            self.level = level
            self.words = words
        }
    }

    public static func lines(_ text: String) -> [Line] {
        var out: [Line] = []
        var counts: [Int: Int] = [:]
        for (i, raw) in text.components(separatedBy: "\n").enumerated() {
            let rest = raw.drop { $0 == " " || $0 == "\t" }
            let lead = raw.prefix(raw.count - rest.count).reduce(0) { $0 + ($1 == "\t" ? 2 : 1) }
            let level = min(8, lead / 2)
            let trimmed = rest.trimmingCharacters(in: .whitespaces)
            if trimmed == "---" || trimmed == "***" {
                counts = [:]
                out.append(Line(id: i, kind: .rule, level: 0, words: ""))
                continue
            }
            if let mark = rest.first, "-*+".contains(mark), rest.dropFirst().first == " " {
                counts = counts.filter { $0.key < level }
                let words = rest.dropFirst(2)
                let box = words.prefix(3).lowercased()
                let open = box == "[ ]"
                if open || box == "[x]", words.count == 3 || words.dropFirst(3).first == " " {
                    out.append(Line(id: i, kind: .check(!open), level: level, words: String(words.dropFirst(4))))
                } else {
                    out.append(Line(id: i, kind: .bullet, level: level, words: String(words)))
                }
                continue
            }
            let digits = rest.prefix { $0.isASCII && $0.isNumber }
            let after = rest.dropFirst(digits.count)
            if !digits.isEmpty, let dot = after.first, dot == "." || dot == ")", after.dropFirst().first == " " {
                counts = counts.filter { $0.key <= level }
                let n = (counts[level] ?? 0) + 1
                counts[level] = n
                out.append(Line(id: i, kind: .number("\(n)."), level: level, words: String(after.dropFirst(2))))
                continue
            }
            counts = [:]
            let hashes = raw.prefix { $0 == "#" }.count
            if hashes >= 1, hashes <= 4, raw.dropFirst(hashes).first == " " {
                out.append(Line(id: i, kind: .heading(hashes), level: 0, words: String(raw.dropFirst(hashes + 1))))
            } else if raw.hasPrefix(">") {
                out.append(Line(id: i, kind: .quote, level: 0, words: raw.dropFirst().trimmingCharacters(in: .whitespaces)))
            } else {
                out.append(Line(id: i, kind: .body, level: 0, words: raw))
            }
        }
        return out
    }

    /// The note with one tick box the other way (the other lines as they were).
    public static func ticked(_ text: String, line: Int) -> String {
        var all = text.components(separatedBy: "\n")
        guard all.indices.contains(line), case .check(let done)? = lines(text).first(where: { $0.id == line })?.kind,
              let box = all[line].range(of: done ? "[x]" : "[ ]", options: .caseInsensitive) else { return text }
        all[line].replaceSubrange(box, with: done ? "[ ]" : "[x]")
        return all.joined(separator: "\n")
    }

    /// An id the laptop takes too: letters and digits, at most 24.
    public static func isSafeId(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 24 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    /// A new id like the laptop's ("s" and 10 hex digits).
    public static func newId() -> String {
        "s" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(10))
    }

    /// The path of a note's file, relative to the data folder.
    public static func path(_ id: String) -> String { "\(dir)/\(id).md" }

    /// Every note in the folder, newest first.
    public static func load(_ root: URL, read: (URL) throws -> String) -> [Note] {
        let folder = root.appendingPathComponent(dir, isDirectory: true)
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: folder.path) else { return [] }
        var out: [Note] = []
        for name in names where name.hasSuffix(".md") {
            let id = String(name.dropLast(3))
            guard isSafeId(id) else { continue }
            let url = folder.appendingPathComponent(name)
            guard let file = try? read(url) else { continue }
            let (color, text) = parse(file)
            let at = (try? fm.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? .distantPast
            out.append(Note(id: id, text: text, color: color, at: at))
        }
        return out.sorted { $0.at != $1.at ? $0.at > $1.at : $0.id < $1.id }
    }
}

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
        /// The first line, for a title.
        public var title: String {
            let first = text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? ""
            return first.trimmingCharacters(in: .whitespaces)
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

import Foundation

/// The laptop's Claude panel chats, kept in the data folder since Dec 7 2026 (nexus desktop/backend/src/claudechats.rs):
/// `claude/chats/<id>.json` is what the laptop's panel reads back (every message), `<id>.md` beside it the same chat to read. They
/// sync like any other file; the iPad lists them read-only under Earlier conversations ("Claude chats from the laptop") and opens
/// the .md. The id is the panel's own: `c<ms>` a Chat, `a<ms>` the Applications conversation, `i<ms>` Make Nexus yours' interview.
public enum LaptopChats {
    public static let folder = "claude/chats"

    public struct Chat: Equatable, Identifiable {
        public var id: String
        /// main, apps or interview
        public var kind: String
        public var title: String
        /// the last message's time, in ms since 1970
        public var at: Double
        /// how many times he asked
        public var asked: Int
        public init(id: String, kind: String, title: String, at: Double, asked: Int) {
            self.id = id; self.kind = kind; self.title = title; self.at = at; self.asked = asked
        }
        /// The readable copy beside it, relative to the data folder.
        public var mdPath: String { "\(LaptopChats.folder)/\(id).md" }
    }

    /// `c1765100000000`: a kind's letter and a time in ms, nothing that could leave the folder (claudechats.rs `valid_id`).
    public static func validId(_ id: String) -> Bool {
        guard let first = id.first, "cai".contains(first), (2...17).contains(id.count) else { return false }
        return id.dropFirst().allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// The panel's kind for an id's letter.
    public static func kindOf(_ id: String) -> String {
        switch id.first {
        case "a"?: return "apps"
        case "i"?: return "interview"
        default: return "main"
        }
    }

    /// One chat file's summary, or nil when it isn't one (its id must be the file's own).
    public static func summary(_ v: JSONValue, id: String) -> Chat? {
        guard validId(id), v["id"]?.string == id else { return nil }
        var asked = 0
        for m in v["msgs"]?.array ?? [] where m["who"]?.string == "you" { asked += 1 }
        let kind = v["kind"]?.string ?? kindOf(id)
        let title = v["title"]?.string ?? ""
        return Chat(id: id, kind: kind.isEmpty ? kindOf(id) : kind, title: title.isEmpty ? "Chat" : title, at: v["at"]?.number ?? 0, asked: asked)
    }

    /// Every chat of a kind (all kinds when empty) in the folder, newest first, as the laptop's History lists them.
    public static func list(_ root: URL, kind: String = "") -> [Chat] {
        let dir = root.appendingPathComponent(folder)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        var out: [Chat] = []
        for name in names where name.hasSuffix(".json") {
            let id = String(name.dropLast(5))
            guard validId(id), let d = try? Data(contentsOf: dir.appendingPathComponent(name)),
                  let v = try? JSONValue.parse(String(decoding: d, as: UTF8.self)), let c = summary(v, id: id) else { continue }
            if kind.isEmpty || c.kind == kind { out.append(c) }
        }
        out.sort { a, b in a.at != b.at ? a.at > b.at : a.id > b.id }
        return out
    }

    /// The .md as the iPad shows it (inline markdown only): its headings ("# title", "## You · 17:00") in bold, the note to
    /// readers that the .json is the chat (an HTML comment) left out.
    public static func readable(_ md: String) -> String {
        var out: [String] = []
        for raw in md.components(separatedBy: "\n") {
            let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
            if line.hasPrefix("<!--") { continue }
            if line.hasPrefix("## ") { out.append("**\(line.dropFirst(3))**"); continue }
            if line.hasPrefix("# ") { out.append("**\(line.dropFirst(2))**"); continue }
            out.append(line)
        }
        return out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

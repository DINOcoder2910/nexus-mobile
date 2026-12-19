import Foundation

/// Search's on/off types (Dec 11 2026, his "have that menu have an on and off for different types of search results"), as the
/// laptop's Ctrl K and Search everything have them (nexus desktop/src/files/kinds.tsx): each type of result in ⌘K's Show strip
/// is switched on or off, remembered on this device. The laptop's Repo docs (its code folder's docs) has no iPad half: the iPad
/// has no code folder.
public enum SearchTypes {
    public struct Kind: Equatable, Sendable {
        public let id: String
        public let label: String
        public let icon: String
    }

    /// ⌘K's types, in the order the strip shows them (the laptop's ids, so the words match)
    public static let all: [Kind] = [
        Kind(id: "places", label: "Places", icon: "square.grid.2x2"),
        Kind(id: "task", label: "Tasks", icon: "checklist"),
        Kind(id: "board", label: "Notebooks and boards", icon: "scribble.variable"),
        Kind(id: "note", label: "Found inside", icon: "doc.text.magnifyingglass"),
        Kind(id: "file", label: "Files", icon: "folder"),
        Kind(id: "recording", label: "Recordings", icon: "waveform"),
        Kind(id: "picture", label: "Pictures", icon: "photo"),
        Kind(id: "idea", label: "Ideas", icon: "lightbulb"),
        Kind(id: "lesson", label: "Lessons", icon: "graduationcap"),
        Kind(id: "mail", label: "Mail", icon: "envelope"),
        Kind(id: "claude", label: "Claude chats", icon: "sparkles"),
        Kind(id: "day", label: "Days", icon: "calendar"),
        Kind(id: "guide", label: "Guide", icon: "questionmark.circle"),
        Kind(id: "do", label: "Capture and Ask", icon: "plus.circle"),
    ]

    /// the types switched off, read from what is kept ("" or unreadable: all on)
    public static func off(_ raw: String) -> Set<String> {
        let known = Set(all.map(\.id))
        return Set(raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { known.contains($0) })
    }

    /// the types switched off, as kept (sorted, so the same set is always the same words)
    public static func keep(_ off: Set<String>) -> String { off.sorted().joined(separator: ",") }

    /// `raw` with one type switched
    public static func toggled(_ raw: String, _ id: String) -> String {
        var o = off(raw)
        if o.contains(id) { o.remove(id) } else { o.insert(id) }
        return keep(o)
    }

    /// a ⌘K row's type by its id (GoAnywhereSheet's ids: "x:" a task, "in:<kind>:" found inside, "do:capture", …); a place,
    /// subject, tab or command is "places"
    public static func of(goId id: String) -> String {
        if id.hasPrefix("in:") {
            let k = id.dropFirst(3).split(separator: ":").first.map(String.init) ?? ""
            return ["task", "board", "recording", "idea", "picture"].contains(k) ? k : "note"
        }
        if id.hasPrefix("m:") || id == "do:mail" { return "mail" }
        if id == "do:search" { return "board" }
        if id.hasPrefix("do:") { return "do" }
        if id.hasPrefix("cc:") || id.hasPrefix("ce:") { return "claude" }
        switch id.prefix(2) {
        case "d:": return "day"
        case "b:", "n:": return "board"
        case "f:": return "file"
        case "x:": return "task"
        case "i:": return "idea"
        case "r:": return "recording"
        case "l:": return "lesson"
        case "g:": return "guide"
        default: return "places"
        }
    }

    /// what the Show button says: "Show" with every type on, else how many are off
    public static func buttonTitle(_ raw: String) -> String {
        let n = off(raw).count
        return n == 0 ? "Show" : "\(n) off"
    }
}

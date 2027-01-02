import Foundation

/// Go: the iPhone's launch grid (Sources/Screens/PhoneLauncher.swift) and its Home Screen widget (Widgets/NexusLaunchWidget.swift).
/// The big buttons do a thing at once (capture, a task, say it, the one box); the tiles open a place. Tiles he hides stay hidden
/// (a comma list in the app's settings, never the data folder); the widget's tiles are nexus:// links this reads.
public enum Launcher {
    /// The big buttons along the top, in order.
    public static let actions: [String] = ["capture", "task", "sayit", "search"]

    /// A group of places on the grid: its heading and its place ids.
    public struct Group: Sendable, Identifiable {
        public let title: String
        public let ids: [String]
        public var id: String { title }
        public init(title: String, ids: [String]) {
            self.title = title
            self.ids = ids
        }
    }

    /// The places in groups, in the grid's order (the sidebar's place ids where it has one): every place the iPhone's More list
    /// had, so none goes missing when Go takes its tab; subjects and notebooks stay on the Subjects tab.
    public static let groups: [Group] = [
        Group(title: "Your day", ids: ["today", "tasks", "calendar", "inbox", "planner", "habits", "stickies", "time", "someday"]),
        Group(title: "Study", ids: ["study", "learn", "physics10", "studywalk", "exams", "courses", "books", "recordings", "applications"]),
        Group(title: "Everything else", ids: ["drop", "mail", "messages", "clients", "claude", "notices", "ideas", "wallet", "browser", "youtube", "money", "spending", "paying", "invoices", "budget", "mytools", "reports", "studio", "workshop", "smarthome", "travel", "printer", "files", "history", "home", "settings", "guide"]),
    ]

    /// Every place, in the grid's order.
    public static var places: [String] {
        var out: [String] = []
        for g in groups { out += g.ids }
        return out
    }

    /// The hidden tiles in the stored words ("exams,files").
    public static func hidden(_ raw: String) -> Set<String> {
        Set(raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    /// The stored words after hiding a shown tile or showing a hidden one (sorted, so the same set reads the same).
    public static func toggled(_ raw: String, _ id: String) -> String {
        var set = hidden(raw)
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        return set.sorted().joined(separator: ",")
    }

    /// `ids` without the hidden ones, in their order.
    public static func shown(_ ids: [String], hidden raw: String) -> [String] {
        let h = hidden(raw)
        return ids.filter { !h.contains($0) }
    }

    /// What a nexus:// link's host asks for (the widget's tiles, App Shortcuts); nil for hosts the app reads elsewhere.
    public enum Link: Equatable, Sendable {
        /// Go itself.
        case launcher
        /// Capture anything (the camera, or say or type).
        case capture
        /// The add sheet: a task.
        case task
        /// Say it: a few things said at once.
        case sayIt
        /// The one box (Go anywhere), where a feature's name and Tab does it.
        case search
        /// A place by its id (`places`).
        case place(String)
    }

    public static func link(_ host: String) -> Link? {
        switch host.lowercased() {
        case "go", "launcher": return .launcher
        case "capture": return .capture
        case "add", "task": return .task
        case "say", "sayit": return .sayIt
        case "search", "find": return .search
        default:
            let h = host.lowercased()
            // learn needs a subject: Go's tile asks which; a link can't
            return places.contains(h) && h != "learn" ? .place(h) : nil
        }
    }
}

import Foundation

/// Tasks' saved views (Dec 17 2026; the laptop's Views menu, nexus backend `taskviews.rs`): a lens, the subjects and tags picked,
/// cards or list, grouping and Shortest first, kept under a name in the data folder's `views/tasks.json`, so the laptop, the iPad
/// and the iPhone have the same views. The backend reads and writes the file (`taskViews`, `taskViewSave`, `taskViewForget`);
/// this is the shape the screens use and the laptop's lens names.
public struct TaskView: Equatable, Identifiable {
    public var name: String
    public var lens: Planning.Lens
    /// "cards" or "list"
    public var view: String
    /// "none" or "subject"
    public var group: String
    /// workstream ids ("inbox" for the Inbox)
    public var ws: [String]
    public var tags: [String]
    public var short: Bool
    public var id: String { name }

    public init(name: String, lens: Planning.Lens, view: String, group: String, ws: [String], tags: [String], short: Bool) {
        self.name = name
        self.lens = lens
        self.view = view
        self.group = group
        self.ws = ws
        self.tags = tags
        self.short = short
    }

    /// the groupings both apps know ("when" = By day, Dec 20 2026); anything else reads as none
    public static let groups = ["none", "subject", "when"]

    /// one view of the backend's answer; nil for a lens this app doesn't have
    public init?(_ v: JSONValue) {
        guard let name = v["name"]?.string, let lens = Planning.Lens(laptopId: v["lens"]?.string ?? "all") else { return nil }
        self.init(name: name, lens: lens, view: v["view"]?.string == "list" ? "list" : "cards",
                  group: Self.groups.contains(v["group"]?.string ?? "") ? v["group"]?.string ?? "none" : "none",
                  ws: (v["ws"]?.array ?? []).compactMap(\.string), tags: (v["tags"]?.array ?? []).compactMap(\.string),
                  short: v["short"]?.bool == true)
    }

    /// `{views: [...]}` from taskViews, taskViewSave or taskViewForget
    public static func list(_ answer: JSONValue) -> [TaskView] { (answer["views"]?.array ?? []).compactMap { TaskView($0) } }

    /// what taskViewSave takes as `view`
    public var json: JSONValue {
        var o: [(String, JSONValue)] = [("name", .string(name)), ("lens", .string(lens.laptopId)), ("view", .string(view)), ("group", .string(group))]
        o.append(("ws", .array(ws.map { JSONValue.string($0) })))
        o.append(("tags", .array(tags.map { JSONValue.string($0) })))
        if short { o.append(("short", .bool(true))) }
        return .object(o)
    }
}

extension Planning.Lens {
    /// the laptop's name for the lens (Tasks.tsx LENSES ids), as views/tasks.json keeps it
    public var laptopId: String {
        switch self {
        case .all: return "all"
        case .deadlines: return "deadlines"
        case .waiting: return "waiting"
        case .noDate: return "nodate"
        case .slipped: return "slipped"
        case .quiet: return "quiet"
        case .done: return "done"
        case .sometime: return "sometime"
        case .someday: return "someday"
        }
    }

    public init?(laptopId: String) {
        guard let l = Planning.Lens.allCases.first(where: { $0.laptopId == laptopId }) else { return nil }
        self = l
    }
}

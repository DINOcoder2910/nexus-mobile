import Foundation

/// Tasks' saved views (Dec 17 2026; what they hide since Dec 21; the laptop's Views menu, nexus backend `taskviews.rs`): a lens, the subjects and tags picked,
/// cards or list, grouping and Shortest first, kept under a name in the data folder's `views/tasks.json`, so the laptop, the iPad
/// and the iPhone have the same views. This is the shape the screens use and the laptop's lens names; TaskViewsFile reads and writes
/// the file.
public struct TaskView: Equatable, Identifiable {
    public var name: String
    public var lens: Planning.Lens
    /// "cards", "list" or "table"
    public var view: String
    /// "none" or "subject"
    public var group: String
    /// workstream ids ("inbox" for the Inbox)
    public var ws: [String]
    public var tags: [String]
    public var short: Bool
    /// what the view hides (Dec 21 2026, his ask to hide places and tags, not only show some): the places whose own tasks and the
    /// tags whose tasks are left out (`hideWs`, `hideTags` in the file, only when not empty)
    public var hideWs: [String] = []
    public var hideTags: [String] = []
    /// what a view of the Table look shows, in the shape every table's views have (TableViews); only with `view` "table"
    public var table: JSONValue?
    /// there once a view was renamed; until then it goes by its name
    public var own: String?
    public var id: String { own ?? name }

    static let looks = ["cards", "list", "table"]

    public init(name: String, lens: Planning.Lens, view: String, group: String, ws: [String], tags: [String], short: Bool, hideWs: [String] = [], hideTags: [String] = []) {
        self.hideWs = hideWs
        self.hideTags = hideTags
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
        self.init(name: name, lens: lens, view: Self.looks.contains(v["view"]?.string ?? "") ? v["view"]?.string ?? "cards" : "cards",
                  group: Self.groups.contains(v["group"]?.string ?? "") ? v["group"]?.string ?? "none" : "none",
                  ws: (v["ws"]?.array ?? []).compactMap(\.string), tags: (v["tags"]?.array ?? []).compactMap(\.string),
                  short: v["short"]?.bool == true,
                  hideWs: (v["hideWs"]?.array ?? []).compactMap(\.string), hideTags: (v["hideTags"]?.array ?? []).compactMap(\.string))
        if view == "table", v["table"]?.object != nil { table = v["table"] }
        let said = v["id"]?.string?.trimmingCharacters(in: .whitespaces) ?? ""
        own = said.isEmpty || said == name ? nil : said
    }

    /// `{views: [...]}`, the file or the backend's answer
    public static func list(_ answer: JSONValue) -> [TaskView] { (answer["views"]?.array ?? []).compactMap { TaskView($0) } }

    /// the view as the file has it
    public var json: JSONValue {
        var o: [(String, JSONValue)] = [("name", .string(name)), ("lens", .string(lens.laptopId)), ("view", .string(view)), ("group", .string(group))]
        o.append(("ws", .array(ws.map { JSONValue.string($0) })))
        o.append(("tags", .array(tags.map { JSONValue.string($0) })))
        if short { o.append(("short", .bool(true))) }
        if !hideWs.isEmpty { o.append(("hideWs", .array(hideWs.map { JSONValue.string($0) }))) }
        if !hideTags.isEmpty { o.append(("hideTags", .array(hideTags.map { JSONValue.string($0) }))) }
        if view == "table", let table { o.append(("table", table)) }
        if let own { o.append(("id", .string(own))) }
        return .object(o)
    }
}

/// `views/tasks.json` read and written by the laptop's rules (nexus backend `taskviews.rs`): a name already there is replaced where it
/// stands, a renamed view keeps what it goes by, what this version doesn't know stays (in the file, in a view, and in a view's table),
/// and a file with a mistake in it is never written over. In Swift, so the views of the Table look don't wait for a newer core.
public enum TaskViewsFile {
    public static let path = "views/tasks.json"
    /// what stands there before the first view: Undo of that one leaves this, which the laptop can read (an empty file it can't)
    public static let blank = "{\n  \"views\": []\n}\n"
    /// the keys of a view this version writes itself
    static let keys: Set<String> = ["id", "name", "lens", "view", "group", "ws", "tags", "short", "hideWs", "hideTags", "table"]

    private static func read(_ text: String?) throws -> JSONValue {
        guard let text else { return .object([("views", .array([]))]) }
        let plain = text.hasPrefix("\u{feff}") ? String(text.dropFirst()) : text
        guard let doc = try? JSONValue.parse(plain), doc.object != nil, doc["views"] == nil || doc["views"]?.array != nil else {
            throw TableViews.Problem("\(path) has a mistake in it, so nothing was changed. Put it right or delete it.")
        }
        return doc
    }
    private static func goesBy(_ v: JSONValue) -> String { (v["id"]?.string ?? v["name"]?.string ?? "").trimmingCharacters(in: .whitespaces) }
    private static func written(_ doc: JSONValue, _ list: [JSONValue]) -> String { doc.setting("views", .array(list)).pretty + "\n" }
    private static func named(_ name: String) throws -> String {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.isEmpty { throw TableViews.Problem("A view needs a name.") }
        if n.unicodeScalars.count > 60 { throw TableViews.Problem("Keep a view's name under 60 letters.") }
        return n
    }

    public static func list(_ text: String?) -> [TaskView] { (try? read(text)).map { TaskView.list($0) } ?? [] }

    /// Tasks' views as its table has them: each by what it goes by, with its table part (none for one of the Cards or the List).
    public static func tables(_ views: [TaskView]) -> [TableSavedView] {
        views.map { TableSavedView(id: $0.id, name: $0.name, raw: $0.table ?? .object([])) }
    }

    /// The file with this view in it, and what the view goes by.
    public static func save(_ text: String?, _ view: TaskView) throws -> (text: String, id: String) {
        let doc = try read(text)
        var list = doc["views"]?.array ?? []
        var view = view
        view.name = try named(view.name)
        let byId = view.own.flatMap { id in list.firstIndex { goesBy($0) == id } }
        let byName = list.firstIndex { $0["name"]?.string == view.name }
        if let byId, let byName, byId != byName { throw TableViews.Problem("There is already a view called \(view.name).") }
        guard let at = byId ?? byName else {
            // (a renamed view may still go by this name)
            func taken(_ id: String) -> Bool { list.contains { goesBy($0) == id } }
            view.own = nil
            if taken(view.name) {
                var n = 2
                while taken("\(view.name) \(n)") { n += 1 }
                view.own = "\(view.name) \(n)"
            }
            list.append(view.json)
            return (written(doc, list), view.id)
        }
        let id = goesBy(list[at])
        view.own = id == view.name ? nil : id
        let kept = (list[at].object ?? []).filter { !keys.contains($0.0) }
        list[at] = .object((view.json.object ?? []) + kept)
        return (written(doc, list), id)
    }

    /// The Table look under a new name: `now` is what the screen lists (its lens, places and tags). A name in use is refused, so a view
    /// of the Cards is never lost to one of the Table.
    public static func saveTable(_ text: String?, _ now: TaskView, look: TableLook) throws -> (text: String, id: String) {
        let name = try named(now.name)
        if list(text).contains(where: { $0.name == name }) { throw TableViews.Problem("There is already a view called \(name).") }
        var v = now
        v.view = "table"
        v.own = nil
        v.table = look.json()
        return try save(text, v)
    }

    /// The Table look and what is listed now, into the view that goes by `id`. What it says of columns this screen doesn't have stays.
    public static func updateTable(_ text: String?, id: String, _ now: TaskView, look: TableLook, known: [String: TableKind]) throws -> (text: String, id: String) {
        guard let old = list(text).first(where: { $0.id == id }) else { throw TableViews.Problem("That view isn't there any more.") }
        var v = now
        v.name = old.name
        v.own = id
        v.view = "table"
        v.table = TableViews.part(of: old.table, look: look, known: known)
        return try save(text, v)
    }

    /// The file with only this view's name changed.
    public static func rename(_ text: String?, id: String, name: String) throws -> String {
        let doc = try read(text)
        let name = try named(name)
        let list = doc["views"]?.array ?? []
        if list.contains(where: { $0["name"]?.string == name && goesBy($0) != id }) { throw TableViews.Problem("There is already a view called \(name).") }
        return written(doc, list.map { v in
            guard goesBy(v) == id else { return v }
            let renamed = v.setting("name", .string(name))
            if id == name { return .object((renamed.object ?? []).filter { $0.0 != "id" }) }
            return renamed.setting("id", .string(id))
        })
    }

    /// The file without this view (one already deleted on another device is what was asked for).
    public static func drop(_ text: String?, id: String) throws -> String {
        let doc = try read(text)
        return written(doc, (doc["views"]?.array ?? []).filter { goesBy($0) != id })
    }
}

extension Planning.Lens {
    /// the laptop's name for the lens (Tasks.tsx LENSES ids), as views/tasks.json keeps it
    public var laptopId: String {
        switch self {
        case .all: return "all"
        case .deadlines: return "deadlines"
        case .waiting: return "waiting"
        case .asks: return "asks"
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

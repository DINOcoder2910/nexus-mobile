import Foundation

/// The sidebar as he arranged it, kept in the data folder's `nexus.yaml` under `sidebar:` (the laptop's Edit sidebar and pins,
/// Dec 2026; nexus docs/data-format.md "nexus.yaml"): the places' order, the rows under More, the rows shown only while they
/// have something new, pins, and each subject's tabs turned off. `ipad:` holds the same keys for the iPad only: the iPad reads
/// the laptop's choices, then its own over them, and its Edit sidebar writes only `ipad:` (pins are shared both ways).
public struct SidebarLayout: Equatable {
    public struct Pin: Equatable, Hashable {
        public var title: String
        public var to: String
        public init(title: String, to: String) { self.title = title; self.to = to }
    }

    public var order: [String] = []
    public var hidden: [String] = []
    /// nil: never set, so the default (the Inbox's sources fold into the Inbox) applies
    public var quiet: [String]?
    public var pins: [Pin] = []
    public var tabs: [String: [String]] = [:]
    /// each subject's tools pinned at the top of its Study, by the laptop's tool keys (Shelf.tsx; Dec 9 2026). A subject with an
    /// empty list took them all off; one not here has the first tool of each group.
    public var study: [String: [String]] = [:]
    /// the classes and projects in his order (dragged in the laptop's sidebar, Dec 21 2026): within a group the ones named come
    /// first, as named, then the rest as they came (by name)
    public var subjects: [String] = []
    /// the sidebar's sections in his order (dragged by their headings on the laptop): group ids and `notebooks`
    public var groups: [String] = []

    public init(order: [String] = [], hidden: [String] = [], quiet: [String]? = nil, pins: [Pin] = [], tabs: [String: [String]] = [:]) {
        self.order = order; self.hidden = hidden; self.quiet = quiet; self.pins = pins; self.tabs = tabs
    }

    /// The rows shown only while they have something new. With no layout at all the iPad keeps every row, as it always had (the
    /// laptop folds its Inbox's sources by default, and writes that down the first time he edits its sidebar).
    public var quietNow: [String] { quiet ?? [] }

    public enum Show: String, CaseIterable { case shown, quiet, hidden }
    public func show(_ id: String) -> Show { hidden.contains(id) ? .hidden : quietNow.contains(id) ? .quiet : .shown }
    public func setting(_ id: String, _ s: Show) -> SidebarLayout {
        var l = self
        let q = quietNow.filter { $0 != id }
        l.hidden = hidden.filter { $0 != id }
        l.quiet = s == .quiet ? q + [id] : q
        if s == .hidden { l.hidden.append(id) }
        return l
    }

    /// `ids` in his order: the ones `order` names, as it names them; one it doesn't name (a new place, as Claude on Dec 21 2026)
    /// goes right after the place before it in `ids` that it does name (the laptop's Sidebar.tsx `orderedPlaces`), else at the end.
    public func ordered(_ ids: [String]) -> [String] {
        let named = order.filter { ids.contains($0) }
        var out = named
        var tail: [String] = []
        for (k, id) in ids.enumerated() where !named.contains(id) {
            var at: Int?
            var j = k - 1
            while j >= 0 && at == nil {
                if let i = out.firstIndex(of: ids[j]) { at = i + 1 }
                j -= 1
            }
            if let at { out.insert(id, at: at) } else { tail.append(id) }
        }
        return out + tail
    }

    /// `rows` in the order `by` names (`subjects`, `groups`): the named ones first, as named, then the rest as they came
    public static func inOrder<T>(_ rows: [T], by order: [String], id: (T) -> String) -> [T] {
        guard !order.isEmpty else { return rows }
        let at = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return rows.enumerated().sorted { a, b in
            (at[id(a.element)] ?? order.count + a.offset, a.offset) < (at[id(b.element)] ?? order.count + b.offset, b.offset)
        }.map(\.element)
    }

    // MARK: reading

    /// The layout the iPad uses: the shared keys, each overridden by `ipad:`'s when it has that key. Pins are the shared ones.
    public static func forIPad(_ nexusYaml: String) -> SidebarLayout {
        guard let doc = try? YamlValue.document(nexusYaml), let side = doc["sidebar"], side.object != nil else { return SidebarLayout() }
        var l = read(side)
        if let pad = side["ipad"], pad.object != nil {
            let p = read(pad)
            if pad["order"] != nil { l.order = p.order }
            if pad["hidden"] != nil { l.hidden = p.hidden }
            if pad["quiet"] != nil { l.quiet = p.quiet }
            if pad["tabs"] != nil { l.tabs = p.tabs }
        }
        return l
    }

    /// The iPad's own part (`sidebar: ipad:`), nil when it has none: kept as it is when only the shared pins change.
    public static func iPadOwn(_ nexusYaml: String) -> SidebarLayout? {
        guard let doc = try? YamlValue.document(nexusYaml), let pad = doc["sidebar"]?["ipad"], pad.object != nil else { return nil }
        return read(pad)
    }

    static func words(_ v: JSONValue?) -> [String] { (v?.array ?? []).compactMap { $0.text1?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }

    static func read(_ v: JSONValue) -> SidebarLayout {
        var l = SidebarLayout()
        l.order = words(v["order"])
        l.hidden = words(v["hidden"])
        l.subjects = words(v["subjects"])
        l.groups = words(v["groups"])
        if v["quiet"] != nil || v["order"] != nil || v["hidden"] != nil { l.quiet = words(v["quiet"]) }
        l.pins = (v["pins"]?.array ?? []).compactMap { p in
            guard let to = p["to"]?.text1, !to.isEmpty else { return nil }
            return Pin(title: p["title"]?.text1 ?? to, to: to)
        }
        for (id, off) in v["tabs"]?.object ?? [] { let w = words(off); if !w.isEmpty { l.tabs[id] = w } }
        for (id, keys) in v["study"]?.object ?? [] where keys.array != nil && !id.trimmingCharacters(in: .whitespaces).isEmpty { l.study[id] = words(keys) }
        return l
    }

    /// nexus.yaml with a subject's pinned Study tools (`sidebar: study: <id>:`, shared with the laptop), the rest as it was
    public static func writingStudy(_ nexusYaml: String, id: String, keys: [String]) throws -> String {
        let doc = try YamlValue.document(nexusYaml)
        var side: [(String, JSONValue)] = doc["sidebar"]?.object ?? []
        var study: [(String, JSONValue)] = side.first { $0.0 == "study" }?.1.object ?? []
        let list: JSONValue = .array(keys.map { .string($0) })
        if let i = study.firstIndex(where: { $0.0 == id }) { study[i].1 = list } else { study.append((id, list)) }
        if let i = side.firstIndex(where: { $0.0 == "study" }) { side[i].1 = .object(study) } else { side.append(("study", .object(study))) }
        return try DetailEdit.set(nexusYaml, key: "sidebar", .object(side))
    }

    // MARK: writing

    /// nexus.yaml with the iPad's own layout in `sidebar: ipad:` (Reset: nil) and the shared pins, the rest of the file as it was.
    public static func writingIPad(_ nexusYaml: String, _ pad: SidebarLayout?, pins: [Pin]) throws -> String {
        let doc = try YamlValue.document(nexusYaml)
        var side: [(String, JSONValue)] = (doc["sidebar"]?.object ?? []).filter { $0.0 != "ipad" && $0.0 != "pins" }
        if !pins.isEmpty { side.append(("pins", .array(pins.map { .object([("title", .string($0.title)), ("to", .string($0.to))]) }))) }
        if let pad {
            var o: [(String, JSONValue)] = []
            if !pad.order.isEmpty { o.append(("order", .array(pad.order.map { .string($0) }))) }
            if !pad.hidden.isEmpty { o.append(("hidden", .array(pad.hidden.map { .string($0) }))) }
            if let q = pad.quiet { o.append(("quiet", .array(q.map { .string($0) }))) }
            if !pad.tabs.isEmpty { o.append(("tabs", .object(pad.tabs.sorted { $0.key < $1.key }.map { ($0.key, .array($0.value.map { .string($0) })) }))) }
            if !o.isEmpty { side.append(("ipad", .object(o))) }
        }
        return try DetailEdit.set(nexusYaml, key: "sidebar", side.isEmpty ? nil : .object(side))
    }
}

/// A place path from the laptop's registry (desktop/src/nav/registry.ts), as the iPad reads it.
public enum PlacePath: Equatable {
    case place(String)
    case subject(String, view: String, at: String?)
    case notebook(String), board(String), pdf(String), file(String)
    case screen(String)
    /// the Workshop ("") or a build's page in it
    case workshop(String)

    public init?(_ path: String) {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard let head = parts.first else { return nil }
        let rest = parts.dropFirst().joined(separator: "/")
        switch head {
        case "place": guard parts.count >= 2, !parts[1].isEmpty else { return nil }; self = .place(parts[1])
        case "subject":
            guard parts.count >= 2, !parts[1].isEmpty else { return nil }
            let at = parts.count > 3 ? parts.dropFirst(3).joined(separator: "/") : nil
            self = .subject(parts[1], view: parts.count > 2 ? parts[2] : "overview", at: at)
        case "notebook": guard !rest.isEmpty else { return nil }; self = .notebook(rest)
        case "board": guard !rest.isEmpty else { return nil }; self = .board(rest)
        case "pdf": guard !rest.isEmpty else { return nil }; self = .pdf(rest)
        case "file": guard !rest.isEmpty else { return nil }; self = .file(rest)
        case "exams", "grapher", "guide", "update", "physics10": self = .screen(head)
        case "workshop": self = .workshop(rest)
        default: return nil
        }
    }
}

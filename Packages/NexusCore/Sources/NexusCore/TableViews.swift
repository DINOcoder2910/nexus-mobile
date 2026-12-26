import Foundation

/// The saved views of a table on a screen: `views/<page>.json` in the data folder (`nexus-views/1`, nexus docs/data-format.md
/// "Table views"), so a view made on the laptop is here and back. The same rules as the laptop's backend (tableviews.rs): keys this
/// version doesn't know stay, on the file and on a view, and a file with a mistake in it shows no views and is never written over.
/// This is the text in and the text out; the screen writes it (NexusStore, so sync hears of it).
public struct TableSavedView: Equatable, Identifiable {
    public let id: String
    public var name: String
    /// the view as the file has it: TableRules.clean makes it safe for a table's columns
    public var raw: JSONValue
    /// where the page's file says more of it than the table is told (the question bank's own filters)
    public var whole: JSONValue?
}

public enum TableViews {
    public struct Problem: Error, Equatable, CustomStringConvertible {
        public let description: String
        public init(_ s: String) { description = s }
    }
    static let format = "nexus-views/1"
    static let fields = ["id", "name", "layout", "by", "filter", "sort", "group", "cols", "calc"]

    /// views/<page>.json; nil for a name no table may have (`tasks` is Tasks' own file, in another shape).
    public static func path(_ page: String) -> String? {
        let ok = (1...60).contains(page.utf8.count) && !page.hasPrefix("-") && page.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
        guard ok, page != "tasks", !["con", "prn", "aux", "nul"].contains(page) else { return nil }
        if page.count == 4, page.hasPrefix("com") || page.hasPrefix("lpt"), page.last?.isNumber == true { return nil } // (Windows keeps those)
        return "views/\(page).json"
    }

    static func read(_ text: String?) throws -> JSONValue {
        // (Undo of the first view saved leaves the file empty: that is no file, not a broken one)
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .object([("format", .string(format)), ("views", .array([]))]) }
        let plain = text.hasPrefix("\u{feff}") ? String(text.dropFirst()) : text
        guard let doc = try? JSONValue.parse(plain), doc.object != nil, doc["views"] == nil || doc["views"]?.array != nil else {
            throw Problem("The file of this list's views has a mistake in it, so nothing was changed. Put it right or delete it.")
        }
        return doc
    }

    /// The views that can be used, in the order they were made. `text` nil = no file yet.
    public static func list(_ text: String?) -> [TableSavedView] {
        ((try? read(text))?["views"]?.array ?? []).compactMap { v in
            guard let id = v["id"]?.string, TableRules.idOK(id), let name = v["name"]?.string, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return TableSavedView(id: id, name: name, raw: v)
        }
    }

    /// The file with this view in it: one whose id is there is replaced where it stands, one without an id (or deleted elsewhere) is added.
    /// `known`: the columns this screen has. What an existing view says of another device's columns stays in it, and so does how it is laid out.
    public static func save(_ text: String?, id: String?, name: String, look: TableLook, known: [String: TableKind]? = nil) throws -> (text: String, view: TableSavedView) {
        try put(text, id: id, name: name) { old in
            guard let old, let known else { return look.json() }
            return keeping(old, in: look.json(), known)
        }
    }

    /// The same for a page whose views say more than its table does (the question bank's, BankViews): `make` is what the view holds, given
    /// the one that is there.
    static func put(_ text: String?, id: String?, name: String, _ make: (JSONValue?) -> JSONValue) throws -> (text: String, view: TableSavedView) {
        let doc = try read(text)
        var list = doc["views"]?.array ?? []
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { throw Problem("A view needs a name.") }
        if name.count > 60 { throw Problem("Keep a view's name under 60 letters.") }
        if let id, !TableRules.idOK(id) { throw Problem("That view's id can't be used.") }
        let id = id ?? newId(name, list)
        let at = list.firstIndex { $0["id"]?.string == id }
        var out: [(String, JSONValue)] = [("id", .string(id)), ("name", .string(name))]
        out += make(at.map { list[$0] }).object ?? []
        if let at { out += (list[at].object ?? []).filter { !fields.contains($0.0) } }
        let view = JSONValue.object(out)
        if let at { list[at] = view } else { list.append(view) }
        if list.count > 200 { throw Problem("This list has as many views as it can hold. Delete one first.") }
        return (written(doc, list), TableSavedView(id: id, name: name, raw: view))
    }

    /// A look as an existing view takes it: what that one says of columns this screen doesn't have stays in it (Tasks' views keep their
    /// table under a key of its own, TaskViewsFile).
    static func part(of old: JSONValue?, look: TableLook, known: [String: TableKind]) -> JSONValue {
        guard let old, old.object != nil else { return look.json() }
        let kept = keeping(old, in: look.json(), known)
        return .object((kept.object ?? []) + (old.object ?? []).filter { !fields.contains($0.0) })
    }

    /// Whether a view speaks of a column this screen doesn't have (one of the laptop's only).
    public static func hasUnknown(_ raw: JSONValue, _ known: [String: TableKind]) -> Bool {
        func gone(_ v: JSONValue) -> Bool { v["col"]?.string.map { known[$0] == nil } ?? false }
        let rules = raw["filter"]?["rules"]?.array ?? []
        return rules.contains { gone($0) || ($0["rules"]?.array ?? []).contains(where: gone) } || (raw["sort"]?.array ?? []).contains(where: gone) || (raw["group"]?.array ?? []).contains(where: gone)
    }

    static func keeping(_ old: JSONValue, in new: JSONValue, _ known: [String: TableKind]) -> JSONValue {
        func gone(_ v: JSONValue) -> Bool { v["col"]?.string.map { known[$0] == nil } ?? false }
        var out = new
        for key in ["sort", "group"] {
            let extra = (old[key]?.array ?? []).filter(gone)
            if !extra.isEmpty { out = out.setting(key, .array((out[key]?.array ?? []) + extra)) }
        }
        let cols = (old["cols"]?.array ?? []).filter { $0.string.map { known[$0] == nil } ?? false }
        if !cols.isEmpty { out = out.setting("cols", .array((out["cols"]?.array ?? []) + cols)) }
        let calc = (old["calc"]?.object ?? []).filter { known[$0.0] == nil }
        if !calc.isEmpty { out = out.setting("calc", .object((out["calc"]?.object ?? []) + calc)) }
        if out["layout"] == nil, let l = old["layout"] { out = out.setting("layout", l) }
        if out["by"] == nil, let b = old["by"], b.string.map({ known[$0] == nil }) ?? false { out = out.setting("by", b) }
        // a condition of its own is added again; a group he left as it was takes back what this screen couldn't show of it
        var rules = out["filter"]?["rules"]?.array ?? []
        for r in old["filter"]?["rules"]?.array ?? [] {
            if gone(r) { rules.append(r) }
            guard let inner = r["rules"]?.array, inner.contains(where: gone) else { continue }
            let shown = TableRules.clean(.object([("filter", .object([("rules", .array([r]))]))]), kinds: known).filter.json["rules"]?.array?.first
            if shown == nil { rules.append(r) } else if let i = rules.firstIndex(where: { $0 == shown }) { rules[i] = r }
        }
        if let f = out["filter"] { out = out.setting("filter", f.setting("rules", .array(rules))) }
        return out
    }

    /// The file with only this view's name changed: whatever else it holds stays as it is, also a column this app doesn't know.
    public static func rename(_ text: String?, id: String, name: String) throws -> String {
        let doc = try read(text)
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { throw Problem("A view needs a name.") }
        if name.count > 60 { throw Problem("Keep a view's name under 60 letters.") }
        return written(doc, (doc["views"]?.array ?? []).map { $0["id"]?.string == id ? $0.setting("name", .string(name)) : $0 })
    }

    /// The file without this view (one already deleted on another device is what was asked for).
    public static func drop(_ text: String?, id: String) throws -> String {
        let doc = try read(text)
        return written(doc, (doc["views"]?.array ?? []).filter { $0["id"]?.string != id })
    }

    private static func written(_ doc: JSONValue, _ list: [JSONValue]) -> String {
        let doc = doc["format"] == nil ? doc.setting("format", .string(format)) : doc
        return doc.setting("views", .array(list)).pretty + "\n"
    }

    static func newId(_ name: String, _ list: [JSONValue]) -> String {
        var s = ""
        for c in name.lowercased().unicodeScalars {
            if (97...122).contains(c.value) || (48...57).contains(c.value) { s.unicodeScalars.append(c) } else if !s.isEmpty && !s.hasSuffix("-") { s += "-" }
            if s.count >= 28 { break }
        }
        while s.hasSuffix("-") { s.removeLast() }
        // (apart from the screen's own views, whose ids are plain words)
        let base = "my-" + (s.isEmpty ? "view" : s)
        func taken(_ id: String) -> Bool { list.contains { $0["id"]?.string == id } }
        if !taken(base) { return base }
        var n = 2
        while taken("\(base)-\(n)") { n += 1 }
        return "\(base)-\(n)"
    }
}

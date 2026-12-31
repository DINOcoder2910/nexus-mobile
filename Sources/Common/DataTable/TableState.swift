import SwiftUI
import NexusCore

/// A view of the screen's own: it can be changed on screen and reset, not renamed or deleted. A look without columns has the usual ones.
struct TablePageView {
    let id: String, name: String
    var look = TableLook()
    /// what an empty one says ("Nothing left to read.")
    var empty: String?
}

/// A page whose views are a file of its own, in its own shape (Tasks: what is listed and what the table shows are one view under one
/// name): how they are read and written, and what a press of one does besides showing it.
struct TableKeeping {
    let path: String
    /// what is written before the first view, so its Undo leaves a file every device can read
    let blank: String
    let list: (String?) -> [TableSavedView]
    let saveNew: (_ text: String?, _ name: String, _ look: TableLook) throws -> (text: String, id: String)
    let update: (_ text: String?, _ id: String, _ look: TableLook) throws -> String
    let rename: (_ text: String?, _ id: String, _ name: String) throws -> String
    let drop: (_ text: String?, _ id: String) throws -> String
    let pressed: (String) -> Void
    /// the page's own filters are other than this view's, so there is something to save though the table is as it was
    var differs: ((TableSavedView) -> Bool)?
    var elsewhere: Elsewhere?

    /// Views that are no file this app writes itself (the card library's, which the backend keeps in a tag's file): the text the rest of
    /// this works on is made and taken here, and the page's own store puts Undo on the bar. `path` and `blank` are then not used.
    struct Elsewhere {
        /// another number when they changed, so the table reads them again
        let turn: Int
        let read: () -> String
        let write: (_ text: String, _ message: String, NexusStore) -> Void
    }
}

/// What a DataTable is told: its page (a plain slug, the same as the laptop's, since views/<page>.json is shared), its columns with the
/// laptop's ids, and the views it opens with.
struct TableSpec<Row: Identifiable & Equatable> where Row.ID == String {
    let page: String
    /// "ask or idea", "asks and ideas"
    let one: String, many: String
    let columns: [DataColumn<Row>]
    let views: [TablePageView]
    /// whose list it is (a project's, a subject's): each has its own Find and place, the saved views are the page's
    var of: String?
    var findPrompt = "Find"
    /// the page draws its own Find box over the list (bound to TableState.q), so none goes in the bar at the top
    var ownFind = false
    /// Find by more than the columns on screen say
    var find: ((Row, String) -> Bool)?
    /// a row of the table look tapped (the screen's own row opens by itself)
    var open: ((Row) -> Void)?
    /// what stands where there are no rows at all
    var empty: String?
    /// the page has its own Find, its own switch to the table, and its own words for nothing here (Tasks): the table shows none of them
    var ownHead = false
    var keeping: TableKeeping?
    /// the list's name over its views, where the page holds more than the list (Money)
    var title: String?
    /// the words over the columns of the screen's own row, as the first row of a list without groups
    var heads: (() -> AnyView)?
    /// what a row of the table look starts with, pressed by itself (a task's ring); none otherwise
    var tick: ((Row) -> AnyView)?
    /// a redrawn screen's list (Dec 28 2026): across its whole column on the page's own tone, hairlines between rows, quiet headings that
    /// stay while their rows go by, and no bar over it: everything the bar does opens from a TableViewButton in the screen's own bar
    var framed = false
    /// framed: the row he picked, lit
    var picked: String?
    /// framed: where the hairlines start from the list's edge (the words of a row)
    var lineFrom: CGFloat = 0
    /// framed: a few quiet words beside a heading (by its key, "stands=needs"), and whether it asks something of him
    var says: ((String) -> (words: String?, warns: Bool))?
    /// its rows can stand in columns, be made and be changed where they stand (TableColumns.swift)
    var more: TableMore<Row>?

    /// a row with several choices stands under each, so there its place is part of its id
    static func place(_ id: String, under key: String) -> String { key + "/" + id }

    var kinds: [String: TableKind] { Dictionary(columns.map { ($0.id, $0.kind) }, uniquingKeysWith: { $1 }) }
}

/// Where a page's table stands: the view, what was changed on it, the words in Find, closed headings. Kept while the app runs, so he
/// comes back to it as he left it; the view last used is remembered on this device.
@MainActor @Observable
final class TableState {
    let page: String
    private(set) var saved: [TableSavedView] = []
    private(set) var current: String
    /// the views he changed on screen without saving
    private var changed: [String: TableLook] = [:]
    /// (the iPhone keeps them between starts too: there every section stays as he left it)
    private var shut: [String: [String]] = [:] { didSet { if Device.isPhone && !Self.test { UserDefaults.standard.set(shut, forKey: "table.\(page).shut") } } }
    var q = ""
    var asTable: Bool { didSet { keep(asTable ? "table" : nil, "look") } }
    var problem: String?

    private static var all: [String: TableState] = [:]
    static func of(_ page: String, _ whose: String? = nil) -> TableState {
        let key = whose.map { "\(page)/\($0)" } ?? page
        if let s = all[key] { return s }
        let s = TableState(page)
        all[key] = s
        return s
    }

    /// a UI test starts from the first view, not from what the test before left on this simulator
    private static let test = ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("-NexusTest") }
    private init(_ page: String) {
        self.page = page
        let d = UserDefaults.standard
        current = Self.test ? "" : d.string(forKey: "table.\(page).view") ?? ""
        asTable = !Self.test && d.string(forKey: "table.\(page).look") == "table"
        if Device.isPhone && !Self.test { shut = d.dictionary(forKey: "table.\(page).shut") as? [String: [String]] ?? [:] }
    }
    private func keep(_ v: String?, _ key: String) { if !Self.test { UserDefaults.standard.set(v, forKey: "table.\(page).\(key)") } }

    // MARK: the view on screen

    /// the view he is on; one deleted elsewhere falls back to the first
    func at<Row>(_ spec: TableSpec<Row>) -> String {
        spec.views.contains { $0.id == current } || saved.contains { $0.id == current } ? current : spec.views.first?.id ?? saved.first?.id ?? ""
    }
    func name<Row>(_ spec: TableSpec<Row>) -> String { let id = at(spec); return spec.views.first { $0.id == id }?.name ?? saved.first { $0.id == id }?.name ?? "" }
    func savedNow<Row>(_ spec: TableSpec<Row>) -> TableSavedView? {
        let id = at(spec)
        return spec.views.contains { $0.id == id } ? nil : saved.first { $0.id == id }
    }
    /// the view as it was made
    func base<Row>(_ spec: TableSpec<Row>) -> TableLook {
        let id = at(spec)
        var look = spec.views.first { $0.id == id }?.look ?? TableRules.clean(saved.first { $0.id == id }?.raw, spec.columns)
        if look.cols.isEmpty { look.cols = spec.columns.filter { !$0.hide }.map(\.id) }
        return look
    }
    func look<Row>(_ spec: TableSpec<Row>) -> TableLook {
        let id = at(spec)
        var look = changed[id] ?? base(spec)
        look.shut = shut[id] ?? look.shut
        return look
    }
    func isChanged<Row>(_ spec: TableSpec<Row>) -> Bool {
        if let now = changed[at(spec)], !TableRules.same(now, base(spec)) || (spec.more != nil && (now.layout ?? "table") != (base(spec).layout ?? "table")) { return true }
        guard let differs = spec.keeping?.differs, let mine = savedNow(spec) else { return false }
        return differs(mine)
    }

    /// "list", "table" or "board": the view's own where the page has columns, else what is picked on this device.
    func layout<Row>(_ spec: TableSpec<Row>, slim: Bool) -> String {
        guard let more = spec.more else { return !slim && (asTable || spec.ownHead) ? "table" : "list" }
        let l = look(spec)
        if l.layout == "board", TableRules.placedBy(l, spec.columns, usual: more.usualBy) != nil { return "board" }
        return slim || !(l.layout == nil || l.layout == "table") ? "list" : "table"
    }

    func set<Row>(_ look: TableLook, _ spec: TableSpec<Row>) { changed[at(spec)] = look }
    func reset<Row>(_ spec: TableSpec<Row>) { changed[at(spec)] = nil }
    func go(_ id: String) {
        current = id
        keep(id, "view")
    }
    func close<Row>(_ keys: [String], _ spec: TableSpec<Row>) {
        shut[at(spec)] = keys
    }
    func toggle<Row>(_ key: String, _ spec: TableSpec<Row>) {
        var l = look(spec).shut
        if let i = l.firstIndex(of: key) { l.remove(at: i) } else { l.append(key) }
        close(l, spec)
    }

    /// The rows on screen in their order, for something done to all of them.
    func shown<Row>(_ spec: TableSpec<Row>, _ rows: [Row]) -> [Row] { TableMemo<Row>().answer(spec, rows, look(spec), q, now: true).shown.rows }

    /// A row asked for from elsewhere: Find is cleared, a view that has it shown (`other` when this one doesn't, else the first), as the
    /// list, with the headings over it open. The table look he picked is still there the next time the app runs.
    /// The answer is the row's id in the list, to scroll to: under a heading it isn't the row's alone.
    @discardableResult
    func show<Row>(_ id: String, _ spec: TableSpec<Row>, _ rows: [Row], else other: String? = nil) -> String {
        guard let row = rows.first(where: { $0.id == id }) else { return id }
        q = ""
        let ctx = TableRules.ready(spec.columns, rows, today: Days.today()) { $0 }
        func has() -> Bool { TableRules.passes(row, look(spec).filter, ctx) }
        for v in [spec.views.first?.id, other].compactMap({ $0 }) where !has() { current = v; reset(spec) }
        let now = look(spec)
        var over: Set<String> = [], place: String?
        func walk(_ l: [TableSection<Row>]) {
            for g in l where g.rows.contains(where: { $0.id == id }) {
                over.insert(g.key)
                if let kids = g.kids { walk(kids) } else if place == nil { place = TableSpec<Row>.place(id, under: g.key) }
            }
        }
        walk(TableRules.look(rows, now, ctx).groups ?? [])
        if now.shut.contains(where: over.contains) { close(now.shut.filter { !over.contains($0) }, spec) }
        if asTable { asTable = false; keep("table", "look") }
        return place ?? id
    }

    // MARK: views/<page>.json

    func load<Row>(_ folder: URL, _ spec: TableSpec<Row>) async {
        if let keeping = spec.keeping, let own = keeping.elsewhere {
            let got = keeping.list(own.read())
            if got != saved { saved = got }
            return
        }
        guard let path = spec.keeping?.path ?? TableViews.path(page) else { return }
        let url = folder.appendingPathComponent(path)
        let text = await Task.detached(priority: .utility) { try? FolderAccess.read(url) }.value
        let got = spec.keeping?.list(text) ?? TableViews.list(text)
        if got != saved { saved = got }
    }

    /// nil while there is no file; throws for one that is there and can't be read, so it is never written over
    private func text(_ store: NexusStore, _ keeping: TableKeeping?) throws -> (path: String, text: String?) {
        guard let path = keeping?.path ?? TableViews.path(page) else { throw TableError.page }
        let url = store.folder.appendingPathComponent(path)
        if let keeping, store.snapshot.readOnlyReason == nil, !FileManager.default.fileExists(atPath: url.path) { try FolderAccess.write(url, keeping.blank) }
        return (path, FileManager.default.fileExists(atPath: url.path) ? try FolderAccess.read(url) : nil)
    }
    enum TableError: LocalizedError { case page; var errorDescription: String? { "This list can't keep views." } }

    private func write(_ store: NexusStore, _ keeping: TableKeeping?, _ message: String, _ make: (String?) throws -> String) {
        do {
            if let keeping, let own = keeping.elsewhere {
                if let why = store.snapshot.readOnlyReason { problem = why; return }
                let after = try make(own.read())
                saved = keeping.list(after)
                own.write(after, message, store)
                return
            }
            let (path, before) = try text(store, keeping)
            let after = try make(before)
            if let note = store.writeText(path, after, base: before ?? "", message: message) { problem = note.message; return }
            saved = keeping?.list(after) ?? TableViews.list(after)
        } catch let e as TableViews.Problem {
            problem = e.description
        } catch {
            problem = error.localizedDescription
        }
    }

    /// What is on screen under a name of its own.
    func saveNew<Row>(_ name: String, _ spec: TableSpec<Row>, _ store: NexusStore) {
        let look = look(spec), from = at(spec)
        var id: String?
        write(store, spec.keeping, "Saved the view “\(name)”") { before in
            if let own = spec.keeping {
                let r = try own.saveNew(before, name, look)
                id = r.id
                return r.text
            }
            let r = try TableViews.save(before, id: nil, name: name, look: look, known: spec.kinds)
            id = r.view.id
            return r.text
        }
        guard let id, saved.contains(where: { $0.id == id }) else { return }
        changed[from] = nil
        shut[id] = look.shut
        go(id)
    }
    /// What is on screen, into the saved view he is on.
    func saveChanges<Row>(_ spec: TableSpec<Row>, _ store: NexusStore) {
        guard let v = savedNow(spec) else { return }
        let look = look(spec)
        write(store, spec.keeping, "Changed the view “\(v.name)”") { before in
            if let own = spec.keeping { return try own.update(before, v.id, look) }
            return try TableViews.save(before, id: v.id, name: v.name, look: look, known: spec.kinds).text
        }
        if problem == nil { changed[v.id] = nil }
    }
    func rename<Row>(_ v: TableSavedView, _ name: String, _ spec: TableSpec<Row>, _ store: NexusStore) {
        write(store, spec.keeping, "Renamed the view to “\(name)”") { try spec.keeping?.rename($0, v.id, name) ?? TableViews.rename($0, id: v.id, name: name) }
    }
    func drop<Row>(_ v: TableSavedView, _ spec: TableSpec<Row>, _ store: NexusStore) {
        write(store, spec.keeping, "Deleted the view “\(v.name)”") { try spec.keeping?.drop($0, v.id) ?? TableViews.drop($0, id: v.id) }
    }
}

/// How a table says a day: "14 Mar", with the year when it isn't this one.
enum TableDay {
    static func words(today: String) -> (String) -> String {
        let year = today.prefix(4)
        return { iso in
            let p = iso.split(separator: "-")
            guard p.count == 3, let m = Int(p[1]), let d = Int(p[2].prefix(2)), (1...12).contains(m) else { return iso }
            return "\(d) \(months[m - 1])" + (p[0] == year ? "" : " \(p[0])")
        }
    }
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
}

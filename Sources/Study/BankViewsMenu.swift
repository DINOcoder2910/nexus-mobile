import SwiftUI
import NexusCore

/// His saved views, and what is on now for a new one to keep.
struct BankSavedViews {
    let subject: String
    let filters: [String: String]
    let apply: (TableSavedView) -> Void
}

/// The question bank's View menu (Dec 28 2026): how the questions are shown (`first`), then its views: the filters, order and look
/// saved under a name (Dec 26 2026, the laptop's Views menu). They are the data folder's `views/question-bank.json` (NexusCore
/// BankViews), so a view saved on the laptop is here and one saved here is on the laptop. In the Table look its own View has them. One
/// paper's page has them inside its ⋯ (`inside`; nil: not there).
struct BankViewsMenu<First: View, Sign: View>: View {
    @Environment(NexusStore.self) private var store
    let saved: BankSavedViews
    let id: String
    let says: String
    /// his views as a menu of their own inside this one (true), left out (false), or its rows (nil)
    let inside: Bool?
    @ViewBuilder let first: () -> First
    @ViewBuilder let sign: () -> Sign
    @State private var views: [TableSavedView] = []
    @State private var naming = false
    @State private var name = ""
    @State private var problem: String?

    private var subject: String { saved.subject }

    init(views: BankSavedViews, id: String, says: String, inside: Bool? = nil, @ViewBuilder first: @escaping () -> First, @ViewBuilder label: @escaping () -> Sign) {
        saved = views
        self.id = id
        self.says = says
        self.inside = inside
        self.first = first
        sign = label
    }

    @ViewBuilder private var his: some View {
        ForEach(views) { v in
            Button(v.name) { saved.apply(v) }.accessibilityIdentifier("bank-view")
        }
        Button { name = ""; naming = true } label: { Label("Save this view…", systemImage: "plus") }
            .accessibilityIdentifier("bank-view-save")
        if !views.isEmpty {
            Menu {
                ForEach(views) { v in Button(v.name, role: .destructive) { forget(v) } }
            } label: { Label("Forget", systemImage: "trash") }
            .accessibilityIdentifier("bank-view-forget")
        }
    }

    var body: some View {
        Menu {
            first()
            if inside == nil { SwiftUI.Section("Your views") { his } }
            if inside == true { Menu { his } label: { Label("Your views", systemImage: "bookmark") }.accessibilityIdentifier("bank-views") }
        } label: { sign() }
        .accessibilityLabel(says)
        .accessibilityIdentifier(id)
        .alert("Name this view", isPresented: $naming) {
            TextField("Name", text: $name).accessibilityIdentifier("bank-view-name")
            Button("Save") { save() }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Couldn't change the views", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(problem ?? "") }
        // read again whenever the folder changes (sync brought the laptop's views)
        .task(id: store.snapshot.loadedAt) { await load() }
    }

    private func load() async {
        let url = store.folder.appendingPathComponent(BankViews.path), subject = subject
        views = await Task.detached(priority: .utility) { BankViews.list(try? FolderAccess.read(url), subject: subject) }.value
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        write("Saved the view “\(n)”") { try BankViews.save($0, name: n, filters: saved.filters, subject: subject, look: nil).text }
    }
    private func forget(_ v: TableSavedView) {
        write("Deleted the view “\(v.name)”") { try TableViews.drop($0, id: v.id) }
    }

    /// Reads the file again, changes it and writes it, with Undo on the bar. One that is there and can't be read is never written over.
    private func write(_ message: String, _ make: (String?) throws -> String) {
        do {
            let url = store.folder.appendingPathComponent(BankViews.path)
            if store.snapshot.readOnlyReason == nil, !FileManager.default.fileExists(atPath: url.path) { try FolderAccess.write(url, BankViews.blank) }
            let before = try FolderAccess.read(url)
            let after = try make(before)
            if let note = store.writeText(BankViews.path, after, base: before, message: message) { problem = note.message; return }
            views = BankViews.list(after, subject: subject)
        } catch let e as TableViews.Problem {
            problem = e.description
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// The questions as the table's rows, made once each time they are read: the table sees the same list, so a redraw compares nothing.
final class BankCells {
    private var at = -1
    private var byId: [String: BankRow] = [:]
    private(set) var rows: [BankTable.Row] = []

    func of(_ list: [BankRow], _ version: Int) -> BankCells {
        if at == version { return self }
        at = version
        rows = list.map(\.cells)
        byId = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        return self
    }
    func row(_ id: String) -> BankRow? { byId[id] }
}

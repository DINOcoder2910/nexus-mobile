import SwiftUI
import NexusCore

/// Everyone who wrote to a project (Dec 27 2026, the laptop's list on the project's page): by how it stands, how long they have waited
/// or how he followed up, in the one table (DataTable, NexusCore QueryTable). The card on the project's page opens it.
struct QueriesView: View {
    let project: String
    @State private var model = QueriesModel.shared
    @State private var opened: QueriesCard.Opened?

    var body: some View {
        DataTable(spec, rows: model.pages[project]?.people ?? [], loaded: model.pages[project] != nil) { p in
            Button { open(p) } label: { Label("Open", systemImage: "person.crop.circle") }
        } row: { p in
            QueryRow(person: p) { open(p) }
        }
        .navigationTitle("Queries")
        .sheet(item: $opened) { o in QueryPersonView(project: project, id: o.id) }
        .task { await model.watch(project) }
        .refreshable { await model.load(project) }
    }

    private func open(_ p: Queries.Person) { opened = .init(id: p.id) }

    private var spec: TableSpec<Queries.Person> {
        let views = QueryTable.views.map { TablePageView(id: $0.id, name: $0.name, look: $0.look, empty: $0.empty) }
        return TableSpec(page: "queries", one: "person", many: "people", columns: QueryTable.columns(now: Date()), views: views, of: project,
                         findPrompt: "Find a person", open: { open($0) }, empty: "Nobody has written yet.")
    }
}

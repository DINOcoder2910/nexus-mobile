import SwiftUI
import NexusCore

/// The parts gallery's picture of a DataTable: its bar and rows with made-up books, on a wide iPad the table look too.
struct DataTableExample: View {
    struct Book: Identifiable, Equatable { let id: String, title: String, state: String, shelf: String, due: String, pages: Double }
    @State private var list = TableMemo<Book>()
    @State private var grid = TableMemo<Book>()

    private static let books: [Book] = [
        Book(id: "a", title: "The Sea Around Us", state: "reading", shelf: "Science", due: "2026-03-14", pages: 288),
        Book(id: "b", title: "A Room of One's Own", state: "next", shelf: "Essays", due: "2026-03-28", pages: 172),
        Book(id: "c", title: "The Periodic Table", state: "next", shelf: "Science", due: "", pages: 233),
        Book(id: "d", title: "Things Fall Apart", state: "read", shelf: "Novels", due: "2026-02-20", pages: 209),
    ]
    private static let spec = TableSpec<Book>(
        page: "parts-example", one: "book", many: "books",
        columns: [
            DataColumn("title", "Title", .text, width: 200) { .text($0.title) },
            DataColumn("state", "State", .choice, options: [TableOption("reading", "Reading", mark: "orange"), TableOption("next", "Next"), TableOption("read", "Read", mark: "green")], width: 110) { .text($0.state) },
            DataColumn("shelf", "Shelf", .choice, width: 100) { .text($0.shelf) },
            DataColumn("due", "Due", .date, width: 110) { .text($0.due) },
            DataColumn("pages", "Pages", .number, width: 80) { .number($0.pages) },
        ],
        views: [TablePageView(id: "all", name: "All", look: TableLook(group: [TableGroup("state")], calc: ["pages": "sum"])), TablePageView(id: "due", name: "By day due"), TablePageView(id: "read", name: "Read")])

    var body: some View {
        let state = TableState.of(Self.spec.page), slim = Device.isPhone
        let look = state.look(Self.spec), got = list.answer(Self.spec, Self.books, look, "")
        VStack(alignment: .leading, spacing: 12) {
            TableBar(spec: Self.spec, state: state, got: got, total: Self.books.count, slim: slim)
            ForEach(got.shown.groups ?? []) { g in
                TableHeading(name: g.name, count: g.rows.count, mark: g.mark, key: g.key, shut: false, small: false) {}
                ForEach(g.rows) { b in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.title).font(.nx(.body)).foregroundStyle(Kit.ink)
                        Text("\(b.shelf) · \(Int(b.pages)) pages").font(.nx(.caption)).foregroundStyle(Kit.muted)
                    }
                }
            }
            if !slim {
                var plain: TableLook { var l = look; l.group = []; return l }
                TableGrid(spec: Self.spec, state: state, got: grid.answer(Self.spec, Self.books, plain, ""), look: plain) { _ in EmptyView() }.frame(height: 260)
            }
        }
    }
}

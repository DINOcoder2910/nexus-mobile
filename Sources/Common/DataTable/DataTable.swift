import SwiftUI
import NexusCore

/// A list of the same kind of thing, as a database shows one: views, Find, a filter, an order, groups, columns (Dec 26 2026, his ask
/// that every table and list is "full database quality"). The laptop's twin is desktop/src/parts/DataTable, the rules are shared
/// (NexusCore TableRules) and so are the saved views (views/<page>.json, TableViews): one made there is here, and back.
///
/// It is the whole page's list: `top` are the sections over the rows (a box to add, a note), `row` the screen's own row with its swipes
/// and hold menu, as in any List, `foot` the sections under them where the rows aren't the whole page. A wide iPad can turn the rows into
/// a real table; there `lead` stands over it in place of `top`, nothing under it, and `menu` is a row's hold menu. An iPhone has the views as a strip and one button for the filter, the order and the groups.
struct DataTable<Row: Identifiable & Equatable, Top: View, Lead: View, Foot: View, HoldMenu: View, RowView: View>: View where Row.ID == String {
    let spec: TableSpec<Row>
    let rows: [Row]
    var loaded = true
    @ViewBuilder let top: () -> Top
    @ViewBuilder let lead: () -> Lead
    @ViewBuilder let foot: () -> Foot
    @ViewBuilder let menu: (Row) -> HoldMenu
    @ViewBuilder let row: (Row) -> RowView

    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var across
    @State private var memo = TableMemo<Row>()

    init(_ spec: TableSpec<Row>, rows: [Row], loaded: Bool = true, @ViewBuilder top: @escaping () -> Top = { EmptyView() }, @ViewBuilder lead: @escaping () -> Lead = { EmptyView() },
         @ViewBuilder foot: @escaping () -> Foot = { EmptyView() }, @ViewBuilder menu: @escaping (Row) -> HoldMenu, @ViewBuilder row: @escaping (Row) -> RowView) {
        self.spec = spec
        self.rows = rows
        self.loaded = loaded
        self.top = top
        self.lead = lead
        self.foot = foot
        self.menu = menu
        self.row = row
    }

    var body: some View {
        let state = TableState.of(spec.page, spec.of)
        let look = state.look(spec)
        let got = memo.answer(spec, rows, look, state.q)
        let slim = Device.isPhone || across == .compact
        let layout = state.layout(spec, slim: slim)
        Group {
            if layout == "board", let more = spec.more {
                VStack(alignment: .leading, spacing: 12) {
                    lead().padding(.horizontal, slim ? 16 : 0)
                    if !rows.isEmpty { TableBar(spec: spec, state: state, got: got, total: rows.count, slim: slim).padding(.horizontal, slim ? 16 : 0) }
                    if got.shown.rows.isEmpty {
                        nothing(state, got).padding(.horizontal, slim ? 16 : 0).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    } else {
                        TableBoard(spec: spec, more: more, got: got, look: look, slim: slim, menu: menu)
                    }
                }
                .padding(.horizontal, slim ? 0 : 20).padding(.top, 8)
                .background(Kit.page)
            } else if layout == "table" {
                VStack(alignment: .leading, spacing: 12) {
                    lead()
                    if !rows.isEmpty || !spec.ownHead { TableBar(spec: spec, state: state, got: got, total: rows.count, slim: false) }
                    if got.shown.rows.isEmpty { nothing(state, got).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top) } else {
                        TableGrid(spec: spec, state: state, got: got, look: look, menu: menu)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 8)
                .background(Kit.page)
            } else {
                List {
                    top()
                    bar(state, got, slim)
                    if let groups = got.shown.groups { list(groups, state, look, got.ctx) } else if !got.shown.rows.isEmpty {
                        SwiftUI.Section {
                            if let heads = spec.heads { heads() }
                            ForEach(got.shown.rows) { row($0) }
                            if let more = spec.more, let add = more.add {
                                Button { add(TableRules.startValues(look, got.ctx)) } label: {
                                    Label(more.addWords, systemImage: "plus").font(.nx(.callout)).foregroundStyle(Kit.muted).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).accessibilityIdentifier("table-add")
                            }
                        }
                    }
                    if got.shown.rows.isEmpty { nothing(state, got).bareRow() } else { sums(got, look) }
                    foot()
                }
                .listStyle(.insetGrouped)
                .listSectionSpacing(slim ? 12 : 16)
            }
        }
        .modifier(TableFind(on: !spec.ownHead && !spec.ownFind, q: Binding(get: { state.q }, set: { state.q = $0 }), prompt: spec.findPrompt))
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
        .task(id: store.snapshot.loadedAt) { await state.load(store.folder, spec) } // (sync brought the laptop's views)
        .onChange(of: spec.keeping?.elsewhere?.turn) { Task { await state.load(store.folder, spec) } }
        .alert("Couldn't change the views", isPresented: Binding(get: { state.problem != nil }, set: { if !$0 { state.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(state.problem ?? "") }
    }

    /// the views and the tools over the rows, under the list's name where the page holds more than the list
    @ViewBuilder private func bar(_ state: TableState, _ got: TableMemo<Row>.Answer, _ slim: Bool) -> some View {
        if let title = spec.title {
            SwiftUI.Section {
                if !rows.isEmpty { TableBar(spec: spec, state: state, got: got, total: rows.count, slim: slim).bareRow() }
            } header: { SectionTitle(title: title) }
        } else if !rows.isEmpty {
            SwiftUI.Section { TableBar(spec: spec, state: state, got: got, total: rows.count, slim: slim).bareRow() }
        }
    }

    // MARK: rows under headings

    @ViewBuilder private func list(_ groups: [TableSection<Row>], _ state: TableState, _ look: TableLook, _ ctx: TableContext<Row>) -> some View {
        let closed = Set(look.shut)
        let add = spec.more?.add.map { add in { (under: [TableSection<Row>]) -> () -> Void in { add(TableRules.startValues(look, ctx, under: under)) } } }
        ForEach(groups) { g in
            Section {
                if !closed.contains(g.key) {
                    if let kids = g.kids {
                        ForEach(kids) { k in
                            TableHeading(name: k.name, count: k.rows.count, mark: k.mark, key: k.key, shut: closed.contains(k.key), small: true, tint: spec.more?.tint, toggle: { state.toggle(k.key, spec) }, add: add?([g, k]))
                            if !closed.contains(k.key) { ForEach(under(k)) { row($0.row) } }
                        }
                    } else { ForEach(under(g)) { row($0.row) } }
                }
            } header: {
                TableHeading(name: g.name, count: g.rows.count, mark: g.mark, key: g.key, shut: closed.contains(g.key), small: false, tint: spec.more?.tint, toggle: { withAnimation(Kit.snap) { state.toggle(g.key, spec) } }, add: g.kids == nil ? add?([g]) : nil)
            }
        }
    }
    private struct Under: Identifiable { let id: String; let row: Row }
    private func under(_ g: TableSection<Row>) -> [Under] { g.rows.map { Under(id: TableSpec<Row>.place($0.id, under: g.key), row: $0) } }

    @ViewBuilder private func sums(_ got: TableMemo<Row>.Answer, _ look: TableLook) -> some View {
        let said = got.shown.cols.compactMap { c -> String? in
            guard let r = TableRules.calculate(got.shown.rows, c, look.calc[c.col.id], got.ctx), !r.value.isEmpty else { return nil }
            return "\(c.col.name): \(r.words) \(r.value)"
        }
        if !said.isEmpty {
            Text(said.joined(separator: " · ")).font(.nx(.footnote)).foregroundStyle(Kit.muted).bareRow().accessibilityIdentifier("table-sums")
        }
    }

    // MARK: nothing here

    /// Which condition does it, with a way out: an empty list never leaves him guessing.
    @ViewBuilder private func nothing(_ state: TableState, _ got: TableMemo<Row>.Answer) -> some View {
        if loaded && !got.waiting && !(spec.ownHead && rows.isEmpty) {
            VStack(alignment: .leading, spacing: 10) {
                switch got.hiding {
                case nil:
                    Text(spec.empty ?? "No \(spec.many) yet.")
                case .search?:
                    Text("Nothing here has “\(state.q)”.")
                    Button("Clear Find") { state.q = "" }.buttonStyle(KitButtonStyle(small: true)).accessibilityIdentifier("table-clear-find")
                case .rule(let r)?:
                    let own = state.isChanged(spec) ? nil : spec.views.first { $0.id == state.at(spec) }?.empty
                    if let own { Text(own) } else {
                        let w = TableRules.words(r, got.ctx)
                        Text("Nothing here with \(w.0): \(w.1).")
                        Button("Take it off") { take(off: r, state) }.buttonStyle(KitButtonStyle(small: true)).accessibilityIdentifier("table-take-off")
                    }
                case .all?:
                    Text("Nothing here meets all of that.")
                    Button("Show everything") {
                        var l = state.look(spec)
                        l.filter = TableFilter()
                        state.q = ""
                        state.set(l, spec)
                    }
                    .buttonStyle(KitButtonStyle(small: true)).accessibilityIdentifier("table-show-all")
                }
            }
            .font(.nx(.callout)).foregroundStyle(Kit.muted)
            .padding(.vertical, 12).padding(.horizontal, 4)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("table-none")
        }
    }
    private func take(off r: TableRule, _ state: TableState) {
        var l = state.look(spec)
        if let i = l.filter.rules.firstIndex(of: r) { l.filter.rules.remove(at: i) }
        state.set(l, spec)
    }
}

/// The page's Find in the bar, where the page has none of its own.
private struct TableFind: ViewModifier {
    let on: Bool
    @Binding var q: String
    let prompt: String

    @ViewBuilder
    func body(content: Content) -> some View {
        if on { content.searchable(text: $q, prompt: prompt) } else { content }
    }
}

/// A group's heading: its name and how many, a tap closes it.
struct TableHeading: View {
    let name: String, count: Int, mark: String?, key: String, shut: Bool, small: Bool
    var tint: ((String) -> Color)?
    let toggle: () -> Void
    /// a + after it: a new row that belongs under it
    var add: (() -> Void)?

    var body: some View {
        HStack(spacing: 0) {
            heading
            if let add {
                Button(action: add) { Image(systemName: "plus").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted).frame(width: 44, height: small ? 36 : 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("New in \(name)").accessibilityIdentifier("table-group-add-\(key)")
            }
        }
    }
    private var heading: some View {
        Button(action: toggle) {
            HStack(spacing: 7) {
                Image(systemName: "chevron.down").font(.nx(.caption, .semibold)).foregroundStyle(Kit.faint).rotationEffect(.degrees(shut ? -90 : 0))
                if let mark { Circle().fill(tint?(mark) ?? TableMark.color(mark, name)).frame(width: 8, height: 8) }
                Text("\(name) · \(count)").font(.nx(small ? .subheadline : .headline, .semibold)).foregroundStyle(small ? Kit.muted : Kit.ink)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name) · \(count)")
        .accessibilityValue(shut ? "Closed" : "Open")
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("table-group-\(key)")
    }
}

/// A choice's dot: a state's colour, or a subject's as it is stored.
enum TableMark {
    static func color(_ mark: String, _ key: String) -> Color {
        switch mark {
        case "green": return Theme.accent
        case "orange": return Theme.soon
        case "red": return Theme.late
        case "done", "": return Kit.faint
        default: return Theme.workstream(mark, key: key)
        }
    }
}

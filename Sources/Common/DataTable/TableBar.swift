import SwiftUI
import NexusCore

/// Over the rows: the views, then the tools (a wide iPad) or one button for all of them (an iPhone), then what is filtered as chips.
/// `panel`: all of it under each other, as TableViewButton opens it for a framed list.
struct TableBar<Row: Identifiable & Equatable>: View where Row.ID == String {
    let spec: TableSpec<Row>
    let state: TableState
    let got: TableMemo<Row>.Answer
    let total: Int
    let slim: Bool
    var panel = false

    @Environment(NexusStore.self) private var store
    @State private var open: Tool?
    @State private var sheet = false
    @State private var naming = false
    @State private var renaming: TableSavedView?
    @State private var name = ""
    private enum Tool: String { case filter, sort, group, columns }

    private var look: TableLook { state.look(spec) }
    private var filter: Binding<TableFilter> { bind(\.filter) }
    private func bind<T>(_ key: WritableKeyPath<TableLook, T>) -> Binding<T> {
        Binding(get: { state.look(spec)[keyPath: key] }, set: { v in
            var l = state.look(spec)
            l[keyPath: key] = v
            state.set(l, spec)
        })
    }

    var body: some View {
        Group { if panel { whole } else { bar } }
        .alert("Name this view", isPresented: $naming) {
            TextField("Name", text: $name).accessibilityIdentifier("table-view-name")
            Button("Save") { if !blank { state.saveNew(name, spec, store) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Your other devices get it too.") }
        .alert("Rename the view", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $name).accessibilityIdentifier("table-view-rename")
            Button("Rename") { if let v = renaming, !blank { state.rename(v, name, spec, store) }; renaming = nil }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
    }

    // MARK: all of it in one panel

    private var whole: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Views").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                    Spacer(minLength: 8)
                    more
                }
                ForEach(spec.views, id: \.id) { v in line(v.id, v.name) }
                ForEach(state.saved.filter { s in !spec.views.contains { $0.id == s.id } }) { v in line(v.id, v.name) }
                if state.isChanged(spec) {
                    HStack(spacing: 8) {
                        Button("Save as a view…") { name = ""; naming = true }.buttonStyle(KitButtonStyle(small: true)).accessibilityIdentifier("table-view-save")
                        Button("Undo the changes") { undo() }.buttonStyle(KitButtonStyle(kind: .plain, small: true)).accessibilityIdentifier("table-panel-reset")
                    }
                    .padding(.top, 8)
                }
            }
            part("Filter") { TableFilterPanel(columns: spec.columns, ctx: got.ctx, filter: filter) }
            part("Sort") { TableSortPanel(columns: spec.columns, sort: bind(\.sort)) }
            if layout != "board" { part("Group") { TableGroupPanel(columns: spec.columns, group: bind(\.group), closeAll: closeAll) } }
            if spec.more != nil {
                if lays.count > 1 { shownAs }
                if layout != "list" { part("Columns") { TableColumnsPanel(columns: spec.columns, cols: bind(\.cols)) } }
            } else if !slim {
                HStack {
                    Text("Shown as").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                    Spacer(minLength: 8)
                    looks
                }
                if state.asTable { part("Columns") { TableColumnsPanel(columns: spec.columns, cols: bind(\.cols)) } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    /// a view as a line, the one on screen ticked
    private func line(_ id: String, _ name: String) -> some View {
        let on = state.at(spec) == id
        return Button { withAnimation(Kit.snap) { state.go(id); spec.keeping?.pressed(id) } } label: {
            HStack(spacing: 10) {
                Text(name).font(.nx(.subheadline, on ? .semibold : .regular)).foregroundStyle(Kit.ink).lineLimit(1)
                Spacer(minLength: 8)
                if on { Image(systemName: "checkmark").font(.nx(.footnote, .semibold)).foregroundStyle(Theme.accent) }
            }
            .frame(minHeight: slim ? 44 : 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("table-view-\(id)")
    }

    private var bar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                views
                more
                if slim { one }
            }
            if !slim { tools }
            // (a view of the screen's own says by its name what it keeps out)
            if !look.filter.rules.isEmpty && (state.isChanged(spec) || state.savedNow(spec) != nil) { chips }
        }
        .padding(.vertical, 4)
    }
    private var blank: Bool { name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    // MARK: views

    private var views: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(spec.views, id: \.id) { v in tab(v.id, v.name) }
                    ForEach(state.saved.filter { s in !spec.views.contains { $0.id == s.id } }) { v in tab(v.id, v.name) }
                }
            }
            .onAppear { proxy.scrollTo(state.at(spec)) }
            .onChange(of: state.current) { _, id in withAnimation(Kit.snap) { proxy.scrollTo(id) } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("table-views")
    }
    private func tab(_ id: String, _ name: String) -> some View {
        let on = state.at(spec) == id
        return Button { withAnimation(Kit.snap) { state.go(id); spec.keeping?.pressed(id) } } label: {
            Text(name).font(.nx(.subheadline, on ? .semibold : .regular)).foregroundStyle(on ? Kit.ink : Kit.muted).lineLimit(1)
                .padding(.horizontal, 12).frame(minHeight: 32)
                .background(on ? Kit.selected : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .id(id)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("table-view-\(id)")
    }

    /// The view as it was saved, with the page's own filters it came with.
    private func undo() {
        state.reset(spec)
        if let mine = state.savedNow(spec) { spec.keeping?.pressed(mine.id) }
    }

    private var more: some View {
        let mine = state.savedNow(spec), changed = state.isChanged(spec)
        return Menu {
            if changed {
                if let mine { Button { state.saveChanges(spec, store) } label: { Label("Save changes to “\(mine.name)”", systemImage: "checkmark") }.accessibilityIdentifier("table-view-update") }
            }
            Button { name = ""; naming = true } label: { Label(changed ? "Save as a new view…" : "New view like this…", systemImage: "plus") }.accessibilityIdentifier("table-view-new")
            if changed { Button { undo() } label: { Label("Undo what I changed here", systemImage: "arrow.uturn.backward") }.accessibilityIdentifier("table-view-reset") }
            if let mine {
                Divider()
                Button { name = mine.name; renaming = mine } label: { Label("Rename…", systemImage: "pencil") }.accessibilityIdentifier("table-view-rename-open")
                Button(role: .destructive) { state.drop(mine, spec, store) } label: { Label("Delete “\(mine.name)”", systemImage: "trash") }.accessibilityIdentifier("table-view-delete")
                if TableViews.hasUnknown(mine.raw, spec.kinds) { Text("Part of this view is for the laptop only.") }
            }
        } label: {
            Image(systemName: changed ? "bookmark.fill" : "bookmark").font(.nx(.subheadline)).foregroundStyle(changed ? Theme.accent : Kit.muted).frame(width: 34, height: 32).contentShape(Rectangle())
        }
        .accessibilityLabel(changed ? "Views, this one is changed" : "Views")
        .accessibilityIdentifier("table-views-more")
    }

    // MARK: the tools of a wide iPad

    /// A narrow page beside another drops the count first, then the tools' words (green still says one is on).
    private var tools: some View {
        ViewThatFits(in: .horizontal) {
            toolRow(counted: true).labelStyle(.titleAndIcon)
            toolRow(counted: false).labelStyle(.titleAndIcon)
            toolRow(counted: false).labelStyle(.iconOnly)
        }
    }
    private func toolRow(counted: Bool) -> some View {
        HStack(spacing: 6) {
            tool(.filter, "Filter", "line.3.horizontal.decrease", look.filter.rules.count) { TableFilterPanel(columns: spec.columns, ctx: got.ctx, filter: filter) }
            tool(.sort, "Sort", "arrow.up.arrow.down", look.sort.count) { TableSortPanel(columns: spec.columns, sort: bind(\.sort)) }
            if layout == "board" { byMenu } else {
                tool(.group, "Group", "rectangle.grid.1x2", look.group.count) { TableGroupPanel(columns: spec.columns, group: bind(\.group), closeAll: closeAll) }
            }
            if layout != "list" { tool(.columns, "Columns", "slider.horizontal.3", 0) { TableColumnsPanel(columns: spec.columns, cols: bind(\.cols)) } }
            Spacer(minLength: 8)
            if counted { count }
            if spec.more != nil { lookMenu } else if !spec.ownHead { looks }
        }
    }
    private var layout: String { state.layout(spec, slim: slim) }
    private var placedBy: DataColumn<Row>? { TableRules.placedBy(look, spec.columns, usual: spec.more?.usualBy) }
    /// how the view is laid out, kept with the view; columns only where a column is one choice
    private var lays: [(id: String, name: String, icon: String)] {
        [("list", "List", "list.bullet"), ("table", "Table", "tablecells"), ("board", "Board", "rectangle.split.3x1")]
            .filter { ($0.0 != "table" || !slim) && ($0.0 != "board" || placedBy != nil) }
    }
    private var lookMenu: some View {
        let now = lays.first { $0.id == layout }
        return Menu {
            ForEach(lays, id: \.id) { l in
                Button { withAnimation(Kit.snap) { bind(\.layout).wrappedValue = l.id } } label: { Label(l.name, systemImage: l.id == layout ? "checkmark" : l.icon) }.accessibilityIdentifier("table-look-\(l.id)")
            }
        } label: { Label(now?.name ?? "", systemImage: now?.icon ?? "tablecells").foregroundStyle(Kit.muted) }
            .buttonStyle(KitButtonStyle(kind: .plain, small: true))
            .accessibilityLabel("Shown as \(now?.name ?? "")")
            .accessibilityIdentifier("table-look")
    }
    private var shownAs: some View {
        part("Shown as") {
            HStack(spacing: 8) {
                lookMenu
                if layout == "board" { byMenu }
            }
        }
    }
    private var byMenu: some View {
        Menu {
            ForEach(spec.columns.filter { $0.kind == .choice }) { c in
                Button { bind(\.by).wrappedValue = c.id } label: { if c.id == placedBy?.id { Label(c.name, systemImage: "checkmark") } else { Text(c.name) } }
            }
        } label: { Label("By \(placedBy?.name ?? "")", systemImage: "rectangle.split.3x1").foregroundStyle(Kit.muted).lineLimit(1) }
            .buttonStyle(KitButtonStyle(kind: .plain, small: true))
            .accessibilityIdentifier("table-columns-by")
    }
    private var looks: some View {
        KitSwitch(items: [(false, "List"), (true, "Table")], selection: Binding(get: { state.asTable }, set: { state.asTable = $0 }))
            .fixedSize()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("table-look")
    }
    private func tool<P: View>(_ t: Tool, _ name: String, _ icon: String, _ n: Int, @ViewBuilder _ panel: @escaping () -> P) -> some View {
        Button { open = t } label: { Label(n > 0 ? "\(name) \(n)" : name, systemImage: icon).foregroundStyle(n > 0 ? Theme.accent : Kit.muted) }
            .buttonStyle(KitButtonStyle(kind: .plain, small: true))
            .accessibilityIdentifier("table-\(t.rawValue)")
            .popover(isPresented: Binding(get: { open == t }, set: { if !$0, open == t { open = nil } }), arrowEdge: .top) {
                ScrollView { VStack(alignment: .leading, spacing: 12) { panel() }.padding(16) }
                    .frame(width: 400).frame(minHeight: 180, idealHeight: 320, maxHeight: 560)
                    .background(Kit.page)
                    .presentationCompactAdaptation(.popover)
            }
    }
    private var count: some View {
        let n = got.count
        return Text(n == total ? "\(n)" : "\(n) of \(total)").font(.nx(.footnote)).foregroundStyle(Kit.faint).monospacedDigit().lineLimit(1).fixedSize()
            .accessibilityLabel(n == total ? "\(n) \(n == 1 ? spec.one : spec.many)" : "\(n) of \(total) \(spec.many)")
            .accessibilityIdentifier("table-count")
    }
    private func closeAll(_ shut: Bool) {
        var keys: [String] = []
        if shut { for g in got.shown.groups ?? [] { keys.append(g.key) } }
        state.close(keys, spec)
    }

    // MARK: the iPhone's one button

    private var one: some View {
        let n = look.filter.rules.count
        return Button { sheet = true } label: {
            HStack(spacing: 4) {
                Image(systemName: "line.3.horizontal.decrease")
                if n > 0 { Text("\(n)").monospacedDigit() }
            }
            .foregroundStyle(n > 0 ? Theme.accent : Kit.ink)
        }
        .buttonStyle(KitButtonStyle(small: true))
        .accessibilityLabel(n > 0 ? "Filter, sort and group, \(n) on" : "Filter, sort and group")
        .accessibilityIdentifier("table-tools")
        .sheet(isPresented: $sheet) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        if spec.more != nil, lays.count > 1 { shownAs }
                        part("Filter") { TableFilterPanel(columns: spec.columns, ctx: got.ctx, filter: filter) }
                        part("Sort") { TableSortPanel(columns: spec.columns, sort: bind(\.sort)) }
                        if layout != "board" { part("Group") { TableGroupPanel(columns: spec.columns, group: bind(\.group), closeAll: closeAll) } }
                    }
                    .padding(20)
                }
                .background(Kit.page)
                .navigationTitle(state.name(spec))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if state.isChanged(spec) {
                        ToolbarItem(placement: .cancellationAction) { Button("Reset") { undo() }.accessibilityIdentifier("table-sheet-reset") }
                    }
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { sheet = false }.accessibilityIdentifier("table-sheet-done") }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }
    private func part<P: View>(_ name: String, @ViewBuilder _ panel: () -> P) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
            panel()
        }
    }

    // MARK: what is filtered

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(look.filter.rules.enumerated()), id: \.offset) { i, r in
                    let w = TableRules.words(r, got.ctx)
                    HStack(spacing: 0) {
                        Button { if slim { sheet = true } else { open = .filter } } label: {
                            Text("\(Text(w.0).foregroundStyle(Kit.muted)) \(Text(w.1).foregroundStyle(Kit.ink))").font(.nx(.footnote, .medium)).lineLimit(1).padding(.leading, 10).padding(.trailing, 4).frame(minHeight: 30)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("table-chip-\(i)")
                        Button { remove(i) } label: { Image(systemName: "xmark").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.faint).frame(width: 28, height: 30).contentShape(Rectangle()) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Take off \(w.0) \(w.1)")
                            .accessibilityIdentifier("table-chip-off-\(i)")
                    }
                    .background(Kit.hover, in: Capsule())
                }
                if look.filter.rules.count > 1 { Text(look.filter.any ? "any of these" : "all of these").font(.nx(.caption)).foregroundStyle(Kit.faint) }
            }
        }
    }
    private func remove(_ i: Int) {
        var f = look.filter
        guard f.rules.indices.contains(i) else { return }
        f.rules.remove(at: i)
        filter.wrappedValue = f
    }
}

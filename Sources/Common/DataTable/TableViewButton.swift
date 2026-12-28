import SwiftUI
import NexusCore

/// A framed list's View (TableSpec.framed, Dec 28 2026): the one button in the screen's bar for its views, filter, order, groups and
/// look, in a popover on the iPad and a sheet on the iPhone. On another view than the first it says that one's name; that, or anything
/// changed or filtered on screen, tints it. The panels are the table's own (TableBar `panel`).
///
///     ToolbarItem(placement: .topBarTrailing) { TableViewButton(spec: spec, rows: rows, slim: slim) }
struct TableViewButton<Row: Identifiable & Equatable>: View where Row.ID == String {
    let spec: TableSpec<Row>
    let rows: [Row]
    let slim: Bool
    /// what the page itself shows over the table's views and tools
    var lead: AnyView?
    @State private var open = false

    var body: some View {
        let state = TableState.of(spec.page, spec.of)
        let other = state.at(spec) != spec.views.first?.id, on = other || state.isChanged(spec)
        Button { open = true } label: {
            if slim {
                Image(systemName: on ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle").foregroundStyle(on ? Theme.accent : Kit.ink)
            } else {
                HStack(spacing: 4) {
                    Text(other ? state.name(spec) : "View").font(.nx(.subheadline, .medium)).lineLimit(1).frame(maxWidth: 160)
                    Image(systemName: "chevron.down").font(.nx(.caption2, .semibold))
                }
                .fixedSize()
                .foregroundStyle(on ? Theme.accent : Kit.ink)
            }
        }
        .accessibilityLabel(!on ? "View" : other ? "View, \(state.name(spec))" : "View, changed")
        .accessibilityIdentifier("table-open")
        .popover(isPresented: Binding(get: { open && !slim }, set: { open = $0 }), arrowEdge: .top) {
            ScrollView { panel(state, slim: false).padding(18) }
                .frame(width: 380).frame(minHeight: 320, idealHeight: 600, maxHeight: 680)
                .background(Kit.page)
                .presentationCompactAdaptation(.popover)
        }
        .sheet(isPresented: Binding(get: { open && slim }, set: { open = $0 })) {
            NavigationStack {
                ScrollView { panel(state, slim: true).padding(20) }
                    .background(Kit.page)
                    .navigationTitle("View")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { open = false }.accessibilityIdentifier("table-sheet-done") } }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func panel(_ state: TableState, slim: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let lead { lead }
            TablePanel(spec: spec, rows: rows, state: state, slim: slim)
        }
    }
}

/// (reads the rows only while it is open)
private struct TablePanel<Row: Identifiable & Equatable>: View where Row.ID == String {
    let spec: TableSpec<Row>
    let rows: [Row]
    let state: TableState
    let slim: Bool
    @State private var memo = TableMemo<Row>()

    var body: some View {
        TableBar(spec: spec, state: state, got: memo.answer(spec, rows, state.look(spec), state.q), total: rows.count, slim: slim, panel: true)
    }
}

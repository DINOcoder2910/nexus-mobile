import SwiftUI
import NexusCore

/// The table look (a wide iPad): cells under column heads that stay in sight, sideways when they don't fit. A head's menu sorts, groups,
/// filters, sums or hides its column; a row opens on a tap and has the screen's own hold menu.
struct TableGrid<Row: Identifiable & Equatable, HoldMenu: View>: View where Row.ID == String {
    let spec: TableSpec<Row>
    let state: TableState
    let got: TableMemo<Row>.Answer
    let look: TableLook
    @ViewBuilder let menu: (Row) -> HoldMenu
    @ScaledMetric(relativeTo: .subheadline) private var unit: CGFloat = 1

    private struct Line: Identifiable { let id: String; let line: TableLine<Row> }
    private var lines: [Line] {
        var under = ""
        return got.shown.lines.map { l in
            switch l {
            case .heading(let g, _): under = g.key; return Line(id: "g:" + g.key, line: l)
            case .row(let r, _): return Line(id: "r:\(under)/\(r.id)", line: l)
            }
        }
    }

    var body: some View {
        let widths = got.shown.cols.map { CGFloat($0.col.width) * unit }, whole = widths.reduce(0, +)
        GeometryReader { g in
            // the first column takes what is left over on a wide screen
            let spare = max(0, g.size.width - whole), wide = max(whole, g.size.width)
            let w = widths.enumerated().map { $0.offset == 0 ? $0.element + spare : $0.element }
            ScrollView([.horizontal, .vertical]) {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    SwiftUI.Section {
                        ForEach(lines) { l in line(l.line, w, seen: g.size.width) }
                        if !look.calc.isEmpty { sums(w) }
                    } header: { heads(w) }
                }
                .frame(width: wide)
                .frame(minHeight: g.size.height, alignment: .top)
            }
        }
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .padding(.bottom, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("table-grid")
    }

    // MARK: heads

    private func heads(_ w: [CGFloat]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(got.shown.cols.enumerated()), id: \.element.col.id) { i, c in
                head(c).frame(width: i < w.count ? w[i] : nil, alignment: .leading)
            }
        }
        .frame(minHeight: 38)
        .background(Kit.rests)
        .overlay(alignment: .bottom) { Kit.line.frame(height: 1) }
    }
    private func head(_ c: TableReady<Row>) -> some View {
        let sort = look.sort.first { $0.col == c.col.id }, id = c.col.id
        return Menu {
            Button { set { $0.sort = [TableSort(id)] } } label: { Label(TableWays.words(c.col.kind, desc: false), systemImage: "arrow.up") }
            Button { set { $0.sort = [TableSort(id, desc: true)] } } label: { Label(TableWays.words(c.col.kind, desc: true), systemImage: "arrow.down") }
            if sort != nil { Button { set { $0.sort.removeAll { $0.col == id } } } label: { Label("Don't sort by it", systemImage: "xmark") } }
            Divider()
            if id != spec.columns.first?.id {
                Button { set { $0.group = [TableGroup(id, by: c.col.kind == .date ? "week" : nil)] } } label: { Label("Group by it", systemImage: "rectangle.grid.1x2") }
            }
            Button {
                set { $0.filter = $0.filter.with(.one(TableCondition(col: id, op: TableRules.firstOp(c.col.kind), v: c.col.kind == .date ? .text(got.ctx.today) : nil))) }
            } label: { Label("Filter by it", systemImage: "line.3.horizontal.decrease") }
            Menu {
                ForEach(TableRules.calcs(c.col, options: c.options), id: \.0) { k in
                    Button { set { $0.calc[id] = k.0 } } label: { if look.calc[id] == k.0 { Label(k.1, systemImage: "checkmark") } else { Text(k.1) } }
                }
                if look.calc[id] != nil { Button("Nothing") { set { $0.calc[id] = nil } } }
            } label: { Label("At the foot", systemImage: "sum") }
            if look.cols.count > 1 {
                Divider()
                Button { set { $0.cols.removeAll { $0 == id } } } label: { Label("Hide", systemImage: "eye.slash") }
            }
        } label: {
            HStack(spacing: 4) {
                Text(c.col.name).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted).lineLimit(1)
                if let sort { Image(systemName: sort.desc ? "arrow.down" : "arrow.up").font(.nx(.caption2, .semibold)).foregroundStyle(Theme.accent) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).frame(minHeight: 38).contentShape(Rectangle())
        }
        .accessibilityIdentifier("table-head-\(id)")
    }
    private func set(_ change: (inout TableLook) -> Void) {
        var l = state.look(spec)
        change(&l)
        state.set(l, spec)
    }

    // MARK: lines

    @ViewBuilder private func line(_ l: TableLine<Row>, _ w: [CGFloat], seen: CGFloat) -> some View {
        switch l {
        case .heading(let g, let shut):
            TableHeading(name: g.name, count: g.rows.count, mark: g.mark, key: g.key, shut: shut, small: g.level > 0) { state.toggle(g.key, spec) }
                .padding(.leading, 12 + CGFloat(g.level) * 18).padding(.top, g.level == 0 ? 14 : 8).padding(.bottom, 6)
                .frame(width: max(200, seen), alignment: .leading)
        case .row(let r, _):
            // (the ring stands beside the row's button, not in it: each takes its own press)
            HStack(spacing: 0) {
                if let tick = spec.tick { tick(r).frame(width: Self.tickWidth, height: 40, alignment: .trailing) }
                opens(r, w)
            }
            .overlay(alignment: .bottom) { Kit.line.frame(height: 0.5).padding(.leading, 12) }
            .contextMenu { menu(r) }
        }
    }
    /// taken from the first column, so the heads still stand over their cells
    private static var tickWidth: CGFloat { 34 }
    private func opens(_ r: Row, _ w: [CGFloat]) -> some View {
        let taken = spec.tick == nil ? 0 : Self.tickWidth
        return Button { spec.open?(r) } label: {
            HStack(spacing: 0) {
                ForEach(Array(got.shown.cols.enumerated()), id: \.element.col.id) { i, c in
                    let wide: CGFloat? = i < w.count ? w[i] - (i == 0 ? taken : 0) : nil
                    cell(r, c, first: i == 0).padding(.horizontal, 12).frame(width: wide, alignment: .leading)
                }
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("table-row-\(r.id)")
    }

    @ViewBuilder private func cell(_ r: Row, _ c: TableReady<Row>, first: Bool) -> some View {
        if c.col.kind == .yesno, c.col.show?(r).isEmpty ?? true { // (one that is neither yes nor no is said in its words)
            if c.col.get(r) == .bool(true) { Image(systemName: "checkmark").font(.nx(.footnote, .semibold)).foregroundStyle(Theme.accent).accessibilityLabel(c.col.name) }
        } else {
            let words = TableRules.text(r, c, got.ctx)
            HStack(spacing: 6) {
                if case .text(let id) = c.col.get(r), let mark = c.option(id)?.mark, !mark.isEmpty { Circle().fill(TableMark.color(mark, id)).frame(width: 7, height: 7) }
                Text(words).font(.nx(.subheadline, first ? .medium : .regular)).foregroundStyle(first ? Kit.ink : Kit.muted).lineLimit(1).monospacedDigit()
            }
        }
    }

    private func sums(_ w: [CGFloat]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(got.shown.cols.enumerated()), id: \.element.col.id) { i, c in
                let r = TableRules.calculate(got.shown.rows, c, look.calc[c.col.id], got.ctx)
                Text(r.map { "\($0.words) \($0.value)" } ?? "").font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).monospacedDigit()
                    .padding(.horizontal, 12).frame(width: i < w.count ? w[i] : nil, alignment: .leading)
            }
        }
        .frame(minHeight: 38)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("table-sums")
    }
}

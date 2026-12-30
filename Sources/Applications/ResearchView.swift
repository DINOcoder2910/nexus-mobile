import SwiftUI
import NexusCore

/// Research (the laptop's grid): every school of the universities database plus yours, as All, Considering or Applying, searched, sorted
/// and filtered from one button in the bar. A wide iPad shows a table of figures; with less room each school has its key figures under
/// its name. The picked one stands beside it: one of yours as in Schools (SchoolSide), a database school with its record, where
/// Consider puts it on your list (UniRecord.swift).
struct ResearchView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    let page: AppsPage
    @Binding var query: String
    let slim: Bool
    /// the whole screen's, for the bar
    let width: CGFloat
    var go: (Screen) -> Void
    @AppStorage("apps.list") private var list = "considering"
    @AppStorage("apps.sort") private var sort = "name"
    @AppStorage("apps.dir") private var dir = 1
    @AppStorage("apps.filters") private var filtersText = ""
    @State private var picked: String?
    @State private var wide = !Device.isPhone
    @State private var filtering = false
    @State private var compare: Set<String> = []
    @State private var comparing = false

    static let sorts: [(String, String)] = [("name", "Name"), ("tier", "Tier"), ("acc", "Admit rate"), ("rank", "US News"), ("qs", "QS World"),
                                             ("eng", "US News Eng"), ("net", "Net price"), ("ug", "Undergrads"), ("deadline", "Next deadline")]

    var filters: Unis.Filters {
        get { (try? JSONDecoder().decode(Unis.Filters.self, from: Data(filtersText.utf8))) ?? Unis.Filters() }
        nonmutating set { filtersText = (try? String(decoding: JSONEncoder().encode(newValue), as: UTF8.self)) ?? "" }
    }

    var body: some View {
        let all = page.rows
        Panes(picked: $picked) {
            main(all, shown(all))
        } side: { key in
            if let r = all.first(where: { $0.key == key }) { side(r) }
        }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { view } }
        .sheet(isPresented: $filtering) { FiltersSheet(filters: Binding(get: { filters }, set: { filters = $0 })) }
        .sheet(isPresented: $comparing) { CompareSheet(rows: all.filter { compare.contains($0.key) }) }
        // (removed from the folder: nothing to stand beside the list any more)
        .onChange(of: store.snapshot.loadedAt) { _, _ in
            if let picked, !AppsData.shared.model(store).rows(AppsData.shared.db).contains(where: { $0.key == picked }) { self.picked = nil }
        }
    }

    private func main(_ all: [UniRow], _ rows: [UniRow]) -> some View {
        let data = AppsData.shared
        return VStack(spacing: 0) {
            line(all: all, rows: rows)
            if data.dbState == .loading && data.db == nil {
                LoadingNote(what: "Reading the universities database", page: true)
            } else if rows.isEmpty {
                EmptyNote(title: list == "all" ? "No school matches" : "No school in \(list == "applying" ? "Applying" : "Considering")",
                          detail: list == "all" ? "Clear the search or a filter." : "Find schools in All and choose Consider.", icon: "magnifyingglass")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if wide && !slim {
                table(rows)
            } else {
                phoneList(rows)
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { wide = $0 }
    }

    @ViewBuilder private func side(_ r: UniRow) -> some View {
        if let s = r.s {
            SchoolSide(school: s, page: page, pick: { p in if case .school(let id) = p { pick(school: id) } }, close: { picked = nil }, go: go)
        } else {
            UniRecordSide(row: r, added: { pick(school: $0) }) { picked = nil }
        }
    }

    /// a school of his, by its folder (its row's key may be another once it is on the list)
    private func pick(school id: String) {
        picked = AppsData.shared.model(store).rows(AppsData.shared.db).first { $0.s?.id == id }?.key
    }

    // MARK: the bar's button, and the line over the list

    private static let lists = [("all", "All"), ("considering", "Considering"), ("applying", "Applying")]

    /// which list, its order and its filters, behind one button
    private var view: some View {
        let on = !filters.isEmpty
        return Menu {
            Picker("List", selection: $list) { ForEach(Self.lists, id: \.0) { Text($0.1).tag($0.0) } }
            Menu {
                Picker("Sort by", selection: $sort) { ForEach(Self.sorts, id: \.0) { Text($0.1).tag($0.0) } }
                Button { dir = -dir } label: { Label(dir > 0 ? "Descending" : "Ascending", systemImage: "arrow.up.arrow.down") }
            } label: { Label("Sort", systemImage: "arrow.up.arrow.down") }
            Button { filtering = true } label: { Label("Filters", systemImage: on ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") }
        } label: {
            if width >= 760 {
                HStack(spacing: 4) {
                    Text(Self.lists.first { $0.0 == list }?.1 ?? "All").font(.nx(.subheadline, .medium))
                    Image(systemName: "chevron.down").font(.nx(.caption2, .semibold))
                }
                .fixedSize()
                .foregroundStyle(on ? Theme.accent : Kit.ink)
            } else {
                Image(systemName: on ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle").foregroundStyle(on ? Theme.accent : Kit.ink)
            }
        }
        .accessibilityLabel("View")
        .accessibilityIdentifier("research-view")
    }

    /// how many there are, the filters that are on, and the ones ticked to compare
    private func line(all: [UniRow], rows: [UniRow]) -> some View {
        let chips = Unis.activeFilters(filters), name = Self.lists.first { $0.0 == list }?.1 ?? ""
        return HStack(spacing: 8) {
            Text("\(name), \(rows.count) of \(listRows(all).count)").font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).fixedSize()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) { ForEach(chips, id: \.key) { c in chip(c.key, c.label) } }
            }
            if !compare.isEmpty {
                Button { comparing = true } label: { Text("Compare \(compare.count)") }
                    .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                    .accessibilityIdentifier("research-compare")
            }
        }
        .padding(.horizontal, space.colPad)
        .frame(minHeight: space.row)
    }

    private func chip(_ key: String, _ label: String) -> some View {
        Button { var f = filters; Unis.clearFilter(&f, key); filters = f } label: {
            HStack(spacing: 4) { Text(label); Image(systemName: "xmark").imageScale(.small) }
                .font(.nx(.footnote)).padding(.horizontal, 10).frame(height: 28)
                .background(Kit.accentWash, in: Capsule()).foregroundStyle(Theme.accent)
                .frame(minHeight: space.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label), take this filter off")
    }

    // MARK: which rows, in which order

    private func listRows(_ all: [UniRow]) -> [UniRow] {
        switch list {
        case "applying": return all.filter(\.applying)
        case "considering": return all.filter { $0.mine && !$0.applying }
        default: return all
        }
    }

    private func shown(_ all: [UniRow]) -> [UniRow] {
        let f = filters
        let rows = listRows(all).filter { Unis.matches($0, query) && Unis.passes($0, f) }
        return Unis.sortRows(rows, dir: dir) { r in key(r) }
    }

    private func key(_ r: UniRow) -> Unis.Key? {
        switch sort {
        case "tier": return Unis.tierKey(r).map { .n($0) }
        case "acc": return Unis.accOf(r).map { .n($0) }
        case "rank": return Unis.rankOf(r, "usnNational").map { .n($0) }
        case "qs": return Unis.rankOf(r, "qs").map { .n($0) }
        case "eng": return Unis.rankOf(r, Unis.anyEng).map { .n($0) }
        case "net": return r.u?.net.map { .n($0) }
        case "ug": return r.u?.ug.map { .n(Double($0)) }
        case "deadline": return (r.s?.deadline ?? r.s?.nextDeadline).map { .s($0) }
        default: return .s(r.label)
        }
    }


    // MARK: the iPad's table

    private func table(_ rows: [UniRow]) -> some View {
        Table(rows, selection: $picked) {
            TableColumn("School") { r in
                HStack(spacing: 8) {
                    compareBox(r)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            if r.mine { Circle().fill(store.schoolColor(r.s?.id)).frame(width: 7, height: 7) }
                            Text(r.label).font(.nx(.subheadline, r.mine ? .semibold : .regular)).lineLimit(1)
                        }
                        if r.full != r.label { Text(r.full).font(.nx(.caption2)).foregroundStyle(.secondary).lineLimit(1) }
                    }
                }
                .contextMenu { RowMenu(row: r, go: go) }
            }
            .width(min: 200, ideal: 260)
            TableColumn("Tier") { r in TierChip(row: r) }.width(110)
            TableColumn("Admit") { r in StatCell(row: r, k: "acc", text: Unis.accOf(r).map { pct($0) }) }.width(70)
            TableColumn("US News") { r in StatCell(row: r, k: "rank", text: Unis.rankText(r, "usnNational")) }.width(70)
            TableColumn("Eng") { r in StatCell(row: r, k: "eng", text: Unis.rankText(r, Unis.anyEng)) }.width(60)
            TableColumn("Where") { r in Text([r.u?.city, r.u?.st].compactMap { $0 }.joined(separator: ", ")).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1) }
                .width(min: 90, ideal: 130)
            TableColumn("Size") { r in Text(r.u?.ug.map { "\($0.formatted())" } ?? "").font(.nx(.caption)).foregroundStyle(.secondary) }.width(70)
            TableColumn("Status") { r in StatusCell(row: r) }.width(min: 110, ideal: 150)
        }
    }

    private func compareBox(_ r: UniRow) -> some View {
        Button { if compare.contains(r.key) { compare.remove(r.key) } else if compare.count < 3 { compare.insert(r.key) } } label: {
            Image(systemName: compare.contains(r.key) ? "checkmark.square.fill" : "square").foregroundStyle(compare.contains(r.key) ? Theme.accent : Color.secondary.opacity(0.6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Compare")
    }

    // MARK: the list, where a table has no room

    private func phoneList(_ rows: [UniRow]) -> some View {
        List(plain: true) {
            ForEach(rows.prefix(400)) { r in
                Button { picked = r.key } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            if r.mine { Circle().fill(store.schoolColor(r.s?.id)).frame(width: 8, height: 8) }
                            Text(r.label).font(.nx(.body, r.mine ? .semibold : .regular)).foregroundStyle(.primary).lineLimit(1)
                            Spacer(minLength: 4)
                            TierChip(row: r)
                        }
                        HStack(spacing: 10) {
                            if let a = Unis.accOf(r) { fact("Admit", pct(a)) }
                            if let n = Unis.rankText(r, "usnNational") { fact("US News", n) }
                            if let e = Unis.rankText(r, Unis.anyEng) { fact("Eng", e) }
                            if let st = r.u?.st { Text(st).font(.nx(.caption)).foregroundStyle(.secondary) }
                        }
                        StatusCell(row: r)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(picked == r.key && !Device.isPhone ? Kit.accentWash : Color.clear)
                .accessibilityIdentifier("research-row-\(r.key)")
                .contextMenu { RowMenu(row: r, go: go) }
                .swipeActions(edge: .leading) {
                    if !r.mine {
                        Button { AppsData.shared.edit(store) { e, m in try e.consider(r, model: m, rows: m.rows(AppsData.shared.db), snapshot: store.snapshot, today: store.today).0 } } label: {
                            Label("Consider", systemImage: "plus")
                        }
                        .tint(Theme.accent)
                    }
                }
            }
            if rows.count > 400 { Text("Showing the first 400. Search or filter to find the rest.").font(.nx(.caption)).foregroundStyle(.secondary) }
        }
        .listStyle(.plain)
    }

    private func fact(_ l: String, _ v: String) -> some View {
        HStack(spacing: 3) { Text(l).foregroundStyle(.secondary); Text(v) }.font(.nx(.caption))
    }
}

func pct(_ v: Double) -> String { JSONValue.format((v * 10).rounded() / 10) + "%" }

/// The figure with the shade of where it stands among every school (green good, red not).
struct StatCell: View {
    let row: UniRow
    let k: String
    let text: String?
    var body: some View {
        Text(text ?? "–").font(.nx(.subheadline).monospacedDigit()).foregroundStyle(text == nil ? .tertiary : .primary)
    }
}

/// Considering / Applying / Applied, and the round and next deadline of a school of yours.
struct StatusCell: View {
    let row: UniRow
    var body: some View {
        if let s = row.s {
            HStack(spacing: 4) {
                Text(s.applied != nil ? "Applied" : s.applying ? "Applying" : "Considering").font(.nx(.caption, .medium))
                    .foregroundStyle(s.applying ? Theme.accent : .secondary)
                if let r = s.round, s.applying { Text(s.roundLabel(r)).font(.nx(.caption)).foregroundStyle(.secondary) }
                if let d = s.applying ? s.deadline : s.nextDeadline { Text(Apps.short(d)).font(.nx(.caption)).foregroundStyle(.secondary) }
            }
        } else if row.dropped != nil {
            Text("Removed").font(.nx(.caption)).foregroundStyle(.tertiary)
        }
    }
}

/// The tier as a small menu: Safety, Target, Reach, Dream, and a position 1 to 5 inside it.
struct TierChip: View {
    @Environment(NexusStore.self) private var store
    let row: UniRow
    var body: some View {
        let t = Unis.tierOf(row), lv = Unis.levelOf(row)
        Menu {
            ForEach(Unis.tiers, id: \.self) { tier in
                Menu(Unis.tierNames[tier] ?? tier) {
                    Button("No position") { set(tier, nil) }
                    ForEach(1...5, id: \.self) { n in Button("\(n) of 5") { set(tier, n) } }
                }
            }
            if t != nil { Button("No tier", role: .destructive) { set(nil, nil) } }
        } label: {
            Text(t.map { (Unis.tierNames[$0] ?? $0) + (lv.map { " \($0)" } ?? "") } ?? "Tier")
                .font(.nx(.caption, .medium))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .foregroundStyle(t == nil ? Color.secondary : tierColor(t!))
                .background((t == nil ? Color.secondary : tierColor(t!)).opacity(0.12), in: Capsule())
        }
        .disabled(store.snapshot.readOnlyReason != nil || (row.u == nil && row.s == nil))
    }
    private func set(_ tier: String?, _ level: Int?) {
        AppsData.shared.edit(store) { e, m in try e.setTier(row, tier: tier, level: level, model: m) }
    }
}

func tierColor(_ t: String) -> Color {
    switch t {
    case "safety": return Theme.planned
    case "target": return Theme.claude
    case "reach": return Theme.soon
    default: return Theme.late
    }
}

/// A row's long-press menu: open, consider, start, remove, tier.
struct RowMenu: View {
    @Environment(NexusStore.self) private var store
    let row: UniRow
    var go: (Screen) -> Void
    var body: some View {
        if let s = row.s {
            Button { go(.school(s.id)) } label: { Label("Open \(s.short)", systemImage: "building.columns") }
            if !s.applying {
                Menu("Start applying") {
                    ForEach(Apps.roundKeys, id: \.self) { k in
                        Button(Apps.roundLong[k] ?? k) { AppsData.shared.edit(store) { e, m in try e.startApplying(s, round: k, model: m, snapshot: store.snapshot, today: store.today) } }
                    }
                }
            }
            Button(role: .destructive) { AppsData.shared.edit(store) { e, m in try e.remove(s, model: m) } } label: { Label("Remove from the list", systemImage: "minus.circle") }
        } else {
            Button { AppsData.shared.edit(store) { e, m in try e.consider(row, model: m, rows: m.rows(AppsData.shared.db), snapshot: store.snapshot, today: store.today).0 } } label: {
                Label(row.dropped != nil ? "Put back on the list" : "Consider", systemImage: "plus.circle")
            }
        }
        if let u = row.u?.url, let url = URL(string: u) { Link(destination: url) { Label("Website", systemImage: "safari") } }
    }
}

import SwiftUI
import NexusCore

/// The question bank's Papers as the one table (the laptop's PapersTable.tsx; the columns and views are NexusCore BankPapers): what the
/// filters leave, working on first. A tap picks a paper, a hold opens everything it does.
struct BankPapersPage: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    let workstreamId: String
    let b: BankLibrary.Bank
    let spec: TableSpec<BankPapers.Row>
    let rows: [BankPapers.Row]
    /// the subject has papers, though the filters may leave none
    let some: Bool
    let slim: Bool
    @Binding var pf: PaperFilter
    let does: BankPaperDoes
    let pick: (String) -> Void
    /// the filters' column as a sheet, while it has no room of its own
    let filters: (() -> Void)?
    let allFilters: () -> Void
    @State private var room: BankPaperRow.Room = Device.isPhone ? .slim : .wide

    private var lib: BankLibrary { BankLibrary.shared }

    var body: some View {
        let state = TableState.of(spec.page, spec.of)
        VStack(spacing: 0) {
            if room != .slim && !rows.isEmpty && !state.asTable { BankPapersHeads(spec: spec, state: state, room: room) }
            table
        }
        .onGeometryChange(for: BankPaperRow.Room.self) { $0.size.width < 480 ? .slim : $0.size.width < 700 ? .mid : .wide } action: { room = $0 }
        .toolbar { bar }
    }

    private var table: some View {
        let papers = Dictionary(b.papers.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        let units = BankPapers.Syllabus(units: b.units, themes: b.themes), today = Days.today()
        return DataTable(spec, rows: rows) { notes } menu: { r in
            if let p = papers[r.path] { BankPaperMenu(workstreamId: workstreamId, p: p, does: does) }
        } row: { r in
            BankPaperRow(p: r, unit: BankPapers.unitOf(r, units).words, today: today, busy: lib.busy[r.path] ?? (BankPaperOpening.shared.path == r.path ? "Opening…" : nil),
                         picked: spec.picked == r.path, room: room) { pick(r.path) }
                .contextMenu { if let p = papers[r.path] { BankPaperMenu(workstreamId: workstreamId, p: p, does: does) } }
        }
    }

    /// what stands in the way, or runs
    @ViewBuilder private var notes: some View {
        if let problem = b.problem {
            ProblemNote(what: "The question bank did not open whole.", safe: "Your papers and marks are as they were.", details: problem) {
                lib.refresh(workstreamId, store: store)
            }
            .padding(.horizontal, space.colPad).padding(.vertical, 8)
            .framedRow(line: false)
        }
        if some && rows.isEmpty && pf.any {
            Button("Clear the filters") { pf = PaperFilter() }
                .softButton()
                .padding(.horizontal, space.colPad).padding(.vertical, 8)
                .framedRow(line: false)
                .accessibilityIdentifier("bank-papers-none")
        }
        if slim, let s = lib.sortingAll {
            HStack(spacing: 10) {
                LoadingNote(what: "Sorting \(s.done + 1) of \(s.of)", now: true)
                Spacer(minLength: 8)
                Button("Stop") { lib.stopSortAll() }.softButton().controlSize(.small).accessibilityIdentifier("bank-sort-all-stop")
            }
            .padding(.horizontal, space.colPad).padding(.vertical, 6)
            .framedRow(line: false)
        }
        if let l = lib.linking {
            Text(l).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                .padding(.horizontal, space.colPad).padding(.vertical, 6)
                .framedRow(line: false)
                .accessibilityIdentifier("bank-link-repeats-progress")
        }
    }

    // MARK: the bar

    /// the papers not sorted yet
    private var todo: [String] { b.papers.filter { !$0.sorted && $0.isPdf && !$0.hidden }.map(\.path) }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        if let filters { ToolbarItem(placement: .topBarTrailing) { filtersButton(filters) } }
        ToolbarItem(placement: .topBarTrailing) { TableViewButton(spec: spec, rows: rows, slim: slim) }
        if !slim && (lib.sortingAll != nil || !todo.isEmpty) { ToolbarItem(placement: .topBarTrailing) { sortButton } }
        ToolbarItem(placement: .topBarTrailing) { more }
    }

    private func filtersButton(_ show: @escaping () -> Void) -> some View {
        let n = pf.setCount
        return Button(action: show) {
            Image(systemName: "slider.horizontal.3").foregroundStyle(n > 0 ? Theme.accent : Kit.ink)
        }
        .accessibilityLabel(n > 0 ? "Filters, \(n) on" : "Filters")
        .accessibilityIdentifier("bank-papers-filters")
    }

    @ViewBuilder private var sortButton: some View {
        if let s = lib.sortingAll {
            Button("\(s.done + 1) of \(s.of) · Stop") { lib.stopSortAll() }.accessibilityIdentifier("bank-sort-all-stop")
        } else {
            sortAll
        }
    }

    /// the papers not sorted yet, one after another on this device, so their questions join the bank
    private var sortAll: some View {
        let l = todo
        return Button { lib.sortAll(store, workstreamId, papers: l) } label: { Label("Sort \(l.count) new", systemImage: "wand.and.stars").labelStyle(.titleAndIcon) }
            .disabled(!lib.canWrite(store))
            .accessibilityLabel("Sort \(l.count) papers not sorted yet")
            .accessibilityIdentifier("bank-sort-all")
    }

    private var more: some View {
        Menu {
            if slim && lib.sortingAll == nil && !todo.isEmpty { sortAll }
            Button(action: allFilters) { Label("All filters", systemImage: "slider.horizontal.3") }.accessibilityIdentifier("bank-papers-all-filters")
            if pf.any { Button { pf = PaperFilter() } label: { Label("Clear the filters", systemImage: "xmark") } }
            if lib.sortingAll == nil && lib.linking == nil && lib.canLinkRepeats(store) {
                Button { lib.linkRepeats(store, workstreamId) } label: { Label("Link repeats", systemImage: "link") }
                    .accessibilityIdentifier("bank-link-repeats")
            }
        } label: { Image(systemName: "ellipsis") }
            .accessibilityLabel("More")
            .accessibilityIdentifier("bank-papers-more")
    }
}

/// The columns' widths, the same in the rows and the words over them.
private enum BankPaperCols {
    static let unit: CGFloat = 168, done: CGFloat = 112, when: CGFloat = 92, gap: CGFloat = 14
}

/// The words over the columns, each a press to order by it (again: the other way round).
private struct BankPapersHeads: View {
    let spec: TableSpec<BankPapers.Row>
    let state: TableState
    let room: BankPaperRow.Room
    @Environment(\.space) private var space

    var body: some View {
        HStack(spacing: BankPaperCols.gap) {
            head("title", "Paper").frame(maxWidth: .infinity, alignment: .leading)
            if room == .wide { head("unit", "Unit").frame(width: BankPaperCols.unit, alignment: .leading) }
            head("done", "Done").frame(width: BankPaperCols.done, alignment: .leading)
            head("practised", "Practised").frame(width: BankPaperCols.when, alignment: .leading)
        }
        .padding(.horizontal, space.colPad)
        .frame(minHeight: space.row - 8)
        .overlay(alignment: .bottom) { Kit.line.frame(height: 1) }
    }

    private func head(_ id: String, _ name: String) -> some View {
        let now = state.look(spec).sort.first, on = now?.col == id
        return Button { order(id, desc: on ? !(now?.desc ?? false) : id == "done" || id == "practised") } label: {
            HStack(spacing: 4) {
                Text(name).font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted).lineLimit(1)
                if on { Image(systemName: now?.desc == true ? "arrow.down" : "arrow.up").font(.nx(.caption2, .semibold)).foregroundStyle(Theme.accent) }
            }
            .frame(minHeight: space.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Order by \(name)")
        .accessibilityValue(on ? now?.desc == true ? "Down" : "Up" : "")
        .accessibilityIdentifier("bank-papers-head-" + id)
    }

    private func order(_ id: String, desc: Bool) {
        var l = state.look(spec)
        l.sort = [TableSort(id, desc: desc)]
        state.set(l, spec)
    }
}

/// One paper in the list. Wide: its unit, how much is done and when he last practised it, a column each. Under 700 points the unit goes
/// and one fact stands under the name; slim, two lines.
struct BankPaperRow: View {
    enum Room { case slim, mid, wide }
    let p: BankPapers.Row
    let unit: String
    let today: String
    /// what it is doing now ("Sorting…")
    let busy: String?
    let picked: Bool
    let room: Room
    let pick: () -> Void

    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type

    private var when: String { BankPapers.practisedOn(p).map { BankPapers.lastWord($0, today: today) } ?? "Never" }
    /// the one that decides whether he opens it
    private var fact: String { p.bookmark.map { "Go on at \(BankRow.qName($0))" } ?? (unit.isEmpty ? "No unit yet" : unit) }
    private var two: Bool { room == .slim || type.isAccessibilitySize }

    var body: some View {
        Button(action: pick) {
            Group { if two { twoLines } else { columns } }
                .padding(.horizontal, space.colPad)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(p.title)
        .accessibilityValue(spoken)
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier("bank-paper-title")
    }

    private var spoken: String {
        let last = BankPapers.practisedOn(p) == nil ? "never practised" : "practised " + when
        return [p.pinned ? "working on it" : "", unit, busy ?? BankPapers.doneWords(p), last].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private var name: some View {
        HStack(spacing: 6) {
            Text(p.title).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
            if p.pinned { Image(systemName: "pin.fill").font(.nx(.caption2)).foregroundStyle(Theme.accent) }
        }
    }

    private var columns: some View {
        HStack(spacing: BankPaperCols.gap) {
            VStack(alignment: .leading, spacing: 2) {
                name
                if room == .mid { quiet(fact, small: true) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if room == .wide { quiet(unit.isEmpty ? "No unit yet" : unit).frame(width: BankPaperCols.unit, alignment: .leading) }
            if let busy {
                working(busy).frame(width: BankPaperCols.done + BankPaperCols.gap + BankPaperCols.when, alignment: .leading)
            } else {
                BankDoneBar(p: p).frame(width: BankPaperCols.done, alignment: .leading)
                quiet(when).frame(width: BankPaperCols.when, alignment: .leading)
            }
        }
        .frame(minHeight: room == .mid ? space.row2 : space.row)
    }

    private var twoLines: some View {
        VStack(alignment: .leading, spacing: 4) {
            name
            if let busy { working(busy) } else {
                HStack(spacing: 10) {
                    BankDoneBar(p: p)
                    quiet(when == "Never" ? "Never practised" : when, small: true)
                }
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: space.row2, alignment: .leading)
    }

    private func quiet(_ words: String, small: Bool = false) -> some View {
        Text(words).font(.nx(small ? .footnote : .subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
    }
    private func working(_ words: String) -> some View {
        HStack(spacing: 6) { ProgressView().controlSize(.mini); quiet(words, small: true) }
    }
}

/// How much of a paper is done: a thin bar and "6/8".
private struct BankDoneBar: View {
    let p: BankPapers.Row

    var body: some View {
        HStack(spacing: 8) {
            if p.sorted && p.questions > 0 {
                Capsule().fill(Kit.hover).frame(width: 48, height: 4)
                    .overlay(alignment: .leading) { Capsule().fill(Theme.accent).frame(width: 48 * min(1, CGFloat(p.done) / CGFloat(p.questions)), height: 4) }
            }
            Text(BankPapers.doneWords(p)).font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit().lineLimit(1)
        }
    }
}

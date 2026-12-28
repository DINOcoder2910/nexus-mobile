import SwiftUI
import NexusCore

/// The question bank's frame (Dec 28 2026, the laptop's Bank.tsx and BankSide.tsx): the bank's five tabs down the left with what narrows
/// the picked one under them, its list in the middle, and the paper he picked at the side. Where the left column has no room the tabs
/// stand across the top, and a Filters button in the bar brings the column up as a sheet. `page` is what every tab but Papers holds.
struct BankFrame<Page: View>: View {
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.pushPage) private var pushPage
    let workstreamId: String
    let b: BankLibrary.Bank
    @Binding var tab: BankTab
    @Binding var pf: PaperFilter
    /// "4,085 questions from 61 papers"
    let holds: String
    let allFilters: () -> Void
    let does: BankPaperDoes
    /// the questions' filters; its `all` is passed on
    let questionFilters: (_ all: @escaping () -> Void) -> BankQuestionFilters
    /// what the tab holds, given what brings the filters up while their column has no room
    @ViewBuilder let page: (_ filters: (() -> Void)?) -> Page

    @State private var panes = PanesState()
    @State private var width: CGFloat = 0
    @State private var memo = TableMemo<BankPapers.Row>()
    @State private var picks = BankPicks.shared

    private var slim: Bool { Device.isPhone || across == .compact }
    /// a slim iPad window: Panes would push from a page that is itself in the iPad's path, where its push is dropped (docs/ci-lessons.md)
    private var pathOnly: Bool { slim && !Device.isPhone && pushPage != nil }
    private var folded: Bool { slim || panes.leftFolded }
    private var wide: Bool { !slim && width >= PanesPlan.wide }

    var body: some View {
        let rows = papers(), at = shown(rows), spec = spec(rows, at)
        Panes(picked: picked(at), state: $panes) {
            VStack(spacing: 0) {
                if folded { BankTabBar(tab: $tab, holds: holds) }
                if tab == .papers { list(spec, rows) } else { page(filtersShown).frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
        } side: { path in
            BankPaperSide(workstreamId: workstreamId, path: path, close: { picks.close(workstreamId) }, test: does.test)
        } left: {
            column
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Kit.page)
    }

    private var filtersShown: (() -> Void)? { folded ? { panes.showLeft = true } : nil }

    // MARK: the papers

    /// the papers the filters leave
    private func papers() -> [BankPapers.Row] {
        guard tab == .papers else { return [] }
        let exam = BankTrees.examPapers(b)
        return b.papers.filter { !$0.hidden && pf.keeps($0.cells, exam: exam) }.map(\.cells)
    }

    private func spec(_ rows: [BankPapers.Row], _ at: String?) -> TableSpec<BankPapers.Row> {
        let columns = BankPapers.columns(rows, BankPapers.Syllabus(units: b.units, themes: b.themes),
                                         origins: b.origins.map { TableOption($0.key, $0.label) }, kinds: b.kinds.map { TableOption($0.key, $0.label) })
        return TableSpec(page: BankPapers.page, one: "paper", many: "papers", columns: columns,
                         views: BankPapers.views.map { TablePageView(id: $0.id, name: $0.name, look: $0.look) }, of: workstreamId,
                         findPrompt: "Find a paper", open: { pick($0.path) },
                         empty: pf.any ? "No paper matches the filters." : "No papers yet. Put them in the subject's sheets folder, or upload one from its Study page.",
                         framed: true, picked: at)
    }

    private func list(_ spec: TableSpec<BankPapers.Row>, _ rows: [BankPapers.Row]) -> some View {
        BankPapersPage(workstreamId: workstreamId, b: b, spec: spec, rows: rows, some: b.papers.contains { !$0.hidden }, slim: slim, pf: $pf, does: does,
                       pick: pick, filters: filtersShown, allFilters: openAll)
    }

    // MARK: the paper at the side

    /// the one he picked, while the filters keep it; else, where there is room beside the list, the first in it
    private func shown(_ rows: [BankPapers.Row]) -> String? {
        guard tab == .papers, !pathOnly else { return nil }
        if let p = picks.at[workstreamId], Device.isPhone ? b.papers.contains(where: { $0.path == p }) : rows.contains(where: { $0.path == p }) { return p }
        return wide && !picks.shut.contains(workstreamId) ? first(rows) : nil
    }

    /// the first row on screen, in the view, order and Find as they are
    private func first(_ rows: [BankPapers.Row]) -> String? {
        let spec = spec(rows, nil), state = TableState.of(spec.page, spec.of), look = state.look(spec)
        let got = memo.answer(spec, rows, look, state.q).shown
        guard let groups = got.groups else { return got.rows.first?.id }
        let shut = Set(look.shut)
        for g in groups where !shut.contains(g.key) {
            let open = g.kids.map { $0.first { !shut.contains($0.key) }?.rows } ?? g.rows
            if let r = open?.first { return r.id }
        }
        return nil
    }

    private func picked(_ at: String?) -> Binding<String?> {
        Binding(get: { at }, set: { to in
            // (a window made slim puts nil here as the page it never pushed goes: what he picked stays for when it is wide again)
            guard !pathOnly else { return }
            if let to { picks.pick(workstreamId, to) } else { picks.close(workstreamId) }
        })
    }

    private func pick(_ path: String) {
        if pathOnly, let pushPage { pushPage(.bankPaper(workstreamId, path)) } else { picks.pick(workstreamId, path) }
    }

    // MARK: the left column

    private var column: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !folded { BankTabColumn(tab: $tab, counts: counts) }
            ScrollView { slot.frame(maxWidth: .infinity, alignment: .leading) }
                .scrollBounceBehavior(.basedOnSize)
            if !folded {
                Text(holds).font(.nx(.caption)).foregroundStyle(Kit.muted).monospacedDigit().lineLimit(2)
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .accessibilityIdentifier("bank-lede")
            }
        }
        .navigationTitle(folded ? "Filters" : "Question bank")
    }

    /// Under the tabs: what narrows the picked tab, each tab's own.
    @ViewBuilder private var slot: some View {
        switch tab {
        case .papers: BankPaperFilters(b: b, pf: $pf, all: openAll)
        case .questions: questionFilters(openAll)
        case .practise, .tests, .mistakes: EmptyView()
        }
    }

    private var counts: [BankTab: Int] {
        [.questions: b.papers.reduce(0) { $0 + $1.questions }, .papers: b.papers.filter { !$0.hidden }.count]
    }

    /// All filters, once the sheet it was pressed in is down (one can't come up over a sheet that is going)
    private func openAll() {
        guard panes.showLeft else { allFilters(); return }
        panes.showLeft = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            allFilters()
        }
    }
}

/// Which paper stands at each subject's side, kept while the app runs (a board opened from it closes back to it): the one picked, and
/// the side put away until the next pick.
@MainActor @Observable
final class BankPicks {
    static let shared = BankPicks()
    private(set) var at: [String: String] = [:]
    private(set) var shut: Set<String> = []

    func pick(_ id: String, _ path: String) {
        at[id] = path
        shut.remove(id)
    }
    func close(_ id: String) {
        at[id] = nil
        shut.insert(id)
    }
}

/// The bank's tabs down the left, with how much two of them hold.
struct BankTabColumn: View {
    @Binding var tab: BankTab
    let counts: [BankTab: Int]
    @Environment(\.space) private var space

    var body: some View {
        VStack(spacing: 2) {
            ForEach(BankTab.allCases, id: \.self) { button($0) }
        }
        .padding(.horizontal, 10)
        .padding(.top, 10).padding(.bottom, space.partGap - 6)
    }

    private func button(_ t: BankTab) -> some View {
        let on = t == tab
        return Button { tab = t } label: {
            HStack(spacing: 10) {
                Image(systemName: Self.icon(t)).font(.nx(.footnote, .medium)).frame(width: 20)
                Text(t.title).font(.nx(.subheadline, on ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 4)
                if let n = counts[t] { Text(n.formatted()).font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit() }
            }
            .foregroundStyle(on ? Kit.ink : Kit.muted)
            .padding(.horizontal, 10)
            .frame(minHeight: space.row - 8)
            .background(on ? Kit.hover : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("bank-tab-" + t.rawValue)
    }

    private static func icon(_ t: BankTab) -> String {
        switch t {
        case .practise: return "play"
        case .questions: return "list.bullet"
        case .papers: return "doc.on.doc"
        case .tests: return "clock"
        case .mistakes: return "arrow.counterclockwise"
        }
    }
}

/// One filter in the left column: its name, what is picked in it while it is closed, and its choices once opened. Which are open is
/// kept while the app runs.
struct BankFold<Content: View>: View {
    let key: String, name: String
    /// what is picked in it, in words
    let words: String
    var first = false
    @ViewBuilder let content: () -> Content
    @State private var folds = BankFolds.shared
    @Environment(\.space) private var space

    var body: some View {
        let open = folds.open[key] ?? first
        VStack(alignment: .leading, spacing: 0) {
            Button { folds.open[key] = !open } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.down").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.faint)
                        .rotationEffect(.degrees(open ? 0 : -90)).frame(width: 16)
                    Text(name).font(.nx(.subheadline)).foregroundStyle(words.isEmpty ? Kit.muted : Kit.ink).lineLimit(1).layoutPriority(1)
                    Spacer(minLength: 4)
                    if !open && !words.isEmpty { Text(words).font(.nx(.footnote)).foregroundStyle(Theme.accent).lineLimit(1) }
                }
                .frame(minHeight: max(36, space.tap))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(name)
            .accessibilityValue([open ? "Open" : "Closed", words].filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityIdentifier("bank-fold-" + key)
            if open { content().padding(.bottom, 8) }
        }
    }
}

@MainActor @Observable
final class BankFolds {
    static let shared = BankFolds()
    var open: [String: Bool] = [:]
}

/// The papers' filters in the left column: each choice with how many papers it holds, one that holds none left out. The same `pf` as
/// All filters, which has the single papers, folders and exam papers as sources, And or Or, and Except.
struct BankPaperFilters: View {
    let b: BankLibrary.Bank
    @Binding var pf: PaperFilter
    let all: () -> Void
    @State private var made = Made()
    @Environment(\.space) private var space

    /// the choices and their counts, made again only when the bank was read again
    private final class Made {
        var version = -1
        var nodes: [String: [BankTreeNode]] = [:]
    }
    private typealias Path = WritableKeyPath<PaperFilter, String>

    var body: some View {
        let nodes = choices()
        VStack(alignment: .leading, spacing: 0) {
            part("unit", "Unit", \.unit, nodes, first: true)
            part("origin", "Where it's from", \.origin, nodes, more: pf.src)
            part("kind", "What it is", \.kind, nodes)
            part("state", "Where you are", \.state, nodes)
            BankFold(key: "added", name: "Added", words: addedWords) { BankAddedPick(added: $pf.added, from: $pf.addedFrom, to: $pf.addedTo, idPrefix: "bank-pf") }
            part("level", "Level", \.level, nodes)
            part("ms", "Markscheme", \.ms, nodes)
            part("era", "Syllabus", \.era, nodes)
            foot
        }
        .padding(.horizontal, space.colPad - 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bank-paper-filters")
    }

    private var foot: some View {
        HStack(spacing: 8) {
            Button(action: all) { Label("All filters", systemImage: "slider.horizontal.3") }.accessibilityIdentifier("bank-pf-all")
            if pf.any { Button("Clear") { pf = PaperFilter() }.accessibilityIdentifier("bank-pf-clear") }
        }
        .font(.nx(.footnote, .medium))
        .softButton().controlSize(.small)
        .padding(.vertical, 12)
    }

    @ViewBuilder private func part(_ key: String, _ name: String, _ path: Path, _ nodes: [String: [BankTreeNode]], more: String = "", first: Bool = false) -> some View {
        let l = nodes[key] ?? []
        if !l.isEmpty || !pf[keyPath: path].isEmpty || !more.isEmpty {
            BankFold(key: key, name: name, words: words(key, pf[keyPath: path], l, more), first: first) {
                BankTreeList(nodes: l, value: $pf[dynamicMember: path], idPrefix: "bank-pf-" + key)
            }
        }
    }

    private func isNot(_ k: String) -> String { pf.not.split(separator: "|").contains { $0 == k } ? "Not " : "" }

    private func words(_ key: String, _ value: String, _ nodes: [BankTreeNode], _ more: String) -> String {
        func name(_ id: String) -> String {
            // (a unit by its code: its whole name has no room beside the filter's)
            key == "unit" ? id : nodes.first { $0.id == id }?.label ?? id
        }
        let l = value.split(separator: "|").map { name(String($0)) } + more.split(separator: "|").map { BankTrees.srcWords(b, String($0)) }
        return l.isEmpty ? "" : isNot(key) + l.joined(separator: ", ")
    }

    private var addedWords: String {
        pf.addedFrom.isEmpty && pf.addedTo.isEmpty ? "" : isNot("added") + BankAdded.words(pf.added, from: pf.addedFrom, to: pf.addedTo)
    }

    private func choices() -> [String: [BankTreeNode]] {
        let version = BankLibrary.shared.version
        if made.version == version { return made.nodes }
        let papers = b.papers.filter { !$0.hidden }.map(\.cells)
        func counted(_ path: Path, _ l: [BankTreeNode]) -> [BankTreeNode] {
            l.compactMap { n in
                var f = PaperFilter(), x = n
                f[keyPath: path] = n.id
                let count = papers.filter { f.keeps($0) }.count
                guard count > 0 else { return nil }
                x.n = count
                x.children = counted(path, n.children)
                return x
            }
        }
        func flat(_ path: Path, _ l: [(id: String, label: String)]) -> [BankTreeNode] { counted(path, l.map { BankTreeNode(id: $0.id, label: $0.label) }) }
        var short = b
        short.themes = b.themes.map { (code: $0.code, title: BankPapers.shortTheme($0.title)) }
        var out: [String: [BankTreeNode]] = [:]
        out["unit"] = counted(\.unit, BankTrees.units(short))
        out["origin"] = flat(\.origin, b.origins.map { (id: $0.key, label: $0.label) })
        out["kind"] = flat(\.kind, b.kinds.map { (id: $0.key, label: $0.label) })
        out["state"] = flat(\.state, BankPapers.places.map { (id: $0.id, label: $0.name) })
        out["level"] = flat(\.level, [(id: "SL", label: "SL"), (id: "HL", label: "HL")])
        out["ms"] = flat(\.ms, [(id: "with", label: "With a markscheme"), (id: "none", label: "No markscheme found")])
        out["era"] = flat(\.era, [(id: "2025", label: "New (2025)"), (id: "pre-2025", label: "Old (before 2025)"), (id: "unknown", label: "Not said")])
        made.version = version
        made.nodes = out
        return out
    }
}

/// Added in the left column: a span, or two days he picks.
struct BankAddedPick: View {
    @Binding var added: String
    @Binding var from: String
    @Binding var to: String
    let idPrefix: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(BankAdded.spans, id: \.id) { s in span(s.id, s.label) }
            if added == "custom" {
                DatePicker("From", selection: day($from), displayedComponents: .date).accessibilityIdentifier(idPrefix + "-added-from")
                DatePicker("To", selection: day($to), displayedComponents: .date).accessibilityIdentifier(idPrefix + "-added-to")
            }
        }
        .font(.nx(.callout))
        .padding(.leading, 24)
    }

    private func span(_ id: String, _ name: String) -> some View {
        let on = added == id
        return Button { pick(id, on: on) } label: {
            HStack(spacing: 10) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle").foregroundStyle(on ? Theme.accent : Kit.muted)
                Text(name).foregroundStyle(on ? Theme.accent : Kit.ink).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(idPrefix + "-added-" + id)
    }

    /// (the one that is on, pressed again, takes it off)
    private func pick(_ id: String, on: Bool) {
        let today = Days.today()
        if on { (added, from, to) = ("", "", "") } else if id == "custom" {
            added = id
            if from.isEmpty { from = Days.add(today, -6) }
            if to.isEmpty { to = today }
        } else { (added, from, to) = (id, BankAdded.from(id, today: today), "") }
    }

    private func day(_ at: Binding<String>) -> Binding<Date> {
        Binding(get: { Days.date(at.wrappedValue) ?? Date() }, set: { at.wrappedValue = Days.iso($0) })
    }
}

import SwiftUI
import NexusCore

// What stands round the question bank's questions (Dec 28 2026, the laptop's Bank.tsx and BankSide.tsx): their filters in the left column,
// the bar over them, and the lines over the list. BankView holds the questions themselves.

/// The questions' filters in the left column: Unit open, the next four a line each, the rest behind More filters, which says what is
/// picked there. The sections are All filters' own, so both change the same thing.
struct BankQuestionFilters: View {
    let b: BankLibrary.Bank
    let sections: [BankMenuSection]
    @Binding var filter: BankFilter
    /// a chip for each filter only a view of the laptop's sets
    let rare: [BankBarChip]
    let all: () -> Void
    @State private var folds = BankFolds.shared
    @Environment(\.space) private var space

    private static let few = ["unit", "origin", "marks", "mark"]
    private static let more = "q-more"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Self.few, id: \.self) { k in
                if let s = sections.first(where: { $0.key == k }) { part(s) }
            }
            BankFold(key: "q-added", name: "Added", words: addedWords) {
                BankAddedPick(added: $filter.added, from: $filter.addedFrom, to: $filter.addedTo, idPrefix: "bank-f")
            }
            moreFilters
            if !rare.isEmpty { chips }
            foot
        }
        .padding(.horizontal, space.colPad - 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bank-question-filters")
    }

    private var rest: [BankMenuSection] { sections.filter { !Self.few.contains($0.key) } + [before] }

    @ViewBuilder private var moreFilters: some View {
        let open = folds.open[Self.more] ?? false, l = rest
        if open { ForEach(l) { part($0) } }
        let words = open ? "" : l.map(words(_:)).filter { !$0.isEmpty }.joined(separator: ", ")
        Button { folds.open[Self.more] = !open } label: {
            HStack(spacing: 8) {
                Image(systemName: open ? "chevron.up" : "plus").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.faint).frame(width: 16)
                Text(open ? "Fewer filters" : "More filters").font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 4)
                if !words.isEmpty { Text(words).font(.nx(.footnote)).foregroundStyle(Theme.accent).lineLimit(1) }
            }
            .frame(minHeight: max(36, space.tap))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(words)
        .accessibilityIdentifier("bank-f-more")
    }

    private func part(_ s: BankMenuSection) -> some View {
        BankFold(key: "q-" + s.key, name: s.title, words: words(s), first: s.key == "unit") {
            BankTreeList(nodes: s.key == "unit" ? units : s.nodes, value: s.value, idPrefix: "bank-f-" + s.key)
        }
    }

    /// (the column is narrow: a theme by its short name)
    private var units: [BankTreeNode] {
        var short = b
        short.themes = b.themes.map { (code: $0.code, title: BankPapers.shortTheme($0.title)) }
        return BankTrees.units(short)
    }

    private var chips: some View {
        FlowRow(spacing: 6) {
            ForEach(rare) { c in
                Button(action: c.remove) { Chip(text: c.label, icon: "xmark", color: Theme.accent) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Take off \(c.label)")
                    .accessibilityIdentifier("bank-f-chip-" + c.id)
            }
        }
        .padding(.vertical, 8)
    }

    private var foot: some View {
        HStack(spacing: 8) {
            Button(action: all) { Label("All filters", systemImage: "slider.horizontal.3") }.accessibilityIdentifier("bank-f-all")
            if !filter.picked.isEmpty { Button("Clear") { filter = BankFilter(find: filter.find) }.accessibilityIdentifier("bank-f-clear") }
        }
        .font(.nx(.footnote, .medium))
        .softButton().controlSize(.small)
        .padding(.vertical, 12)
    }

    // MARK: in words

    /// Marked a while ago: one day or none, so the choice he makes takes the other's place
    private var before: BankMenuSection {
        let today = Days.today(), now = $filter.markedBefore
        let one = Binding<String>(get: { now.wrappedValue }, set: { v in
            let had = now.wrappedValue
            now.wrappedValue = v.split(separator: "|").map(String.init).last { $0 != had } ?? ""
        })
        let nodes = [BankTreeNode(id: Days.add(today, -3), label: "3 or more days ago"), BankTreeNode(id: Days.add(today, -7), label: "A week or more ago")]
        return BankMenuSection(key: "markedBefore", title: "Marked a while ago", nodes: nodes, value: one)
    }

    private func words(_ s: BankMenuSection) -> String {
        guard !s.value.wrappedValue.isEmpty else { return "" }
        return isNot(s.key) + (s.words.isEmpty ? s.named(s.picked) : s.words)
    }
    private func isNot(_ k: String) -> String { filter.not.split(separator: "|").contains { $0 == k } ? "Not " : "" }

    private var addedWords: String {
        filter.addedFrom.isEmpty && filter.addedTo.isEmpty ? "" : isNot("added") + BankAdded.words(filter.added, from: filter.addedFrom, to: filter.addedTo)
    }
}

extension BankMenuSection {
    /// the choices with these keys, by their names
    func named(_ keys: [String]) -> String {
        func find(_ k: String, _ l: [BankTreeNode]) -> String? {
            for n in l {
                if n.id == k { return n.label }
                if let x = find(k, n.children) { return x }
            }
            return nil
        }
        return keys.map { find($0, nodes) ?? (key == "markedBefore" ? "By " + Days.label($0) : $0) }.joined(separator: ", ")
    }
}

/// Filters in the bar, while their column has no room beside the list: how many are on, and the column as a sheet.
struct BankFiltersButton: View {
    let on: Int
    let id: String
    let show: () -> Void

    var body: some View {
        Button(action: show) {
            Image(systemName: "slider.horizontal.3").foregroundStyle(on > 0 ? Theme.accent : Kit.ink)
        }
        .accessibilityLabel(on > 0 ? "Filters, \(on) on" : "Filters")
        .accessibilityIdentifier(id)
    }
}

/// The papers not sorted yet, sorted one after another on this device so their questions join the bank; and Link repeats. In the ⋯ of
/// Papers and of Questions.
struct BankTidyItems: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let b: BankLibrary.Bank
    /// false where Sort stands in the bar itself
    var sort = true

    private var lib: BankLibrary { BankLibrary.shared }

    var body: some View {
        if sort && lib.sortingAll == nil && !b.unsorted.isEmpty { BankSortAll(workstreamId: workstreamId, papers: b.unsorted) }
        if lib.sortingAll == nil && lib.linking == nil && lib.canLinkRepeats(store) {
            Button { lib.linkRepeats(store, workstreamId) } label: { Label("Link repeats", systemImage: "link") }
                .accessibilityIdentifier("bank-link-repeats")
        }
    }
}

struct BankSortAll: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let papers: [String]

    var body: some View {
        Button { BankLibrary.shared.sortAll(store, workstreamId, papers: papers) } label: {
            Label("Sort \(papers.count) new", systemImage: "wand.and.stars").labelStyle(.titleAndIcon)
        }
        .disabled(!BankLibrary.shared.canWrite(store))
        .accessibilityLabel("Sort \(papers.count) papers not sorted yet")
        .accessibilityIdentifier("bank-sort-all")
    }
}

extension BankLibrary.Bank {
    /// the papers not sorted yet
    var unsorted: [String] { papers.filter { !$0.sorted && $0.isPdf && !$0.hidden }.map(\.path) }
}

/// What the bank is busy with, over the list: sorting (with Stop, unless the bar has it) and linking repeats.
struct BankRunningNotes: View {
    var sorting = true
    @Environment(\.space) private var space
    private var lib: BankLibrary { BankLibrary.shared }

    var body: some View {
        if sorting, let s = lib.sortingAll {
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
}

// MARK: how the questions are shown

/// How the questions are shown: cards or a table, their order, their markschemes, all of them open or folded.
struct BankLook {
    @Binding var look: String
    @Binding var order: String
    let orders: [(id: String, label: String)]
    @Binding var showMs: Bool
    let full: Bool
    let foldAll: () -> Void
}

/// The rows of the View menu that aren't his saved views.
struct BankLookItems: View {
    let l: BankLook

    var body: some View {
        SwiftUI.Section {
            Picker("Show as", selection: l.$look) {
                Label("Cards", systemImage: "rectangle.grid.1x2").tag("cards")
                Label("Table", systemImage: "tablecells").tag("table")
            }
            .pickerStyle(.inline)
        }
        SwiftUI.Section {
            Menu {
                Picker("Order", selection: l.$order) { ForEach(l.orders, id: \.id) { o in Text(o.label).tag(o.id) } }.pickerStyle(.inline)
            } label: { Label("Order", systemImage: "arrow.up.arrow.down") }
                .accessibilityIdentifier("bank-order")
            Toggle(isOn: l.$showMs) { Label("Markschemes", systemImage: "checkmark.seal") }
                .accessibilityIdentifier("bank-show-ms")
            if l.look != "table" {
                Button(action: l.foldAll) {
                    Label(l.full ? "Collapse all" : "Show all in full", systemImage: l.full ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
                }
                .accessibilityIdentifier("bank-fold-all")
            }
        }
    }
}

/// Over the table's own views and columns in its View: back to cards, and the bank's order.
struct BankTableLead: View {
    let l: BankLook

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Show as", selection: l.$look) {
                Text("Cards").tag("cards")
                Text("Table").tag("table")
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("bank-look")
            HStack {
                Text("Order").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                Spacer(minLength: 8)
                Picker("Order", selection: l.$order) { ForEach(l.orders, id: \.id) { o in Text(o.label).tag(o.id) } }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("bank-order")
            }
            Toggle("Markschemes", isOn: l.$showMs).font(.nx(.subheadline)).accessibilityIdentifier("bank-show-ms")
        }
        .padding(.bottom, 16)
    }
}

// MARK: the bar

/// The bar over the questions: Find, Filters while their column has no room, View, Practise these, and ⋯. One paper's page has Open in
/// place of View, which stands in its ⋯.
struct BankQuestionsBar: ViewModifier {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let b: BankLibrary.Bank
    /// one paper's page
    let paper: BankLibrary.Paper?
    @Binding var filter: BankFilter
    let look: BankLook
    let spec: TableSpec<BankTable.Row>
    let rows: [BankTable.Row]
    let slim: Bool
    let does: BankPaperDoes
    let practise: BankPractiseThese
    let views: BankSavedViews
    let filters: (() -> Void)?
    let allFilters: () -> Void

    func body(content: Content) -> some View {
        content
            .searchable(text: $filter.find, prompt: "Find a question")
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .toolbar { items }
    }

    @ToolbarContentBuilder private var items: some ToolbarContent {
        if let filters { ToolbarItem(placement: .topBarTrailing) { BankFiltersButton(on: filter.setCount, id: "bank-filters", show: filters) } }
        if look.look == "table" {
            ToolbarItem(placement: .topBarTrailing) { TableViewButton(spec: spec, rows: rows, slim: slim, lead: AnyView(BankTableLead(l: look))) }
        } else if paper == nil {
            ToolbarItem(placement: .topBarTrailing) { view }
        }
        if let paper, paper.isPdf || !paper.boards.isEmpty { ToolbarItem(placement: .topBarTrailing) { open(paper) } }
        if !slim && !rows.isEmpty { ToolbarItem(placement: .topBarTrailing) { practise } }
        ToolbarItem(placement: .topBarTrailing) { more }
    }

    private var view: some View {
        BankViewsMenu(views: views, id: "bank-view-menu", says: "View") { BankLookItems(l: look) } label: {
            if slim { Image(systemName: "line.3.horizontal.decrease.circle") } else {
                HStack(spacing: 4) {
                    Text("View").font(.nx(.subheadline, .medium))
                    Image(systemName: "chevron.down").font(.nx(.caption2, .semibold))
                }
                .fixedSize()
            }
        }
        .tint(Kit.ink)
    }

    private func open(_ p: BankLibrary.Paper) -> some View {
        Button { BankPaperOpening.shared.open(p, store) } label: {
            if slim { Image(systemName: "pencil.and.scribble") } else { Label("Open", systemImage: "pencil.and.scribble").labelStyle(.titleAndIcon).font(.nx(.subheadline, .medium)) }
        }
        .tint(Kit.ink)
        .accessibilityLabel("Open")
        .accessibilityIdentifier("bank-paper-open")
    }

    // MARK: ⋯

    @ViewBuilder private var more: some View {
        if let paper {
            BankViewsMenu(views: views, id: "bank-more", says: "More", inside: look.look != "table") {
                BankPaperMenu(workstreamId: workstreamId, p: paper, does: does, here: true)
                if look.look != "table" { Menu { BankLookItems(l: look) } label: { Label("View", systemImage: "eye") }.accessibilityIdentifier("bank-view-menu") }
                SwiftUI.Section { filterItems }
            } label: { Image(systemName: "ellipsis") }
        } else {
            Menu {
                filterItems
                BankTidyItems(workstreamId: workstreamId, b: b)
            } label: { Image(systemName: "ellipsis") }
                .accessibilityLabel("More")
                .accessibilityIdentifier("bank-more")
        }
    }

    @ViewBuilder private var filterItems: some View {
        Button(action: allFilters) { Label("All filters", systemImage: "slider.horizontal.3") }.accessibilityIdentifier("bank-all-filters")
        if !filter.picked.isEmpty { Button { filter = BankFilter(find: filter.find) } label: { Label("Clear the filters", systemImage: "xmark") } }
    }
}

/// The questions as they are listed, as a set: the one main button, in the bar, or beside the count where the bar is slim.
struct BankPractiseThese: View {
    let whole: Bool
    let busy: Bool
    let run: () -> Void

    var body: some View {
        Button(action: run) { Label(whole ? "Practise this paper" : "Practise these", systemImage: "play.fill").font(.nx(.subheadline, .semibold)) }
            .mainButton().controlSize(.small)
            .tint(Theme.accent)
            .disabled(busy)
            .accessibilityHint("One question at a time, marked as you go")
            .accessibilityIdentifier("bank-practise-these")
    }
}

// MARK: over the list

/// How many questions, and on a slim screen Practise these beside it.
struct BankCount: View {
    let count: Int
    let practise: BankPractiseThese?

    var body: some View {
        HStack(spacing: 10) {
            Text(BankView.plural(count, "question")).font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit()
                .accessibilityIdentifier("bank-count")
            Spacer(minLength: 8)
            if count > 0, let practise { practise }
        }
        .frame(minHeight: 36)
    }
}

/// Over one paper's questions: what it is, what it is doing, and where he stopped.
struct BankPaperHead: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let p: BankLibrary.Paper
    let origins: [BankLibrary.Choice]
    let goOn: (String) -> Void
    private var lib: BankLibrary { BankLibrary.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(facts).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("bank-paper-facts")
            if let busy = lib.busy[p.path] ?? (BankPaperOpening.shared.path == p.path ? "Opening…" : nil) {
                LoadingNote(what: busy, now: true)
                    .accessibilityIdentifier("bank-paper-busy")
            } else if (!p.sorted && p.isPdf && !p.hidden) || p.bookmark != nil {
                actions
            }
            if let s = lib.said[p.path] { Text(s).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("bank-paper-said") }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bank-paper")
    }

    private var actions: some View {
        HStack(spacing: 8) {
            if let q = p.bookmark {
                Button { goOn(q) } label: { Label("Go on at \(BankRow.qName(q))", systemImage: "bookmark") }.accessibilityIdentifier("bank-paper-continue")
            }
            if !p.sorted && p.isPdf && !p.hidden && !p.isClass {
                Button { lib.sort(store, workstreamId, paper: p.path) } label: { Label("Sort its questions", systemImage: "wand.and.stars") }
                    .disabled(!lib.canWrite(store))
                    .accessibilityIdentifier("bank-paper-sort")
            }
        }
        .font(.nx(.subheadline, .medium))
        .softButton().controlSize(.small)
    }

    private var facts: String {
        var out: [String] = p.isClass ? ["class"] : p.origin.map { o in origins.first { $0.key == o }?.label ?? o }
        if p.working { out.append("working on") }
        let says = BankView.factsLine(p)
        if !says.isEmpty { out.append(says) }
        if p.sorted { out.append("\(p.written) of \(p.questions) written on, \(p.done) done") } else { out.append(p.isPdf ? "not sorted yet" : "no questions yet") }
        if let l = p.lastWritten { out.append("last written \(BankView.when(l))") }
        if let a = p.added { out.append("added \(BankView.when(a))") }
        return out.joined(separator: " · ").capitalizedFirst
    }
}

extension View {
    /// A row of the questions' list: on the page itself, at a width the eye can cross, its hairline as wide as it is.
    func bankRow(line: Bool = false, air: CGFloat = 6) -> some View { modifier(BankRowPlace(line: line, air: air)) }
}

private struct BankRowPlace: ViewModifier {
    let line: Bool
    let air: CGFloat
    @Environment(\.space) private var space
    static let most: CGFloat = 1000

    func body(content: Content) -> some View {
        content
            .padding(.vertical, air)
            .frame(maxWidth: Self.most, alignment: .leading)
            .overlay(alignment: .bottom) { if line { Kit.line.frame(height: 1) } }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, space.colPad)
            .framedRow(line: false)
    }
}

/// A tab's own list inside the bank's frame (Tests, Mistakes): on the page's tone with its rows a hairline apart, at the frame's spacing.
/// Off, it is the app's usual list of cards.
struct BankTabList<Rows: View>: View {
    let on: Bool
    @ViewBuilder let rows: () -> Rows
    @Environment(\.space) private var space

    var body: some View {
        if on {
            List(plain: true) {
                Group(content: rows)
                    .listRowInsets(EdgeInsets(top: 6, leading: space.colPad, bottom: 6, trailing: space.colPad))
                    .listSectionSeparator(.hidden)
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, space.row)
        } else {
            List(content: rows).listStyle(.insetGrouped)
        }
    }
}

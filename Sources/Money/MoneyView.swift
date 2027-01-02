import SwiftUI
import NexusCore

/// Money on the iPad and iPhone in its new layout (Dec 28 2026; nexus `desktop/src/income/`, docs/data-format.md "Money streams" and "What
/// is being tried"): one bar with the four parts (Ideas, Samples, Messages, In and out), Find, and the part's own look; under it the part
/// fills the page. Ideas are pictures, a list with the open one beside it, stages or the one table (MoneyIdeasPart), Messages is the one
/// table with the message beside it (MoneyMessages), In and out what came in, the invoices (BillsSection), Spending (everything he spent, by month and trip), What I pay for and University (the month's budget and what the schools cost). An idea opens on its own page
/// (MoneyIdeaPage). MoneyModel reads and writes; what is worked out is the backend's, given its words by NexusCore MoneyIdeas and
/// MoneyTried. Spacing comes from `space`, so Compact is the same page a little tighter.
struct MoneyView: View {
    @State private var part: Part
    @State private var side: Side
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.space) private var space
    @State private var model = MoneyModel()
    @AppStorage("money-look") private var kept = MoneyLook.pictures.rawValue
    /// Messages: every message, or what works
    @State private var works = false
    @State private var opened: MoneyIdeaOpen?
    @State private var going = false
    /// the invoices, and the one open over any part
    @State private var desk = BillsDesk()
    @State private var width: CGFloat = 0
    /// the month Spending and University show, kept as he goes from one to the other; nil is this one
    @State private var month: String?

    /// University opened to type what he just spent: the iPhone's box has the cursor at once
    private let adding: Bool

    init(part: Part = .ideas, side: Side = .earned, adding: Bool = false) {
        self.adding = adding
        _part = State(initialValue: part)
        _side = State(initialValue: side)
    }

    private var slim: Bool { Device.isPhone || across == .compact }
    private var look: MoneyLook { MoneyLook(rawValue: kept) ?? .pictures }

    var body: some View {
        shown
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Kit.page)
            // the iPhone has the parts across the width under the bar
            .safeAreaInset(edge: .top, spacing: 0) {
                if slim { parts.padding(.horizontal, space.colPad).padding(.vertical, 8).background(Kit.page) }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .safeAreaInset(edge: .bottom) {
                // in sight wherever the row that failed is
                if let problem = model.problem { ProblemNote(what: problem).padding(.horizontal, 16).padding(.bottom, 8) }
            }
            .navigationTitle("Money")
            .navigationBarTitleDisplayMode(.inline)
            .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
            .task(id: store.snapshot.loadedAt) { await model.load(store) }
            .navigationDestination(item: $opened) { MoneyIdeaPage(model: model, id: $0.id) }
            .navigationDestination(item: $desk.open) { BillPage(id: $0.id) }
            .fullScreenCover(isPresented: $going) { MoneyGoThrough(model: model, list: model.page.look) }
            .phoneName("Money")
            .toolbar { bar }
    }

    @ViewBuilder private var shown: some View {
        if part == .inOut {
            switch side {
            case .earned: earned
            case .invoices: BillsSection(side: $side, desk: desk, slim: slim)
            case .spending: SpendingView(side: $side, month: $month)
            case .paying: PayingView(side: $side)
            case .university: UniversityView(side: $side, month: $month, adding: adding)
            }
        } else if !model.ready {
            start
        } else {
            switch part {
            case .samples: MoneySamplesPart(model: model, open: open)
            case .messages: MoneyMessagesPart(model: model, works: works, open: open)
            default:
                if look == .table { every } else { MoneyIdeasPart(model: model, look: look, width: width, slim: slim, open: open, goThrough: { going = true }, bill: { desk.open = BillLink(id: $0) }) }
            }
        }
    }

    private func open(_ id: String) { opened = MoneyIdeaOpen(id: id) }

    // MARK: the bar

    private var parts: some View {
        Picker("Show", selection: $part) { ForEach(Part.allCases, id: \.self) { Text($0.name).tag($0) } }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("money-part")
    }

    /// where the four don't fit (upright, or half the screen): the open one, with the others in its menu
    private var partMenu: some View {
        Menu {
            Picker("Show", selection: $part) { ForEach(Part.allCases, id: \.self) { Text($0.name).tag($0) } }
        } label: {
            HStack(spacing: 5) {
                Text(part.name).font(.nx(.headline, .semibold))
                Image(systemName: "chevron.down").font(.nx(.caption2, .semibold))
            }
            .foregroundStyle(Kit.ink)
        }
        .accessibilityIdentifier("money-part")
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        if !slim {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 14) {
                    if width >= 1000 { Text("Money").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink) }
                    if width >= 760 { parts.frame(width: 360) } else { partMenu }
                }
            }
        }
        if model.ready && part == .ideas {
            if look == .table { ToolbarItem(placement: .topBarTrailing) { TableViewButton(spec: spec, rows: model.rows, slim: slim) } }
            ToolbarItem(placement: .topBarTrailing) { lookMenu }
        }
        if model.ready && part == .messages {
            if !works, let t = model.tried { ToolbarItem(placement: .topBarTrailing) { TableViewButton(spec: MoneyMessagesPart.spec(t, space: space, picked: nil, open: { _ in }), rows: t.rows, slim: slim) } }
            ToolbarItem(placement: .topBarTrailing) { worksMenu }
        }
    }

    /// how the ideas are looked at: its sign says which
    private var lookMenu: some View {
        Menu {
            Picker("Look", selection: Binding(get: { look }, set: pick)) {
                ForEach(MoneyLook.allCases, id: \.self) { Label($0.name, systemImage: $0.icon).tag($0) }
            }
        } label: { Image(systemName: look.icon) }
            .accessibilityLabel("Look")
            .accessibilityValue(look.name)
            .accessibilityIdentifier("money-look")
    }

    private func pick(_ l: MoneyLook) {
        // (its own List and Table are both in its View: from here it opens as the table it is called)
        if l == .table { TableState.of("money-streams").asTable = true }
        kept = l.rawValue
    }

    private var worksMenu: some View {
        Menu {
            Picker("Show", selection: $works) {
                Label("All messages", systemImage: "envelope").tag(false)
                Label("What works", systemImage: "chart.bar").tag(true)
            }
        } label: { Image(systemName: works ? "chart.bar" : "envelope") }
            .accessibilityLabel("Show")
            .accessibilityValue(works ? "What works" : "All messages")
            .accessibilityIdentifier("money-works")
    }

    // MARK: nothing to list yet

    /// a file that can't be read, no project, or not set up
    private var start: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap) {
                if !model.loaded {
                    LoadingNote(what: "Reading Money", rows: 4)
                } else if let file = model.v?["broken"]?.string {
                    ProblemNote(what: "\(model.v?["file"]?.string ?? "The file") could not be read: \(file)")
                } else if model.v?["project"]?["id"]?.string == nil {
                    Text("Start a project called Money ideas on the laptop's Projects: every idea lives there, and this page tells you what to do next.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                } else if model.v?["set"]?.bool != true {
                    setUp
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, space.colPad).padding(.vertical, space.partGap)
        }
        .refreshable { await model.load(store) }
    }

    private var setUp: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Every way you make money, in one place").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
            Text("Each idea in your Money ideas list gets a page with its next step, who does it and what it could bring.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            Button { Task { await model.run("moneySetup", [], store) } } label: { Label("Set up from Money ideas", systemImage: "indianrupeesign.circle").frame(minHeight: 30) }
                .mainButton()
                .accessibilityIdentifier("money-setup-go")
        }
    }

    // MARK: what came in

    /// each sale logged by hand
    private var earned: some View {
        List {
            Section { MoneySideSwitch(side: $side).bareRow() }
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.earned ?? "₹0").font(.nx(.largeTitle, .semibold)).foregroundStyle(Kit.ink).monospacedDigit()
                    Text("in so far").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                }
                .padding(.horizontal, 16)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("money-earned")
                .bareRow()
            }
            if let income = model.income { MoneyInSection(income: income, wide: width >= 720, bill: { desk.open = BillLink(id: $0) }) }
        }
        .contentMargins(.bottom, slim ? PhonePlus.room : 0, for: .scrollContent)
        .listStyle(.insetGrouped)
        .listSectionSpacing(space.partGap)
        .scrollContentBackground(.hidden)
        .background(Kit.page)
        .refreshable { await model.load(store) }
    }

    // MARK: the table

    private var every: some View {
        DataTable(spec, rows: model.rows, loaded: model.loaded) {
            EmptyView()
        } lead: {
            EmptyView()
        } foot: {
            MoneyFacts(model: model).padding(.horizontal, space.colPad).padding(.vertical, space.partGap).framedRow(line: false)
        } menu: { r in
            MoneyStreamMenu(model: model, s: r.stream)
        } row: { r in
            Button { open(r.stream.id) } label: { MoneyTableLine(s: r.stream) }
                .buttonStyle(.plain)
                .contextMenu { MoneyStreamMenu(model: model, s: r.stream) }
                .accessibilityIdentifier("money-stream-\(r.stream.id)")
        }
    }

    /// The laptop's page "money-streams" (its streamtable.tsx): the same views and column ids, so a view saved on one is on the other.
    private var spec: TableSpec<MoneyTable.Row> {
        let views = MoneyTable.views.map { TablePageView(id: $0.id, name: $0.name, look: $0.look, empty: $0.empty) }
        return TableSpec(page: "money-streams", one: "idea", many: "ideas", columns: MoneyTable.columns(model.rows, states: model.states), views: views,
                         findPrompt: "Find an idea", open: { open($0.stream.id) }, empty: MoneyTable.noStreams, framed: true, lineFrom: space.colPad)
    }
}

/// the ways to look at the ideas
enum MoneyLook: String, CaseIterable {
    case pictures, list, stages, table
    var name: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    var icon: String {
        switch self {
        case .pictures: return "photo"
        case .list: return "list.bullet"
        case .stages: return "chart.bar"
        case .table: return "tablecells"
        }
    }
}

/// an idea to open on its page
struct MoneyIdeaOpen: Identifiable, Hashable { let id: String }

/// An idea as a line of the table's list: its name, its next step, and whose move it is.
struct MoneyTableLine: View {
    let s: MoneyMap.Stream
    @Environment(\.space) private var space

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(s.title).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                Text(s.next.isEmpty ? "No next step" : s.next).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                if s.open && s.whose == .claude { Image(systemName: "sparkles").accessibilityHidden(true) }
                Text(s.open ? MoneyMap.whoWord(s.who) : s.stateWord)
            }
            .font(.nx(.footnote)).foregroundStyle(s.open && s.whose == .claude ? Theme.claude : Kit.muted)
        }
        .padding(.horizontal, space.colPad).padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: space.row2, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// "5 written, 1 sent, 0 replies, ₹0 in": the quiet line at a page's end, where So far has no column.
struct MoneyFacts: View {
    let model: MoneyModel

    var body: some View {
        let p = model.page
        FlowRow(spacing: 14) {
            fact("\(p.written)", "written")
            fact("\(p.sent)", "sent")
            fact("\(p.back)", p.back == 1 ? "reply" : "replies")
            fact(model.earned ?? "₹0", "in")
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("money-facts")
    }

    private func fact(_ n: String, _ words: String) -> some View {
        (Text(n).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.ink) + Text(" \(words)").font(.nx(.footnote)).foregroundStyle(Kit.muted))
    }
}

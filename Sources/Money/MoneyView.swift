import SwiftUI
import NexusCore

/// Money on the iPad and iPhone, as the laptop's (nexus `desktop/src/income/`, docs/data-format.md "Money streams" and "What is being
/// tried"): Ideas (MoneyIdeasPart: what needs him, then every idea as pictures, a list or stages), Samples and Messages (MoneyMessages),
/// and In and out (what came in, What I pay for). An idea opens on its own page (MoneyIdeaPage). MoneyModel reads and writes; what is
/// worked out is the backend's, given its words by NexusCore MoneyIdeas and MoneyTried.
struct MoneyView: View {
    @State private var part: Part
    @State private var side: Side
    @Environment(NexusStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    @State private var model = MoneyModel()
    /// every stream in the one table (Find, filters, his own views) in place of the ideas
    @State private var table = false
    @State private var opened: MoneyIdeaOpen?
    @State private var going = false
    @State private var width: CGFloat = 0

    init(part: Part = .ideas, side: Side = .earned) {
        _part = State(initialValue: part)
        _side = State(initialValue: side)
    }

    private var wide: Bool { width >= 720 && !type.isAccessibilitySize }

    var body: some View {
        shown
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .safeAreaInset(edge: .bottom) {
                // in sight wherever the row that failed is
                if let problem = model.problem { ProblemNote(what: problem).padding(.horizontal, 16).padding(.bottom, 8) }
            }
            .navigationTitle("Money")
            .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
            .task(id: store.snapshot.loadedAt) { await model.load(store) }
            .navigationDestination(item: $opened) { MoneyIdeaPage(model: model, id: $0.id) }
            .fullScreenCover(isPresented: $going) { MoneyGoThrough(model: model, list: model.page.look) }
            .toolbar {
                if model.ready && part == .ideas {
                    ToolbarItem(placement: .primaryAction) {
                        Button { table.toggle() } label: { Label(table ? "Back to Money" : "Every idea in a table", systemImage: table ? "square.grid.2x2" : "tablecells") }
                            .accessibilityIdentifier("money-table")
                    }
                }
            }
    }

    @ViewBuilder private var shown: some View {
        if part == .inOut {
            if side == .paying { PayingView(part: $part, side: $side) } else { earned }
        } else if !model.ready {
            start
        } else {
            switch part {
            case .samples: MoneySamplesPart(model: model, part: $part, wide: wide, open: open)
            case .messages: MoneyMessagesPart(model: model, part: $part, wide: wide, open: open)
            default:
                if table { every } else { MoneyIdeasPart(model: model, part: $part, width: width, wide: wide, open: open, goThrough: { going = true }) }
            }
        }
    }

    private func open(_ id: String) { opened = MoneyIdeaOpen(id: id) }

    /// nothing to list yet: a file that can't be read, no project, or not set up
    private var start: some View {
        List {
            Section { MoneyPartSwitch(part: $part).bareRow() }
            if !model.loaded {
                Section { LoadingNote(what: "Reading Money", rows: 4).bareRow() }
            } else if let file = model.v?["broken"]?.string {
                Section { ProblemNote(what: "\(model.v?["file"]?.string ?? "The file") could not be read: \(file)").bareRow() }
            } else if model.v?["project"]?["id"]?.string == nil {
                Section { Text("Start a project called Money ideas on the laptop's Projects: every idea lives there, and this page tells you what to do next.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
            } else if model.v?["set"]?.bool != true {
                Section { setUp }
            }
        }
        .listStyle(.insetGrouped)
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
        .padding(.vertical, 8)
    }

    /// what came in, each sale logged by hand
    private var earned: some View {
        List {
            Section { MoneyTop(part: $part, side: $side).bareRow() }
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
            if let income = model.income { MoneyInSection(income: income, wide: wide) }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(wide ? 16 : 12)
        .refreshable { await model.load(store) }
    }

    // MARK: the table

    private var every: some View {
        DataTable(spec, rows: model.rows, loaded: model.loaded) {
            EmptyView()
        } lead: {
            MoneyFacts(model: model).padding(.horizontal, 4)
        } menu: { r in
            MoneyStreamMenu(model: model, s: r.stream)
        } row: { r in
            MoneyStreamRow(model: model, s: r.stream, wide: wide, press: { open(r.id) })
        }
    }

    /// The laptop's page "money-streams" (its streamtable.tsx): the same views and column ids, so a view saved on one is on the other.
    private var spec: TableSpec<MoneyTable.Row> {
        let views = MoneyTable.views.map { TablePageView(id: $0.id, name: $0.name, look: $0.look, empty: $0.empty) }
        var spec = TableSpec(page: "money-streams", one: "idea", many: "ideas", columns: MoneyTable.columns(model.rows, states: model.states), views: views,
                             findPrompt: "Find an idea", open: { open($0.id) }, empty: MoneyTable.noStreams)
        spec.title = "Every idea"
        if wide { spec.heads = { AnyView(MoneyStreamRow.heading()) } }
        return spec
    }
}

/// an idea to open on its page
struct MoneyIdeaOpen: Identifiable, Hashable { let id: String }

/// "5 written · 1 sent · 0 replies · ₹0 in": the line under the switch.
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
        (Text(n).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink) + Text(" \(words)").font(.nx(.subheadline)).foregroundStyle(Kit.muted))
    }
}

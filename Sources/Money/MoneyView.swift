import SwiftUI
import NexusCore

/// Money on the iPad and iPhone, as the laptop's (nexus `desktop/src/income/Money.tsx`, backend `money.rs` through SharedBackend,
/// docs/data-format.md "Money streams"): the one step to do now, every stream in a picture placed by its verdict and sized by what it
/// could bring (MoneyHero), every stream in the one table (DataTable, NexusCore MoneyTable) with its next step typed in place (MoneyStreamRow), what he threw into Money
/// ideas waiting for Claude to weigh, what came in (MoneyIn.swift), and the brands. Done logs the step in Money ideas. The morning money run (the laptop's daily run
/// through the connector) weighs, fills next steps and marks Reviewed.
struct MoneyView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var still
    enum Part: Hashable { case streams, university }
    /// the streams, or University (UniversityView.swift)
    @State var part = Part.streams
    /// opened to type what he just spent: the iPhone's box has the cursor at once
    var adding = false
    @State private var v: JSONValue?
    @State private var streams: [MoneyMap.Stream] = []
    @State private var rows: [MoneyTable.Row] = []
    @State private var colours: [String: String] = [:]
    @State private var loaded = false
    @State private var problem: String?
    /// the stream whose row is lit and shows its notes
    @State private var on: String?
    /// the stream opened from the table look
    @State private var opened: MoneyTable.Row?
    @State private var weighOpen = false
    @State private var brands: JSONValue?
    @State private var income: JSONValue?
    @State private var width: CGFloat = 0

    private func lines(_ k: String) -> [JSONValue] { v?[k]?.array ?? [] }
    private func s(_ x: JSONValue, _ k: String) -> String { x[k]?.string ?? "" }
    private var earned: String? { MoneyMap.sums((income?["total"]?.object ?? []).compactMap { cur, n in n.number.map { (cur, $0) } }) }
    private var wide: Bool { width >= 720 && !type.isAccessibilitySize }

    var body: some View {
        if part == .university {
            UniversityView(part: $part, adding: adding).navigationTitle("Money")
        } else {
            streamsPage
        }
    }

    private var streamsPage: some View {
        ScrollViewReader { proxy in
            if ready { page(proxy) } else { start }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .safeAreaInset(edge: .bottom) {
            // in sight wherever the row that failed is
            if let problem { ProblemNote(what: problem).padding(.horizontal, 16).padding(.bottom, 8) }
        }
        .navigationTitle("Money")
        .task(id: store.snapshot.loadedAt) { await load() }
        .refreshable { await load() }
        .sheet(item: $opened) { sheet($0) }
    }

    private var ready: Bool { loaded && v?["broken"]?.string == nil && v?["project"]?["id"]?.string != nil && v?["set"]?.bool == true }
    /// nothing to list yet: a file that can't be read, no project, or not set up
    private var start: some View {
        List {
            Section { MoneyPartSwitch(part: $part).bareRow() }
            if !loaded {
                EmptyView()
            } else if let file = v?["broken"]?.string {
                Section { ProblemNote(what: "\(s(v ?? .null, "file")) could not be read: \(file)").bareRow() }
            } else if v?["project"]?["id"]?.string == nil {
                Section { Text("Start a project called Money ideas on the laptop's Projects: every money stream lives there, and this page tells you what to do next.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
            } else if v?["set"]?.bool != true {
                Section { setUp }
            }
        }
        .listStyle(.insetGrouped)
    }

    private var setUp: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Every way you make money, in one place").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
            Text("Each idea in your Money ideas list becomes a stream with a next step, who does it and what it could bring.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            Button { Task { await run("moneySetup", []) } } label: { Label("Set up from Money ideas", systemImage: "indianrupeesign.circle").frame(minHeight: 30) }
                .mainButton()
                .accessibilityIdentifier("money-setup-go")
        }
        .padding(.vertical, 8)
    }

    /// The streams are the page's table; what to do now stands over them, what came in, the ideas to weigh and the brands under them.
    private func page(_ proxy: ScrollViewProxy) -> some View {
        DataTable(spec, rows: rows, loaded: loaded) {
            SwiftUI.Section { MoneyPartSwitch(part: $part).bareRow() }
            hero(proxy)
        } lead: {
            MoneyPartSwitch(part: $part).padding(.horizontal, 4)
            facts.padding(.horizontal, 4)
        } foot: {
            if let income { MoneyInSection(income: income, wide: wide) }
            weigh
            if let list = brands?["brands"]?.array, !list.isEmpty { BrandsSection(brands: list) }
        } menu: { r in
            MoneyStreamMenu(s: r.stream, states: states, talk: { talk(r.stream) }, set: { args in Task { await set(r.stream.id, args) } })
        } row: { r in
            row(r.stream)
        }
    }

    private func hero(_ proxy: ScrollViewProxy) -> some View {
        SwiftUI.Section {
            VStack(alignment: .leading, spacing: 14) {
                // in line with the words in the picture under it (a row's rounded corner cut the first figure off nearer the edge)
                facts.padding(.horizontal, 16).padding(.top, 4)
                MoneyHero(now: lines("now").map { MoneyMap.Stream($0) }, streams: streams, colours: colours, earned: earned, on: on, brands: brandNames,
                          done: { id in Task { await set(id, [("did", .bool(true))]) } }, talk: talk, pick: { show($0, proxy) })
            }
            .bareRow()
        }
    }

    /// how many streams are open, what is missing, when Claude last went through them
    private var facts: some View {
        let open = streams.filter(\.open).count
        let missing = MoneyMap.missing(streams, needLook: lines("quiet").count)
        let reviewed = v?["reviewed"]?.string ?? ""
        return FlowRow(spacing: 14) {
            Text("\(open) \(open == 1 ? "stream" : "streams") open").foregroundStyle(Kit.ink)
            if missing.noStep > 0 { Text("\(missing.noStep) without a next step").foregroundStyle(Theme.soon) }
            if missing.quiet > 0 { Text("\(missing.quiet) gone quiet").foregroundStyle(Theme.soon) }
            Text(reviewed.isEmpty ? "Not reviewed yet" : reviewed == store.today ? "Reviewed today" : "Reviewed \(Days.label(reviewed))")
                .foregroundStyle(Kit.muted).accessibilityIdentifier("money-reviewed")
        }
        .font(.nx(.subheadline))
    }

    // MARK: the table

    private static let slug = "money-streams"
    private var states: [String] { (v?["states"]?.array ?? []).compactMap(\.string) }

    /// The laptop's page "money-streams" (its streamtable.tsx): the same views and column ids, so a view saved on one is on the other.
    private var spec: TableSpec<MoneyTable.Row> {
        let views = MoneyTable.views.map { TablePageView(id: $0.id, name: $0.name, look: $0.look, empty: $0.empty) }
        var spec = TableSpec(page: Self.slug, one: "stream", many: "streams", columns: MoneyTable.columns(rows, states: states), views: views,
                             findPrompt: "Find a stream", open: { opened = $0 }, empty: MoneyTable.noStreams)
        spec.title = "Every stream"
        if wide { spec.heads = { AnyView(MoneyStreamRow.heading) } }
        return spec
    }

    private func row(_ x: MoneyMap.Stream) -> some View {
        MoneyStreamRow(s: x, colour: colours[x.id], brands: brandNames(x.id), states: states, on: on == x.id, wide: wide,
                       press: { withAnimation(still ? nil : Kit.snap) { on = on == x.id ? nil : x.id } }, talk: { talk(x) },
                       set: { args in Task { await set(x.id, args) } })
    }

    /// a row of the table look pressed: the stream with its notes, its step typed there too
    private func sheet(_ r: MoneyTable.Row) -> some View {
        // (as it is now: a step typed here changes it)
        let x = rows.first { $0.id == r.id }?.stream ?? r.stream
        return NavigationStack {
            List {
                if let problem { ProblemNote(what: problem).bareRow() }
                MoneyStreamRow(s: x, colour: colours[x.id], brands: brandNames(x.id), states: states, on: true, wide: false,
                               press: { opened = nil }, talk: { opened = nil; talk(x) }, set: { args in Task { await set(x.id, args) } })
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Stream")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { opened = nil }.accessibilityIdentifier("money-sheet-done") } }
        }
        .presentationDetents([.medium, .large])
    }

    /// a mark opens its stream's row: the view he is on if it has it, else one that does
    private func show(_ id: String, _ proxy: ScrollViewProxy) {
        guard streams.contains(where: { $0.id == id }) else { return }
        let place = TableState.of(Self.slug).show(MoneyTable.key(id), spec, rows, else: "gone")
        on = id
        Task {
            // the list has the row once this change is drawn
            try? await Task.sleep(for: .milliseconds(60))
            withAnimation(still ? nil : Kit.spring) { proxy.scrollTo(place, anchor: .center) }
        }
    }

    // MARK: to weigh

    @ViewBuilder private var weigh: some View {
        let list = lines("weigh")
        if !list.isEmpty {
            Section {
                Button { withAnimation(still ? nil : Kit.snap) { weighOpen.toggle() } } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(list.count) \(list.count == 1 ? "idea" : "ideas") to weigh").font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                            Text("Claude checks each against your rules in the morning").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).rotationEffect(.degrees(weighOpen ? 90 : 0))
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(weighOpen ? "Open" : "Closed")
                .accessibilityIdentifier("money-weigh-open")
                if weighOpen { ForEach(Array(list.enumerated()), id: \.offset) { _, w in capture(w) } }
            }
        }
    }

    private func capture(_ w: JSONValue) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(s(w, "text").isEmpty ? s(w, "title") : s(w, "text")).font(.nx(.callout)).lineLimit(3)
            Text(Days.label(s(w, "date"))).font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("money-weigh-row")
    }

    // MARK: reading and saving

    /// Claude's chat beside (iPad) or over (iPhone) this page, with the question written and not sent
    private func talk(_ x: MoneyMap.Stream) {
        ClaudeChatSession.open(looking: "Money", draft: "Help me with my next money step for “\(x.title)”: \(x.next)")
    }

    /// the brands a stream is part of (Money › Brands), named on its row
    private func brandNames(_ id: String) -> [String] {
        (brands?["byStream"]?[id]?.array ?? []).compactMap { $0["name"]?.string }
    }

    private func set(_ id: String, _ args: [(String, JSONValue)]) async {
        await run("moneyStream", [("stream", .string(id))] + args)
    }

    private func load() async {
        let folder = store.folder
        do {
            v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("money", [], folder: folder) }.value
            streams = lines("streams").map { MoneyMap.Stream($0) }
            colours = MoneyMap.colours(streams)
            fill()
            problem = nil
        } catch { problem = "Couldn't read the money streams: \(error.localizedDescription)" }
        // a core built before brands.rs has no `brands`: the section stays away
        brands = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("brands", [], folder: folder) }.value
        fill()
        // what came in so far is the ventures' own log (MoneyIn.swift)
        income = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("income", [], folder: folder) }.value
        loaded = true
    }

    private func fill() {
        let by: [(String, [MoneyTable.Brand])] = (brands?["byStream"]?.object ?? []).map { id, list in
            (id, (list.array ?? []).map { MoneyTable.Brand(slug: s($0, "slug"), name: s($0, "name")) })
        }
        let next = MoneyTable.rows(streams, brands: Dictionary(by, uniquingKeysWith: { $1 }), look: Set(lines("quiet").map { s($0, "id") }))
        if next != rows { rows = next }
    }

    private func run(_ cmd: String, _ args: [(String, JSONValue)]) async {
        guard store.snapshot.readOnlyReason == nil else { problem = "The folder is read-only here, so nothing was written."; return }
        let folder = store.folder
        do {
            _ = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
            store.reload()
            await load()
        } catch {
            await load()
            problem = "Couldn't save that: \(error.localizedDescription)"
        }
    }
}

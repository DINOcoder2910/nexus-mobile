import SwiftUI
import NexusCore

/// Money on the iPad and iPhone, as the laptop's (nexus `desktop/src/income/Money.tsx`, backend `money.rs` through SharedBackend,
/// docs/data-format.md "Money streams"): the one step to do now, every stream in a picture placed by its verdict and sized by what it
/// could bring (MoneyHero), every stream in one table with its next step typed in place (MoneyStreamRow), what he threw into Money
/// ideas waiting for Claude to weigh, what came in (MoneyIn.swift), and the brands. Done logs the step in Money ideas. The morning money run (the laptop's daily run
/// through the connector) weighs, fills next steps and marks Reviewed. Beside Streams, a switch goes to what is being tried on them
/// (MoneyExperiments.swift) and every conversation about it (MoneyMessages.swift); a stream's row opens its own page (MoneyStreamPage.swift).
struct MoneyView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var v: JSONValue?
    @State private var streams: [MoneyMap.Stream] = []
    @State private var colours: [String: String] = [:]
    @State private var loaded = false
    @State private var problem: String?
    @State private var whose = MoneyMap.Whose.all
    /// the stream whose row is lit and shows its notes
    @State private var on: String?
    @State private var goneOpen = false
    @State private var weighOpen = false
    @State private var brands: JSONValue?
    @State private var income: JSONValue?
    @State private var width: CGFloat = 0
    @State private var part = MoneyPart.streams
    @State private var book = MoneyBook()
    /// the page pushed over this one: a stream's or a conversation
    @State private var place: MoneyPlace?
    /// the conversation beside Messages' list, with room for both
    @State private var beside: MoneyPlace?

    private func lines(_ k: String) -> [JSONValue] { v?[k]?.array ?? [] }
    private func s(_ x: JSONValue, _ k: String) -> String { x[k]?.string ?? "" }
    private var earned: String? { MoneyMap.sums((income?["total"]?.object ?? []).compactMap { cur, n in n.number.map { (cur, $0) } }) }
    private var wide: Bool { width >= 720 && !type.isAccessibilitySize }

    private var isSet: Bool { v?["broken"]?.string == nil && v?["project"]?["id"]?.string != nil && v?["set"]?.bool == true }

    var body: some View {
        Group {
            switch isSet ? part : .streams {
            case .streams: streamsList
            case .experiments: MoneyExperiments(book: book, today: store.today, colours: colours, open: { place = $0 })
            case .messages: messagesPart
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { if isSet { partSwitch } }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .safeAreaInset(edge: .bottom) {
            // in sight wherever the row that failed is
            if let problem { ProblemNote(what: problem).padding(.horizontal, 16).padding(.bottom, 8) }
        }
        .navigationTitle("Money")
        // a large title left an empty band above the switch on the iPhone
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $place) { p in
            switch p {
            case .stream(let id):
                MoneyStreamPage(book: book, id: id, today: store.today, colour: colours[id], problem: problem,
                                done: { Task { await set(id, [("did", .bool(true))]) } }, talk: talk)
            case .email, .entry: MoneyConversation(book: book, place: p, today: store.today)
            }
        }
        .task(id: store.snapshot.loadedAt) { await load() }
        .refreshable { await load() }
    }

    private var partSwitch: some View {
        Picker("Part of Money", selection: $part) {
            Text("Streams").tag(MoneyPart.streams)
            Text("Experiments").tag(MoneyPart.experiments)
            Text("Messages").tag(MoneyPart.messages)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("money-part")
        .frame(maxWidth: 480)
        .padding(.horizontal, 16).padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    /// the list alone, or with room the conversation beside it
    @ViewBuilder private var messagesPart: some View {
        if width >= 760 && !type.isAccessibilitySize {
            HStack(spacing: 0) {
                MoneyMessages(book: book, today: store.today, on: beside, open: { beside = $0 }).frame(width: 340)
                Rectangle().fill(Kit.line).frame(width: 1).ignoresSafeArea(edges: .bottom)
                Group {
                    if let beside {
                        MoneyConversation(book: book, place: beside, today: store.today, titled: false).id(beside)
                    } else {
                        EmptyNote(title: "Pick a conversation", detail: "It opens here, word for word.", icon: "envelope").frame(maxHeight: .infinity).background(Kit.page)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            MoneyMessages(book: book, today: store.today, on: nil, open: { place = $0 })
        }
    }

    private var streamsList: some View {
        ScrollViewReader { proxy in
            List {
                if !loaded {
                    EmptyView()
                } else if let file = v?["broken"]?.string {
                    Section { ProblemNote(what: "\(s(v ?? .null, "file")) could not be read: \(file)").bareRow() }
                } else if v?["project"]?["id"]?.string == nil {
                    Section { Text("Start a project called Money ideas on the laptop's Projects: every money stream lives there, and this page tells you what to do next.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
                } else if v?["set"]?.bool != true {
                    Section { setUp }
                } else {
                    page(proxy)
                }
            }
            .listStyle(.insetGrouped)
        }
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

    @ViewBuilder private func page(_ proxy: ScrollViewProxy) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                // in line with the words in the picture under it (a row's rounded corner cut the first figure off nearer the edge)
                facts.padding(.horizontal, 16).padding(.top, 4)
                MoneyHero(now: lines("now").map { MoneyMap.Stream($0) }, streams: streams, colours: colours, earned: earned, on: on, brands: brandNames,
                          done: { id in Task { await set(id, [("did", .bool(true))]) } }, talk: talk, pick: { show($0, proxy) })
            }
            .bareRow()
        }
        table
        if let income { MoneyInSection(income: income, wide: wide) }
        weigh
        if let list = brands?["brands"]?.array, !list.isEmpty { BrandsSection(brands: list) }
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

    private var table: some View {
        let rows = MoneyMap.rows(streams, whose)
        let gone = whose == .all ? MoneyMap.gone(streams) : []
        return Section {
            filter
            if wide && !rows.isEmpty { MoneyStreamRow.heading }
            if rows.isEmpty { Text(emptyWords).font(.nx(.callout)).foregroundStyle(Kit.muted) }
            ForEach(rows, id: \.rowKey) { row($0) }
            if !gone.isEmpty {
                Button { withAnimation(still ? nil : Kit.snap) { goneOpen.toggle() } } label: {
                    Text(goneOpen ? "Hide done and cut" : "Show \(gone.count) done or cut").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
                        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("money-gone")
                if goneOpen { ForEach(gone, id: \.rowKey) { row($0) } }
            }
        } header: { SectionTitle(title: "Every stream") }
    }

    private var filterItems: [(MoneyMap.Whose, String)] {
        let words: [MoneyMap.Whose: String] = [.all: "All", .you: "You", .claude: "Claude", .other: "Waiting"]
        return MoneyMap.Whose.allCases.map { ($0, "\(words[$0] ?? "") \(MoneyMap.count(streams, $0))") }
    }

    /// whose move it is: the switch, or a menu where its words don't fit
    private var filter: some View {
        ViewThatFits(in: .horizontal) {
            KitSwitch(items: filterItems, selection: $whose).fixedSize()
            Picker("Whose move it is", selection: $whose) { ForEach(filterItems, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.menu)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Whose move it is")
        .accessibilityIdentifier("money-whose")
    }

    private var emptyWords: String {
        switch whose {
        case .all: return "No streams yet. The morning run adds them from what you put in Money ideas."
        case .you: return "No stream waits on you."
        case .claude: return "Claude has nothing of yours right now."
        case .other: return "You are not waiting for anybody."
        }
    }

    private func row(_ x: MoneyMap.Stream) -> some View {
        MoneyStreamRow(s: x, colour: colours[x.id], brands: brandNames(x.id), states: (v?["states"]?.array ?? []).compactMap(\.string), on: on == x.id, wide: wide,
                       press: { withAnimation(still ? nil : Kit.snap) { on = on == x.id ? nil : x.id } }, talk: { talk(x) },
                       page: { place = .stream(x.id) },
                       set: { args in Task { await set(x.id, args) } })
    }

    /// a mark opens its stream's row, whatever the table is narrowed to
    private func show(_ id: String, _ proxy: ScrollViewProxy) {
        guard let x = streams.first(where: { $0.id == id }) else { return }
        whose = MoneyMap.filter(whose, showing: id, in: streams)
        on = id
        Task {
            // the list has the row once this change is drawn
            try? await Task.sleep(for: .milliseconds(60))
            withAnimation(still ? nil : Kit.spring) { proxy.scrollTo(x.rowKey, anchor: .center) }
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
            book.streams = streams
            problem = nil
        } catch { problem = "Couldn't read the money streams: \(error.localizedDescription)" }
        do {
            book.tried = MoneyTried(try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("moneyTried", [], folder: folder) }.value)
            book.problem = nil
        } catch { book.problem = "Couldn't read what is being tried: \(error.localizedDescription)" }
        // a core built before brands.rs has no `brands`: the section stays away
        brands = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("brands", [], folder: folder) }.value
        // what came in so far is the ventures' own log (MoneyIn.swift)
        income = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("income", [], folder: folder) }.value
        loaded = true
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

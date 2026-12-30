import SwiftUI
import UIKit
import NexusCore

/// The Brain on the iPad and iPhone (ledger-27; the laptop's Brain place, backend brain.rs): what you kept (Keep in the Capture
/// sheet, the laptop's Alt+K, Mail, WhatsApp, Web, Recordings), newest first by day, each with its people and topics; and the
/// people and topics themselves, each page with its notes, its dated Log (what any Claude did about it) and the things linked to
/// it. Read from `brain/` in the data folder as it syncs (Claude on the G14 sorts and links what you keep); Keep opens Capture.
/// The Research library's sources stand among what was kept, under Research and in the find (Dec 22 2026, the laptop's
/// brain/Sources.tsx); nothing is copied, and the library stays its own place. Ideas' Brain tab (IdeasView's switch).
struct BrainView: View {
    @Environment(NexusStore.self) private var store
    @State private var items: [Brain.Item] = []
    @State private var pages: [Brain.Page] = []
    /// the Research library's sources (papers/library.json, backend `papers`), newest first
    @State private var sources: [LibraryPaper] = []
    @State private var loaded = false
    @State private var find = ""
    @State private var show = "kept"
    /// a tag picked over the topics ("Claude research"): only its pages, each saying how old its notes are
    @State private var tag: String?
    @State private var stamp: Date?
    /// Claude's memory topics (claude/memory/): Brain › What Claude knows
    @State private var knows: [ClaudeMemory.Topic] = []
    /// everything linked, shared with the map; the long hub groups shown whole; whether the tidy-up's line is open
    @State private var graph = BrainGraphModel.shared
    @State private var whole: Set<String> = []
    @State private var tidyOpen = false
    /// a kept thing opened from its row's hold menu
    @State private var openedItem: Brain.Item?
    @State private var shownFor = ""
    @Environment(\.pushPage) private var pushPage

    /// the band's clusters (BrainBandView), worked out after the list stands; nil until then
    @State private var clusters: [BrainBand.Cluster]?
    /// the cluster the list is kept to, by its key
    @State private var on: String?
    /// a cluster's own page, opened from the line over the list
    @State private var opened: String?
    /// the kept things were read again: the band is worked out again
    @State private var reads = 0
    @State private var width: CGFloat = 0
    @FocusState private var finding: Bool
    @Environment(\.selectScreen) private var selectScreen

    private var lit: BrainBand.Cluster? { on.flatMap { k in clusters?.first { $0.key == k } } }
    private var wide: Bool { !Device.isPhone && width >= 640 }

    var body: some View {
        List {
            Section {
                BrainBandView(kept: items.count, week: week, clusters: clusters, small: show == "topics" || !find.isEmpty, on: $on, capture: "Capture something", openMap: openMap) {
                    store.capture = .init(workstream: nil, parent: nil, plan: nil)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                if store.snapshot.isDataFolder { WalletBrainRow() }
            }
            Section {
                controls
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                if show != "topics", show != "research", let lit { litRow(lit) }
            }
            if show == "topics" { topicList } else { keptList }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(Device.isPhone ? 14 : 18)
        .textCase(nil)
        .scrollDismissesKeyboard(.immediately)
        .background(GeometryReader { g in
            Color.clear
                .onAppear { width = g.size.width }
                .onChange(of: g.size.width) { _, w in width = w }
        })
        .navigationDestination(item: $openedItem) { x in BrainItemPage(item: x, pages: pages, items: items) }
        .navigationDestination(item: $opened) { n in BrainTopicPage(name: n, pages: pages, items: items) }
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
        .task {
            await load()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                if Self.modified(store.folder) != stamp { await load() }
            }
        }
        .task(id: reads) { await loadBand() }
        .onChange(of: store.toast?.id) { _, _ in Task { await load() } }
        // read when the Linked list opens and when the folder was read again
        .task(id: "\(show)|\(store.snapshot.loadedAt)") {
            let again: Bool = shownFor != show
            shownFor = show
            if show == "topics" { await graph.load(store, again: again) }
        }
    }

    private func openMap() {
        let show: (Screen) -> Void = pushPage ?? { PagePushes.ask($0) }
        show(.brainMap(on ?? ""))
    }

    private var week: Int {
        let since = Days.add(store.today, -6)
        return items.reduce(0) { $0 + ($1.day >= since ? 1 : 0) }
    }

    /// Find and what the list shows, in one row (one under the other on the iPhone and in a narrow window).
    private var controls: some View {
        let row = wide ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 10))
        return row {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Kit.faint)
                TextField(show == "topics" ? "Find a subject, person or topic" : "Find in your Brain", text: $find)
                    .font(.nx(.body))
                    .focused($finding)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("brain.find")
                if !find.isEmpty {
                    Button { find = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Kit.faint).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear")
                    .accessibilityIdentifier("brain.find.clear")
                }
            }
            .padding(.leading, 14)
            .frame(minHeight: 44)
            .background(Kit.paper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { finding = true }
            Picker("Show", selection: $show) {
                Text("Kept").tag("kept")
                // pages kept with the Browser's Read later on the laptop (Dec 12 2026, its Brain filter 'later')
                Text("Read later").tag("later")
                if !sources.isEmpty || show == "research" { Text("Research").tag("research") }
                // the linked Brain: the hubs Nexus makes itself, the map, and the people and topics (the laptop's front page)
                Text("Linked").tag("topics")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: wide ? (sources.isEmpty ? 380 : 460) : .infinity)
            .accessibilityIdentifier("brain.show")
        }
    }

    /// The cluster the list is kept to, its page, and the way back to everything.
    private func litRow(_ c: BrainBand.Cluster) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(c.title).font(.nx(.callout, .semibold)).lineLimit(2)
                Text("\(c.items.count) kept · \(c.count) linked").font(.nx(.footnote)).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain-lit")
            Spacer(minLength: 0)
            Button("Open its page") { openPage(c) }
                .font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent)
                .frame(minHeight: 44)
                .buttonStyle(.borderless)
                .accessibilityIdentifier("brain-lit-open")
            Button { on = nil } label: {
                Image(systemName: "xmark").font(.nx(.footnote, .semibold)).foregroundStyle(.secondary).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Show everything")
            .accessibilityIdentifier("brain-lit-off")
        }
    }

    /// A subject's, project's or person's own page where there is one (the iPad's sidebar), else its Brain page.
    private func openPage(_ c: BrainBand.Cluster) {
        let id = c.key.hasPrefix("ws:") ? String(c.key.dropFirst(3)) : ""
        if let selectScreen, store.workstream(id) != nil { selectScreen(.subject(id)) } else { opened = c.title }
    }

    @ViewBuilder private var keptList: some View {
        let later: Bool = show == "later"
        let only: Set<String>? = lit?.items
        let research: Bool = show == "research"
        let shown: [Brain.Item] = research ? [] : Brain.found(items, find).filter { x in (!later || Self.isLater(x)) && (only?.contains(x.id) ?? true) }
        // a cluster holds kept things only, so its list has no sources
        let papers: [LibraryPaper] = later || (only != nil && !research) ? [] : Brain.sourcesFound(sources, find)
        if research && find.isEmpty { libraryLink }
        if loaded && shown.isEmpty && papers.isEmpty {
            nothing(later: later, research: research)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("brain.none")
                .listRowBackground(Color.clear)
        }
        if find.trimmingCharacters(in: .whitespaces).isEmpty {
            let kept: [String: [Brain.Item]] = Dictionary(grouping: shown, by: \.day)
            let added: [String: [LibraryPaper]] = Dictionary(grouping: papers, by: \.day)
            ForEach(Brain.days(shown, papers), id: \.self) { d in
                Section(dayWord(d)) {
                    ForEach(kept[d] ?? []) { x in itemLink(x) }
                    ForEach(added[d] ?? []) { p in sourceLink(p) }
                }
            }
        } else {
            // finding (Dec 16, his "the search is not good"): the people and topics the words name first, then everything kept that
            // holds every word, best match first (its title, then its topics), as the laptop's Brain find lists them
            let named = research ? [] : Brain.pagesFound(items: items, pages: pages, find)
            if !named.isEmpty && only == nil {
                Section("People and topics") { ForEach(named.prefix(6)) { r in topicLink(r) } }
            }
            if !shown.isEmpty {
                Section("Kept · \(shown.count)") { ForEach(Brain.best(shown, find)) { x in itemLink(x) } }
            }
            if !papers.isEmpty {
                Section("Research library · \(papers.count)") { ForEach(papers) { p in sourceLink(p) } }
            }
        }
    }

    private var libraryLink: some View {
        Section {
            NavigationLink { LibraryView() } label: {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Open the Research library")
                        Text("These are its sources: cite them and sort them by tag there").font(.nx(.caption)).foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: "books.vertical") }
            }
            .accessibilityIdentifier("brain.library")
        }
    }

    /// a source opens its own page in the library: its link, reading status, notes and references
    private func sourceLink(_ p: LibraryPaper) -> some View {
        NavigationLink { PaperPage(paper: p, changed: { loadSources() }) } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "books.vertical").foregroundStyle(Theme.claude).frame(width: 24).padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.title).lineLimit(2)
                    if !p.byline.isEmpty { Text(p.byline).font(.nx(.footnote)).foregroundStyle(.secondary).lineLimit(1) }
                    Text(Brain.sourceLine(p)).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.vertical, 2)
        }
        .accessibilityIdentifier("brain.source." + p.id)
    }

    private func loadSources() {
        let folder = store.folder
        Task { @MainActor in
            let v = try? await Task.detached(priority: .userInitiated, operation: { try SharedBackend.shared.call("papers", folder: folder) }).value
            if let v { sources = (v["papers"]?.array ?? []).map(LibraryPaper.init) }
        }
    }

    private func dayWord(_ d: String) -> String {
        d.isEmpty ? "Earlier" : d == store.today ? "Today" : d == Days.add(store.today, -1) ? "Yesterday" : Days.label(d)
    }

    private func itemLink(_ x: Brain.Item) -> some View {
        NavigationLink { BrainItemPage(item: x, pages: pages, items: items) } label: { BrainRow(item: x, wide: wide) }
            .contextMenu {
                Button { openedItem = x } label: { Label("Open", systemImage: "arrow.up.right.square") }
                    .accessibilityIdentifier("brain-menu-open")
                if let u = x.url, let url = URL(string: u) {
                    Button { UIApplication.shared.open(url) } label: { Label("Open the link", systemImage: "safari") }
                }
                if Self.isLater(x) {
                    Button { BrainItemPage.setPlace(x.id, "Web", undo: true, store: store) } label: { Label("Done reading", systemImage: "checkmark.circle") }
                        .disabled(store.snapshot.readOnlyReason != nil)
                }
            }
    }

    /// A page's row, held.
    @ViewBuilder
    private func pageMenu(_ screen: Screen) -> some View {
        if let pushPage {
            Button { pushPage(screen) } label: { Label("Open", systemImage: "arrow.up.right.square") }
        }
        NewTabItem(screen: screen)
    }

    @ViewBuilder private func nothing(later: Bool, research: Bool) -> some View {
        if research {
            EmptyNote(title: find.isEmpty ? "No sources yet" : "No source holds “\(find)”", icon: "books.vertical")
        } else if !find.isEmpty {
            EmptyNote(title: "Nothing kept holds “\(find)”", icon: "magnifyingglass")
        } else if later {
            EmptyNote(title: "Nothing waits to be read", detail: "Read later in the laptop's Browser keeps a page here.", icon: "bookmark")
        } else if let lit {
            EmptyNote(title: "Nothing kept about \(lit.title) yet", icon: "brain")
        } else {
            EmptyNote(title: "Nothing kept yet", detail: "Keep a note, a link or a photo from the Capture sheet: Claude files it and links it to its people and topics.", icon: "brain")
        }
    }

    @ViewBuilder private var topicList: some View {
        let tags = Brain.tagCounts(pages)
        if !tags.isEmpty {
            Section("Tags") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(tags) { g in
                            Button { tag = tag == g.name ? nil : g.name } label: {
                                Label("\(g.name) \(g.pages)", systemImage: "tag").font(.nx(.footnote, .semibold))
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Capsule().fill(tag == g.name ? Theme.claude.opacity(0.18) : Color.secondary.opacity(0.12)))
                                    .foregroundStyle(tag == g.name ? Theme.claude : .primary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("brain.tag." + g.name)
                        }
                    }
                }
            }
        }
        let every: [Brain.TopicRow] = Brain.topicRows(items: items, pages: pages)
        let rows: [Brain.TopicRow] = every.filter { find.isEmpty || $0.name.localizedCaseInsensitiveContains(find) }
            .filter { r in tag.map { t in r.tags.contains { $0.lowercased() == t.lowercased() } } ?? true }
        if let tag {
            Section("\(tag) · \(rows.count)") { ForEach(rows) { r in topicLink(r) } }
        } else {
            let hubs: [BrainLinks.HubGroup] = foundHubs(besides: every)
            if loaded && rows.isEmpty && hubs.isEmpty {
                Text(find.isEmpty ? "No people or topics yet: Claude links each thing you keep to the people and topics it is about." : "Nothing here is called “\(find)”.")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("brain.none")
            }
            if find.isEmpty { mapRows }
            ForEach(hubs.filter { $0.kind != "person" && $0.kind != "topic" }) { g in hubSection(g) }
            peopleSection(rows.filter { $0.kind == "person" }, hubs.first { $0.kind == "person" }, "People")
            peopleSection(rows.filter { $0.kind != "person" }, hubs.first { $0.kind == "topic" }, "Topics")
            if !knows.isEmpty && find.isEmpty { knowsSection }
        }
    }

    private var knowsSection: some View {
        Section("What Claude knows · \(knows.count)") {
            ForEach(knows) { t in
                NavigationLink { ClaudeMemoryView(only: t.name) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "sparkles").foregroundStyle(Theme.claude).frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.title)
                            Text(t.facts.count == 1 ? "1 fact" : "\(t.facts.count) facts").font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityIdentifier("brain-memory-topic")
            }
        }
    }

    // MARK: the hubs Nexus makes itself (each subject, exam, college, project), and the map

    /// The hub groups that `find` names, the people and topics already in the list (by name or another name) left out.
    private func foundHubs(besides rows: [Brain.TopicRow]) -> [BrainLinks.HubGroup] {
        guard let groups = graph.made?.groups else { return [] }
        var here = Set<String>(rows.map { $0.name.lowercased() })
        for p in pages {
            here.insert(p.name.lowercased())
            for a in p.aliases { here.insert(a.lowercased()) }
        }
        return groups.compactMap { g -> BrainLinks.HubGroup? in
            var out = g
            if g.kind == "person" || g.kind == "topic" { out.rows = out.rows.filter { !here.contains($0.node.title.lowercased()) } }
            if !find.isEmpty { out.rows = out.rows.filter { r in names(r).contains { $0.localizedCaseInsensitiveContains(find) } } }
            return out.rows.isEmpty ? nil : out
        }
    }
    private func names(_ r: BrainLinks.HubRow) -> [String] { [r.node.title, r.title] }

    /// The whole map, then the weekly tidy-up as one quiet line that opens into what it found (the laptop links new things).
    @ViewBuilder private var mapRows: some View {
        if let m = graph.made {
            Section {
                ScreenRow(screen: .brainMap("")) {
                    HStack(spacing: 10) {
                        Image(systemName: "circle.hexagongrid").foregroundStyle(Theme.accent).frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Map")
                            Text("\(BrainLinks.thousands(m.graph.count.hubs)) hubs · \(BrainLinks.thousands(m.graph.count.links)) links")
                                .font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityIdentifier("brain.map.row")
                if let t = graph.tidy, t.count > 0 {
                    DisclosureGroup(isExpanded: $tidyOpen) {
                        ForEach(Array(t.lines.enumerated()), id: \.offset) { _, l in tidyLine(l) }
                        Text("Your laptop links new things as they come.").font(.nx(.caption)).foregroundStyle(.secondary)
                    } label: {
                        Text("\(t.count) to tidy").font(.nx(.footnote)).foregroundStyle(.secondary)
                    }
                    .accessibilityIdentifier("brain.tidy")
                }
            }
        }
    }

    @ViewBuilder private func tidyLine(_ l: BrainLinks.TidyLine) -> some View {
        switch l {
        case .loose(let words, detail: let detail), .orphans(let words, detail: let detail):
            VStack(alignment: .leading, spacing: 2) {
                Text(words).font(.nx(.footnote))
                if !detail.isEmpty { Text(detail).font(.nx(.caption)).foregroundStyle(.secondary) }
            }
        case .twice(let a, let b):
            VStack(alignment: .leading, spacing: 4) {
                Text("Same one twice?").font(.nx(.footnote))
                FlowRow(spacing: 6) {
                    ForEach([a, b]) { n in
                        Button { LinkOpen.open(n, store: store, push: pushPage) } label: {
                            Text(n.title).font(.nx(.footnote)).foregroundStyle(Theme.accent).padding(.trailing, 10).frame(minHeight: 32).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func hubSection(_ g: BrainLinks.HubGroup) -> some View {
        let head: String = g.number.map { "\(g.head) · \($0)" } ?? g.head
        return Section(head) { hubRows(g) }
    }

    @ViewBuilder private func hubRows(_ g: BrainLinks.HubGroup) -> some View {
        let shown: [BrainLinks.HubRow] = g.shown(all: whole.contains(g.kind) || !find.isEmpty)
        ForEach(shown) { r in hubRow(r) }
        if shown.count < g.rows.count {
            Button("Show all \(g.rows.count)") { whole.insert(g.kind) }
                .accessibilityIdentifier("brain.hubs.more." + g.kind)
        }
    }

    private func hubRow(_ r: BrainLinks.HubRow) -> some View {
        ScreenRow(screen: LinkOpen.page(r.node)) {
            HStack(spacing: 10) {
                Image(systemName: LinkLook.icon(r.node.kind)).foregroundStyle(hubColor(r.node)).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.title)
                    if let sub = r.sub { Text(sub).font(.nx(.caption)).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
                if r.count > 0 { Text(BrainLinks.thousands(r.count)).font(.nx(.footnote)).foregroundStyle(.secondary).monospacedDigit() }
            }
        }
        .contextMenu { pageMenu(LinkOpen.page(r.node)) }
        .accessibilityIdentifier("brain.hub." + r.node.title)
    }

    /// a subject in its own colour, as in the sidebar
    private func hubColor(_ n: BrainLinks.Node) -> Color {
        guard n.kind == "subject", let id = n.open?.id, store.workstream(id) != nil else { return Theme.claude }
        return store.color(workstream: id)
    }

    /// People or Topics: those with a page or something kept, then the hubs that have neither.
    @ViewBuilder private func peopleSection(_ rows: [Brain.TopicRow], _ more: BrainLinks.HubGroup?, _ head: String) -> some View {
        let n: Int = rows.count + (more?.rows.count ?? 0)
        if n > 0 {
            Section("\(head) · \(n)") {
                ForEach(rows) { r in topicLink(r) }
                if let more { hubRows(more) }
            }
        }
    }

    private func topicLink(_ r: Brain.TopicRow) -> some View {
        ScreenRow(screen: .brainTopic(r.name)) {
            HStack(spacing: 10) {
                Image(systemName: r.kind == "person" ? "person.crop.circle" : "number").foregroundStyle(Theme.claude).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.name)
                    Text(Self.topicFacts(r)).font(.nx(.caption)).foregroundStyle(.secondary)
                    if !r.updated.isEmpty {
                        Text(Brain.asOf(r.updated, today: store.today)).font(.nx(.caption))
                            .foregroundStyle(Brain.isStale(r.updated, today: store.today) ? Color.orange : .secondary)
                    }
                }
            }
        }
        .contextMenu { pageMenu(.brainTopic(r.name)) }
        .accessibilityIdentifier("brain.topic." + r.name)
    }

    static func topicFacts(_ r: Brain.TopicRow) -> String {
        var f: [String] = []
        f.append(r.items == 1 ? "1 thing kept" : "\(r.items) things kept")
        if !r.last.isEmpty { f.append("last \(Days.label(r.last))") }
        if !r.hasPage { f.append("no page yet") }
        return f.joined(separator: " · ")
    }

    /// kept with the Browser's Read later, still to read
    static func isLater(_ i: Brain.Item) -> Bool { (i.place ?? "").trimmingCharacters(in: .whitespaces).lowercased() == "read later" }

    nonisolated static func modified(_ folder: URL) -> Date? {
        let a = (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(Brain.dir).path))?[.modificationDate] as? Date
        let b = (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(Brain.topicsDir).path))?[.modificationDate] as? Date
        let c = (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("papers/library.json").path))?[.modificationDate] as? Date
        return max(a ?? .distantPast, b ?? .distantPast, c ?? .distantPast)
    }

    /// The list, read off the main thread (a big Brain is thousands of files), and the band's turn when something changed.
    private func load() async {
        let root = store.folder
        if Self.testSeed, !Self.seeded { Self.seeded = true; Self.seed(root) }
        loadSources()
        let at = Self.modified(root)
        let r = await Task.detached(priority: .userInitiated) { Self.read(root) }.value
        if Task.isCancelled { return }
        stamp = at
        knows = r.knows
        pages = r.pages
        if items != r.items || !loaded { items = r.items; reads += 1 }
        loaded = true
    }

    /// Every item in brain/ and every page in brain/topics/ (conflict copies and hidden files left out, as brain.rs does).
    nonisolated private static func read(_ root: URL) -> (items: [Brain.Item], pages: [Brain.Page], knows: [ClaudeMemory.Topic]) {
        let kept = BrainFiles.read(root)
        return (kept.items, kept.pages, ClaudeMemory.topics(in: root))
    }

    /// The band's clusters from the laptop's own graph (`linkGraph`), asked for once the list is on the screen; a graph still being
    /// worked out is asked for again in a moment. No graph: no band, the list is all there.
    private func loadBand() async {
        guard loaded, !items.isEmpty else { return }
        try? await Task.sleep(for: .milliseconds(120))
        let folder = store.folder, its = items, since = Days.add(store.today, -13)
        for _ in 0..<60 {
            if Task.isCancelled { return }
            let r = await Task.detached(priority: .utility) { () -> (clusters: [BrainBand.Cluster], reading: Bool)? in
                guard let v = try? SharedBackend.shared.call("linkGraph", folder: folder) else { return nil }
                let g = BrainBand.Graph(v)
                return (g.nodes.isEmpty ? [] : BrainBand.clusters(g, items: its, since: since), g.reading)
            }.value
            if Task.isCancelled { return }
            if r?.reading != true || r?.clusters.isEmpty == false {
                clusters = r?.clusters ?? []
            }
            if r?.reading != true { return }
            try? await Task.sleep(for: .milliseconds(1500))
        }
        if clusters == nil { clusters = [] }
    }

    // MARK: the UI check's Brain (-NexusTestBrain): three kept things, a page with notes and a Log, a person with no page

    static let testSeed = ProcessInfo.processInfo.arguments.contains("-NexusTestBrain")
    static var seeded = false
    static func seed(_ root: URL) {
        let today = Days.today()
        let files: [(String, String)] = [
            ("brain/\(today) Ms Rao mock covers redox.md", "---\nid: b1\ntitle: \"Ms Rao: the mock covers redox and organic\"\nadded: \"\(today)T09:10\"\nfrom: iPad\nkind: note\ntopics: [Ms Rao, Chemistry]\nsorted: true\n---\n\nShe said the mock on the 12th covers **redox** and organic. Bring the data booklet.\n"),
            ("brain/\(today) A video on entropy.md", "---\nid: b2\ntitle: A video on entropy\nadded: \"\(today)T18:00\"\nfrom: iPhone\nkind: video\nurl: \"https://youtu.be/dQw4w9WgXcQ\"\ntopics: [chem]\n---\n\nWatch before Thursday's class.\n"),
            ("brain/\(Days.add(today, -2)) Bed alarm wake time idea.md", "---\nid: b3\ntitle: Show the bed alarm's wake time on Today\nadded: \"\(Days.add(today, -2))T21:30\"\nfrom: laptop\nkind: note\ntopics: [Bed alarm]\n---\n\nA small line under the day's first block.\n"),
            ("brain/\(today) Equilibrium explained.md", "---\nid: b4\ntitle: Equilibrium explained\nadded: \"\(today)T20:00\"\nfrom: laptop\nkind: link\nurl: \"https://www.chemguide.co.uk/physical/equilibria/lechatelier.html\"\nplace: Read later\n---\n\nKept with Read later in the Browser.\n"),
            ("brain/topics/Chemistry.md", "---\nkind: topic\naliases: [chem]\n---\n\n# Chemistry\n\nFinals paper 1 on the 9th. Weakest: redox.\n\n## Log\n- \(today): Filed the redox class and made 6 cards\n- \(Days.add(today, -1)): Planned two revision blocks\n"),
            ("brain/topics/Browser research.md", "---\nkind: topic\ntags: [Claude research]\nupdated: \(Days.add(today, -20))\n---\n\n# Browser research\n\nEngine: WebView2 (checked \(Days.add(today, -20))).\n\n## Log\n- \(Days.add(today, -20)): Merged four passes into one note\n"),
            // Claude's memory (claude/memory/, claudemem.rs): one topic, as Brain › What Claude knows lists it
            ("claude/memory/MEMORY.md", "# What Claude remembers\n\n- [School](school.md): School\n"),
            // with where each fact came from (Dec 14 2026): the first seen three times, the second from a Claude chat
            ("claude/memory/school.md", "# School\n\n- Takes Chemistry HL and Physics HL (\(Days.add(today, -3)))\n  - mail: [Your IB subjects confirmed](https://mail.google.com/mail/u/0/#all/18c9) (\(Days.add(today, -3)))\n  - recording: Chem class with Rohan Sir (\(Days.add(today, -2)))\n  - told: In the Claude panel (\(today))\n- Likes answers short, with the working shown (\(today))\n  - chat: [Plan my finals week](nexus://claude/c1765100000000) (\(today))\n"),
            ("brain/topics/Money ideas research.md", "---\nkind: topic\ntags: [Claude research, money]\nupdated: \(today)\n---\n\n# Money ideas research\n\nApify tools first (checked \(today)).\n"),
        ]
        for (rel, text) in files { try? FolderAccess.write(root.appendingPathComponent(rel), text) }
        // (the backend may have drawn its graph before these files were there: the band had none of their clusters)
        SharedBackend.shared.changed(files.map { $0.0 })
    }
}

/// One kept thing in a list: its kind, title, the start of its words, its people and topics.
struct BrainRow: View {
    let item: Brain.Item
    /// the iPad's full width: its topics and time at the row's end
    var wide = false
    var body: some View {
        HStack(alignment: wide ? .center : .top, spacing: 12) {
            Image(systemName: BrainItemPage.icon(item.kind)).foregroundStyle(Kit.muted)
                .frame(width: 40, height: 40)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.nx(.body, .medium)).lineLimit(2)
                if !item.excerpt.isEmpty { Text(BlockFacts.plainText(item.excerpt)).font(.nx(.footnote)).foregroundStyle(.secondary).lineLimit(wide ? 1 : 2) }
                if !wide && !item.topics.isEmpty { Text(item.topics.joined(separator: " · ")).font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted) }
            }
            if wide {
                Spacer(minLength: 16)
                ForEach(item.topics.prefix(2), id: \.self) { t in
                    Text(BrainBand.short(t)).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                Text(item.added.count >= 16 ? String(item.added.dropFirst(11).prefix(5)) : "").font(.nx(.footnote)).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .padding(.vertical, 2)
    }
}

/// A kept thing in full: when and where from, the photo, the words, the link, and its people and topics (each opens its page).
struct BrainItemPage: View {
    @Environment(NexusStore.self) private var store
    let item: Brain.Item
    let pages: [Brain.Page]
    let items: [Brain.Item]
    @State private var doneReading = false

    /// Done reading (and its Undo): the item's place through the laptop's backend (`brainSet`), never deleted
    private func setPlace(_ place: String, undo: Bool) {
        Self.setPlace(item.id, place, undo: undo, store: store) { doneReading = $0 != "Read later" }
    }

    /// `placed` is told where it goes, now and when Undo is pressed.
    static func setPlace(_ id: String, _ place: String, undo: Bool, store: NexusStore, placed: @escaping (String) -> Void = { _ in }) {
        let folder = store.folder
        placed(place)
        Task {
            _ = try? await Task.detached(priority: .userInitiated, operation: { try SharedBackend.shared.call("brainSet", [("id", .string(id)), ("place", .string(place))], folder: folder) }).value
            if undo {
                store.toast = .init(message: "Done reading: it's under Web in your Brain", action: .init(label: "Undo", testId: "brain.undo", run: { setPlace(id, "Read later", undo: false, store: store, placed: placed) }))
            } else {
                store.toast = .init(message: "Back in Read later")
            }
        }
    }

    static func icon(_ kind: String) -> String {
        switch kind {
        case "link": return "link"
        case "photo": return "photo"
        case "voice": return "waveform"
        case "video": return "play.rectangle"
        default: return "note.text"
        }
    }

    var body: some View {
        List {
            Section {
                Text(item.title).font(.nx(.title3, .semibold)).accessibilityIdentifier("brain.item.title")
                Text(facts).font(.nx(.caption)).foregroundStyle(.secondary)
            }
            if let f = item.file, let img = UIImage(contentsOfFile: store.folder.appendingPathComponent(f).path) {
                Section { Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 360).clipShape(RoundedRectangle(cornerRadius: 10)) }
            }
            if !words.isEmpty {
                Section { Text(written: words).textSelection(.enabled) }
            }
            if let u = item.url, let url = URL(string: u) {
                Section { Link(destination: url) { Label(u, systemImage: "arrow.up.right.square").lineLimit(1) } }
            }
            if BrainView.isLater(item) && !doneReading {
                Section {
                    Button { setPlace("Web", undo: true) } label: { Label("Done reading", systemImage: "checkmark.circle") }
                        .accessibilityIdentifier("brain.done-reading")
                } footer: { Text("It stays in your Brain, filed under Web.") }
            }
            if !item.topics.isEmpty {
                Section("People and topics") {
                    ForEach(item.topics, id: \.self) { t in
                        NavigationLink(Brain.canonical(t, pages: pages)) { BrainTopicPage(name: t, pages: pages, items: items) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Kept")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// the words without the photo line the laptop puts on top (the photo shows above)
    private var words: String {
        item.body.split(separator: "\n", omittingEmptySubsequences: false).filter { !$0.hasPrefix("![](") }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var facts: String {
        var f: [String] = []
        if !item.day.isEmpty {
            var when: String = Days.label(item.day)
            if item.added.count >= 16 { when += " " + String(item.added.dropFirst(11).prefix(5)) }
            f.append(when)
        }
        if !item.from.isEmpty { f.append("from \(item.from)") }
        f.append(item.kind)
        if let p = item.place { f.append("in \(p)") }
        return f.joined(separator: " · ")
    }
}

/// A person or topic: its own notes, its Log (newest first: what any Claude did about it), and what is kept about it.
struct BrainTopicPage: View {
    @Environment(NexusStore.self) private var store
    let name: String
    let pages: [Brain.Page]
    let items: [Brain.Item]
    @State private var links = LinksLoader()

    var body: some View {
        let found = Brain.page(name, items: items, pages: pages)
        let p: Brain.Page = found.page
        let linked: [Brain.Item] = found.items
        if p.kind == "person" { person(p, linked) } else { topic(p, linked) }
    }

    /// A person: where things stand, then the one timeline (Dec 23 2026, the laptop's Person.tsx), as on their People page.
    private func person(_ p: Brain.Page, _ linked: [Brain.Item]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !p.aliases.isEmpty { Text("Also called " + p.aliases.joined(separator: ", ")).font(.nx(.footnote)).foregroundStyle(.secondary) }
                if !p.tags.isEmpty { Label(p.tags.joined(separator: ", "), systemImage: "tag").font(.nx(.footnote)).foregroundStyle(.secondary).accessibilityIdentifier("brain.page.tags") }
                if !p.updated.isEmpty { asOf(p) }
                PersonOverview(name: p.name, aliases: p.aliases, kept: linked) { EmptyView() }
            }
            .padding(Device.isPhone ? 16 : 28)
            .padding(.bottom, 60)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Kit.page)
        .navigationTitle(p.name)
    }

    private func asOf(_ p: Brain.Page) -> some View {
        Text("Notes " + Brain.asOf(p.updated, today: store.today)).font(.nx(.footnote))
            .foregroundStyle(Brain.isStale(p.updated, today: store.today) ? Color.orange : .secondary)
            .accessibilityIdentifier("brain.page.asof")
    }

    private func topic(_ p: Brain.Page, _ linked: [Brain.Item]) -> some View {
        List {
            Section {
                Label("Topic", systemImage: "number").foregroundStyle(Theme.claude)
                if !p.aliases.isEmpty { Text("Also called " + p.aliases.joined(separator: ", ")).font(.nx(.footnote)).foregroundStyle(.secondary) }
                if !p.tags.isEmpty { Label(p.tags.joined(separator: ", "), systemImage: "tag").font(.nx(.footnote)).foregroundStyle(.secondary).accessibilityIdentifier("brain.page.tags") }
                if !p.updated.isEmpty { asOf(p) }
                if !p.notes.isEmpty { Text(written: p.notes).accessibilityIdentifier("brain.page.notes") }
                if !p.hasPage { Text("No page yet: Claude makes one the first time it writes about \(p.name).").font(.nx(.footnote)).foregroundStyle(.secondary) }
            }
            if !p.log.isEmpty {
                Section("Log") {
                    ForEach(p.log) { l in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(l.day.isEmpty ? "" : Days.label(l.day)).font(.nx(.caption)).foregroundStyle(.secondary).frame(width: 84, alignment: .leading)
                            Text(written: l.text)
                        }
                    }
                }
            }
            if links.ring?.worthDrawing == true { Section { LinkRingMap(from: links) } }
            if !links.groups(skip: []).isEmpty {
                Section("Linked in Nexus") { LinkedRows(compact: false, title: nil, from: links).padding(.vertical, 4) }
            }
            Section(linked.count == 1 ? "1 thing kept" : "\(linked.count) things kept") {
                ForEach(linked) { x in
                    NavigationLink { BrainItemPage(item: x, pages: pages, items: items) } label: { BrainRow(item: x) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(p.name)
        .task(id: "\(name)|\(links.round)") {
            await links.load([("name", .string(p.name))], folder: store.folder, map: true)
        }
    }
}

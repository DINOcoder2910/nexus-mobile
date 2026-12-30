import SwiftUI
import UIKit
import NexusCore

/// The Brain on the iPad and iPhone (the laptop's Brain place, desktop/src/brain/Brain.tsx, backend brain.rs; redrawn Dec 28 2026): put
/// something in, find it again, see what it belongs to. Roadmap's Brain tab (IdeasView's switch).
///
/// A wide iPad has two halves (Panes, `.halves`): the Keep box and what was kept, by when, at the left; the live map (BrainMap.swift), or
/// the same as a list (BrainSideList), at the right. A person, topic or hub picked anywhere turns the left half into its page while the
/// map moves to it; Everything, or Esc, goes back. A narrow iPad and the iPhone have the kept things alone: the map and the list open
/// from the bar as pages, and a topic is a page.
///
/// Read from `brain/` in the data folder as it syncs (Claude on the G14 sorts and links what is kept); Keep opens Capture. The Research
/// library's sources stand among what was kept, and nothing is copied. Cards, the same
/// things in the one table by their tags, is a page of its own (Sources/Cards/CardLibraryPage.swift).
struct BrainView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.space) private var space
    @Environment(\.pushPage) private var pushPage
    @State private var shelf = BrainShelfList()
    @State private var names = BrainNames()
    /// the Research library's sources (papers/library.json, backend `papers`), newest first
    @State private var sources: [LibraryPaper] = []
    @State private var loaded = false
    @State private var stamp: Date?
    /// the kept things were read again: so is the graph
    @State private var reads = 0
    @State private var find = ""
    @State private var show = Show.all
    /// the iPhone's Find stands under the bar
    @State private var findOpen = false
    @State private var tidyOpen = false
    @State private var graph = BrainGraphModel.shared
    /// the person, topic or hub whose page the left half shows (.brainTopic or .brainHub)
    @State private var picked: Screen?
    @State private var side = "map"
    /// the map waits until the list stands
    @State private var mapReady = false
    @State private var panes = PanesState()
    @State private var leftWidth: CGFloat = 0
    @FocusState private var finding: Bool

    private enum Show: String { case all, unsorted, later, research }

    private var items: [Brain.Item] { shelf.items }
    private var pages: [Brain.Page] { shelf.pages }
    /// the kept things have the page to themselves
    private var alone: Bool { Device.isPhone || across == .compact || panes.restHidden }
    /// the iPhone's own way (PhonePage): Find, the map and ⋯ in the bar, one line to keep something, and the days as folds
    private var phone: Bool { Device.isPhone && across == .compact }
    private var searching: Bool { !find.trimmingCharacters(in: .whitespaces).isEmpty }
    private var unsorted: Int { items.reduce(0) { $0 + ($1.isSorted ? 0 : 1) } }

    var body: some View {
        VStack(spacing: 0) {
            if phone {
                if findOpen { PhoneFindField(prompt: "Find in your Brain", id: "brain.find", open: $findOpen, text: $find) }
            } else {
                bar
            }
            Kit.line.frame(height: 1).accessibilityHidden(true)
            Panes(picked: .constant(String?.none), state: $panes, shape: .halves) {
                left
            } side: { _ in
                EmptyView()
            } rest: {
                right
            } left: {
                EmptyView()
            }
        }
        .background(Kit.page)
        .toolbar {
            if phone {
                ToolbarItem(placement: .topBarTrailing) {
                    PhoneFindButton(name: "Find in your Brain", id: "brain-open-find", open: $findOpen, text: $find)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { push(.brainMap("")) } label: { Image(systemName: "circle.hexagongrid") }
                        .accessibilityLabel("Map").accessibilityIdentifier("brain-open-map")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu { moreRows } label: { Image(systemName: "ellipsis") }
                        .accessibilityLabel("More").accessibilityIdentifier("brain.more")
                }
            }
        }
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
        .task {
            await load()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                if Self.modified(store.folder) != stamp { await load() }
            }
        }
        // the graph once the list is on the screen, and again when what was kept or the folder was read again
        .task(id: "\(reads)|\(store.snapshot.loadedAt)") {
            guard loaded else { return }
            try? await Task.sleep(for: .milliseconds(120))
            if Task.isCancelled { return }
            mapReady = true
            await graph.load(store, again: true)
        }
        .onChange(of: store.toast?.id) { _, _ in Task { await load() } }
    }

    // MARK: going somewhere

    private var push: (Screen) -> Void { pushPage ?? { PagePushes.ask($0) } }

    /// A person's, topic's or hub's page turns the left half; everything else is a page as ever.
    private func aim(_ s: Screen) {
        switch s {
        case .brainTopic where !alone: turn(s)
        case .brainHub(let key) where !alone:
            // (a class with things kept under its name has one page: its notes, what was kept and its links)
            let title: String? = graph.made?.read.index(of: key).flatMap { graph.made?.read.nodes[$0].t }
            if let title, key.hasPrefix("ws:") || key.hasPrefix("person:"), hasPage(title) { turn(.brainTopic(title)) } else { turn(s) }
        default: push(s)
        }
    }

    private func turn(_ s: Screen) {
        find = ""
        finding = false
        picked = s
    }

    private func hasPage(_ name: String) -> Bool {
        let found = Brain.page(name, items: items, pages: pages)
        return found.page.hasPage || !found.items.isEmpty
    }

    /// what the map stands on
    private var at: BrainAt {
        switch picked {
        case .brainTopic(let name): return .name(Brain.canonical(name, pages: pages))
        case .brainHub(let key): return .key(key)
        default: return .all
        }
    }

    // MARK: the bar

    private var bar: some View {
        HStack(spacing: 12) {
            if !Device.isPhone { filter.frame(width: 270) }
            Spacer(minLength: 0)
            findBox.frame(maxWidth: Device.isPhone ? .infinity : 340)
            barButton("square.stack", "Cards", "brain-cards") { push(.cards(.all)) }
            if alone {
                barButton("circle.hexagongrid", "Map", "brain-open-map") { push(.brainMap("")) }
                barButton("list.bullet.indent", "People and topics", "brain-open-list") { push(.brainList) }
            }
            more
        }
        .padding(.horizontal, space.colPad)
        .padding(.vertical, 6)
    }

    private var filter: some View {
        Picker("Show", selection: $show) {
            Text("Everything").tag(Show.all)
            Text(unsorted > 0 ? "Not sorted \(unsorted)" : "Not sorted").tag(Show.unsorted)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("brain.show")
    }

    private var findBox: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Kit.faint)
            TextField("Find in your Brain", text: $find)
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
        .padding(.leading, 12)
        .frame(minHeight: 44)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { finding = true }
    }

    private func barButton(_ icon: String, _ name: String, _ id: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: icon).font(.nx(.body)).foregroundStyle(Kit.ink).frame(width: 40, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityLabel(name)
        .accessibilityIdentifier(id)
    }

    /// The iPhone's one line over the list: keep something, and which of the kept things are listed.
    private var keepLine: some View {
        HStack(spacing: 8) {
            Button { store.capture = .init(workstream: nil, parent: nil, plan: nil) } label: {
                HStack(spacing: 10) {
                    Image(systemName: "plus").foregroundStyle(Theme.accent)
                    Text("Keep anything").foregroundStyle(Kit.muted).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: max(44, space.row)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Keep something")
            .accessibilityIdentifier("brain.keep")
            Menu {
                Picker("Show", selection: $show) {
                    Text("Everything").tag(Show.all)
                    Text(unsorted > 0 ? "Not sorted \(unsorted)" : "Not sorted").tag(Show.unsorted)
                    Text("Read later").tag(Show.later)
                    Text("Research").tag(Show.research)
                }
            } label: {
                HStack(spacing: 5) {
                    Text(showWords).foregroundStyle(Kit.ink).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(Kit.muted)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Show, \(showWords)")
            .accessibilityIdentifier("brain.show")
        }
        .font(.nx(.subheadline))
        .overlay(alignment: .bottom) { Kit.line.frame(height: 1).accessibilityHidden(true) }
    }
    private var showWords: String {
        switch show {
        case .all: return "Everything"
        case .unsorted: return "Not sorted"
        case .later: return "Read later"
        case .research: return "Research"
        }
    }

    @ViewBuilder private var moreRows: some View {
        if phone {
            Button { push(.cards(.all)) } label: { Label("Cards", systemImage: "square.stack") }.accessibilityIdentifier("brain-cards")
            Button { push(.brainList) } label: { Label("People and topics", systemImage: "list.bullet.indent") }.accessibilityIdentifier("brain-open-list")
        }
        Group {
            // pages kept with the Browser's Read later on the laptop (Dec 12 2026, its Brain filter 'later')
            Button { look(.later) } label: { Label("Read later", systemImage: show == .later ? "checkmark" : "bookmark") }
                .accessibilityIdentifier("brain.view.later")
            Button { look(.research) } label: { Label("Research", systemImage: show == .research ? "checkmark" : "books.vertical") }
                .accessibilityIdentifier("brain.view.research")
            if let t = graph.tidy, t.count > 0 {
                Divider()
                Button { openTidy() } label: { Label("Tidy up (\(t.count))", systemImage: "checkmark.circle") }.accessibilityIdentifier("brain.tidy.menu")
            }
        }
    }

    private var more: some View {
        Menu {
            moreRows
        } label: {
            Image(systemName: "ellipsis").font(.nx(.body)).foregroundStyle(Kit.ink).frame(width: 40, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("More")
        .accessibilityIdentifier("brain.more")
    }

    private func look(_ s: Show) {
        picked = nil
        show = show == s ? .all : s
    }

    private func openTidy() {
        picked = nil
        find = ""
        tidyOpen = true
    }

    // MARK: the right half

    @ViewBuilder private var right: some View {
        if side == "map" {
            if mapReady {
                BrainMapView(at: at, fresh: fresh, pick: { aim(LinkOpen.page($0)) }, fullScreen: { push(.brainMap($0)) }) { choice }
            } else {
                BrainNight().overlay(alignment: .topTrailing) { choice.padding(12).environment(\.colorScheme, .dark) }
            }
        } else {
            VStack(spacing: 0) {
                HStack { Spacer(minLength: 0); choice }.padding(12)
                BrainSideList(shelf: shelf, loaded: loaded).environment(\.pushPage, aim)
            }
        }
    }

    private var choice: some View {
        Picker("Map or list", selection: $side) {
            Text("Map").tag("map")
            Text("List").tag("list")
        }
        .pickerStyle(.segmented)
        .frame(width: 130)
        .frame(minHeight: 44)
        .accessibilityIdentifier("brain.side")
    }

    /// what he kept in the last two weeks is lit on the map
    private var fresh: Set<String> {
        let since = Days.add(store.today, -13)
        return Set(items.lazy.filter { $0.day >= since }.map { "file:" + $0.path })
    }

    // MARK: the left half

    private var left: some View {
        ZStack {
            // (kept while a page is open, so going back is at once and where he was)
            home
                .opacity(picked == nil && !searching ? 1 : 0)
                .allowsHitTesting(picked == nil && !searching)
                .accessibilityHidden(picked != nil || searching)
            if searching {
                results.background(Kit.page)
            } else if let picked {
                VStack(spacing: 0) {
                    back
                    page(picked).id(picked)
                }
                .background(Kit.page)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { leftWidth = $0 }
    }

    private var back: some View {
        HStack {
            Button { picked = nil } label: {
                Label("Everything", systemImage: "chevron.left").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .hoverEffect()
            .accessibilityIdentifier("brain.back")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, space.colPad)
    }

    @ViewBuilder private func page(_ s: Screen) -> some View {
        Group {
            switch s {
            case .brainTopic(let name): BrainTopicPage(name: name, pages: pages, items: items, half: true, openItem: { push(.card($0.id)) })
            case .brainHub(let key): BrainHubPage(key: key, go: aim, half: true)
            default: EmptyView()
            }
        }
        .environment(\.pushPage, aim)
        .accessibilityAction(.escape) { picked = nil }
    }

    private var home: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if phone {
                    keepLine
                } else {
                    if Device.isPhone { filter.padding(.vertical, 10) } else { Color.clear.frame(height: 12) }
                    BrainKeepBox { store.capture = .init(workstream: nil, parent: nil, plan: nil) }
                }
                if store.snapshot.isDataFolder { WalletBrainRow().padding(.top, 6) }
                if tidyOpen, let t = graph.tidy, t.count > 0 { tidyList(t) }
                kept
                if alone { foot.padding(.top, space.partGap) }
            }
            .padding(.horizontal, phone ? phoneEdge : space.colPad)
            .padding(.bottom, PhonePlus.room)
        }
        .scrollDismissesKeyboard(.immediately)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("brain.home")
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !alone { foot.padding(.horizontal, space.colPad).background(Kit.page) }
        }
    }

    /// How much is kept and what there is to tidy, which opens that.
    @ViewBuilder private var foot: some View {
        let asks: Int = graph.tidy?.count ?? 0
        if loaded && (!items.isEmpty || asks > 0) {
            HStack(spacing: 4) {
                Text(items.count == 1 ? "1 thing kept" : "\(BrainLinks.thousands(items.count)) things kept").foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("brain-count")
                if asks > 0 {
                    Text("·").foregroundStyle(Kit.faint).accessibilityHidden(true)
                    Button { openTidy() } label: { Text("\(asks) to tidy").foregroundStyle(Kit.ink).frame(minHeight: 44).contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("brain.tidy")
                }
                Spacer(minLength: 0)
            }
            .font(.nx(.footnote))
            .frame(minHeight: 44)
        }
    }

    // MARK: what was kept

    private func heading(_ words: String) -> some View {
        Text(words).font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted).accessibilityAddTraits(.isHeader)
            .padding(.top, space.partGap).padding(.bottom, 4)
    }

    /// The list by when: Today, Yesterday, This week, then each month; the library's sources on the days they were added.
    @ViewBuilder private var kept: some View {
        let list: [Brain.Item] = Brain.sorted(items.filter(shown))
        let papers: [LibraryPaper] = show == .all || show == .research ? sources : []
        if (show == .later || show == .research) && !phone { viewHead }
        if show == .research { library }
        if loaded && list.isEmpty && papers.isEmpty { nothing }
        let byDay: [String: [Brain.Item]] = Dictionary(grouping: list, by: \.day)
        let added: [String: [LibraryPaper]] = Dictionary(grouping: papers, by: \.day)
        let groups = Brain.byWhen(Brain.days(list, papers), today: store.today)
        let lately = Set(groups.prefix(3).map(\.head))
        ForEach(groups) { g in
            if phone {
                let n: Int = g.days.reduce(0) { $0 + (byDay[$1]?.count ?? 0) + (added[$1]?.count ?? 0) }
                PhoneFold(g.head, page: "brain", id: g.head.lowercased().replacingOccurrences(of: " ", with: "-"), count: "\(n)", startsOpen: lately.contains(g.head)) {
                    under(g.days, byDay, added)
                }
            } else {
                heading(g.head)
                under(g.days, byDay, added)
            }
        }
    }

    private func under(_ days: [String], _ byDay: [String: [Brain.Item]], _ added: [String: [LibraryPaper]]) -> some View {
        ForEach(days, id: \.self) { d in
            ForEach(byDay[d] ?? []) { x in row(x) }
            ForEach(added[d] ?? []) { p in sourceRow(p) }
        }
    }

    private func shown(_ x: Brain.Item) -> Bool {
        switch show {
        case .all: return true
        case .unsorted: return !x.isSorted
        case .later: return Self.isLater(x)
        case .research: return false
        }
    }

    /// which view from the menu is on, and the way back
    private var viewHead: some View {
        HStack {
            Text(show == .later ? "Read later" : "Research").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button("Show everything") { show = .all }
                .font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent).buttonStyle(.plain).frame(minHeight: 44)
                .accessibilityIdentifier("brain.view.off")
        }
        .padding(.top, 8)
    }

    private func row(_ x: Brain.Item) -> some View {
        BrainKeptRow(item: x, end: .topic(names) { aim(.brainTopic($0)) }, wide: leftWidth >= 430) { push(.card(x.id)) }
            .contextMenu {
                Button { push(.card(x.id)) } label: { Label("Open", systemImage: "arrow.up.right.square") }
                    .accessibilityIdentifier("brain-menu-open")
                if let u = x.url, let url = URL(string: u) {
                    Button { UIApplication.shared.open(url) } label: { Label("Open the link", systemImage: "safari") }
                }
                ForEach(x.topics, id: \.self) { t in
                    Button { aim(.brainTopic(names.name(t))) } label: { Label(names.name(t), systemImage: "number") }
                }
                if Self.isLater(x) {
                    Button { BrainItemPage.setPlace(x.id, "Web", undo: true, store: store) } label: { Label("Done reading", systemImage: "checkmark.circle") }
                        .disabled(store.snapshot.readOnlyReason != nil)
                }
            }
    }

    private var library: some View {
        NavigationLink { LibraryView() } label: {
            HStack(spacing: 12) {
                Image(systemName: "books.vertical").foregroundStyle(Kit.muted).frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Open the Research library").font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                    Text("These are its sources: cite them and sort them by tag there").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: space.row2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("brain.library")
    }

    /// a source opens its own page in the library: its link, reading status, notes and references
    private func sourceRow(_ p: LibraryPaper) -> some View {
        NavigationLink { PaperPage(paper: p, changed: { loadSources() }) } label: {
            HStack(spacing: 12) {
                Image(systemName: "books.vertical").font(.nx(.callout)).foregroundStyle(Kit.muted)
                    .frame(width: 40, height: 40).background(Kit.rests, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                    if !p.byline.isEmpty { Text(p.byline).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1) }
                    Text(Brain.sourceLine(p)).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 6)
            .frame(minHeight: space.row2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("brain.source." + p.id)
    }

    @ViewBuilder private var nothing: some View {
        Group {
            switch show {
            case .research: EmptyNote(title: "No sources yet", icon: "books.vertical")
            case .later: EmptyNote(title: "Nothing waits to be read", detail: "Read later in the laptop's Browser keeps a page here.", icon: "bookmark")
            case .unsorted: EmptyNote(title: "Everything is sorted", icon: "checkmark.circle")
            case .all: EmptyNote(title: "Nothing kept yet", detail: "Keep a note, a link or a photo above: Claude files it and links it to its people and topics.", icon: "brain")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("brain.none")
    }

    // MARK: finding

    /// (Dec 16, his "the search is not good") the people, topics and hubs the words name first, then everything kept that holds every
    /// word, best match first, then the library's sources, as the laptop's Brain find lists them
    private var results: some View {
        let list: [Brain.Item] = Brain.best(Brain.found(items, find).filter { show == .research || shown($0) }, find)
        let papers: [LibraryPaper] = show == .all || show == .research ? Brain.sourcesFound(sources, find) : []
        let kept: [Brain.Item] = show == .research ? [] : list
        let named: [Brain.TopicRow] = show == .research ? [] : Array(Brain.pagesFound(items: items, pages: pages, find).prefix(6))
        let hubs: [BrainLinks.HubRow] = show == .research ? [] : foundHubs
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !named.isEmpty || !hubs.isEmpty {
                    heading("People and topics")
                    ForEach(named) { r in
                        nameRow(r.kind == "person" ? "person.crop.circle" : "number", r.name, "brain.topic." + r.name) { aim(.brainTopic(r.name)) }
                    }
                    ForEach(hubs) { r in
                        nameRow(LinkLook.icon(r.node.kind), r.sub.map { "\(r.title) · \($0)" } ?? r.title, "brain.hub." + r.node.title) { aim(LinkOpen.page(r.node)) }
                    }
                }
                if !kept.isEmpty {
                    heading("Kept · \(kept.count)")
                    ForEach(kept) { x in row(x) }
                }
                if !papers.isEmpty {
                    heading("Research library · \(papers.count)")
                    ForEach(papers) { p in sourceRow(p) }
                }
                if named.isEmpty && hubs.isEmpty && kept.isEmpty && papers.isEmpty {
                    EmptyNote(title: "Nothing in your Brain holds “\(find)”", icon: "magnifyingglass")
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("brain.none")
                }
            }
            .padding(.horizontal, space.colPad)
            .padding(.bottom, 80)
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private var foundHubs: [BrainLinks.HubRow] {
        let q = find.trimmingCharacters(in: .whitespaces)
        let groups = shelf.hubs(graph.made?.groups ?? [], besides: Brain.topicRows(items: items, pages: pages))
        let rows = groups.flatMap(\.rows).filter { $0.node.title.localizedCaseInsensitiveContains(q) || $0.title.localizedCaseInsensitiveContains(q) }
        return Array(rows.prefix(6))
    }

    private func nameRow(_ icon: String, _ name: String, _ id: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(Kit.muted).frame(width: 40)
                Text(name).font(.nx(.body)).foregroundStyle(Kit.ink).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(minHeight: max(44, space.row))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    // MARK: the tidy-up

    /// The weekly tidy-up: what it found (the laptop links new things).
    private func tidyList(_ t: BrainLinks.Tidy) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(t.count) to tidy").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button { tidyOpen = false } label: {
                    Image(systemName: "xmark").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                .accessibilityIdentifier("brain.tidy.close")
            }
            ForEach(Array(t.lines.enumerated()), id: \.offset) { _, l in tidyLine(l) }
            Text("Your laptop links new things as they come.").font(.nx(.caption)).foregroundStyle(Kit.muted)
        }
        .padding(.top, space.partGap)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("brain.tidy.list")
    }

    @ViewBuilder private func tidyLine(_ l: BrainLinks.TidyLine) -> some View {
        switch l {
        case .loose(let words, detail: let detail), .orphans(let words, detail: let detail):
            VStack(alignment: .leading, spacing: 2) {
                Text(words).font(.nx(.footnote)).foregroundStyle(Kit.ink)
                if !detail.isEmpty { Text(detail).font(.nx(.caption)).foregroundStyle(Kit.muted) }
            }
        case .twice(let a, let b):
            VStack(alignment: .leading, spacing: 4) {
                Text("Same one twice?").font(.nx(.footnote)).foregroundStyle(Kit.ink)
                FlowRow(spacing: 6) {
                    ForEach([a, b]) { n in
                        Button { LinkOpen.open(n, store: store, push: aim) } label: {
                            Text(n.title).font(.nx(.footnote)).foregroundStyle(Theme.accent).padding(.trailing, 10).frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: reading

    private func loadSources() {
        let folder = store.folder
        Task { @MainActor in
            let v = try? await Task.detached(priority: .userInitiated, operation: { try SharedBackend.shared.call("papers", folder: folder) }).value
            if let v { sources = (v["papers"]?.array ?? []).map(LibraryPaper.init) }
        }
    }

    /// kept with the Browser's Read later, still to read
    static func isLater(_ i: Brain.Item) -> Bool { (i.place ?? "").trimmingCharacters(in: .whitespaces).lowercased() == "read later" }

    nonisolated static func modified(_ folder: URL) -> Date? {
        let a = (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(Brain.dir).path))?[.modificationDate] as? Date
        let b = (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(Brain.topicsDir).path))?[.modificationDate] as? Date
        let c = (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("papers/library.json").path))?[.modificationDate] as? Date
        return max(a ?? .distantPast, b ?? .distantPast, c ?? .distantPast)
    }

    /// The list, read off the main thread (a big Brain is thousands of files), and the graph's turn when something changed.
    private func load() async {
        let root = store.folder
        if Self.testSeed, !Self.seeded { Self.seeded = true; Self.seed(root) }
        loadSources()
        let at = Self.modified(root)
        // (every item in brain/ and every page in brain/topics/, conflict copies and hidden files left out, as brain.rs does)
        let r = await Task.detached(priority: .userInitiated) { () -> BrainShelfList in
            let kept = BrainFiles.read(root)
            return BrainShelfList(items: kept.items, pages: kept.pages, knows: ClaudeMemory.topics(in: root))
        }.value
        if Task.isCancelled { return }
        stamp = at
        let changed: Bool = !loaded || shelf.items != r.items || shelf.pages != r.pages
        shelf = r
        names = BrainNames(r.pages, store)
        loaded = true
        if changed { reads += 1 }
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
            // an older one, under its month
            ("brain/\(Days.add(today, -45)) How a stage lift works.md", "---\nid: b5\ntitle: How a stage lift works\nadded: \"\(Days.add(today, -45))T16:20\"\nfrom: iPad\nkind: note\ntopics: [Robotics]\nsorted: true\n---\n\nTwo screws, one motor and a belt between them.\n"),
            ("brain/topics/Chemistry.md", "---\nkind: topic\naliases: [chem]\n---\n\n# Chemistry\n\nFinals paper 1 on the 9th. Weakest: redox.\n\n## Log\n- \(today): Filed the redox class and made 6 cards\n- \(Days.add(today, -1)): Planned two revision blocks\n"),
            ("brain/topics/Browser research.md", "---\nkind: topic\ntags: [Claude research]\nupdated: \(Days.add(today, -20))\n---\n\n# Browser research\n\nEngine: WebView2 (checked \(Days.add(today, -20))).\n\n## Log\n- \(Days.add(today, -20)): Merged four passes into one note\n"),
            // Claude's memory (claude/memory/, claudemem.rs): one topic, as Brain › What Claude knows lists it
            ("claude/memory/MEMORY.md", "# What Claude remembers\n\n- [School](school.md): School\n"),
            // with where each fact came from (Dec 14 2026): the first seen three times, the second from a Claude chat
            ("claude/memory/school.md", "# School\n\n- Takes Chemistry HL and Physics HL (\(Days.add(today, -3)))\n  - mail: [Your IB subjects confirmed](https://mail.google.com/mail/u/0/#all/18c9) (\(Days.add(today, -3)))\n  - recording: Chem class with Rohan Sir (\(Days.add(today, -2)))\n  - told: In the Claude panel (\(today))\n- Likes answers short, with the working shown (\(today))\n  - chat: [Plan my finals week](nexus://claude/c1765100000000) (\(today))\n"),
            ("brain/topics/Money ideas research.md", "---\nkind: topic\ntags: [Claude research, money]\nupdated: \(today)\n---\n\n# Money ideas research\n\nApify tools first (checked \(today)).\n"),
        ]
        for (rel, text) in files { try? FolderAccess.write(root.appendingPathComponent(rel), text) }
        // (the backend may have drawn its graph before these files were there: the map had none of them)
        SharedBackend.shared.changed(files.map { $0.0 })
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
        .phoneName("Kept", taken: 60)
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

/// A person or topic: what to remember, what happened (its Log, newest first: what any Claude did about it), what is kept about it and
/// what it goes with. A page of its own, or the Brain's left half (`half`), where `openItem` opens a kept thing.
struct BrainTopicPage: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    @Environment(\.space) private var space
    let name: String
    let pages: [Brain.Page]
    let items: [Brain.Item]
    var half = false
    var openItem: ((Brain.Item) -> Void)?
    @State private var links = LinksLoader()
    @Environment(\.horizontalSizeClass) private var across
    private var phone: Bool { Device.isPhone && across == .compact && !half }

    var body: some View {
        let found = Brain.page(name, items: items, pages: pages)
        let page = ScrollView {
            LazyVStack(alignment: .leading, spacing: phone ? 0 : space.partGap) {
                head(found.page, found.items).padding(.bottom, phone ? 8 : 0)
                if found.page.kind == "person" {
                    // where things stand, then the one timeline (Dec 23 2026, the laptop's Person.tsx), as on their People page
                    PersonOverview(name: found.page.name, aliases: found.page.aliases, kept: found.items) { EmptyView() }
                } else {
                    topic(found.page, found.items)
                }
            }
            .padding(.horizontal, phone ? phoneEdge : half || Device.isPhone ? space.colPad : 28)
            .padding(.top, half || phone ? 0 : 16)
            .padding(.bottom, 80)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: half ? .leading : .center)
        }
        .background(Kit.page)
        .task(id: "\(name)|\(links.round)") {
            if found.page.kind != "person" { await links.load([("name", .string(found.page.name))], folder: store.folder, map: !half) }
        }
        if half { page } else {
            page.navigationTitle(found.page.name).navigationBarTitleDisplayMode(.inline)
                .phoneName(found.page.name, dot: BrainNames(pages, store).color(found.page.name), wordsId: "brain.page.title", taken: 60)
        }
    }

    private func head(_ p: Brain.Page, _ kept: [Brain.Item]) -> some View {
        let names = BrainNames(pages, store)
        return VStack(alignment: .leading, spacing: 6) {
            if !phone { HStack(spacing: 10) {
                Circle().fill(names.color(p.name)).frame(width: 10, height: 10).accessibilityHidden(true)
                Text(p.name).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("brain.page.title")
            } }
            Text(Brain.keptLine(kept, today: store.today)).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("brain.page.count")
            if !p.aliases.isEmpty { Text("Also called " + p.aliases.joined(separator: ", ")).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            if !p.tags.isEmpty {
                Label(p.tags.joined(separator: ", "), systemImage: "tag").font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("brain.page.tags")
            }
            if p.kind == "person", !p.updated.isEmpty { asOf(p) }
            if let w = names.classes[p.name.lowercased()], let pushPage {
                Button { pushPage(.subject(w.id)) } label: { Label("Open the class", systemImage: "folder") }
                    .softButton().accessibilityIdentifier("brain.page.class").padding(.top, 6)
            }
        }
    }

    private func asOf(_ p: Brain.Page) -> some View {
        Text(Brain.asOf(p.updated, today: store.today)).font(.nx(.footnote))
            .foregroundStyle(Brain.isStale(p.updated, today: store.today) ? Theme.dynamic(Tok.warn) : Kit.muted)
            .accessibilityIdentifier("brain.page.asof")
    }

    private func part<C: View>(_ name: String, count: Int? = nil, @ViewBuilder _ content: @escaping () -> C) -> some View {
        VStack(alignment: .leading, spacing: phone ? 0 : 8) {
            PagePart(name, page: "brain-topic", id: name.lowercased().replacingOccurrences(of: " ", with: "-"), count: count.map(String.init), startsOpen: true, gap: 8) {
                Text(name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
            } content: {
                content()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func topic(_ p: Brain.Page, _ linked: [Brain.Item]) -> some View {
        if !p.notes.isEmpty || !p.updated.isEmpty || !p.hasPage {
            part("Remember") {
                if !p.updated.isEmpty { asOf(p) }
                if !p.notes.isEmpty { Text(written: p.notes).font(.nx(.body)).foregroundStyle(Kit.ink).textSelection(.enabled).accessibilityIdentifier("brain.page.notes") }
                if !p.hasPage {
                    Text("No page yet: Claude makes one the first time it writes about \(p.name).").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
            }
        }
        if !p.log.isEmpty {
            part("What happened", count: p.log.count) {
                ForEach(Array(p.log.enumerated()), id: \.offset) { _, l in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(l.day == store.today ? "Today" : l.day.isEmpty ? "" : Days.label(l.day)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                            .frame(width: 84, alignment: .leading)
                        Text(written: l.text).font(.nx(.callout)).foregroundStyle(Kit.ink)
                    }
                    .frame(minHeight: 28)
                }
            }
        }
        if !linked.isEmpty {
            part("Kept here", count: linked.count) {
                VStack(spacing: 0) {
                    ForEach(linked) { x in
                        BrainKeptRow(item: x, end: .when(today: store.today), wide: true, page: openItem == nil ? CardPage(id: x.id, go: pushPage ?? { PagePushes.ask($0) }) : nil) { openItem?(x) }
                    }
                }
            }
        }
        goesWith
    }

    @ViewBuilder private var goesWith: some View {
        if !links.groups(skip: []).isEmpty {
            part("Goes with") {
                // (the big map stands beside the half)
                if !half, links.ring?.worthDrawing == true { LinkRingMap(from: links, height: phone ? 210 : 300) }
                LinkedRows(compact: false, title: nil, from: links)
            }
        }
    }
}

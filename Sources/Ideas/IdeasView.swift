import SwiftUI
import NexusCore

/// The Roadmap (the sidebar's Roadmap, a tile on the iPhone's Go): everything he asked for, every bug and idea, and where each stands
/// (nexus docs/guide.md, the laptop's desktop/src/claude/roadmap; redrawn Dec 28 2026). Four tabs: the asks, the daily run's Suggestions,
/// the Brain (BrainView) and the Map of Nexus (AtlasView).
///
/// The asks are one framed table (DataTable, page "roadmap", the laptop's views and columns): a line to ask for something, then quiet
/// groups of one-line rows (RoadmapRow.swift). What he picks is beside them, or the iPhone's page (RoadmapPicked); with nothing picked,
/// where his asks stand (RoadmapSide.swift). Views, filter, order and groups open from View; what is pressed less is under ⋯.
struct IdeasView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.space) private var space
    @State private var model = IdeasModel()
    @State private var memo = RoadmapPageMemo()
    @State private var drafts = RoadmapDrafts()
    @State private var table = TableState.of("roadmap")
    @State private var tab = "ideas"
    @State private var picked: String?
    @State private var panes = PanesState()
    /// the row the list has to scroll to
    @State private var goTo: String?
    @State private var adding = false
    @State private var renaming: Idea?
    @State private var newTitle = ""
    @State private var sheet: Sheet?
    @State private var room: RoadmapRowLine.Room = Device.isPhone ? .two : .area
    @State private var width: CGFloat = 0

    private enum Sheet: String, Identifiable { case tidy, status, new; var id: String { rawValue } }
    private var slim: Bool { Device.isPhone || across == .compact }

    var body: some View {
        let page = memo.page(model.items)
        Group {
            switch tab {
            case "suggest": SuggestionsPage(model: model)
            case "brain": BrainView()
            case "atlas": AtlasView(model: model)
            default: asks(page)
            }
        }
        // the iPhone has the tabs across the width under the bar: all four seen, as the Brain is only here
        .safeAreaInset(edge: .top, spacing: 0) {
            if slim { tabs.padding(.horizontal, space.colPad).padding(.vertical, 8).background(Kit.page) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .navigationTitle("Roadmap")
        .phoneName("Roadmap", taken: tab == "brain" ? 166 : 112)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { bar(page) }
        .sheet(item: $sheet) { s in
            switch s {
            case .tidy: NavigationStack { TidyView(list: "ideas") { model.load() } }
            case .status: RoadmapStatus(items: model.items) { id in leaving { show(id, pick: true) } }
            case .new: NavigationStack { WhatsNewView(closes: true) }.onDisappear { WhatsNew.shared.seen() }
            }
        }
        .task {
            if WindowRouter.shared.focusIdeas { WindowRouter.shared.focusIdeas = false; tab = "ideas"; adding = true }
            model.attach(store)
            model.autoSort()
            var n = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                model.reloadIfChanged()
                n += 1; if n % 30 == 0 { model.autoSort() } // (each minute: ten quiet minutes after the last idea, the batch goes)
            }
        }
        .onChange(of: store.toast?.id) { _, _ in model.reloadIfChanged() }
        .onChange(of: model.loaded) { _, _ in takeFocus() }
        .onChange(of: store.ideaFocus) { _, _ in takeFocus() }
        .onAppear { takeFocus() }
        // (removed, or found to be the same as another: nothing to stand beside the list any more)
        .onChange(of: model.items) { _, _ in if let picked, !memo.page(model.items).rows.contains(where: { $0.id == picked }) { self.picked = nil } }
        .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Title", text: $newTitle)
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Rename") { if let r = renaming { model.rename(r, newTitle) }; renaming = nil }
        }
    }

    // MARK: the bar

    private var tabs: some View {
        Picker("Show", selection: $tab) {
            ForEach(Self.tabNames, id: \.0) { Text($0.1).tag($0.0) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("ideas.tabs")
    }

    /// where the four don't fit (upright, or half the screen): the open one, with the others in its menu
    private var tabMenu: some View {
        Menu {
            Picker("Show", selection: $tab) { ForEach(Self.tabNames, id: \.0) { Text($0.1).tag($0.0) } }
        } label: {
            HStack(spacing: 5) {
                Text(Self.tabNames.first { $0.0 == tab }?.1 ?? "Asks").font(.nx(.headline, .semibold))
                Image(systemName: "chevron.down").font(.nx(.caption2, .semibold))
            }
            .foregroundStyle(Kit.ink)
        }
        .accessibilityIdentifier("ideas.tabs")
    }
    private static let tabNames = [("ideas", "Asks"), ("suggest", "Suggestions"), ("brain", "Brain"), ("atlas", "Map")]

    @ToolbarContentBuilder private func bar(_ page: RoadmapPage) -> some ToolbarContent {
        if !slim {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 14) {
                    // (beside the open sidebar the tabs, Find and View need all of it; the sidebar says where he is)
                    if width >= 1000 { Text("Roadmap").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink) }
                    if width >= 760 { tabs.frame(width: 360) } else { tabMenu }
                }
            }
        }
        if tab == "ideas" {
            ToolbarItem(placement: .topBarTrailing) { TableViewButton(spec: spec(page), rows: page.rows, slim: slim) }
            ToolbarItem(placement: .topBarTrailing) { more(page) }
        }
    }

    private func more(_ page: RoadmapPage) -> some View {
        Menu {
            if page.new > 0 {
                Button { model.sort() } label: { Label("Sort now: \(page.new) new", systemImage: "arrow.up.arrow.down") }
                    .disabled(model.sorting || model.error != nil)
                    .accessibilityIdentifier("ideas.sort")
            }
            // (in the bar it was a second sparkle beside Claude's own, with no room for its name)
            Button { sheet = .tidy } label: { Label("Tidy up", systemImage: "sparkles") }.accessibilityIdentifier("ideas-tidy")
            Button { sheet = .status } label: { Label("Project status", systemImage: "list.bullet.rectangle") }.accessibilityIdentifier("roadmap.status")
            Button { sheet = .new } label: { Label("What's new in each update", systemImage: "gift") }.accessibilityIdentifier("roadmap-whats-new")
        } label: { Image(systemName: "ellipsis") }
            .accessibilityLabel("More")
            .accessibilityIdentifier("ideas.more")
    }

    // MARK: the asks

    private func asks(_ page: RoadmapPage) -> some View {
        Panes(picked: $picked, state: $panes) {
            ScrollViewReader { proxy in
                list(page)
                    .task(id: goTo) {
                        guard let place = goTo else { return }
                        // (a heading just opened has no rows yet)
                        try? await Task.sleep(for: .milliseconds(200))
                        guard !Task.isCancelled else { return }
                        withAnimation(Kit.snap) { proxy.scrollTo(place, anchor: UnitPoint(x: 0.5, y: 0.25)) }
                        goTo = nil
                    }
            }
        } side: { id in
            if let r = page.rows.first(where: { $0.id == id }) {
                RoadmapPicked(model: model, row: r, drafts: drafts, rename: rename) { picked = nil }
            }
        } rest: {
            RoadmapStands(page: page, toGroup: { s in leaving { toGroup(s) } }, toAsk: { id in leaving { show(id, pick: true) } })
        }
    }

    private func list(_ page: RoadmapPage) -> some View {
        let spec = spec(page), areas = table.look(spec).group.first?.col != "area"
        return DataTable(spec, rows: page.rows, loaded: model.loaded) {
            RoadmapAskBox(model: model, focus: $adding)
                .framedRow(from: spec.lineFrom)
                .listRowSeparator(.hidden, edges: .top)
            if panes.restHidden && page.asks { standing(page).framedRow(line: false) }
            if let words = notice(page) {
                HStack(spacing: 10) {
                    if model.sorting { ProgressView().controlSize(.small) }
                    Text(words).font(.nx(.footnote)).foregroundStyle(model.error == nil ? Kit.muted : Theme.late)
                }
                .padding(.leading, spec.lineFrom).padding(.trailing, space.colPad).padding(.vertical, 8)
                .framedRow(line: false)
            }
        } lead: {
            RoadmapAskBox(model: model, focus: $adding).padding(.horizontal, -space.colPad)
        } menu: { r in
            RoadmapMenu(model: model, x: r.x, rename: rename)
        } row: { r in
            RoadmapRowLine(id: r.id, said: page.said[r.id] ?? Roadmap.said(r.x, today: page.today), picked: picked == r.id, busy: model.working.contains(r.id),
                           room: room, areas: areas, pick: { picked = r.id }, tick: { model.tick(r.x) })
                .swipeActions(edge: .trailing) { Button("Remove", role: .destructive) { model.remove(r.x) } }
                .swipeActions(edge: .leading) { Button(r.x.done != nil ? "Not done" : "Done") { model.tick(r.x) }.tint(Theme.accent) }
                .contextMenu { RoadmapMenu(model: model, x: r.x, rename: rename) }
        }
        .onGeometryChange(for: RoadmapRowLine.Room.self) { $0.size.width < 480 ? .two : $0.size.width < 700 ? .one : .area } action: { room = $0 }
    }

    /// where his asks stand, in a line, while there is no side for it
    private func standing(_ page: RoadmapPage) -> some View {
        Button { panes.showRest = true } label: {
            HStack(spacing: 8) {
                Text(page.short).font(.nx(.footnote)).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.nx(.caption2, .semibold))
            }
            .foregroundStyle(Kit.muted)
            .padding(.leading, space.colPad + FramedLine.mark + FramedLine.gap).padding(.trailing, space.colPad)
            .frame(minHeight: max(40, space.tap))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(page.line)
        .accessibilityIdentifier("roadmap.line")
    }

    /// what stands in the way, or that Claude sorts; a sort that went well says so on the bar
    private func notice(_ page: RoadmapPage) -> String? {
        if let e = model.error { return e }
        return model.sorting || (page.new > 0 && model.last != nil) ? model.statusLine : nil
    }

    /// The laptop's page "roadmap": the same views and column ids, so a view saved on one is on the other.
    private func spec(_ page: RoadmapPage) -> TableSpec<RoadmapRow> {
        TableSpec(page: "roadmap", one: page.asks ? "ask or idea" : "idea", many: page.asks ? "asks and ideas" : "ideas", columns: page.columns,
                  views: Roadmap.views(asks: page.asks).map { TablePageView(id: $0.id, name: $0.name, look: $0.look, empty: $0.empty) },
                  findPrompt: "Find an ask", find: { r, q in !Self.found([r.x] + r.repeats, q).isEmpty }, open: { picked = $0.id },
                  empty: "Nothing asked for yet. Write anything you want done, tried or fixed; Claude sorts it.",
                  tick: { r in AnyView(RoadmapTick(id: r.id, said: page.said[r.id] ?? Roadmap.said(r.x, today: page.today)) { model.tick(r.x) }) },
                  framed: true, picked: picked, lineFrom: space.colPad + FramedLine.mark + FramedLine.gap,
                  says: { key in
                      let at = key.hasPrefix("stands=") ? String(key.dropFirst(7)) : ""
                      return (Roadmap.groupWords(at), at == "needs")
                  })
    }

    private func rename(_ x: Idea) { newTitle = x.shownTitle; renaming = x }

    // MARK: going to one

    /// The ask a nexus://idea link, Home or Find asks for: picked, and scrolled to.
    private func takeFocus() {
        guard let id = store.ideaFocus, model.loaded else { return }
        store.ideaFocus = nil
        show(id, pick: true)
    }

    /// (one merged into another shows as that one; a suggestion is in its own tab)
    private func show(_ id: String, pick: Bool) {
        let x = model.items.first { $0.id == id }, shown = x?.sameAs ?? id
        if let x, Roadmap.isSuggested(x) { tab = "suggest"; return }
        let page = memo.page(model.items)
        guard page.rows.contains(where: { $0.id == shown }) else { return }
        tab = "ideas"
        goTo = table.show(shown, spec(page), page.rows, else: "done")
        if pick { picked = shown }
    }

    /// a group of "Where your asks stand": the view that has them, its heading open
    private func toGroup(_ s: Roadmap.Stand) {
        let spec = spec(memo.page(model.items))
        if table.look(spec).group.first?.col != "stands" { table.go("stands"); table.reset(spec) }
        show(s.first, pick: false)
    }

    /// Does it once the sheet it was asked in is down: a page pushed under one that is still going is lost.
    private func leaving(_ go: @escaping @MainActor () -> Void) {
        guard sheet != nil || panes.showRest else { go(); return }
        sheet = nil
        panes.showRest = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            go()
        }
    }

    /// The ideas whose title, what was written, note or Claude's reply hold every word of `q` (case and accents aside), with the
    /// ideas they repeat and that repeat them, so a group stays whole. An empty `q` is every idea.
    static func found(_ items: [Idea], _ q: String) -> [Idea] {
        let words = q.split(whereSeparator: { $0.isWhitespace }).map { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        if words.isEmpty { return items }
        var hit = Set<String>()
        for x in items {
            // (typed and in steps: as one line it took the compiler seconds)
            let said: [String?] = [x.title, x.text, x.note, x.reply, Roadmap.get(x, "waits"), Roadmap.get(x, "next"), Roadmap.get(x, "owner")]
            let hay: String = said.compactMap { $0 }.joined(separator: " ").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            if words.allSatisfy({ hay.contains($0) }) { hit.insert(x.id) }
        }
        var keep = hit
        for x in items {
            guard let s = x.sameAs else { continue }
            if hit.contains(x.id) { keep.insert(s) }
            if hit.contains(s) { keep.insert(x.id) }
        }
        return items.filter { keep.contains($0.id) }
    }
}

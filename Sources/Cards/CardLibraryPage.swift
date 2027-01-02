import SwiftUI
import NexusCore

/// The library (nexus desktop/src/brain/library/Library.tsx): all the cards, one tag's or those without one, in the shared table. The tags
/// stand beside it where there is room, else as a strip over it; choosing one changes this page, so Back leads out of the library.
struct CardLibraryPage: View {
    let place: CardsPlace
    let go: (Screen) -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across
    /// the iPhone's Find stands under the bar
    @State private var findOpen = false
    @State private var chosen: CardsPlace?
    @State private var made = CardLibraryRows()
    @State private var picking = false
    @State private var picked: Set<String> = []
    @State private var ask: CardAsk?
    @State private var onBoard: [String] = []
    @State private var width: CGFloat = 0
    /// a tag made here, shown once it is read
    @State private var wanted: String?
    /// a tag's other name after a rename here, both ways, so its page stays the tag's after an Undo too
    @MainActor private static var called: [String: String] = [:]

    private var cards: CardStore { .shared }
    /// the iPhone's own way (PhonePage): Find, View and ⋯ in the bar, the rows flat on the page, headings that fold
    private var phone: Bool { Device.isPhonePage(across) }
    private var beside: Bool { !Device.isPhone && width >= 760 }

    var body: some View {
        Group {
            if let lib = cards.library { library(lib) } else if let why = cards.problem {
                ProblemNote(what: "The library didn’t open", details: why, id: "cards-problem") { Task { await cards.load() } }.padding(24).frame(maxHeight: .infinity, alignment: .top)
            } else if !store.snapshot.isDataFolder {
                EmptyNote(title: "No cards here", detail: "Cards are kept in your Nexus folder.", icon: "note.text").frame(maxHeight: .infinity)
            } else {
                LoadingNote(what: "your cards", rows: 6).padding(24).frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Kit.page)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .navigationBarTitleDisplayMode(.inline)
        .task { await cards.watch(store) }
        .onChange(of: cards.turn) {
            if let w = wanted, cards.library?.tag(w) != nil { wanted = nil; choose(.tag(w)) }
        }
        .sheet(isPresented: Binding(get: { !onBoard.isEmpty }, set: { if !$0 { onBoard = [] } })) {
            CardBoardPicker(boards: CardBoardPicker.Row.all(store), onPick: { b in
                let ids = onBoard
                onBoard = []
                cards.put(ids, on: b, store)
            }, onCancel: { onBoard = [] })
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cards-page")
    }

    // MARK: which cards

    private func here(_ lib: CardLibrary) -> CardsPlace {
        let at = chosen ?? place
        if case .tag(let n) = at, lib.tag(n) == nil, let now = Self.called[n.lowercased()], lib.tag(now) != nil { return .tag(now) }
        return at
    }
    private func choose(_ to: CardsPlace) {
        stopPicking()
        withAnimation(Kit.snap) { chosen = to }
    }

    @ViewBuilder private func library(_ lib: CardLibrary) -> some View {
        let at = here(lib), tag = at.tag.flatMap(lib.tag), now = made.of(lib, at, turn: cards.turn)
        VStack(spacing: 0) {
            if phone, findOpen { PhoneFindField(prompt: "Find in every word", id: "cards-find", open: $findOpen, text: finding(at)) }
            HStack(spacing: 0) {
                if beside {
                    CardTagList(tags: lib.tags, all: lib.cards.count, bare: now?.bare ?? 0, count: { now?.count($0) ?? 0 }, at: at, ask: $ask, choose: choose, drop: { put($0, $1) }, pop: pop)
                        .frame(width: 216)
                }
                Group {
                    if let t = at.tag, tag == nil {
                        VStack(spacing: 12) {
                            EmptyNote(title: "There is no tag “\(t)”", detail: "It may have another name now, or be gone.", icon: "tag")
                            Button("All cards") { choose(.all) }.buttonStyle(KitButtonStyle()).accessibilityIdentifier("cards-to-all")
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if lib.cards.isEmpty {
                        VStack(spacing: 12) {
                            EmptyNote(title: "No cards yet", detail: "What you keep in your Brain is a card here, and any idea, book or question can be one.", icon: "note.text")
                            Button("Make the first one") { new([], tag) }.buttonStyle(KitButtonStyle(kind: .primary)).accessibilityIdentifier("cards-first")
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else { table(lib, at, tag, now) }
                }
            }
        }
        .navigationTitle(at.name)
        .phoneName(at.name, taken: 156)
        .toolbar { tools(lib, at, tag, now) }
    }

    private func finding(_ at: CardsPlace) -> Binding<String> {
        let state = TableState.of(at.page, Self.of(at))
        return Binding(get: { state.q }, set: { state.q = $0 })
    }
    private static func of(_ at: CardsPlace) -> String? { at == .untagged ? "untagged" : nil }

    @ToolbarContentBuilder private func tools(_ lib: CardLibrary, _ at: CardsPlace, _ tag: CardTag?, _ now: CardLibraryRows.Made?) -> some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if picking {
                Button("Done") { stopPicking() }.accessibilityIdentifier("cards-pick-done")
            } else {
                if phone, !lib.cards.isEmpty {
                    PhoneFindButton(name: "Find a card", id: "cards-open-find", open: $findOpen, text: finding(at))
                    TableViewButton(spec: spec(lib, at, tag, now?.columns ?? [], now?.turn ?? 0), rows: now?.rows ?? [], slim: true)
                }
                Menu {
                    if phone { Button { new([], tag) } label: { Label("New card", systemImage: "plus") }.accessibilityIdentifier("cards-new") }
                    Button { withAnimation(Kit.snap) { picking = true } } label: { Label("Select cards", systemImage: "checkmark.circle") }.accessibilityIdentifier("cards-select")
                    if let tag {
                        Button { ask = CardAsk(.tag(tag.name), at: "head") } label: { Label("The tag’s name and colour…", systemImage: "tag") }.accessibilityIdentifier("cards-tag-edit")
                        Button { ask = CardAsk(.newProp, at: "head") } label: { Label("Add a property…", systemImage: "plus.square.on.square") }.accessibilityIdentifier("cards-add-prop")
                        if !tag.props.isEmpty {
                            Menu {
                                ForEach(tag.props) { p in Button(p.name) { ask = CardAsk(.prop(p.name), at: "head") } }
                            } label: { Label("Change a property", systemImage: "slider.horizontal.3") }
                        }
                    }
                } label: { Image(systemName: phone ? "ellipsis" : "ellipsis.circle") }
                    .accessibilityLabel("More").accessibilityIdentifier("cards-more")
                    .modifier(asked("head", tag))
                if !phone { Button { new([], tag) } label: { Image(systemName: "plus") }.accessibilityLabel("New card").accessibilityIdentifier("cards-new") }
            }
        }
    }

    // MARK: the table

    private func table(_ lib: CardLibrary, _ at: CardsPlace, _ tag: CardTag?, _ now: CardLibraryRows.Made?) -> some View {
        let columns = now?.columns ?? [], spec = spec(lib, at, tag, columns, now?.turn ?? 0)
        let cols = TableState.of(spec.page, spec.of).look(spec).cols.compactMap { id in columns.first { $0.id == id } }
        return DataTable(spec, rows: now?.rows ?? [], loaded: now != nil) {
            if !beside || tag?.props.isEmpty == true {
                if phone { over(lib, at, tag, now).padding(.horizontal, space.colPad).framedRow(line: false) } else { Section { over(lib, at, tag, now) }.bareRow() }
            }
        } lead: {
            if !beside || tag?.props.isEmpty == true { over(lib, at, tag, now) }
        } foot: {
            // (the last row scrolls clear of the +)
            if phone { Color.clear.frame(height: PhonePlus.room).framedRow(line: false) }
        } menu: { c in
            hold(c, tag)
        } row: { c in
            CardLibraryRow(card: c, tag: tag, tags: lib.tags, cols: cols, picked: picking ? picked.contains(c.id) : nil) { press(c) }
                .padding(.horizontal, phone ? space.colPad : 0).padding(.vertical, phone ? 8 : 0)
                .modifier(CardRowGround(flat: phone, picked: picked.contains(c.id)))
                .background { anchor(c, tag) }
                .carried(c, spec.more)
                .contextMenu { hold(c, tag) }
                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                    Button { ask = CardAsk(.tags([c.id]), at: c.id) } label: { Label("Tags", systemImage: "tag") }.tint(Theme.accent).accessibilityIdentifier("cards-swipe-tags")
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if !c.topicPage { Button(role: .destructive) { takeOut([c]) } label: { Label("Take out", systemImage: "trash") }.accessibilityIdentifier("cards-swipe-out") }
                    Button { onBoard = [c.id] } label: { Label("Board", systemImage: "rectangle.badge.plus") }.accessibilityIdentifier("cards-swipe-board")
                }
        }
        .id(at)
        .safeAreaInset(edge: .bottom, spacing: 0) { if picking { bar(lib, tag, spec, now) } }
    }

    private func spec(_ lib: CardLibrary, _ at: CardsPlace, _ tag: CardTag?, _ columns: [DataColumn<LibraryCard>], _ turn: Int) -> TableSpec<LibraryCard> {
        let views: [TablePageView] = at == .untagged
            ? [TablePageView(id: "all", name: "All", look: TableLook(sort: [TableSort("added", desc: true)]), empty: "Every card has a tag.")]
            : CardLibraryColumns.firstViews(tag).map { TablePageView(id: $0.id, name: $0.name, look: $0.look, empty: $0.empty) }
        var spec = TableSpec<LibraryCard>(page: at.page, one: "card", many: "cards", columns: columns, views: views, of: Self.of(at), findPrompt: "Find in every word",
                                          open: { press($0) }, empty: at == .untagged ? "Every card has a tag." : tag.map { "No card is tagged “\($0.name)” yet." })
        spec.framed = phone
        spec.ownFind = phone
        spec.lineFrom = phone ? space.colPad : 0
        spec.keeping = .cards(tag: tag?.name, kinds: spec.kinds)
        if picking { spec.tick = { c in AnyView(Button { press(c) } label: { CardPickMark(on: picked.contains(c.id)) }.buttonStyle(.plain).accessibilityLabel("Pick \(c.title)")) } }
        spec.more = more(lib, tag, turn)
        return spec
    }

    private func more(_ lib: CardLibrary, _ tag: CardTag?, _ turn: Int) -> TableMore<LibraryCard> {
        var m = TableMore<LibraryCard>(turn: turn, usualBy: tag?.props.first { $0.kind == .choice }.map { CardLibraryColumns.colId($0.name) } ?? "kind")
        m.moves = { CardLibraryColumns.prop($0.id, of: tag) != nil }
        m.move = { l, col, to in
            guard let p = CardLibraryColumns.prop(col.id, of: tag) else { return }
            let what = l.count == 1 ? "“\(l[0].title)”" : "\(l.count) cards"
            change([.set(l.map(\.id), props: [(p.name, to.isEmpty ? .null : .string(to))])], to.isEmpty ? "\(what): \(p.name) is empty" : "\(what): \(p.name) is \(to)")
        }
        m.add = { new($0, tag) }
        m.addWords = "New card"
        m.tint = { CardTint.dot($0) }
        m.shows = { c, col in CardCell.chips(c, col.id, tag: tag, tags: lib.tags).map(CardCell.view) }
        m.edits = { !picking && ($0.id == "tags" || CardLibraryColumns.prop($0.id, of: tag) != nil) }
        m.editor = { c, col, close in
            AnyView(CardAskView(what: CardLibraryColumns.prop(col.id, of: tag).map { .value($0.name, [c.id]) } ?? .tags([c.id]), tag: tag, change: change, renamed: { _, _ in }, close: close))
        }
        m.anchor = { AnyView(anchor($0, tag)) }
        if tag != nil {
            m.headItems = { col in
                CardLibraryColumns.prop(col.id, of: tag).map { p in
                    AnyView(Button { ask = CardAsk(.prop(p.name), at: "col-" + col.id) } label: { Label("Change the property…", systemImage: "pencil") }.accessibilityIdentifier("cards-change-prop"))
                }
            }
            m.headAnchor = { AnyView(Color.clear.modifier(asked("col-" + $0.id, tag))) }
            m.endHead = AnyView(Button { ask = CardAsk(.newProp, at: "end") } label: { Image(systemName: "plus").font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(width: 44, height: 38).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("Add a property").accessibilityIdentifier("cards-end-prop").modifier(asked("end", tag)))
        }
        m.carries = { c in
            let ids = picked.contains(c.id) ? lib.cards.filter { picked.contains($0.id) } : [c]
            return (ids.map(\.id), ids.map { CardLink.make($0.title, id: $0.id) }.joined(separator: "\n"))
        }
        return m
    }

    /// Over the rows: the tags as a strip where they don't stand beside them, and three ready properties for a tag that has none.
    @ViewBuilder private func over(_ lib: CardLibrary, _ at: CardsPlace, _ tag: CardTag?, _ now: CardLibraryRows.Made?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !beside {
                CardTagStrip(tags: lib.tags, all: lib.cards.count, bare: now?.bare ?? 0, count: { now?.count($0) ?? 0 }, at: at, ask: $ask, choose: choose, pop: pop)
            }
            if let tag, tag.props.isEmpty {
                FlowRow {
                    Text("Give these cards").font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(.trailing, 8).frame(minHeight: 44)
                    ForEach(CardEdits.starts) { p in
                        Button(p.name) { change([CardEdits.save(tag, props: [p])], "“\(tag.name)” cards have \(p.name) now") }
                            .buttonStyle(KitButtonStyle(small: true)).padding(.trailing, 6).frame(minHeight: 44).accessibilityIdentifier("cards-start-\(p.name)")
                    }
                    Button("A property of your own…") { ask = CardAsk(.newProp, at: "starts") }
                        .buttonStyle(KitButtonStyle(kind: .plain, small: true)).frame(minHeight: 44).accessibilityIdentifier("cards-start-own").modifier(asked("starts", tag))
                }
            }
        }
    }

    // MARK: one card

    private func press(_ c: LibraryCard) {
        guard picking else { go(.card(c.id)); return }
        if picked.contains(c.id) { picked.remove(c.id) } else { picked.insert(c.id) }
    }
    private func anchor(_ c: LibraryCard, _ tag: CardTag?) -> some View { Color.clear.modifier(asked(c.id, tag)) }

    @ViewBuilder private func hold(_ c: LibraryCard, _ tag: CardTag?) -> some View {
        Button { go(.card(c.id)) } label: { Label("Open", systemImage: "note.text") }
        Button { ask = CardAsk(.tags([c.id]), at: c.id) } label: { Label("Tags…", systemImage: "tag") }.accessibilityIdentifier("cards-hold-tags")
        if let tag, !tag.props.isEmpty {
            Menu {
                ForEach(tag.props) { p in Button(p.name) { ask = CardAsk(.value(p.name, [c.id]), at: c.id) } }
            } label: { Label("Set a property", systemImage: "pencil") }
        }
        Button { onBoard = [c.id] } label: { Label("Put on a board…", systemImage: "rectangle.badge.plus") }.accessibilityIdentifier("cards-hold-board")
        Button {
            UIPasteboard.general.string = CardLink.make(c.title, id: c.id)
            store.toast = .init(message: "Link copied: paste it in any note or board")
        } label: { Label("Copy a link to it", systemImage: "link") }.accessibilityIdentifier("cards-hold-link")
        Button { withAnimation(Kit.snap) { picking = true; picked.insert(c.id) } } label: { Label("Select", systemImage: "checkmark.circle") }.accessibilityIdentifier("cards-hold-select")
        if let tag {
            Button { change([.set([c.id], removeTags: [tag.name])], "“\(tag.name)” is off “\(c.title)”") } label: { Label("Take off “\(tag.name)”", systemImage: "xmark") }.accessibilityIdentifier("cards-hold-untag")
        }
        if !c.topicPage {
            Divider()
            Button(role: .destructive) { takeOut([c]) } label: { Label("Take out of the Brain", systemImage: "trash") }.accessibilityIdentifier("cards-hold-out")
        }
    }

    // MARK: several at once

    private func stopPicking() {
        withAnimation(Kit.snap) { picking = false }
        picked = []
    }

    private func bar(_ lib: CardLibrary, _ tag: CardTag?, _ spec: TableSpec<LibraryCard>, _ now: CardLibraryRows.Made?) -> some View {
        let l = picked.isEmpty ? [] : (now?.rows ?? []).filter { picked.contains($0.id) }, ids = l.map(\.id)
        return HStack(spacing: Device.isPhone ? 2 : 8) {
            Text(l.isEmpty ? "Tap cards" : "\(l.count)").font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink).monospacedDigit().lineLimit(1)
                .accessibilityLabel(l.count == 1 ? "1 card picked" : "\(l.count) cards picked").accessibilityIdentifier("cards-picked")
            Spacer(minLength: 4)
            Button { picked = Set(TableState.of(spec.page, spec.of).shown(spec, now?.rows ?? []).map(\.id)) } label: { Text("All").frame(minWidth: 30, minHeight: 44) }.accessibilityIdentifier("cards-pick-all")
            Group {
                Button { ask = CardAsk(.tags(ids), at: "bar") } label: { act("Tags", "tag") }.accessibilityIdentifier("cards-bar-tags").modifier(asked("bar", tag))
                if let tag, !tag.props.isEmpty {
                    Menu {
                        ForEach(tag.props) { p in Button(p.name) { ask = CardAsk(.value(p.name, ids), at: "bar-set") }.accessibilityIdentifier("cards-set-\(p.name)") }
                    } label: { act("Property", "pencil") }.accessibilityLabel("Set a property").accessibilityIdentifier("cards-bar-set").modifier(asked("bar-set", tag))
                }
                Button { onBoard = ids } label: { act("Board", "rectangle.badge.plus") }.accessibilityIdentifier("cards-bar-board")
                Button { takeOut(l) } label: { act("Take out", "trash") }.disabled(l.allSatisfy(\.topicPage)).accessibilityIdentifier("cards-bar-out")
            }
            .disabled(l.isEmpty)
        }
        .buttonStyle(KitButtonStyle(kind: .plain, small: true))
        .padding(.horizontal, 16).padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(Kit.paper)
        .overlay(alignment: .top) { Kit.line.frame(height: 1) }
        .ownFoot()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cards-bar")
    }
    /// (an iPhone has room for the signs only)
    @ViewBuilder private func act(_ words: String, _ icon: String) -> some View {
        if Device.isPhone { Image(systemName: icon).font(.system(size: 18)).frame(minWidth: 30, minHeight: 44).accessibilityLabel(words) } else { Label(words, systemImage: icon).frame(minHeight: 44) }
    }

    // MARK: changing

    private var change: CardChange { cards.changer(store) }

    private func takeOut(_ l: [LibraryCard]) {
        let l = l.filter { !$0.topicPage }
        guard !l.isEmpty else { return }
        picked.subtract(l.map(\.id))
        change(l.map { CardCommand("brainRemove", [("id", .string($0.id))]) }, "Took \(l.count == 1 ? "“\(l[0].title)”" : "\(l.count) cards") out of your Brain")
    }

    /// Cards dropped on a tag.
    private func put(_ tag: String, _ ids: [String]) {
        let set = Set(ids), l = cards.library?.cards.filter { set.contains($0.id) && !$0.has(tag: tag) } ?? []
        guard !l.isEmpty else { store.toast = .init(message: "Already tagged “\(tag)”"); return }
        change([.set(l.map(\.id), addTags: [tag])], l.count == 1 ? "“\(l[0].title)” is tagged “\(tag)”" : "\(l.count) cards are tagged “\(tag)”")
    }

    /// A new card with what the group, column and filter it was made in say, then its page.
    private func new(_ values: [(String, JSONValue)], _ tag: CardTag?) {
        let s = CardLibraryColumns.startsWith(values, tag: tag)
        var args: [(String, JSONValue)] = []
        if !s.tags.isEmpty { args.append(("tags", .array(s.tags.map { .string($0) }))) }
        if !s.topics.isEmpty { args.append(("topics", .array(s.topics.map { .string($0) }))) }
        if !s.props.isEmpty { args.append(("props", .object(s.props))) }
        let job = cards.change([CardCommand("cardNew", args)], nil, store)
        Task { if let id = await job.value?.first?["id"]?.string { go(.card(id)) } }
    }

    private func newTag(_ name: String) {
        let tags = cards.library?.tags ?? []
        if let t = tags.first(where: { CardLibrary.same($0.name, name) }) { choose(.tag(t.name)); return }
        wanted = name
        change([CardEdits.color(name, CardEdits.nextColor(tags.map(\.color)))], "The tag “\(name)” is there")
    }

    // MARK: editors

    private func asked(_ at: String, _ tag: CardTag?) -> CardAskPop {
        CardAskPop(at: at, ask: $ask, tag: tag, change: change, renamed: { Self.renamed($0, $1) }, newTag: newTag)
    }
    /// the same for a tag in the list or the strip, where the tag is the one pressed
    private func pop(_ at: String, _ tag: CardTag?) -> CardAskPop { asked(at, tag) }
    private static func renamed(_ from: String, _ to: String) {
        called[from.lowercased()] = to
        called[to.lowercased()] = from
    }
}

/// Behind a card's row: its own card where the list has them, the page itself on an iPhone.
private struct CardRowGround: ViewModifier {
    let flat: Bool, picked: Bool
    func body(content: Content) -> some View {
        if flat { content } else { content.listRowBackground(picked ? Kit.selected : Kit.paper) }
    }
}

extension CardEdits {
    /// Ready properties for a tag that has none (Library.tsx STARTS).
    static let starts: [CardProp] = [
        CardProp(name: "Status", kind: .choice, options: [.init(name: "To do", color: "grey"), .init(name: "Doing", color: "yellow"), .init(name: "Done", color: "green")]),
        CardProp(name: "Due", kind: .date),
        CardProp(name: "Rating", kind: .number),
    ]
}

extension CardStore {
    /// The tags' names for Go anywhere: as read, else those that have a file.
    static func tagNames(_ folder: URL) -> [String] {
        if let l = shared.library { return l.tags.map(\.name) }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("brain/tags").path)) ?? []
        return files.filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }.map { String($0.dropLast(5)) }.sorted()
    }

    /// The cards on a board, with one Undo.
    func put(_ ids: [String], on board: CardBoardPicker.Row, _ store: NexusStore) {
        let folder = store.folder, what = ids.count == 1 ? "It is" : "\(ids.count) cards are"
        Task {
            do {
                let items = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.putCards(ids, on: board.id, folder: folder) }.value
                store.didWrite(touched: [board.id])
                store.toast = .init(message: "\(what) on “\(board.name)” now", action: .init(label: "Undo", testId: "cards-toast-undo", run: { [weak store] in
                    Task {
                        do {
                            try await Task.detached { try SharedBackend.shared.takeCards(items, off: board.id, folder: folder) }.value
                            store?.didWrite(touched: [board.id])
                        } catch { store?.toast = .init(message: Self.said(error)) }
                    }
                }))
            } catch { store.toast = .init(message: Self.said(error)) }
        }
    }
    private static func said(_ e: Error) -> String { (e as? SharedBackend.Failure)?.description ?? e.localizedDescription }
}

extension CardBoardPicker.Row {
    /// every board of the notebooks
    @MainActor static func all(_ store: NexusStore) -> [CardBoardPicker.Row] {
        Notebook.list(store.folder).flatMap { nb in nb.allBoards.map { CardBoardPicker.Row(id: $0.board.path, name: $0.board.name, place: $0.place) } }
    }
}

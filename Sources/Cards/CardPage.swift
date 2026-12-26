import SwiftUI
import NexusCore

/// A card's own page (`.card(id)`, by its id or its file's path; nexus desktop/src/brain/CardPage.tsx): its title and words typed where
/// they stand and saved as he types, its tags with their properties, and beside them what mentions it, its boards and where it came from.
struct CardPage: View {
    let id: String
    let go: (Screen) -> Void
    private let over: ((@escaping () -> Void) -> Void)?
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var model: CardPageModel
    @State private var width: CGFloat = 0
    @State private var tagging = false
    @State private var askBoard = false
    @State private var playAt: Double?
    @State private var episodes: [SourceCard.Episode] = []
    @FocusState private var inTitle: Bool

    /// `over`: the page stands over a board as a sheet. What leads elsewhere is handed to it, to run once the sheet has gone.
    init(id: String, over: ((@escaping () -> Void) -> Void)? = nil, go: @escaping (Screen) -> Void) {
        self.id = id
        self.over = over
        self.go = { s in if let over { over { go(s) } } else { go(s) } }
        _model = State(initialValue: CardPageModel(id: id))
    }

    private var wide: Bool { !Device.isPhone && width >= 820 }

    var body: some View {
        Group {
            switch model.state {
            case .reading: LoadingNote(what: "the card")
            case .failed(let why): ProblemNote(what: "This card didn’t open", details: why, id: "card-problem") { Task { await model.read() } }.padding(24).frame(maxHeight: .infinity, alignment: .top)
            case .gone: gone
            case .open: if let c = model.card { page(c) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Kit.page)
        .navigationTitle("Card")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if model.state == .open, let c = model.card { ToolbarItem(placement: .primaryAction) { menu(c) } } }
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
        .task { await model.start(store) }
        .task { await CardStore.shared.watch(store) }
        .onReceive(NotificationCenter.default.publisher(for: NexusStore.wrote)) { model.heard($0) }
        .onReceive(NotificationCenter.default.publisher(for: NexusStore.readAgain)) { model.heard($0) }
        .onChange(of: phase) { _, p in if p != .active { model.save() } }
        .onDisappear { model.save(leaving: true) }
        .sheet(isPresented: $askBoard) {
            CardBoardPicker(boards: boards, onPick: { b in askBoard = false; model.put(on: b) }, onCancel: { askBoard = false })
        }
    }

    private var gone: some View {
        VStack(spacing: 0) {
            EmptyNote(title: model.card.map { "“\($0.row.title)” was taken out of your Brain" } ?? "This card is gone",
                      detail: model.canPutBack ? nil : "It was taken out of your Brain, here or on another device.", icon: "note.text")
            HStack(spacing: 10) {
                if model.canPutBack { Button("Put it back") { model.putBack() }.buttonStyle(KitButtonStyle(kind: .primary)).accessibilityIdentifier("card-put-back") }
                Button("All cards") { go(.cards(.all)) }.buttonStyle(KitButtonStyle(kind: .tone)).accessibilityIdentifier("card-to-all")
            }
        }
        .padding(24)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("card-gone")
    }

    private func page(_ c: CardFull) -> some View {
        ScrollView {
            // (one layout or the other, so the text editor stays the same one as the page's width changes)
            let row = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 48)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 28))
            row {
                VStack(alignment: .leading, spacing: 10) { main(c) }.frame(maxWidth: 760, alignment: .leading)
                CardPageSide(card: c, model: model, go: go, out: out, openSource: { openSource(c.row.note) }, askBoard: { askBoard = true })
                    .frame(maxWidth: wide ? 290 : .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Device.isPhone ? 16 : wide ? 44 : 28)
            .padding(.top, 12)
            .padding(.bottom, 100)
        }
        .scrollDismissesKeyboard(.interactively)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityIdentifier("card-page")
    }

    @ViewBuilder private func main(_ c: CardFull) -> some View {
        if let e = model.edit { heading(e) } else {
            Text(c.row.title).font(.nx(.title, .bold)).foregroundStyle(Kit.ink).accessibilityIdentifier("card-title")
        }
        tags(c)
        CardPropRows(ids: [c.row.id], rows: c.rows, tags: c.tags, change: model.change, go: go)
        Divider().padding(.vertical, 6)
        if c.row.topicPage {
            Button { go(.brainTopic(c.row.title)) } label: { Label("Open the page of \(c.row.title)", systemImage: "number") }
                .buttonStyle(KitButtonStyle(kind: .tone)).accessibilityIdentifier("card-topic-page")
        } else {
            source(c)
            if !c.picture.isEmpty, let f = c.file { CardPagePicture(file: store.folder.appendingPathComponent(f)).id(f) }
            if let e = model.edit { CardPageWords(edit: e, playAt: plays(c) ? { playAt = $0 } : nil) }
            if c.place.lowercased() == "read later" {
                Button { model.set([("place", .string("Web"))], "Done reading: it’s under Web in your Brain", back: [("place", .string("Read later"))], undoId: "brain.undo") } label: { Label("Done reading", systemImage: "checkmark.circle") }
                    .buttonStyle(KitButtonStyle(kind: .tone)).accessibilityIdentifier("brain.done-reading")
            }
        }
    }

    private func heading(_ e: CardEditing) -> some View {
        @Bindable var e = e
        return TextField("Untitled", text: $e.title, axis: .vertical)
            .font(.nx(.title, .bold)).foregroundStyle(Kit.ink)
            .focused($inTitle)
            .submitLabel(.next)
            .accessibilityLabel("Title").accessibilityIdentifier("card-title")
            .onChange(of: e.title) { _, t in
                // (Return in a box that grows is a new line: here it goes on to the words)
                if t.contains("\n") { e.title = t.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces); inTitle = false; e.inWords = true; return }
                if !t.trimmingCharacters(in: .whitespaces).isEmpty { e.typed() }
            }
            .onChange(of: inTitle) { _, on in if on { model.keepTitle() } else { model.save() } }
    }

    private func tags(_ c: CardFull) -> some View {
        FlowRow {
            ForEach(c.tags) { t in CardPageTag(tag: t, id: c.row.id, change: model.change, go: go) }
            Button { tagging = true } label: { Label("Tag", systemImage: "plus").font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(.horizontal, 4).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityIdentifier("card-add-tag")
                .cardPop($tagging) { CardTagPicker(ids: [c.row.id], on: model.card?.row.tags ?? [], change: model.change) }
        }
    }

    // MARK: where it came from

    private func plays(_ c: CardFull) -> Bool { let w = SourceCard.what(c.row.note); return w == .video || w == .sound }

    @ViewBuilder private func source(_ c: CardFull) -> some View {
        if SourceCard.what(c.row.note) != nil {
            CardSourceTop(note: c.row.note, canWrite: store.snapshot.readOnlyReason == nil, playAt: $playAt, open: openSource, pickEpisode: { findEpisodes(c.row.note) },
                          noteAt: { model.add(line: SourceCard.timeLink($0)) }, length: { model.set([("length", .number($0)), ("sorted", .bool(true))]) })
                .padding(.bottom, 8)
                .confirmationDialog("Which episode?", isPresented: Binding(get: { !episodes.isEmpty }, set: { if !$0 { episodes = [] } }), titleVisibility: .visible) {
                    ForEach(Array(episodes.prefix(30).enumerated()), id: \.offset) { _, e in
                        Button(e.title) { model.set(SourceCard.picking(e) + [("sorted", .bool(true))]) }
                    }
                }
        }
    }
    private func findEpisodes(_ n: CardNote) {
        guard let url = n.url else { return }
        let folder = store.folder
        store.toast = .init(message: "Reading its episodes…")
        Task {
            let l: SourceCard.Look? = (try? await SourceReader.look(url, folder: folder)) ?? nil
            if let l, !l.episodes.isEmpty { store.toast = nil; episodes = l.episodes } else { store.toast = .init(message: "Its episodes can’t be read just now") }
        }
    }

    /// A PDF at its page, a video at its second, a book at the highlight, a web page, any other file in Files.
    private func openSource(_ n: CardNote) {
        model.save()
        if let u = n.sourceURL { out { openURL(u) }; return }
        guard let f = n.sourceFile else { return }
        guard FileManager.default.fileExists(atPath: store.folder.appendingPathComponent(f).path) else { store.toast = .init(message: "That file isn’t in your folder any more"); return }
        if BookPage.opens(f) { go(.book(f, n.mark, nil)); return }
        if f.lowercased().hasSuffix(".pdf") { out { _ = PdfCards.openSource(of: n, store: store) }; return }
        store.fileOpen = f
        go(.files((f as NSString).deletingLastPathComponent))
    }

    private func out(_ f: @escaping () -> Void) { if let over { over(f) } else { f() } }

    // MARK: the menu

    private func menu(_ c: CardFull) -> some View {
        Menu {
            Button {
                UIPasteboard.general.string = CardLink.make(model.edit?.title ?? c.row.title, id: c.row.id)
                store.toast = .init(message: "Link copied: paste it in any note or board")
            } label: { Label("Copy a link to it", systemImage: "link") }.accessibilityIdentifier("card-copy-link")
            Button { askBoard = true } label: { Label("Put on a board…", systemImage: "rectangle.badge.plus") }.accessibilityIdentifier("card-put-board")
            if !c.row.topicPage {
                Button { model.copy { go(.card($0)) } } label: { Label("Make a copy", systemImage: "doc.on.doc") }.accessibilityIdentifier("card-copy")
            }
            Button {
                model.save()
                store.fileOpen = c.row.path
                go(.files((c.row.path as NSString).deletingLastPathComponent))
            } label: { Label("Open the file", systemImage: "doc") }.accessibilityIdentifier("card-file")
            if !c.row.topicPage {
                Divider()
                Button(role: .destructive) { model.takeOut() } label: { Label("Take out of the Brain", systemImage: "trash") }.accessibilityIdentifier("card-take-out")
            }
        } label: { Image(systemName: "ellipsis.circle") }
            .accessibilityLabel("More").accessibilityIdentifier("card-more")
    }

    /// every board but those it is on already
    private var boards: [CardBoardPicker.Row] {
        let on = Set(model.boards.map(\.path))
        return Notebook.list(store.folder).flatMap { nb in nb.allBoards.map { CardBoardPicker.Row(id: $0.board.path, name: $0.board.name, place: $0.place) } }.filter { !on.contains($0.id) }
    }
}

/// A tag on the card's page: a press opens the tag's cards, a hold its name, colour and off this card.
private struct CardPageTag: View {
    let tag: CardTag
    let id: String
    let change: CardChange
    let go: (Screen) -> Void
    @State private var editing = false
    var body: some View {
        Button { go(.cards(.tag(tag.name))) } label: { CardTagChip(name: tag.name, color: tag.color).padding(.trailing, 8).frame(minHeight: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .contextMenu {
                Button { editing = true } label: { Label("Name and colour…", systemImage: "paintpalette") }
                Button { off() } label: { Label("Take off this card", systemImage: "xmark") }
            }
            .accessibilityHint("Every \(tag.name) card")
            .accessibilityIdentifier("card-tag-\(tag.name)")
            .cardPop($editing) { CardTagEditor(tag: tag, change: change, off: off, close: { editing = false }) }
    }
    private func off() { change([.set([id], removeTags: [tag.name])], "“\(tag.name)” is off this card") }
}

/// The words, in the app's own editor; for something that plays, the moments written in them as buttons that play it from there.
private struct CardPageWords: View {
    @Bindable var edit: CardEditing
    let playAt: ((Double) -> Void)?
    var body: some View {
        let moments: [Double] = playAt == nil ? [] : SourceCard.moments(edit.text).map(\.at)
        if let playAt, !moments.isEmpty {
            FlowRow {
                ForEach(Array(Set(moments)).sorted(), id: \.self) { t in
                    Button { playAt(t) } label: { Label(SourceCard.clock(t), systemImage: "play.fill").font(.nx(.footnote, .medium)).padding(.trailing, 14).frame(minHeight: 44).contentShape(Rectangle()) }
                        .buttonStyle(.plain).foregroundStyle(Theme.accent).accessibilityLabel("Play from \(SourceCard.clock(t))").accessibilityIdentifier("card-moment")
                }
            }
        }
        RichTextField(text: $edit.text, placeholder: "Write, or / for blocks", minHeight: 220, size: 17, id: "card-words", focus: $edit.inWords)
            .onChange(of: edit.text) { _, _ in edit.typed() }
    }
}

/// A kept photo, read once and off the main thread.
private struct CardPagePicture: View {
    let file: URL
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 420, alignment: .leading).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityLabel("The picture").accessibilityIdentifier("card-picture")
            } else { Color.clear.frame(height: 1) }
        }
        .task {
            let u = file
            image = await Task.detached(priority: .userInitiated) { CardLook.readPicture(u) }.value
        }
    }
}

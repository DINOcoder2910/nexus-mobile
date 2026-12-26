import NexusCore
import SwiftUI

/// "Make a card" (or its card) and "Put on a board…" for words picked or a highlight pressed, in the bar at the page's foot.
struct PdfCardButtons: View {
    let tab: PdfTab
    let light: PdfLight
    /// the words picked are let go
    var done: () -> Void = {}

    var body: some View {
        let card = tab.cards.of(light)
        HStack(spacing: 6) {
            if let card {
                Button { done(); tab.cards.sheet = .card(card) } label: { word("Open its card", "note.text") }.accessibilityIdentifier("pdf-bar-card")
            } else {
                Button { done(); tab.cards.make(light) } label: { word("Make a card", "note.text.badge.plus") }.accessibilityIdentifier("pdf-bar-card")
            }
            Button { done(); tab.cards.askBoard([light]) } label: { word("Put on a board…", "rectangle.on.rectangle") }.accessibilityIdentifier("pdf-bar-board")
            if let card {
                Button { tab.cards.boards(card) } label: { Image(systemName: "link").frame(minWidth: 22, minHeight: 22) }
                    .accessibilityLabel("The boards it is on")
                    .accessibilityIdentifier("pdf-bar-boards")
            }
        }
    }

    private func word(_ s: String, _ icon: String) -> some View {
        Label(s, systemImage: icon).lineLimit(1).fixedSize()
    }
}

/// A highlight's menu: held in Comments, or its ⋯.
struct PdfCardMenu: View {
    let tab: PdfTab
    let light: PdfLight

    var body: some View {
        let card = tab.cards.of(light)
        if let card {
            Button { tab.cards.sheet = .card(card) } label: { Label("Open its card", systemImage: "note.text") }.accessibilityIdentifier("pdf-card-open")
        } else {
            Button { tab.cards.make(light) } label: { Label("Make a card", systemImage: "note.text.badge.plus") }.accessibilityIdentifier("pdf-make-card")
        }
        Button { tab.cards.askBoard([light]) } label: { Label("Put on a board…", systemImage: "rectangle.on.rectangle") }.accessibilityIdentifier("pdf-put-board")
        if let card {
            Button { tab.cards.boards(card) } label: { Label("The boards it is on", systemImage: "link") }.accessibilityIdentifier("pdf-card-boards")
        }
    }
}

/// At a highlight's row in Comments: its card mark (press for its boards), or ⋯ while it has none.
struct PdfCardMark: View {
    let tab: PdfTab
    let light: PdfLight

    var body: some View {
        if let card = tab.cards.of(light) {
            Button { tab.cards.boards(card) } label: {
                Image(systemName: "note.text").font(.nx(.subheadline)).foregroundStyle(Theme.accent).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(words(card))
            .accessibilityIdentifier("pdf-card-mark")
        } else {
            Menu { PdfCardMenu(tab: tab, light: light) } label: {
                Image(systemName: "ellipsis").font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("A card from it, a board")
            .accessibilityIdentifier("pdf-comment-more")
        }
    }

    private func words(_ c: CardNote) -> String {
        guard let n = c.boards, n > 0 else { return "It has a card in your Brain" }
        return "Its card is on \(n) board\(n > 1 ? "s" : "")"
    }
}

/// The cards' own sheets, on whichever screen is in front: the PDF, or on the iPhone its side over it.
struct PdfCardSheets: ViewModifier {
    @Bindable var cards: PdfCards
    let front: Bool

    func body(content: Content) -> some View {
        content.sheet(item: Binding(get: { front ? cards.sheet : nil }, set: { if front { cards.sheet = $0 } })) { s in
            switch s {
            case .board(let lights): PdfBoardPicker(name: lights.count == 1 ? nil : "\(lights.count) cards") { board in cards.put(lights, on: board) }
            case .card(let c): PdfCardPage(card: c)
            case .on(let c, let boards): PdfCardBoards(cards: cards, card: c, boards: boards)
            }
        }
    }
}

/// Reads this PDF's cards as it opens and whenever something in the folder changes, and shows the Undo bar over it.
struct PdfCardsHost: ViewModifier {
    let tab: PdfTab
    /// the iPhone's side is over the PDF: the sheets and the bar are its
    let covered: Bool
    /// the side goes away when a card's place is shown
    let uncover: () -> Void
    @Environment(NexusStore.self) private var store

    func body(content: Content) -> some View {
        content
            .modifier(PdfCardSheets(cards: tab.cards, front: !covered))
            .overlay(alignment: .bottom) { ZStack(alignment: .bottom) { if !covered { UndoBar() } }.animation(.snappy, value: store.toast) }
            .overlay(alignment: .top) {
                if tab.cards.flashing {
                    Color.clear.frame(width: 2, height: 2)
                        .accessibilityElement()
                        .accessibilityLabel("The card’s words, page \(tab.page + 1)")
                        .accessibilityIdentifier("pdf-flash")
                }
            }
            .onChange(of: tab.cards.shown) { _, _ in uncover() }
            .onAppear { store.sheetBars += 1; tab.cards.start(store) }
            .onDisappear { store.sheetBars = max(0, store.sheetBars - 1) }
            .onReceive(NotificationCenter.default.publisher(for: NexusStore.wrote)) { _ in tab.cards.changed() }
            .onReceive(NotificationCenter.default.publisher(for: NexusStore.readAgain)) { _ in tab.cards.changed() }
    }
}

/// Put on a board: the boards opened lately, then every board with where it is; typing finds one or names a new one.
struct PdfBoardPicker: View {
    struct Row: Identifiable, Sendable {
        let path: String
        let name: String
        let place: String
        var id: String { path }
    }
    /// "12 cards", when it is more than one
    var name: String?
    let pick: (String) -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [Row] = []
    @State private var lately: [Row] = []
    /// the notebook a new board goes in, and its name
    @State private var home: (path: String, name: String)?
    @State private var query = ""
    @State private var read = false

    private var typed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var found: [Row] {
        guard !typed.isEmpty else { return rows }
        return rows.filter { ($0.name + " " + $0.place).localizedCaseInsensitiveContains(typed) }
    }

    var body: some View {
        NavigationStack {
            List {
                if let home, read {
                    Button { add(in: home.path) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "plus").foregroundStyle(Theme.accent)
                            words(typed.isEmpty ? "New board" : "New board “\(typed)”", "in " + home.name)
                        }
                    }
                    .accessibilityIdentifier("pdf-board-new")
                }
                if typed.isEmpty, !lately.isEmpty {
                    Section("Recent") { ForEach(lately) { r in row(r) } }
                }
                Section(typed.isEmpty && !lately.isEmpty ? "All boards" : "") {
                    ForEach(found.prefix(300)) { r in row(r) }
                    if read, found.isEmpty { Text(rows.isEmpty ? "No boards yet." : "No board matches “\(typed)”.").foregroundStyle(Kit.muted) }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a board")
            .navigationTitle(name.map { "Put \($0) on a board" } ?? "Put on a board")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents(Device.isPhone ? [.medium, .large] : [.large])
        .task { await load() }
    }

    private func row(_ r: Row) -> some View {
        Button { pick(r.path) } label: { words(r.name, r.place).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }
            .accessibilityIdentifier("pdf-board-row")
    }

    private func words(_ title: String, _ under: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.nx(.body)).foregroundStyle(Kit.ink).lineLimit(2)
            if !under.isEmpty { Text(under).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1) }
        }
    }

    private func load() async {
        let root = store.folder
        let got: (rows: [Row], first: String?, lately: [String]) = await Task.detached(priority: .userInitiated) {
            let books = Notebook.list(root)
            let rows: [Row] = books.flatMap { nb in nb.allBoards.map { b in Row(path: b.board.path, name: b.board.name, place: b.place) } }
            return (rows, books.first?.path, RecentBoards.list(root))
        }.value
        rows = got.rows
        lately = got.lately.compactMap { p in got.rows.first { $0.path == p } }
        let dir: String = lately.first.map { ($0.path as NSString).deletingLastPathComponent } ?? got.first ?? BoardFormat.notebooks
        home = (dir, dir == BoardFormat.notebooks ? "Notebooks" : (dir as NSString).lastPathComponent)
        read = true
    }

    private func add(in dir: String) {
        do { pick(try NotebookActions().makeBoard(typed.isEmpty ? "New board" : typed, in: dir, store)) } catch {
            dismiss()
            store.toast = NexusStore.Toast(message: "Couldn't make the board: \(error.localizedDescription)")
        }
    }
}

/// The boards a card is on, each at its place there, and the card itself.
private struct PdfCardBoards: View {
    struct Row: Identifiable {
        let id: String
        let title: String
        let place: String
        let board: String
        let spot: SharedBackend.OnBoard.Spot
    }
    let cards: PdfCards
    let card: CardNote
    let boards: [SharedBackend.OnBoard]
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private var rows: [Row] {
        var out: [Row] = []
        for b in boards {
            for (k, s) in b.spots.enumerated() {
                out.append(Row(id: b.path + "|" + s.id, title: b.spots.count > 1 ? "\(b.name) (\(k + 1))" : b.name, place: b.place, board: b.path, spot: s))
            }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(rows) { r in
                        Button { PdfCards.go(r.board, r.spot, store) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.title).font(.nx(.body)).foregroundStyle(Kit.ink)
                                if !r.place.isEmpty { Text(r.place).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("pdf-card-board")
                    }
                } header: { Text(head) }
                Section {
                    Button { cards.sheet = .card(card) } label: { Label("Open its card", systemImage: "note.text") }.accessibilityIdentifier("pdf-card-open")
                }
            }
            .navigationTitle(card.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private var head: String { boards.isEmpty ? "On no board yet" : boards.count == 1 ? "On 1 board" : "On \(boards.count) boards" }
}

/// A card as the Brain keeps it, with the place it was read on top.
struct PdfCardPage: View {
    let card: CardNote
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var item: Brain.Item?
    @State private var gone = false

    var body: some View {
        NavigationStack {
            Group {
                if let item { BrainItemPage(item: item, pages: [], items: []) } else if gone {
                    Text("This card isn’t in your Brain any more.").foregroundStyle(Kit.muted).padding(24)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else { Color.clear }
            }
            .safeAreaInset(edge: .bottom) {
                if !card.sourceWords.isEmpty, card.sourceFile != nil {
                    Button { back() } label: { Label(card.sourceWords, systemImage: "doc.richtext").lineLimit(1).frame(maxWidth: .infinity, minHeight: 32) }
                        .softButton()
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.bar)
                        .accessibilityIdentifier("pdf-card-source")
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .task { await load() }
    }

    private func load() async {
        let root = store.folder, path = card.path
        let text: String? = await Task.detached(priority: .userInitiated) { try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) }.value
        if let text { item = Brain.parseItem(path: path, text: text) } else { gone = true }
    }

    private func back() {
        dismiss()
        let c = card, s = store
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { PdfCards.openSource(of: c, store: s) }
    }
}

import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import NexusCore

/// A notebook's page: the path at the top, the notebooks inside it, then its boards as cards (the board's picture, thumb.png, its name
/// and when it was last edited). New: Blank board · From a PDF · From a photo · From a scan · New notebook. Press and hold a card for
/// Open · Rename · Move to… · Duplicate · Background · Share as PDF · Hand in… · Delete; drag a card onto a notebook (here or in the sidebar) to
/// move it there. On a notebook Schoology fills, Check Schoology asks the G14 for new class boards and grades (ClassMaterialButton.swift).
/// Boards come In order (the notebook's own) or Recent (the last edited first, kept as the laptop's `nexus.notebook.sort`), and the
/// search field finds words on this notebook's boards only (handwriting and typed text, HandwritingIndex), opening a board there.
struct NotebookPage: View {
    let path: String
    let go: (Screen) -> Void
    @Environment(NexusStore.self) private var store
    @State private var actions = NotebookActions()
    @State private var pickingPhoto = false
    @State private var photo: PhotosPickerItem?
    @State private var sharing: SharedFile?
    @State private var handing: HandInModel?
    @State private var handsIn = false
    @AppStorage("nexus.notebook.sort") private var sort = "order"
    /// When each board here was last edited (board.json, tiles, text), for Recent.
    @State private var edits: [String: Date] = [:]
    @State private var query = ""
    /// what only the G14's search by meaning found on this notebook's boards, for `meantFor` (MeaningSearch)
    @State private var meant: [MeaningSearch.Board] = []
    @State private var meantFor = ""
    @State private var indexAsked = false

    var body: some View {
        let _ = store.notebooksVersion
        let tree = store.notebooks()
        let nb = Notebook.find(tree, path)
        let rootColor = tree.first { path == $0.path || path.hasPrefix($0.path + "/") }?.color
        Group {
            if let nb {
                ScrollView {
                    let q = query.trimmingCharacters(in: .whitespaces)
                    if q.isEmpty { content(nb, color: rootColor) } else { found(q) }
                }
                .task(id: query) { await askMeaning() }
                .background(Kit.page)
            } else {
                EmptyNote(title: "This notebook isn't there any more", icon: "book.closed").frame(maxHeight: .infinity)
            }
        }
        .navigationTitle(nb?.name ?? "Notebook")
        .toolbar {
            ToolbarItem(placement: .primaryAction) { newMenu.disabled(nb == nil) }
            ToolbarItem(placement: .primaryAction) { ClassMaterialToolbarButton(path: path) }
        }
        .searchable(text: $query, prompt: "Find in this notebook")
        .autocorrectionDisabled()
        .onChange(of: query) { _, q in
            // the handwriting is read the first time something is looked for here (as Search boards does when it opens)
            if !q.isEmpty && !indexAsked { indexAsked = true; HandwritingIndex.shared.refresh(root: store.folder) }
        }
        .task { handsIn = await HandInModel.there(store.folder) }
        .task(id: path) { await ClassMaterialModel.shared.refresh() }
        .task(id: "\(path)|\(store.notebooksVersion)|\(store.openBoard == nil)") {
            let boards = (Notebook.find(store.notebooks(), path)?.boards ?? []).map(\.path)
            let root = store.folder
            edits = await Task.detached(priority: .utility) { () -> [String: Date] in
                var out: [String: Date] = [:]
                for b in boards { if let d = boardLastEdited(root.appendingPathComponent(b, isDirectory: true)) { out[b] = d } }
                return out
            }.value
        }
        .notebookPrompts(actions, store: store)
        // PDFs dragged in from the Files app beside Nexus: a board each (the way in when the picker opens empty, FilePicker.swift)
        .onDrop(of: [.pdf], isTargeted: nil) { providers in
            let (actions, path, store) = (actions, path, store)
            return FilePicker.dropped(providers) { urls in actions.newBoards(fromPDFs: urls.filter { $0.pathExtension.lowercased() == "pdf" }, in: path, store) }
        }
        .photosPicker(isPresented: $pickingPhoto, selection: $photo, matching: .images)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            Task { @MainActor in
                // shrunk and encoded away from the main thread (a full-size photo froze the page)
                if let data = try? await item.loadTransferable(type: Data.self),
                   let img = await Task.detached(priority: .userInitiated, operation: { BoardImage.prepare(data: data) }).value {
                    actions.newBoard(fromPhoto: img, in: path, store)
                }
            }
        }
        .sheet(item: $sharing) { f in ShareSheet(url: f.url) }
        .sheet(item: $handing) { m in HandInSheet(m: m) }
    }

    private var newMenu: some View {
        Menu {
            Button { actions.ask(.board, in: path) } label: { Label("Blank board", systemImage: "scribble") }
            Button { pickPDFs() } label: { Label("From a PDF…", systemImage: "doc.richtext") }
            Button { pickingPhoto = true } label: { Label("From a photo…", systemImage: "photo") }
            if ScanCamera.isSupported {
                Button { scan() } label: { Label("From a scan…", systemImage: "doc.viewfinder") }
            }
            Divider()
            Button { actions.ask(.notebook, in: path) } label: { Label("New notebook", systemImage: "folder.badge.plus") }
        } label: { Label("New", systemImage: "plus") }
    }

    /// New › From a PDF…: UIKit's Files picker through FilePicker, not SwiftUI's `.fileImporter`. Asked from this menu while it was
    /// still closing, `.fileImporter` opened an empty sheet or none at all on the iPad (Dec 12: "no way to put PDFs in"), and the
    /// picked file was read on the main thread while iCloud fetched it. FilePicker waits for the menu to close, hands back local
    /// copies, and several PDFs at once make a board each.
    private func pickPDFs() {
        HangWatch.note("notebook: From a PDF picker asked")
        let (actions, path, store) = (actions, path, store)
        FilePicker.pick([.pdf]) { urls in
            HangWatch.note("notebook: PDF picker answered, \(urls.count) file(s)")
            actions.newBoards(fromPDFs: urls, in: path, store)
        }
    }

    /// New › From a scan…: the same camera as a board's Scan a handout… (HandoutScan.swift), over whatever is showing.
    private func scan() {
        let (actions, path, store) = (actions, path, store)
        ScanCamera.present(from: nil) { pages in
            if !pages.isEmpty { actions.newBoard(fromScan: pages, in: path, store) }
        }
    }

    @ViewBuilder
    private func content(_ nb: Notebook, color: String?) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            crumbs
            ClassMaterialLine(path: path)
            if !nb.notebooks.isEmpty {
                Text("Notebooks").font(.nx(.headline))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 14)], spacing: 14) {
                    ForEach(nb.notebooks) { sub in NotebookCard(nb: sub, color: color, actions: actions, open: { go(.notebook(sub.path)) }) }
                }
            }
            HStack {
                Text("Boards").font(.nx(.headline))
                Spacer()
                if nb.boards.count > 1 {
                    Picker("Order", selection: $sort) {
                        Text("In order").tag("order")
                        Text("Recent").tag("recent")
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                    .accessibilityIdentifier("nb-sort")
                }
            }
            if nb.boards.isEmpty {
                Text("No boards here yet. New › Blank board starts one.").foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 18)], spacing: 22) {
                    ForEach(shown(nb.boards)) { b in
                        BoardCard(b: b, actions: actions, share: { share(b) }, handIn: handsIn ? { handing = HandInModel(root: store.folder, path: b.path, store: store) } : nil, place: { moved in placeBefore(moved, b, in: nb) })
                    }
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// In order, a board card dropped on another: it goes before that one, and the notebook keeps the order (sections first).
    private func placeBefore(_ moved: String, _ target: Notebook.BoardRef, in nb: Notebook) -> Bool {
        guard sort != "recent", moved != target.path else { return false }
        let list: [String] = nb.boards.map { $0.path }
        guard list.contains(moved) else { return false }
        var rest: [String] = list.filter { $0 != moved }
        guard let i = rest.firstIndex(of: target.path) else { return false }
        rest.insert(moved, at: i)
        var names: [String] = []
        for sub in nb.notebooks { names.append((sub.path as NSString).lastPathComponent) }
        for p in rest { names.append((p as NSString).lastPathComponent) }
        actions.setOrder(path, names, store)
        return true
    }

    /// The boards as the picker asks: the notebook's own order, or the last edited first.
    private func shown(_ boards: [Notebook.BoardRef]) -> [Notebook.BoardRef] {
        guard sort == "recent" else { return boards }
        var keyed: [Keyed] = []
        for (i, b) in boards.enumerated() {
            let when: Date = edits[b.path] ?? Date.distantPast
            keyed.append(Keyed(at: i, when: when, board: b))
        }
        keyed.sort(by: NotebookPage.newerFirst)
        return keyed.map { $0.board }
    }

    private struct Keyed {
        var at: Int
        var when: Date
        var board: Notebook.BoardRef
    }

    private static func newerFirst(_ x: Keyed, _ y: Keyed) -> Bool {
        if x.when != y.when { return x.when > y.when }
        return x.at < y.at
    }

    /// Find in this notebook: the lines on its boards (and the boards in notebooks inside it) that hold every word, each board's
    /// together; a line opens its board there.
    @ViewBuilder
    private func found(_ q: String) -> some View {
        let index = HandwritingIndex.shared
        let words = q.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let inside: String = path + "/"
        let groups = BoardSearchView.grouped(index.search(q).filter { $0.boardPath.hasPrefix(inside) })
        let byMeaning = meantFor == q ? meant.filter { m in !groups.contains { $0.hits.first?.boardPath == m.path } } : []
        VStack(alignment: .leading, spacing: 18) {
            if groups.isEmpty && byMeaning.isEmpty {
                Text(index.isIndexing ? "Still reading the handwriting: “\(q)” may turn up." : "Nothing in this notebook has “\(q)” on it.")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("nb-find-none")
            }
            ForEach(groups) { g in
                VStack(alignment: .leading, spacing: 6) {
                    Text(g.name).font(.nx(.headline))
                    ForEach(g.hits) { hit in
                        Button { store.openBoard = .init(path: hit.boardPath, focus: hit.box) } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Image(systemName: hit.typed ? "textformat" : "scribble").foregroundStyle(.secondary).frame(width: 20)
                                BoardSearchView.highlighted(hit.text, words: words)
                                    .foregroundStyle(.primary)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(12)
                            .background(Kit.rests, in: RoundedRectangle(cornerRadius: 10))
                            .contentShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("nb-find-hit")
                    }
                }
            }
            if !byMeaning.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Found by meaning").font(.nx(.headline))
                    ForEach(byMeaning, id: \.path) { m in
                        Button { store.openBoard = .init(path: m.path, focus: nil) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "sparkle.magnifyingglass").foregroundStyle(.secondary).frame(width: 20)
                                Text(m.title).foregroundStyle(.primary)
                                Text("by meaning").font(.nx(.caption)).foregroundStyle(.secondary)
                                Spacer(minLength: 0)
                            }
                            .padding(12)
                            .background(Kit.rests, in: RoundedRectangle(cornerRadius: 10))
                            .contentShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("nb-find-meaning")
                        .accessibilityLabel("\(m.title), by meaning")
                    }
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Find in this notebook asks the G14's search by meaning too (as the laptop's folder Find, Dec 16-17 2026), a moment after
    /// typing stops: a board whose words don't hold the question but whose meaning does.
    private func askMeaning() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 3 else { meant = []; meantFor = ""; return }
        try? await Task.sleep(for: .milliseconds(300))
        if Task.isCancelled { return }
        let v = await MeaningSearch.ask(q, limit: 8, kinds: ["board", "pdf"])
        if Task.isCancelled { return }
        meant = MeaningSearch.boards(v, in: path)
        meantFor = q
    }

    /// Notebooks › School › Chem: each part but the last opens that notebook.
    private var crumbs: some View {
        let parts = path.split(separator: "/").map(String.init)
        return HStack(spacing: 6) {
            ForEach(parts.indices, id: \.self) { i in
                if i > 0 { Image(systemName: "chevron.right").font(.nx(.caption2)).foregroundStyle(.tertiary) }
                let p = parts[0...i].joined(separator: "/")
                let name = i == 0 ? "Notebooks" : parts[i]
                if i == 0 || i == parts.count - 1 {
                    Text(name).foregroundStyle(i == 0 ? .secondary : .primary)
                } else {
                    Button(name) { go(.notebook(p)) }
                }
            }
        }
        .font(.nx(.subheadline))
    }

    private func share(_ b: Notebook.BoardRef) {
        if let url = BoardExport.pdf(root: store.folder, path: b.path) { sharing = SharedFile(url: url) }
        else { actions.problem = "There is nothing on “\(b.name)” to share yet." }
    }
}

struct SharedFile: Identifiable {
    let id = UUID()
    let url: URL
}

/// A notebook inside the page's notebook: the picture of the board inside it drawn last (as the laptop's tiles), its name and count.
struct NotebookCard: View {
    let nb: Notebook
    let color: String?
    @Bindable var actions: NotebookActions
    let open: () -> Void
    @Environment(NexusStore.self) private var store
    @State private var cover: UIImage?

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                if let cover {
                    Image(uiImage: cover)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 64, height: 48, alignment: .topLeading)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(alignment: .leading) {
                            Rectangle().fill(color.map { Color(uiColor: InkConvert.color($0)) } ?? Color.accentColor).frame(width: 4)
                        }
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(uiColor: .separator)))
                } else {
                    Image(systemName: "book.closed.fill")
                        .font(.nx(.title2))
                        .foregroundStyle(color.map { Color(uiColor: InkConvert.color($0)) } ?? Color.accentColor)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(nb.name).font(.nx(.subheadline, .medium)).lineLimit(1)
                    let n = nb.allBoards.count
                    Text(n == 1 ? "1 board" : "\(n) boards").font(.nx(.caption)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .contextMenu { NotebookMenu(nb: nb, actions: actions) }
        .dropDestination(for: String.self) { paths, _ in actions.move(paths, into: nb.path, store) }
        .task(id: "\(nb.path)|\(store.notebooksVersion)|\(store.openBoard == nil)") {
            let boards: [String] = nb.allBoards.map { $0.board.path }
            let root = store.folder
            cover = await Task.detached(priority: .utility) { NotebookCard.newestThumb(root, boards) }.value
        }
    }

    /// The picture (thumb.png) of the board drawn last among `boards`, by the picture's own time.
    nonisolated static func newestThumb(_ root: URL, _ boards: [String]) -> UIImage? {
        var best: URL?
        var bestAt = Date.distantPast
        for b in boards {
            let u = root.appendingPathComponent(b, isDirectory: true).appendingPathComponent(BoardThumb.file)
            guard let at = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else { continue }
            if at > bestAt { bestAt = at; best = u }
        }
        return best.flatMap { UIImage(contentsOfFile: $0.path) }
    }
}

/// A board's card: its picture, name and when it was last edited.
struct BoardCard: View {
    let b: Notebook.BoardRef
    @Bindable var actions: NotebookActions
    let share: () -> Void
    var handIn: (() -> Void)?
    /// Another board of this notebook dropped on this card (In order): put it before this one; false when it can't go there.
    var place: ((String) -> Bool)? = nil
    @Environment(NexusStore.self) private var store
    @State private var thumb: UIImage?
    @State private var edited: Date?

    var body: some View {
        Button { store.openBoard = .init(path: b.path, focus: nil) } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    Color.white
                    if let thumb {
                        Image(uiImage: thumb).resizable().scaledToFill()
                    } else {
                        Image(systemName: "scribble").font(.nx(.largeTitle)).foregroundStyle(.quaternary)
                    }
                }
                .aspectRatio(4 / 3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(uiColor: .separator)))
                Text(b.name).font(.nx(.subheadline, .medium)).lineLimit(1)
                Text(edited.map { "Edited " + $0.formatted(.relative(presentation: .named)) } ?? " ")
                    .font(.nx(.caption)).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .draggable(b.path)
        .dropDestination(for: String.self) { paths, _ in
            guard let place, let moved = paths.first else { return false }
            return place(moved)
        }
        .contextMenu {
            Button { store.openBoard = .init(path: b.path, focus: nil) } label: { Label("Open", systemImage: "arrow.up.right.square") }
            NewWindowButton(start: .board(b.path))
            PinButton(path: b.path)
            Button { actions.ask(.rename, in: b.path, name: b.name) } label: { Label("Rename…", systemImage: "pencil") }
            Button { actions.moving = b.path } label: { Label("Move to…", systemImage: "folder") }
            Button { actions.duplicate(b, store) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
            Menu {
                ForEach(Paper.Kind.allCases, id: \.self) { k in
                    Button(k.rawValue.prefix(1).uppercased() + k.rawValue.dropFirst()) { actions.setPaper(b, k, store) }
                }
            } label: { Label("Background", systemImage: "squareshape.split.3x3") }
            Button(action: share) { Label("Share as PDF", systemImage: "square.and.arrow.up") }
            if let handIn { Button(action: handIn) { Label("Hand in…", systemImage: "checklist") } }
            Divider()
            Button(role: .destructive) { actions.removing = b } label: { Label("Delete…", systemImage: "trash") }
        }
        .task(id: "\(b.path)|\(store.openBoard == nil)|\(store.notebooksVersion)") {
            let board = store.folder.appendingPathComponent(b.path, isDirectory: true)
            let (img, when) = await Task.detached(priority: .utility) { () -> (UIImage?, Date?) in
                (UIImage(contentsOfFile: board.appendingPathComponent(BoardThumb.file).path), boardLastEdited(board))
            }.value
            thumb = img
            edited = when
        }
    }
}

/// The newest of board.json, its tiles and its text files.
func boardLastEdited(_ board: URL) -> Date? {
    let fm = FileManager.default
    var urls = [board.appendingPathComponent("board.json")]
    for d in ["tiles", "text"] {
        urls += (try? fm.contentsOfDirectory(at: board.appendingPathComponent(d), includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    }
    return urls.compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }.max()
}

/// The share sheet for a file.
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}


import SwiftUI
import PhotosUI
import NexusCore

/// A class's Notebooks (Dec 28 2026, the laptop's ClassPage.tsx): its notebooks at the left, its pages as pictures, the last ones
/// first. A tap on a page opens the board; a notebook's own page (its sections, its order, search in the ink) is Open the notebook.
struct ClassNotebooks: View {
    let workstream: Workstream
    let notebooks: [String]
    let actions: NotebookActions
    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    @Environment(\.space) private var space
    /// nil until the first read
    @State private var pages: [ClassPages.Item]?
    @State private var opened: ClassPages.Item?
    @State private var panes = PanesState()
    @State private var find = ""
    @State private var by = "newest"
    @State private var width: CGFloat = 0
    /// the notebook a photo goes into, while it is picked
    @State private var photoInto = ""
    @State private var pickingPhoto = false
    @State private var photo: PhotosPickerItem?

    private static let loose = "loose"
    private var key: String { workstream.id + "/notebooks" }
    private var here: String {
        let at = ClassPicks.shared.at[key] ?? "all"
        return notebooks.contains(at) || (at == Self.loose && looseCount > 0) ? at : "all"
    }
    private var picked: String? { notebooks.contains(here) ? here : nil }
    private var looseCount: Int { (pages ?? []).filter { $0.notebook == nil }.count }
    private var tint: Color { store.color(workstream: workstream.id) }
    private var locked: Bool { store.snapshot.readOnlyReason != nil }
    private var words: String { find.trimmingCharacters(in: .whitespaces) }
    private var readKey: String { "\(workstream.id)|\(notebooks.joined(separator: "|"))|\(store.notebooksVersion)|\(store.openBoard == nil)" }

    var body: some View {
        Panes(picked: .constant(String?.none), state: $panes) { page } side: { _ in EmptyView() } left: { left }
            .toolbar { if !Device.isPhone { ToolbarItem(placement: .primaryAction) { newPage } } }
            .classOpens($opened)
            .task(id: readKey) { await read() }
            .photosPicker(isPresented: $pickingPhoto, selection: $photo, matching: .images)
            .onChange(of: photo) { _, p in if let p { photo = nil; take(p) } }
            // PDFs dragged in from the Files app: a page each, in the notebook he is in
            .onDrop(of: [.pdf], isTargeted: nil, perform: dropped)
    }

    private func read() async {
        ClassPages.seed(workstream, store)
        let r = await ClassPages.read(workstream, notebooks: notebooks, root: store.folder)
        if !Task.isCancelled { pages = r.pages }
    }

    private func name(_ path: String) -> String { (path as NSString).lastPathComponent }
    private func openNotebook(_ path: String) { pushPage?(.notebook(path)) }

    // MARK: the left

    private var choices: [ClassChoice] {
        let all = pages ?? []
        var c = [ClassChoice(id: "all", name: "Everything", symbol: "square.grid.2x2", count: pages?.count)]
        c += notebooks.map { nb in ClassChoice(id: nb, name: name(nb), symbol: "book.closed", count: pages == nil ? nil : all.filter { $0.notebook == nb }.count) }
        if looseCount > 0 && !notebooks.isEmpty { c.append(ClassChoice(id: Self.loose, name: "Loose pages", symbol: "doc", count: looseCount)) }
        return c
    }

    private func pick(_ id: String) {
        ClassPicks.shared.at[key] = id
        panes.showLeft = false
    }

    private var left: some View { ClassChoices(choices: choices, picked: here, pick: pick) { EmptyView() } }

    // MARK: the page

    private var page: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ClassLine(choices: choices, picked: here, pick: pick, panes: $panes, find: $find, prompt: "Find in your notes") { EmptyView() }
                if Device.isPhone { newPage.padding(.trailing, space.colPad) }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: space.partGap) {
                    if let pages { sections(shown(pages)) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .padding(.horizontal, space.colPad)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.immediately)
            .accessibilityIdentifier("class-pages")
        }
    }

    private func shown(_ pages: [ClassPages.Item]) -> [ClassPages.Item] {
        pages.filter { p in
            (here == "all" || (p.notebook ?? Self.loose) == here) && (words.isEmpty || ClassFolder.has(name: p.name, path: p.path, find: words))
        }
    }

    private var across: Int { ClassTiles.across(width, space) }
    private var plain: Bool { here == "all" && words.isEmpty }

    @ViewBuilder private func sections(_ shown: [ClassPages.Item]) -> some View {
        // the last ones on a line of their own, when there is more than that line
        let jump = plain && by == "newest" && shown.count > across ? Array(shown.prefix(across)) : []
        let rest = Array(shown.dropFirst(jump.count))
        if !jump.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ClassHead(title: "Jump back in") { EmptyView() }
                tiles(jump)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("jump-back-in")
        }
        if !rest.isEmpty || picked != nil {
            VStack(alignment: .leading, spacing: 6) {
                ClassHead(title: title(jumped: !jump.isEmpty), count: plain || shown.isEmpty ? nil : shown.count) { trail }
                if plain && by == "notebook" { groups(rest) } else { tiles(rest).id(here) }
            }
        }
        if shown.isEmpty { nothing }
        if !words.isEmpty { inside }
    }

    private func tiles(_ items: [ClassPages.Item]) -> some View {
        ClassTiles(items: items, across: across, actions: actions, tint: tint) { opened = $0 }
    }

    private func title(jumped: Bool) -> String {
        if !words.isEmpty { return "Found" }
        if let picked { return name(picked) }
        return here == Self.loose ? "Loose pages" : jumped ? "Earlier" : "Pages"
    }

    @ViewBuilder private var trail: some View {
        if let picked {
            Button { openNotebook(picked) } label: {
                HStack(spacing: 4) { Text("Open the notebook"); Image(systemName: "chevron.right").font(.nx(size: 11, .semibold)) }
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("class-notebook-open")
        } else if plain && !notebooks.isEmpty && choices.count > 2 {
            KitSwitch(items: [("newest", "Newest"), ("notebook", "By notebook")], selection: $by)
        }
    }

    private func groups(_ items: [ClassPages.Item]) -> some View {
        let all: [(id: String, items: [ClassPages.Item])] = (notebooks + [Self.loose]).map { g in (g, items.filter { ($0.notebook ?? Self.loose) == g }) }
        return VStack(alignment: .leading, spacing: space.partGap) {
            ForEach(all.filter { !$0.items.isEmpty }, id: \.id) { g in
                VStack(alignment: .leading, spacing: 4) {
                    groupHead(g.id, g.items.count)
                    tiles(g.items)
                }
            }
        }
    }

    @ViewBuilder private func groupHead(_ id: String, _ n: Int) -> some View {
        let line = HStack(spacing: 8) {
            Text(id == Self.loose ? "Loose pages" : name(id)).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
            Text("\(n)").font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted)
            if id != Self.loose { Image(systemName: "chevron.right").font(.nx(size: 11, .semibold)).foregroundStyle(Kit.faint) }
        }
        .frame(minHeight: 44).contentShape(Rectangle())
        if id == Self.loose { line } else {
            Button { openNotebook(id) } label: { line }.buttonStyle(.plain).accessibilityHint("Opens the notebook")
        }
    }

    private var nothing: some View {
        let said: String = if !words.isEmpty { "No page here is called “\(words)”." }
            else if picked != nil { "Nothing in this notebook yet. New page starts one." }
            else if notebooks.isEmpty { "No notebook is named for \(workstream.name) yet. New page makes one first." }
            else { "No pages yet. New page starts one." }
        return VStack(alignment: .leading, spacing: 0) {
            Text(said).font(.nx(.callout)).foregroundStyle(Kit.muted).padding(.vertical, 12).accessibilityIdentifier("class-nothing")
            if notebooks.isEmpty && words.isEmpty {
                Button { actions.oneNote = workstream } label: {
                    Text("Import one from OneNote").font(.nx(.callout, .medium)).foregroundStyle(locked ? Kit.faint : Theme.accent)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(locked)
                .accessibilityIdentifier("nb-import-onenote")
            }
        }
    }

    /// Find looks at the names only: what is written on the pages is found on the notebook's own page, or in Search boards
    private var inside: some View {
        Button { if let one = picked ?? (notebooks.count == 1 ? notebooks[0] : nil) { openNotebook(one) } else { pushPage?(.boardSearch) } } label: {
            Label("Look for words on the pages", systemImage: "text.magnifyingglass").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("class-find-inside")
    }

    // MARK: New page

    /// the notebook a new page goes in without asking
    private var target: String? { picked ?? (notebooks.count == 1 ? notebooks[0] : nil) }

    private var newPage: some View {
        Menu {
            if let target { ways(target) } else if notebooks.isEmpty {
                Button { actions.ask(.notebook, in: BoardFormat.notebooks, name: workstream.name) } label: { Label("New notebook…", systemImage: "folder.badge.plus") }
            } else {
                ForEach(notebooks, id: \.self) { nb in Menu { ways(nb) } label: { Label(name(nb), systemImage: "book.closed") } }
            }
        } label: {
            if Device.isPhone { phoneNew } else { Label("New page", systemImage: "square.and.pencil").labelStyle(.titleAndIcon) }
        }
        .disabled(locked)
        .accessibilityLabel("New page")
        .accessibilityIdentifier("class-new-page")
    }

    private var phoneNew: some View {
        Image(systemName: "square.and.pencil").font(.nx(.callout, .medium)).foregroundStyle(Kit.onAccent)
            .frame(width: max(40, space.tap), height: max(36, space.tap))
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
    }

    /// the ways a notebook's own page makes a board (NotebookPage's New)
    @ViewBuilder private func ways(_ nb: String) -> some View {
        Button { actions.ask(.board, in: nb) } label: { Label("Blank page", systemImage: "scribble") }
        Button { pickPDFs(nb) } label: { Label("From a PDF…", systemImage: "doc.richtext") }
        Button { photoInto = nb; pickingPhoto = true } label: { Label("From a photo…", systemImage: "photo") }
        if ScanCamera.isSupported { Button { scan(nb) } label: { Label("From a scan…", systemImage: "doc.viewfinder") } }
        Divider()
        Button { actions.ask(.notebook, in: nb) } label: { Label("New notebook in \(name(nb))", systemImage: "folder.badge.plus") }
    }

    private func pickPDFs(_ nb: String) {
        let (actions, store) = (actions, store)
        FilePicker.pick([.pdf]) { actions.newBoards(fromPDFs: $0, in: nb, store) }
    }

    private func scan(_ nb: String) {
        let (actions, store) = (actions, store)
        ScanCamera.present(from: nil) { if !$0.isEmpty { actions.newBoard(fromScan: $0, in: nb, store) } }
    }

    private func take(_ p: PhotosPickerItem) {
        let nb = photoInto
        Task { @MainActor in
            // shrunk and encoded away from the main thread (as NotebookPage)
            if let data = try? await p.loadTransferable(type: Data.self),
               let img = await Task.detached(priority: .userInitiated, operation: { BoardImage.prepare(data: data) }).value {
                actions.newBoard(fromPhoto: img, in: nb, store)
            }
        }
    }

    private func dropped(_ providers: [NSItemProvider]) -> Bool {
        guard let nb = target, !locked else { return false }
        let (actions, store) = (actions, store)
        return FilePicker.dropped(providers) { urls in actions.newBoards(fromPDFs: urls.filter { $0.pathExtension.lowercased() == "pdf" }, in: nb, store) }
    }
}

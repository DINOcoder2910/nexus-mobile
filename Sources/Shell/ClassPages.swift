import SwiftUI
import PDFKit
import ImageIO
import NexusCore

/// A class's pages and files with when each was last touched, newest first: Home's line of pictures, Notebooks and Files read the same.
enum ClassPages {
    struct Item: Identifiable, Hashable, Sendable {
        /// board, pdf, image, doc, note, sheet, audio, video or file (the laptop's FileItem.kind)
        var kind: String
        var name: String
        var path: String
        var edited: Date
        /// the notebook of the class a page is in; nil: a loose page, or a file
        var notebook: String?
        /// a file in the class's study folder
        var study = false
        var id: String { path }
        var isPage: Bool { kind == "board" }

        init(kind: String, name: String, path: String, edited: Date, notebook: String? = nil, study: Bool = false) {
            self.kind = kind; self.name = name; self.path = path; self.edited = edited; self.notebook = notebook; self.study = study
        }
        fileprivate init(_ e: ClassFolder.Entry) {
            self.init(kind: e.kind, name: e.name, path: e.path, edited: e.edited, notebook: e.notebook, study: e.study)
        }
    }
    struct Read: Hashable, Sendable {
        var pages: [Item] = []
        var files: [Item] = []
    }
    /// off the main thread; `notebooks` are the class's own (SubjectNotebooks.match)
    static func read(_ w: Workstream, notebooks: [String], root: URL) async -> Read {
        let folder = w.folder
        return await Task.detached(priority: .userInitiated) {
            Read(pages: ClassFolder.pages(root, folder: folder, notebooks: notebooks).map(Item.init),
                 files: ClassFolder.files(root, folder: folder).map(Item.init))
        }.value
    }

    static func symbol(_ kind: String) -> String {
        switch kind {
        case "board": return "scribble.variable"
        case "pdf": return "doc.richtext"
        case "image": return "photo"
        case "doc", "note": return "doc.text"
        case "sheet": return "tablecells"
        case "audio": return "waveform"
        case "video": return "film"
        case "media": return "play.rectangle"
        default: return "doc"
        }
    }

    /// Copies picked or dropped files into a folder of his, under a free name where one is taken (as FilesView does into its own).
    @MainActor
    static func bringIn(_ urls: [URL], into folder: String, _ store: NexusStore) {
        let dir = store.folder.appendingPathComponent(folder, isDirectory: true)
        var used = Set(NotebookActions.names(in: dir).map { $0.lowercased() })
        var touched: [String] = []
        for u in urls {
            let ours = u.startAccessingSecurityScopedResource()
            defer { if ours { u.stopAccessingSecurityScopedResource() } }
            let ext = u.pathExtension, stem = u.deletingPathExtension().lastPathComponent
            var name = u.lastPathComponent
            var n = 2
            while used.contains(name.lowercased()) { name = ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)"; n += 1 }
            used.insert(name.lowercased())
            do {
                try FileManager.default.copyItem(at: u, to: dir.appendingPathComponent(name))
                touched.append(folder + "/" + name)
            } catch { store.problem = "Couldn't bring in “\(u.lastPathComponent)”: \(error.localizedDescription)" }
        }
        guard !touched.isEmpty else { return }
        store.boardsChanged(listChanged: true, touched: touched)
        store.toast = .init(message: touched.count == 1 ? "Brought in “\((touched[0] as NSString).lastPathComponent)”" : "Brought in \(touched.count) files")
    }
}

/// What is picked at the left of a class's Notebooks and Files, kept while the app is open (the laptop's useChosen).
@Observable
final class ClassPicks {
    static let shared = ClassPicks()
    var at: [String: String] = [:]
}

// MARK: for the UI tests

extension ClassPages {
    /// `-NexusTestClassPages` (UITests/ClassPagesTests): two notebooks of the class, a loose page, and a file of most kinds.
    @MainActor
    static func seed(_ w: Workstream, _ store: NexusStore) {
        guard ProcessInfo.processInfo.arguments.contains("-NexusTestClassPages") else { return }
        let root = store.folder, fm = FileManager.default
        let books = [BoardFormat.notebooks + "/" + w.name, BoardFormat.notebooks + "/" + w.name + " notes"] // (both are the class's by name: SubjectNotebooks)
        guard !fm.fileExists(atPath: root.appendingPathComponent(books[1]).path) else { return }
        func put(_ rel: String, _ data: Data, hours: Double) {
            let u = root.appendingPathComponent(rel)
            try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: u)
            try? fm.setAttributes([.modificationDate: Date().addingTimeInterval(-hours * 3600)], ofItemAtPath: u.path)
        }
        let paper = CGRect(x: 0, y: 0, width: 480, height: 360)
        let picture = UIGraphicsImageRenderer(bounds: paper).pngData { c in
            UIColor.white.setFill(); c.fill(paper)
            UIColor.systemTeal.setFill(); c.fill(CGRect(x: 24, y: 28, width: 130, height: 8))
            UIColor.darkGray.setFill()
            for i in 0..<9 { c.fill(CGRect(x: 24, y: 64 + i * 30, width: 420 - (i * 53) % 150, height: 3)) }
        }
        let names = ["Titration notes", "Buffers", "Cells and electrodes", "Acid strength", "Indicators", "Half equations", "Week 1", "Week 2", "Organic, first shapes"]
        for (i, n) in names.enumerated() {
            let at = books[i % 4 == 3 ? 1 : 0] + "/" + n + ".board"
            put(at + "/board.json", Data(BoardFormat.boardJSON().utf8), hours: Double(i * i) * 3)
            if i % 3 != 1 { put(at + "/" + BoardThumb.file, picture, hours: 0) }
        }
        put(w.folder + "/Loose page.board/board.json", Data(BoardFormat.boardJSON().utf8), hours: 30)
        let pdf = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 420, height: 594)).pdfData { c in
            c.beginPage()
            ("Mock paper" as NSString).draw(at: CGPoint(x: 40, y: 50), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 28)])
        }
        put(w.folder + "/Papers/Mock paper.pdf", pdf, hours: 2)
        put(w.folder + "/Flame test.png", picture, hours: 26)
        put(w.folder + "/Lab results.csv", Data("a,b\n1,2\n".utf8), hours: 50)
        put(w.folder + "/Essay plan.txt", Data("Plan".utf8), hours: 90)
        put(w.folder + "/study/Guide.pdf", pdf, hours: 9)
        store.boardsChanged(listChanged: true)
    }
}

// MARK: a tile

/// The tiles' pictures, made one at a time away from the main thread and kept while the app runs.
private actor ClassPictures {
    static let shared = ClassPictures()
    private let kept: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 200; return c }()

    func picture(_ kind: String, _ file: String) -> UIImage? {
        guard !Task.isCancelled, let stamp = FolderScan.stamp(file) else { return nil }
        let key = "\(file)|\(stamp)" as NSString
        if let p = kept.object(forKey: key) { return p }
        let made: UIImage?
        switch kind {
        case "board": made = UIImage(contentsOfFile: file)?.preparingForDisplay()
        case "pdf": made = PDFDocument(url: URL(fileURLWithPath: file))?.page(at: 0)?.thumbnail(of: CGSize(width: 480, height: 640), for: .cropBox)
        default: made = Self.small(URL(fileURLWithPath: file))
        }
        if let made { kept.setObject(made, forKey: key) }
        return made
    }

    private static func small(_ u: URL) -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: 480]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary).map { UIImage(cgImage: $0) }
    }
}

/// One page or file: its picture, its name and when it was touched.
struct ClassTile: View {
    let item: ClassPages.Item
    let actions: NotebookActions
    /// the class's colour, in the lines of a page with nothing on it yet
    var tint: Color = Theme.accent
    let open: (ClassPages.Item) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    @State private var picture: UIImage?
    @State private var sharing: SharedFile?
    @State private var linked = false
    @State private var smaller: SmallerAsk?
    @State private var deleting = false

    init(item: ClassPages.Item, actions: NotebookActions, tint: Color = Theme.accent, open: @escaping (ClassPages.Item) -> Void) {
        self.item = item; self.actions = actions; self.tint = tint; self.open = open
    }

    private var url: URL { store.folder.appendingPathComponent(item.path, isDirectory: item.isPage) }
    private var pictured: Bool { ["board", "pdf", "image"].contains(item.kind) }

    var body: some View {
        Button { open(item) } label: { face }
            .buttonStyle(.plain)
            .modifier(TileDrag(path: item.isPage ? item.path : nil))
            .contextMenu { if item.isPage { pageMenu } else { fileMenu } }
            .task(id: "\(item.path)|\(item.edited.timeIntervalSince1970)|\(store.openBoard == nil)") { await draw() }
            .modifier(TileSheets(item: item, sharing: $sharing, linked: $linked, smaller: $smaller, deleting: $deleting))
            .accessibilityLabel("\(item.name), \(edited)")
            .accessibilityIdentifier((item.isPage ? "page-" : "class-file-") + item.name)
    }

    private var edited: String { "Edited " + ClassFolder.when(item.edited) }

    private var face: some View {
        VStack(alignment: .leading, spacing: 2) {
            paper.padding(.bottom, 6)
            Text(item.name).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).lineLimit(1).truncationMode(.middle)
            Text(edited).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var paper: some View {
        let shape = RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous)
        return Kit.rests
            .aspectRatio(4 / 3, contentMode: .fit)
            .overlay(alignment: .top) {
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFill().allowsHitTesting(false)
                } else if ["board", "pdf", "doc", "note"].contains(item.kind) {
                    QuietPaper(tint: item.isPage ? tint : nil)
                } else {
                    Image(systemName: ClassPages.symbol(item.kind)).font(.nx(.title)).foregroundStyle(Kit.faint).frame(maxHeight: .infinity)
                }
            }
            .overlay(alignment: .bottomLeading) { if !item.isPage { ending } }
            .clipShape(shape)
            .overlay { shape.strokeBorder(Kit.line).allowsHitTesting(false) }
    }

    @ViewBuilder private var ending: some View {
        let e = (item.name as NSString).pathExtension.uppercased()
        if !e.isEmpty {
            Text(e).font(.nx(.caption2, .medium)).foregroundStyle(Kit.muted)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                .padding(8)
        }
    }

    private func draw() async {
        guard pictured else { return }
        let file = item.isPage ? url.appendingPathComponent(BoardThumb.file).path : url.path
        let p = await ClassPictures.shared.picture(item.kind, file)
        if !Task.isCancelled { picture = p }
    }

    // MARK: held

    /// a board card's own menu (BoardCard, NotebookPage.swift)
    @ViewBuilder private var pageMenu: some View {
        let b = Notebook.BoardRef(name: item.name, path: item.path)
        Button { open(item) } label: { Label("Open", systemImage: "arrow.up.right.square") }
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
        Button { share(b) } label: { Label("Share as PDF", systemImage: "square.and.arrow.up") }
        Divider()
        Button(role: .destructive) { actions.removing = b } label: { Label("Delete…", systemImage: "trash") }
    }

    private func share(_ b: Notebook.BoardRef) {
        if let u = BoardExport.pdf(root: store.folder, path: b.path) { sharing = SharedFile(url: u) } else { actions.problem = "There is nothing on “\(b.name)” to share yet." }
    }

    /// a file's row in Files (FileItems); its name is changed there, in its folder
    @ViewBuilder private var fileMenu: some View {
        Button { open(item) } label: { Label("Open", systemImage: "arrow.up.forward.square") }
        FileItems(url: url, rel: item.path, linked: { linked = true }, smaller: { smaller = $0 })
        if let pushPage {
            Button { pushPage(.files((item.path as NSString).deletingLastPathComponent)) } label: { Label("Show in its folder", systemImage: "folder") }
        }
        Button(role: .destructive) { deleting = true } label: { Label("Delete…", systemImage: "trash") }
            .disabled(store.snapshot.readOnlyReason != nil)
    }
}

/// A page can be dragged onto a notebook, as a board's card.
private struct TileDrag: ViewModifier {
    let path: String?
    @ViewBuilder func body(content: Content) -> some View {
        if let path { content.draggable(path) } else { content }
    }
}

private struct TileSheets: ViewModifier {
    let item: ClassPages.Item
    @Binding var sharing: SharedFile?
    @Binding var linked: Bool
    @Binding var smaller: SmallerAsk?
    @Binding var deleting: Bool
    @Environment(NexusStore.self) private var store

    func body(content: Content) -> some View {
        content
            .sheet(item: $sharing) { ShareSheet(url: $0.url) }
            .sheet(isPresented: $linked) { LinkedSheet(path: item.path) { linked = false } }
            .sheet(item: $smaller) { SmallerSheet(ask: $0) }
            .confirmationDialog("Delete “\(item.name)”?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Delete", role: .destructive, action: delete)
            } message: {
                Text("It goes to the bin in this \(Device.name)'s Nexus folder (.trash), and away from your other devices when they sync.")
            }
    }

    private func delete() {
        do {
            try FilesBin.put(item.path, store)
            store.notebooksVersion += 1 // (the pages that list it read again)
            store.toast = .init(message: "Moved “\(item.name)” to the bin")
        } catch { store.problem = "Couldn't delete it: \(error.localizedDescription)" }
    }
}

/// A sheet with a few resting lines: a page nothing is written on yet (two lines in the class's colour), or a file with no picture.
private struct QuietPaper: View {
    let tint: Color?

    var body: some View {
        GeometryReader { g in
            VStack(spacing: g.size.height * 0.055) {
                line(0.62, g, false)
                line(0.46, g, true)
                line(0.7, g, false)
                line(0.4, g, true)
                line(0.52, g, false)
            }
            .frame(width: g.size.width)
            .padding(.top, g.size.height * 0.17)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func line(_ part: CGFloat, _ g: GeometryProxy, _ coloured: Bool) -> some View {
        Capsule().fill(coloured ? tint?.opacity(0.5) ?? Kit.selected : Kit.selected).frame(width: g.size.width * part, height: 2)
    }
}

// MARK: opening

private struct ClassOpens: ViewModifier {
    @Binding var item: ClassPages.Item?
    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    @State private var file: String?

    func body(content: Content) -> some View {
        content
            .opensFiles($file, go: { pushPage?($0) })
            .onChange(of: item) { _, it in
                guard let it else { return }
                item = nil
                if it.isPage { store.openBoard = .init(path: it.path, focus: nil); return }
                // (a book is a page of the stack's path: one a pushed page adds itself doesn't last on the iPad, docs/ci-lessons.md)
                if BookPage.opens(it.path), let pushPage { pushPage(.book(it.path, nil, nil)) } else { file = it.path }
            }
    }
}

extension View {
    /// what a tapped tile opens (a page as a board, a PDF, a book, a picture...): put once on the screen that holds the tiles
    func classOpens(_ item: Binding<ClassPages.Item?>) -> some View { modifier(ClassOpens(item: item)) }
}

// MARK: what Notebooks and Files share

/// One choice at the left.
struct ClassChoice: Identifiable, Equatable {
    let id: String
    let name: String
    let symbol: String
    var count: Int?
}

/// The choices as the left column, and as its sheet when that is folded away.
struct ClassChoices<Foot: View>: View {
    let choices: [ClassChoice]
    let picked: String
    let pick: (String) -> Void
    @ViewBuilder let foot: Foot
    @Environment(\.space) private var space

    var body: some View {
        ScrollView {
            VStack(spacing: 2) {
                ForEach(choices) { c in
                    Button { pick(c.id) } label: { ClassChoiceRow(choice: c, on: c.id == picked) }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(c.id == picked ? .isSelected : [])
                        .accessibilityIdentifier("class-pick-\(c.id)")
                }
                foot
            }
            .padding(.horizontal, max(8, space.colPad - 12))
            .padding(.vertical, space.colPad - 4)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("class-choices")
    }
}

struct ClassChoiceRow: View {
    let choice: ClassChoice
    var on = false
    @Environment(\.space) private var space

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: choice.symbol).font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(width: 20)
            Text(choice.name).font(.nx(.subheadline, on ? .medium : .regular)).foregroundStyle(Kit.ink).lineLimit(1)
            Spacer(minLength: 8)
            if let n = choice.count { Text("\(n)").font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted) }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: space.row)
        .background(on ? Kit.selected : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .contentShape(Rectangle())
    }
}

/// The line over the tiles: the choice he is on where the left column has no room (a sheet on the iPad, a menu on the iPhone), and Find.
struct ClassLine<More: View>: View {
    let choices: [ClassChoice]
    let picked: String
    let pick: (String) -> Void
    @Binding var panes: PanesState
    @Binding var find: String
    let prompt: String
    /// the iPhone's menu ends with these
    @ViewBuilder let more: More
    @Environment(\.space) private var space
    @FocusState private var typing: Bool

    private var here: ClassChoice? { choices.first { $0.id == picked } }

    var body: some View {
        HStack(spacing: 10) {
            if Device.isPhone { menu } else if panes.leftFolded { sheetButton }
            field
        }
        .padding(.horizontal, space.colPad)
        .padding(.vertical, 8)
    }

    private var label: some View {
        HStack(spacing: 6) {
            Text(here?.name ?? "Everything").lineLimit(1)
            Image(systemName: "chevron.down").font(.nx(size: 10, .semibold)).foregroundStyle(Kit.muted)
        }
        .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
        .padding(.horizontal, 12)
        .frame(minHeight: max(36, space.tap))
        .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .contentShape(Rectangle())
    }

    private var menu: some View {
        Menu {
            Picker("Show", selection: Binding(get: { picked }, set: { pick($0) })) {
                ForEach(choices) { c in Label(c.count.map { "\(c.name)  \($0)" } ?? c.name, systemImage: c.symbol).tag(c.id) }
            }
            more
        } label: { label }
        .layoutPriority(1)
        .accessibilityIdentifier("class-choose")
    }

    private var sheetButton: some View {
        Button { panes.showLeft = true } label: { label }
            .buttonStyle(.plain)
            .accessibilityIdentifier("class-choose")
    }

    private var field: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.nx(.footnote)).foregroundStyle(Kit.faint)
            TextField(prompt, text: $find).font(.nx(.subheadline)).focused($typing).autocorrectionDisabled().submitLabel(.done)
                .accessibilityIdentifier("class-find")
            if !find.isEmpty {
                Button { find = ""; typing = false } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Kit.faint).frame(width: 32, height: 36).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
                .accessibilityIdentifier("class-find-clear")
            }
        }
        .padding(.leading, 12).padding(.trailing, find.isEmpty ? 12 : 2)
        .frame(maxWidth: Device.isPhone ? .infinity : 340, minHeight: max(36, space.tap))
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Tiles in lines of `across`, the first 60 until he asks for the rest.
struct ClassTiles: View {
    static let many = 60
    static let gap: CGFloat = 16
    let items: [ClassPages.Item]
    let across: Int
    let actions: NotebookActions
    let tint: Color
    let open: (ClassPages.Item) -> Void
    @State private var all = false
    @Environment(\.space) private var space

    /// how many fit the page's width: two on the iPhone
    static func across(_ width: CGFloat, _ space: LayoutSpace) -> Int {
        Device.isPhone ? 2 : ClassFolder.across(Double(width), least: space.compact ? 148 : 168, gap: Double(gap))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.gap, alignment: .top), count: across), spacing: space.partGap) {
                ForEach(all ? items : Array(items.prefix(Self.many))) { i in
                    ClassTile(item: i, actions: actions, tint: tint, open: open)
                }
            }
            if !all && items.count > Self.many {
                Button("All \(items.count)") { all = true }
                    .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted).buttonStyle(.plain).frame(minHeight: 44)
                    .accessibilityIdentifier("class-all")
            }
        }
    }
}

/// A part's head on these pages: its name, a quiet count, and what stands at the right.
struct ClassHead<Trail: View>: View {
    let title: String
    var count: Int?
    @ViewBuilder let trail: Trail

    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1).accessibilityAddTraits(.isHeader)
            if let count { Text("\(count)").font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted) }
            Spacer(minLength: 8)
            trail
        }
        .frame(minHeight: 36)
    }
}

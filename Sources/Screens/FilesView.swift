import SwiftUI
import QuickLook
import UniformTypeIdentifiers
import NexusCore

/// Files: the data folder as it is on disk, the laptop's Files mode for the iPhone and the iPad. Folders open in place; a board opens
/// as a board; a PDF on its page (PdfPage: Write on it, its markscheme, its boards and tasks); anything else (picture, Word, Excel, PowerPoint, text, YAML, markdown, audio, video) opens in the system's viewer.
/// Hold a file for Share, Make smaller (a picture, a film or a PDF), Rename and Delete; + makes a folder or brings files in from the Files app. The files Nexus itself is built
/// on (nexus.yaml, a workstream's tasks.yaml…) and boards can be opened and shared here but not renamed or deleted: their own
/// screens do that, so links and the laptop stay right. The iPad shows a size and date column; the iPhone keeps rows to one line.
struct FilesView: View {
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// The folder shown, relative to the data folder ("" is the data folder itself).
    var path = ""
    var go: (Screen) -> Void = { _ in }
    /// a tab of a project's page, which has the bar's name
    var inPage = false

    @State private var entries: [FileEntry] = []
    /// the file tapped, opened by `opensFiles` (FileOpener)
    @State private var opening: String?
    @State private var renaming: FileEntry?
    @State private var newName = ""
    @State private var deleting: FileEntry?
    @State private var makingFolder = false
    @State private var showHidden = false
    /// the file whose links show (LinkedSheet)
    @State private var linked: FileEntry?
    @State private var smaller: SmallerAsk?
    /// a row to scroll to (its rel): the folder an unpack made
    @State private var reveal: String?

    private var folder: URL { path.isEmpty ? store.folder : store.folder.appendingPathComponent(path, isDirectory: true) }
    private var title: String { path.isEmpty ? "Files" : (path as NSString).lastPathComponent }
    private var wide: Bool { sizeClass == .regular }
    private var phone: Bool { Device.isPhonePage(sizeClass) }

    var body: some View {
        ScrollViewReader { proxy in
        List(plain: phone) {
            if entries.isEmpty {
                EmptyNote(title: "Nothing in here yet", detail: "Bring a file in with +, or drag one over from the Files app.", icon: "folder")
                    .flatRow(phone, line: false)
            }
            ForEach(entries) { e in
                Group {
                    // a folder pushes onto this stack (the iPad's detail column too), the rest opens in place
                    if e.isFolder && !e.isBoard {
                        NavigationLink { FilesView(path: e.rel, go: go) } label: { row(e) }
                    } else {
                        Button { open(e) } label: { row(e) }.buttonStyle(.plain)
                    }
                }
                    .contextMenu { menu(e) }
                    .swipeActions(edge: .trailing) {
                        if e.canChange { Button(role: .destructive) { deleting = e } label: { Label("Delete", systemImage: "trash") } }
                    }
                    .accessibilityIdentifier("file-\(e.name)")
                    .flatRow(phone, top: 7, bottom: 7)
            }
        }
        .flatOnPhone(phone, grouped: true)
        // after Unpack here: the folder made comes into view (folders are listed first, so it can sit far above the zip)
        .onChange(of: reveal) { _, rel in
            guard let rel else { return }
            withAnimation { proxy.scrollTo(rel, anchor: .center) }
            reveal = nil
        }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(path.isEmpty && !phone ? .automatic : .inline)
        .modifier(FilesName(title: inPage ? nil : title))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { newName = ""; makingFolder = true } label: { Label("New folder", systemImage: "folder.badge.plus") }
                    Button { FilePicker.pick([.item]) { bringIn($0) } } label: { Label("Bring in from Files…", systemImage: "square.and.arrow.down") }
                    Divider()
                    Toggle(isOn: $showHidden) { Label("Show hidden files", systemImage: "eye") }
                } label: { Label("Add", systemImage: "plus") }
                .disabled(store.snapshot.readOnlyReason != nil)
            }
        }
        .task(id: "\(path)|\(store.snapshot.loadedAt)|\(store.notebooksVersion)|\(showHidden)") { reload() }
        // a file picked in the one box: opened here, in its folder
        .onAppear { takeFile() }
        .onChange(of: store.fileOpen) { _, _ in takeFile() }
        .refreshable { reload() }
        .opensFiles($opening, go: go) { folder in
            reload()
            if let folder { reveal = folder }
        }
        .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") { if let e = renaming { rename(e, to: newName) } }
            Button("Cancel", role: .cancel) {}
        }
        .alert("New folder", isPresented: $makingFolder) {
            TextField("Name", text: $newName)
            Button("Make") { makeFolder(newName) }
            Button("Cancel", role: .cancel) {}
        }
        // files dragged in from the Files app: the way in when the picker opens empty (FilePicker.swift)
        .onDrop(of: [.item], isTargeted: nil) { FilePicker.dropped($0) { bringIn($0) } }
        .confirmationDialog(deleting.map { "Delete “\($0.name)”?" } ?? "", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let e = deleting { delete(e) } }
        } message: {
            Text("It goes to the bin in this \(Device.name)'s Nexus folder (.trash), and away from your other devices when they sync.")
        }
        .sheet(item: $linked) { e in LinkedSheet(path: e.rel) { linked = nil } }
        // Make smaller: its box, and the folder listed again when a file was made or taken away (Sources/Smaller)
        .sheet(item: $smaller) { SmallerSheet(ask: $0) }
        .onChange(of: SmallerJobs.shared.changed) { _, _ in reload() }
    }

    // MARK: a row

    private func row(_ e: FileEntry) -> some View {
        HStack(spacing: 12) {
            Image(systemName: e.symbol)
                .font(.nx(.title3))
                .foregroundStyle(e.tint)
                .overlay {
                    // the data folder's own folders carry their sign, cut into the folder
                    if let sign = e.folderSign {
                        Image(systemName: sign).font(.system(size: 9, weight: .bold)).foregroundStyle(Kit.rests).offset(y: 1.5)
                    }
                }
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.display).lineLimit(1).truncationMode(.middle)
                if !wide, let sub = e.subtitle { Text(sub).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 8)
            if wide {
                Text(e.isFolder ? e.subtitle ?? "" : e.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "")
                    .font(.nx(.callout)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).frame(width: 90, alignment: .trailing)
                Text(e.modified.map(FileEntry.when) ?? "").lineLimit(1)
                    .font(.nx(.callout)).foregroundStyle(.secondary).monospacedDigit().frame(width: 110, alignment: .trailing)
            }
            if !e.canChange { Image(systemName: "lock").font(.nx(.caption2)).foregroundStyle(.tertiary) }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func menu(_ e: FileEntry) -> some View {
        if !e.isFolder || e.isBoard { Button { open(e) } label: { Label("Open", systemImage: "arrow.up.forward.square") } }
        if !e.isFolder || e.isBoard {
            FileItems(url: e.url, rel: e.rel, isBoard: e.isBoard, linked: { linked = e }, smaller: { smaller = $0 })
        }
        if e.canChange {
            Button { newName = e.name; renaming = e } label: { Label("Rename…", systemImage: "pencil") }
            Button(role: .destructive) { deleting = e } label: { Label("Delete…", systemImage: "trash") }
        }
    }

    // MARK: doing things

    private func reload() {
        // UITests/FilesZipTests: a zip of past papers at the top of Files
        let testZip = store.folder.appendingPathComponent("Past papers.zip")
        if path.isEmpty, ProcessInfo.processInfo.arguments.contains("-NexusTestZip"), !FileManager.default.fileExists(atPath: testZip.path) {
            try? ZipFile.sample.write(to: testZip)
        }
        // UITests/ModelTests: a crank that turns a wheel, as a .glb with its joints, and a print file
        if path.isEmpty, ProcessInfo.processInfo.arguments.contains("-NexusTestModel") { ModelSample.put(in: store.folder) }
        if path.isEmpty, TestHooks.smaller { TestHooks.smallerFiles(store) }
        entries = FileEntry.list(folder, rel: path, showHidden: showHidden)
    }

    private func takeFile() {
        guard let rel = store.fileOpen else { return }
        store.fileOpen = nil
        opening = rel
    }

    private func open(_ e: FileEntry) {
        if e.isBoard { store.openBoard = .init(path: e.rel, focus: nil); return }
        if e.isFolder { return } // its row is a link
        opening = e.rel
    }

    private func rename(_ e: FileEntry, to want: String) {
        let name = want.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name != e.name else { return }
        let rel = path.isEmpty ? name : path + "/" + name
        guard !name.contains("/"), SyncPaths.isSafe(rel), !SyncPaths.isIgnored(rel) else {
            store.problem = "“\(name)” can't be a file name on every device (no / \\ : * ? \" < > |, nor a dot or space at the end)."
            return
        }
        let to = folder.appendingPathComponent(name)
        // a name that differs only in capitals is a move on Windows too: go through a free name
        if FileManager.default.fileExists(atPath: to.path), name.lowercased() != e.name.lowercased() {
            store.problem = "There is already a “\(name)” here."
            return
        }
        do {
            if name.lowercased() == e.name.lowercased() {
                let step = folder.appendingPathComponent(".renaming-" + UUID().uuidString)
                try FileManager.default.moveItem(at: e.url, to: step)
                try FileManager.default.moveItem(at: step, to: to)
            } else {
                try FileManager.default.moveItem(at: e.url, to: to)
            }
            store.didWrite(listChanged: true, touched: [e.rel, rel])
            store.toast = .init(message: "Renamed to “\(name)”")
            reload()
        } catch { store.problem = "Couldn't rename it: \(error.localizedDescription)" }
    }

    private func delete(_ e: FileEntry) {
        let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)).replacingOccurrences(of: ":", with: "")
        let bin = store.folder.appendingPathComponent(".trash/\(stamp)", isDirectory: true).appendingPathComponent(e.rel)
        do {
            try FileManager.default.createDirectory(at: bin.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: e.url, to: bin)
            store.didWrite(listChanged: true, touched: [e.rel])
            store.toast = .init(message: "Moved “\(e.name)” to the bin")
            reload()
        } catch { store.problem = "Couldn't delete it: \(error.localizedDescription)" }
    }

    private func makeFolder(_ want: String) {
        let name = want.trimmingCharacters(in: .whitespaces)
        let rel = path.isEmpty ? name : path + "/" + name
        guard !name.isEmpty, !name.contains("/"), SyncPaths.isSafe(rel), !SyncPaths.isIgnored(rel) else {
            store.problem = "“\(name)” can't be a folder name on every device."
            return
        }
        do {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent(name, isDirectory: true), withIntermediateDirectories: false)
            store.didWrite(listChanged: true, touched: [rel])
            reload()
        } catch { store.problem = "Couldn't make the folder: \(error.localizedDescription)" }
    }

    /// Copies files picked in the Files app into this folder (a free name when one is taken).
    private func bringIn(_ urls: [URL]) {
        var touched: [String] = []
        let taken = Set(entries.map { $0.name.lowercased() })
        var used = taken
        for u in urls {
            let access = u.startAccessingSecurityScopedResource()
            defer { if access { u.stopAccessingSecurityScopedResource() } }
            let ext = u.pathExtension
            let stem = u.deletingPathExtension().lastPathComponent
            var name = u.lastPathComponent
            var n = 2
            while used.contains(name.lowercased()) { name = ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)"; n += 1 }
            used.insert(name.lowercased())
            do {
                try FileManager.default.copyItem(at: u, to: folder.appendingPathComponent(name))
                touched.append(path.isEmpty ? name : path + "/" + name)
            } catch { store.problem = "Couldn't bring in “\(u.lastPathComponent)”: \(error.localizedDescription)" }
        }
        guard !touched.isEmpty else { return }
        store.didWrite(listChanged: true, touched: touched)
        store.toast = .init(message: touched.count == 1 ? "Brought in “\((touched[0] as NSString).lastPathComponent)”" : "Brought in \(touched.count) files")
        reload()
    }
}

/// Opens a file of the data folder over the page that lists it (Files, a class's pages): a PDF on its page (Write on it, its
/// markscheme, what it goes with), a zip as what it holds, a .tex in the LaTeX editor, a book, a 3D model on its page (ModelPage),
/// anything else in Quick Look.
private struct FileOpener: ViewModifier {
    @Environment(NexusStore.self) private var store
    @Binding var file: String?
    let go: (Screen) -> Void
    let changed: (String?) -> Void

    private struct Zip: Identifiable { let rel: String; var id: String { rel } }
    @State private var preview: URL?
    @State private var pdf: PdfOpen?
    /// an .epub open on top of this folder, so Back is the folder (`go` from a folder's own page changes nothing on the iPad)
    @State private var book: BookOpen?
    @State private var solid: ModelOpen?
    @State private var zip: Zip?

    func body(content: Content) -> some View {
        content
            .onChange(of: file, initial: true) { _, rel in
                guard let rel else { return }
                file = nil
                open(rel)
            }
            .quickLookPreview($preview)
            .pdfPage($pdf)
            .navigationDestination(item: $book) { BookView(path: $0.path) }
            .modelPage($solid)
            // a .zip opens as what it holds (ZipView.swift)
            .sheet(item: $zip) { z in
                NavigationStack { ZipView(url: url(z.rel), rel: z.rel) { folder, open in unpacked(folder, open: open) } }
            }
    }

    private func url(_ rel: String) -> URL { store.folder.appendingPathComponent(rel) }

    private func open(_ rel: String) {
        let u = url(rel)
        if PdfOpen.isPDF(u) { pdf = PdfOpen(path: rel); return }
        if u.pathExtension.lowercased() == "zip" { zip = Zip(rel: rel); return }
        if LatexPage.opens(rel) { openTex(rel); return }
        if BookPage.opens(rel) { book = BookOpen(path: rel); return }
        show(u)
    }

    private func show(_ u: URL) {
        if ModelOpen.opens(u) { solid = ModelOpen(url: u) } else { preview = u }
    }

    /// A .tex or .bib in the LaTeX editor; Quick Look when this build's core has none.
    private func openTex(_ rel: String) {
        Task { @MainActor in
            if await LatexHere.shared.look(store.folder) { go(.latex(rel)) } else { preview = url(rel) }
        }
    }

    /// after Unpack here (or a tapped file in a zip): say where it went with Undo (to the bin), then open the file
    private func unpacked(_ folder: String, open: String?) {
        store.didWrite(listChanged: true, touched: [folder])
        changed(folder)
        let name = (folder as NSString).lastPathComponent
        store.toast = .init(message: "Unpacked into “\(name)”", action: .init(label: "Undo", testId: "zip-undo") {
            do {
                try FilesBin.put(folder, store)
                changed(nil)
                store.toast = .init(message: "Undone: unpack")
            } catch { store.problem = "Couldn't undo it: \(error.localizedDescription)" }
        })
        guard let open else { return }
        let u = url(open)
        // after the sheet has gone, or the preview has nothing to sit on
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if PdfOpen.isPDF(u) { pdf = PdfOpen(path: open) } else { show(u) }
        }
    }
}

extension View {
    /// Opens the file `file` names (a data-folder path) and empties it again. `changed`: a zip was unpacked into that folder, or
    /// (nil) that was undone.
    func opensFiles(_ file: Binding<String?>, go: @escaping (Screen) -> Void, changed: @escaping (String?) -> Void = { _ in }) -> some View {
        modifier(FileOpener(file: file, go: go, changed: changed))
    }
}

/// What a file offers wherever it is listed: Files' ⋯ and hold menu, and a search result's. `linked` and `smaller` open sheets of
/// the page the row is on; without them they stay away.
struct FileItems: View {
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync
    let url: URL
    let rel: String
    var isBoard = false
    var linked: (() -> Void)? = nil
    var smaller: ((SmallerAsk) -> Void)? = nil
    /// The menu stands in a sheet: closes it, then does what opens a page of its own.
    var leaving: ((@escaping @MainActor () -> Void) -> Void)? = nil

    var body: some View {
        let locked = store.snapshot.readOnlyReason != nil
        if !isBoard && PdfOpen.isPDF(url) {
            Button { if let leaving { leaving { store.writeOn(pdf: rel) } } else { store.writeOn(pdf: rel) } } label: { Label("Write on it", systemImage: "pencil.and.scribble") }
                .disabled(locked)
        }
        if let linked {
            Button(action: linked) { Label("What it’s linked to", systemImage: "link") }.accessibilityIdentifier("file-linked")
        }
        if !isBoard {
            Button { PdfShare.present(url) } label: { Label("Share…", systemImage: "square.and.arrow.up") }
            if let smaller { SmallerMenu(url: url, rel: rel, open: smaller).disabled(locked) }
            if !DropFolder.isDropPath(rel) {
                Button { DropView.copyIn([url], scoped: false, store: store, sync: sync) } label: { Label("Send to your other devices", systemImage: "paperplane") }
                    .accessibilityIdentifier("files-send-drop")
                    .disabled(locked)
            }
        }
    }
}

/// One file or folder in Files.
struct FileEntry: Identifiable, Equatable {
    let url: URL
    /// Its path in the data folder ("notebooks/Chem/R3.board").
    let rel: String
    let name: String
    let isFolder: Bool
    let size: Int64?
    let modified: Date?
    /// Items inside a folder (nil for a file).
    let count: Int?

    var id: String { rel }
    var isBoard: Bool { isFolder && name.lowercased().hasSuffix(".board") }
    var ext: String { (name as NSString).pathExtension.lowercased() }
    var display: String { isBoard ? String(name.dropLast(6)) : name }

    /// The files Nexus is built on, and boards: opened and shared here, renamed and deleted from their own screens.
    var canChange: Bool {
        if isBoard { return false }
        let n = name.lowercased()
        if ["nexus.yaml", "inbox.yaml", "tasks.yaml", "workstream.yaml", "group.yaml", "notebooks", "review.yaml"].contains(n) { return false }
        // the data folder's own top-level folders: workstream groups and the notebooks
        if isFolder && !rel.contains("/") { return false }
        return true
    }

    var subtitle: String? {
        if isBoard { return "Board" }
        if isFolder { return count.map { $0 == 1 ? "1 item" : "\($0) items" } }
        let s = size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
        let d = modified.map { $0.formatted(date: .abbreviated, time: .omitted) }
        return [s, d].compactMap { $0 }.joined(separator: " · ")
    }

    var symbol: String {
        if isBoard { return "scribble.variable" }
        if isFolder { return "folder.fill" }
        switch ext {
        case "pdf": return "doc.richtext"
        case "jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tif", "tiff", "bmp": return "photo"
        case "md", "markdown", "txt": return "doc.plaintext"
        case "yaml", "yml", "json", "jsonl", "csv", "ini", "log": return "curlybraces"
        case "doc", "docx", "pages", "rtf", "odt": return "doc.text"
        case "xls", "xlsx", "numbers", "ods": return "tablecells"
        case "ppt", "pptx", "key", "odp": return "rectangle.on.rectangle"
        case "mp3", "m4a", "wav", "aac", "caf": return "waveform"
        case "mp4", "mov", "m4v": return "film"
        case "glb", "stl", "3mf", "step", "stp", "f3d", "obj", "usdz": return "cube"
        case "zip", "onepkg", "one": return "archivebox"
        case "epub": return "book"
        default: return "doc"
        }
    }

    /// The sign of a folder Nexus keeps at the data folder's top.
    var folderSign: String? {
        guard isFolder, !isBoard, !rel.contains("/") else { return nil }
        switch name.lowercased() {
        case "classes": return "graduationcap.fill"
        case "projects": return "hammer.fill"
        case "people": return "person.fill"
        case "applications", "colleges": return "building.columns.fill"
        case "notebooks": return "scribble"
        case "recordings": return "waveform"
        case "drop": return "paperplane.fill"
        case "studio": return "film.fill"
        case "study": return "rectangle.on.rectangle.angled.fill"
        case "claude": return "sparkles"
        case "brain": return "bookmark.fill"
        case "atlas": return "map.fill"
        case "calendar", "calendars": return "calendar"
        case "money": return "banknote.fill"
        default: return nil
        }
    }

    /// When it changed, short: the time today, the day this year, the month and year before that.
    static func when(_ d: Date) -> String {
        let c = Calendar.current
        if c.isDateInToday(d) { return d.formatted(date: .omitted, time: .shortened) }
        if c.isDate(d, equalTo: Date(), toGranularity: .year) { return d.formatted(.dateTime.day().month(.abbreviated)) }
        return d.formatted(.dateTime.month(.abbreviated).year())
    }

    var tint: Color {
        if isBoard { return Theme.accent }
        if isFolder { return .accentColor.opacity(0.85) }
        switch ext {
        case "pdf": return .red
        case "jpg", "jpeg", "png", "heic", "heif", "gif", "webp": return .purple
        case "doc", "docx", "pages": return .blue
        case "xls", "xlsx", "numbers", "csv": return .green
        case "ppt", "pptx", "key": return .orange
        case "yaml", "yml", "json", "jsonl": return .teal
        default: return .secondary
        }
    }

    /// A folder's entries: folders (boards among them) first, then files, by name as Finder sorts; hidden and ignored names left
    /// out unless asked for.
    static func list(_ dir: URL, rel: String, showHidden: Bool) -> [FileEntry] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        guard let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: []) else { return [] }
        var out: [FileEntry] = []
        for u in urls {
            let name = u.lastPathComponent
            let r = rel.isEmpty ? name : rel + "/" + name
            // the Wallet's sealed files, hidden ones shown or not: nothing to open here, and a delete would go to every device
            if WalletFiles.has(r) { continue }
            if !showHidden && (name.hasPrefix(".") || SyncPaths.isIgnored(r)) { continue }
            let v = try? u.resourceValues(forKeys: Set(keys))
            let folder = v?.isDirectory ?? false
            let n = folder && !name.lowercased().hasSuffix(".board")
                ? (try? fm.contentsOfDirectory(atPath: u.path).filter { !$0.hasPrefix(".") }.count) : nil
            out.append(FileEntry(url: u, rel: r, name: name, isFolder: folder, size: folder ? nil : v?.fileSize.map(Int64.init),
                                 modified: v?.contentModificationDate, count: n))
        }
        return out.sorted { a, b in
            if a.isFolder != b.isFolder { return a.isFolder }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}

/// The bin of this device's Nexus folder (.trash/<time>/<path>).
enum FilesBin {
    @MainActor
    static func put(_ rel: String, _ store: NexusStore) throws {
        let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)).replacingOccurrences(of: ":", with: "")
        let bin = store.folder.appendingPathComponent(".trash/\(stamp)", isDirectory: true).appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: bin.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: store.folder.appendingPathComponent(rel), to: bin)
        store.didWrite(listChanged: true, touched: [rel])
    }
}

/// The folder's name in the iPhone's bar; a tab of a project's page (`nil`) leaves that to the page.
private struct FilesName: ViewModifier {
    let title: String?
    func body(content: Content) -> some View {
        if let title { content.phoneName(title, taken: 60) } else { content }
    }
}

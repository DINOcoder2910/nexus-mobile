import SwiftUI
import PhotosUI
import ImageIO
import UniformTypeIdentifiers
import NexusCore

/// Drop: send files to your other devices, like AirDrop between your own (the laptop's docs/sync.md "Drop"). Anything in `Drop/` at
/// the data folder's top reaches the laptop, the G14 and the other iPad or iPhone through the hub; what came from another device
/// says which one (this device's record, NexusCore DropLog). The band at the top (DropBand) draws his devices with their files on the
/// way here; Choose adds from Photos, the Files app or the camera. Under it what is here now (DropRowLine); a press picks a file, and what
/// it is and where it could go stand beside the list (DropSide, Kit Panes). What is done to one is DropActs (DropDesk.swift). Files stay
/// until you delete them. The Files app shows the same folder (On My iPad › Nexus › nexus-data › Drop).
struct DropView: View {
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var size

    @State private var desk = DropDesk()
    @State private var pickingPhotos = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var snapping = false
    @State private var busy = false
    /// a drag from another app is held over the page
    @State private var over = false

    private var acts: DropActs { DropActs(store: store, sync: sync, desk: desk) }
    private var picked: Binding<String?> { Binding(get: { desk.picked }, set: { if let p = $0 { desk.picked = p } else { desk.close() } }) }
    /// the picked file is a page over the list (Kit Panes)
    private var pushed: Bool { desk.picked != nil && (Device.isPhone || size == .compact) }

    var body: some View {
        panes
        .onAppear { acts.arrived() }
        .onChange(of: sync.dropVersion) { _, _ in
            // something came while the screen is open: it is seen here (marked New, no count in the sidebar)
            acts.arrived()
        }
        // files dragged in from the Files app: the way in when the picker opens empty (FilePicker.swift)
        .onDrop(of: [.item], isTargeted: $over) { FilePicker.dropped($0) { add($0, scoped: false) } }
        .photosPicker(isPresented: $pickingPhotos, selection: $photos, matching: .any(of: [.images, .videos]), photoLibrary: .shared())
        .onChange(of: photos) { _, picked in
            guard !picked.isEmpty else { return }
            photos = []
            Task { await addPhotos(picked) }
        }
        .sheet(isPresented: $snapping) {
            SnapCamera { img in
                snapping = false
                guard let img else { return }
                Task { await addSnap(img) }
            }
            .ignoresSafeArea()
        }
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
    }

    // The page in parts: as one chain it took the compiler 24 to 37 s, more than any other view (Dec 22 2026).
    private var panes: some View {
        Panes(picked: picked) { list } side: { rel in
            if let i = desk.items.first(where: { $0.rel == rel }) { DropSide(acts: acts, row: i) }
        }
        .modifier(DropQuestions(acts: acts, on: !pushed))
        .navigationTitle("Drop")
        .navigationBarTitleDisplayMode(Device.isPhone ? .inline : .automatic)
        .phoneName("Drop", taken: 24)
        .task(id: "\(sync.dropVersion)|\(store.snapshot.loadedAt.timeIntervalSince1970)") { acts.reload() }
        .task {
            let folder = store.folder
            desk.canBrain = await Task.detached(priority: .utility) { SharedBackend.shared.knows("brainCapture", folder: folder) }.value
            desk.canBank = await Task.detached(priority: .utility) { SharedBackend.shared.knows("paperPhotosAdd", folder: folder) }.value
        }
    }

    private var list: some View {
        List(plain: true) {
            DropBand(items: desk.items, unopened: desk.unopened, over: over) { choices }
                .padding(.horizontal, space.colPad).padding(.top, 8)
                .bareRow()
            paste
                .padding(.horizontal, space.colPad).padding(.vertical, 12)
                .bareRow()
            if desk.items.isEmpty {
                EmptyNote(title: "Drop is empty", detail: "What you send from the laptop shows up here.", icon: "paperplane")
                    .accessibilityIdentifier("drop-empty")
                    .bareRow()
            } else {
                heading.bareRow()
            }
            ForEach(desk.items) { i in
                DropRowLine(acts: acts, row: i, isNew: desk.waits(i))
                    .framedRow(from: space.colPad + DropRowView.pic + 12, picked: !pushed && desk.picked == i.rel)
                    .contextMenu { DropMenu(acts: acts, row: i) }
                    .swipeActions(edge: .trailing) { Button(role: .destructive) { acts.remove([i]) } label: { Label("Delete", systemImage: "trash") } }
            }
        }
        .listStyle(.plain)
        .refreshable { await refresh() }
        // the iPhone's round + and the iPad's feedback button sit over the list's foot: room for them under the last file
        .contentMargins(.bottom, Device.isPhone ? 84 : 64, for: .scrollContent)
    }

    @MainActor private func refresh() async {
        sync.syncNow()
        acts.reload()
    }

    /// what was copied (a screenshot, a photo, a link, some words), pasted as a file like Ctrl+V on the laptop's Drop; a file copied in the
    /// Files app (press and hold › Copy) pastes here too: the way in when Files' picker hangs
    private var paste: some View {
        HStack(spacing: 12) {
            PasteButton(supportedContentTypes: [.pdf, .image, .url, .plainText, .data]) { providers in
                Task { await addPasted(providers) }
            }
            .labelStyle(.titleAndIcon)
            .accessibilityIdentifier("drop-paste")
            if busy { HStack { ProgressView(); Text("Adding…").foregroundStyle(Kit.muted) } }
            Text("Goes to your laptop, the G14 and your \(Device.isPhone ? "iPad" : "iPhone") while Nexus is open here.")
                .font(.nx(Device.isPhone ? .caption : .footnote)).foregroundStyle(Kit.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var heading: some View {
        HStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Here now").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                Text("\(desk.items.count)").font(.nx(.subheadline)).monospacedDigit().foregroundStyle(Kit.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("drop-here-now")
            Spacer(minLength: 8)
            Button { acts.remove(desk.items) } label: {
                Text("Clear all").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("drop-clear")
        }
        .padding(.horizontal, space.colPad)
    }

    /// Choose: where the file is
    @ViewBuilder private var choices: some View {
        Button { pickingPhotos = true } label: { Label("Photos", systemImage: "photo.on.rectangle") }.accessibilityIdentifier("drop-photos")
        Button { FilePicker.pick([.item]) { add($0, scoped: false) } } label: { Label("Files", systemImage: "folder") }.accessibilityIdentifier("drop-files")
        Button { snapping = true } label: { Label("Camera", systemImage: "camera") }.accessibilityIdentifier("drop-camera")
    }

    // MARK: what comes in

    /// Files into Drop (a free name when one is taken), then a sync soon.
    private func add(_ urls: [URL], scoped: Bool, rename: [URL: String] = [:]) {
        if !Self.copyIn(urls, scoped: scoped, rename: rename, store: store, sync: sync).isEmpty { acts.reload() }
    }

    /// Copies files into Drop/ (a name taken gets " 2"), tells sync, and says so; the paths written. Files' "Send to your other
    /// devices" uses it too.
    @MainActor @discardableResult
    static func copyIn(_ urls: [URL], scoped: Bool, rename: [URL: String] = [:], store: NexusStore, sync: SyncService) -> [String] {
        let dropURL = store.folder.appendingPathComponent(DropFolder.folder, isDirectory: true)
        let fm = FileManager.default
        try? fm.createDirectory(at: dropURL, withIntermediateDirectories: true)
        var touched: [String] = []
        var used = Set(((try? fm.contentsOfDirectory(atPath: dropURL.path)) ?? []).map { $0.lowercased() })
        for u in urls {
            let access = scoped && u.startAccessingSecurityScopedResource()
            defer { if access { u.stopAccessingSecurityScopedResource() } }
            let want = rename[u] ?? u.lastPathComponent
            let ext = (want as NSString).pathExtension
            let stem = (want as NSString).deletingPathExtension
            var name = want
            var n = 2
            while used.contains(name.lowercased()) { name = ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)"; n += 1 }
            let rel = DropFolder.folder + "/" + name
            guard SyncPaths.isSafe(rel), !SyncPaths.isIgnored(rel) else {
                store.problem = "“\(name)” can't be a file name on every device (no \\ : * ? \" < > |, nor a dot or space at the end). Rename it first."
                continue
            }
            used.insert(name.lowercased())
            do {
                try fm.copyItem(at: u, to: dropURL.appendingPathComponent(name))
                touched.append(rel)
            } catch { store.problem = "Couldn't add “\(want)”: \(error.localizedDescription)" }
        }
        guard !touched.isEmpty else { return [] }
        store.didWrite(listChanged: true, touched: touched)
        sync.wake(touched: touched)
        let first = (touched[0] as NSString).lastPathComponent
        store.toast = .init(message: touched.count == 1 ? "Sending “\(first)” to your other devices" : "Sending \(touched.count) files to your other devices")
        return touched
    }

    /// Photos and videos from the library, as files (a HEIC photo goes as a JPEG, which every device opens).
    private func addPhotos(_ picked: [PhotosPickerItem]) async {
        busy = true
        defer { busy = false }
        var urls: [URL] = []
        var names: [URL: String] = [:]
        for p in picked {
            guard let f = try? await p.loadTransferable(type: PickedFile.self) else { continue }
            let ready = await Task.detached { PickedFile.compatible(f.url) }.value
            urls.append(ready.url)
            names[ready.url] = ready.name
        }
        add(urls, scoped: false, rename: names)
        for u in urls { try? FileManager.default.removeItem(at: u) }
    }

    /// What PasteButton handed over: a picture goes as "Screenshot <date time>.<its type>", a link or words as a small text file.
    private func addPasted(_ providers: [NSItemProvider]) async {
        if WalletClipboard.holds { store.toast = .init(message: WalletClipboard.refusal); return }
        busy = true
        defer { busy = false }
        var urls: [URL] = []
        var names: [URL: String] = [:]
        for (k, p) in providers.enumerated() {
            let stamp = DropRow.stampName() + (k > 0 ? " \(k + 1)" : "")
            var got: (Data, String)?
            if let t = p.registeredContentTypes.first(where: { Self.isFile($0) }), let d = await Self.load(p, t) {
                // a file copied in Files (a PDF, a document): its own name, else a stamped one
                got = (d, Self.fileName(p.suggestedName, stamp: stamp, type: t))
            } else if let t = p.registeredContentTypes.first(where: { $0.conforms(to: .image) }), let d = await Self.load(p, t) {
                got = (d, "Screenshot \(stamp).\(t.preferredFilenameExtension ?? "png")")
            } else if let w = await Self.words(p), let d = w.data(using: .utf8) {
                // a link or some words: a .txt (UTF-8) every device opens
                got = (d, "Pasted \(stamp).txt")
            }
            guard let g = got else { continue }
            let (data, name) = g
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            guard (try? data.write(to: tmp)) != nil else { continue }
            urls.append(tmp)
            names[tmp] = name
        }
        if urls.isEmpty { store.problem = "Nothing to paste: copy a file, a picture, a link or some words first."; return }
        add(urls, scoped: false, rename: names)
        for u in urls { try? FileManager.default.removeItem(at: u) }
    }

    /// a pasted file that is not a picture, a link or words: a PDF, a document, a sound (copied in the Files app)
    static func isFile(_ t: UTType) -> Bool {
        if t.conforms(to: .pdf) { return true }
        if t.conforms(to: .image) || t.conforms(to: .text) || t.conforms(to: .url) { return false }
        return t.conforms(to: .data) && t != .data
    }

    /// a pasted file's name: the name Files gave it (with its type's extension when it has none), else "Pasted <stamp>"
    static func fileName(_ suggested: String?, stamp: String, type t: UTType) -> String {
        let ext = t.preferredFilenameExtension ?? "dat"
        let given = (suggested ?? "").trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-")
        if given.isEmpty { return "Pasted \(stamp).\(ext)" }
        return (given as NSString).pathExtension.isEmpty ? "\(given).\(ext)" : given
    }

    /// the words of a pasted link or text (a URL as its address)
    private static func words(_ p: NSItemProvider) async -> String? {
        if p.canLoadObject(ofClass: NSString.self) {
            return await withCheckedContinuation { (c: CheckedContinuation<String?, Never>) in
                _ = p.loadObject(ofClass: NSString.self) { obj, _ in c.resume(returning: (obj as? NSString).map { $0 as String }) }
            }
        }
        if p.canLoadObject(ofClass: NSURL.self) {
            return await withCheckedContinuation { (c: CheckedContinuation<String?, Never>) in
                _ = p.loadObject(ofClass: NSURL.self) { obj, _ in c.resume(returning: (obj as? NSURL)?.absoluteString) }
            }
        }
        return nil
    }

    private static func load(_ p: NSItemProvider, _ t: UTType) async -> Data? {
        await withCheckedContinuation { (c: CheckedContinuation<Data?, Never>) in
            _ = p.loadDataRepresentation(forTypeIdentifier: t.identifier) { data, _ in c.resume(returning: data) }
        }
    }

    private func addSnap(_ img: UIImage) async {
        busy = true
        defer { busy = false }
        let name = "Photo \(DropRow.stampName()).jpg"
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        let data = await Task.detached { img.jpegData(compressionQuality: 0.88) }.value
        guard let data, (try? data.write(to: tmp)) != nil else { store.problem = "Couldn't save the photo."; return }
        add([tmp], scoped: false, rename: [tmp: name])
        try? FileManager.default.removeItem(at: tmp)
    }

}

/// A photo or video handed over by the Photos picker, as a file of its own in the temp folder.
struct PickedFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in try PickedFile(copy: received.file) }
        FileRepresentation(importedContentType: .image) { received in try PickedFile(copy: received.file) }
    }

    init(url: URL) { self.url = url }
    init(copy from: URL) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("drop-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let to = dir.appendingPathComponent(from.lastPathComponent)
        try FileManager.default.copyItem(at: from, to: to)
        url = to
    }

    /// A HEIC photo as a JPEG beside it (Windows opens a JPEG); anything else as it is. -> the file and the name to give it.
    static func compatible(_ u: URL) -> (url: URL, name: String) {
        let ext = u.pathExtension.lowercased()
        guard ext == "heic" || ext == "heif",
              let src = CGImageSourceCreateWithURL(u as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return (u, u.lastPathComponent) }
        let out = u.deletingPathExtension().appendingPathExtension("jpg")
        guard let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return (u, u.lastPathComponent) }
        // the photo's own metadata (its orientation, when it was taken) goes with it
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil)
        var opts = (props as? [CFString: Any]) ?? [:]
        opts[kCGImageDestinationLossyCompressionQuality] = 0.9
        CGImageDestinationAddImage(dest, cg, opts as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return (u, u.lastPathComponent) }
        try? FileManager.default.removeItem(at: u)
        return (out, out.lastPathComponent)
    }
}

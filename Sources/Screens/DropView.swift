import SwiftUI
import PhotosUI
import QuickLook
import ImageIO
import UniformTypeIdentifiers
import NexusCore

/// Drop: send files to your other devices, like AirDrop between your own (the laptop's docs/sync.md "Drop"). Anything in `Drop/` at
/// the data folder's top reaches the laptop, the G14 and the other iPad or iPhone through the hub; what came from another device
/// says which one (this device's record, NexusCore DropLog). The band at the top (DropBand) draws his devices with their files on the
/// way here; Choose adds from Photos, the Files app or the camera, and an arrival stands out until it is opened. Tap to look, hold for
/// Share (Save Image, Save to Files, another app) and Delete. Files stay until you delete them. The Files app shows the same folder
/// (On My iPad › Nexus › nexus-data › Drop).
struct DropView: View {
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync

    @State private var items: [DropRow] = []
    @State private var preview: URL?
    @State private var solid: ModelOpen?
    @State private var pickingPhotos = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var snapping = false
    @State private var deleting: DropRow?
    @State private var clearing = false
    @State private var busy = false
    /// what arrived and hasn't been opened yet, kept on this device: it stands out until it is (looking only clears the count)
    @State private var unopened = Set(DropCount.unopened)
    /// a drag from another app is held over the page
    @State private var over = false
    /// Make a task…: the file it is for, and the words typed as in capture
    @State private var makingTask: DropRow?
    @State private var taskText = ""
    /// Keep in your Brain shows when this device's core has the Brain (one older than the laptop's doesn't)
    @State private var canBrain = false
    /// Question bank…: the photos sent together (a paper's pages and its markscheme) and who they are from, for Claude
    @State private var banking: [DropRow]?
    @State private var bankNote = ""
    /// shows when this device's core has papers from photos (nexus paperphotos.rs)
    @State private var canBank = false

    private var dropURL: URL { store.folder.appendingPathComponent(DropFolder.folder, isDirectory: true) }

    // The page in three parts (the list; its questions; what comes in), and the words and "is it shown" worked out beside them: as one
    // chain it took the compiler 24 to 37 s, more than any other view (Dec 22 2026).
    private var bankingTitle: String {
        guard let n = banking?.count else { return "" }
        return n == 1 ? "Put this photo in the question bank" : "Put these \(n) photos in the question bank"
    }
    private var deletingTitle: String {
        guard let name = deleting?.name else { return "" }
        return "Delete “\(name)”?"
    }
    private var bankingShown: Binding<Bool> { Binding(get: { banking != nil }, set: { if !$0 { banking = nil } }) }
    private var taskShown: Binding<Bool> { Binding(get: { makingTask != nil }, set: { if !$0 { makingTask = nil } }) }
    private var deletingShown: Binding<Bool> { Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }) }

    private var list: some View {
        List {
            Section {
                DropBand(items: items, unopened: unopened, over: over) { choices }.bareRow()
            }
            Section {
                // what was copied (a screenshot, a photo, a link, some words): pasted as a file, like Ctrl+V on the laptop's Drop
                // a file copied in the Files app (press and hold › Copy) pastes here too: the way in when Files' picker hangs
                PasteButton(supportedContentTypes: [.pdf, .image, .url, .plainText, .data]) { providers in
                    Task { await addPasted(providers) }
                }
                .labelStyle(.titleAndIcon)
                .accessibilityIdentifier("drop-paste")
                if busy { HStack { ProgressView(); Text("Adding…").foregroundStyle(.secondary) } }
            } footer: {
                Text("Goes to your laptop, the G14 and your \(Device.isPhone ? "iPad" : "iPhone") while Nexus is open here.")
            }
            Section {
                if items.isEmpty {
                    EmptyNote(title: "Drop is empty", detail: "What you send from the laptop shows up here.", icon: "paperplane")
                        .accessibilityIdentifier("drop-empty")
                }
                ForEach(items) { i in
                    Button { open(i) } label: { DropRowView(row: i, isNew: waits(i)) }
                        .buttonStyle(.plain)
                        .listRowBackground(rowGround(waits(i)))
                        .contextMenu { menu(i) }
                        .swipeActions(edge: .trailing) { Button(role: .destructive) { deleting = i } label: { Label("Delete", systemImage: "trash") } }
                        .accessibilityIdentifier("drop-item-\(i.name)")
                }
            } header: {
                if !items.isEmpty { Text("In Drop · \(items.count)") }
            }
        }
        .listStyle(.insetGrouped)
        // the iPhone's round + sits over the list's foot: room for it under the last file
        .contentMargins(.bottom, Device.isPhone ? 84 : 0, for: .scrollContent)
        .navigationTitle("Drop")
        .toolbar {
            if !items.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button(role: .destructive) { clearing = true } label: { Label("Clear all", systemImage: "trash") }
                        .accessibilityIdentifier("drop-clear")
                }
            }
        }
        .task(id: "\(sync.dropVersion)|\(store.snapshot.loadedAt.timeIntervalSince1970)") { reload() }
        .task {
            let folder = store.folder
            canBrain = await Task.detached(priority: .utility) { SharedBackend.shared.knows("brainCapture", folder: folder) }.value
            canBank = await Task.detached(priority: .utility) { SharedBackend.shared.knows("paperPhotosAdd", folder: folder) }.value
        }
    }

    /// Choose: where the file is
    @ViewBuilder private var choices: some View {
        Button { pickingPhotos = true } label: { Label("Photos", systemImage: "photo.on.rectangle") }.accessibilityIdentifier("drop-photos")
        Button { FilePicker.pick([.item]) { add($0, scoped: false) } } label: { Label("Files", systemImage: "folder") }.accessibilityIdentifier("drop-files")
        Button { snapping = true } label: { Label("Camera", systemImage: "camera") }.accessibilityIdentifier("drop-camera")
    }

    private func waits(_ i: DropRow) -> Bool { i.isNew || i.record.map { unopened.contains(DropMap.key($0)) } == true }

    /// an arrival not opened yet: a wash and a bar at its start
    private func rowGround(_ new: Bool) -> some View {
        (new ? Kit.accentWash : Kit.rests).overlay(alignment: .leading) { Rectangle().fill(new ? Theme.accent : .clear).frame(width: 3) }
    }

    /// what is new since Drop was last looked at waits to be opened from here on, and the sidebar's count clears
    private func arrived() {
        DropCount.arrived(DropRow.list(store.folder).filter(\.isNew).compactMap(\.record))
        unopened = Set(DropCount.unopened)
        DropCount.markSeen()
        reload()
    }

    private func opened(_ i: DropRow) {
        guard let r = i.record else { return }
        DropCount.opened(r)
        unopened = Set(DropCount.unopened)
    }

    private var asking: some View {
        list
        .writtenAsk(bankingTitle, isPresented: bankingShown, text: $bankNote, placeholder: "Who they're from, which subject", id: "drop-bank-note",
                    message: "Claude puts the pages together into papers and markschemes and files each paper's questions. Running now shows how far it got.",
                    save: "Sort them", saveId: "drop-bank-go") { if let b = banking { toBank(b, bankNote) } }
        .alert("Make a task from this file", isPresented: taskShown) {
            TextField("What to do", text: $taskText)
            Button("Make the task") { if let i = makingTask { makeTask(i, taskText) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Type it as you would in capture: \"by fri\" gives it a deadline. The file moves out of Drop, beside the task, and the task links it.")
        }
        .confirmationDialog(deletingTitle, isPresented: deletingShown, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let i = deleting { remove([i]) } }
        } message: {
            Text("It goes to the bin in this \(Device.name)'s Nexus folder (.trash), and away from your other devices when they sync.")
        }
        .confirmationDialog("Clear Drop?", isPresented: $clearing, titleVisibility: .visible) {
            Button("Delete all \(items.count)", role: .destructive) { remove(items) }
        } message: {
            Text("Everything in Drop goes to the bin in this \(Device.name)'s Nexus folder (.trash), and away from your other devices when they sync.")
        }
    }

    var body: some View {
        asking
        .onAppear {
            arrived()
        }
        .onChange(of: sync.dropVersion) { _, _ in
            // something came while the screen is open: it is seen here (marked New, no count in the sidebar)
            arrived()
        }
        .refreshable { sync.syncNow(); reload() }
        // files dragged in from the Files app: the way in when the picker opens empty (FilePicker.swift)
        .onDrop(of: [.item], isTargeted: $over) { FilePicker.dropped($0) { add($0, scoped: false) } }
        .quickLookPreview($preview)
        .modelPage($solid)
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
    }

    @ViewBuilder
    private func menu(_ i: DropRow) -> some View {
        if !i.isFolder || i.isBoard { Button { open(i) } label: { Label("Open", systemImage: "arrow.up.forward.square") } }
        if !i.isFolder { Button { opened(i); PdfShare.present(i.url) } label: { Label("Share…", systemImage: "square.and.arrow.up") } }
        // the laptop's Drop triage (round 3): a task with the file beside it, or a kept item in the Brain
        if !i.isFolder && store.snapshot.readOnlyReason == nil {
            Button { taskText = (i.name as NSString).deletingPathExtension; makingTask = i } label: { Label("Make a task…", systemImage: "checklist") }
                .accessibilityIdentifier("drop-task")
            if canBrain {
                Button { keepInBrain(i) } label: { Label("Keep in your Brain", systemImage: "bookmark") }
                    .accessibilityIdentifier("drop-brain")
            }
            // a paper's photos (and its markscheme's) into the subject's question bank, as the laptop's Drop
            if canBank && i.isPaperPhoto {
                let pics = sentWith(i)
                Button { bankNote = "from my school teacher"; banking = pics } label: {
                    Label(pics.count > 1 ? "Question bank (\(pics.count) photos)…" : "Question bank…", systemImage: "graduationcap")
                }
                .accessibilityIdentifier("drop-bank")
            }
        }
        Menu {
            ForEach(store.snapshot.groups) { g in
                let list = store.snapshot.workstreams(in: g).filter { !$0.finished && !$0.parked && $0.kind != "school" }
                if !list.isEmpty {
                    Section(g.label) {
                        ForEach(list, id: \.id) { w in
                            Button(w.name) { keep(i, in: w.folder, called: w.name) }
                        }
                    }
                }
            }
            Button { keep(i, in: "", called: "the data folder") } label: { Label("The data folder", systemImage: "folder") }
        } label: { Label("Keep it in…", systemImage: "folder.badge.plus") }
            .accessibilityIdentifier("drop-keep")
            .disabled(store.snapshot.readOnlyReason != nil)
        Button(role: .destructive) { deleting = i } label: { Label("Delete…", systemImage: "trash") }
    }

    /// Out of Drop into where it belongs (a class's, project's or person's folder, or the data folder's top), as the laptop's Drop
    /// "Keep it in": a name taken there gets " 2".
    private func keep(_ i: DropRow, in folder: String, called place: String) {
        guard let rel = moveOut(i, into: folder) else { return }
        let touched = [i.rel, rel]
        store.didWrite(listChanged: true, touched: touched)
        sync.wake(touched: touched)
        store.toast = .init(message: "Moved “\((rel as NSString).lastPathComponent)” to \(place)")
        reload()
    }

    /// The file out of Drop into `folder` (made when it isn't there; "" is the data folder's top), " 2" when its name is taken
    /// there: its new path, or nil (and the store says why).
    private func moveOut(_ i: DropRow, into folder: String) -> String? {
        let fm = FileManager.default
        let dir = folder.isEmpty ? store.folder : store.folder.appendingPathComponent(folder, isDirectory: true)
        let ext = (i.name as NSString).pathExtension
        let stem = (i.name as NSString).deletingPathExtension
        var name = i.name
        var n = 2
        while fm.fileExists(atPath: dir.appendingPathComponent(name).path) { name = ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)"; n += 1 }
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try fm.moveItem(at: i.url, to: dir.appendingPathComponent(name))
        } catch { store.problem = "Couldn't move “\(i.name)”: \(error.localizedDescription)"; return nil }
        return folder.isEmpty ? name : folder + "/" + name
    }

    /// Back into Drop under the name it had there, when what came after the move failed.
    private func moveBack(_ rel: String, _ i: DropRow) {
        try? FileManager.default.moveItem(at: store.folder.appendingPathComponent(rel), to: i.url)
    }

    /// Make a task…, as the laptop's Drop: the words go through capture (its list, its deadline), the file moves out of Drop into
    /// that list's folder's files/, and the task links it (`nexus://file/…`).
    private func makeTask(_ i: DropRow, _ line: String) {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let folder = store.folder
        Task {
            do {
                let made = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("capture", [("text", .string(text))], folder: folder) }.value
                let list = made["path"]?.string ?? ""
                let dir = (list as NSString).deletingLastPathComponent
                let id = made["id"]?.string
                guard let to = moveOut(i, into: dir.isEmpty ? "files" : dir + "/files") else {
                    if let id { _ = try? await Task.detached { try SharedBackend.shared.call("taskEdit", [("id", .string(id)), ("delete", .bool(true))], folder: folder) }.value }
                    store.reload()
                    return
                }
                let name = (to as NSString).lastPathComponent
                if let id {
                    let src: JSONValue = .object([("url", .string(DropFolder.fileLink(to))), ("label", .string(name))])
                    _ = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("taskEdit", [("id", .string(id)), ("set", .object([("source", src)]))], folder: folder) }.value
                }
                let touched = list.isEmpty ? [i.rel, to] : [i.rel, to, list]
                store.reload()
                store.didWrite(listChanged: true, touched: touched)
                sync.wake(touched: touched)
                let title = made["title"]?.string ?? text
                let place = made["label"]?.string ?? "the Inbox"
                // where it went, Open, Undo: the task out again and the file back into Drop
                let back: String = to
                Added.task(store, id: id, title: title, place: place, words: "Made “\(title)” in \(place), with \(name)",
                           undoAlso: { moveBack(back, i) }, after: { reload() })
            } catch {
                store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            }
            reload()
        }
    }

    /// Keep in your Brain, as the laptop's Drop: the file goes into brain/files and becomes a kept item there (out of Drop, so it
    /// isn't shown twice); back into Drop when the Brain can't take it.
    private func keepInBrain(_ i: DropRow) {
        guard let to = moveOut(i, into: "brain/files") else { return }
        let folder = store.folder
        let from = Device.isPhone ? "iphone" : "ipad"
        Task {
            do {
                let kept = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                    SharedBackend.shared.changed([to])
                    return try SharedBackend.shared.call("brainCapture", [("file", .string(to)), ("place", .string("Drop")), ("from", .string(from))], folder: folder)
                }.value
                store.didWrite(listChanged: true)
                sync.wake(touched: nil)
                store.toast = .init(message: "Kept “\(kept["title"]?.string ?? i.name)” in your Brain")
            } catch {
                moveBack(to, i)
                store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            }
            reload()
        }
    }

    /// The photos sent with this one: pictures from the same device that came within 15 minutes of it (PaperJob.sentWith).
    private func sentWith(_ i: DropRow) -> [DropRow] {
        PaperJob.sentWith(i, items, path: \.rel, from: { $0.record?.from ?? ($0.record?.here == true ? "here" : "") }, at: \.at, isImage: \.isPaperPhoto)
    }

    /// Question bank…, as the laptop's Drop: the photos move out of Drop into a job (Capture/papers/<id>/) that the computer
    /// reading on its own sorts; Running now shows how far it got. Undo puts them back while nobody has started on them.
    private func toBank(_ pics: [DropRow], _ note: String) {
        let folder = store.folder
        let paths: [JSONValue] = pics.map { .string($0.rel) }
        let words = note.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                let r = try await Task.detached(priority: .userInitiated) {
                    try SharedBackend.shared.call("paperPhotosAdd", [("paths", .array(paths)), ("move", .bool(true)), ("note", .string(words))], folder: folder)
                }.value
                store.didWrite(listChanged: true, touched: pics.map(\.rel))
                sync.wake(touched: nil)
                await PaperJobsWatch.refresh(folder)
                var toast = NexusStore.Toast(message: "\(pics.count == 1 ? "1 photo" : "\(pics.count) photos") for \(r["where"]?.string ?? "the question bank"): Claude sorts them (Running now shows how far)")
                if let id = r["id"]?.string {
                    toast.action = .init(label: "Undo", testId: "toast-bank-undo") {
                        Task {
                            do {
                                _ = try await Task.detached { try SharedBackend.shared.call("paperPhotosCancel", [("id", .string(id))], folder: folder) }.value
                            } catch { store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription }
                            store.didWrite(listChanged: true)
                            sync.wake(touched: nil)
                            await PaperJobsWatch.refresh(folder)
                            reload()
                        }
                    }
                }
                store.toast = toast
            } catch {
                store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            }
            reload()
        }
    }

    // MARK: doing things

    private func reload() { items = DropRow.list(store.folder) }

    private func open(_ i: DropRow) {
        opened(i)
        if i.isBoard { store.openBoard = .init(path: i.rel, focus: nil); return }
        if i.isFolder { store.toast = .init(message: "Folders in Drop open in the Files app or in Files here"); return }
        if ModelOpen.opens(i.url) { solid = ModelOpen(url: i.url) } else { preview = i.url }
    }

    /// Files into Drop (a free name when one is taken), then a sync soon.
    private func add(_ urls: [URL], scoped: Bool, rename: [URL: String] = [:]) {
        if !Self.copyIn(urls, scoped: scoped, rename: rename, store: store, sync: sync).isEmpty { reload() }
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

    /// To the bin, as Files does.
    private func remove(_ rows: [DropRow]) {
        let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)).replacingOccurrences(of: ":", with: "")
        var touched: [String] = []
        for i in rows {
            let bin = store.folder.appendingPathComponent(".trash/\(stamp)", isDirectory: true).appendingPathComponent(i.rel)
            do {
                try FileManager.default.createDirectory(at: bin.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: i.url, to: bin)
                touched.append(i.rel)
            } catch { store.problem = "Couldn't delete “\(i.name)”: \(error.localizedDescription)" }
        }
        guard !touched.isEmpty else { return }
        store.didWrite(listChanged: true, touched: touched)
        sync.wake(touched: touched)
        store.toast = .init(message: touched.count == 1 ? "Moved “\((touched[0] as NSString).lastPathComponent)” to the bin" : "Moved \(touched.count) files to the bin")
        reload()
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

/// One file or folder in Drop, with where it came from (this device's record).
struct DropRow: Identifiable, Equatable {
    let entry: FileEntry
    let record: DropItem?
    /// When it came or went (the record's time, else the file's).
    let at: Date
    let isNew: Bool

    var id: String { entry.rel }
    var rel: String { entry.rel }
    var url: URL { entry.url }
    var name: String { entry.name }
    var isFolder: Bool { entry.isFolder }
    var isBoard: Bool { entry.isBoard }
    var isImage: Bool { ["jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tif", "tiff", "bmp"].contains(entry.ext) }
    /// a photo the question bank can take (its PDF is made of JPEGs and PNGs; Drop's own photos are JPEGs)
    var isPaperPhoto: Bool { !isFolder && ["jpg", "jpeg", "png"].contains(entry.ext) }

    /// "From Duo", "Sent from here", or "In Drop" (put there by hand, no record).
    var who: String {
        guard let r = record else { return "In Drop" }
        if r.here { return "Sent from here" }
        return r.from.isEmpty ? "From another device" : "From \(r.from)"
    }

    /// Drop's entries, newest first.
    static func list(_ folder: URL) -> [DropRow] {
        let dir = folder.appendingPathComponent(DropFolder.folder, isDirectory: true)
        let log = DropLog.read(folder)
        let seen = DropCount.seen
        return FileEntry.list(dir, rel: DropFolder.folder, showHidden: false).map { e in
            let r = log.record(for: e.rel)
            let at = r.flatMap { DropFolder.date($0.at) } ?? e.modified ?? .distantPast
            let new = r.map { !$0.here && !$0.from.isEmpty } == true && at > seen
            return DropRow(entry: e, record: r, at: at, isNew: new)
        }
        .sorted { ($0.at, $1.name) > ($1.at, $0.name) }
    }

    /// "2026-11-22 1904", for a photo taken here
    static func stampName(_ d: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: d)
        return String(format: "%04d-%02d-%02d %02d%02d%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }
}

/// A row: a picture's thumbnail or the file's symbol, its name, who sent it and when, its size.
struct DropRowView: View {
    let row: DropRow
    let isNew: Bool

    var body: some View {
        HStack(spacing: 12) {
            DropPic(row: row, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.entry.display).fontWeight(isNew ? .semibold : .regular).lineLimit(1).truncationMode(.middle)
                Text(subtitle).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
                    .accessibilityIdentifier("drop-who")
            }
            Spacer(minLength: 6)
            if isNew {
                Text("New").font(.nx(.caption, .semibold)).padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Theme.accent.opacity(0.15), in: Capsule()).foregroundStyle(Theme.accent)
                    .accessibilityIdentifier("drop-new")
            }
        }
        .contentShape(Rectangle())
    }

    private var subtitle: String {
        var parts = [row.who, DropRowView.ago(row.at)]
        if let s = row.entry.size { parts.append(ByteCountFormatter.string(fromByteCount: s, countStyle: .file)) }
        return parts.joined(separator: " · ")
    }

    static func ago(_ d: Date, now: Date = Date()) -> String {
        let m = Int(now.timeIntervalSince(d) / 60)
        if m < 1 { return "just now" }
        if m < 60 { return "\(m) min ago" }
        if Calendar.current.isDateInToday(d) { return "today " + d.formatted(date: .omitted, time: .shortened) }
        if Calendar.current.isDateInYesterday(d) { return "yesterday " + d.formatted(date: .omitted, time: .shortened) }
        return d.formatted(date: .abbreviated, time: .omitted)
    }

    nonisolated static func thumbnail(_ u: URL) -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: 160]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// The sidebar's count: files from other devices since Drop was last looked at. Plain numbers in its cache key (ci-lessons, Nov 21).
enum DropCount {
    private static let key = "dropSeen"
    static var seen: Date { Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: key)) }
    static func markSeen() { UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: key); cache = nil }

    /// arrivals not opened yet (DropMap.key), on this device
    private static let waiting = "dropUnopened"
    static var unopened: [String] { UserDefaults.standard.stringArray(forKey: waiting) ?? [] }
    static func arrived(_ new: [DropItem]) {
        if !new.isEmpty { UserDefaults.standard.set(DropMap.arrived(unopened, new), forKey: waiting) }
    }
    static func opened(_ i: DropItem) { UserDefaults.standard.set(unopened.filter { $0 != DropMap.key(i) }, forKey: waiting) }

    private struct Key: Equatable { let folder: String; let loaded: Double; let version: Int; let seen: Double }
    private static var cache: (key: Key, n: Int)?

    static func new(_ store: NexusStore, version: Int) -> Int? {
        let k = Key(folder: store.folder.path, loaded: store.snapshot.loadedAt.timeIntervalSince1970, version: version,
                    seen: UserDefaults.standard.double(forKey: key))
        if let c = cache, c.key == k { return c.n == 0 ? nil : c.n }
        let n = DropRow.list(store.folder).filter(\.isNew).count
        cache = (k, n)
        return n == 0 ? nil : n
    }
}

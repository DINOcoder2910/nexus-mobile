import SwiftUI
import UniformTypeIdentifiers
import NexusCore

/// What Share to Nexus (ShareToNexusIntent) handed over: each shared thing as a file in the app's caches, until the sheet is done.
struct ShareIn: Identifiable, Equatable {
    struct Item: Identifiable, Equatable {
        let id = UUID()
        var name: String
        var type: String?
        var url: URL
    }
    let id = UUID()
    var items: [Item]

    /// The shared things written to caches/Shared-in/<id>/ (the intent's data lives only as long as its call).
    static func stash(_ files: [(name: String, type: String?, data: Data)]) -> ShareIn {
        let base: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir: URL = base.appendingPathComponent("Shared-in", isDirectory: true).appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var out: [Item] = []
        var n = 1
        for f in files {
            let clean: String = BoardFormat.freeName(f.name.isEmpty ? "Shared \(n)" : f.name, taken: Set(out.map(\.name)))
            let url: URL = dir.appendingPathComponent(clean)
            if (try? f.data.write(to: url, options: [.atomic, .completeFileProtection])) != nil { out.append(Item(name: clean, type: f.type, url: url)) }
            n += 1
        }
        return ShareIn(items: out)
    }

    /// A pass or a picture another app opened in Nexus; nil: something else. The app's own copy (Documents/Inbox) goes once it is read:
    /// what is for the Wallet leaves nothing plain behind. A file of his, opened where it is, is only read.
    static func opened(_ url: URL) -> ShareIn? {
        let type = UTType(filenameExtension: url.pathExtension)
        guard WalletIn.isPass(name: url.lastPathComponent, type: nil) || type?.conforms(to: .image) == true else { return nil }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return nil }
        let inbox = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Inbox", isDirectory: true)
        if url.deletingLastPathComponent().resolvingSymlinksInPath().path == inbox.resolvingSymlinksInPath().path { try? FileManager.default.removeItem(at: url) }
        return stash([(url.lastPathComponent, type?.identifier, data)])
    }

    /// At launch: what a share left when Nexus was closed in the middle of it.
    @MainActor static func sweep() {
        guard WindowRouter.shared.shareIn == nil else { return }
        let base: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Shared-in", isDirectory: true)
        try? FileManager.default.removeItem(at: base)
    }
}

/// Share to Nexus (Dec 10 2026): what was shared, then where it goes. Capture opens the one Capture box with the photo and the
/// link or words, for a note and Claude's sort; a notebook makes boards (ShareSave, as Save to Nexus does); a place puts files in a
/// class's or project's files/ (links and words become its tasks), or in Drop for the other devices.
struct ShareInSheet: View {
    let share: ShareIn
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @State private var done: String?
    /// the notebook or place list pushed; emptied once one is picked, so the result shows (train 12, Dec 11: it stayed pushed)
    @State private var path: [String] = []
    /// Make smaller's box, and the shared things that go on as their smaller files (Sources/Smaller)
    @State private var smaller: SmallerAsk?
    @State private var lighter: [UUID: URL] = [:]
    /// the Wallet is reading what was shared
    @State private var reading = false
    @State private var walletProblem: String?

    private struct Loaded: Identifiable {
        let id: UUID
        var item: ShareIn.Item
        var data: Data
        var kind: Shared.Kind
        var image: UIImage?
    }

    private var loaded: [Loaded] {
        var out: [Loaded] = []
        for var it in share.items {
            if let u = lighter[it.id] { it.url = u; it.name = u.lastPathComponent }
            // a sound or a film stays in its file (an hour's voice memo is hundreds of MB): it goes to Recordings from there
            if Shared.isSound(typeId: it.type, name: it.name) { out.append(Loaded(id: it.id, item: it, data: Data(), kind: .sound, image: nil)); continue }
            guard let data = try? Data(contentsOf: it.url) else { continue }
            let kind: Shared.Kind = Shared.kind(typeId: it.type, name: it.name, data: data)
            let image: UIImage? = kind == .image ? UIImage(data: data) : nil
            out.append(Loaded(id: it.id, item: it, data: data, kind: kind, image: image))
        }
        return out
    }

    /// The words Capture starts from: a shared link or some shared words.
    private func words(_ l: [Loaded]) -> String? {
        for x in l {
            switch x.kind {
            case .link(let u): return u
            case .text(let t): return t
            default: continue
            }
        }
        return nil
    }

    /// Shared words that aren't a link, for Translate.
    private func plain(_ l: [Loaded]) -> String? {
        for x in l { if case .text(let t) = x.kind { return t } }
        return nil
    }

    var body: some View {
        let l: [Loaded] = loaded
        let photo: Loaded? = l.first { $0.image != nil }
        let said: String? = words(l)
        NavigationStack(path: $path) {
            List {
                Section {
                    ForEach(l) { x in row(x) }
                    if l.isEmpty { Text("Nothing Nexus can keep was shared.").foregroundStyle(Kit.muted) }
                } header: { SectionTitle(title: l.count == 1 ? "Shared" : "Shared (\(l.count))") }
                if done == nil { shrink }
                if let done {
                    Section {
                        Label(done, systemImage: "checkmark.circle").accessibilityIdentifier("share-done")
                    }
                } else if !l.isEmpty && store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil {
                    if forWallet(l) {
                        Section {
                            Button { toWallet(l) } label: { choice("Wallet", "Locked, and Claude doesn’t see it: a pass, a card, an ID, a password", "lock") }
                                .disabled(reading)
                                .accessibilityIdentifier("share-wallet")
                            if reading { LoadingNote(what: "Reading it on this \(Device.name)") }
                        } footer: {
                            if let p = walletProblem { Text(p).foregroundStyle(Theme.late).accessibilityIdentifier("share-wallet-problem") }
                        }
                    }
                    // (a pass is for the Wallet and nothing else)
                    if !onlyPasses {
                    Section {
                        if l.contains(where: { $0.kind == .sound }) {
                            Button { Task { await toRecordings(l) } } label: {
                                choice("Add to Recordings", "Nexus writes it down and Claude reads it; join it with the same meeting from another device", "waveform")
                            }
                            .accessibilityIdentifier("share-recordings")
                        }
                        if photo != nil || said != nil {
                            Button {
                                let start = NexusStore.CaptureStart(workstream: nil, parent: nil, plan: nil, text: said.map { $0 + " " },
                                                                    photo: photo?.data)
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { store.capture = start }
                            } label: {
                                choice("Capture", "Add a note; Claude sorts it", "plus.bubble")
                            }
                            .accessibilityIdentifier("share-capture")
                        }
                        TranslateShareRow(picture: photo?.image, words: plain(l)) { choice("Translate", "The words in it, in another language", "character.bubble") }
                        NavigationLink(value: "notebook") {
                            choice("Add to a notebook", "a PDF or a photo becomes a board", "rectangle.on.rectangle")
                        }
                        .accessibilityIdentifier("share-notebook")
                        NavigationLink(value: "place") {
                            choice("Put it in a place", "a course, a project, or Drop", "folder")
                        }
                        .accessibilityIdentifier("share-place")
                    } header: { SectionTitle(title: "Send it to") } footer: {
                        if l.count > 1 && (photo != nil || said != nil) {
                            Text("Capture takes the first photo and the link or words; a notebook or a place takes everything.")
                        }
                    }
                    }
                }
            }
            .navigationDestination(for: String.self) { d in
                if d == "notebook" { notebooks(l) } else { places(l) }
            }
            .sheet(item: $smaller) { a in
                SmallerSheet(ask: a, keep: store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil
                    ? { u in if let it = share.items.first(where: { $0.url == a.url }) { lighter[it.id] = u } } : nil)
            }
            .navigationTitle("Share to Nexus")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(done == nil ? "Cancel" : "Done") { dismiss() } }
            }
        }
        .onDisappear { ShareInSheet.clean(share) }
    }

    /// Make smaller, for each shared picture, film or PDF not made smaller yet: straight on to the system's Share sheet, nothing kept.
    /// (Asked of its name: a film is "a sound" here, and its bytes were never read.)
    @ViewBuilder private var shrink: some View {
        let can: [ShareIn.Item] = share.items.filter { lighter[$0.id] == nil && Smaller.kind(name: $0.name, type: $0.type) != nil }
        if !can.isEmpty {
            Section {
                ForEach(can) { it in
                    Button {
                        if let k = Smaller.kind(name: it.name, type: it.type) { smaller = SmallerAsk(url: it.url, name: it.name, kind: k) }
                    } label: {
                        choice("Make smaller", can.count == 1 ? "for WhatsApp or email, then share it on; nothing is kept here" : it.name, "arrow.down.right.and.arrow.up.left")
                    }
                    .accessibilityIdentifier("share-smaller")
                }
            }
        }
    }

    private func row(_ x: Loaded) -> some View {
        HStack(spacing: 12) {
            if let img = x.image {
                Image(uiImage: img).resizable().scaledToFill().frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Image(systemName: Self.icon(x.kind)).font(.nx(.title3)).foregroundStyle(Theme.accent).frame(width: 52, height: 52)
            }
            Text(Self.label(x.kind, name: x.item.name)).font(.nx(.body)).lineLimit(2)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("share-item")
    }

    private func choice(_ title: String, _ sub: String, _ icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.nx(.title3)).foregroundStyle(Theme.accent).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.nx(.body, .semibold))
                Text(sub).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
        .padding(.vertical, 4)
    }

    static func icon(_ k: Shared.Kind) -> String {
        switch k {
        case .pdf: return "doc.richtext"
        case .image: return "photo"
        case .link: return "link"
        case .text: return "text.alignleft"
        case .sound: return "waveform"
        default: return "doc"
        }
    }

    static func label(_ k: Shared.Kind, name: String) -> String {
        switch k {
        case .link(let u): return u
        case .text(let t): return t
        default: return name
        }
    }

    // MARK: the Wallet

    private var onlyPasses: Bool { share.items.allSatisfy { WalletIn.isPass(name: $0.name, type: $0.type) } }

    /// All of it can go there: passes, pictures, PDFs and words.
    private func forWallet(_ l: [Loaded]) -> Bool {
        !l.isEmpty && l.allSatisfy { x in
            if WalletIn.isPass(name: x.item.name, type: x.item.type) { return true }
            switch x.kind {
            case .image, .pdf, .text: return true
            default: return false
            }
        }
    }

    /// Read here, then the Wallet's own form with what was found, to check and save. The shared copy goes with this sheet.
    private func toWallet(_ l: [Loaded]) {
        reading = true
        walletProblem = nil
        var said: [String] = [], things: [WalletThing] = []
        for x in l {
            if case .text(let t) = x.kind { said.append(t) } else { things.append(WalletThing(name: x.item.name, type: x.item.type, data: x.data)) }
        }
        Task {
            let found = await WalletIn.found(said: said.joined(separator: "\n"), things: things)
            reading = false
            guard let found else { walletProblem = "The Wallet couldn’t read it. Nothing was kept."; return }
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { store.walletIn = .init(start: .found(found)) }
        }
    }

    // MARK: Recordings

    /// each sound or film becomes a recording (ShareSounds, as Save to Nexus does); the first opens in Recordings
    private func toRecordings(_ l: [Loaded]) async {
        let r = await ShareSounds.add(l.filter { $0.kind == .sound }.map { Optional($0.item.url) })
        if !r.paths.isEmpty { sync.wake(touched: r.paths) }
        done = r.summary ?? "Nothing went to Recordings."
        if let first = r.paths.first {
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { store.recordingOpen = first }
        }
    }

    // MARK: a notebook

    private func flat(_ nbs: [Notebook]) -> [Notebook] {
        var out: [Notebook] = []
        for nb in nbs {
            out.append(nb)
            out.append(contentsOf: flat(nb.notebooks))
        }
        return out
    }

    private func notebooks(_ l: [Loaded]) -> some View {
        let all: [Notebook] = flat(store.notebooks())
        let hasShared: Bool = all.contains { $0.depth == 0 && $0.name == Shared.defaultNotebook }
        return List {
            if !hasShared {
                Button { toNotebook(l, nil) } label: { Label("\(Shared.defaultNotebook) (new)", systemImage: "plus.rectangle.on.folder") }
                    .accessibilityIdentifier("share-nb-new")
            }
            ForEach(all) { nb in
                Button { toNotebook(l, nb.path) } label: {
                    Label(nb.name, systemImage: "rectangle.on.rectangle").padding(.leading, CGFloat(nb.depth) * 16)
                }
                .accessibilityIdentifier("share-nb-\(nb.name)")
            }
        }
        .navigationTitle("Add to a notebook")
    }

    private func toNotebook(_ l: [Loaded], _ dir: String?) {
        var files: [(name: String, type: String?, data: Data)] = []
        for x in l { files.append((x.item.name, x.item.type, x.data)) }
        let r = ShareSave.save(files, notebook: nil, inDir: dir, store: store)
        if r.anything {
            store.boardsChanged(listChanged: true)
            store.reload()
            sync.wake(touched: nil)
        }
        done = r.summary
        path = []
    }

    // MARK: a place

    private var placeList: [Workstream] {
        var out: [Workstream] = []
        for w in store.snapshot.workstreams.values where !w.parked && !w.finished && w.id != "inbox" { out.append(w) }
        out.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return out
    }

    private func places(_ l: [Loaded]) -> some View {
        List {
            Section {
                Button { toDrop(l) } label: { Label("Drop (to your other devices)", systemImage: "arrow.down.circle") }
                    .accessibilityIdentifier("share-place-drop")
            }
            Section {
                ForEach(placeList, id: \.id) { w in
                    Button { toPlace(l, w) } label: {
                        Label(w.name, systemImage: w.kind == "project" ? "hammer" : "folder")
                    }
                    .accessibilityIdentifier("share-place-\(w.id)")
                }
            } footer: {
                Text("Files go in its Files; a link or some words become one of its tasks.")
            }
        }
        .navigationTitle("Put it in a place")
    }

    /// Files into the place's files/ (a name taken gets " 2"); a link or words become one of its tasks.
    private func toPlace(_ l: [Loaded], _ w: Workstream) {
        let rel: String = w.folder + "/files"
        let dir: URL = store.folder.appendingPathComponent(rel, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var taken = Set((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
        var touched: [String] = []
        var said: [String] = []
        var failed: String?
        for x in l {
            switch x.kind {
            case .link, .text:
                guard let t = Shared.task(x.kind), let id = store.add(title: t.title, workstream: w.id) else { continue }
                if let note = t.note, let task = store.task(id) { store.setNote(task, note) }
                if case .link(let u) = x.kind, let task = store.task(id) { store.setSource(task, url: u, label: Shared.linkLabel(u)) }
                said.append("“\(t.title)”")
            default:
                let ext: String = (x.item.name as NSString).pathExtension
                let stem: String = (x.item.name as NSString).deletingPathExtension
                let name: String = BoardFormat.freeName(stem, taken: taken, suffix: ext.isEmpty ? "" : "." + ext)
                do {
                    if x.kind == .sound { try FolderAccess.writeData(dir.appendingPathComponent(name), Data(contentsOf: x.item.url, options: .mappedIfSafe)) }
                    else { try FolderAccess.writeData(dir.appendingPathComponent(name), x.data) }
                    taken.insert(name)
                    touched.append(rel + "/" + name)
                    said.append("“\(name)”")
                } catch { failed = "Couldn't save “\(x.item.name)”: \(error.localizedDescription)" }
            }
        }
        if !touched.isEmpty {
            store.didWrite(listChanged: true, touched: touched)
            sync.wake(touched: touched)
        }
        if said.isEmpty { done = failed ?? "Nothing Nexus can keep was shared." }
        else { done = "Put " + said.joined(separator: ", ") + " in \(w.name)." }
        path = []
    }

    private func toDrop(_ l: [Loaded]) {
        let urls: [URL] = l.map(\.item.url)
        let written: [String] = DropView.copyIn(urls, scoped: false, store: store, sync: sync)
        done = written.isEmpty ? "Nothing went to Drop." : (written.count == 1 ? "In Drop: it goes to your other devices." : "\(written.count) files in Drop: they go to your other devices.")
        path = []
    }

    static func clean(_ share: ShareIn) {
        guard let first = share.items.first else { return }
        try? FileManager.default.removeItem(at: first.url.deletingLastPathComponent())
    }
}

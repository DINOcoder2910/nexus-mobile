import AppIntents
import UniformTypeIdentifiers
import NexusCore

/// Share into Nexus from Safari, Photos, Files or Mail, with no share extension (so nothing extra to sign when sideloading): a
/// Shortcut set to "Show in Share Sheet" runs this action in the app's own process. A PDF or a photo becomes a board in a notebook
/// ("Shared" unless the Shortcut names one), a link or words a task in the Inbox (NexusCore Shared). Settings › Share into Nexus
/// says how to make the Shortcut.
struct SaveToNexusIntent: AppIntent {
    static let title: LocalizedStringResource = "Save to Nexus"
    static let description = IntentDescription("Saves what you share: a PDF or a photo becomes a board in a notebook, a link or some words a task in the Inbox.")
    static let openAppWhenRun = false

    /// Any file: what it is, is worked out from its type and bytes (NexusCore Shared.kind). (Listing the content types here
    /// needs iOS 18, above the app's lowest iOS.)
    @Parameter(title: "Items")
    var items: [IntentFile]

    @Parameter(title: "Notebook", description: "Where PDFs and photos go. Leave it empty for “Shared”.")
    var notebook: String?

    static var parameterSummary: some ParameterSummary { Summary("Save \(\.$items) to Nexus") { \.$notebook } }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppServices.start()
        let store = AppServices.store
        store.reloadIfChanged()
        // sounds and films go to Recordings (read from their file, not into memory: an hour's voice memo is hundreds of MB)
        let isSound = { (f: IntentFile) in Shared.isSound(typeId: f.type?.identifier, name: f.filename) }
        let sounds = await ShareSounds.add(items.filter(isSound).map { f in ShareSounds.file(url: f.fileURL, name: f.filename, data: { f.data }) })
        // passes go to the Wallet and nowhere else
        let isPass = { (f: IntentFile) in WalletIn.isPass(name: f.filename, type: f.type?.identifier) }
        let passes = items.filter(isPass).map { WalletThing(name: $0.filename, type: $0.type?.identifier, data: $0.data) }
        var wallet: String?
        if !passes.isEmpty {
            switch await WalletIn.keep(said: "", things: passes) {
            case .failed(let why): wallet = why
            case .kept(_, let line): wallet = line
            }
        }
        let rest = items.filter { !isSound($0) && !isPass($0) }
        let r = rest.isEmpty ? nil : ShareSave.save(rest.map { ($0.filename, $0.type?.identifier, $0.data) }, notebook: notebook, store: store)
        if r?.anything == true || !sounds.added.isEmpty || wallet != nil { await AppServices.sync.backgroundCycle(store) }
        // what each part did (the other things' "nothing kept" only when no sound was added either)
        let said = [sounds.summary, wallet, (r?.anything == true || (sounds.summary == nil && wallet == nil)) ? r?.summary : nil].compactMap { $0 }
        return .result(dialog: IntentDialog(stringLiteral: said.isEmpty ? "Nothing Nexus can keep was shared." : said.joined(separator: " ")))
    }
}

/// Sounds and films shared in (a Voice Memos recording, the Phone app's call recording, a screen recording): each becomes a
/// recording in Recordings (RecordingService.importShared), written down on this device and read by Claude. One made at the same
/// time as another recording (the laptop's call of the same meeting) is said, so Recordings can join them into one.
@MainActor
enum ShareSounds {
    struct Result {
        var added: [String] = []
        var paths: [String] = []
        var problem: String?
        /// the recordings made at the same time as what was added (their titles)
        var sameTime: [String] = []

        var summary: String? {
            if added.isEmpty { return problem }
            var s = added.count == 1 ? "Added “\(added[0])” to Recordings: Nexus writes it down now." : "Added \(added.count) recordings to Recordings: Nexus writes them down now."
            if let t = sameTime.first { s += " It was recorded at the same time as “\(t)”: open it in Recordings to join them into one meeting." }
            return s
        }
    }

    /// a shared thing as a file to read: its own file when the share gave one, else its bytes written to the caches
    static func file(url: URL?, name: String, data: () -> Data) -> URL? {
        if let url, FileManager.default.fileExists(atPath: url.path) { return url }
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Shared-sound", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let to = dir.appendingPathComponent(name.isEmpty ? "Recording.m4a" : name)
        try? FileManager.default.removeItem(at: to)
        return (try? data().write(to: to)) != nil ? to : nil
    }

    static func add(_ files: [URL?]) async -> Result {
        var r = Result()
        let rec = RecordingService.shared
        for case let url? in files {
            if let path = await rec.importShared(url) {
                r.paths.append(path)
                let all = Recordings.list(AppServices.store.folder)
                r.added.append(all.first { $0.path == path }?.meta.title ?? (url.deletingPathExtension().lastPathComponent))
                for e in Recordings.sameTime(as: path, in: all) where !r.sameTime.contains(e.meta.title) { r.sameTime.append(e.meta.title) }
            } else { r.problem = rec.problem ?? "That sound couldn't be added." }
            if url.path.contains("/Shared-sound/") { try? FileManager.default.removeItem(at: url) }
        }
        return r
    }
}

/// Share to Nexus (Dec 10 2026, his ask: "add media, add to a notebook or send to Capture with a note, or put it in a place myself"):
/// the Share Sheet's Shortcut runs this, Nexus opens on what was shared (ShareInSheet), and he picks: Capture (the one Capture box,
/// with the photo or link and his note; Claude sorts it), a notebook, or a place (a class's or project's files, or Drop).
struct ShareToNexusIntent: AppIntent {
    static let title: LocalizedStringResource = "Share to Nexus"
    static let description = IntentDescription("Opens Nexus on what you share: send it to Capture with a note for Claude, lock it in your Wallet, add it to a notebook, or put it in a course, a project or Drop.")
    static let openAppWhenRun = true

    @Parameter(title: "Items")
    var items: [IntentFile]

    static var parameterSummary: some ParameterSummary { Summary("Share \(\.$items) to Nexus") }

    @MainActor
    func perform() async throws -> some IntentResult {
        WindowRouter.shared.shareIn = ShareIn.stash(items.map { ($0.filename, $0.type?.identifier, $0.data) })
        return .result()
    }
}

/// Words or a link straight from the Share Sheet's text (a Shortcut's input as text, or Siri's "save this to Nexus").
struct SaveTextToNexusIntent: AppIntent {
    static let title: LocalizedStringResource = "Save text to Nexus"
    static let description = IntentDescription("Puts a link or some words in the Nexus Inbox as a task.")
    static let openAppWhenRun = false

    @Parameter(title: "Text or link")
    var text: String

    static var parameterSummary: some ParameterSummary { Summary("Save \(\.$text) to the Nexus Inbox") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppServices.start()
        let store = AppServices.store
        store.reloadIfChanged()
        if let words = WalletCatch.siri(text) {
            switch await WalletIn.keep(said: words) {
            case .failed(let why): return .result(dialog: IntentDialog(stringLiteral: why))
            case .kept(_, let line):
                await AppServices.sync.backgroundCycle(store)
                return .result(dialog: IntentDialog(stringLiteral: line))
            }
        }
        let r = ShareSave.save([("text.txt", UTType.plainText.identifier, Data(text.utf8))], notebook: nil, store: store)
        if r.anything { await AppServices.sync.backgroundCycle(store) }
        return .result(dialog: IntentDialog(stringLiteral: r.summary))
    }
}

/// Writes shared things into the data folder (the intents above; the app's own drop and paste could use it too).
@MainActor
enum ShareSave {
    struct Result {
        var boards: [String] = []
        var tasks: [String] = []
        var skipped = 0
        var problem: String?
        var notebook = Shared.defaultNotebook

        var anything: Bool { !boards.isEmpty || !tasks.isEmpty }

        var summary: String {
            if let problem, !anything { return problem }
            var parts: [String] = []
            if boards.count == 1 { parts.append("“\(boards[0])” to \(notebook)") }
            if boards.count > 1 { parts.append("\(boards.count) boards to \(notebook)") }
            if tasks.count == 1 { parts.append("“\(tasks[0])” to the Inbox") }
            if tasks.count > 1 { parts.append("\(tasks.count) tasks to the Inbox") }
            var s = parts.isEmpty ? "Nothing Nexus can keep was shared." : "Saved " + parts.joined(separator: " and ") + "."
            if skipped > 0 && !parts.isEmpty { s += " \(skipped) item\(skipped == 1 ? "" : "s") Nexus can't keep left out." }
            return s
        }
    }

    /// `inDir`: a notebook picked in the app (Share to Nexus), as its path ("notebooks/Chem/R3"); else `want`, typed in the Shortcut.
    static func save(_ items: [(name: String, type: String?, data: Data)], notebook want: String?, inDir: String? = nil, store: NexusStore) -> Result {
        var r = Result()
        guard store.snapshot.isDataFolder, store.snapshot.readOnlyReason == nil else {
            r.problem = store.snapshot.readOnlyReason ?? "Set up the Nexus folder in the app first."
            return r
        }
        r.notebook = inDir.map { ($0 as NSString).lastPathComponent } ?? Shared.notebook(want)
        let dir = inDir ?? BoardFormat.notebooks + "/" + r.notebook
        let actions = NotebookActions()
        for it in items {
            let kind = Shared.kind(typeId: it.type, name: it.name, data: it.data)
            do {
                switch kind {
                case .pdf:
                    try makeFolder(dir, store)
                    r.boards.append(try pdfBoard(it.data, named: Shared.boardName(fileName: it.name, kind: kind), in: dir, actions, store))
                case .image:
                    guard let img = BoardImage.prepare(data: it.data) else { r.skipped += 1; continue }
                    try makeFolder(dir, store)
                    r.boards.append(try photoBoard(img, named: Shared.boardName(fileName: it.name, kind: kind), in: dir, actions, store))
                case .link, .text:
                    guard let t = Shared.task(kind), let id = store.add(title: t.title, workstream: QuickAdd.home(t.title, store: store)) else { r.skipped += 1; continue }
                    if let note = t.note, let task = store.task(id) { store.setNote(task, note) }
                    // a link keeps where it came from: the task's From opens the page again (the laptop's `source:`)
                    if case .link(let u) = kind, let task = store.task(id) { store.setSource(task, url: u, label: Shared.linkLabel(u)) }
                    r.tasks.append(t.title)
                case .unknown, .sound:
                    // (a sound goes to Recordings before this: ShareSounds)
                    r.skipped += 1
                }
            } catch {
                r.problem = "Couldn't save “\(it.name)”: \(error.localizedDescription)"
            }
        }
        return r
    }

    private static func makeFolder(_ dir: String, _ store: NexusStore) throws {
        try FileManager.default.createDirectory(at: store.folder.appendingPathComponent(dir, isDirectory: true), withIntermediateDirectories: true)
    }

    /// The PDF beside the board (as on the laptop), its pages down the board. Returns the board's name.
    private static func pdfBoard(_ data: Data, named name: String, in dir: String, _ actions: NotebookActions, _ store: NexusStore) throws -> String {
        let folder = store.folder.appendingPathComponent(dir, isDirectory: true)
        let pdf = BoardFormat.freeName(name, taken: NotebookActions.names(in: folder), suffix: ".pdf")
        try FolderAccess.writeData(folder.appendingPathComponent(pdf), data)
        let it = BoardItem(id: "pdf1", type: "pdf", x: 60, y: 60, fields: [
            ("src", .string("../" + pdf)), ("w", .number(BoardFormat.pdfWidth)), ("gap", .number(BoardFormat.pdfGap)),
        ])
        let rel = try actions.makeBoard(name, in: dir, store, items: [it])
        return ((rel as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    /// The photo in the board's files, at the top left. Returns the board's name.
    private static func photoBoard(_ img: BoardImage.Prepared, named name: String, in dir: String, _ actions: NotebookActions, _ store: NexusStore) throws -> String {
        let file = "files/photo" + img.ext
        let scale = min(1, 1000 / max(1, Double(img.size.width)))
        let it = BoardItem(id: "img1", type: "image", x: 60, y: 60, fields: [
            ("src", .string(file)), ("w", .number((Double(img.size.width) * scale).rounded())), ("h", .number((Double(img.size.height) * scale).rounded())),
        ])
        let rel = try actions.makeBoard(name, in: dir, store)
        let board = store.folder.appendingPathComponent(rel, isDirectory: true)
        try FolderAccess.writeData(board.appendingPathComponent(file), img.data)
        var c = BoardContent()
        c.items = [it]
        _ = try BoardFiles.save(c, to: board, write: { u, t in try FolderAccess.write(u, t) })
        store.boardsChanged(listChanged: true)
        return ((rel as NSString).lastPathComponent as NSString).deletingPathExtension
    }
}

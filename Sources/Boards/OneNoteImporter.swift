import UIKit
import UniformTypeIdentifiers
import NexusCore

/// Import from OneNote's four steps, as the laptop's dialog has them (nexus desktop/src/onenote/OneNote.tsx): choose, look inside, what is
/// in it, the import, and what came over. OneNoteSheet draws it; the work is OneNoteJob's.
@MainActor
@Observable
final class OneNoteImporter {
    enum Step {
        case choose(String?)
        case scan(String)
        case preview(OneNoteScan)
        /// the line, and how far (0...1)
        case run(String, Double)
        case failed(String)
        case done(OneNoteResult)
    }

    private(set) var step = Step.choose(nil)
    /// the name the notebook gets, typed over in the preview
    var name = ""

    /// he pressed Stop
    private(set) var stopped = false

    /// the class it is filed under
    @ObservationIgnored private let subject: String
    @ObservationIgnored private var job: OneNoteJob?
    /// onenoteOpen's answer: what was chosen
    @ObservationIgnored private var opened: JSONValue?
    /// this app's own copy of what was chosen, in its temporary folder
    @ObservationIgnored private var copy: URL?
    @ObservationIgnored private var looking: Task<Void, Never>?

    init(subject: String) { self.subject = subject }

    var importing: Bool { if case .run = step { return true }; return false }

    // MARK: choose

    /// No app here says what a .one or a .onepkg is, so iOS makes up a type for them and the picker greys them out by type: every file
    /// can be chosen, and the backend says when it isn't a notebook.
    private static let types: [UTType] = [.zip, .data]

    func pickFile(_ store: NexusStore) {
        if let t = TestHooks.oneNotePick(folder: false) { look(t, store); return }
        FilePicker.pick(Self.types, multiple: false) { [weak self] in if let u = $0.first { self?.look(u, store) } }
    }

    func pickFolder(_ store: NexusStore) {
        if let t = TestHooks.oneNotePick(folder: true) { look(t, store); return }
        FilePicker.pickFolder { [weak self] in if let u = $0 { self?.look(u, store) } }
    }

    func chooseAnother() {
        clean()
        step = .choose(nil)
    }

    // MARK: look inside

    private func look(_ url: URL, _ store: NexusStore) {
        clean()
        step = .scan("Opening \(url.lastPathComponent)…")
        let folder = store.folder
        looking = Task { @MainActor in
            do {
                let mine = try await OneNoteCopy.make(url)
                if Task.isCancelled { OneNoteCopy.remove(mine); return }
                copy = mine
                let src = mine.path
                let open = try await Task.detached(priority: .userInitiated) {
                    try SharedBackend.shared.call("onenoteOpen", [("src", .string(src))], folder: folder)
                }.value
                if Task.isCancelled { return }
                opened = open
                let j = OneNoteJob(folder: folder)
                job = j
                let v = try await j.run(.object([("t", .string("scan")), ("open", open)])) { [weak self] p in
                    if let line = OneNoteWords.looking(p) { self?.step = .scan(line) }
                }
                if Task.isCancelled { return }
                guard let scan = OneNoteScan(v) else { throw OneNoteJob.Failure(message: "The notebook couldn't be read") }
                name = scan.notebook
                step = .preview(scan)
            } catch {
                if Task.isCancelled { return }
                clean()
                step = .choose(error.localizedDescription)
            }
        }
    }

    // MARK: import

    func run(_ scan: OneNoteScan, _ store: NexusStore) {
        guard let opened, !importing else { return }
        let folder = store.folder, subject = subject
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let j = OneNoteJob(folder: folder)
        job = j
        stopped = false
        step = .run("Starting…", 0)
        // (a screen that sleeps stops the work)
        let awake = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        // held by the task, not the sheet: a sheet that goes still files or closes what was written
        Task { @MainActor in
            var after: Step
            do {
                let v = try await j.run(.object([("t", .string("run")), ("open", opened), ("name", .string(typed.isEmpty ? scan.notebook : typed))])) { [weak self] p in
                    guard let self, case .run(_, let was) = step, let now = OneNoteWords.importing(p, pages: scan.pages) else { return }
                    step = .run(now.line, now.share ?? was)
                }
                guard let r = OneNoteResult(v) else { throw OneNoteJob.Failure(message: "The importer gave no notebook") }
                try await Self.finish(r.path, subject, folder)
                after = .done(r)
            } catch {
                await j.settled()
                try? await Self.finish("", "", folder)
                after = .failed(error.localizedDescription)
            }
            if !awake { UIApplication.shared.isIdleTimerDisabled = false }
            // the class's notebooks, the sidebar and sync look at the new folder
            if let made = j.made { store.boardsChanged(listChanged: true, touched: [made]) }
            clean()
            step = after
        }
    }

    func stop() {
        stopped = true
        job?.stop()
    }

    /// The sheet is gone: whatever is still going ends.
    func close() {
        looking?.cancel()
        job?.stop()
        if !importing { clean() }
    }

    /// Files it under the class (no path: only lets go of what was chosen), and the backend reads the folder again.
    private static func finish(_ path: String, _ subject: String, _ folder: URL) async throws {
        try await Task.detached(priority: .userInitiated) {
            _ = try SharedBackend.shared.call("onenoteFinish", [("path", .string(path)), ("subject", .string(subject))], folder: folder)
        }.value
    }

    private func clean() {
        looking = nil
        job = nil
        opened = nil
        if let c = copy { OneNoteCopy.remove(c) }
        copy = nil
    }
}

/// What was chosen, copied to the app's temporary folder: the import may take minutes, and iCloud's files have to be fetched first. Of a
/// folder only OneNote's own files.
private enum OneNoteCopy {
    static func make(_ url: URL) async throws -> URL {
        let t = Task.detached(priority: .userInitiated) { try copy(url) }
        return try await withTaskCancellationHandler { try await t.value } onCancel: { t.cancel() }
    }

    static func remove(_ url: URL) {
        let dir = url.deletingLastPathComponent()
        guard dir.lastPathComponent.hasPrefix("onenote-") else { return }
        Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: dir) }
    }

    private static func copy(_ url: URL) throws -> URL {
        let fm = FileManager.default
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        let dir = fm.temporaryDirectory.appendingPathComponent("onenote-" + UUID().uuidString, isDirectory: true)
        let to = dir.appendingPathComponent(url.lastPathComponent)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            if (try url.resourceValues(forKeys: [.isDirectoryKey])).isDirectory == true { try walk(url, to, 0) } else { try one(url, to) }
        } catch {
            try? fm.removeItem(at: dir)
            throw error
        }
        return to
    }

    private static func walk(_ from: URL, _ to: URL, _ depth: Int) throws {
        try Task.checkCancellation()
        let fm = FileManager.default
        try fm.createDirectory(at: to, withIntermediateDirectories: true)
        guard depth < 12 else { return }
        for e in try fm.contentsOfDirectory(at: from, includingPropertiesForKeys: [.isDirectoryKey]) {
            let name = OneNoteWords.fetched(e.lastPathComponent)
            if (try? e.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                try walk(e, to.appendingPathComponent(name, isDirectory: true), depth + 1)
            } else if OneNoteWords.isOneNote(name) {
                try one(from.appendingPathComponent(name), to.appendingPathComponent(name))
            }
        }
    }

    /// one file, asked for through the coordinator, which has iCloud (or another app's storage) fetch it first
    private static func one(_ from: URL, _ to: URL) throws {
        try Task.checkCancellation()
        var refused: NSError?
        var failed: Error?
        NSFileCoordinator().coordinate(readingItemAt: from, options: [.withoutChanges], error: &refused) { u in
            do { try FileManager.default.copyItem(at: u, to: to) } catch { failed = error }
        }
        if let e = refused ?? failed { throw e }
    }
}

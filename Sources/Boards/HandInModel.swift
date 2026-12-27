import UIKit
import NexusCore

/// One board being handed in: its pages and questions from the shared core (`handInPlan`), their pictures, and the matching kept with the
/// board a moment after each change (`handInKeep` writes board.json's `handIn` and nothing else). The core reads the board's files, so an
/// open board saves its ink before this starts (BoardController.handIn).
@MainActor @Observable final class HandInModel: Identifiable {
    enum Step: Equatable { case reading(String), empty, failed(String), match, done }

    let root: URL, path: String, name: String
    private(set) var step = Step.reading("Getting the pages…")
    private(set) var plan: HandIn?
    private(set) var shots: [UIImage] = []
    /// The matching can't be kept with this board (one from a newer Nexus): said once.
    private(set) var problem: String?
    private(set) var saving = false
    private(set) var file: URL?
    private(set) var list: [HandIn.Line] = []
    private(set) var beside: String?
    var ticked: Set<Int> = []

    @ObservationIgnored private weak var store: NexusStore?
    /// The matching was written to board.json: the open board takes it in.
    @ObservationIgnored var onKept: (() -> Void)?
    @ObservationIgnored private var pages: HandInPages?
    @ObservationIgnored private var opened = false
    @ObservationIgnored private var started = false
    @ObservationIgnored private var waiting: Task<Void, Never>?
    /// The changes not kept yet, and the write under way: writes go one after another.
    @ObservationIgnored private var unkept: HandIn?
    @ObservationIgnored private var writing: Task<Void, Never>?

    static let paperKey = "handin.paper"

    /// Whether this app's core has Hand in, once it was asked.
    private(set) static var known: Bool?
    static func there(_ folder: URL) async -> Bool {
        if let known { return known }
        let has: Bool = await Task.detached(priority: .userInitiated) { SharedBackend.shared.knows("handInPlan", folder: folder) }.value
        known = has
        return has
    }

    init(root: URL, path: String, store: NexusStore?) {
        self.root = root
        self.path = path
        self.store = store
        name = String((path as NSString).lastPathComponent.dropLast(6))
    }

    private func core(_ cmd: String, _ args: [(String, JSONValue)]) async throws -> JSONValue {
        let folder = root
        return try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
    }

    static func words(_ e: Error) -> String { (e as? SharedBackend.Failure)?.description ?? e.localizedDescription }

    // MARK: the pages

    func start() async {
        guard !started else { return }
        started = true
        await take(nil)
    }

    func again() async { await take(plan?.paper) }

    private func take(_ paper: HandIn.Paper?) async {
        step = .reading("Getting the pages…")
        let found = Set((plan?.questions ?? []).filter(\.found).map(\.name))
        do {
            if !opened {
                _ = try await core("boardOpen", [("path", .string(path))])
                opened = true
            }
            var v = try await ask(paper)
            // the paper he used last, on a board with none of its own yet
            if paper == nil, v["kept"]?.bool != true, let mine = UserDefaults.standard.string(forKey: Self.paperKey).flatMap(HandIn.Paper.init(rawValue:)),
               mine.rawValue != v["paper"]?.string { v = try await ask(mine) }
            guard let h = HandIn(v, foundBefore: found) else { throw SharedBackend.Failure(description: "The pages could not be read.") }
            guard !h.pages.isEmpty else { step = .empty; return }
            let drawn = pages ?? HandInPages(root: root, path: path)
            pages = drawn
            var out: [UIImage] = []
            for (i, p) in h.pages.enumerated() {
                step = .reading("Page \(i + 1) of \(h.pages.count)…")
                // (the words are seen between two pages: each is drawn on the main thread, as PencilKit asks)
                try? await Task.sleep(for: .milliseconds(10))
                out.append(autoreleasepool { drawn.small(p, of: h, width: 300) })
            }
            plan = h
            shots = out
            step = .match
        } catch {
            step = .failed(Self.words(error))
        }
    }

    private func ask(_ paper: HandIn.Paper?) async throws -> JSONValue {
        try await core("handInPlan", [("path", .string(path))] + (paper.map { [("paper", .string($0.rawValue))] } ?? []))
    }

    func use(_ paper: HandIn.Paper) async {
        guard step == .match, !saving, paper != plan?.paper else { return }
        UserDefaults.standard.set(paper.rawValue, forKey: Self.paperKey)
        await flush()
        await take(paper)
    }

    // MARK: the matching

    /// A change that is kept with the board.
    func change(_ f: (inout HandIn) -> Void) {
        guard var h = plan else { return }
        let was = h.args(path)
        f(&h)
        plan = h
        guard JSONValue.object(h.args(path)) != JSONValue.object(was) else { return }
        unkept = h
        waiting?.cancel()
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { await self?.flush() }
        }
    }

    func pick(_ id: Int) { plan?.picked = id }

    /// What waits is kept now; returns once it is written.
    func flush() async {
        waiting?.cancel()
        if let h = unkept {
            unkept = nil
            let before = writing
            writing = Task {
                await before?.value
                do {
                    _ = try await core("handInKeep", h.args(path))
                    onKept?()
                    store?.boardsChanged(touched: [path + "/board.json"])
                } catch { problem = problem ?? "The matching can't be kept with this board: \(Self.words(error))" }
            }
        }
        await writing?.value
    }

    /// The sheet closed: what waits is kept, and the core lets the board go.
    func close() async {
        // (the app may be put away at once: a moment to write it)
        let time = UIApplication.shared.beginBackgroundTask()
        defer { if time != .invalid { UIApplication.shared.endBackgroundTask(time) } }
        await flush()
        guard opened else { return }
        opened = false
        _ = try? await core("boardClose", [("path", .string(path))])
    }

    // MARK: the PDF

    func save() async {
        guard !saving, let h = plan, h.canSave, let pages else { return }
        saving = true
        defer { saving = false }
        await flush()
        try? await Task.sleep(for: .milliseconds(30)) // (the button says Saving… first)
        do {
            file = try pages.pdf(h, name: name)
            list = h.list
            ticked = []
            beside = nil
            step = .done
        } catch { problem = "The PDF could not be made: \(Self.words(error))" }
    }

    func back() { if plan != nil { step = .match } }

    /// A copy in the board's own folder, never over a file that is there.
    func saveBeside() {
        guard let file, beside == nil else { return }
        let dir = (path as NSString).deletingLastPathComponent
        let folder = root.appendingPathComponent(dir, isDirectory: true)
        let taken = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        let name = BoardFormat.freeName(name, taken: taken, suffix: ".pdf")
        do {
            try FolderAccess.writeData(folder.appendingPathComponent(name), Data(contentsOf: file))
            beside = name
            let rel = dir.isEmpty ? name : dir + "/" + name
            SharedBackend.shared.changed([rel])
            store?.boardsChanged(listChanged: true, touched: [rel])
        } catch { problem = "The PDF could not be saved: \(error.localizedDescription)" }
    }

    func said(_ words: String?) { problem = words }
}

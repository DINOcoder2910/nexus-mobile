import SwiftUI
import UIKit
import NexusCore

/// English A on the iPhone and iPad: the laptop's English study (a workstream with `study/english/works.yaml`; nexus docs/guide.md
/// "English") read from the same files: the works, the quote bank, the marked essays, the skills' evidence and the focus. The one
/// thing written here is the focus (skills.yaml), so a focus picked on the phone shows while writing on the laptop. Quotes are added,
/// and essays written and marked, on the laptop. The pure half is NexusCore's English.swift.
@MainActor
@Observable
final class EnglishLibrary {
    static let shared = EnglishLibrary()

    struct Data {
        var home = English.Home()
        var worksError: String?
        var quotes: [English.Quote] = []
        var quotesError: String?
        var evidence: [English.Evidence] = []
        var feedbackError: String?
        var focus: [String] = []
        var essays: [English.Essay] = []
        /// Paper 1: the text type guides, the texts, the plans Claude checked, the annotation boards' names
        var guides: [EnglishP1.Guide] = []
        var texts: [EnglishP1.Text] = []
        var textsError: String?
        /// Paper 2: the questions to write on
        var questions: [EnglishP1.Question] = []
        var plans: [EnglishP1.Plan] = []
        var boards: [String] = []
        var skills: English.Skills { English.skillsView(evidence, focus: focus) }
    }

    /// The workstreams with English study, in sidebar order.
    private(set) var workstreams: [Workstream] = []
    private(set) var byId: [String: Data] = [:]
    /// A save that could not be made.
    var problem: String?
    @ObservationIgnored private var stamps: [String: String] = [:]

    func workstream(_ id: String) -> Workstream? { workstreams.first { $0.id == id } }
    func data(_ id: String) -> Data { byId[id] ?? Data() }

    /// The workstreams with works.yaml, read again when the folder changed; a workstream's files again when they changed.
    func refreshIfChanged(_ store: NexusStore) {
        guard store.snapshot.isDataFolder else { workstreams = []; return }
        let root = store.folder
        let ws = Self.found(root, store.snapshot)
        if ws.map(\.id) != workstreams.map(\.id) || ws.map(\.name) != workstreams.map(\.name) { workstreams = ws }
        for w in ws {
            let fp = Self.fingerprint(root, w)
            if fp != stamps[w.id] { load(store, w); stamps[w.id] = fp }
        }
    }

    @ObservationIgnored private var looking = false
    @ObservationIgnored private var lookAgain = false

    /// `refreshIfChanged` with the files looked at and read off the main thread, for the sidebar and Go, which ask as the app opens
    /// (3 s of the start on his iPad, freeze report of Dec 26 2026). One look at a time; an ask meanwhile looks once more after it.
    func refreshSoon(_ store: NexusStore) async {
        if looking { lookAgain = true; return }
        looking = true
        defer { looking = false }
        repeat {
            lookAgain = false
            guard store.snapshot.isDataFolder else { workstreams = []; return }
            let root = store.folder, snapshot = store.snapshot, was = stamps
            let got = await Task.detached(priority: .userInitiated) { () -> (all: [Workstream], new: [(id: String, stamp: String, data: Data)]) in
                let ws = Self.found(root, snapshot)
                var new: [(id: String, stamp: String, data: Data)] = []
                for w in ws {
                    let fp = Self.fingerprint(root, w)
                    if fp != was[w.id] { new.append((w.id, fp, Self.readAll(root, w))) }
                }
                return (ws, new)
            }.value
            guard store.folder == root else { lookAgain = true; continue }
            if got.all.map(\.id) != workstreams.map(\.id) || got.all.map(\.name) != workstreams.map(\.name) { workstreams = got.all }
            // (a save here, or a read on the main thread, came first: what is kept is newer)
            for n in got.new where stamps[n.id] == was[n.id] {
                byId[n.id] = n.data
                stamps[n.id] = n.stamp
            }
        } while lookAgain
    }

    nonisolated private static func found(_ root: URL, _ snapshot: Snapshot) -> [Workstream] {
        StudyFolder.workstreams(root, snapshot).filter {
            FileManager.default.fileExists(atPath: root.appendingPathComponent($0.folder + "/" + English.works).path)
        }
    }

    /// The files under study/english/ (not the copies of the books, which only the laptop reads), by size and time.
    nonisolated static func fingerprint(_ root: URL, _ w: Workstream) -> String {
        FolderScan.stamp(under: root.path + "/" + w.folder + "/" + English.dir) { $0.hasPrefix("texts") || $0.hasPrefix("readings") }
    }

    nonisolated private static func read(_ root: URL, _ rel: String) -> String? {
        let u = root.appendingPathComponent(rel)
        guard FileManager.default.fileExists(atPath: u.path) else { return nil }
        return try? FolderAccess.read(u)
    }

    func load(_ store: NexusStore, _ w: Workstream) {
        byId[w.id] = Self.readAll(store.folder, w)
    }

    /// One workstream's files (no state of the library: safe off the main thread).
    nonisolated private static func readAll(_ root: URL, _ w: Workstream) -> Data {
        let base = w.folder + "/"
        var d = Data()
        if let h = English.parseWorks(read(root, base + English.works) ?? "") { d.home = h } else { d.worksError = "works.yaml doesn't read as YAML" }
        if let t = read(root, base + English.quotes) {
            do { d.quotes = try English.parseQuotes(t) } catch { d.quotesError = "\(error)" }
        }
        if let t = read(root, base + English.feedback) {
            do { d.evidence = try English.parseFeedback(t) } catch { d.feedbackError = "\(error)" }
        }
        d.focus = English.parseFocus(read(root, base + English.skillsFile) ?? "")
        let dir = root.appendingPathComponent(base + English.essays)
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.lowercased().hasSuffix(".md") && !SyncPaths.isConflictCopy($0) }
        d.essays = names.sorted(by: >).compactMap { n in
            let rel = base + English.essays + "/" + n
            return read(root, rel).flatMap { English.parseEssay($0, path: rel) }
        }
        let listed = { (rel: String) -> [String] in ((try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(base + rel).path)) ?? []).filter { !SyncPaths.isConflictCopy($0) } }
        d.guides = EnglishP1.sorted(listed(EnglishP1.typesDir).filter { $0.lowercased().hasSuffix(".md") }.compactMap { n -> EnglishP1.Guide? in
            let rel = base + EnglishP1.typesDir + "/" + n
            guard let t = read(root, rel) else { return nil }
            var g = EnglishP1.parse(slug: String(n.dropLast(3)), text: t)
            g.path = rel
            return g
        })
        if let t = read(root, base + EnglishP1.practice) {
            do { d.texts = try EnglishP1.parseTexts(t) } catch { d.textsError = "\(error)" }
            d.questions = EnglishP1.parseQuestions(t)
        }
        d.plans = listed(EnglishP1.plans).filter { $0.lowercased().hasSuffix(".md") }.sorted(by: >).compactMap { n in
            let rel = base + EnglishP1.plans + "/" + n
            return read(root, rel).flatMap { EnglishP1.parsePlan($0, path: rel) }
        }
        d.boards = listed(EnglishP1.annotations).filter { $0.lowercased().hasSuffix(".board") }
        return d
    }

    /// The board a Paper 1 text is annotated on: the one the laptop or this device made, else a new one in annotations/ with the
    /// text's pictures down it (each 760 wide, as the laptop places them) or, with none, the text as one block. Nil when it can't be.
    func annotationBoard(_ store: NexusStore, workstream id: String, text t: EnglishP1.Text) -> String? {
        guard let w = workstream(id) else { return nil }
        let dirRel = w.folder + "/" + EnglishP1.annotations
        if let b = EnglishP1.boardFor(t, names: data(id).boards) { return dirRel + "/" + b }
        guard canWrite(store) else { problem = store.snapshot.readOnlyReason ?? "The data folder is read-only."; return nil }
        let rel = dirRel + "/" + EnglishP1.boardName(t)
        let board = store.folder.appendingPathComponent(rel, isDirectory: true)
        do {
            try FolderAccess.write(board.appendingPathComponent("board.json"), BoardFormat.boardJSON())
            var c = BoardContent()
            var y = 40.0
            for (i, p) in t.images.enumerated() {
                guard let bytes = try? Foundation.Data(contentsOf: store.folder.appendingPathComponent(p)), let img = UIImage(data: bytes) else { continue }
                let ext = (p as NSString).pathExtension.isEmpty ? "png" : (p as NSString).pathExtension.lowercased()
                let file = "files/text-\(i + 1).\(ext)"
                try FolderAccess.writeData(board.appendingPathComponent(file), bytes)
                let h = (Double(img.size.height) * 760 / max(1, Double(img.size.width)) * 100).rounded() / 100
                c.items.append(BoardItem(id: "text\(i + 1)", type: "image", x: 40, y: y, fields: [("src", .string(file)), ("w", .number(760)), ("h", .number(h))]))
                y += h + 30
            }
            if c.items.isEmpty {
                c.items = [BoardItem(id: "textp", type: "text", x: 40, y: 40, fields: [("w", .number(680)), ("size", .number(17))])]
                c.texts["textp"] = EnglishP1.boardText(t)
            }
            _ = try BoardFiles.save(c, to: board, write: { u, text in try FolderAccess.write(u, text) })
            byId[id, default: Data()].boards.append(EnglishP1.boardName(t))
            store.boardsChanged(listChanged: true)
            return rel
        } catch {
            problem = "Couldn't make the board: \(error.localizedDescription)"
            return nil
        }
    }

    func canWrite(_ store: NexusStore) -> Bool { store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil }

    /// A skill made a focus, or taken off (at most three): skills.yaml written at once, as the laptop writes it.
    func toggleFocus(_ store: NexusStore, workstream id: String, skill: String) {
        guard let w = workstream(id) else { return }
        guard canWrite(store) else { problem = store.snapshot.readOnlyReason ?? "The data folder is read-only."; return }
        guard let next = English.toggled(data(id).focus, skill) else {
            problem = "Up to \(English.focusMax) focus skills at once: take one off first."
            return
        }
        let rel = w.folder + "/" + English.skillsFile
        do {
            // (over a file that doesn't read nothing is written, as on the laptop)
            let u = store.folder.appendingPathComponent(rel)
            let old = FileManager.default.fileExists(atPath: u.path) ? try FolderAccess.read(u) : ""
            try FolderAccess.write(u, English.focusText(next, over: old))
            byId[id, default: Data()].focus = next
            stamps[id] = Self.fingerprint(store.folder, w)
            store.didWrite(touched: [rel])
        } catch let e as SharedRules.Failure { problem = e.message } catch {
            problem = "Could not save the focus: \(error.localizedDescription)"
        }
    }
}

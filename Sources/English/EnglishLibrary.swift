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
        let ws = StudyFolder.workstreams(root, store.snapshot).filter {
            FileManager.default.fileExists(atPath: root.appendingPathComponent($0.folder + "/" + English.works).path)
        }
        if ws.map(\.id) != workstreams.map(\.id) || ws.map(\.name) != workstreams.map(\.name) { workstreams = ws }
        for w in ws {
            let fp = Self.fingerprint(root, w)
            if fp != stamps[w.id] { load(store, w); stamps[w.id] = fp }
        }
    }

    /// The files under study/english/ (not the copies of the books, which only the laptop reads), by size and time.
    static func fingerprint(_ root: URL, _ w: Workstream) -> String {
        let dir = root.appendingPathComponent(w.folder + "/" + English.dir)
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        guard let walk = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { return "" }
        var parts: [String] = []
        for case let u as URL in walk {
            let rel = String(u.path.dropFirst(dir.path.count))
            if rel.hasPrefix("/texts") || rel.hasPrefix("/readings") { continue }
            let v = try? u.resourceValues(forKeys: keys)
            parts.append("\(rel):\(v?.fileSize ?? -1):\(v?.contentModificationDate?.timeIntervalSince1970 ?? 0)")
        }
        return parts.sorted().joined(separator: "|")
    }

    private func read(_ root: URL, _ rel: String) -> String? {
        let u = root.appendingPathComponent(rel)
        guard FileManager.default.fileExists(atPath: u.path) else { return nil }
        return try? FolderAccess.read(u)
    }

    func load(_ store: NexusStore, _ w: Workstream) {
        let root = store.folder, base = w.folder + "/"
        var d = Data()
        if let h = English.parseWorks(read(root, base + English.works) ?? "") { d.home = h } else { d.worksError = "works.yaml doesn't read as YAML" }
        if let t = read(root, base + English.quotes) {
            do { d.quotes = try English.parseQuotes(t) } catch { d.quotesError = "quotes.yaml: \(error)" }
        }
        if let t = read(root, base + English.feedback) {
            do { d.evidence = try English.parseFeedback(t) } catch { d.feedbackError = "feedback.yaml: \(error)" }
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
            do { d.texts = try EnglishP1.parseTexts(t) } catch { d.textsError = "practice.yaml: \(error)" }
            d.questions = EnglishP1.parseQuestions(t)
        }
        d.plans = listed(EnglishP1.plans).filter { $0.lowercased().hasSuffix(".md") }.sorted(by: >).compactMap { n in
            let rel = base + EnglishP1.plans + "/" + n
            return read(root, rel).flatMap { EnglishP1.parsePlan($0, path: rel) }
        }
        d.boards = listed(EnglishP1.annotations).filter { $0.lowercased().hasSuffix(".board") }
        byId[w.id] = d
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
                let h = (Double(img.size.height) * 760 / max(1, Double(img.size.width))).rounded()
                c.items.append(BoardItem(id: "text\(i + 1)", type: "image", x: 40, y: y, fields: [("src", .string(file)), ("w", .number(760)), ("h", .number(h))]))
                y += h + 40
            }
            if c.items.isEmpty {
                c.items = [BoardItem(id: "textp", type: "text", x: 40, y: 40, fields: [("w", .number(760))])]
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
            try FolderAccess.write(store.folder.appendingPathComponent(rel), English.focusText(next))
            byId[id, default: Data()].focus = next
            stamps[id] = Self.fingerprint(store.folder, w)
            store.didWrite(touched: [rel])
        } catch {
            problem = "Could not save the focus: \(error.localizedDescription)"
        }
    }
}

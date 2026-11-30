import SwiftUI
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
        byId[w.id] = d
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

import SwiftUI
import NexusCore

/// The study decks in the data folder and their schedules: each workstream with a `study/` folder, its decks and its
/// `study/review.yaml`, as the laptop's Study tab has them. The decks arrive with sync like any other file and are only read here;
/// the review file is written after each grade, merged card by card with what is on disk (NexusCore ReviewBook.reconcile), so a
/// deck reviewed on the laptop and on the phone keeps both. A conflict copy the hub made of the review file is folded in and removed.
@Observable
final class StudyLibrary {
    static let shared = StudyLibrary()

    struct Study: Identifiable {
        var workstream: Workstream
        var decks: [StudyFolder.DeckFile]
        var book: ReviewBook
        /// review.yaml does not parse: no grade is written until it does (as on the laptop).
        var reviewBroken = false
        /// The review file as this app last read or wrote it.
        var lastWritten: String?
        /// study/study.yaml: where the sheets are, the language.
        var config = StudyUnits.Config()
        /// study/units.yaml (nil: there is none, or it does not read: `unitsError`).
        var units: [StudyUnits.Unit]?
        var unitsError: String?
        /// study/sheets.yaml: what an upload kept about each sheet folder.
        var sheetIndex: [String: SheetIndex.Entry] = [:]
        /// The practice sheets in the sheets folder, with what sheets.yaml adds and the labels he gave them (SheetLabels).
        var sheets = StudySheets.Model()
        /// The sheets as the folder and sheets.yaml say, before the labels are laid over them.
        var plainSheets: [StudySheets.Sheet] = []
        /// The labels he gave the sheets (questions.yaml, through the backend: read a moment after the folder).
        var labels = SheetLabels.Book()
        var id: String { workstream.id }
        /// The sheets folder, from the data folder ("classes/chem-hl/files").
        var sheetsRoot: String { workstream.folder + "/" + config.sheets }
        var themes: [StudyUnits.Theme] { StudyUnits.themesOf(units ?? []) }
        /// A chemistry workstream gets the VSEPR chart, Enthalpies and Molecules (the laptop's hasVsepr).
        var isChemistry: Bool { (workstream.name + " " + workstream.folder).range(of: "chem", options: .caseInsensitive) != nil }
        /// A physics workstream gets Paper 1 practice (the laptop's Study › Physics › Paper 1).
        var isPhysics: Bool { (workstream.name + " " + workstream.folder).range(of: "phys", options: .caseInsensitive) != nil }
        var isSpanish: Bool { config.language == "spanish" }
    }

    private(set) var studies: [Study] = [] { didSet { dueKept = nil } }
    /// A save that could not be made.
    var problem: String?
    @ObservationIgnored private var stamp = ""
    @ObservationIgnored private var folder: URL?

    func study(_ workstreamId: String) -> Study? { studies.first { $0.id == workstreamId } }
    /// The data folder the studies were read from.
    var folderURL: URL { folder ?? FolderAccess.current().url }
    var hasDecks: Bool { studies.contains { !$0.decks.isEmpty } }
    /// Any workstream with a study folder (the sidebar's Study row).
    var hasStudy: Bool { !studies.isEmpty }

    /// Every deck's numbers now.
    func counts(_ s: Study, _ f: StudyFolder.DeckFile, now: Int64 = StudyLibrary.now) -> FSRS.Counts? {
        guard let deck = f.deck else { return nil }
        let p = DeckPrefs.of(s.workstream.id, deck.id)
        let dir: StudyDeck.Direction = deck.flip || !deck.reversible ? .forward : p.dir
        return FSRS.counts(StudySession.cardIds(deck, tag: deck.flip ? p.tag : "", dir: dir), s.book.states(deck.id, dir), now)
    }

    /// Cards due now in every deck (the sidebar's number).
    var dueTotal: Int { dueCounts.values.reduce(0, +) }

    /// Cards due by workstream, kept for a minute while the decks, the reviews and the decks' settings stay the same: the sidebar and
    /// a subject's page ask on every redraw, and each count goes over every card of every deck.
    private var dueCounts: [String: Int] {
        let all = studies // (read first, so a view that asks follows the studies even when the count is a kept one)
        let now = Self.now
        if let k = dueKept, k.prefs == DeckPrefs.version, now >= k.at, now - k.at < 60_000 { return k.of }
        var of: [String: Int] = [:]
        for s in all { of[s.id, default: 0] += s.decks.reduce(0) { $0 + (counts(s, $1, now: now)?.due ?? 0) } }
        dueKept = (now, DeckPrefs.version, of)
        return of
    }
    @ObservationIgnored private var dueKept: (at: Int64, prefs: Int, of: [String: Int])?

    /// Cards due now in one workstream's decks (the sidebar's Study row under a subject).
    func due(_ workstreamId: String) -> Int {
        dueCounts[workstreamId] ?? 0
    }

    static var now: Int64 { Int64((Date().timeIntervalSince1970 * 1000).rounded()) }

    // MARK: reading

    /// Reads the decks and review files again when any of them changed (or the folder did).
    func refreshIfChanged(_ store: NexusStore) {
        let ws = StudyFolder.workstreams(store.folder, store.snapshot)
        let now = Self.fingerprint(store.folder, ws)
        if now != stamp || folder != store.folder { load(store, ws) }
    }

    func load(_ store: NexusStore) { load(store, StudyFolder.workstreams(store.folder, store.snapshot)) }

    private func load(_ store: NexusStore, _ ws: [Workstream]) {
        let root = store.folder
        folder = root
        studies = Self.read(root, ws, labels: keptLabels)
        if canWrite(store) { foldConflictCopies(store) }
        stamp = Self.fingerprint(root, ws)
        readLabels(root)
    }

    /// The labels last read, by workstream, laid over a new read at once (read again after it).
    private var keptLabels: [String: SheetLabels.Book] {
        var out: [String: SheetLabels.Book] = [:]
        for s in studies { out[s.id] = s.labels }
        return out
    }

    /// Every study's decks, review file and folder, read from the files (no state of the library: safe off the main thread).
    static func read(_ root: URL, _ ws: [Workstream], labels: [String: SheetLabels.Book]) -> [Study] {
        ws.map { w -> Study in
            let decks = StudyFolder.deckPaths(root, w).map { StudyFolder.readDeck(root, $0, read: FolderAccess.read) } + Self.quotesDeck(root, w)
            let text = try? FolderAccess.read(root.appendingPathComponent(StudyFolder.reviewPath(w)))
            var s = Study(workstream: w, decks: decks, book: ReviewBook(), lastWritten: text)
            s.labels = labels[w.id] ?? SheetLabels.Book()
            Self.readFolder(root, &s)
            if let text {
                switch ReviewBook.parse(text) {
                case .success(let b): s.book = b
                case .failure: s.reviewBroken = true
                }
            }
            return s
        }
    }

    @ObservationIgnored private var looking = false
    @ObservationIgnored private var lookAgain = false

    /// `refreshIfChanged` with the files looked at and read off the main thread, for the screens that ask at every read of the folder
    /// and every few seconds (Today, the sidebar, Go, Study): looking at every sheets folder took 2-9 s on the main thread on his iPad
    /// and iPhone (freeze reports Dec 17-18 2026, the app "taking 5 seconds before it's usable"). One look at a time; an ask meanwhile
    /// looks once more after it.
    @MainActor
    func refreshSoon(_ store: NexusStore) async {
        if looking { lookAgain = true; return }
        looking = true
        defer { looking = false }
        repeat {
            lookAgain = false
            let root = store.folder
            let ws = StudyFolder.workstreams(root, store.snapshot)
            let before = stamp, beforeFolder = folder
            let was: String? = beforeFolder == root ? before : nil
            let labels = keptLabels
            let got: (String, [Study])? = await Task.detached(priority: .userInitiated) { () -> (String, [Study])? in
                let now = StudyLibrary.fingerprint(root, ws)
                if now == was { return nil }
                return (now, StudyLibrary.read(root, ws, labels: labels))
            }.value
            // (another folder was picked meanwhile, or a read on the main thread came first: this one is old)
            guard let got, store.folder == root, stamp == before, folder == beforeFolder else { continue }
            folder = root
            studies = got.1
            stamp = got.0
            if canWrite(store) { foldConflictCopies(store) }
            readLabels(root)
        } while lookAgain
    }

    /// The sheets' labels, read through the backend off the main thread, then laid over each subject's sheets.
    func readLabels(_ root: URL) {
        let ids = studies.filter { !$0.plainSheets.isEmpty }.map(\.id)
        guard !ids.isEmpty else { return }
        Task.detached(priority: .utility) {
            var got: [String: SheetLabels.Book] = [:]
            for id in ids { if let b = SheetLabels.read(id, folder: root) { got[id] = b } }
            await MainActor.run {
                guard self.folder == root else { return }
                for (id, b) in got {
                    guard let i = self.studies.firstIndex(where: { $0.id == id }), self.studies[i].labels != b else { continue }
                    self.studies[i].labels = b
                    self.studies[i].sheets.sheets = SheetLabels.apply(self.studies[i].plainSheets, b)
                }
            }
        }
    }

    /// His label on a sheet (`set`: title, sheetKind, what, units, source; null takes one back), through the laptop's backend
    /// (bank.rs `bankPaperFacts`), with Undo; the sheets and the bank are read again.
    func setLabel(_ store: NexusStore, _ id: String, paper: String, _ set: [(String, JSONValue)]) {
        guard canWrite(store), let w = study(id)?.workstream else { return }
        let root = store.folder
        Task { @MainActor in
            let got = await Task.detached(priority: .userInitiated) {
                Result { try SharedBackend.shared.call("bankPaperFacts", [("id", .string(id)), ("paper", .string(paper)), ("set", .object(set))], folder: root) }
            }.value
            switch got {
            case .success(let v):
                store.didWrite(touched: [w.folder + "/" + BankLibrary.questionsFile] + (v["action"] == nil ? [] : [NexusStore.actionsFile]))
                store.offerUndo(v) { [weak self] in self?.readLabels(root); BankLibrary.shared.refresh(id, store: store) }
                self.readLabels(root)
                BankLibrary.shared.refresh(id, store: store)
            case .failure(let e):
                self.problem = "Couldn't save what the sheet is: \(e)"
            }
        }
    }

    /// The hub's conflict copies of a review file: merged in card by card (the newer review of a card wins), then removed.
    private func foldConflictCopies(_ store: NexusStore) {
        let root = store.folder
        for i in studies.indices {
            let w = studies[i].workstream
            let copies = StudyFolder.reviewConflictCopies(root, w)
            guard !copies.isEmpty, !studies[i].reviewBroken else { continue }
            var folded: [String] = []
            for p in copies {
                guard let t = try? FolderAccess.read(root.appendingPathComponent(p)), case .success(let b) = ReviewBook.parse(t) else { continue }
                studies[i].book = studies[i].book.merged(with: b)
                folded.append(p)
            }
            guard !folded.isEmpty, save(store, i) else { continue }
            for p in folded { try? FileManager.default.removeItem(at: root.appendingPathComponent(p)) }
            store.didWrite()
        }
    }

    /// study.yaml, units.yaml, sheets.yaml and the sheets folder, as the laptop's Study tab reads them.
    static func readFolder(_ root: URL, _ s: inout Study) {
        let f = StudyFolder.studyPath(s.workstream) + "/"
        func rd(_ name: String) -> String? {
            let u = root.appendingPathComponent(f + name)
            return FileManager.default.fileExists(atPath: u.path) ? try? FolderAccess.read(u) : nil
        }
        s.config = StudyUnits.parseConfig(rd("study.yaml"))
        s.sheetIndex = SheetIndex.parse(rd("sheets.yaml"))
        s.units = nil; s.unitsError = nil
        if let t = rd("units.yaml") {
            switch StudyUnits.parseUnits(t) {
            case .ok(let u): s.units = u
            case .failed(let e): s.unitsError = e
            }
        }
        let files = sheetFiles(root, s.sheetsRoot)
        s.sheets = StudySheets.withIndex(StudySheets.build(files, root: s.sheetsRoot), root: s.sheetsRoot, index: s.sheetIndex)
        s.plainSheets = s.sheets.sheets
        s.sheets.sheets = SheetLabels.apply(s.plainSheets, s.labels)
    }

    /// Every file in a sheets folder, from the data folder, in path order (hidden files, sync's own files and conflict copies left out).
    static func sheetFiles(_ root: URL, _ sheetsRoot: String) -> [String] {
        FolderScan.paths(root.path + "/" + sheetsRoot).map { sheetsRoot + "/" + $0 }
            .filter { !$0.hasSuffix("/tasks.yaml") && !$0.hasSuffix("/workstream.yaml") && !SyncPaths.isIgnored($0) && !SyncPaths.isConflictCopy($0) }
            .sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }
    }

    static func fingerprint(_ root: URL, _ ws: [Workstream]) -> String {
        var parts: [String] = []
        func stamp(_ rel: String) { parts.append(rel + ":" + (FolderScan.stamp(root.path + "/" + rel) ?? "none")) }
        for w in ws {
            parts.append("#" + w.id)
            let dir = StudyFolder.studyPath(w)
            for n in FolderScan.items(root.path + "/" + dir).map(\.name) where n.hasPrefix("review") || n.hasPrefix("study.") || n.hasPrefix("units.") || n.hasPrefix("sheets.") || n.hasPrefix("questions.") {
                stamp(dir + "/" + n)
            }
            // the sheets folder's file list (a sheet filed on the laptop, or here)
            let cfg = StudyUnits.parseConfig(DataFolder.text(root, dir + "/study.yaml"))
            parts.append(sheetFiles(root, w.folder + "/" + cfg.sheets).joined(separator: "\n"))
            for p in StudyFolder.deckPaths(root, w) { stamp(p) }
            // English: the Quotes deck is made from quotes.yaml and works.yaml
            for p in [English.quotes, English.works] { stamp(w.folder + "/" + p) }
        }
        return parts.joined(separator: "|")
    }

    /// English: the Quotes deck the laptop makes from the quote bank (every quote to learn, front the work, the place and what it
    /// is about, back its words), under the deck id english-quotes so its reviews are the laptop's. Nothing when there are none.
    static func quotesDeck(_ root: URL, _ w: Workstream) -> [StudyFolder.DeckFile] {
        func rd(_ rel: String) -> String? {
            let u = root.appendingPathComponent(w.folder + "/" + rel)
            return FileManager.default.fileExists(atPath: u.path) ? try? FolderAccess.read(u) : nil
        }
        guard let worksText = rd(English.works), let home = English.parseWorks(worksText),
              let qText = rd(English.quotes), let qs = try? English.parseQuotes(qText),
              let text = English.deckText(qs, works: home.works) else { return [] }
        let p = StudyDeck.parse(text, fileId: English.deckId)
        return [StudyFolder.DeckFile(path: w.folder + "/" + English.quotes, fileId: English.deckId, deck: p.deck, error: p.error, problems: p.problems)]
    }

    // MARK: writing

    func canWrite(_ store: NexusStore) -> Bool { store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil }

    /// A card's new schedule (nil: none, after Undo of its first grade), written at once.
    func keep(_ store: NexusStore, workstream: String, deck: String, dir: StudyDeck.Direction, card: String, state: SRSCard?) {
        guard let i = studies.firstIndex(where: { $0.id == workstream }) else { return }
        studies[i].book[deck, dir, card] = state
        if save(store, i) { store.didWrite(touched: [StudyFolder.reviewPath(studies[i].workstream)]) }
    }

    /// Writes one workstream's review file, merged with the file on disk.
    @discardableResult
    private func save(_ store: NexusStore, _ i: Int) -> Bool {
        guard canWrite(store) else { return false }
        let root = store.folder, w = studies[i].workstream
        let url = root.appendingPathComponent(StudyFolder.reviewPath(w))
        let disk = FileManager.default.fileExists(atPath: url.path) ? (try? FolderAccess.read(url)) : nil
        let r = ReviewBook.reconcile(mine: studies[i].book, disk: disk, lastWritten: studies[i].lastWritten, neverRead: studies[i].reviewBroken)
        if let why = r.refused { problem = why; return false }
        do {
            if r.keepBrokenAside {
                // never written over: kept beside it first (review.broken-<day>-<n>.yaml), once
                let name = "review.broken-\(Days.today())-\(String(Self.now).suffix(6)).yaml"
                try FolderAccess.write(url.deletingLastPathComponent().appendingPathComponent(name), disk ?? "")
                problem = "study/review.yaml did not parse, so it is kept as \(name); your progress is saved again from here."
            }
            try FolderAccess.write(url, r.text)
            studies[i].book = r.book
            studies[i].lastWritten = r.text
            studies[i].reviewBroken = false
            stamp = Self.fingerprint(root, studies.map(\.workstream))
            return true
        } catch {
            problem = "Your review progress is not being saved: \(error.localizedDescription)"
            return false
        }
    }
}

extension StudyLibrary {
    /// Adds or merges one sheet folder's entry in study/sheets.yaml (an upload's notes and units). A sheets.yaml that does not parse is
    /// never written over: it is kept beside it first (sheets.broken-<day>-<n>.yaml), as review.yaml is. `before` is the entry it had.
    func keepSheetInfo(_ store: NexusStore, workstream: String, key: String, file: String, notes: String, units: [String]) -> (written: Bool, before: SheetIndex.Entry?) {
        guard canWrite(store), let i = studies.firstIndex(where: { $0.id == workstream }) else { return (false, nil) }
        guard var idx = readIndex(store, studies[i].workstream) else { return (false, nil) }
        let before = idx[key]
        idx[key] = SheetIndex.merge(idx[key], file: file, notes: notes, units: units, filed: Days.today())
        guard writeIndex(store, studies[i].workstream, idx) else { return (false, nil) }
        studies[i].sheetIndex = idx
        return (true, before)
    }

    /// Puts an entry back as it was before an upload (none: removed).
    func restoreSheetInfo(_ store: NexusStore, workstream: String, key: String, before: SheetIndex.Entry?) {
        guard canWrite(store), let i = studies.firstIndex(where: { $0.id == workstream }), var idx = readIndex(store, studies[i].workstream) else { return }
        idx[key] = before
        if writeIndex(store, studies[i].workstream, idx) { studies[i].sheetIndex = idx }
    }

    private func indexURL(_ store: NexusStore, _ w: Workstream) -> URL { store.folder.appendingPathComponent(StudyFolder.studyPath(w) + "/sheets.yaml") }

    private func readIndex(_ store: NexusStore, _ w: Workstream) -> [String: SheetIndex.Entry]? {
        let url = indexURL(store, w)
        let text: String?
        do { text = FileManager.default.fileExists(atPath: url.path) ? try FolderAccess.read(url) : nil } catch {
            problem = "study/sheets.yaml could not be read (\(error.localizedDescription)), so the notes were not saved."
            return nil
        }
        if let idx = SheetIndex.parseStrict(text) { return idx }
        let name = "sheets.broken-\(Days.today())-\(String(Self.now).suffix(6)).yaml"
        do { try FolderAccess.write(url.deletingLastPathComponent().appendingPathComponent(name), text ?? "") } catch {
            problem = "study/sheets.yaml does not parse and could not be kept aside, so the notes were not saved."
            return nil
        }
        problem = "study/sheets.yaml did not parse, so it is kept as \(name); the notes are saved again from here."
        return [:]
    }

    private func writeIndex(_ store: NexusStore, _ w: Workstream, _ idx: [String: SheetIndex.Entry]) -> Bool {
        do { try FolderAccess.write(indexURL(store, w), SheetIndex.serialize(idx)); return true } catch {
            problem = "Could not save study/sheets.yaml: \(error.localizedDescription)"
            return false
        }
    }
}

/// How a deck is reviewed on this device (mode, direction, new cards), remembered per deck as the laptop remembers it.
struct DeckPrefs: Codable, Equatable {
    var mode = StudySession.Mode.flip.rawValue
    var direction = StudyDeck.Direction.forward.rawValue
    var newLimit = 20
    /// Flip decks: which side first, new cards a day, a tag.
    var show = StudyDeck.Show.es.rawValue
    var perDay = 10
    var tag = ""

    var dir: StudyDeck.Direction { StudyDeck.Direction(rawValue: direction) ?? .forward }
    var sessionMode: StudySession.Mode { StudySession.Mode(rawValue: mode) ?? .flip }
    var showFirst: StudyDeck.Show { StudyDeck.Show(rawValue: show) ?? .es }

    private static let key = "studyDeckPrefs"
    private static func all() -> [String: DeckPrefs] {
        if let kept { return kept }
        let read = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([String: DeckPrefs].self, from: $0) } ?? [:]
        kept = read
        return read
    }
    /// The settings as last read or written here (nothing else writes them), and a number that goes up when one changes.
    private static var kept: [String: DeckPrefs]?
    private(set) static var version = 0
    static func of(_ workstream: String, _ deck: String) -> DeckPrefs { all()[workstream + "/" + deck] ?? DeckPrefs() }
    static func set(_ p: DeckPrefs, _ workstream: String, _ deck: String) {
        var a = all()
        a[workstream + "/" + deck] = p
        kept = a
        version += 1
        if let d = try? JSONEncoder().encode(a) { UserDefaults.standard.set(d, forKey: key) }
    }
}

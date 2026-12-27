import SwiftUI
import NexusCore

/// The question bank of each subject with a study folder, read and written by the laptop's own backend (nexus
/// `desktop/backend/src/bank.rs`, through NexusCore's SharedBackend): the papers, their questions as the laptop sorted them, the marks,
/// pins and bookmarks, how much is written on each question (read from the papers' boards), where its markscheme is, and Mark as
/// question. Nothing of it is worked out here, so the iPad and iPhone show what the laptop shows. Sorting a paper and writing a
/// markscheme run here too, on the same code (the decision model on the G14 when it can be reached, Claude for the rest), so neither
/// needs the laptop open.
@Observable
final class BankLibrary {
    static let shared = BankLibrary()

    /// A paper as the bank lists it (bank.rs `bankHome`'s papers).
    struct Paper: Identifiable, Equatable {
        var path: String
        var title: String
        var unit: String?
        var markscheme: String?
        var isClass: Bool
        var facts: JSONValue
        var sorted: Bool
        var questions: Int
        var done: Int
        var written: Int
        var boards: [String]
        var pinned: Bool
        var bookmark: String?
        var lastWritten: String?
        /// pinned, or written on in the last two weeks and not all done (the laptop's bank.rs `working_on`)
        var working: Bool
        /// where it's from (bank.rs `origin_of`: its folder and name, or the source tags set on it), what it is (bank.rs KINDS),
        /// its syllabus ("2025", "pre-2025"), its level, and the units it covers
        var origin: [String] = []
        var kind: String?
        var era: String?
        var level: String?
        var covers: [String] = []
        /// a printout's notebook and folders ("Chemistry HL › Notes"), a copy's first path, hidden or no question numbers
        var whereOn: String?
        var duplicate: Bool = false
        /// the day it went into the bank (bank.rs `paper_added`: its first sort, else the file's day), YYYY-MM-DD
        var added: String?
        var hidden: Bool { facts["hidden"]?.bool == true || facts["noQuestions"]?.bool == true || duplicate }
        var id: String { path }
        var isPdf: Bool { path.lowercased().hasSuffix(".pdf") }

        init(_ v: JSONValue) {
            path = v["path"]?.string ?? ""
            title = v["title"]?.string ?? ""
            origin = v["origin"]?.array?.compactMap(\.string) ?? []
            kind = v["kind"]?.string
            era = v["era"]?.string
            level = v["level"]?.string
            covers = v["covers"]?.array?.compactMap(\.string) ?? []
            whereOn = v["where"]?.string
            if let d = v["duplicateOf"], d != .null { duplicate = true }
            added = v["added"]?.string
            let u = v["unit"]
            unit = u?["label"]?.string ?? u?.string
            markscheme = v["markscheme"]?.string
            isClass = v["class"]?.bool ?? false
            facts = v["facts"] ?? .object([])
            sorted = v["sorted"]?.bool ?? false
            questions = Int(v["questions"]?.number ?? 0)
            done = Int(v["done"]?.number ?? 0)
            written = Int(v["written"]?.number ?? 0)
            boards = v["boards"]?.array?.compactMap(\.string) ?? []
            if let p = v["pinned"], p != .null { pinned = true } else { pinned = false }
            bookmark = v["bookmark"]?.string
            lastWritten = v["lastWritten"]?.string
            working = v["working"]?.bool ?? pinned
        }

        /// The papers you're working on: pinned ones first, then the last written on (copies and hidden sheets left out).
        static func workingOn(_ papers: [Paper]) -> [Paper] {
            papers.filter { $0.working && $0.facts["hidden"]?.bool != true }
                .sorted { a, b in a.pinned != b.pinned ? a.pinned : (a.lastWritten ?? "") > (b.lastWritten ?? "") }
        }
    }

    /// Where a question is on a board.
    struct Place: Equatable {
        var board: String
        var rects: [[Double]]
        var strokes: Int
    }

    /// Where a question's answer is: a PDF, and the page and how far down it (nil: the PDF from its top), and where it ends when
    /// that is known (the next answer's start).
    struct Spot: Equatable {
        var path: String
        var q: String?
        var page: Int
        var y: Double
        var to: (page: Int, y: Double)?

        static func == (a: Spot, b: Spot) -> Bool {
            a.path == b.path && a.q == b.q && a.page == b.page && a.y == b.y && a.to?.page == b.to?.page && a.to?.y == b.to?.y
        }
    }

    /// A place on a PDF's pages (bank.rs `spot`).
    static func pageSpot(_ v: JSONValue?) -> (page: Int, y: Double)? {
        guard let v, let y = v["y"]?.number else { return nil }
        return (Int(v["page"]?.number ?? 0), y)
    }

    static func place(_ v: JSONValue?, strokes: Int) -> Place? {
        guard let p = v, let board = p["board"]?.string else { return nil }
        return Place(board: board, rects: p["rects"]?.array?.map { $0.array?.compactMap(\.number) ?? [] } ?? [], strokes: strokes)
    }

    /// One question's page (bank.rs `bankQuestion`).
    struct Question: Equatable {
        var paper: String
        var q: String
        var row: BankRow
        var facts: JSONValue
        var place: Place?
        var mark: String?
        var markedAt: String?
        /// why it lost marks (careless, didnt-know, command-term, time), given on a Hard question (bank.rs `bankWhy`)
        var why: String?
        var markscheme: Spot?
        /// the paper's questions, in its order (J and K)
        var order: [String]
        /// a question in the bank twice has one mark: the "<paper>#<q>" of the copy it was given on, where the working is
        /// (bank.rs `read_marks`); nil when it was given here
        var markVia: String? = nil
        /// a multiple choice question's letter, read off the markscheme
        var answer: String? = nil
        var label: String? { row.label }
    }

    /// One choice of the bank's "Where it's from" or "What it is": its key, its name, what it holds, and how many papers.
    struct Choice: Equatable {
        var key: String
        var label: String
        var hint: String
        var n: Int
        init(_ v: JSONValue) {
            key = v["key"]?.string ?? ""
            label = v["label"]?.string ?? ""
            hint = v["hint"]?.string ?? ""
            n = Int(v["n"]?.number ?? 0)
        }
    }

    /// One place of the big filter's Source (bank.rs `source_tree`): its folders and exam years, each with its papers
    /// (`p:<path>`) or exam papers (`t:<tag>`, with the papers whose questions carry it).
    struct SourcePlace: Equatable {
        struct Item: Equatable { var id: String; var label: String; var sub: String; var n: Int; var papers: [String] }
        struct Group: Equatable { var key: String; var label: String; var exam: Bool; var items: [Item] }
        var key: String
        var label: String
        var n: Int
        var groups: [Group]
        init(_ v: JSONValue) {
            key = v["key"]?.string ?? ""
            label = v["label"]?.string ?? ""
            n = Int(v["n"]?.number ?? 0)
            groups = (v["groups"]?.array ?? []).map { g in
                Group(key: g["key"]?.string ?? "", label: g["label"]?.string ?? "", exam: g["exam"]?.bool == true,
                      items: (g["items"]?.array ?? []).map { i in
                          Item(id: i["id"]?.string ?? "", label: i["label"]?.string ?? "", sub: i["sub"]?.string ?? "", n: Int(i["n"]?.number ?? 0),
                               papers: i["papers"]?.array?.compactMap(\.string) ?? [])
                      })
            }
        }
    }

    struct Bank {
        var id: String
        var papers: [Paper] = []
        var units: [(code: String, title: String)] = []
        var types: [String] = []
        var commands: [String] = []
        /// where the papers are from and what they are (bank.rs ORIGINS, KINDS), with how many papers each
        var origins: [Choice] = []
        var kinds: [Choice] = []
        /// the paper numbers its questions are from ("1", "2", ...) and the subject's kind ("maths", "chemistry", ...)
        var paperNos: [String] = []
        var subject = ""
        /// the big filter's Source drill-down (bank.rs `source_tree`: place › folder or exam year › paper or exam paper) and the
        /// units' themes; a core from before Dec 14 has neither, and the sheet then shows the places alone
        var sources: [SourcePlace] = []
        var themes: [(code: String, title: String)] = []
        /// the problem reading it, when the backend gave one
        var problem: String?
    }

    private(set) var banks: [String: Bank] = [:]
    /// Goes up each time a bank was read again, so the lists and the question page ask again.
    private(set) var version = 0
    /// A save that could not be made, for the screen to show.
    var problem: String?
    /// The question a board was opened from (Write on it): Study goes back to it when the board closes (to its page, or to the
    /// questions list at it when it was opened from there).
    var returnTo: (workstream: String, target: BankTarget)?
    /// Each list's filters while the app runs (by subject, and paper when the list is one paper's), so coming back from a board
    /// finds the list as it was.
    var filters: [String: BankFilter] = [:]
    /// The tab each subject's bank is on while the app runs (BankTabs.swift); nil until one was picked.
    var tabs: [String: BankTab] = [:]

    /// A subject's questions with these filters, wherever the bank opens next (Practise now, a class's questions, a unit's Browse).
    func preset(_ id: String, _ f: BankFilter) {
        filters[id + "|"] = f
        tabs[id] = .questions
    }
    /// The question the list was last at (scrolled back to when the list comes back).
    var lastAt: String?
    /// The question he had gone on to when the board closed (BoardController+Run.swift): the question's page shows that one.
    var movedTo: QuestionRun.Stop?
    /// Each list's questions as it last showed them, and what it asked for (filters, order, version): a list built again (the iPad,
    /// back from a board) shows them at once instead of reading them again first (Dec 2 2026: Back showed the top of the list, and
    /// the question about 8 s later).
    @ObservationIgnored var shownRows: [String: (ask: String, rows: [BankRow])] = [:]
    @ObservationIgnored private var reading: Set<String> = []
    @ObservationIgnored private var again: Set<String> = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private weak var store: NexusStore?
    @ObservationIgnored private var soon: DispatchWorkItem?

    init() {
        // the folder changed underneath (sync, another screen, another window): the backend is told, the banks are read again
        let nc = NotificationCenter.default
        for name in [NexusStore.wrote, NexusStore.readAgain] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                SharedBackend.shared.changed(n.userInfo?["touched"] as? [String])
                self?.stale()
            })
        }
        observers.append(nc.addObserver(forName: NexusStore.folderChanged, object: nil, queue: .main) { [weak self] _ in
            SharedBackend.shared.close()
            self?.banks = [:]
            self?.stale()
        })
    }

    func bank(_ id: String) -> Bank? { banks[id] }

    // MARK: reading

    /// Reads a subject's bank (its papers) off the main thread; the screens ask for the questions themselves.
    func refresh(_ id: String, store: NexusStore) {
        self.store = store
        guard !reading.contains(id) else { again.insert(id); return }
        reading.insert(id)
        let folder = store.folder
        Task.detached(priority: .userInitiated) {
            let got = Result { try SharedBackend.shared.call("bankHome", [("id", .string(id))], folder: folder) }
            await MainActor.run {
                var b = self.banks[id] ?? Bank(id: id)
                switch got {
                case .success(let v):
                    b.papers = v["papers"]?.array?.map(Paper.init) ?? []
                    b.units = v["units"]?.array?.map { (code: $0["code"]?.string ?? "", title: $0["title"]?.string ?? "") } ?? []
                    b.types = v["types"]?.array?.compactMap(\.string) ?? BankRow.types
                    b.commands = v["commands"]?.array?.compactMap(\.string) ?? []
                    b.origins = v["origins"]?.array?.map(Choice.init) ?? []
                    b.kinds = v["kinds"]?.array?.map(Choice.init) ?? []
                    b.paperNos = v["paperNos"]?.array?.compactMap(\.string) ?? []
                    b.subject = v["subject"]?.string ?? ""
                    b.sources = v["sources"]?.array?.map(SourcePlace.init) ?? []
                    b.themes = v["themes"]?.array?.map { (code: $0["code"]?.string ?? "", title: $0["title"]?.string ?? "") } ?? []
                    b.problem = nil
                case .failure(let e):
                    b.problem = "\(e)"
                }
                self.banks[id] = b
                self.version += 1
                self.reading.remove(id)
                if self.again.remove(id) != nil { self.refresh(id, store: store) }
            }
        }
    }

    /// The banks a screen has asked for, read again a moment after the folder changed (a board being written on saves often).
    private func stale() {
        soon?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self, let store = self.store else { return }
            for id in self.banks.keys { self.refresh(id, store: store) }
        }
        soon = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: w)
    }

    /// The bank's questions with the filters, in the laptop's order (bank.rs `bankQuestions`: pinned papers first, then the paper's
    /// own order; or the last written on first).
    /// `order`: "" the papers' own, "number" (every question 1 first), "unit" (the syllabus' order) or "recent" (bank.rs `order_rows`);
    /// by number or unit each row has its `group`.
    func questions(_ id: String, _ f: BankFilter, order: String = "", folder: URL) async -> [BankRow] {
        let filter: [(String, JSONValue)] = order.isEmpty ? f.json : f.json + [("sort", JSONValue.string(order))]
        let got = await Task.detached(priority: .userInitiated) {
            try? SharedBackend.shared.call("bankQuestions", [("id", .string(id)), ("filter", .object(filter))], folder: folder)
        }.value
        return got?["questions"]?.array?.map(BankRow.init) ?? []
    }

    /// One question's page: its sort, its place on a board, its mark and where its markscheme is.
    func question(_ id: String, paper: String, q: String, folder: URL) async -> Question? {
        let got = await Task.detached(priority: .userInitiated) {
            try? SharedBackend.shared.call("bankQuestion", [("id", .string(id)), ("paper", .string(paper)), ("q", .string(q))], folder: folder)
        }.value
        guard let v = got, let sort = v["sort"] else { return nil }
        let facts = v["facts"] ?? .object([])
        var row = BankRow(.object([("paper", .string(paper)), ("q", .string(q)), ("facts", facts)]))
        row.sort = sort
        row.stem = BankStem.Place(sort["stem"])
        let place = Self.place(v["place"], strokes: Int(v["strokes"]?.number ?? 0))
        let ms = v["markscheme"].flatMap { m -> Spot? in
            guard let path = m["path"]?.string else { return nil }
            return Spot(path: path, q: m["q"]?.string, page: Int(m["page"]?.number ?? 0), y: m["y"]?.number ?? 0, to: Self.pageSpot(m["to"]))
        }
        return Question(paper: paper, q: q, row: row, facts: facts, place: place, mark: v["mark"]?.string, markedAt: v["markedAt"]?.string,
                        why: v["why"]?.string, markscheme: ms, order: v["order"]?.array?.compactMap(\.string) ?? [q], markVia: v["markVia"]?.string,
                        answer: v["answer"]?.string)
    }

    // MARK: writing

    func canWrite(_ store: NexusStore) -> Bool { store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil }

    /// The last change sent, so the next waits for it: changes reach the backend in the order they were tapped.
    @ObservationIgnored private var lastChange: Task<Void, Never>?

    /// One change through the backend, off the main thread (a long read on another thread holds the backend, and the app must not
    /// stop answering while it waits: Dec 4), then sync is told (the file it wrote), the bank is read again and `done` gets the answer
    /// (nil when it couldn't be saved).
    private func change(_ store: NexusStore, _ id: String, _ cmd: String, _ args: [(String, JSONValue)], file: String, failed: String,
                        done: ((JSONValue?) -> Void)? = nil) {
        guard canWrite(store) else { done?(nil); return }
        let folder = store.folder, before = lastChange
        let all: [(String, JSONValue)] = [("id", .string(id))] + args
        lastChange = Task { @MainActor in
            await before?.value
            let got = await Task.detached(priority: .userInitiated) {
                Result { try SharedBackend.shared.call(cmd, all, folder: folder) }
            }.value
            switch got {
            case .success(let v):
                if let w = store.snapshot.workstreams[id] { store.didWrite(touched: [w.folder + "/" + file] + (v["action"] == nil ? [] : [NexusStore.actionsFile])) } else { store.didWrite() }
                self.refresh(id, store: store)
                // Done, Hard, a reason, a pin: the bar says what it did, with Undo (Actions)
                store.offerUndo(v) { [weak self] in self?.refresh(id, store: store) }
                done?(v)
            case .failure(let e):
                self.problem = "\(failed): \(e)"
                done?(nil)
            }
        }
    }

    /// One change to the practice sets (`bankSetMake`, `bankSetScore`, …), after the changes already asked for; throws what the backend
    /// says. `quiet`: only the place in the set moved, so nothing is read again and sync hears of it with the next change.
    @MainActor
    func practice(_ store: NexusStore, _ id: String, _ cmd: String, _ args: [(String, JSONValue)], quiet: Bool = false) async throws -> JSONValue {
        guard canWrite(store) else { throw Failed("This folder can't be changed here.") }
        let folder = store.folder, before = lastChange
        let all: [(String, JSONValue)] = [("id", .string(id))] + args
        let run = Task.detached(priority: .userInitiated) { () -> Result<JSONValue, Error> in
            await before?.value
            return Result { try SharedBackend.shared.call(cmd, all, folder: folder) }
        }
        lastChange = Task { _ = await run.value }
        let v = try await run.value.get()
        if !quiet { practised(store, id) }
        return v
    }

    /// The sets and the marks changed: sync and the other screens are told.
    @MainActor
    func practised(_ store: NexusStore, _ id: String) {
        if let w = store.snapshot.workstreams[id] {
            store.didWrite(touched: [w.folder + "/" + PracticeSets.file, w.folder + "/" + Self.marksFile])
        } else {
            store.didWrite()
        }
    }

    struct Failed: Error, CustomStringConvertible {
        let description: String
        init(_ words: String) { description = words }
    }

    static let marksFile = "study/question-marks.yaml"
    static let questionsFile = "study/questions.yaml"

    /// Done, Hard or Review later; nil takes it back.
    func mark(_ store: NexusStore, _ id: String, paper: String, q: String, _ mark: String?) {
        change(store, id, "bankMark", [("paper", .string(paper)), ("q", .string(q)), ("mark", mark.map { .string($0) } ?? .null)], file: Self.marksFile, failed: "Couldn't save your mark")
    }

    /// Why a Hard question lost marks; nil takes the reason away. Cram counts them.
    func why(_ store: NexusStore, _ id: String, paper: String, q: String, _ why: String?) {
        change(store, id, "bankWhy", [("paper", .string(paper)), ("q", .string(q)), ("why", why.map { .string($0) } ?? .null)], file: Self.marksFile, failed: "Couldn't save the reason")
    }

    /// The reasons a question loses marks, as the laptop's bank asks them (bank.rs `WHY`), with their words.
    struct Why: Hashable {
        let id: String
        let word: String
    }
    static let whys: [Why] = [Why(id: "careless", word: "Careless slip"), Why(id: "didnt-know", word: "Didn't know it"),
                              Why(id: "command-term", word: "Misread the command term"), Why(id: "time", word: "Ran out of time")]

    func pin(_ store: NexusStore, _ id: String, paper: String, on: Bool) {
        change(store, id, "bankPin", [("paper", .string(paper)), ("on", .bool(on))], file: Self.marksFile, failed: "Couldn't save it")
    }

    func bookmark(_ store: NexusStore, _ id: String, paper: String, q: String?) {
        change(store, id, "bankBookmark", [("paper", .string(paper)), ("q", q.map { .string($0) } ?? .null)], file: Self.marksFile, failed: "Couldn't keep your place")
    }

    /// A hand change to a question's unit or type (kept under `mine`; nil takes it back).
    func fix(_ store: NexusStore, _ id: String, paper: String, q: String, _ set: [(String, JSONValue?)]) {
        change(store, id, "bankFix", [("paper", .string(paper)), ("q", .string(q)), ("set", .object(set.map { ($0.0, $0.1 ?? .null) }))],
               file: Self.questionsFile, failed: "Couldn't save the question bank")
    }

    // MARK: sorting and markschemes here (no laptop needed)

    /// What is running on a paper (its path): "Sorting…", "Sorting 3 of 12…", "Claude is checking 4…", "Writing a markscheme…".
    private(set) var busy: [String: String] = [:]

    /// The decision model beside the hub (decide.rs `on_hub`: the hub's address, port 8749), for the backend's sort. Over plain
    /// http only (the iPad's backend has no TLS); when it can't be reached the sort asks Claude for every question instead.
    static func useDecider() {
        guard let h = HubAsk.hub, h.url.scheme == "http", let host = h.url.host else { return }
        setenv("NEXUS_DECIDE_URL", "http://\(host):8749", 1)
    }

    /// Sort a paper's questions on this device, as the laptop's Sort does (bank.rs `bankSort`: its questions found, then the G14's
    /// decision model and Claude), written to the subject's questions.yaml and synced.
    func sort(_ store: NexusStore, _ id: String, paper: String) {
        run(store, id, paper: paper, cmd: "bankSort", start: "Sorting…", file: Self.questionsFile, failed: "Couldn't sort it") { v in
            if v["already"]?.bool == true { return "Already sorted." }
            let n = Int(v["questions"]?.number ?? 0)
            let r = Int(v["repeats"]?.number ?? 0)
            return "Sorted \(n) question\(n == 1 ? "" : "s")" + (v["by"]?.string == "claude" ? " with Claude." : ".")
                + (r == 0 ? "" : " \(r) \(r == 1 ? "was" : "were") already in your bank: linked, with \(r == 1 ? "its" : "their") tags and markscheme.")
        }
    }

    /// Link repeats (Dec 14, the laptop's bank.rs `bankLinkRepeats`, repeats.rs): every question in the bank twice is linked to the
    /// first, on this device with no Claude, so the lists show it once; one Undo in History. `linking`: what it says meanwhile.
    private(set) var linking: String?
    @ObservationIgnored private var linkKnown: Bool?
    /// whether this device's core has Link repeats (an older one doesn't: no button then)
    func canLinkRepeats(_ store: NexusStore) -> Bool {
        if let k = linkKnown { return k }
        let k = SharedBackend.shared.knows("bankLinkRepeats", folder: store.folder)
        linkKnown = k
        return k
    }
    func linkRepeats(_ store: NexusStore, _ id: String) {
        guard canWrite(store), linking == nil else { return }
        linking = "Looking for questions in your bank twice…"
        let folder = store.folder
        Task.detached(priority: .userInitiated) {
            let got = try? await Self.job("bankLinkRepeats", [("id", .string(id))], folder: folder) { text in
                Task { @MainActor in if self.linking != nil { self.linking = text } }
            }
            await MainActor.run {
                self.linking = nil
                let n = Int(got?["links"]?.number ?? 0)
                if got == nil {
                    store.toast = .init(message: "Couldn't look for repeats.")
                } else if n == 0 {
                    store.toast = .init(message: "No question is in your bank twice.")
                } else {
                    store.toast = .init(message: "\(n) question\(n == 1 ? " was" : "s were") in your bank twice: linked to the first, so each shows once, with every tag and its markscheme. Undo is in History.")
                }
                if let w = store.snapshot.workstreams[id] { store.didWrite(touched: [w.folder + "/" + Self.questionsFile]) } else { store.didWrite() }
                self.refresh(id, store: store)
            }
        }
    }

    /// Sort all (Dec 8): every paper not sorted yet, one after another, each as Sort it does; Stop ends it after the one sorting.
    private(set) var sortingAll: (done: Int, of: Int)?
    func sortAll(_ store: NexusStore, _ id: String, papers: [String]) {
        guard sortingAll == nil, !papers.isEmpty else { return }
        sortingAll = (0, papers.count)
        Task { @MainActor in
            for (i, p) in papers.enumerated() {
                guard sortingAll != nil else { break }
                sortingAll = (i, papers.count)
                sort(store, id, paper: p)
                while busy[p] != nil { try? await Task.sleep(for: .milliseconds(400)) }
            }
            sortingAll = nil
        }
    }
    func stopSortAll() { sortingAll = nil }

    /// Claude writes a markscheme for a paper with none (bank.rs `bankMarkscheme`, mswrite.rs), saved beside it as
    /// "<paper> markscheme.pdf" and labelled as Claude's.
    func writeMarkscheme(_ store: NexusStore, _ id: String, paper: String) {
        let to = String(paper.dropLast(4)) + " markscheme.pdf"
        run(store, id, paper: paper, cmd: "bankMarkscheme", start: "Writing a markscheme…", file: nil, touched: to, failed: "Couldn't write a markscheme") { _ in
            "Markscheme written (by Claude: check it)."
        }
    }

    /// The last thing a sort or markscheme said, by paper, until the bank is read again.
    private(set) var said: [String: String] = [:]

    private func run(_ store: NexusStore, _ id: String, paper: String, cmd: String, start: String, file: String?, touched: String? = nil,
                     failed: String, done: @escaping (JSONValue) -> String) {
        guard canWrite(store), busy[paper] == nil else { return }
        BackendClaude.install()
        Self.useDecider()
        busy[paper] = start
        said[paper] = nil
        let folder = store.folder
        Task.detached(priority: .userInitiated) {
            let got: Result<JSONValue, Error>
            do {
                let v = try await Self.job(cmd, [("id", .string(id)), ("paper", .string(paper))], folder: folder) { text in
                    Task { @MainActor in if self.busy[paper] != nil { self.busy[paper] = text } }
                }
                got = .success(v)
            } catch {
                got = .failure(error)
            }
            await MainActor.run {
                self.busy[paper] = nil
                switch got {
                case .success(let v):
                    self.said[paper] = done(v)
                    if let w = store.snapshot.workstreams[id], let file { store.didWrite(touched: [w.folder + "/" + file]) }
                    else if let touched { store.didWrite(touched: [touched]) } else { store.didWrite() }
                case .failure(let e):
                    self.said[paper] = "\(failed): \(e)"
                }
                self.refresh(id, store: store)
            }
        }
    }

    /// A backend job started and asked after until it is done, its progress in words as it goes (bank.rs's sort reports
    /// `{done, of, step}`; the Claude step `{step: "claude", checking}`).
    private static func job(_ cmd: String, _ args: [(String, JSONValue)], folder: URL, progress: @escaping (String) -> Void) async throws -> JSONValue {
        let up = try SharedBackend.shared.call(cmd, args, folder: folder)
        guard let job = up["job"] else { return up }
        while true {
            try await Task.sleep(for: .milliseconds(900))
            let v = try SharedBackend.shared.call("claudeJob", [("job", job)], folder: folder)
            if v["done"]?.bool == true { return v["value"] ?? .null }
            guard let p = v["progress"] else { continue }
            if p["step"]?.string == "claude" { progress("Claude is checking \(Int(p["checking"]?.number ?? 0))…") }
            else if let of = p["of"]?.number { progress("Sorting \(Int(p["done"]?.number ?? 0) + 1) of \(Int(of))…") }
        }
    }

    /// Mark as question (from a board): the box becomes the board's next question, with the words under it read off a printout.
    /// `done` gets its key and its units, or nil when it couldn't be saved.
    func addMarked(_ store: NexusStore, _ id: String, board: String, rect: [Double], done: @escaping ((q: String, units: [String])?) -> Void) {
        let r = JSONValue.array(rect.map { .number(($0 * 10).rounded() / 10) })
        change(store, id, "bankAdd", [("board", .string(board)), ("rect", r)], file: Self.questionsFile, failed: "Couldn't add it to the question bank") { v in
            guard let v, let q = v["q"]?.string else { done(nil); return }
            let units: [String] = v["sort"]?["topics"]?.array?.compactMap(\.string) ?? []
            done((q, units))
        }
    }
}

/// The bank's filters (each empty = any), as the laptop's Bank screen sends them (bank.rs `keep`).
struct BankFilter: Equatable, Hashable {
    /// `origin`: where its paper is from (bank.rs ORIGINS' keys, "class" for the class boards')
    var find = "", unit = "", type = "", command = "", mark = "", written = "", difficulty = "", origin = "", level = "", paper = ""
    /// the laptop's rarer filters (Bank.tsx More filters): the paper's number, worked examples, calculator, the exam-pace clock
    /// (over, within, none), and marked on or before a day (YYYY-MM-DD)
    var paperNo = "", worked = "", gdc = "", pace = "", markedBefore = ""
    /// Added (Dec 8): the span picked (BankAdded's ids) and the days it filters on (YYYY-MM-DD, either end)
    var added = "", addedFrom = "", addedTo = ""
    /// the pick lists on All (AND) instead of Any ("unit|origin"), and "any" to keep what passes any one filter (bank.rs `keep`)
    var all = "", match = ""
    /// the big filter (Dec 14): single papers and exam papers as the source (`p:<path>`, `t:<tag>`), marks ("3", "3-4", "7+"),
    /// and the filters that are Or ("unit|mark"; the rest must pass: bank.rs `joined`)
    var src = "", marks = "", or = ""
    /// the filters on Except: everything but what's picked ("unit|origin"; his Dec 14 "everything except these units")
    var not = ""
    /// what only a view saved on the laptop sets here: the paper's syllabus, tests or practice, IB or not (each a chip to take off)
    var syllabus = "", use = "", ibdp = ""
    var any: Bool { !"\(find)\(picked)".isEmpty }
    /// every pick list's value together (empty when nothing is picked but maybe the words)
    var picked: String { "\(unit)\(type)\(command)\(mark)\(written)\(difficulty)\(origin)\(src)\(marks)\(level)\(paperNo)\(worked)\(gdc)\(pace)\(markedBefore)\(addedFrom)\(addedTo)\(syllabus)\(use)\(ibdp)" }
    /// the filters set, by the key And / Or goes on (Source's places and single papers are one filter, Added's days one)
    var setKeys: [String] {
        [("unit", unit), ("type", type), ("command", command), ("mark", mark), ("written", written), ("difficulty", difficulty), ("origin", origin + src),
         ("marks", marks), ("level", level), ("paperNo", paperNo), ("worked", worked), ("gdc", gdc), ("pace", pace), ("markedBefore", markedBefore),
         ("added", addedFrom + addedTo)].filter { !$0.1.isEmpty }.map(\.0) + rare.map(\.key)
    }
    private var rare: [(key: String, value: String)] { [(key: "syllabus", value: syllabus), (key: "use", value: use), (key: "ibdp", value: ibdp)].filter { !$0.value.isEmpty } }
    /// how many filters are set (And / Or shows from two)
    var setCount: Int { setKeys.count }
    /// the Or filters, Match any from before meaning every one
    var orKeys: String { match == "any" ? setKeys.joined(separator: "|") : or }
    var json: [(String, JSONValue)] {
        let all: [(String, String)] = [("find", find), ("unit", unit), ("type", type), ("command", command), ("mark", mark), ("written", written),
                                       ("difficulty", difficulty), ("origin", origin), ("level", level), ("paper", paper), ("paperNo", paperNo),
                                       ("worked", worked), ("gdc", gdc), ("pace", pace), ("markedBefore", markedBefore),
                                       ("addedFrom", addedFrom), ("addedTo", addedTo), ("all", self.all), ("match", match),
                                       ("src", src), ("marks", marks), ("or", or), ("not", not)]
        return (all + rare.map { ($0.key, $0.value) }).filter { !$0.1.isEmpty }.map { ($0.0, .string($0.1)) }
    }

    // MARK: a saved view (NexusCore BankViews)

    /// each filter by the laptop's name for it
    private static var named: [(String, WritableKeyPath<BankFilter, String>)] {
        let first: [(String, WritableKeyPath<BankFilter, String>)] = [("find", \.find), ("unit", \.unit), ("type", \.type), ("command", \.command), ("mark", \.mark),
                                                                      ("written", \.written), ("difficulty", \.difficulty), ("origin", \.origin), ("level", \.level)]
        let then: [(String, WritableKeyPath<BankFilter, String>)] = [("paperNo", \.paperNo), ("syllabus", \.syllabus), ("use", \.use), ("worked", \.worked), ("gdc", \.gdc),
                                                                     ("ibdp", \.ibdp), ("markedBefore", \.markedBefore), ("pace", \.pace), ("added", \.added)]
        let last: [(String, WritableKeyPath<BankFilter, String>)] = [("addedFrom", \.addedFrom), ("addedTo", \.addedTo), ("all", \.all), ("match", \.match), ("src", \.src),
                                                                     ("marks", \.marks), ("or", \.or), ("not", \.not)]
        return first + then + last
    }
    var forView: [String: String] {
        var out: [String: String] = [:]
        for (k, at) in Self.named { out[k] = self[keyPath: at] }
        return out
    }
    static func ofView(_ v: [String: String]) -> BankFilter {
        var f = BankFilter()
        for (k, at) in named { f[keyPath: at] = v[k] ?? "" }
        return f
    }
}

/// Finding papers, as the laptop's bank has it (Bank.tsx `keepPaper`): where each is from, what it is, a unit it covers, its level,
/// whether it has a markscheme, its syllabus; and the words of its name.
struct PaperFilter: Equatable, Hashable {
    var find = "", origin = "", kind = "", unit = "", level = "", ms = "", era = ""
    /// Added, Any / All per list and Match any, as BankFilter's
    var added = "", addedFrom = "", addedTo = "", all = "", match = ""
    /// single papers and exam papers as the source, and the Or filters (as BankFilter's)
    var src = "", or = "", not = ""
    var any: Bool { !(find + origin + src + kind + unit + level + ms + era + addedFrom + addedTo).isEmpty }
    var setKeys: [String] {
        [("origin", origin + src), ("kind", kind), ("unit", unit), ("level", level), ("ms", ms), ("era", era), ("added", addedFrom + addedTo)].filter { !$0.1.isEmpty }.map(\.0)
    }
    var setCount: Int { setKeys.count }
    var orKeys: String { match == "any" ? setKeys.joined(separator: "|") : or }

    /// a unit code and a code a paper covers are the same unit, or one is inside the other ("R3.2" and "R3.2.1")
    static func sameUnit(_ u: String, _ c: String) -> Bool { c == u || c.hasPrefix(u + ".") || u.hasPrefix(c + ".") }

    func keeps(_ p: BankLibrary.Paper, exam: [String: [String]] = [:]) -> Bool {
        let f = find.trimmingCharacters(in: .whitespaces).lowercased()
        if !f.isEmpty && !"\(p.title) \(p.whereOn ?? "") \(p.unit ?? "")".lowercased().contains(f) { return false }
        // each list's choices joined by "|": a paper passes a list when it matches any of them (all of them on All), and the
        // filters set when it passes all of them (any one on Match any), as the laptop's Bank.tsx `keepPaper`
        let allOf = all.split(separator: "|").map(String.init)
        var got: [(String, Bool)] = []
        func list(_ k: String, _ v: String, _ ok: (String) -> Bool) {
            guard !v.isEmpty else { return }
            let picks = v.split(separator: "|").map(String.init)
            got.append((k, allOf.contains(k) ? picks.allSatisfy(ok) : picks.contains(where: ok)))
        }
        if src.isEmpty {
            list("origin", origin) { p.origin.contains($0) }
        } else {
            // the places picked or a single paper (p:) or exam paper (t:), any one
            let picks = origin.split(separator: "|").map { "o:\($0)" } + src.split(separator: "|").map(String.init)
            got.append(("origin", picks.contains { x in
                if x.hasPrefix("o:") { return p.origin.contains(String(x.dropFirst(2))) }
                if x.hasPrefix("p:") { return String(x.dropFirst(2)) == p.path }
                return x.hasPrefix("t:") && (exam[x]?.contains(p.path) ?? false)
            }))
        }
        list("kind", kind) { p.kind == $0 }
        list("unit", unit) { u in p.covers.contains { Self.sameUnit(u, $0) } }
        list("level", level) { (p.level ?? "").contains($0) }
        list("ms", ms) { $0 == "with" ? p.markscheme != nil : p.markscheme == nil }
        list("era", era) { $0 == "unknown" ? p.era == nil : p.era == $0 }
        if !addedFrom.isEmpty || !addedTo.isEmpty {
            let a = p.added ?? ""
            got.append(("added", !a.isEmpty && (addedFrom.isEmpty || a >= addedFrom) && (addedTo.isEmpty || a <= addedTo)))
        }
        // every And filter must pass, and one of the Or ones (bank.rs `joined`)
        // a filter on Except keeps what it would have left out
        let nots = Set(not.split(separator: "|").map(String.init))
        got = got.map { ($0.0, nots.contains($0.0) ? !$0.1 : $0.1) }
        let ors = Set(orKeys.split(separator: "|").map(String.init))
        let orGot = got.filter { ors.contains($0.0) }.map(\.1)
        return got.filter { !ors.contains($0.0) }.allSatisfy(\.1) && (orGot.isEmpty || orGot.contains(true))
    }
}

/// One question as the bank lists it (bank.rs `bankQuestions`' rows), and the words the screens show for it.
struct BankRow: Identifiable, Equatable {
    var paper: String
    var q: String
    var title: String
    var isClass: Bool
    var facts: JSONValue
    /// what it was sorted as: topics, type, marks, command, difficulty, sure, by, fixed, label
    var sort: JSONValue
    var mark: String?
    var markedAt: String?
    var written: String
    var strokes: Int
    var lastWritten: String?
    var board: String?
    var pinned: Bool
    var bookmark: Bool
    /// where it is: its place on a board (with the ink there), else where it is in its PDF (from, to)
    var place: BankLibrary.Place?
    var from: (page: Int, y: Double)?
    var to: (page: Int, y: Double)?
    /// sorted by question number or unit: its number, or its unit's code ("" for none)
    var group: String?
    /// the day it went into the bank (marked on a board: that day; else its paper's), YYYY-MM-DD
    var added: String?
    /// it as a row of the Table look
    let cells: BankTable.Row
    var id: String { paper + "#" + q }

    static func == (a: BankRow, b: BankRow) -> Bool {
        a.paper == b.paper && a.q == b.q && a.title == b.title && a.sort == b.sort && a.mark == b.mark && a.markedAt == b.markedAt
            && a.written == b.written && a.strokes == b.strokes && a.place == b.place && a.pinned == b.pinned && a.bookmark == b.bookmark
            && a.from?.page == b.from?.page && a.from?.y == b.from?.y && a.to?.page == b.to?.page && a.to?.y == b.to?.y && a.group == b.group
    }

    init(_ v: JSONValue) {
        cells = BankTable.Row(v)
        paper = v["paper"]?.string ?? ""
        q = v["q"]?.string ?? ""
        title = v["title"]?.string ?? ""
        isClass = v["class"]?.bool ?? false
        facts = v["facts"] ?? .object([])
        sort = .object(["topics", "type", "marks", "command", "difficulty", "sure", "by", "fixed", "label", "stem"].compactMap { k in v[k].map { (k, $0) } })
        mark = v["mark"]?.string
        markedAt = v["markedAt"]?.string
        written = v["written"]?.string ?? "none"
        strokes = Int(v["strokes"]?.number ?? 0)
        lastWritten = v["lastWritten"]?.string
        board = v["board"]?.string
        pinned = v["pinned"]?.bool ?? false
        bookmark = v["bookmark"]?.bool ?? false
        place = BankLibrary.place(v["place"], strokes: strokes)
        from = BankLibrary.pageSpot(v["from"])
        to = BankLibrary.pageSpot(v["to"])
        group = v["group"]?.string
        added = v["added"]?.string
        // a row has it beside its sort, a question's page inside it
        stem = BankStem.Place(v["stem"] ?? v["sort"]?["stem"])
    }

    /// the words, table or graph a later part shares with the parts before it, where they are in the paper (banktidy.rs)
    var stem: BankStem.Place?

    var topics: [String] { sort["topics"]?.array?.compactMap(\.string) ?? [] }
    var type: String { sort["type"]?.string ?? "short" }
    var command: String? { sort["command"]?.string }
    var marks: Int? { sort["marks"]?.number.map { Int($0) } }
    var difficulty: Double? { sort["difficulty"]?.number }
    var sure: Double? { sort["sure"]?.number }
    var by: String { sort["by"]?.string ?? "none" }
    var label: String? { sort["label"]?.string }
    var fixed: [String] { sort["fixed"]?.array?.compactMap(\.string) ?? [] }
    /// the question already in the bank that this one repeats (bank sort's repeats, `by: repeat`): its paper and number
    var same: (paper: String, q: String)? {
        guard let p = sort["same"]?["paper"]?.string, let q = sort["same"]?["q"]?.string else { return nil }
        return (p, q)
    }

    /// "R1.2 · Short answer · 3 marks · Calculate · medium"
    var meta: String {
        var parts: [String] = [topics.joined(separator: ", ")]
        parts.append(Self.typeWord[type] ?? type)
        if let m = marks { parts.append(m == 1 ? "1 mark" : "\(m) marks") }
        if let c = command { parts.append(c.prefix(1).uppercased() + String(c.dropFirst())) }
        if let l = Self.level(difficulty) { parts.append(l) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    static let types = ["mcq", "short", "structured", "data"]
    static let typeWord = ["mcq": "Multiple choice", "short": "Short answer", "structured": "Structured", "data": "Data-based"]
    static let markWord = ["done": "Done", "hard": "Hard", "review": "Review later"]
    static let marks = ["done", "hard", "review"]

    /// "easy", "medium", "hard" from a difficulty of 0 to 10.
    static func level(_ d: Double?) -> String? {
        guard let d else { return nil }
        return d < 3.5 ? "easy" : d < 6.5 ? "medium" : "hard"
    }

    /// "c3" -> "Question 3", "3a(ii)" -> "3(a)(ii)" (the laptop's Bank.tsx `qName`).
    static func qName(_ q: String) -> String {
        // in the second part of a PDF whose numbering starts over ("P2 3a"): "Part 2 · 3(a)" (the laptop's Bank.tsx)
        if let r = q.range(of: #"^P\d+ "#, options: .regularExpression) {
            return "Part \(q[r].dropFirst().dropLast()) · " + qName(String(q[r.upperBound...]))
        }
        if q.range(of: #"^c\d+$"#, options: .regularExpression) != nil { return "Question " + q.dropFirst() }
        guard let r = q.range(of: #"^(\d+)([a-h])"#, options: .regularExpression) else { return q }
        let head = q[r]
        return "\(head.dropLast())(\(head.last!))" + q[r.upperBound...]
    }

    /// "May 2023 · Paper 2 · HL"
    static func paperFacts(_ f: JSONValue?) -> String {
        let year = f?["year"]?.number.map { String(Int($0)) }
        let first: String? = (f?["session"]?.string).flatMap { s in year.map { "\(s) \($0)" } } ?? year
        return [first, f?["paper"]?.string.map { "Paper \($0)" }, f?["level"]?.string].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// A board's name from its path ("…/Acids paper 2.board" -> "Acids paper 2").
    static func boardName(_ p: String) -> String {
        let b = (p as NSString).lastPathComponent
        return b.hasSuffix(".board") ? String(b.dropLast(6)) : b
    }
}

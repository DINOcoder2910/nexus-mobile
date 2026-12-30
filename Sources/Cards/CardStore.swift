import SwiftUI
import NexusCore

/// The card library, read once and shared by every screen (nexus desktop/src/brain/library/store.ts and names.ts): the cards, tags and
/// views (`cardList`), and every card's title (`cardNames`) for the chips in his words and for @. A change shows before it is written,
/// and an answer asked for before a later change is thrown away.
@MainActor @Observable
final class CardStore {
    static let shared = CardStore()
    /// Posted when the titles were read or changed: what draws chips outside SwiftUI (a board, the editor's page) draws them again.
    static let named = Notification.Name("NexusCardsNamed")

    /// nil until it is read
    private(set) var library: CardLibrary? { didSet { turn += 1 } }
    /// why there is no library
    private(set) var problem: String?
    /// goes up whenever the library changes, for what keeps a copy of a part of it (a table's views)
    private(set) var turn = 0
    private(set) var names: [CardName]?
    private var byRef: [String: CardName] = [:]

    enum Title: Equatable { case now(String), gone, unread }

    @ObservationIgnored private weak var store: NexusStore?
    /// the data it was last told to read (an editor that makes a card has no store of its own)
    var data: NexusStore? { store }
    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var watching = 0
    @ObservationIgnored private var asked = 0
    @ObservationIgnored private var askedNames = 0
    /// goes up with each change made here: an answer from before it is old
    @ObservationIgnored private var changes = 0
    @ObservationIgnored private var writing = 0
    /// didWrite of this store's own change, which reads again itself
    @ObservationIgnored private var telling = false
    @ObservationIgnored private var last: Task<Void, Never>?
    @ObservationIgnored private var soon: Task<Void, Never>?
    @ObservationIgnored private var wordsSoon: Task<Void, Never>?
    @ObservationIgnored private var readingNames = false

    private init() {
        // it tells the backend what this app and sync wrote (SharedBackend.changed), and is asked first so it hears first
        _ = DayLibrary.shared
        let nc = NotificationCenter.default
        for name in [NexusStore.wrote, NexusStore.readAgain, NexusStore.folderChanged] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let touched = n.userInfo?["touched"] as? [String]
                MainActor.assumeIsolated { self?.heard(touched) }
            })
        }
    }

    // MARK: reading

    /// The data folder to read: said once as a window opens (RootView), so a chip can ask for its title anywhere.
    func use(_ store: NexusStore) {
        self.store = store
        if folder != store.folder {
            folder = store.folder
            changes += 1
            library = nil
            setNames(nil)
            problem = nil
        }
    }

    /// `.task { await cards.watch(store) }` on a screen that shows the library: what is known is there at once, it is read again now and
    /// whenever the Brain's files change, until the screen goes.
    func watch(_ store: NexusStore) async {
        use(store)
        watching += 1
        defer { watching -= 1 }
        await load()
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
    }

    private func heard(_ touched: [String]?) {
        if let store { use(store) }
        if telling { return }
        if let touched, !touched.contains(where: { $0 == "brain" || $0.hasPrefix("brain/") }) { return }
        soon?.cancel()
        soon = Task {
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { await readAgain() }
        }
    }
    private func readAgain() async {
        if names != nil { loadNames() }
        if watching > 0 { await load() }
    }

    private static func ask<T>(_ cmd: String, _ args: [(String, JSONValue)] = [], _ folder: URL, _ make: @escaping (JSONValue) -> T) async throws -> T {
        try await Task.detached(priority: .userInitiated) { try make(SharedBackend.shared.call(cmd, args, folder: folder)) }.value
    }
    private static func words(_ e: Error) -> String { (e as? SharedBackend.Failure)?.description ?? e.localizedDescription }

    /// Reads it again; the newest question's answer counts.
    func load() async {
        guard let store, store.snapshot.isDataFolder, let folder else { return }
        asked += 1
        let mine = asked, was = changes
        do {
            var got = try await Self.ask("cardList", [], folder) { CardLibrary($0) }
            if mine != asked { return }
            // (a write still going reads again when it is done)
            if was != changes || writing > 0 { if writing == 0 { await load() }; return }
            got.full = library?.full ?? [:]
            if got != library { library = got }
            problem = nil
            wordsSoon?.cancel()
            wordsSoon = Task { await after(got.reading) }
        } catch {
            if mine == asked, library == nil { problem = Self.words(error) }
        }
    }

    /// After the screen is drawn: all the words of the long cards, which only Find reads; and, just after a start, who mentions whom.
    private func after(_ reading: Bool) async {
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled, watching > 0, let folder else { return }
        if let full = try? await Self.ask("cardList", [("only", .string("words"))], folder, { CardLibrary.words($0) }),
           !Task.isCancelled, folder == self.folder, library != nil, library?.full != full { library?.full = full }
        guard reading else { return }
        try? await Task.sleep(for: .milliseconds(300))
        // (a task of its own: this one is cancelled by the read it asks for)
        if !Task.isCancelled, watching > 0 { Task { await load() } }
    }

    // MARK: names

    /// made here a moment ago: known before the folder's list has them
    @ObservationIgnored private var fresh: [String: CardName] = [:]

    private func setNames(_ read: [CardName]?) {
        let list = read.map { all in fresh.values.filter { f in !all.contains { $0.id == f.id } } + all }
        var by: [String: CardName] = [:]
        for c in list ?? [] {
            by[c.id] = c
            if let p = c.path { by[p] = c }
        }
        byRef = by
        names = list
        NotificationCenter.default.post(name: Self.named, object: nil)
    }

    /// A new card with this title: its chip is in his words already, the card's file is made behind it. Taken back (Undo on the bar), or
    /// not made after all, the title is gone again and the words take the chip's place (RichEditor+Cards.swift).
    func make(id: String, title: String, _ store: NexusStore) {
        fresh[id] = CardName(id: id, title: title, at: Date().timeIntervalSince1970 * 1000)
        if let names { setNames(names) } else { needNames() }
        let job = change([CardCommand("cardNew", [("title", .string(title)), ("id", .string(id))])], "New card “\(title)”", store)
        Task {
            let done = await job.value
            fresh[id] = nil
            // (not made: the list as read still has it here)
            if done == nil { setNames(names?.filter { $0.id != id }) }
            loadNames()
        }
    }
    private func loadNames() {
        guard let store, store.snapshot.isDataFolder, let folder else { return }
        askedNames += 1
        readingNames = true
        let mine = askedNames
        Task {
            let got = try? await Self.ask("cardNames", [], folder) { CardNames.list($0) }
            guard mine == askedNames else { return }
            readingNames = false
            if let got, got != names { setNames(got) }
        }
    }
    /// The list is read when the first chip is drawn or @ is typed.
    func needNames() { if names == nil, !readingNames { loadNames() } }

    /// What a chip says: `ref` is the id its link keeps, percent-encoded or not.
    func titleOf(_ ref: String) -> Title {
        needNames()
        guard names != nil else { return .unread }
        return cardOf(ref).map { .now($0.title) } ?? .gone
    }
    func cardOf(_ ref: String) -> CardName? { byRef[ref] ?? byRef[CardLink.id(ref)] }

    private static let recent = "cards.mentioned"
    /// The cards that fit what is typed after @, best first; none while the list is read (it is asked for, and the screen draws again).
    func find(_ typed: String) -> [CardName] {
        needNames()
        return CardNames.find(typed, in: names ?? [], mentioned: UserDefaults.standard.dictionary(forKey: Self.recent) as? [String: Double] ?? [:])
    }
    /// He mentioned it just now: it comes first when @ is opened next.
    func mentioned(_ id: String) {
        var all = UserDefaults.standard.dictionary(forKey: Self.recent) as? [String: Double] ?? [:]
        all[id] = Date().timeIntervalSince1970 * 1000
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: all.sorted { $0.value > $1.value }.prefix(12).map { ($0.key, $0.value) }), forKey: Self.recent)
    }

    // MARK: changing

    private struct Done { var answers: [JSONValue] = [], undo: [CardUndoStep] = [], touched: [String] = [], failed: String? }

    /// Several commands as one change: shown at once, written after the changes before it, and one line on the bar with Undo (`said` nil:
    /// no line). One that fails takes back those before it and says why. The answer is the commands' own answers, nil when it failed.
    @discardableResult
    func change(_ commands: [CardCommand], _ said: String?, _ store: NexusStore) -> Task<[JSONValue]?, Never> {
        use(store)
        if let why = store.snapshot.readOnlyReason {
            store.toast = .init(message: why)
            return Task { nil }
        }
        if var now = library {
            for c in commands { now.show(c) }
            if now != library { library = now }
        }
        changes += 1
        writing += 1
        // an Undo still up is the change before's
        if said != nil, store.toast?.action != nil { store.toast = nil }
        let before = last, folder = store.folder
        let job = Task { () -> [JSONValue]? in
            await before?.value
            let done = await Task.detached(priority: .userInitiated) { Self.write(commands, folder) }.value
            writing -= 1
            changes += 1
            if !done.touched.isEmpty {
                telling = true
                store.didWrite(touched: done.touched)
                telling = false
            }
            if let why = done.failed { store.toast = .init(message: why) } else if let said { offer(said, done.undo, store) }
            if writing == 0 { Task { await readAgain() } }
            return done.failed == nil ? done.answers : nil
        }
        last = Task { _ = await job.value }
        return job
    }

    nonisolated private static func write(_ commands: [CardCommand], _ folder: URL) -> Done {
        var done = Done(), undos: [[CardUndoStep]] = []
        do {
            for c in commands {
                let r = try SharedBackend.shared.call(c.cmd, c.args, folder: folder)
                done.answers.append(r)
                undos.append(CardUndoStep.read(r))
            }
        } catch {
            done.failed = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
        }
        done.undo = CardUndoStep.join(undos)
        done.touched = done.undo.map(\.path)
        if done.failed != nil, !done.undo.isEmpty {
            let back = CardUndoStep.command(done.undo)
            _ = try? SharedBackend.shared.call(back.cmd, back.args, folder: folder)
        }
        return done
    }

    private func offer(_ said: String, _ undo: [CardUndoStep], _ store: NexusStore) {
        var toast = NexusStore.Toast(message: said)
        if !undo.isEmpty {
            toast.action = .init(label: "Undo", testId: "cards-toast-undo") { [weak self, weak store] in
                guard let self, let store else { return }
                let job = change([CardUndoStep.command(undo)], nil, store)
                Task {
                    guard let r = await job.value?.first else { return }
                    let kept = r["kept"]?.array ?? []
                    store.toast = .init(message: kept.isEmpty ? "Undone" : "Changed again since, so that stays as it is now")
                }
            }
        }
        store.toast = toast
    }
}

extension TableKeeping {
    /// The library's views, or a tag's: kept by the backend in the tag's file (`viewSave`, `viewRemove`), under the names the properties
    /// have there. `kinds`: the table's columns.
    @MainActor static func cards(tag: String?, kinds: [String: TableKind]) -> TableKeeping {
        func mine() -> (tag: CardTag?, views: [JSONValue]) {
            let lib = CardStore.shared.library, t = tag.map { lib?.tag($0) ?? CardTag(name: $0) }
            return (t, t?.views ?? lib?.views ?? [])
        }
        return TableKeeping(
            path: "", blank: "", list: TableViews.list,
            saveNew: { text, name, look in
                let r = try TableViews.save(text, id: nil, name: name, look: look, known: kinds)
                return (r.text, r.view.id)
            },
            update: { text, id, look in
                let name = TableViews.list(text).first { $0.id == id }?.name ?? ""
                return try TableViews.save(text, id: id, name: name, look: look, known: kinds).text
            },
            rename: { text, id, name in try TableViews.rename(text, id: id, name: name) },
            drop: { text, id in try TableViews.drop(text, id: id) },
            pressed: { _ in },
            elsewhere: Elsewhere(
                turn: CardStore.shared.turn,
                read: { JSONValue.object([("views", .array(mine().views.map(CardLibraryColumns.toTable)))]).text },
                write: { text, message, store in
                    let now = mine(), after = (try? JSONValue.parse(text))?["views"]?.array ?? []
                    let told = CardLibraryColumns.viewCommands(before: now.views, after: after, tag: now.tag)
                    if !told.isEmpty { CardStore.shared.change(told, message, store) }
                }))
    }
}

import SwiftUI
import NexusCore

/// A card opened on its own page: read whole, its words in the board's own `CardEditing`, what mentions it and the boards it is on.
/// Read again whenever the Brain or a place that may mention it is written.
@MainActor @Observable
final class CardPageModel {
    enum State: Equatable { case reading, open, gone, failed(String) }
    let id: String
    private(set) var state: State = .reading
    private(set) var card: CardFull?
    private(set) var edit: CardEditing?
    private(set) var mentions: [CardMention] = []
    private(set) var boards: [SharedBackend.OnBoard] = []
    /// the title when he began on it: an empty one is put back
    private(set) var title = ""
    @ObservationIgnored private var store: NexusStore?
    /// what `brainRemove` answered, for putting it back as it was
    @ObservationIgnored private var taken: (path: String, text: String)?
    @ObservationIgnored private var asked = 0
    /// goes up with each change made here: a reading from before it is old
    @ObservationIgnored private var changes = 0
    @ObservationIgnored private var soon: Task<Void, Never>?
    /// the last saves of the pages just left, by card: opened again, a page waits for its own
    private static var leaving: [String: Task<Void, Never>] = [:]

    init(id: String) { self.id = id }

    private static func words(_ e: Error) -> String { (e as? SharedBackend.Failure)?.description ?? e.localizedDescription }
    private func ask<T: Sendable>(_ f: @escaping @Sendable (SharedBackend, URL) throws -> T) async throws -> T {
        guard let folder = store?.folder else { throw CancellationError() }
        return try await Task.detached(priority: .userInitiated) { try f(SharedBackend.shared, folder) }.value
    }

    // MARK: reading

    func start(_ store: NexusStore) async {
        self.store = store
        await Self.leaving[id]?.value
        await read()
    }

    func heard(_ n: Notification) {
        guard let touched = n.userInfo?["touched"] as? [String] else { again(); return }
        let own: [String] = ["brain", "journal", "notes", "notebooks"]
        if touched.contains(where: { t in t.hasSuffix(".md") || t.contains(".board") || own.contains { t == $0 || t.hasPrefix($0 + "/") } }) { again() }
    }
    private func again() {
        soon?.cancel()
        soon = Task {
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { await read() }
        }
    }

    func read() async {
        guard let store else { return }
        asked += 1
        let mine = asked, was = changes, saves = edit?.saves ?? 0, id = id
        do {
            let got = try await ask { b, f in CardFull(try b.call("cardGet", [("id", .string(id))], folder: f)) }
            guard mine == asked else { return }
            guard was == changes else { again(); return }
            guard let got else { state = .failed("The card could not be read."); return }
            if card != got { card = got }
            state = .open
            taken = nil
            if got.row.topicPage { edit = nil } else if let edit { edit.take(got.row.note, asked: saves) } else { begin(got, store) }
        } catch is CancellationError { return } catch {
            guard mine == asked else { return }
            // (its words name the card; any other fault is a reading that failed)
            let why = Self.words(error)
            state = why.hasPrefix("There is no card") ? .gone : card == nil ? .failed(why) : state
        }
        await around()
    }

    private func begin(_ c: CardFull, _ store: NexusStore) {
        let e = CardEditing(c.row.note, color: nil, titleFirst: false, folder: store.folder, after: Task {}, hidesPicture: c.file != nil)
        e.onSaved = { [weak store] n, was in
            store?.didWrite(touched: Array(Set([n.path, was])))
            if let o = n.other { store?.toast = .init(message: "This card was changed elsewhere too: that is kept as “\(o)”") }
        }
        e.onProblem = { [weak store] why in store?.toast = .init(message: why) }
        title = c.row.title
        edit = e
    }

    private func around() async {
        guard state == .open, let note = card?.row.note else { return }
        let id = id, mine = asked
        for wait in [0, 700, 2000] {
            if wait > 0 { try? await Task.sleep(for: .milliseconds(wait)) }
            guard mine == asked, !Task.isCancelled else { return }
            guard let r = try? await ask({ b, f in
                let m = try b.call("cardMentions", [("id", .string(id))], folder: f)
                return (list: (m["mentions"]?.array ?? []).compactMap(CardMention.init), reading: m["reading"]?.bool == true, on: (try? b.boards(of: note, folder: f)) ?? [])
            }) else { return }
            if mentions != r.list { mentions = r.list }
            if boards != r.on { boards = r.on }
            // (just after a start the backend is still looking through everything)
            if !r.reading { return }
        }
    }

    // MARK: leaving, and what is typed

    /// What is typed now goes to the file; `leaving`: the page is going, and one opened on this card next waits for it.
    @discardableResult
    func save(leaving: Bool = false) -> Task<Void, Never>? {
        guard state == .open, let edit else { return nil }
        keepTitle()
        let t = edit.save()
        if leaving { Self.leaving[id] = t }
        return t
    }
    /// An empty title is the one before again.
    func keepTitle() {
        guard let edit else { return }
        if edit.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { edit.title = title } else { title = edit.title }
    }
    /// A line at the end of its words, open for writing after it ("Note at 1:14").
    func add(line: String) {
        guard let edit else { return }
        edit.text = SourceCard.withLine(edit.text, line) + " "
        edit.inWords = true
        edit.typed()
    }

    // MARK: changing

    func change(_ c: [CardCommand], _ said: String) {
        guard let store else { return }
        if var now = card, store.snapshot.readOnlyReason == nil {
            for x in c { now.show(x, known: CardStore.shared.library?.tags ?? []) }
            card = now
        }
        changes += 1
        Task {
            // (one that failed shows what the files have again)
            if await CardStore.shared.change(c, said, store).value == nil { await read() }
        }
    }

    /// The Brain's own facts of it (its people and topics, its place, a link's parts): `brainSet`, with an Undo when `back` is given.
    func set(_ fields: [(String, JSONValue)], _ said: String? = nil, back: [(String, JSONValue)]? = nil, undoId: String = "card-undo") {
        guard let store, store.snapshot.readOnlyReason == nil else { return }
        let id = card?.row.id ?? id
        Task {
            await save()?.value
            do {
                let path = card?.row.path ?? ""
                _ = try await ask { b, f in try b.call("brainSet", [("id", .string(id))] + fields, folder: f) }
                store.didWrite(touched: [path])
                await read()
                guard let said else { return }
                var undo: NexusStore.ToastAction?
                if let back { undo = .init(label: "Undo", testId: undoId, run: { [weak self] in self?.set(back) }) }
                store.toast = .init(message: said, action: undo)
            } catch { store.toast = .init(message: Self.words(error)) }
        }
    }

    func put(on board: CardBoardPicker.Row) {
        guard let store, let id = card?.row.id else { return }
        Task {
            await save()?.value
            do {
                let items = try await ask { b, f in try b.putCards([id], on: board.id, folder: f) }
                store.didWrite(touched: [board.id])
                store.toast = .init(message: "It is on “\(board.name)” now", action: .init(label: "Undo", testId: "card-undo", run: { [weak self] in
                    Task {
                        do { try await self?.ask { b, f in try b.takeCards(items, off: board.id, folder: f) }; store.didWrite(touched: [board.id]) } catch { store.toast = .init(message: Self.words(error)) }
                    }
                }))
            } catch { store.toast = .init(message: Self.words(error)) }
        }
    }

    func takeOut() {
        guard let store, let card else { return }
        let id = card.row.id
        Task {
            await save()?.value
            do {
                let r = try await ask { b, f in try b.call("brainRemove", [("id", .string(id))], folder: f) }
                taken = (path: r["path"]?.string ?? card.row.path, text: r["text"]?.string ?? "")
                state = .gone
                asked += 1
                store.didWrite(touched: [card.row.path])
                store.toast = .init(message: "Took “\(card.row.title)” out of your Brain", action: .init(label: "Undo", testId: "card-undo", run: { [weak self] in self?.putBack() }))
            } catch { store.toast = .init(message: Self.words(error)) }
        }
    }

    var canPutBack: Bool { taken != nil || card != nil }
    /// Back as it was; one that went elsewhere while it was open is made again from what is shown, with what was typed since.
    func putBack() {
        guard let store else { return }
        Task {
            do {
                if let t = taken {
                    _ = try await ask { b, f in try b.call("brainRestore", [("path", .string(t.path)), ("text", .string(t.text))], folder: f) }
                } else if let again = parts(id: id) {
                    _ = try await ask { b, f in try b.call("cardNew", again, folder: f) }
                }
                edit = nil
                store.didWrite(touched: [card?.row.path ?? "brain"])
                await read()
            } catch { store.toast = .init(message: Self.words(error)) }
        }
    }

    func copy(then open: @escaping (String) -> Void) {
        guard let store, let again = parts(id: nil), let name = card?.row.title else { return }
        Task {
            await save()?.value
            if let id = await CardStore.shared.change([CardCommand("cardNew", again)], "Made a copy of “\(name)”", store).value?.first?["id"]?.string { open(id) }
        }
    }

    /// What makes this card again; without an id, a copy of it.
    private func parts(id: String?) -> [(String, JSONValue)]? {
        guard let card else { return nil }
        let n = card.row.note, title = (edit?.title ?? n.title)
        var a: [(String, JSONValue)] = [("title", .string(id == nil ? title + " (copy)" : title)), ("text", .string(CardPicture.join(card.picture, edit?.text ?? n.text))),
                                        ("topics", .array(n.topics.map { .string($0) })), ("tags", .array(card.row.tags.map { .string($0) })), ("props", .object(card.row.props.map { ($0.name, $0.value) }))]
        if let id { a.append(("id", .string(id))) }
        for (k, v) in [("url", n.url), ("source", n.source), ("mark", n.mark), ("where", n.place), ("by", n.by), ("pic", n.pic), ("sound", n.sound)] { if let v { a.append((k, .string(v))) } }
        if let p = n.page { a.append(("page", .number(Double(p)))) }
        if let t = n.at { a.append(("at", .number(t))) }
        if let l = n.length { a.append(("length", .number(l))) }
        return a
    }
}

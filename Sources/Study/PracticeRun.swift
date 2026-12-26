import SwiftUI
import NexusCore

/// A practice set on its way (backend banksets.rs, NexusCore PracticeSet): where you are in it, the letters picked, the marks given,
/// the time on each question, and where the answers are. One for each set for as long as the app runs, so a board opened full screen
/// (which takes the page's place on the iPad) comes back to the same question with the same letter picked.
@MainActor @Observable
final class PracticeRun {
    enum Found: Equatable {
        /// no markscheme for its paper
        case nowhere
        case here(PracticeSet.Answer)
        var answer: PracticeSet.Answer? { if case .here(let a) = self { return a } else { return nil } }
    }

    let workstreamId: String
    let id: String
    private(set) var now: PracticeSet?
    private(set) var failed: String?
    /// the question shown; nil: how it went
    private(set) var at: Int?
    /// the first question is ready to show
    private(set) var opened = false
    /// the letter picked, by question
    private(set) var choice: [Int: String] = [:]
    /// the marks given to a question's parts, before all of them are and they are saved
    private(set) var given: [Int: [String: Double]] = [:]
    /// the questions whose answer is showing
    private(set) var checking: Set<Int> = []
    /// the letter read off the markscheme was wrong: marked by hand
    private(set) var mine: Set<Int> = []
    /// where each answer is; none yet: still being looked for
    private(set) var found: [Int: Found] = [:]
    private(set) var secs: [Int: Double] = [:]
    /// its board, live in the page (iPad)
    var live = false
    /// goes up when a board was written on, so the pictures are drawn again
    private(set) var drawn = 0
    private(set) var saving = false

    @ObservationIgnored private var used: Double = 0
    @ObservationIgnored private var logged: Double = 0
    @ObservationIgnored private var front = false
    /// its board is open full screen: the time goes on
    @ObservationIgnored private var away = false
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var making: Task<Void, Never>?
    @ObservationIgnored private var unsaid = false

    private var lib: BankLibrary { .shared }

    private init(_ workstreamId: String, _ id: String) {
        self.workstreamId = workstreamId
        self.id = id
    }

    // MARK: which one

    private static var kept: [String: PracticeRun] = [:]
    /// a set made from another's result takes its place, also when the page is built again
    private static var next: [String: String] = [:]

    static func of(_ workstreamId: String, _ set: String) -> PracticeRun {
        var id = set
        while let n = next[workstreamId + "|" + id] { id = n }
        let key = workstreamId + "|" + id
        if let r = kept[key] { return r }
        let r = PracticeRun(workstreamId, id)
        kept[key] = r
        return r
    }

    /// The set `made` in this one's place.
    func replaced(by made: String) -> PracticeRun {
        Self.next[workstreamId + "|" + id] = made
        return Self.of(workstreamId, made)
    }

    /// A new set of these questions; its id, or nil (said in the bar) when none could be made.
    static func make(_ store: NexusStore, _ workstreamId: String, _ ask: PracticeSets.Ask, filter: BankFilter? = nil) async -> String? {
        var args = ask.args
        if let filter { args.append(("filter", .object(filter.json))) }
        do {
            let r = try await BankLibrary.shared.practice(store, workstreamId, "bankSetMake", args)
            return r["set"]?.string
        } catch {
            store.toast = .init(message: "\(error)".capitalizedFirst)
            return nil
        }
    }

    // MARK: opening

    /// Reads the set, and gives the papers without a board theirs: the first question's before it shows, the rest after, so a
    /// question never turns from a picture into a board under the pen.
    func open(_ store: NexusStore) async {
        if opened {
            BankClip.forget()
            BankClip.forgetPictures()
            await read(store)
            drawn += 1
            return
        }
        guard let s = await read(store) else { return }
        used = Double(s.used)
        logged = used
        let first: Int? = s.ended ? nil : min(max(0, s.at), max(0, s.items.count - 1))
        if let first, s.items.indices.contains(first) {
            let it = s.items[first]
            if it.board == nil, !it.gone, it.paper.lowercased().hasSuffix(".pdf"), it.from == nil {
                _ = await BankView.makeBoards([it.paper], store: store, workstreamId: workstreamId)
                await read(store)
            }
        }
        at = first
        opened = true
        look(store)
        boards(store)
    }

    @discardableResult
    private func read(_ store: NexusStore) async -> PracticeSet? {
        let args: [(String, JSONValue)] = [("id", .string(workstreamId)), ("set", .string(id))], folder = store.folder
        let got = await Task.detached(priority: .userInitiated) {
            Result { try SharedBackend.shared.call("bankSet", args, folder: folder) }
        }.value
        switch got {
        case .success(let v):
            let s = PracticeSet(v)
            now = s
            failed = nil
            return s
        case .failure(let e):
            if now == nil { failed = "\(e)" }
            return nil
        }
    }

    /// the boards of the papers that have none yet, the questions to come first
    private func boards(_ store: NexusStore) {
        guard making == nil, let s = now else { return }
        var bare: [String] = []
        let from = at ?? 0
        for it in s.items.filter({ $0.n >= from }) + s.items.filter({ $0.n < from })
            where it.board == nil && !it.gone && it.paper.lowercased().hasSuffix(".pdf") && !bare.contains(it.paper) { bare.append(it.paper) }
        guard !bare.isEmpty else { return }
        let papers = bare, ws = workstreamId
        making = Task { @MainActor [weak self] in
            for p in papers {
                guard !Task.isCancelled, await BankView.makeBoards([p], store: store, workstreamId: ws), let self else { break }
                await self.read(store)
            }
            self?.making = nil
        }
    }

    // MARK: the question

    var item: PracticeSet.Item? {
        guard let s = now, let at, s.items.indices.contains(at) else { return nil }
        return s.items[at]
    }
    var last: Bool { (at ?? 0) >= (now?.items.count ?? 0) - 1 }

    /// The marks of a question's parts: given now, else as they were saved.
    func marks(_ it: PracticeSet.Item) -> [String: Double] {
        if let g = given[it.n] { return g }
        guard it.marked else { return [:] }
        var out: [String: Double] = [:]
        for p in it.parts { if let g = p.got { out[p.q] = g } }
        return out
    }
    func isChecking(_ it: PracticeSet.Item) -> Bool { checking.contains(it.n) || it.marked }
    /// a multiple choice question's letter, when its markscheme says one and he hasn't said it is wrong
    func letter(_ it: PracticeSet.Item) -> String? { it.mcq && !mine.contains(it.n) ? found[it.n]?.answer?.letter : nil }
    /// the letter is still being looked for
    func finding(_ it: PracticeSet.Item) -> Bool { it.mcq && !mine.contains(it.n) && found[it.n] == nil }
    /// marked by its letter, with nothing to give by hand
    func byLetter(_ it: PracticeSet.Item) -> Bool { finding(it) || letter(it) != nil }
    func spent(_ it: PracticeSet.Item) -> Int { it.secs ?? Int(secs[it.n] ?? 0) }

    /// what the green button does now
    enum Main { case check, next, finish }
    func main(_ it: PracticeSet.Item) -> (does: Main, can: Bool) {
        if isChecking(it) { return (last ? .finish : .next, it.marked || it.gone) }
        if it.gone { return (last ? .finish : .next, true) }
        return (.check, !it.mcq || choice[it.n] != nil || (found[it.n] != nil && letter(it) == nil))
    }

    func press(_ store: NexusStore) {
        guard let it = item else { return }
        let m = main(it)
        guard m.can else { return }
        switch m.does {
        case .check:
            checking.insert(it.n)
            settle(store, it)
        case .next: go(it.n + 1, store)
        case .finish: Task { await finish(store) }
        }
    }

    func pick(_ letter: String, _ it: PracticeSet.Item) {
        guard !isChecking(it) else { return }
        choice[it.n] = letter
    }

    func markMyself(_ it: PracticeSet.Item) { mine.insert(it.n) }

    /// A letter is marked once its answer is known: at once, or a moment later when Check it was quicker than the markscheme.
    private func settle(_ store: NexusStore, _ it: PracticeSet.Item) {
        guard checking.contains(it.n), !it.marked, given[it.n] == nil, let right = letter(it), let mine = choice[it.n], let p = it.parts.first else { return }
        give(p.q, mine == right ? p.of : 0, it, store)
    }

    /// A part's marks; the question is saved when every part has them.
    func give(_ q: String, _ n: Double, _ it: PracticeSet.Item, _ store: NexusStore) {
        var g = marks(it)
        g[q] = n
        given[it.n] = g
        if it.parts.allSatisfy({ g[$0.q] != nil }) { save(g, it, store) }
    }

    func full(_ it: PracticeSet.Item, _ store: NexusStore) {
        var g: [String: Double] = [:]
        for p in it.parts { g[p.q] = p.of }
        given[it.n] = g
        save(g, it, store)
    }

    private func save(_ g: [String: Double], _ it: PracticeSet.Item, _ store: NexusStore) {
        guard !it.gone else { return }
        var scores: [JSONValue] = []
        for p in it.parts { scores.append(.object([("q", .string(p.q)), ("got", .number(g[p.q] ?? 0)), ("of", .number(p.of))])) }
        let took = spent(it)
        let args: [(String, JSONValue)] = [("set", .string(id)), ("n", .number(Double(it.n))), ("secs", took > 0 ? .number(Double(took)) : .null), ("scores", .array(scores))]
        saving = true
        Task { @MainActor in
            do {
                _ = try await lib.practice(store, workstreamId, "bankSetScore", args)
                unsaid = false
                await read(store)
            } catch {
                given[it.n] = nil
                store.toast = .init(message: "Couldn't save the marks: \(error)")
            }
            saving = false
        }
    }

    // MARK: moving

    func go(_ n: Int, _ store: NexusStore) {
        guard let s = now, s.items.indices.contains(n), n != at else { return }
        // the ink of the board just left shows in its picture
        if live {
            BankClip.forget()
            BankClip.forgetPictures()
        }
        // back from how it went: what was written since shows
        if at == nil { Task { await open(store) } }
        at = n
        keep(store)
        look(store)
    }

    /// Ends the set here and shows how it went.
    func finish(_ store: NexusStore) async {
        do {
            _ = try await lib.practice(store, workstreamId, "bankSetEnd", [("set", .string(id))])
            unsaid = false
        } catch {
            store.toast = .init(message: "\(error)".capitalizedFirst)
        }
        await read(store)
        live = false
        at = nil
        study(store)
    }

    private func keep(_ store: NexusStore) {
        guard let at else { return }
        unsaid = true
        let args: [(String, JSONValue)] = [("set", .string(id)), ("at", .number(Double(at))), ("used", .number(used.rounded()))]
        Task { @MainActor in _ = try? await lib.practice(store, workstreamId, "bankSetKeep", args, quiet: true) }
    }

    /// Where this question's answer is and the next one's, found while he works, and the next one's picture drawn.
    private func look(_ store: NexusStore) {
        guard let s = now, let at else { return }
        for n in [at, at + 1] where s.items.indices.contains(n) && found[n] == nil {
            let it = s.items[n]
            guard let first = it.parts.first else { found[n] = Found.nowhere; continue }
            let last = it.parts.count > 1 ? it.parts.last : nil
            Task { @MainActor in
                let a = await one(it.paper, first.q, store.folder)
                var b: JSONValue?
                if let last { b = await one(it.paper, last.q, store.folder) }
                found[n] = PracticeSet.Answer(first: a, last: b).map { Found.here($0) } ?? Found.nowhere
                if let it = now?.items.first(where: { $0.n == n }) { settle(store, it) }
            }
        }
        if s.items.indices.contains(at + 1) {
            let it = s.items[at + 1], root = store.folder
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(900))
                if it.strokes == 0, let from = it.from, let to = it.to { _ = await BankPart.draw(root: root, path: it.paper, from: from, to: to) }
            }
        }
    }

    private func one(_ paper: String, _ q: String, _ folder: URL) async -> JSONValue? {
        let args: [(String, JSONValue)] = [("id", .string(workstreamId)), ("paper", .string(paper)), ("q", .string(q))]
        return await Task.detached(priority: .utility) { try? SharedBackend.shared.call("bankQuestion", args, folder: folder) }.value
    }

    // MARK: the time

    /// The page came to the front, or left it. Its board open full screen counts as the page: the time goes on.
    func shown(_ on: Bool, _ store: NexusStore) {
        front = on
        away = !on && store.openBoard != nil
        if on || away {
            guard clock == nil else { return }
            clock = Task { @MainActor [weak self, weak store] in
                var last = Date()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard let self, let store else { return }
                    if self.away, store.openBoard == nil { self.away = false }
                    guard self.front || self.away else { self.stopped(store); return }
                    let now = Date()
                    // asleep in a pocket: a few seconds at most, not the hour
                    let d = min(5, now.timeIntervalSince(last))
                    last = now
                    if let it = self.item, !it.marked {
                        self.secs[it.n, default: 0] += d
                        self.used += d
                    }
                }
            }
        }
    }

    private func stopped(_ store: NexusStore) {
        clock = nil
        keep(store)
        study(store)
        if unsaid { unsaid = false; lib.practised(store, workstreamId) }
    }

    /// What was spent goes to Study time, once, as he leaves the questions.
    private func study(_ store: NexusStore) {
        guard let w = store.snapshot.workstreams[workstreamId], let s = now else { return }
        if TimeTracker.shared.studied(w, title: s.title, seconds: used - logged, store: store) { logged = used }
    }
}

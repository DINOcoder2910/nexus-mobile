import Foundation

/// A review session over one deck, a port of the laptop's app/studyreview.js (its startSession, nextCard, grade, undo): the due
/// cards first (most overdue first), then new ones up to a limit; a card graded Again, or coming back within 20 minutes, is asked
/// again before the end; Undo takes the last grade back. Pure: the clock is passed in, and each grade hands back the card's new
/// state for the caller to keep in its ReviewBook and write.
///
/// A class's session (Dec 31 2026, the laptop's Review with no deck) goes over every deck with cards due, both ways where a deck goes
/// both ways: `deck`, `dir`, `mode`, `show` and `states` are then the current card's. `current` and `queue` hold keys, not card ids
/// (two decks may use the same id, and a card can be due both ways); the card's own id is `card?.id`.
public struct StudySession: Sendable {
    public enum Mode: String, CaseIterable, Sendable {
        case flip, type, mcq
        public var label: String { self == .flip ? "Flip and grade" : self == .type ? "Type the answer" : "Multiple choice" }
        public var detail: String {
            switch self {
            case .flip: return "See it, recall it, show the answer, grade yourself."
            case .type: return "Checked for you: SO4 2-, SO4^2- and SO₄²⁻ all count."
            case .mcq: return "Pick one of four."
            }
        }
    }
    public enum Phase: Sendable { case ask, shown, end }

    /// A card coming back within this long is asked again in the same session.
    public static let soon: Int64 = 20 * FSRS.minute

    /// One deck in one direction, asked its own way.
    private struct Part: Sendable {
        let deck: StudyDeck
        let dir: StudyDeck.Direction
        var mode: Mode
        /// How the cards after this one are asked, when he changed it with the answer already showing.
        var nextMode: Mode?
        let show: StudyDeck.Show?
        let tag: String
        let ids: [String]
        var states: [String: SRSCard]
    }
    /// Never empty.
    private var parts: [Part]
    /// The part of the current card (at the end: of the card graded last).
    private var at = 0
    /// Every deck with cards due rather than one deck.
    public let wholeClass: Bool

    public var deck: StudyDeck { parts[at].deck }
    public var dir: StudyDeck.Direction { parts[at].dir }
    public var mode: Mode { parts[at].mode }
    /// What he last asked for: the mode, or the one waiting for the next card.
    public var chosenMode: Mode { parts[at].nextMode ?? mode }
    /// A flip deck: which side is shown first.
    public var show: StudyDeck.Show? { parts[at].show }
    public var tag: String { parts[at].tag }
    /// The schedule of this deck and direction as the session has it (the real one, or a scratch copy when practising).
    public var states: [String: SRSCard] { parts[at].states }
    /// Every card once, unscheduled: nothing is written.
    public let practise: Bool
    /// The weakest cards before a paper (unscheduled too).
    public let cram: Bool
    public let seed: String
    public let total: Int

    public private(set) var queue: [String]
    public private(set) var current: String?
    public private(set) var phase: Phase = .ask
    public private(set) var result: StudyDeck.Verdict?
    public private(set) var typed = ""
    public private(set) var picked: Int?
    public private(set) var choices: (options: [String], correct: Int)?
    public private(set) var done = 0
    public private(set) var right = 0
    private var reviewed = Set<String>()
    private var history: [Step] = []

    struct Step: Sendable { var key: String; var prev: SRSCard?; var queue: [String]; var done: Int; var right: Int; var reviewed: Set<String> }

    /// nil when there is nothing to review.
    public init?(deck: StudyDeck, dir: StudyDeck.Direction, mode: Mode, show: StudyDeck.Show = .es, tag: String = "", newLimit: Int,
                 practise: Bool = false, states: [String: SRSCard], now: Int64) {
        let dir: StudyDeck.Direction = deck.flip || !deck.reversible ? .forward : dir
        let tag = deck.flip ? tag : ""
        self.practise = practise
        self.cram = false
        wholeClass = false
        let ids = Self.cardIds(deck, tag: tag, dir: dir)
        let q = FSRS.sessionQueue(ids, states, now, newLimit: newLimit, all: practise)
        if q.isEmpty { return nil }
        queue = q
        total = q.count
        seed = String(now)
        parts = [Part(deck: deck, dir: dir, mode: deck.flip ? .flip : mode, show: deck.flip ? show : nil, tag: tag, ids: ids,
                      states: practise ? [:] : states)]
        nextCard(now)
    }

    /// A cram (the night before a paper, the laptop's Review `cram`): these cards in this order (the weakest first, from the
    /// backend's `studyStart {cram: true}`), unscheduled, so nothing is written. nil when none of them is in the deck.
    public init?(deck: StudyDeck, cram: [String], states: [String: SRSCard], now: Int64) {
        self.practise = true
        self.cram = true
        wholeClass = false
        let ids = Self.cardIds(deck, tag: "", dir: .forward)
        let have = Set(ids)
        let q = cram.filter { have.contains($0) }
        if q.isEmpty { return nil }
        queue = q
        total = q.count
        seed = String(now)
        parts = [Part(deck: deck, dir: .forward, mode: .flip, show: deck.flip ? .es : nil, tag: "", ids: ids, states: [:])]
        nextCard(now)
    }

    /// A deck of a class's session and how he has it asked.
    public struct Asked: Sendable {
        public var deck: StudyDeck
        public var mode: Mode
        public var show: StudyDeck.Show
        public init(_ deck: StudyDeck, mode: Mode, show: StudyDeck.Show = .es) { self.deck = deck; self.mode = mode; self.show = show }
    }

    /// Every card due in these decks, deck by deck in their order (forward, then reverse), each asked its deck's own way; no new
    /// cards. nil when nothing is due.
    public init?(dueIn decks: [Asked], book: ReviewBook, now: Int64) {
        var parts: [Part] = [], q: [String] = []
        for d in decks {
            for dir in Self.ways(d.deck) {
                let ids = Self.cardIds(d.deck, tag: "", dir: dir), states = book.states(d.deck.id, dir)
                let due = FSRS.sessionQueue(ids, states, now, newLimit: 0)
                if due.isEmpty { continue }
                q += due.map { Self.key(parts.count, $0) }
                parts.append(Part(deck: d.deck, dir: dir, mode: d.deck.flip ? .flip : d.mode, show: d.deck.flip ? d.show : nil, tag: "",
                                  ids: ids, states: states))
            }
        }
        if q.isEmpty { return nil }
        self.parts = parts
        practise = false
        cram = false
        wholeClass = true
        queue = q
        total = q.count
        seed = String(now)
        nextCard(now)
    }

    /// The ways a deck's cards are asked: both where it is reversible (a flip deck has one).
    public static func ways(_ deck: StudyDeck) -> [StudyDeck.Direction] { deck.reversible && !deck.flip ? [.forward, .reverse] : [.forward] }

    /// The cards of a deck due now, every way it is asked: what the laptop counts, and what a class's session brings.
    public static func due(_ deck: StudyDeck, _ book: ReviewBook, now: Int64) -> Int {
        ways(deck).reduce(0) { $0 + FSRS.counts(cardIds(deck, tag: "", dir: $1), book.states(deck.id, $1), now).due }
    }

    private static func key(_ part: Int, _ card: String) -> String { "\(part)/\(card)" }
    /// The part and the card's own id behind a key of `queue` (one deck's keys are the ids themselves).
    private func place(_ key: String) -> (part: Int, card: String) {
        guard wholeClass, let i = key.firstIndex(of: "/"), let n = Int(key[..<i]), parts.indices.contains(n) else { return (0, key) }
        return (n, String(key[key.index(after: i)...]))
    }

    /// The cards a session asks: every card, or a flip deck's cards with the tag.
    /// (a picture card is asked one way only: its picture)
    public static func cardIds(_ deck: StudyDeck, tag: String, dir: StudyDeck.Direction = .forward) -> [String] {
        deck.cards.filter { (tag.isEmpty || $0.tags.contains(tag)) && (dir == .forward || !$0.isPicture) }.map(\.id)
    }

    public var card: StudyDeck.Card? { current.flatMap { key in let id = place(key).card; return deck.cards.first { $0.id == id } } }
    /// How the current card is asked: a picture card is always turned over (its answer is on the picture).
    public var cardMode: Mode { card?.isPicture == true ? .flip : mode }

    /// The current card as asked: its prompt, answer and what else counts.
    public var side: StudyDeck.Side? {
        guard let c = card else { return nil }
        return show.map { StudyDeck.flipSide(c, $0, seed: seed) } ?? StudyDeck.side(c, dir)
    }

    /// The grade Enter takes: none for flip (you grade yourself), Good when right, Hard for capitals only, else Again.
    public var suggested: Int? {
        guard cardMode != .flip, phase == .shown else { return nil }
        return result == .right ? 3 : result == .case ? 2 : 1
    }

    public var canUndo: Bool { !history.isEmpty }

    /// What each grade would do now.
    public func preview(_ now: Int64) -> [FSRS.Preview] {
        FSRS.preview(current.flatMap { states[place($0).card] } ?? SRSCard(), now)
    }

    // MARK: answering

    /// Answer by turning over, typing or choosing from here on: this card at once while its answer is hidden, else from the next one.
    /// A flip deck is only turned over.
    public mutating func answer(by m: Mode) {
        guard !deck.flip else { return }
        parts[at].nextMode = m
        // (the same deck asked the other way takes it too: he chose it for the deck)
        for i in parts.indices where i != at && parts[i].deck.id == deck.id && !parts[i].deck.flip { parts[i].mode = m; parts[i].nextMode = nil }
        guard phase == .ask else { return }
        takeMode()
        choices = cardMode == .mcq ? card.map { deck.choices($0, dir, seed: seed + String(done)) } : nil
    }

    private mutating func takeMode() {
        if let m = parts[at].nextMode { parts[at].mode = m; parts[at].nextMode = nil }
    }

    /// Flip: show the answer.
    public mutating func reveal() { if phase == .ask, current != nil { phase = .shown } }

    /// Type the answer: check it and show the answer.
    public mutating func submit(_ text: String) {
        guard phase == .ask, let side else { return }
        typed = text
        result = StudyDeck.check(text, side.answer, accept: side.accept)
        phase = .shown
    }

    /// Multiple choice: pick option i.
    public mutating func pick(_ i: Int) {
        guard phase == .ask, let c = choices, i >= 0, i < c.options.count else { return }
        picked = i
        result = i == c.correct ? .right : .wrong
        phase = .shown
    }

    /// Grade the shown card (1 Again … 4 Easy); read `deck` and `dir` before, they go on to the next card. Returns the card and its new
    /// state to keep, or nil when practising (nothing is kept).
    @discardableResult
    public mutating func grade(_ g: Int, now: Int64) -> (card: String, state: SRSCard)? {
        guard phase == .shown, let cur = current else { return nil }
        let id = place(cur).card
        let prev = states[id]
        var next = FSRS.review(prev ?? SRSCard(), g, now)
        next.log = (prev?.log ?? []) + [.init(at: now, grade: min(4, max(1, g)), mode: cardMode.rawValue)]
        history.append(Step(key: cur, prev: prev, queue: queue, done: done, right: right, reviewed: reviewed))
        parts[at].states[id] = next
        if !reviewed.contains(cur) { reviewed.insert(cur); if g >= 3 { right += 1 } }
        done += 1
        if g == 1 || (!practise && next.due <= now + Self.soon) { if !queue.contains(cur) { queue.append(cur) } }
        nextCard(now)
        return practise ? nil : (id, next)
    }

    /// Takes the last grade back: that card is asked again (`deck` and `dir` are then its own). Returns the card and its state before
    /// (nil: it had none), or nil when there is nothing to undo or the session is practising.
    @discardableResult
    public mutating func undo() -> (card: String, state: SRSCard?)? {
        guard let last = history.popLast() else { return nil }
        let was = place(last.key)
        at = was.part
        parts[at].states[was.card] = last.prev
        takeMode()
        queue = last.queue; done = last.done; right = last.right; reviewed = last.reviewed
        current = last.key; phase = .ask; typed = ""; result = nil; picked = nil
        choices = cardMode == .mcq ? card.map { deck.choices($0, dir, seed: seed + String(done)) } : nil
        return practise ? nil : (was.card, last.prev)
    }

    private mutating func nextCard(_ now: Int64) {
        if queue.isEmpty && !practise {
            // learning cards that come back soon are asked again now (of the deck just graded, as on the laptop)
            if let back = FSRS.comingBack(parts[at].ids, states, now + Self.soon, []).first { queue.append(wholeClass ? Self.key(at, back) : back) }
        }
        current = queue.isEmpty ? nil : queue.removeFirst()
        if let current { at = place(current).part }
        takeMode()
        phase = current == nil ? .end : .ask
        typed = ""; result = nil; picked = nil
        choices = cardMode == .mcq ? card.map { deck.choices($0, dir, seed: seed + String(done)) } : nil
    }

    // MARK: what is left after it

    /// "Next card due in 3 days.", over every deck of the session.
    public func nextDue(_ now: Int64) -> String {
        let first = parts.compactMap { p in
            p.ids.compactMap { p.states[$0] }.filter { $0.state != .new && $0.due > now }.map(\.due).min()
        }.min()
        return first.map { "Next card due in \(FSRS.untilWords($0, now))." } ?? ""
    }

    /// Whether another round would bring cards: due ones, or new ones in a single deck.
    public func hasMore(_ now: Int64) -> Bool {
        parts.contains { p in
            let left = FSRS.counts(p.ids, p.states, now)
            return left.due > 0 || (!wholeClass && left.new > 0)
        }
    }

    // MARK: a deck's numbers

    /// A flip deck's new cards started today (the first grade of a card today makes it one of today's).
    public static func newToday(_ states: [String: SRSCard], now: Int64) -> Int {
        let today = Days.today(now: Date(timeIntervalSince1970: Double(now) / 1000))
        let start = ReviewBook.parseTime(today + "T00:00:00") ?? now
        return states.values.filter { s in s.log.first.map { $0.at >= start && $0.at <= now } ?? false }.count
    }

    /// "Next card due in 3 days." (or "" when no card is waiting).
    public static func nextDueText(_ states: [String: SRSCard], ids: [String], now: Int64) -> String {
        let keep = Set(ids)
        guard let first = states.filter({ keep.contains($0.key) && $0.value.state != .new && $0.value.due > now }).map(\.value.due).min() else { return "" }
        return "Next card due in \(FSRS.untilWords(first, now))."
    }
}

/// Where the decks are: each workstream with a `study/` folder, its decks (`study/decks/**/*.yaml`) and its review file.
public enum StudyFolder {
    public struct DeckFile: Identifiable, Sendable {
        /// From the data folder: "classes/chem-hl/study/decks/ions.yaml".
        public var path: String
        /// The file's name without .yaml (the deck's id when it has none).
        public var fileId: String
        public var deck: StudyDeck?
        public var error: String?
        public var problems: [String]
        public var id: String { path }
        /// The id review.yaml keys the deck by.
        public var deckId: String { deck?.id ?? fileId }

        public init(path: String, fileId: String, deck: StudyDeck?, error: String?, problems: [String]) {
            self.path = path; self.fileId = fileId; self.deck = deck; self.error = error; self.problems = problems
        }
    }

    public static func studyPath(_ w: Workstream) -> String { w.folder + "/study" }
    public static func reviewPath(_ w: Workstream) -> String { w.folder + "/study/review.yaml" }

    /// The workstreams that have a study folder, in sidebar order.
    public static func workstreams(_ root: URL, _ snapshot: Snapshot) -> [Workstream] {
        var isDir: ObjCBool = false
        return snapshot.groups.flatMap { snapshot.workstreams(in: $0) }.filter { w in
            FileManager.default.fileExists(atPath: root.appendingPathComponent(studyPath(w)).path, isDirectory: &isDir) && isDir.boolValue
        }
    }

    /// A workstream's deck files, sorted as the laptop sorts them (conflict copies left out: they are not data).
    public static func deckPaths(_ root: URL, _ w: Workstream) -> [String] {
        let base = studyPath(w) + "/decks"
        let out: [String] = FolderScan.paths(root.path + "/" + base).compactMap { rel in
            let ext = (rel as NSString).pathExtension.lowercased()
            guard ext == "yaml" || ext == "yml" else { return nil }
            let path = base + "/" + rel
            return SyncPaths.isConflictCopy(path) || SyncPaths.isIgnored(path) ? nil : path
        }
        return out.sorted(by: jsLess)
    }

    /// Reads and parses one deck file.
    public static func readDeck(_ root: URL, _ path: String, read: (URL) throws -> String) -> DeckFile {
        let name = (path as NSString).lastPathComponent
        let fileId = name.replacingOccurrences(of: #"\.ya?ml$"#, with: "", options: [.regularExpression, .caseInsensitive])
        guard let text = try? read(root.appendingPathComponent(path)) else {
            return DeckFile(path: path, fileId: fileId, deck: nil, error: "could not be read", problems: [])
        }
        let p = StudyDeck.parse(text, fileId: fileId)
        return DeckFile(path: path, fileId: fileId, deck: p.deck, error: p.error, problems: p.problems)
    }

    /// The hub's conflict copies of a workstream's review file, to fold in.
    public static func reviewConflictCopies(_ root: URL, _ w: Workstream) -> [String] {
        let dir = studyPath(w)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(dir).path)) ?? []
        return names.filter(ReviewBook.isConflictCopy).sorted(by: jsLess).map { dir + "/" + $0 }
    }
}

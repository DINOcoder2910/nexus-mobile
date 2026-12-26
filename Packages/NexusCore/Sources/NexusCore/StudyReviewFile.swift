import Foundation
import NexusRust

/// A workstream's `study/review.yaml`: the FSRS schedule of every card, per deck and direction (nexus docs/data-format.md "Study").
/// Read, held and written by the shared Rust core (nexus core/src/study/deck.rs, the laptop's own), so its bytes are the laptop's: one
/// flow line per card, times in UTC to the minute, the last 40 grades. The laptop, the iPad and the iPhone all write it, and the hub
/// merges it line by line, so before a write the app merges what is on disk with what it holds, card by card (`reconcile`): the newer
/// review of a card wins and no device's grades are written over. A conflict copy the hub made (`review (conflict iPad 2026-11-12
/// 0815).yaml`) is folded in the same way (`merged`). Those two are the iPad's own: the laptop writes one card at a time.
public struct ReviewBook: Equatable, Sendable {
    /// The file in the core. Shared by copies of this book until one of them changes (copy on write).
    private var core: StudyReviewCore
    private var seen = Seen()

    public init() { core = StudyReviewCore() }
    private init(core: StudyReviewCore) { self.core = core }

    /// The schedules already fetched from the core, by deck and direction: a screen asks for a deck's at every draw.
    private final class Seen: @unchecked Sendable {
        private let lock = NSLock()
        private var kept: [String: [String: SRSCard]] = [:]
        init(_ kept: [String: [String: SRSCard]] = [:]) { self.kept = kept }
        func states(_ key: String, _ fetch: () -> [String: SRSCard]) -> [String: SRSCard] {
            lock.lock(); defer { lock.unlock() }
            if let k = kept[key] { return k }
            let made = fetch()
            kept[key] = made
            return made
        }
        func put(_ key: String, _ card: String, _ state: SRSCard?) {
            lock.lock(); defer { lock.unlock() }
            kept[key]?[card] = state
        }
        func copy() -> Seen { lock.lock(); defer { lock.unlock() }; return Seen(kept) }
    }
    private static func key(_ deck: String, _ dir: StudyDeck.Direction) -> String { dir.rawValue + "|" + deck }

    public static func == (a: ReviewBook, b: ReviewBook) -> Bool { a.core === b.core || a.core.same(other: b.core) }

    /// The decks with a schedule, and a deck's cards, in the order the file has them (new ones last).
    public var deckIds: [String] { core.decks() }
    public func cardIds(_ deck: String, _ dir: StudyDeck.Direction) -> [String] { core.cards(deck: deck, reverse: dir.back).map(\.id) }

    public func states(_ deck: String, _ dir: StudyDeck.Direction) -> [String: SRSCard] {
        seen.states(Self.key(deck, dir)) {
            Dictionary(core.cards(deck: deck, reverse: dir.back).map { ($0.id, SRSCard($0.card)) }, uniquingKeysWith: { $1 })
        }
    }

    public subscript(_ deck: String, _ dir: StudyDeck.Direction, _ card: String) -> SRSCard? {
        get { core.card(deck: deck, reverse: dir.back, card: card).map { SRSCard($0) } }
        set {
            if !isKnownUniquelyReferenced(&core) { core = core.copy() }
            if !isKnownUniquelyReferenced(&seen) { seen = seen.copy() }
            core.set(deck: deck, reverse: dir.back, card: card, state: newValue?.core)
            seen.put(Self.key(deck, dir), card, newValue)
        }
    }

    // MARK: reading and writing

    public enum ParseError: Error, Equatable { case yaml(String) }

    public static func parse(_ text: String) -> Result<ReviewBook, ParseError> {
        RustCore.useZone(FSRS.timeZone)
        let r = studyReviewRead(text: text)
        guard let f = r.file else { return .failure(.yaml(r.error ?? "study/review.yaml does not parse")) }
        return .success(ReviewBook(core: f))
    }

    /// The file, one flow line per card, so a diff (and the hub's merge) shows which cards a session touched.
    public func serialize() -> String { core.text() }

    /// The ISO forms Date.parse takes: a date alone is UTC midnight, a date and time with no zone is local time.
    public static func parseTime(_ s: String) -> Int64? { RustCore.useZone(FSRS.timeZone); return studyTime(text: s) }

    static let logMax = 40

    // MARK: two devices' grades

    /// Both books card by card: a card in one only is kept; a card in both takes the one reviewed last (the more reviews if at the same
    /// minute, else this book's), with both logs. Card order: this book's, then the other's new ones.
    public func merged(with other: ReviewBook) -> ReviewBook {
        var out = self
        for id in other.deckIds {
            for dir in StudyDeck.Direction.allCases {
                let all = other.states(id, dir), held = states(id, dir)
                for cid in other.cardIds(id, dir) {
                    guard let theirs = all[cid] else { continue }
                    guard let mine = held[cid] else { out[id, dir, cid] = theirs; continue }
                    if mine == theirs { continue }
                    var win = theirs.last > mine.last || (theirs.last == mine.last && theirs.reps > mine.reps) ? theirs : mine
                    win.log = Self.mergeLogs(mine.log, theirs.log)
                    out[id, dir, cid] = win
                }
            }
        }
        return out
    }

    static func mergeLogs(_ a: [SRSCard.LogEntry], _ b: [SRSCard.LogEntry]) -> [SRSCard.LogEntry] {
        var seen = Set<String>(), all: [SRSCard.LogEntry] = []
        for e in a + b where seen.insert("\(e.at / 60_000)|\(e.grade)|\(e.mode)").inserted { all.append(e) }
        return Array(all.enumerated().sorted { $0.element.at != $1.element.at ? $0.element.at < $1.element.at : $0.offset < $1.offset }.map(\.element).suffix(logMax))
    }

    public struct Reconciled: Equatable, Sendable {
        /// What to hold from now on (and write).
        public var book: ReviewBook
        /// The file's new text.
        public var text: String
        /// The file on disk was damaged since this app read it: keep it aside first (review.broken-<day>-<n>.yaml), then write the good
        /// one this app holds.
        public var keepBrokenAside: Bool
        /// Nothing may be written, and why: the file did not read when the app opened it either, so what the app holds is not his
        /// progress, and writing it would start every deck again (the laptop refuses the same grade: study.rs write_review).
        public var refused: String?
    }

    /// Before a write: `mine` is what the app holds, `disk` the file now (nil: none), `lastWritten` the text this app last read or wrote.
    /// When the file is still what this app last saw, `mine` is written as it is (so an undone grade stays undone); when another
    /// device changed it meanwhile, the two are merged card by card. `neverRead`: the file did not parse when the app read it.
    public static func reconcile(mine: ReviewBook, disk: String?, lastWritten: String?, neverRead: Bool = false) -> Reconciled {
        if neverRead, let disk, case .failure(.yaml(let why)) = parse(disk) {
            let at = why.range(of: #"line [0-9]+"#, options: .regularExpression).map { " at " + why[$0] } ?? ""
            return Reconciled(book: mine, text: disk, keepBrokenAside: false,
                              refused: "study/review.yaml has a mistake\(at), so this grade was not saved; no progress was lost. Fix the file to go on (on the laptop, Study can put back the last good copy).")
        }
        guard let disk, disk != lastWritten else { return Reconciled(book: mine, text: mine.serialize(), keepBrokenAside: false) }
        switch parse(disk) {
        case .success(let theirs):
            let book = mine.merged(with: theirs)
            return Reconciled(book: book, text: book.serialize(), keepBrokenAside: false)
        case .failure:
            return Reconciled(book: mine, text: mine.serialize(), keepBrokenAside: true)
        }
    }

    /// A copy of review.yaml the hub kept when two devices' changes touched the same lines.
    public static func isConflictCopy(_ name: String) -> Bool {
        name.hasPrefix("review (conflict ") && name.lowercased().hasSuffix(".yaml") && SyncPaths.isConflictCopy(name)
    }
}

import SwiftUI
import NexusCore

/// One deck as it stands now, the way he reviews it: what is due, how many new ones come with it, and how well it is known.
struct DeckNow {
    let deck: StudyDeck
    let prefs: DeckPrefs
    let now: Int64
    let dir: StudyDeck.Direction
    let ids: [String]
    let states: [String: SRSCard]
    let counts: FSRS.Counts
    let split: CardStand.Split
    /// a flip deck: new cards begun today (its limit is a day's)
    let startedToday: Int
    /// the new cards a review may begin
    let newLimit: Int

    /// what Review brings
    var n: Int { counts.due + min(counts.new, newLimit) }

    init(_ study: StudyLibrary.Study, _ deck: StudyDeck, _ prefs: DeckPrefs, now: Int64) {
        let dir: StudyDeck.Direction = deck.flip || !deck.reversible ? .forward : prefs.dir
        let ids = StudySession.cardIds(deck, tag: deck.flip ? prefs.tag : "", dir: dir)
        let states = study.book.states(deck.id, dir)
        let started = deck.flip ? StudySession.newToday(states, now: now) : 0
        self.deck = deck
        self.prefs = prefs
        self.now = now
        self.dir = dir
        self.ids = ids
        self.states = states
        counts = FSRS.counts(ids, states, now)
        split = CardStand.split(ids, states)
        startedToday = started
        newLimit = deck.flip ? max(0, prefs.perDay - started) : prefs.newLimit
    }

    func session(practise: Bool) -> StudySession? {
        StudySession(deck: deck, dir: prefs.dir, mode: prefs.sessionMode, show: prefs.showFirst, tag: prefs.tag, newLimit: newLimit,
                     practise: practise, states: states, now: now)
    }

    /// when a card comes back: "today", "in 5 days", "new"
    func comesBack(_ card: String) -> String {
        guard let s = states[card], s.state != .new else { return "new" }
        return s.due <= now ? "today" : "in " + FSRS.untilWords(s.due, now)
    }
}

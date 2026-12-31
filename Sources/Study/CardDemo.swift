import Foundation
import NexusCore

/// `-NexusTestDecks`: Chemistry's sample data with a second deck in two groups, known to every step, and a deck that can't be read
/// (UITests/FlashcardsLayoutTests and its iPhone twin). Never written into anything but a UI test's sample folder.
@MainActor
enum CardDemo {
    static func write(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let study = "classes/chemistry-hl/study"
        try? FolderAccess.write(store.folder.appendingPathComponent(study + "/decks/rates.yaml"), deck)
        try? FolderAccess.write(store.folder.appendingPathComponent(study + "/decks/broken.yaml"), "id: broken\ncards: [\n")
        try? FolderAccess.write(store.folder.appendingPathComponent(study + "/review.yaml"), book(StudyLibrary.now).serialize())
        store.didWrite(touched: [study + "/decks/rates.yaml", study + "/decks/broken.yaml", study + "/review.yaml"])
    }

    /// Three due, three coming back, two new.
    private static func book(_ now: Int64) -> ReviewBook {
        let day: Int64 = 86_400_000
        let states: [(id: String, holds: Double, inDays: Int64, lapses: Int)] = [
            ("rise", 5, -1, 1), ("catalyst", 12, -1, 0), ("units", 1, -1, 2), ("slowest", 30, 9, 0), ("moves", 10, 5, 0), ("large", 40, 12, 0)
        ]
        var out = ReviewBook()
        for x in states {
            let last = now - 4 * day
            var c = SRSCard(state: x.id == "units" ? .relearning : .review, due: now + x.inDays * day, s: x.holds, d: 5, reps: 4, lapses: x.lapses, last: last)
            c.log = [SRSCard.LogEntry(at: last, grade: 3, mode: "flip")]
            out["rates", .forward, x.id] = c
        }
        // `-NexusTestDueTwice`: two cards of the sample deck are due as well, so a class's review goes over two decks
        if ProcessInfo.processInfo.arguments.contains("-NexusTestDueTwice") {
            for (i, id) in ["hx", "carb"].enumerated() {
                var c = SRSCard(state: .review, due: now - Int64(3 - i) * day, s: 6, d: 5, reps: 3, lapses: 0, last: now - 8 * day)
                c.log = [SRSCard.LogEntry(at: now - 8 * day, grade: 3, mode: "flip")]
                out["acids", .forward, id] = c
            }
        }
        return out
    }

    private static let deck = """
    id: rates
    title: Rates and equilibrium
    description: What the examiners ask on kinetics.
    reversible: false
    groups:
    - {id: r, title: Rates}
    - {id: e, title: Equilibrium}
    sources:
    - {title: IB Chemistry guide}
    cards:
    - {id: rise, group: r, front: 'Why does a small rise in temperature speed a reaction up so much?', back: Far more particles have at least the activation energy, note: Say the curve shifts right and flattens.}
    - {id: catalyst, group: r, front: 'What does a catalyst change?', back: The path. A new one with a lower activation energy}
    - {id: units, group: r, front: 'Units of k for a second order reaction?', back: dm³ mol⁻¹ s⁻¹}
    - {id: slowest, group: r, front: 'What is the rate-determining step?', back: The slowest step of the mechanism}
    - {id: moves, group: e, front: 'What moves K?', back: Only temperature}
    - {id: large, group: e, front: 'What does a large K say?', back: Products are favoured at equilibrium}
    - {id: q, group: e, front: 'Q is smaller than K: which way?', back: 'Forward, until Q equals K'}
    - {id: sooner, group: e, front: 'Does a catalyst move the equilibrium?', back: No. It only gets there sooner}

    """
}

import SwiftUI
import NexusCore

/// What the library's table shows of one place, kept until the library changes; a long one is worked out off the main thread.
@MainActor @Observable
final class CardLibraryRows {
    struct Made {
        let place: CardsPlace, turn: Int
        let rows: [LibraryCard]
        let columns: [DataColumn<LibraryCard>]
        /// how many cards each tag has, by its name in small letters
        let counts: [String: Int]
        let bare: Int
        func count(_ tag: String) -> Int { counts[tag.lowercased()] ?? 0 }
    }
    private struct Job: @unchecked Sendable { let lib: CardLibrary, place: CardsPlace, turn: Int }
    private struct Done: @unchecked Sendable { let made: Made }

    private var ticks = 0
    @ObservationIgnored private var made: Made?
    @ObservationIgnored private var asked: (place: CardsPlace, turn: Int)?
    @ObservationIgnored private var work: Task<Void, Never>?

    /// nil while a long library's first answer is worked out; the one before stays while the next comes.
    func of(_ lib: CardLibrary, _ place: CardsPlace, turn: Int) -> Made? {
        _ = ticks
        let same = made?.place == place ? made : nil
        if let asked, asked.place == place, asked.turn == turn { return same }
        asked = (place, turn)
        work?.cancel()
        let job = Job(lib: lib, place: place, turn: turn)
        if lib.cards.count < 500 {
            made = Self.make(job)
            return made
        }
        work = Task { [weak self] in
            let done = await Task.detached(priority: .userInitiated) { Done(made: Self.make(job)) }.value
            guard !Task.isCancelled, let self else { return }
            self.made = done.made
            self.ticks += 1
        }
        return same
    }

    nonisolated private static func make(_ job: Job) -> Made {
        let lib = job.lib, tag = job.place.tag.flatMap(lib.tag)
        let rows = lib.cards.filter(job.place.holds)
        let titles = Dictionary(lib.cards.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        var counts: [String: Int] = [:], bare = 0
        for c in lib.cards {
            if c.tags.isEmpty { bare += 1 }
            for t in c.tags { counts[t.lowercased(), default: 0] += 1 }
        }
        let columns = CardLibraryColumns.columns(cards: rows, tags: lib.tags, tag: tag, titles: { titles[$0] ?? "A card that is gone" }, full: lib.full)
        return Made(place: job.place, turn: job.turn, rows: rows, columns: columns, counts: counts, bare: bare)
    }
}

/// How a cell of the library looks where it is more than words: tags and choices in their own colours. nil: its words do.
enum CardCell {
    @MainActor static func chips(_ card: LibraryCard, _ column: String, tag: CardTag?, tags: [CardTag]) -> [(name: String, color: String)]? {
        if column == "tags" { return card.tags.map { n in (n, tags.first { CardLibrary.same($0.name, n) }?.color ?? "grey") } }
        guard let p = CardLibraryColumns.prop(column, of: tag), p.kind.hasChoices else { return nil }
        let v = card.value(p.name)
        if CardLibraryColumns.fitted(p.kind, v).words != nil { return nil }
        return CardLibraryColumns.asList(v).map { n in (n, p.options.first { $0.name == n }?.color ?? "grey") }
    }
    @MainActor static func view(_ chips: [(name: String, color: String)]) -> AnyView {
        AnyView(HStack(spacing: 4) { ForEach(chips, id: \.name) { CardTagChip(name: $0.name, color: $0.color).fixedSize() } })
    }
}

/// A card in the list: its title, its tags (or what its tag's properties hold), and a line of its words.
struct CardLibraryRow: View {
    let card: LibraryCard
    let tag: CardTag?
    let tags: [CardTag]
    /// the columns the view shows, in their order
    let cols: [DataColumn<LibraryCard>]
    /// nil: nothing is being picked
    var picked: Bool?
    let press: () -> Void

    var body: some View {
        // (a link by its words, and no marks of bold or maths)
        let words = CardNames.firstLines(card.excerpt, title: card.title, most: 2).joined(separator: " ")
            .replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression).filter { !"*_`$".contains($0) }
        let chips = chips, facts = facts
        Button(action: press) {
            HStack(alignment: .top, spacing: 12) {
                if let picked { CardPickMark(on: picked).padding(.top, 2) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(card.title.isEmpty ? "Untitled" : card.title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                    if !chips.isEmpty || !facts.isEmpty {
                        FlowRow {
                            ForEach(Array(chips.enumerated()), id: \.offset) { _, c in CardTagChip(name: c.name, color: c.color).padding(.trailing, 6).padding(.vertical, 2) }
                            ForEach(facts, id: \.self) { f in Text(f).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).padding(.trailing, 10).padding(.vertical, 6) }
                        }
                    }
                    if !words.isEmpty { Text(words).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked == true ? .isSelected : [])
        .accessibilityIdentifier("cards-row-\(card.id)")
    }

    private var chips: [(name: String, color: String)] {
        guard tag != nil else { return CardCell.chips(card, "tags", tag: nil, tags: tags) ?? [] }
        return cols.flatMap { CardCell.chips(card, $0.id, tag: tag, tags: tags) ?? [] }
    }
    private var facts: [String] {
        let say = TableDay.words(today: Days.today())
        guard let tag else {
            let day = String(card.added.prefix(10))
            return Array(card.topics.prefix(2)) + (day.isEmpty ? [] : [say(day)])
        }
        var out: [String] = []
        for c in cols {
            guard let p = CardLibraryColumns.prop(c.id, of: tag), out.count < 3 else { continue }
            let v = card.value(p.name), odd = CardLibraryColumns.fitted(p.kind, v).words
            let w = odd ?? (p.kind == .date ? v?.string.map(say) ?? "" : p.kind == .card ? CardLibraryColumns.asList(v).map(CardValueWords.card).joined(separator: ", ") : CardLibraryColumns.asWords(v))
            if w.isEmpty || (p.kind.hasChoices && odd == nil) { continue }
            if p.kind == .yesno, odd == nil { if v?.bool == true { out.append(p.name) }; continue }
            out.append(p.kind == .number ? "\(p.name) \(w)" : p.kind == .link ? w.replacingOccurrences(of: #"^https?://(www\.)?"#, with: "", options: .regularExpression) : w)
        }
        return out
    }
}

/// The ring of a card while several are picked.
struct CardPickMark: View {
    let on: Bool
    var body: some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 20)).foregroundStyle(on ? Theme.accent : Kit.faint)
    }
}

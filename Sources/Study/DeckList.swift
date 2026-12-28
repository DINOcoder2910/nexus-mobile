import SwiftUI
import NexusCore

/// A class's decks, each with what is due and how it is known, and the next two weeks under them: Flashcards' left column, and the
/// sheet behind the page's title where that has no room.
struct DeckList: View {
    @Environment(\.space) private var space
    let study: StudyLibrary.Study
    let picked: String
    let now: Int64
    let pick: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                head
                ForEach(study.decks) { f in
                    DeckListRow(study: study, file: f, on: f.path == picked, now: now) { pick(f.path) }
                }
                if decks.contains(where: { !$0.cards.isEmpty }) {
                    NextDays(days: CardStand.ahead(decks, study.book, days: 14, now: now), now: now)
                        .padding(.horizontal, 10)
                        .padding(.top, space.partGap + 6)
                }
            }
            .padding(.horizontal, space.colPad - 10)
            .padding(.top, 10)
            .padding(.bottom, space.partGap)
        }
        .accessibilityIdentifier("deck-list")
    }

    private var decks: [StudyDeck] { study.decks.compactMap(\.deck) }

    private var head: some View {
        let due = study.decks.reduce(0) { $0 + (StudyLibrary.shared.counts(study, $1, now: now)?.due ?? 0) }
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(study.workstream.name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
            Text(due > 0 ? "\(due) due" : "nothing due").font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit()
        }
        .padding(.horizontal, 10)
        .frame(minHeight: space.row - 8)
    }
}

private struct DeckListRow: View {
    @Environment(\.space) private var space
    let study: StudyLibrary.Study
    let file: StudyFolder.DeckFile
    let on: Bool
    let now: Int64
    let press: () -> Void

    var body: some View {
        Button(action: press) {
            label
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: space.row2, alignment: .leading)
                .background(on ? Kit.hover : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("deck-pick-" + file.deckId)
    }

    @ViewBuilder private var label: some View {
        if let deck = file.deck {
            let at = DeckNow(study, deck, DeckPrefs.of(study.id, deck.id), now: now)
            VStack(alignment: .leading, spacing: 8) {
                line(deck.title) {
                    if at.counts.due > 0 {
                        Text("\(at.counts.due) due").foregroundStyle(Theme.accent)
                    } else {
                        Text(deck.cards.count == 1 ? "1 card" : "\(deck.cards.count) cards").foregroundStyle(Kit.muted)
                    }
                }
                KnownBar(split: at.split)
            }
        } else {
            line(file.fileId) { Text("Could not be read").foregroundStyle(Theme.soon) }
        }
    }

    private func line(_ title: String, @ViewBuilder _ says: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.nx(.subheadline, on ? .semibold : .medium)).foregroundStyle(Kit.ink)
                .lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            says().font(.nx(.footnote)).monospacedDigit().lineLimit(1).fixedSize()
        }
    }
}

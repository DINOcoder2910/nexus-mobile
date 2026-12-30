import SwiftUI
import NexusCore

/// The picked deck's cards by group: what is asked, the answer and its note, how well it is held and when it comes back.
struct DeckCards: View {
    @Environment(\.space) private var space
    let at: DeckNow
    /// nil: this deck takes no new card here
    let add: (() -> Void)?

    // (kept here, so typing draws only the cards again)
    @State private var find = ""
    /// the iPhone's Find stands over the cards
    @State private var finding = false
    @Environment(\.horizontalSizeClass) private var across
    /// the iPhone's own way: the deck's name and Find in the bar, how many cards as one line, and its parts as folds
    private var phone: Bool { Device.isPhone && across == .compact }
    @State private var width: CGFloat = 0

    private var wide: Bool { width >= 540 }

    var body: some View {
        let groups = groups
        VStack(spacing: 0) {
            if phone && finding { PhoneFindField(prompt: "Find a card", id: "deck-find", open: $finding, text: $find) }
            list(groups)
        }
        .toolbar {
            if phone && at.deck.cards.count > 5 {
                ToolbarItem(placement: .topBarTrailing) { PhoneFindButton(name: "Find a card", id: "deck-find-open", open: $finding, text: $find) }
            }
        }
    }

    private func list(_ groups: [Group]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if phone { phoneTop } else { head.padding(.bottom, 8) }
                if groups.isEmpty {
                    Text(at.deck.cards.isEmpty ? "No cards in it yet." : "No card in \(at.deck.title) says \u{201C}\(words)\u{201D}.")
                        .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                        .padding(.top, 8)
                        .accessibilityIdentifier("deck-find-none")
                } else if wide {
                    names
                }
                ForEach(groups) { g in
                    if phone && !g.title.isEmpty {
                        PhoneFold(g.title, page: "deck", id: g.title.lowercased().replacingOccurrences(of: " ", with: "-"), count: "\(g.cards.count)",
                                  held: words.isEmpty ? nil : .constant(true)) { rows(g.cards) }
                    } else if !g.title.isEmpty {
                        Text(g.title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                            .padding(.top, space.partGap - 4).padding(.bottom, 4)
                            .accessibilityAddTraits(.isHeader)
                    }
                    if !phone || g.title.isEmpty { rows(g.cards) }
                }
            }
            .padding(.horizontal, phone ? phoneEdge : space.colPad)
            .padding(.top, phone ? 0 : 10)
            // (the iPad's feedback button floats at the foot)
            .padding(.bottom, Device.isPhone ? space.partGap : 64)
        }
        .scrollDismissesKeyboard(.immediately)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityIdentifier("deck-cards")
    }

    private func rows(_ cards: [StudyDeck.Card]) -> some View {
        ForEach(cards) { card in
            DeckCardRow(card: card, steps: CardStand.steps(at.states[card.id]), back: at.comesBack(card.id), wide: wide)
            Kit.line.frame(height: 1)
        }
    }

    // MARK: the head

    private var phoneTop: some View {
        PhoneNote {
            Text(at.deck.cards.count == 1 ? "1 card" : "\(at.deck.cards.count) cards").foregroundStyle(Kit.muted)
        } acts: {
            if let add { PhoneNoteButton(title: "Add a card", id: "deck-add", press: add) }
        }
        .padding(.horizontal, -phoneEdge)
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(at.deck.title).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("deck-title")
                Text(at.deck.cards.count == 1 ? "1 card" : "\(at.deck.cards.count) cards")
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit().fixedSize()
                Spacer(minLength: 8)
                if wide { box.frame(width: 190) }
                if let add {
                    Button(action: add) { Label("Add a card", systemImage: "plus").frame(minHeight: space.tap - 14) }
                        .softButton().fixedSize()
                        .accessibilityIdentifier("deck-add")
                }
            }
            .frame(minHeight: space.row - 8)
            if !wide && at.deck.cards.count > 5 { box }
        }
    }

    private var box: some View {
        TextField("Find a card", text: $find)
            .textFieldStyle(.kit)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .submitLabel(.done)
            .accessibilityIdentifier("deck-find")
    }

    private var names: some View {
        HStack(spacing: 14) {
            Text("What is asked").frame(maxWidth: .infinity, alignment: .leading)
            Text("The answer").frame(maxWidth: .infinity, alignment: .leading)
            Text("How well").frame(width: DeckCardRow.stepsWidth, alignment: .leading)
            Text("Comes back").frame(width: DeckCardRow.backWidth, alignment: .trailing)
        }
        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
        .padding(.top, 6)
        .accessibilityHidden(true)
    }

    // MARK: which cards

    private struct Group: Identifiable { let id: Int; let title: String; let cards: [StudyDeck.Card] }

    private var words: String { find.trimmingCharacters(in: .whitespaces) }

    private var groups: [Group] {
        let q = words
        return at.deck.sections().enumerated().compactMap { i, s in
            let cards = q.isEmpty ? s.cards : s.cards.filter { Self.has($0, q) }
            return cards.isEmpty ? nil : Group(id: i, title: s.title, cards: cards)
        }
    }

    private static func has(_ c: StudyDeck.Card, _ q: String) -> Bool {
        let all: [String] = [c.front, c.back, c.note, c.example] + c.covers
        return all.contains { $0.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}

private struct DeckCardRow: View {
    static let stepsWidth: CGFloat = 66
    static let backWidth: CGFloat = 82

    @Environment(\.space) private var space
    let card: StudyDeck.Card
    let steps: Int
    let back: String
    let wide: Bool

    var body: some View {
        row
            .font(.nx(.subheadline))
            .padding(.vertical, 9)
            .frame(minHeight: space.row)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("deck-card-" + card.id)
    }

    @ViewBuilder private var row: some View {
        if wide {
            HStack(spacing: 14) {
                asked.frame(maxWidth: .infinity, alignment: .leading)
                answer.frame(maxWidth: .infinity, alignment: .leading)
                KnownSteps(n: steps).frame(width: Self.stepsWidth, alignment: .leading)
                when.frame(width: Self.backWidth, alignment: .trailing)
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) { asked; answer }
                    .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 8) { when; KnownSteps(n: steps) }
            }
        }
    }

    private var asked: some View { Text(written: card.front, links: false).foregroundStyle(Kit.ink) }

    private var answer: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(written: card.back, links: false).foregroundStyle(Kit.muted)
            if !card.note.isEmpty {
                Text(written: card.note, links: false).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            } else if !card.covers.isEmpty {
                Text(card.covers.joined(separator: ", ")).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
    }

    private var when: some View {
        Text(back).font(.nx(.footnote)).monospacedDigit().lineLimit(1)
            .foregroundStyle(back == "today" ? Kit.ink : Kit.muted)
    }
}

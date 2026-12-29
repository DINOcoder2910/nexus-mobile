import SwiftUI
import NexusCore

/// What Flashcards says about the picked deck: how it is known, Review and Practise all, how he reviews it, and what else to get from
/// it. The right column, and the sheet behind "This deck" where that has no room (Review is then in the page's bar or at its foot).
struct DeckAbout: View {
    @Environment(\.space) private var space
    let at: DeckNow
    @Binding var prefs: DeckPrefs
    let canWrite: Bool
    let inSheet: Bool
    let does: DeckDoes

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap + 4) {
                facts
                CardPart(name: "How you review it") { DeckHow(at: at, prefs: $prefs) }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("deck-setup")
                more
            }
            .padding(.horizontal, space.colPad)
            .padding(.top, 18)
            .padding(.bottom, Device.isPhone ? space.partGap : 64)
        }
        .accessibilityIdentifier("deck-about")
    }

    // MARK: the deck

    private var facts: some View {
        CardPart(name: at.deck.title) {
            if !at.deck.description.isEmpty { quiet(at.deck.description) }
            DetailFacts([
                DetailFact("Known well", "\(at.split.well) of \(at.split.total)"),
                DetailFact("Learning", at.split.fresh > 0 ? "\(at.split.learning), and \(at.split.fresh) not started" : "\(at.split.learning)")
            ])
            HStack(spacing: 8) {
                if !inSheet { DeckReviewButton(at: at, canWrite: canWrite, review: does.review) }
                Button(action: does.practise) { Text("Practise all").frame(minHeight: space.tap - 14) }
                    .softButton()
                    .disabled(at.ids.isEmpty)
                    .accessibilityHint("Every card once. When your cards come back doesn't change.")
                    .accessibilityIdentifier("deck-practise")
            }
            if let note { quiet(note) }
        }
    }

    private var note: String? {
        if !canWrite { return "This folder is read-only here, so reviews can't be saved. Practising still works." }
        guard at.n == 0 else { return nil }
        let next = StudySession.nextDueText(at.states, ids: at.ids, now: at.now)
        return next.isEmpty ? nil : next
    }

    // MARK: more from it

    private var more: some View {
        CardPart(name: "Get more from it") {
            VStack(alignment: .leading, spacing: 8) {
                if canWrite {
                    Button(action: does.make) { Label("Make cards with Claude", systemImage: "sparkles").frame(minHeight: space.tap) }
                        .buttonStyle(.kitClaude)
                        .accessibilityIdentifier("deck-claude")
                }
                if !at.deck.practice.isEmpty {
                    Button(action: does.classify) { Label("Practice classifying", systemImage: "square.grid.2x2").frame(minHeight: space.tap - 14) }
                        .softButton()
                        .accessibilityIdentifier("deck-classify")
                }
            }
            if !at.deck.sources.isEmpty { sources }
        }
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("From").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            ForEach(at.deck.sources.indices, id: \.self) { i in DeckSource(source: at.deck.sources[i]) }
        }
    }

    private func quiet(_ s: String) -> some View {
        Text(s).font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
    }
}

/// Where a deck's cards come from: a link where there is one.
private struct DeckSource: View {
    @Environment(\.space) private var space
    let source: StudyDeck.Source

    var body: some View {
        if let url {
            Link(destination: url) { Text(source.title) }.font(.nx(.subheadline)).frame(minHeight: space.tap - 4)
        } else {
            Text(source.title).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
        }
    }

    private var url: URL? { source.url.isEmpty ? nil : URL(string: source.url) }
}

/// What can be pressed about a deck.
struct DeckDoes {
    let review: () -> Void
    let practise: () -> Void
    let make: () -> Void
    let classify: () -> Void
}

/// "Review 5", or "Nothing due".
struct DeckReviewButton: View {
    @Environment(\.space) private var space
    let at: DeckNow
    let canWrite: Bool
    /// across the whole foot of the iPhone's page
    var across = false
    let review: () -> Void

    var body: some View {
        Button(action: review) {
            Text(at.n > 0 ? "Review \(at.n)" : "Nothing due")
                .font(.nx(across ? .headline : .callout, .semibold))
                .frame(maxWidth: across ? .infinity : nil, minHeight: space.tap - 14)
        }
        .mainButton()
        .disabled(at.n == 0 || !canWrite)
        .keyboardShortcut(.return, modifiers: .command)
        .accessibilityIdentifier("deck-review")
    }
}

/// Answer by, which way, which cards and how many new ones, kept for each deck on this device.
private struct DeckHow: View {
    let at: DeckNow
    @Binding var prefs: DeckPrefs

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if at.deck.flip { flip } else { asked }
        }
    }

    @ViewBuilder private var asked: some View {
        CardChoice(name: "Answer by", note: prefs.sessionMode.detail) {
            KitSwitch(items: AnswerBy.items, selection: $prefs.mode, tall: Device.isPhone)
        }
        if at.deck.reversible {
            CardChoice(name: "Shown first", note: at.deck.directionLabel(prefs.dir) + ". Each way keeps its own schedule.") {
                KitSwitch(items: [(StudyDeck.Direction.forward.rawValue, "Front"), (StudyDeck.Direction.reverse.rawValue, "Back")],
                          selection: $prefs.direction, tall: Device.isPhone)
            }
        }
        limit("At most \(prefs.newLimit) new cards", "\(at.counts.new) not seen yet", $prefs.newLimit)
    }

    @ViewBuilder private var flip: some View {
        CardChoice(name: "Shown first") {
            KitSwitch(items: StudyDeck.Show.allCases.map { ($0.rawValue, $0.label.replacingOccurrences(of: " first", with: "")) },
                      selection: $prefs.show, tall: Device.isPhone)
        }
        let tags = at.deck.tags()
        if !tags.isEmpty {
            HStack {
                Text("Tag").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                Spacer(minLength: 8)
                Picker("Tag", selection: $prefs.tag) {
                    Text("Every card (\(at.deck.cards.count))").tag("")
                    ForEach(tags, id: \.tag) { t in Text("\(t.tag) (\(t.n))").tag(t.tag) }
                }
                .labelsHidden()
            }
        }
        limit("\(prefs.perDay) new cards a day", "\(at.startedToday) started today, \(at.counts.new) not seen yet", $prefs.perDay)
    }

    private func limit(_ says: String, _ note: String, _ value: Binding<Int>) -> some View {
        Stepper(value: value, in: 0...999) {
            VStack(alignment: .leading, spacing: 2) {
                Text(says).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                Text(note).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
        .accessibilityIdentifier("deck-new")
    }
}

/// Flip, Type, Choose.
enum AnswerBy {
    static let items: [(String, String)] = StudySession.Mode.allCases.map { m in
        (m.rawValue, m == .flip ? "Flip" : m == .type ? "Type" : "Choose")
    }
}

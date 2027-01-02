import SwiftUI
import NexusCore

/// Beside the card being reviewed: its past, Claude's help with it, how the round goes and how he answers. The right column, or the
/// sheet behind "This card".
struct CardAbout: View {
    @Environment(\.space) private var space
    let session: StudySession
    let round: CardRound
    /// nil: he hasn't seen it before
    let past: SRSCard?
    @Binding var answerBy: String
    let ask: (String) -> Void

    private var shown: Bool { session.phase == .shown }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap + 6) {
                card
                claude
                goes
            }
            .padding(.horizontal, space.colPad)
            .padding(.top, 18)
            .padding(.bottom, space.partGap)
        }
        .accessibilityIdentifier("review-about")
    }

    // MARK: this card

    private var card: some View {
        CardPart(name: "This card") {
            if past == nil { quiet("New: you haven't seen it before.") }
            DetailFacts([
                DetailFact("Deck", session.wholeClass ? session.deck.title : nil),
                DetailFact("Seen", CardRound.seen(past)),
                DetailFact("Last time", last),
                DetailFact("From", session.deck.sources.map(\.title).joined(separator: ", "))
            ])
        }
    }

    private var last: String? {
        guard let past, past.last > 0 else { return nil }
        let day = Date(timeIntervalSince1970: Double(past.last) / 1000).formatted(.dateTime.day().month(.abbreviated))
        return [day, CardRound.lastGrade(past)].compactMap { $0 }.joined(separator: ", ")
    }

    // MARK: Claude

    private var claude: some View {
        CardPart(name: "Not clear?") {
            quiet(shown ? "Claude explains it with this card. Your grade waits." : "Claude nudges you without giving it away.")
            if shown {
                Button { ask(explain) } label: { Label("Explain it", systemImage: "sparkles").frame(minHeight: space.tap) }
                    .buttonStyle(.kitClaude).accessibilityIdentifier("review-ask")
                Button { ask(another) } label: { Text("Ask me another way").frame(minHeight: space.tap) }
                    .buttonStyle(.kitClaude).accessibilityIdentifier("review-ask-way")
            } else {
                Button { ask(hint) } label: { Label("Give me a hint", systemImage: "sparkles").frame(minHeight: space.tap) }
                    .buttonStyle(.kitClaude).accessibilityIdentifier("review-hint")
            }
        }
    }

    private var deck: String { session.deck.title }
    private var said: String {
        let side = session.side, note = session.card?.note ?? ""
        let words = "\"\(side?.prompt ?? "")\" is \"\(side?.answer ?? "")\""
        return note.isEmpty ? words : words + " (\(note))"
    }
    private var explain: String {
        "Explain this flashcard from my \(deck) deck so it sticks: \(said). Why it holds, how it ties to what's near it, the mistake people make with it, and a memory hook. Keep it short."
    }
    private var another: String {
        "Ask me this flashcard from my \(deck) deck another way: \(said). One question that needs the same idea in a new setting, then wait for my answer and tell me what I missed."
    }
    private var hint: String {
        "Give me one short hint for this flashcard from my \(deck) deck, without the answer: \"\(session.side?.prompt ?? "")\"."
    }

    // MARK: the round

    private var goes: some View {
        CardPart(name: "How this goes") {
            DetailFacts([
                DetailFact("Right", round.met == 0 ? "nothing answered yet" : "\(round.right) of \(round.met) so far"),
                DetailFact("Comes back", back),
                DetailFact("Which way", way)
            ])
            .accessibilityIdentifier("review-goes")
            if !session.deck.flip {
                CardChoice(name: "Answer by", note: session.chosenMode == session.mode ? nil : "From the next card.") {
                    KitSwitch(items: AnswerBy.items, selection: $answerBy, tall: Device.isPhone)
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("review-mode")
            }
            if session.practise { quiet("Practice: when your cards come back doesn't change.") }
        }
    }

    private var back: String {
        let n = round.again(at: session.current, session.queue)
        return n == 0 ? "none so far" : n == 1 ? "1 card, before you finish" : "\(n) cards, before you finish"
    }

    private var way: String? {
        let tag = session.tag.isEmpty ? nil : "tag " + session.tag
        let which = session.show?.label ?? (session.deck.reversible ? session.deck.directionLabel(session.dir) : nil)
        let all = [which, tag].compactMap { $0 }
        return all.isEmpty ? nil : all.joined(separator: ", ")
    }

    private func quiet(_ s: String) -> some View {
        Text(s).font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
    }
}

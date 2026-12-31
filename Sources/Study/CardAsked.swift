import SwiftUI
import NexusCore

/// The card being reviewed: its class and group above, what is asked and then the answer, and where it is from below. What is asked
/// keeps its place when the answer comes under it.
struct CardAsked: View {
    @Environment(\.space) private var space
    let session: StudySession
    /// what the card is from: the class, or its deck when the round goes over the whole class
    let place: String
    let isNew: Bool
    @Binding var typed: String
    var typing: FocusState<Bool>.Binding
    let pick: (Int) -> Void
    let submit: () -> Void

    @State private var height: CGFloat = 0

    private var shown: Bool { session.phase == .shown }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            quiet(meta).accessibilityIdentifier("review-meta")
            ScrollView {
                words.frame(maxWidth: .infinity, minHeight: height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            // (another card starts at its top)
            .id((session.current ?? "") + "\(session.done)")
            if !from.isEmpty { quiet("From " + from) }
        }
        .padding(Device.isPhone ? 16 : 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .kitSurface(radius: 18)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("review-card")
    }

    private func quiet(_ s: String) -> some View {
        Text(s).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2)
    }

    private var meta: String {
        let id = session.card?.group ?? ""
        let group = session.deck.groups.first { $0.id == id }?.title ?? ""
        return [place, group, isNew ? "new card" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private var from: String { session.deck.sources.map(\.title).joined(separator: ", ") }

    // MARK: the two sides

    @ViewBuilder private var words: some View {
        let side = session.side
        if let card = session.card, card.isPicture {
            // a picture card: the picture, every part covered, the asked one marked until the answer shows
            VStack(spacing: 16) {
                Text(written: shown ? card.front : "What is under the marked part?")
                    .font(.nx(.title3, .semibold)).foregroundStyle(Kit.muted).multilineTextAlignment(.center)
                PictureCardImage(card: card, shown: shown)
                if shown { answer(side) }
            }
        } else {
            VStack(spacing: 0) {
                asked(side)
                    .padding(.bottom, 18)
                    .frame(minHeight: height * askedShare, alignment: .bottom)
                VStack(spacing: 14) {
                    switch session.cardMode {
                    case .type: typeArea
                    case .mcq: choices
                    case .flip: EmptyView()
                    }
                    if shown { answer(side) }
                }
                .frame(maxWidth: 600)
                .frame(minHeight: height * (1 - askedShare), alignment: .top)
            }
        }
    }

    /// how much of the card is for what is asked; four choices need more under it
    private var askedShare: CGFloat { session.cardMode == .flip ? 0.44 : 0.3 }

    private func asked(_ side: StudyDeck.Side?) -> some View {
        let s = side?.prompt ?? ""
        return Text(written: s)
            .font(.nx(s.count > 140 ? .title3 : s.count > 60 ? .title2 : .title, .semibold))
            .foregroundStyle(Kit.ink)
            .multilineTextAlignment(.center)
            .textSelection(.enabled)
            .frame(maxWidth: 640)
            .accessibilityIdentifier("review-prompt")
    }

    @ViewBuilder private func answer(_ side: StudyDeck.Side?) -> some View {
        let s = side?.answer ?? ""
        VStack(spacing: 12) {
            if session.cardMode != .mcq, !(session.card.map { $0.isPicture && $0.bareBack } ?? false) {
                if session.cardMode == .flip { Kit.selected.frame(width: 120, height: 1) }
                Text(written: s)
                    .font(.nx(s.count > 140 ? .body : s.count > 60 ? .title3 : .title2))
                    .foregroundStyle(Kit.ink)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("review-answer")
            }
            if let card = session.card { notes(card) }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func notes(_ card: StudyDeck.Card) -> some View {
        Group {
            if !card.covers.isEmpty { Text(card.covers.joined(separator: ", ")) }
            if !card.note.isEmpty { Text(written: card.note) }
            if !card.example.isEmpty { Text(written: card.example).italic() }
        }
        .font(.nx(.callout)).foregroundStyle(Kit.muted).multilineTextAlignment(.center)
    }

    // MARK: type it

    @ViewBuilder private var typeArea: some View {
        if session.phase == .ask {
            TextField("Type the answer", text: $typed)
                .textFieldStyle(.kit)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused(typing)
                .submitLabel(.done)
                .onSubmit(submit)
                .onAppear { typing.wrappedValue = true }
                .accessibilityIdentifier("review-type")
        } else if let r = session.result {
            let v = verdict(r)
            VStack(spacing: 6) {
                Label(v.words, systemImage: v.icon).font(.nx(.headline)).foregroundStyle(v.color)
                if r != .right, !session.typed.isEmpty {
                    Text("You wrote: \(session.typed)").font(.nx(.callout)).foregroundStyle(Kit.muted)
                }
            }
            .accessibilityIdentifier("review-result")
        }
    }

    private func verdict(_ r: StudyDeck.Verdict) -> (words: String, color: Color, icon: String) {
        switch r {
        case .right: return ("Right", Theme.accent, "checkmark.circle.fill")
        case .case: return ("Right but for capitals", Theme.soon, "textformat")
        case .empty: return ("No answer", Kit.muted, "questionmark.circle")
        case .wrong: return ("Not quite", Theme.late, "xmark.circle.fill")
        }
    }

    // MARK: choose it

    @ViewBuilder private var choices: some View {
        if let c = session.choices {
            VStack(spacing: 8) {
                ForEach(c.options.indices, id: \.self) { i in choice(i, c.options[i], right: i == c.correct) }
            }
        }
    }

    private func choice(_ i: Int, _ words: String, right: Bool) -> some View {
        let good = shown && right
        let bad = shown && !right && i == session.picked
        return Button { pick(i) } label: {
            HStack(spacing: 12) {
                Text("\(i + 1)").font(.nx(.footnote, .semibold)).monospacedDigit().foregroundStyle(Kit.muted)
                    .frame(width: 22, height: 22).background(Kit.selected, in: Circle())
                Text(written: words, links: false).font(.nx(.body)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if good { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent).accessibilityLabel("right") }
                if bad { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.late).accessibilityLabel("wrong") }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(good ? Kit.accentWash : bad ? Kit.lateWash : Kit.hover, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(shown)
        .keyboardShortcut(i < 9 ? KeyboardShortcut(KeyEquivalent(Character(String(i + 1))), modifiers: []) : nil)
        .accessibilityIdentifier("review-choice-\(i + 1)")
    }
}

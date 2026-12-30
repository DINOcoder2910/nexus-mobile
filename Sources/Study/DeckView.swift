import SwiftUI
import NexusCore

/// Flashcards (Dec 28 2026, the laptop's study/Deck.tsx): a class's decks, the picked deck's cards, and what there is about the deck.
/// Opened for one deck from everywhere, and that deck is picked. Side by side on a wide iPad; narrower, the deck's facts go behind
/// "This deck" and then the decks behind the title. On an iPhone the deck is the page, with Review at its foot.
/// (Not a Panes: that folds its left column first, and always has a list in the middle. DeckView is a pushed page, so another deck is
/// picked in place, never pushed.)
struct DeckView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.space) private var space
    let workstreamId: String
    let path: String

    /// the deck he picked here, once it is another than the one he came for
    @State private var picked: String?
    @State private var session: SessionBox?
    @State private var clock = StudyLibrary.now
    @State private var practising = false
    @State private var over: Over?
    @State private var width: CGFloat = 0
    /// goes up when he changes how a deck is reviewed (DeckPrefs are not watched)
    @State private var changed = 0

    private struct SessionBox: Identifiable { let id = UUID(); var session: StudySession }
    private enum Over: String, Identifiable { case decks, about, add; var id: String { rawValue } }

    private var lib: StudyLibrary { StudyLibrary.shared }
    private var study: StudyLibrary.Study? { lib.study(workstreamId) }
    private var at: String { picked ?? path }
    private var file: StudyFolder.DeckFile? { study?.decks.first { $0.path == at } }
    private var slim: Bool { Device.isPhone || size == .compact }
    private var columns: CardColumns { .decks(width, slim: slim) }
    private var now: Int64 { max(clock, StudyLibrary.now) }
    private var deckNow: DeckNow? {
        guard let study, let deck = file?.deck else { return nil }
        return DeckNow(study, deck, prefs.wrappedValue, now: now)
    }

    var body: some View {
        page
            .background(Kit.page)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .navigationTitle(file?.deck?.title ?? "Flashcards")
            .phoneName(file?.deck?.title ?? "Flashcards", dot: store.color(workstream: workstreamId), id: "deck-switch", wordsId: "deck-title",
                       hint: "The class's other decks", press: { if study != nil { over = .decks } })
            .navigationBarTitleDisplayMode(.inline)
            .studyRefresh(store)
            .toolbar { bar }
            .sheet(item: $over) { sheet($0) }
            .navigationDestination(isPresented: $practising) { PracticeView(workstreamId: workstreamId, path: at) }
            .fullScreenCover(item: $session) { box in
                ReviewView(session: box.session, workstreamId: workstreamId) { more in
                    session = nil
                    clock = StudyLibrary.now
                    if more { start(practise: false) }
                }
            }
    }

    // MARK: the columns

    private var page: some View {
        let deck = deckNow
        return HStack(spacing: 0) {
            if let w = columns.decks, let study {
                DeckList(study: study, picked: at, now: now, pick: pick).frame(width: w)
                CardColumnLine()
            }
            cards(deck).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            if let w = columns.about, let deck {
                CardColumnLine()
                about(deck, inSheet: false).frame(width: w)
            }
        }
    }

    @ViewBuilder private func cards(_ deck: DeckNow?) -> some View {
        if let deck {
            VStack(spacing: 0) {
                DeckCards(at: deck, add: canAddCard(deck.deck) ? { over = .add } : nil).id(at)
                if slim { foot(deck) }
            }
        } else if let file {
            ProblemNote(what: "\(file.fileId) could not be read.", safe: "Its file is as it was.", details: file.error)
                .padding(space.colPad)
        } else {
            EmptyNote(title: "This deck is not in the folder", detail: "It may have been renamed or moved on the laptop.", icon: "questionmark.folder")
        }
    }

    private func foot(_ deck: DeckNow) -> some View {
        VStack(spacing: 0) {
            Kit.line.frame(height: 1)
            DeckReviewButton(at: deck, canWrite: lib.canWrite(store), across: true) { start(practise: false) }
                .padding(.horizontal, space.colPad)
                .padding(.vertical, 10)
        }
        .ownFoot()
    }

    private func about(_ deck: DeckNow, inSheet: Bool) -> some View {
        DeckAbout(at: deck, prefs: prefs, canWrite: lib.canWrite(store), inSheet: inSheet, does: does(deck))
    }

    @ViewBuilder private func sheet(_ o: Over) -> some View {
        switch o {
        case .decks:
            if let study {
                FlashSheet(title: "Flashcards") {
                    DeckList(study: study, picked: at, now: now) { p in
                        over = nil
                        pick(p)
                    }
                }
            }
        case .about:
            if let deck = deckNow { FlashSheet(title: "This deck") { about(deck, inSheet: true) } }
        case .add:
            SpanishAddCardSheet(workstreamId: workstreamId, draft: SpanishCards.Draft(deck: file?.deck?.id ?? SpanishLibrary.shared.defaultDeck(workstreamId)))
        }
    }

    // MARK: the bar

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        if !(Device.isPhone && size == .compact) { ToolbarItem(placement: .principal) { title } }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if let deck = deckNow, columns.about == nil {
                Button { over = .about } label: { Label("This deck", systemImage: "info.circle") }
                    .accessibilityIdentifier("deck-about-open")
                if !slim {
                    DeckReviewButton(at: deck, canWrite: lib.canWrite(store)) { start(practise: false) }
                }
            }
        }
    }

    @ViewBuilder private var title: some View {
        if columns.decks != nil {
            HStack(spacing: 8) {
                dot
                Text("Flashcards").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                Text(study?.workstream.name ?? "").font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
            }
        } else {
            Button { over = .decks } label: {
                HStack(spacing: 6) {
                    dot
                    Text(file?.deck?.title ?? "Flashcards").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                    Image(systemName: "chevron.down").font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted)
                }
                .frame(minHeight: space.tap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(study == nil)
            .accessibilityHint("The class's other decks")
            .accessibilityIdentifier("deck-switch")
        }
    }

    private var dot: some View {
        Circle().fill(store.color(workstream: workstreamId)).frame(width: 9, height: 9).accessibilityHidden(true)
    }

    // MARK: what he does

    /// How this deck is reviewed, kept as he changes it.
    private var prefs: Binding<DeckPrefs> {
        let id = file?.deckId ?? "", ws = workstreamId
        _ = changed
        return Binding(get: { DeckPrefs.of(ws, id) }, set: { p in
            guard !id.isEmpty else { return }
            DeckPrefs.set(p, ws, id)
            changed += 1
        })
    }

    private func pick(_ p: String) {
        picked = p
        clock = StudyLibrary.now
    }

    /// A Spanish workstream's flip deck takes new cards (the Spanish tools' Add a card).
    private func canAddCard(_ d: StudyDeck) -> Bool { d.flip && SpanishLibrary.shared.workstream(workstreamId) != nil && lib.canWrite(store) }

    private func does(_ deck: DeckNow) -> DeckDoes {
        DeckDoes(review: { after { start(practise: false) } }, practise: { after { start(practise: true) } },
                 make: { after { make(deck.deck) } }, classify: { after { practising = true } })
    }

    /// Once the sheet it was pressed in is down: a page can't come up over a sheet that is going.
    private func after(_ go: @escaping () -> Void) {
        guard over != nil else { go(); return }
        over = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            go()
        }
    }

    private func make(_ deck: StudyDeck) {
        let name = study?.workstream.name ?? "my class"
        ClaudeChatSession.open(looking: "Flashcards", draft: "Add flashcards to my deck \u{201C}\(deck.title)\u{201D} in \(name) (\(at)): read what is in it first, keep its format and groups, add what is missing and nothing it already asks. What they should cover: ")
    }

    private func start(practise: Bool) {
        clock = StudyLibrary.now
        if let s = deckNow?.session(practise: practise) {
            session = SessionBox(session: s)
        } else {
            store.toast = .init(message: "Nothing to review in this deck right now.")
        }
    }
}

import SwiftUI
import NexusCore

/// A review session, full screen (Dec 28 2026, the laptop's study/Review.tsx): the round's line and how much is left, the card, then
/// Show answer and the four grades in the same place (Again, Hard, Good, Easy, each with when the card would come back); at the side
/// this card's past, Claude's help and how the round goes. Each grade is written to study/review.yaml at once. Keys with a keyboard:
/// Space or Return shows the answer, 1-4 pick a multiple-choice option and then grade, Return takes the suggested grade, ⌘Z takes the
/// last grade back.
struct ReviewView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.space) private var space
    let workstreamId: String
    /// Closes the session (true: start another one).
    let close: (Bool) -> Void

    @State private var session: StudySession
    @State private var round: CardRound
    /// he pressed Finish with cards still to come
    @State private var stopped = false
    @State private var typed = ""
    @State private var width: CGFloat = 0
    @State private var over: Over?
    @FocusState private var typing: Bool

    private enum Over: String, Identifiable { case about, claude; var id: String { rawValue } }

    init(session: StudySession, workstreamId: String, close: @escaping (Bool) -> Void) {
        self.workstreamId = workstreamId
        self.close = close
        _session = State(initialValue: session)
        _round = State(initialValue: CardRound(session, now: StudyLibrary.now))
    }

    private var lib: StudyLibrary { StudyLibrary.shared }
    private var ended: Bool { stopped || session.phase == .end }
    private var columns: CardColumns { .review(width, slim: Device.isPhone || size == .compact) }
    private var title: String { session.cram ? "Your weakest cards" : session.deck.title }

    var body: some View {
        NavigationStack {
            page
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Kit.page)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { bar }
                .alert("Couldn't save", isPresented: Binding(get: { lib.problem != nil }, set: { if !$0 { lib.problem = nil } })) {
                    Button("OK", role: .cancel) {}
                } message: { Text(lib.problem ?? "") }
        }
        .sheet(item: $over) { sheet($0) }
    }

    @ViewBuilder private var page: some View {
        if ended {
            ReviewEnd(session: session, round: round, goOn: session.phase == .end ? nil : { stopped = false }, close: close)
        } else {
            HStack(spacing: 0) {
                reviewing.frame(maxWidth: .infinity)
                if let w = columns.about {
                    CardColumnLine()
                    about.frame(width: w)
                }
            }
        }
    }

    private var reviewing: some View {
        VStack(spacing: space.partGap - 6) {
            RoundLine(round: round, current: session.current)
            if Device.isPhone { phoneLine }
            CardAsked(session: session, workstream: lib.study(workstreamId)?.workstream.name ?? "", isNew: past == nil, typed: $typed,
                     typing: $typing, pick: { session.pick($0) }, submit: submit)
            ReviewFoot(session: session, canCheck: !typed.trimmingCharacters(in: .whitespaces).isEmpty,
                       reveal: { session.reveal() }, submit: submit, giveUp: giveUp, grade: grade)
        }
        .frame(maxWidth: 860)
        .padding(.horizontal, space.colPad)
        .padding(.top, 10)
        .padding(.bottom, 14)
    }

    // MARK: the bar

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button { close(false) } label: { Label("Close", systemImage: "xmark") }
                .keyboardShortcut(.cancelAction)
        }
        ToolbarItem(placement: .principal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                if !Device.isPhone && !ended { left }
            }
        }
        ToolBarItems(undo: ToolStep(can: session.canUndo, run: undo)) {
            if !ended {
                if columns.about == nil {
                    Button { over = .about } label: { Label("This card", systemImage: "info.circle") }
                        .accessibilityIdentifier("review-about-open")
                }
                if !Device.isPhone { finish }
            }
        } claude: { } main: { } more: { }
    }

    /// the iPhone's bar has no room for these
    private var phoneLine: some View {
        HStack {
            left
            Spacer(minLength: 8)
            finish.softButton()
        }
    }

    private var left: some View {
        Text(round.says(at: session.current, session.queue))
            .font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit().lineLimit(1)
            .accessibilityIdentifier("review-left")
    }

    private var finish: some View {
        Button { if round.met > 0 { typing = false; stopped = true } else { close(false) } } label: {
            Text("Finish").frame(minHeight: Device.isPhone ? space.tap - 14 : nil)
        }
        .accessibilityIdentifier("review-finish")
    }

    // MARK: the side

    /// this card's schedule as it is kept (a practice round has none of its own)
    private var past: SRSCard? {
        guard let card = session.current, let book = lib.study(workstreamId)?.book else { return nil }
        let c = book.states(session.deck.id, session.dir)[card]
        return c?.state == .new ? nil : c
    }

    private var about: some View {
        CardAbout(session: session, round: round, past: past, answerBy: answerBy, ask: askClaude)
    }

    @ViewBuilder private func sheet(_ o: Over) -> some View {
        switch o {
        case .about: FlashSheet(title: "This card") { about }
        case .claude:
            // (the window's own Claude lies under this full screen, so it comes up over the card here)
            NavigationStack { ClaudeChatView(conversation: "main", onClose: { over = nil }) }
                .environment(store)
        }
    }

    /// Claude with this card's words, waiting unsent; the card and its grade stay as they are.
    private func askClaude(_ words: String) {
        let c = ClaudeChatSession.shared.conversation("main")
        c.looking = "Flashcards"
        c.draft = words
        typing = false
        over = .claude
    }

    // MARK: actions

    private var answerBy: Binding<String> {
        Binding(get: { session.chosenMode.rawValue }, set: { raw in
            guard let m = StudySession.Mode(rawValue: raw) else { return }
            session.answer(by: m)
            typed = ""
            typing = false
            guard !session.cram else { return }
            var p = DeckPrefs.of(workstreamId, session.deck.id)
            p.mode = raw
            DeckPrefs.set(p, workstreamId, session.deck.id)
        })
    }

    private func submit() {
        guard session.phase == .ask, session.cardMode == .type else { return }
        session.submit(typed)
        typing = false
    }

    /// the answer, whatever half a word he had typed
    private func giveUp() {
        typed = ""
        submit()
    }

    private func grade(_ g: Int) {
        guard session.phase == .shown, let card = session.current else { return }
        let deckId = session.deck.id, dir = session.dir, now = StudyLibrary.now
        if let kept = session.grade(g, now: now) {
            lib.keep(store, workstream: workstreamId, deck: deckId, dir: dir, card: kept.card, state: kept.state)
        }
        round.answered(card, grade: g, next: session.current, now: now)
        typed = ""
        if session.cardMode == .type && session.phase == .ask { typing = true }
    }

    private func undo() {
        guard session.canUndo else { return }
        let deckId = session.deck.id, dir = session.dir
        if let back = session.undo() {
            lib.keep(store, workstream: workstreamId, deck: deckId, dir: dir, card: back.card, state: back.state)
        }
        round.undo(now: StudyLibrary.now)
        stopped = false
        typed = ""
    }
}

// MARK: the foot

/// Show answer, then the four grades, in one box of one height: nothing moves under his thumb.
private struct ReviewFoot: View {
    let session: StudySession
    let canCheck: Bool
    let reveal: () -> Void
    let submit: () -> Void
    let giveUp: () -> Void
    let grade: (Int) -> Void

    @ScaledMetric(relativeTo: .subheadline) private var tall: CGFloat = 62

    var body: some View {
        Group {
            if session.phase == .shown { grades } else { ask }
        }
        .frame(maxWidth: .infinity)
        .frame(height: min(tall, 110))
    }

    @ViewBuilder private var ask: some View {
        switch session.cardMode {
        case .flip:
            Button(action: reveal) { whole("Show answer") }
                .mainButton()
                .keyboardShortcut(.space, modifiers: [])
                .accessibilityIdentifier("review-show")
                // (after the name, or the unseen button for Return goes by it too)
                .background { key(.return, reveal) }
        case .type:
            HStack(spacing: 8) {
                Button(action: giveUp) { whole("I don't know") }.softButton()
                Button(action: submit) { whole("Check") }.mainButton().disabled(!canCheck)
                    .accessibilityIdentifier("review-check")
            }
        case .mcq:
            Text("Pick one").font(.nx(.callout)).foregroundStyle(Kit.muted).frame(maxHeight: .infinity)
        }
    }

    private func whole(_ s: String) -> some View {
        Text(s).font(.nx(.headline)).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var grades: some View {
        // (Good when he grades himself)
        let suggested = session.suggested ?? 3
        return HStack(spacing: 8) {
            ForEach(session.preview(StudyLibrary.now), id: \.grade.g) { p in
                GradeButton(preview: p, says: !session.practise, lit: p.grade.g == suggested) { grade(p.grade.g) }
            }
        }
        .background { key(.return) { grade(suggested) } }
    }

    /// a key with no button of its own to show
    private func key(_ k: KeyEquivalent, _ run: @escaping () -> Void) -> some View {
        Button("", action: run).keyboardShortcut(k, modifiers: []).opacity(0).accessibilityHidden(true)
    }
}

private struct GradeButton: View {
    let preview: FSRS.Preview
    /// says when the card comes back (not in a practice round, which changes nothing)
    let says: Bool
    let lit: Bool
    let press: () -> Void

    var body: some View {
        Button(action: press) {
            VStack(spacing: 3) {
                Text(preview.grade.label).font(.nx(.callout, .semibold)).foregroundStyle(ink)
                if says { Text("in " + preview.inText).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(lit ? Kit.accentWash : Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .keyboardShortcut(KeyEquivalent(Character(String(preview.grade.g))), modifiers: [])
        .accessibilityIdentifier("grade-" + preview.grade.label.lowercased())
    }

    private var ink: Color { preview.grade.g == 1 ? Theme.late : lit ? Theme.accent : Kit.ink }
}

// MARK: the end

/// What the round did.
private struct ReviewEnd: View {
    let session: StudySession
    let round: CardRound
    /// back to the cards still to come, when he stopped before the end
    let goOn: (() -> Void)?
    let close: (Bool) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(Theme.accent).accessibilityHidden(true)
                Text(title).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink).multilineTextAlignment(.center)
                Text(did).font(.nx(.callout)).foregroundStyle(Kit.muted).multilineTextAlignment(.center)
                    .accessibilityIdentifier("review-did")
                if !then.isEmpty { Text(then).font(.nx(.callout)).foregroundStyle(Kit.muted).multilineTextAlignment(.center) }
                buttons.padding(.top, 8)
            }
            .frame(maxWidth: 460)
            .padding(24)
            .padding(.top, 90)
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("review-end")
    }

    private var title: String {
        if goOn != nil { return "Done for now" }
        if session.cram { return "Went through your weakest cards" }
        return session.practise ? "Practised every card" : "Done for now"
    }

    private var did: String {
        let cards = round.met == 1 ? "1 card" : "\(round.met) cards"
        let time = round.minutesSpent == 1 ? "1 minute" : "\(round.minutesSpent) minutes"
        return "\(cards) in about \(time), \(round.right) right the first time."
    }

    private var ids: [String] { StudySession.cardIds(session.deck, tag: session.tag, dir: session.dir) }

    private var then: String {
        if session.practise { return "When your cards come back hasn't changed." }
        return StudySession.nextDueText(session.states, ids: ids, now: StudyLibrary.now)
    }

    private var more: Bool {
        guard goOn == nil, !session.practise else { return false }
        let left = FSRS.counts(ids, session.states, StudyLibrary.now)
        return left.due > 0 || left.new > 0
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            if let goOn { Button("Keep going", action: goOn).softButton().controlSize(.large) }
            if more { Button("Review more") { close(true) }.softButton().controlSize(.large) }
            Button("Done") { close(false) }.mainButton().controlSize(.large)
                .keyboardShortcut(.return, modifiers: [])
                .accessibilityIdentifier("review-done")
        }
    }
}

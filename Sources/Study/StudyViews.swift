import SwiftUI
import NexusCore

/// Study: every workstream's memorize decks, with what is due (the sidebar's Study, and the Study section of a workstream's page).
struct StudyHome: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @State private var back: String?
    private var lib: StudyLibrary { StudyLibrary.shared }

    var body: some View {
        Group {
            if Device.isPhone && size == .compact { onPhone } else { list }
        }
        .navigationTitle("Study")
        .navigationBarTitleDisplayMode(Device.isPhonePage(size) ? .inline : .automatic)
        .refreshable { lib.load(store) }
        .studyRefresh(store)
        // back from a board opened at a question (Write on it): on the iPad the board took the detail column, so the pages under
        // it are gone; the subject's Study page comes back, and it opens the question (StudyPage, BankLibrary.returnTo)
        .onAppear {
            if store.openBoard == nil, let r = BankLibrary.shared.returnTo { back = r.workstream }
        }
        .navigationDestination(item: $back) { id in StudyPage(workstreamId: id) }
    }

    /// The iPhone's (Dec 30 2026): its name in the bar, the one start, and every subject a section that folds.
    private var onPhone: some View {
        List {
            Group {
                if lib.studies.isEmpty {
                    EmptyNote(title: "No study folders yet",
                              detail: "A workstream's Study is its study/ folder: decks, units and practice sheets. Make them on the laptop (Study tab); they come here with sync.",
                              icon: "rectangle.on.rectangle.angled")
                } else {
                    StartStudyingRow(workstreamId: nil)
                    StudyWalkRow()
                    if lib.hasDecks {
                        Text(lib.dueTotal == 0 ? "No cards due right now." : "\(lib.dueTotal) \(lib.dueTotal == 1 ? "card" : "cards") due.")
                            .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    }
                }
                ForEach(lib.studies) { s in
                    let due: Int = lib.due(s.id)
                    PhoneFold(s.workstream.name, page: "studyhome", id: "study-\(s.id)", count: due > 0 ? "\(due) due" : nil, tint: store.color(workstream: s.id)) {
                        StudyPageRow(study: s)
                        DeckRows(study: s)
                        PracticeRows(study: s)
                    }
                }
                PhoneFold("Exams, courses and the library", page: "studyhome", id: "study-more") {
                    ExamsRow()
                    CoursesRow()
                    LibraryRow()
                }
            }
            .phoneRow()
        }
        .phoneList()
        .phoneHead("Study")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { StudyBlockLengthMenu() } }
    }

    private var list: some View {
        List {
            let studies = lib.studies
            if !studies.isEmpty {
                // one start for every subject (the laptop's Time / Finals way in): Nexus picks the subject
                Section {
                    StartStudyingRow(workstreamId: nil)
                    StudyWalkRow()
                } header: {
                    HStack { SectionTitle(title: "Study now"); Spacer(); StudyBlockLengthMenu() }
                } footer: {
                    // no cards waiting is a quiet line here, not a heading of its own in the middle of the page
                    if lib.hasDecks && lib.dueTotal == 0 { Text("No cards due right now.") }
                }
            }
            if studies.isEmpty {
                Section {
                    EmptyNote(title: "No study folders yet",
                              detail: "A workstream's Study is its study/ folder: decks, units and practice sheets. Make them on the laptop (Study tab); they come here with sync.",
                              icon: "rectangle.on.rectangle.angled")
                        .listRowBackground(Color.clear)
                }
            } else {
                let due = lib.dueTotal
                if due > 0 {
                    Section {
                        Text("\(due) \(due == 1 ? "card" : "cards") due.")
                            .font(.nx(.title3, .semibold))
                            .listRowBackground(Color.clear)
                    }
                }
                ForEach(studies) { s in
                    Section {
                        StudyPageRow(study: s)
                        DeckRows(study: s)
                        PracticeRows(study: s)
                    } header: {
                        HStack(spacing: 8) {
                            Circle().fill(store.color(workstream: s.id)).frame(width: 9, height: 9)
                            SectionTitle(title: s.workstream.name)
                        }
                    }
                }
            }
            Section {
                ExamsRow()
                CoursesRow()
                LibraryRow()
            }
        }
        .listStyle(.insetGrouped)
    }
}

/// A row that opens a workstream's whole Study page (units, sheets, tools), with what it has.
struct StudyPageRow: View {
    let study: StudyLibrary.Study
    @Environment(\.pushPage) private var pushPage

    /// On the iPad the Study page is a page of the stack's path (Screen.studyPage), so a board opened under it closes back to it.
    @ViewBuilder
    private func pageLink<L: View>(@ViewBuilder _ label: () -> L) -> some View {
        if pushPage != nil, !Device.isPhone {
            NavigationLink(value: Screen.studyPage(study.id), label: label)
        } else {
            NavigationLink(destination: { StudyPage(workstreamId: study.id) }, label: label)
        }
    }

    var body: some View {
        let units = study.units ?? []
        let done = units.filter { $0.status == "done" }.count
        let parts = [units.isEmpty ? nil : "\(done) of \(units.count) units done", sheetCount(study.sheets.sheets.count), study.isChemistry ? "tools" : nil].compactMap { $0 }
        pageLink {
            HStack(spacing: 10) {
                Image(systemName: "books.vertical").foregroundStyle(Theme.accent).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Units, sheets and tools")
                    Text(parts.joined(separator: " · ")).font(.nx(.caption)).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityIdentifier("study-page-" + study.id)
    }
}

// A workstream's decks as rows that open the deck.
struct DeckRows: View {
    let study: StudyLibrary.Study

    var body: some View {
        ForEach(study.decks) { f in
            if let deck = f.deck {
                NavigationLink {
                    DeckView(workstreamId: study.id, path: f.path)
                } label: {
                    DeckRowLabel(study: study, file: f, deck: deck)
                }
                .accessibilityIdentifier("deck-row-" + deck.id)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.fileId).foregroundStyle(.secondary)
                    Label("This deck \(f.error ?? "could not be read").", systemImage: "exclamationmark.triangle")
                        .font(.nx(.caption)).foregroundStyle(Theme.late)
                }
            }
        }
    }
}

private struct DeckRowLabel: View {
    let study: StudyLibrary.Study
    let file: StudyFolder.DeckFile
    let deck: StudyDeck

    var body: some View {
        let c = StudyLibrary.shared.counts(study, file)
        // (both ways round, so the decks add up to the class's number, as on the laptop)
        let due = StudySession.due(deck, study.book, now: StudyLibrary.now)
        HStack(spacing: 10) {
            Image(systemName: deck.flip ? "character.bubble" : "rectangle.on.rectangle.angled")
                .foregroundStyle(.secondary).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(deck.title).lineLimit(1)
                Text("\(deck.cards.count) \(deck.cards.count == 1 ? "card" : "cards")").font(.nx(.caption)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            if let c {
                if due > 0 { Chip(text: "\(due) due", color: Theme.accent, strong: true) }
                if c.new > 0 { Chip(text: "\(c.new) new") }
            }
        }
    }
}

extension View {
    /// Reads the decks again when they change on disk (sync, the Files app), every few seconds while the screen is open.
    func studyRefresh(_ store: NexusStore) -> some View {
        task(id: store.snapshot.loadedAt) {
            // (the decks are looked at off the main thread: every 3 s on the main thread was a stall each time on a big folder)
            await StudyLibrary.shared.refreshSoon(store)
            await EnglishLibrary.shared.refreshSoon(store)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                await StudyLibrary.shared.refreshSoon(store)
                await EnglishLibrary.shared.refreshSoon(store)
            }
        }
    }
}

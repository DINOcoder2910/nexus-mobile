import SwiftUI
import NexusCore

/// Cram: the last hours before a subject's paper, as the laptop's Study › Cram (its backend's `cram` command, through the shared
/// library): what the paper is, the subject's own mistakes to redo, its weakest topics, the cards held least well (each deck's,
/// weakest first, practised without touching the schedule), the data or formula booklet, and its own last-hours pages. Each row
/// opens the subject's own page here; this page only reads.
struct CramPage: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String

    struct Item: Identifiable { let id: Int; let label: String; let sub: String; let at: String }
    struct WeakDeck: Identifiable { let id: String; let title: String; let dir: StudyDeck.Direction; let cards: [String] }
    struct SessionBox: Identifiable { let id = UUID(); var session: StudySession }

    @State private var title = "Cram"
    @State private var when = ""
    @State private var paperLine = ""
    @State private var redo: [Item] = []
    @State private var weak: [Item] = []
    @State private var pages: [Item] = []
    @State private var hasBooklet = false
    @State private var bookletTitle = "Data booklet"
    @State private var decks: [WeakDeck] = []
    @State private var loaded = false
    @State private var problem: String?
    @State private var showBooklet = false
    @State private var session: SessionBox?

    var body: some View {
        List {
            Section {
                Text(when + paperLine).font(.nx(.callout)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("cram-lede")
                if let problem { Text(problem).font(.nx(.callout)).foregroundStyle(.red) }
            }
            if !redo.isEmpty { Section { rows(redo) } header: { SectionTitle(title: "Redo your mistakes") } }
            if !weak.isEmpty { Section { rows(weak) } header: { SectionTitle(title: "Your weakest topics") } }
            if !decks.isEmpty {
                Section {
                    ForEach(decks) { d in
                        Button { start(d) } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(d.title): \(d.cards.count) card\(d.cards.count == 1 ? "" : "s"), weakest first")
                                    Text("your schedule stays as it is").font(.nx(.caption)).foregroundStyle(Kit.muted)
                                }
                            } icon: { Image(systemName: "rectangle.on.rectangle") }
                        }
                        .accessibilityIdentifier("cram-cards")
                    }
                } header: { SectionTitle(title: "Cards you hold least well") }
            }
            if hasBooklet {
                Section {
                    Button { showBooklet = true } label: { Label(bookletTitle, systemImage: "book.pages") }
                        .accessibilityIdentifier("cram-booklet")
                } header: { SectionTitle(title: "Key formulas") }
            }
            if !pages.isEmpty { Section { rows(pages) } header: { SectionTitle(title: "Last hours") } }
            if loaded && redo.isEmpty && weak.isEmpty && decks.isEmpty && !hasBooklet && pages.isEmpty {
                Text("Nothing to cram yet: practise a paper or review some cards in this subject and its weak spots show here.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(title)
        .task { await load() }
        .sheet(isPresented: $showBooklet) {
            NavigationStack { BookletPane(subject: workstreamId) { showBooklet = false } }
        }
        .fullScreenCover(item: $session) { box in
            ReviewView(session: box.session, workstreamId: workstreamId) { _ in
                session = nil
                Task { await load() }
            }
        }
    }

    @ViewBuilder
    private func rows(_ items: [Item]) -> some View {
        ForEach(items) { x in
            NavigationLink { destination(x.at) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(x.label)
                    if !x.sub.isEmpty { Text(x.sub).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                }
            }
            .accessibilityIdentifier("cram-row")
        }
    }

    /// the subject's own page for a laptop page name (Study's `at`)
    @ViewBuilder
    private func destination(_ at: String) -> some View {
        let head = at.split(separator: ":").first.map(String.init) ?? at
        switch head {
        case "paper1": ChemPaper1View(workstreamId: workstreamId)
        case "physics": PhysicsPaper1View(workstreamId: workstreamId)
        case "maths": if at.hasPrefix("maths:drill") { MathsDrillView(workstreamId: workstreamId) } else { MathsPrepHome(workstreamId: workstreamId) }
        case "econ": EconHome(workstreamId: workstreamId)
        case "english": EnglishHome(workstreamId: workstreamId)
        case "spanish": SpanishHome(workstreamId: workstreamId)
        default: StudyPage(workstreamId: workstreamId)
        }
    }

    private static func items(_ v: JSONValue?) -> [Item] {
        var out: [Item] = []
        for (i, x) in (v?.array ?? []).enumerated() {
            out.append(Item(id: i, label: x["label"]?.string ?? "", sub: x["sub"]?.string ?? "", at: x["at"]?.string ?? ""))
        }
        return out
    }

    private func load() async {
        let folder = store.folder
        let id = workstreamId
        do {
            let v = try await PhysicsPaper.call("cram", [("id", .string(id))], folder: folder)
            if let e = v["exam"], e != .null {
                let paper = e["paper"]?.string ?? ""
                title = paper.isEmpty ? "Cram" : "Cram for \(paper)"
                let days = Int(e["days"]?.number ?? 0)
                let date = e["date"]?.string ?? ""
                let time = e["time"]?.string.map { " at \($0)" } ?? ""
                let word = days == 0 ? "Today" : days == 1 ? "Tomorrow" : "In \(days) days"
                when = "\(word), \(Days.shortDay(date)) \(date)\(time). "
            } else {
                title = "Cram"
                when = "No exam set for this subject: set its day in Exams on the laptop. "
            }
            paperLine = v["paperLine"]?.string ?? ""
            redo = Self.items(v["redo"])
            weak = Self.items(v["weak"])
            pages = Self.items(v["pages"])
            hasBooklet = v["booklet"]?["path"]?.string != nil
            bookletTitle = v["booklet"]?["title"]?.string ?? "Data booklet"
            decks = await weakDecks(folder)
            problem = nil
        } catch {
            problem = "\(error)"
        }
        loaded = true
    }

    /// each deck's weak cards, weakest first (the laptop's `studyStart {cram}`)
    private func weakDecks(_ folder: URL) async -> [WeakDeck] {
        guard let s = StudyLibrary.shared.study(workstreamId) else { return [] }
        var out: [WeakDeck] = []
        for f in s.decks {
            guard let deck = f.deck else { continue }
            let dirs: [StudyDeck.Direction] = deck.reversible && !deck.flip ? [.forward, .reverse] : [.forward]
            for dir in dirs {
                let args: [(String, JSONValue)] = [("id", .string(workstreamId)), ("deck", .string(deck.id)), ("dir", .string(dir == .reverse ? "reverse" : "forward")), ("cram", .bool(true))]
                guard let r = try? await PhysicsPaper.call("studyStart", args, folder: folder) else { continue }
                let cards: [String] = (r["queue"]?.array ?? []).compactMap(\.string)
                if cards.isEmpty { continue }
                let name = dirs.count > 1 ? "\(deck.title) (\(dir == .reverse ? "back to front" : "front to back"))" : deck.title
                out.append(WeakDeck(id: "\(deck.id)/\(dir == .reverse ? "r" : "f")", title: name, dir: dir, cards: cards))
            }
        }
        return out
    }

    private func start(_ d: WeakDeck) {
        guard let s = StudyLibrary.shared.study(workstreamId),
              let deck = s.decks.compactMap(\.deck).first(where: { "\($0.id)/\(d.dir == .reverse ? "r" : "f")" == d.id }) else { return }
        if let cram = StudySession(deck: deck, dir: d.dir, mode: .flip, newLimit: 0, states: s.book.states(deck.id, d.dir), now: StudyLibrary.now, only: d.cards) {
            session = SessionBox(session: cram)
        }
    }
}

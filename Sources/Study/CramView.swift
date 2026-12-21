import SwiftUI
import NexusCore

/// Cram: the last hours before a subject's paper on one page, as the laptop's `Cram.tsx` has it (the laptop's own backend, nexus
/// `desktop/backend/src/cram.rs`, through the shared library): what the paper is and when, why you lost marks most, the subject's
/// own mistakes to redo, its weakest topics, how many cards you hold least well, its data or formula booklet, and its last-hours
/// pages. Each part opens the subject's own page where the iPad has one; this page only reads.
struct CramView: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String

    struct Item: Hashable {
        var label: String
        var sub: String
        var at: String
    }

    struct Cram {
        var paper = "", date = "", time = ""
        var days: Int?
        var paperLine = ""
        var why: (top: String, n: Int, of: Int)?
        var redo: [Item] = []
        var weak: [Item] = []
        var cards = 0
        var booklet: (path: String, title: String)?
        var pages: [Item] = []
        /// cram's `mistakes` (Dec 7, round 6): nil on a core from before it, counted from the mistake stack then
        var mistakes: CramRedo.Count?
    }

    /// a deck with cards held least well: its weakest, weakest first (the backend's studyStart with cram)
    struct WeakDeck: Hashable { var path: String; var fileId: String; var title: String; var queue: [String] }
    struct CramSession: Identifiable { let id = UUID(); var session: StudySession }

    @State private var cram: Cram?
    @State private var weakDecks: [WeakDeck] = []
    @State private var session: CramSession?
    @State private var problem: String?
    @State private var pdf: PdfOpen?
    @State private var preview: URL?
    /// its grade forecast (Exams' gradeForecast), "Forecast: Likely 6 (5 to 6)." under the lede; nil on a core without it
    @State private var forecast: String?

    var body: some View {
        List {
            if let c = cram {
                Section {
                    Text(lede(c)).font(.nx(.body)).accessibilityIdentifier("cram-lede")
                    if let forecast {
                        Text("Forecast: **\(forecast)**.").font(.nx(.callout)).foregroundStyle(.secondary).accessibilityIdentifier("cram-forecast")
                    }
                }
                if let w = c.why {
                    Section {
                        Text("You lost most marks to **\(Self.lost[w.top] ?? w.top)** (\(w.n) of the \(w.of) \(w.of == 1 ? "question" : "questions") you gave a reason for). In the paper, \(Self.tip[w.top] ?? "keep it in mind").")
                            .font(.nx(.callout))
                            .accessibilityIdentifier("cram-why")
                    }
                }
                if CramRedo.shows(redo: c.redo.count, count: c.mistakes) { redoSection(c) }
                items("Your weakest topics", "from your own marked practice", c.weak, icon: "gauge.with.dots.needle.33percent", key: "weak")
                if c.cards > 0 {
                    Section {
                        Label("\(c.cards) \(c.cards == 1 ? "card" : "cards") you hold least well: review them under Memorise", systemImage: "rectangle.on.rectangle")
                            .accessibilityIdentifier("cram-cards")
                        // each deck's weakest cards, weakest first, unscheduled (the laptop's "Go through the cards, weakest first")
                        ForEach(weakDecks, id: \.path) { w in
                            Button { startCram(w) } label: {
                                Label("Go through \(w.title): \(w.queue.count) weakest first", systemImage: "play.circle")
                            }
                            .accessibilityIdentifier("cram-review-" + w.fileId)
                        }
                    } header: { SectionTitle(title: "Cards") } footer: { Text("Your schedule stays as it is.") }
                }
                if let b = c.booklet {
                    Section {
                        Button {
                            PdfOpen.route(store.folder.appendingPathComponent(b.path), root: store.folder, pdf: $pdf, preview: $preview)
                        } label: { Label(b.title, systemImage: "book.pages") }
                            .accessibilityIdentifier("cram-booklet")
                    } header: { SectionTitle(title: "Key formulas") } footer: { Text("What the exam gives you, so you know where each one is.") }
                }
                items("Last hours", nil, c.pages, icon: "lightbulb", key: "page")
                if c.redo.isEmpty && c.weak.isEmpty && c.cards == 0 && c.booklet == nil && c.pages.isEmpty && (c.mistakes?.total ?? 0) == 0 {
                    Text("Nothing to cram yet: practise a paper or review some cards in this subject and its weak spots show here.")
                        .font(.nx(.callout)).foregroundStyle(.secondary)
                }
            } else if let problem {
                ProblemNote(what: problem).bareRow()
            } else {
                LoadingNote(what: "Gathering your weak spots")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(cram.map { $0.paper.isEmpty ? "Cram" : "Cram for \($0.paper)" } ?? "Cram")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: BankLibrary.shared.version) { await load(); await loadWeak() }
        .fullScreenCover(item: $session) { box in
            ReviewView(session: box.session, workstreamId: workstreamId) { _ in session = nil }
        }
        .task(id: "forecast-\(workstreamId)") { await loadForecast() }
        .quickLookPreview($preview)
        .pdfPage($pdf)
        .accessibilityIdentifier("cram")
    }

    @ViewBuilder
    private func items(_ title: String, _ footer: String?, _ list: [Item], icon: String, key: String) -> some View {
        if !list.isEmpty {
            Section {
                ForEach(list, id: \.self) { x in
                    link(x) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(x.label)
                                if !x.sub.isEmpty { Text(x.sub).font(.nx(.caption)).foregroundStyle(.secondary) }
                            }
                        } icon: { Image(systemName: icon) }
                    }
                    .accessibilityIdentifier("cram-" + key)
                }
            } header: {
                SectionTitle(title: title)
            } footer: {
                if let footer { Text(footer) }
            }
        }
    }

    /// Redo your mistakes: Go through them first whenever the subject has any mistake (one marked Hard today too, whose redo
    /// waits three days), then the redo tiles; as the laptop's Cram.tsx since Dec 7.
    @ViewBuilder
    private func redoSection(_ c: Cram) -> some View {
        Section {
            if let m = c.mistakes, m.total > 0 {
                NavigationLink { MistakesGo(workstreamId: workstreamId) } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Go through them").font(.nx(.body, .semibold))
                            Text(CramRedo.line(m)).font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "play.fill") }
                }
                .accessibilityIdentifier("cram-through")
            }
            ForEach(c.redo, id: \.self) { x in
                link(x) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(x.label)
                            if !x.sub.isEmpty { Text(x.sub).font(.nx(.caption)).foregroundStyle(.secondary) }
                        }
                    } icon: { Image(systemName: "arrow.counterclockwise") }
                }
                .accessibilityIdentifier("cram-redo")
            }
        } header: {
            SectionTitle(title: "Redo your mistakes")
        } footer: {
            Text("first: they are the marks you know you can lose")
        }
    }

    /// the subject's own page for a part, where the iPad has one; else the part as words
    @ViewBuilder
    private func link<L: View>(_ x: Item, @ViewBuilder label: () -> L) -> some View {
        if x.at == "paper1" {
            NavigationLink { ChemPaper1View(workstreamId: workstreamId) } label: { label() }
        } else if x.at.hasPrefix("physics") {
            NavigationLink { PhysicsPaper1View(workstreamId: workstreamId) } label: { label() }
        } else if x.at == "maths:drill" {
            NavigationLink { MathsDrillView(workstreamId: workstreamId) } label: { label() }
        } else if x.at.hasPrefix("maths") {
            NavigationLink { MathsPrepHome(workstreamId: workstreamId) } label: { label() }
        } else if x.at.hasPrefix("english") {
            NavigationLink { EnglishHome(workstreamId: workstreamId) } label: { label() }
        } else if x.at.hasPrefix("econ") {
            NavigationLink { EconHome(workstreamId: workstreamId) } label: { label() }
        } else if x.at.hasPrefix("spanish") {
            NavigationLink { SpanishHome(workstreamId: workstreamId) } label: { label() }
        } else {
            label()
        }
    }

    private func lede(_ c: Cram) -> String {
        var s = ""
        if let d = c.days {
            let when = d == 0 ? "Today" : d == 1 ? "Tomorrow" : "In \(d) days"
            s = "\(when), \(c.date)" + (c.time.isEmpty ? "" : " at \(c.time)") + ". "
        } else {
            s = "No exam set for this subject: set its day in Exams on the laptop. "
        }
        return s + c.paperLine
    }

    static let lost = ["careless": "careless slips", "didnt-know": "content you didn't know", "command-term": "misreading the command term", "time": "running out of time"]
    static let tip = ["careless": "check units, signs and significant figures before moving on", "didnt-know": "go through your weakest topics below first",
                      "command-term": "underline the command term and answer exactly that", "time": "keep to about a minute a mark, and come back to the ones you skip"]

    /// The subject's forecast line, off the main thread (the laptop's Cram head: a guide, not the real grade).
    private func loadForecast() async {
        let folder = store.folder
        let id: String = workstreamId
        let v: JSONValue? = try? await Task.detached(priority: .utility) { () throws -> JSONValue in
            try SharedBackend.shared.call("gradeForecast", [("id", .string(id))], folder: folder)
        }.value
        guard let v else { forecast = nil; return }
        let rows: [GradeForecast.Row] = GradeForecast.read(v)
        var line: String?
        for r in rows where r.id == id { line = GradeForecast.likelyLine(r) }
        forecast = line
    }

    private func load() async {
        let folder = store.folder, id = workstreamId
        let got = await Task.detached(priority: .userInitiated) {
            Result { try SharedBackend.shared.call("cram", [("id", .string(id))], folder: folder) }
        }.value
        switch got {
        case .success(let v):
            var c = Self.parse(v)
            // a core whose cram doesn't count mistakes yet: the subject's mistake stack does (nil on a core without that too)
            if c.mistakes == nil, let s = await MistakesView.read(id, folder: folder) { c.mistakes = CramRedo.of(s) }
            cram = c
            problem = nil
        case .failure(let e):
            if cram == nil { problem = "Cram couldn't be read: \(e)" }
        }
    }

    private func loadWeak() async {
        guard let study = StudyLibrary.shared.study(workstreamId) else { weakDecks = []; return }
        let folder = store.folder, id = workstreamId
        var out: [WeakDeck] = []
        for f in study.decks {
            guard let d = f.deck else { continue }
            let deckId = d.id
            let got = await Task.detached(priority: .userInitiated) {
                try? SharedBackend.shared.call("studyStart", [("id", .string(id)), ("deck", .string(deckId)), ("dir", .string("forward")), ("cram", .bool(true))], folder: folder)
            }.value
            var q: [String] = []
            for x in got?["queue"]?.array ?? [] { if let s = x.string { q.append(s) } }
            if !q.isEmpty { out.append(WeakDeck(path: f.path, fileId: f.fileId, title: d.title, queue: Array(q.prefix(40)))) }
        }
        weakDecks = out
    }

    private func startCram(_ w: WeakDeck) {
        guard let study = StudyLibrary.shared.study(workstreamId), let d = study.decks.first(where: { $0.path == w.path })?.deck else { return }
        if let s = StudySession(deck: d, cram: w.queue, states: study.book.states(d.id, .forward), now: StudyLibrary.now) {
            session = CramSession(session: s)
        } else {
            store.toast = .init(message: "Those cards are no longer in \(w.title).")
        }
    }

    static func parse(_ v: JSONValue) -> Cram {
        var c = Cram()
        if let e = v["exam"], e["date"]?.string != nil {
            c.paper = e["paper"]?.string ?? ""
            c.date = e["date"]?.string ?? ""
            c.time = e["time"]?.string ?? ""
            c.days = e["days"]?.number.map { Int($0) }
        }
        c.paperLine = v["paperLine"]?.string ?? ""
        if let w = v["why"], let top = w["top"]?.string {
            let n: Int = Int(w["n"]?.number ?? 0)
            let of: Int = Int(w["of"]?.number ?? 0)
            c.why = (top, n, of)
        }
        func list(_ k: String) -> [Item] {
            var out: [Item] = []
            for x in v[k]?.array ?? [] {
                out.append(Item(label: x["label"]?.string ?? "", sub: x["sub"]?.string ?? "", at: x["at"]?.string ?? ""))
            }
            return out
        }
        c.redo = list("redo")
        c.weak = list("weak")
        c.pages = list("pages")
        c.cards = Int(v["cards"]?.number ?? 0)
        if let b = v["booklet"], let path = b["path"]?.string { c.booklet = (path, b["title"]?.string ?? "Data booklet") }
        c.mistakes = CramRedo.read(v)
        return c
    }
}

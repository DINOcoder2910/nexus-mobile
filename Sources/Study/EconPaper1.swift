import SwiftUI
import PencilKit
import NexusCore

/// Economics' Paper 1 prep on the iPad and iPhone (Dec 3 2026), the laptop's Study › Economics: Paper 1 questions written
/// and marked by Claude against the markbands with your diagrams drawn in, a plan-only mode, your marked pieces (new questions
/// from Claude stay on the laptop); the diagrams drawn from memory against the model and its checklist; the terms; your examples; the evaluation angles
/// and a short evaluation drill. All of it is the laptop's backend (nexus `desktop/backend` econ.rs: `econ`, `econMark`,
/// `econDiagram`, `econDrill`) through NexusCore SharedBackend, its Claude turns answered by this app's Claude
/// (API or plan through the hub); the diagram models are the laptop's, exported as pictures (Resources/Tools/econ). Shown on a subject
/// whose folder has study/econ/questions.yaml (the laptop's "Set up Economics study").
enum Econ {
    static func has(_ store: NexusStore, _ w: Workstream) -> Bool {
        FileManager.default.fileExists(atPath: store.folder.appendingPathComponent(w.folder + "/study/econ/questions.yaml").path)
    }

    static func call(_ cmd: String, _ args: [(String, JSONValue)], folder: URL) async throws -> JSONValue {
        _ = claudeOnce
        return try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
    }

    /// A command that is a job (Claude marking or writing): started, then asked after every second until it is done.
    static func job(_ cmd: String, _ args: [(String, JSONValue)], folder: URL) async throws -> JSONValue {
        let started = try await call(cmd, args, folder: folder)
        guard let id = started["job"] else { return started }
        while true {
            try await Task.sleep(for: .seconds(1))
            let v = try await call("claudeJob", [("job", id)], folder: folder)
            if v["done"]?.bool == true { return v["value"] ?? .null }
        }
    }

    /// The backend's Claude turns, answered here: the API with the user's key or the plan through the hub (ClaudeClient), the
    /// screenshots' canned answers under -NexusClaudeDemo.
    private static let claudeOnce: Void = {
        SharedBackend.useClaude { system, blocks, model in
            final class Box: @unchecked Sendable { var v = JSONValue.object([("error", .string("Claude didn't answer"))]) }
            let box = Box(), done = DispatchSemaphore(value: 0)
            let parts: [ClaudeBlock] = ((try? JSONValue.parse(blocks))?.array ?? []).compactMap(ClaudeBlock.from)
            // "sonnet+web": a job that searches the web (Find examples): the API's web tools, or the relay's (the G14's)
            let web = model.hasSuffix("+web")
            let req = ClaudeRequest(model: web ? String(model.dropLast(4)) : model, system: system, messages: [ClaudeMessage(role: "user", content: parts)], maxTokens: web ? 8192 : 4096, web: web)
            Task.detached {
                do {
                    let r = ClaudeDemo.active ? await ClaudeDemo.stream(req, onText: { _ in }) : try await ClaudeClient.shared.stream(req, onText: { _ in })
                    box.v = .object([("text", .string(r.text)), ("model", .string(r.model))])
                } catch {
                    box.v = .object([("error", .string("\(error)"))])
                }
                done.signal()
            }
            done.wait()
            return box.v.text
        }
    }()

    // MARK: the diagram models

    struct Diagram: Decodable, Identifiable, Hashable {
        var id: String, title: String, units: [String], check: [String], explain: String, cues: [String]
    }
    static let diagrams: [Diagram] = {
        struct File: Decodable { var diagrams: [Diagram] }
        guard let url = Bundle.main.url(forResource: "econ-diagrams", withExtension: "json", subdirectory: "Tools/econ"),
              let d = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(File.self, from: d) else { return [] }
        return f.diagrams
    }()
    static func picture(_ id: String, dark: Bool) -> UIImage? {
        Bundle.main.url(forResource: "\(id)-\(dark ? "dark" : "light")", withExtension: "png", subdirectory: "Tools/econ").flatMap { UIImage(contentsOfFile: $0.path) }
    }
    /// The diagrams a question's words call for (their cues), best first: the laptop's diagramsFor.
    static func diagramsFor(_ text: String, unit: String) -> [Diagram] {
        let t = text.lowercased()
        return diagrams.map { d in (d, d.cues.filter { t.contains($0.lowercased()) }.count * 2 + (d.units.contains(unit) ? 1 : 0)) }
            .filter { $0.1 >= 2 }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    // MARK: the page's data (`econ`)

    struct Question: Identifiable, Hashable { var id: String, unit: String, a: String, b: String, source: String }
    struct Essay: Identifiable { var path: String, question: String, mode: String, written: String, minutes: Int?, a: Int, b: Int, total: Int; var id: String { path } }
    struct Topic: Identifiable, Hashable { var id: String, unit: String, title: String, pro: [String], con: [String] }
    struct Term { var term: String, def: String, unit: String, deck: String }
    struct Point { var point: String, why: String }
    /// one of the coursebook's evaluation lists
    struct EvalList: Identifiable { var id: String, ch: Int, title: String, points: [Point], beyond: [Point] }
    struct Home {
        var units: [(code: String, title: String)] = []
        var questions: [Question] = []
        var essays: [Essay] = []
        var examples: [JSONValue] = []
        var angles: [(name: String, ask: String)] = []
        var topics: [Topic] = []
        var drills: [JSONValue] = []
        var practised: [JSONValue] = []
        var terms: [Term] = []
        /// the macro terms' deck, and that of Units 1, 2 and 4 (none with a core from before it); `addDecks`: still to be written
        var deck = "econ-terms"
        var moreDeck = ""
        var addDecks = false
        var lists: [EvalList] = []
        var habits: [(name: String, what: String, weak: Int, strong: Int)] = []
        var errors: [String] = []
        /// the class's folder in the data folder (an example's video is in its study/learn/clips/)
        var folder = ""

        init(_ v: JSONValue) {
            func s(_ x: JSONValue?, _ k: String) -> String { x?[k]?.string ?? "" }
            func n(_ x: JSONValue?, _ k: String) -> Int { Int(x?[k]?.number ?? 0) }
            func list(_ x: JSONValue?, _ k: String) -> [String] { x?[k]?.array?.compactMap(\.string) ?? [] }
            units = (v["units"]?.array ?? []).map { (s($0, "code"), s($0, "title")) }
            questions = (v["questions"]?.array ?? []).map { Question(id: s($0, "id"), unit: s($0, "unit"), a: s($0, "a"), b: s($0, "b"), source: s($0, "source")) }
            essays = (v["essays"]?.array ?? []).map { Essay(path: s($0, "path"), question: s($0, "question"), mode: s($0, "mode"), written: s($0, "written"),
                                                             minutes: $0["minutes"]?.number.map { Int($0) }, a: n($0, "a"), b: n($0, "b"), total: n($0, "total")) }
            examples = v["examples"]?.array ?? []
            folder = s(v, "folder")
            angles = (v["evaluation"]?["angles"]?.array ?? []).map { (s($0, "name"), s($0, "ask")) }
            topics = (v["evaluation"]?["topics"]?.array ?? []).map { Topic(id: s($0, "id"), unit: s($0, "unit"), title: s($0, "title"), pro: list($0, "for"), con: list($0, "against")) }
            drills = v["drills"]?.array ?? []
            practised = v["diagrams"]?.array ?? []
            let macro: String = s(v["deck"], "id")
            if !macro.isEmpty { deck = macro }
            moreDeck = s(v, "moreDeck")
            addDecks = v["addDecks"]?.bool == true
            for t in v["terms"]?.array ?? [] {
                let own: String = s(t, "deck")
                terms.append(Term(term: s(t, "term"), def: s(t, "def"), unit: s(t, "unit"), deck: own.isEmpty ? deck : own))
            }
            func points(_ x: JSONValue, _ k: String) -> [Point] { (x[k]?.array ?? []).map { Point(point: s($0, "p"), why: s($0, "why")) } }
            for l in v["lists"]?.array ?? [] {
                lists.append(EvalList(id: s(l, "id"), ch: n(l, "ch"), title: s(l, "title"), points: points(l, "points"), beyond: points(l, "beyond")))
            }
            habits = (v["habits"]?.array ?? []).map { (s($0, "name"), s($0, "what"), n($0, "weak"), n($0, "strong")) }.filter { $0.weak + $0.strong > 0 }
            errors = list(v, "errors")
        }
        var titles: [String: String] { Dictionary(units.map { ($0.code, $0.title) }, uniquingKeysWith: { a, _ in a }) }
        /// a unit by its coursebook chapter ("Ch 10 · Unemployment and inflation"); an item's words say which of two chapters
        func unitName(_ code: String, _ words: String = "") -> String {
            code.isEmpty ? "Any unit" : EconChapters.label(unit: code, title: units.first { $0.code == code }?.title ?? "", words: words)
        }
    }

    /// the chapters some units are in: "Ch 4 Government intervention · Ch 7 Market power"
    static func chapterWords(_ units: [String], _ words: String = "") -> String {
        let chs = Set(units.flatMap { EconChapters.chapters(unit: $0, words: words) }).sorted()
        return chs.map { "Ch \($0) \(EconBooks.names[$0] ?? "")" }.joined(separator: " · ")
    }

    /// A drawing as the PNG the backend keeps and Claude looks at: dark strokes on white, whatever the screen's look.
    static func png(_ d: PKDrawing) -> String? {
        guard !d.strokes.isEmpty else { return nil }
        let r = d.bounds.insetBy(dx: -16, dy: -16)
        var img = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent { img = d.image(from: r, scale: 2) }
        let out = UIGraphicsImageRenderer(size: r.size).image { c in
            UIColor.white.setFill(); c.fill(CGRect(origin: .zero, size: r.size)); img.draw(in: CGRect(origin: .zero, size: r.size))
        }
        return out.pngData().map { "data:image/png;base64," + $0.base64EncodedString() }
    }

    static func clock(_ s: Int) -> String { "\(s < 0 ? "−" : "")\(abs(s) / 60):" + String(format: "%02d", abs(s) % 60) }
}

// MARK: - the page

struct EconHome: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    @State private var home: Econ.Home?
    @State private var problem: String?
    @AppStorage("nexus.econ.tab") private var tab = "paper1"
    /// the chapter, part or everything (EconChapters' pick)
    @AppStorage("nexus.econ.ch") private var pick = 0
    @State private var askedDecks = false
    // Find examples: the unit and topic asked about, Claude's finds (each kept with Keep), what it is doing
    @State private var findUnit = ""
    @State private var findTopic = ""
    @State private var finding = false
    @State private var found: [JSONValue] = []
    @State private var kept: Set<String> = []
    @State private var findProblem: String?
    /// the part it opens on (Study's shelf goes straight to one), once
    var start: String?
    @State private var started = false

    init(workstreamId: String, start: String? = nil) {
        self.workstreamId = workstreamId
        self.start = start
    }

    var body: some View {
        List {
            if let problem { ProblemNote(what: problem, id: "econ-problem", action: { Task { await load() } }).bareRow() }
            if let h = home {
                ForEach(h.errors, id: \.self) { Text($0).font(.nx(.caption)).foregroundStyle(Theme.late) }
                switch tab {
                case "diagrams": diagrams(h)
                case "terms": terms(h)
                case "examples": examples(h)
                case "evaluation": evaluation(h)
                default: paper1(h)
                }
            } else if problem == nil {
                LoadingNote(what: "Opening Economics")
            }
        }
        .id(tab) // each part opens at its top
        .accessibilityIdentifier("econ-home")
        .safeAreaInset(edge: .top, spacing: 0) { top }
        .studyTool("Economics", id: workstreamId, here: Self.shelfKey(tab))
        .studyRefresh(store)
        .readsLearn(store.workstream(workstreamId), store: store)
        .onAppear { if !started { started = true; if let start { tab = start } } }
        .onAppear { Task { await load() } } // on first showing and on coming back (a new marked piece, a diagram's tries)
    }

    /// the tabs and the chapter, which stay while the list scrolls
    private var top: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Part", selection: $tab) {
                Text("Paper 1").tag("paper1")
                Text("Diagrams").tag("diagrams")
                Text("Terms").tag("terms")
                Text("Examples").tag("examples")
                Text("Evaluation").tag("evaluation")
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("econ-tabs")
            EconChapterBar(pick: $pick)
        }
        .econTop()
    }

    /// the part's key on Study's shelf
    private static func shelfKey(_ tab: String) -> String { tab == "paper1" ? "econ-p1" : tab == "evaluation" ? "econ-eval" : "econ-" + tab }

    private func findExamples() async {
        finding = true; findProblem = nil; kept = []
        defer { finding = false }
        do {
            let v = try await Econ.job("econFindExamples", [("id", .string(workstreamId)), ("unit", .string(findUnit)), ("topic", .string(findTopic))], folder: store.folder)
            if let e = v["error"]?.string { findProblem = e; return }
            found = v["examples"]?.array ?? []
            if found.isEmpty { findProblem = "Claude found none this time: try again, or name a narrower topic." }
        } catch { findProblem = "\(error)" }
    }

    private func keep(_ x: JSONValue) async {
        do {
            _ = try await Econ.call("econExample", [("id", .string(workstreamId)), ("example", x)], folder: store.folder)
            kept.insert(x["title"]?.string ?? "")
            await load()
        } catch { findProblem = "\(error)" }
    }

    private func load() async {
        do { home = try await read(); problem = nil } catch { problem = "\(error)"; return }
        // a subject set up before the decks of Units 1, 2 and 4 gets them as the page opens, once (as on the laptop)
        guard home?.addDecks == true, !askedDecks else { return }
        askedDecks = true
        _ = try? await Econ.call("econSetup", [("id", .string(workstreamId)), ("decks", .bool(true))], folder: store.folder)
        if let again = try? await read() { home = again }
    }

    private func read() async throws -> Econ.Home {
        Econ.Home(try await Econ.call("econ", [("id", .string(workstreamId))], folder: store.folder))
    }

    // MARK: Paper 1

    @ViewBuilder
    private func paper1(_ h: Econ.Home) -> some View {
        Section {
            Text("Paper 1 is one essay question in two parts in 1 h 15 min: (a) explains with a diagram for 10 marks, (b) evaluates with real-world examples for 15. Write an answer, or plan both parts in 10 minutes; Claude marks it against the markbands, looking at your diagrams.")
                .font(.nx(.callout)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("econ-lede")
        }
        let sets = EconPaper2View.sets(workstreamId).count
        if sets > 0 {
            Section {
                NavigationLink { EconPaper2View(workstreamId: workstreamId) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Paper 2").font(.nx(.body, .semibold))
                        Text("\(sets) practice sets with data, 1 h 45 each").font(.nx(.caption)).foregroundStyle(Kit.muted)
                    }
                }
                .accessibilityIdentifier("econ-paper2")
            }
        }
        let groups = EconChapters.groups(h.questions, pick: pick, titles: h.titles, unit: { $0.unit }, words: { $0.a + " " + $0.b })
        if groups.isEmpty { EconNone(what: "questions", pick: pick) }
        ForEach(groups) { g in
            Section {
                ForEach(g.items) { q in
                    let done = h.essays.filter { $0.question == q.id && $0.mode != "plan" }
                    NavigationLink {
                        EconWriteView(workstreamId: workstreamId, question: q, plan: false, unitName: g.label)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("(a) " + q.a).font(.nx(.body))
                            Text("(b) " + q.b).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                            HStack(spacing: 8) {
                                if let best = done.map(\.total).max() { Text("best \(best)/25").foregroundStyle(Theme.accent) }
                                if h.essays.contains(where: { $0.question == q.id && $0.mode == "plan" }) { Text("planned").foregroundStyle(Kit.faint) }
                                if !q.source.isEmpty { Text(q.source).foregroundStyle(Kit.faint).lineLimit(1) }
                            }
                            .font(.nx(.caption))
                        }
                    }
                    .accessibilityIdentifier("econ-q-" + q.id)
                    NavigationLink {
                        EconWriteView(workstreamId: workstreamId, question: q, plan: true, unitName: g.label)
                    } label: {
                        Label("Plan it in 10 minutes", systemImage: "list.bullet.rectangle").font(.nx(.caption))
                    }
                    .accessibilityIdentifier("econ-plan-" + q.id)
                        .padding(.leading, 12)
                }
            } header: { SectionTitle(title: g.label) }
        }
        if !h.essays.isEmpty {
            Section {
                ForEach(h.essays) { e in
                    NavigationLink {
                        EconEssayView(path: e.path)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(h.questions.first { $0.id == e.question }?.a ?? e.question).lineLimit(1)
                                Text("\(e.written)\(e.mode == "plan" ? " · plan" : " · (a) \(e.a)/10 · (b) \(e.b)/15")\(e.minutes.map { " · \($0) min" } ?? "")")
                                    .font(.nx(.caption)).foregroundStyle(Kit.faint)
                            }
                            Spacer()
                            Text("\(e.total)/25").font(.nx(.headline)).monospacedDigit()
                        }
                    }
                    .accessibilityIdentifier("econ-essay")
                }
            } header: { SectionTitle(title: "Marked", count: h.essays.count) }
        }
        if !h.habits.isEmpty {
            Section {
                ForEach(Array(h.habits.enumerated()), id: \.offset) { _, x in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(x.name)
                            Spacer()
                            if x.strong > 0 { Text("\(x.strong) strong").foregroundStyle(Theme.accent) }
                            if x.weak > 0 { Text("\(x.weak) weak").foregroundStyle(Theme.soon) }
                        }
                        Text(x.what).font(.nx(.caption)).foregroundStyle(Kit.muted)
                    }
                }
            } header: { SectionTitle(title: "Habits the marking saw") }
        }
    }

    // MARK: Diagrams

    @ViewBuilder
    private func diagrams(_ h: Econ.Home) -> some View {
        Section {
            Text("Draw each one from memory, then look at the model and tick what you got: what a full-marks version has.")
                .font(.nx(.callout)).foregroundStyle(Kit.muted)
        }
        let shown = Econ.diagrams.filter { d in d.units.contains { EconChapters.has(pick: pick, unit: $0, words: d.title) } }
        let order = EconChapters.groups(shown, unit: { $0.units.first ?? "" }, words: { $0.title }).flatMap(\.items)
        Section {
            if order.isEmpty { EconNone(what: "diagrams", pick: pick) }
            ForEach(order) { d in
                let tries = h.practised.filter { $0["diagram"]?.string == d.id }
                NavigationLink {
                    EconDiagramView(workstreamId: workstreamId, diagram: d)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.title)
                            Text(Econ.chapterWords(d.units, d.title)).font(.nx(.caption)).foregroundStyle(Kit.faint)
                        }
                        Spacer()
                        if let last = tries.last {
                            Text("\(Int(last["got"]?.number ?? 0))/\(Int(last["of"]?.number ?? 0))").font(.nx(.caption, .medium)).foregroundStyle(Kit.muted).monospacedDigit()
                        }
                    }
                }
                .accessibilityIdentifier("econ-diagram-" + d.id)
            }
        }
    }

    // MARK: Terms, examples, evaluation

    @ViewBuilder
    private func terms(_ h: Econ.Home) -> some View {
        let groups = EconChapters.groups(h.terms, pick: pick, titles: h.titles, unit: { $0.unit }, words: { $0.term + " " + $0.def })
        let used = Set(groups.flatMap { $0.items.map(\.deck) })
        // each term is a card of its own deck: the macro one, or that of Units 1, 2 and 4
        let decks = [h.deck, h.moreDeck].filter { used.contains($0) }
        Section {
            Text("Definitions as Paper 1 wants them. They are cards too: open their deck to review them, or to change or remove one.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            ForEach(decks, id: \.self) { d in
                if let path = deckPath(d) {
                    NavigationLink { DeckView(workstreamId: workstreamId, path: path) } label: {
                        Label(d == h.moreDeck ? "Micro and global cards" : "Macro cards", systemImage: "rectangle.stack")
                    }
                    .accessibilityIdentifier("econ-deck-" + d)
                }
            }
        }
        if groups.isEmpty { EconNone(what: "terms", pick: pick) }
        ForEach(groups) { g in
            Section {
                ForEach(Array(g.items.enumerated()), id: \.offset) { _, t in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.term).font(.nx(.body, .semibold))
                        Text(t.def).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    }
                }
            } header: { SectionTitle(title: g.label) }
        }
    }

    private func deckPath(_ id: String) -> String? {
        StudyLibrary.shared.study(workstreamId)?.decks.first { $0.deck?.id == id || $0.fileId == id }?.path
    }

    private func findUnits(_ h: Econ.Home) -> [String] {
        h.units.map(\.code).filter { EconChapters.has(pick: pick, unit: $0) }.sorted(by: EconChapters.before)
    }

    private func inPick(_ x: JSONValue) -> Bool {
        let words: String = Self.exampleWords(x)
        let units: [String] = [x["unit"]?.string ?? ""] + (x["covers"]?.array?.compactMap(\.string) ?? [])
        return units.contains { EconChapters.has(pick: pick, unit: $0, words: words) }
    }

    private static func exampleWords(_ x: JSONValue) -> String { "\(x["title"]?.string ?? "") \(x["what"]?.string ?? "")" }

    @ViewBuilder
    private func examples(_ h: Econ.Home) -> some View {
        Section { Text("Your real-world examples for part (b). Claude finds more on the web: pick a unit, name a topic if you like, and keep the ones you want.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
        Section {
            Picker("Unit", selection: $findUnit) {
                ForEach(findUnits(h), id: \.self) { u in Text(h.unitName(u)).tag(u) }
            }
            .accessibilityIdentifier("econ-find-unit")
            TextField("A topic (optional), e.g. minimum wages", text: $findTopic)
                .accessibilityIdentifier("econ-find-topic")
            Button { Task { await findExamples() } } label: {
                if finding { HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Searching the web…") } } else { Label("Find examples", systemImage: "globe") }
            }
            .disabled(finding || findUnit.isEmpty)
            .accessibilityIdentifier("econ-find")
            if let findProblem { Text(findProblem).font(.nx(.caption)).foregroundStyle(Theme.late) }
            ForEach(Array(found.enumerated()), id: \.offset) { _, x in
                let title = x["title"]?.string ?? ""
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text([title, x["country"]?.string, x["year"]?.string].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.nx(.body, .semibold))
                        if let w = x["what"]?.string, !w.isEmpty { Text(w).font(.nx(.subheadline)) }
                        if let n = x["numbers"]?.string, !n.isEmpty { Text(n).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                        if let s = x["source"]?.string, !s.isEmpty { Text(s).font(.nx(.caption)).foregroundStyle(Kit.faint) }
                    }
                    Spacer()
                    if kept.contains(title) { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                    else { Button("Keep") { Task { await keep(x) } }.softButton().accessibilityIdentifier("econ-find-keep") }
                }
                // .contain: the row's id would otherwise be taken by the Keep button inside it too
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("econ-found")
            }
        } header: { SectionTitle(title: "Find more") }
        .onAppear { if !findUnits(h).contains(findUnit) { findUnit = findUnits(h).first ?? "" } }
        .onChange(of: pick) { if !findUnits(h).contains(findUnit) { findUnit = findUnits(h).first ?? "" } }
        // the few to know (core: true) first, numbered as on the laptop; each opens to its full explanation when tapped
        let allCore = h.examples.filter { $0["core"]?.bool == true }
        let core = Array(allCore.enumerated()).filter { inPick($0.element) }
        if !core.isEmpty {
            Section {
                ForEach(core, id: \.offset) { i, x in EconExampleRow(x: x, n: i + 1, units: h.units, terms: h.terms, folder: h.folder) }
            } header: { SectionTitle(title: "The ones to know") }
        }
        let rest = h.examples.filter { $0["core"]?.bool != true && inPick($0) }
        if core.isEmpty && rest.isEmpty { EconNone(what: "examples", pick: pick) }
        ForEach(EconChapters.groups(rest, titles: h.titles, unit: { $0["unit"]?.string ?? "" }, words: Self.exampleWords)) { g in
            Section {
                ForEach(Array(g.items.enumerated()), id: \.offset) { _, x in EconExampleRow(x: x, n: 0, units: h.units, terms: h.terms, folder: h.folder) }
            } header: { SectionTitle(title: allCore.isEmpty ? g.label : "Extras · \(g.label)") }
        }
    }

    @ViewBuilder
    private func evaluation(_ h: Econ.Home) -> some View {
        Section {
            ForEach(Array(h.angles.enumerated()), id: \.offset) { _, a in
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.name).font(.nx(.body, .semibold))
                    Text(a.ask).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                }
            }
        } header: { SectionTitle(title: "Evaluation angles") }
        let topics = EconChapters.groups(h.topics, pick: pick, unit: { $0.unit }, words: { $0.title }).flatMap(\.items)
        if !topics.isEmpty { Section {
            ForEach(topics) { t in
                NavigationLink {
                    EconDrillView(workstreamId: workstreamId, topic: t)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.title)
                        Text("\(t.pro.count) for · \(t.con.count) against · drill it").font(.nx(.caption)).foregroundStyle(Kit.faint)
                    }
                }
                .accessibilityIdentifier("econ-topic-" + t.id)
            }
        } header: { SectionTitle(title: "Drill: a few lines of evaluation, marked out of 4") } }
        if !h.drills.isEmpty {
            Section {
                ForEach(Array(h.drills.enumerated()), id: \.offset) { _, d in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d["topic"]?.string ?? "")
                            Text(d["comment"]?.string ?? "").font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2)
                        }
                        Spacer()
                        Text("\(Int(d["score"]?.number ?? 0))/4").font(.nx(.headline)).monospacedDigit()
                    }
                }
            } header: { SectionTitle(title: "Recent drills") }
        }
        // the coursebook's lists (who gains, costs, limits), by chapter
        let chapters = Set(h.lists.map(\.ch)).filter { EconChapters.picks(pick, $0) }.sorted()
        ForEach(chapters, id: \.self) { c in
            Section {
                ForEach(h.lists.filter { $0.ch == c }) { l in
                    NavigationLink { EconListView(list: l) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.title)
                            Text(l.points.count == 1 ? "1 point" : "\(l.points.count) points").font(.nx(.caption)).foregroundStyle(Kit.faint)
                        }
                    }
                    .accessibilityIdentifier("econ-list-" + l.id)
                }
            } header: { SectionTitle(title: EconChapterBar.words(c)) }
        }
        if topics.isEmpty && chapters.isEmpty { EconNone(what: "evaluation lists", pick: pick) }
    }
}

// MARK: - a pad to draw on

struct EconPad: UIViewRepresentable {
    @Binding var drawing: PKDrawing
    func makeUIView(context: Context) -> PKCanvasView {
        let v = PadCanvas()
        v.drawingPolicy = .anyInput // a finger draws too, as on the laptop (.default lets only the Pencil draw where Settings says so, the simulator included)
        v.isScrollEnabled = false // the page scrolls, not the pad
        v.tool = PKInkingTool(.pen, color: .label, width: 3)
        v.backgroundColor = .clear
        v.isOpaque = false
        v.drawing = drawing
        v.delegate = context.coordinator
        v.accessibilityIdentifier = "econ-pad"
        return v
    }
    func updateUIView(_ v: PKCanvasView, context: Context) { if v.drawing != drawing { v.drawing = drawing } }
    func makeCoordinator() -> Coord { Coord(self) }
    final class Coord: NSObject, PKCanvasViewDelegate {
        var pad: EconPad
        init(_ p: EconPad) { pad = p }
        func canvasViewDrawingDidChange(_ v: PKCanvasView) { pad.drawing = v.drawing }
    }
}

/// A canvas whose strokes win over the navigation's swipe back: on iOS 26 a sideways drag anywhere on a page goes back, so a
/// finger drawing left to right closed the page. Back still works from the rest of the page.
final class PadCanvas: PKCanvasView {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        var r: UIResponder? = self
        while let next = r?.next {
            if let nav = next as? UINavigationController {
                nav.interactivePopGestureRecognizer?.require(toFail: drawingGestureRecognizer)
                if #available(iOS 26.0, *) { nav.interactiveContentPopGestureRecognizer?.require(toFail: drawingGestureRecognizer) }
                return
            }
            r = next
        }
    }
}

struct EconPadBox: View {
    let title: String
    @Binding var drawing: PKDrawing
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.nx(.caption, .medium)).foregroundStyle(Kit.muted)
                Spacer()
                if !drawing.strokes.isEmpty { Button("Clear") { drawing = PKDrawing() }.font(.nx(.caption)) }
            }
            EconPad(drawing: $drawing)
                .frame(height: 260)
                .background(Kit.paper, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).stroke(Kit.line))
        }
    }
}

// MARK: - one diagram

struct EconDiagramView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    let workstreamId: String
    let diagram: Econ.Diagram
    @State private var drawing = PKDrawing()
    @State private var shown = false
    @State private var got: Set<Int> = []
    @State private var saved: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(Econ.chapterWords(diagram.units, diagram.title)).font(.nx(.caption)).foregroundStyle(Kit.faint)
                if !shown {
                    Text("Draw it from memory first: axes labelled, curves named, the change and the new equilibrium.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                    EconPadBox(title: "Your drawing", drawing: $drawing)
                    Button("Show the model") { withAnimation(Kit.spring) { shown = true } }
                        .buttonStyle(.kitPrimary)
                        .accessibilityIdentifier("econ-show-model")
                } else {
                    if let img = Econ.picture(diagram.id, dark: scheme == .dark) {
                        Image(uiImage: img).resizable().scaledToFit().frame(maxWidth: 560).frame(maxWidth: .infinity)
                            .accessibilityIdentifier("econ-model")
                    }
                    if !drawing.strokes.isEmpty {
                        Image(uiImage: drawing.image(from: drawing.bounds.insetBy(dx: -8, dy: -8), scale: 1)).resizable().scaledToFit().frame(maxHeight: 180)
                            .frame(maxWidth: .infinity).kitSurface()
                    }
                    Text("Tick what yours had").font(.nx(.headline))
                    ForEach(Array(diagram.check.enumerated()), id: \.offset) { i, c in
                        Button {
                            if got.contains(i) { got.remove(i) } else { got.insert(i) }
                        } label: {
                            Label(c, systemImage: got.contains(i) ? "checkmark.circle.fill" : "circle").foregroundStyle(got.contains(i) ? Theme.accent : Kit.ink)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("econ-check-\(i)")
                    }
                    Text("How to explain it").font(.nx(.headline))
                    Text(diagram.explain).font(.nx(.body))
                    if let saved { Text(saved).font(.nx(.callout)).foregroundStyle(Theme.accent).accessibilityIdentifier("econ-diagram-saved") }
                    Button("Save: \(got.count) of \(diagram.check.count)") { Task { await save() } }
                        .buttonStyle(.kitPrimary)
                        .disabled(saved != nil)
                        .accessibilityIdentifier("econ-diagram-save")
                }
            }
            .padding()
        }
        .accessibilityIdentifier("econ-page") // the page's own scroll view, for the UI tests (a pad is a scroll view too)
        .navigationTitle(diagram.title)
    }

    private func save() async {
        var args: [(String, JSONValue)] = [("id", .string(workstreamId)), ("diagram", .string(diagram.id)), ("of", .number(Double(diagram.check.count))),
                                           ("got", .array(got.sorted().map { .string(diagram.check[$0]) })),
                                           ("missed", .array(diagram.check.indices.filter { !got.contains($0) }.map { .string(diagram.check[$0]) }))]
        if let p = Econ.png(drawing) { args.append(("png", .string(p))) }
        do { _ = try await Econ.call("econDiagram", args, folder: store.folder); saved = "Saved: \(got.count) of \(diagram.check.count)." } catch { saved = "Not saved: \(error)" }
    }
}

// MARK: - writing an answer (or a plan) and its marking

/// A Paper 1 answer started this session, outside its page, so going elsewhere and back finds the clock and the drawings where
/// they were (the draft file keeps the words and the clock too), as the laptop's Running now (asks audit, Dec 5: the clock reset).
@MainActor
enum EconKept {
    static var started: [String: Date] = [:]
    static var drawings: [String: (a: PKDrawing, b: PKDrawing)] = [:]
}

struct EconWriteView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    let workstreamId: String
    let question: Econ.Question
    let plan: Bool
    let unitName: String
    @State private var planText = ""
    @State private var a = ""
    @State private var b = ""
    @State private var drawA = PKDrawing()
    @State private var drawB = PKDrawing()
    @State private var started: Date?
    @State private var now = Date()
    @State private var loaded = false
    @State private var marking = false
    @State private var problem: String?
    @State private var grade: JSONValue?
    @State private var model = "sonnet"
    @State private var showDiagram: Econ.Diagram?

    private var limit: Int { plan ? 10 * 60 : 75 * 60 }
    private var arg: String { (plan ? "plan-" : "answer-") + question.id }
    private var keptKey: String { workstreamId + "/" + arg }
    private var draftURL: URL? {
        guard let w = store.workstream(workstreamId) else { return nil }
        return store.folder.appendingPathComponent(w.folder + "/study/econ/drafts/" + arg.replacingOccurrences(of: "[\\\\/:*?\"<>|]", with: "_", options: .regularExpression) + ".md")
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    questionCard.id("econ-top")
                    if let g = grade { EconGradeView(grade: g) } else { writing }
                }
                .padding()
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.immediately)
            .accessibilityIdentifier("econ-page")
            // the grade replaces the boxes: show it from its top, not where the boxes were scrolled to
            .onChange(of: grade == nil) { withAnimation { reader.scrollTo("econ-top", anchor: .top) } }
        }
        .navigationTitle(plan ? "Plan" : "Paper 1")
        .toolbar {
            ToolbarItem(placement: .principal) {
                if grade == nil, let s = started {
                    let left = limit - Int(now.timeIntervalSince(s))
                    Text(Econ.clock(left)).font(.nx(.headline)).monospacedDigit().foregroundStyle(left < 0 ? Theme.late : Kit.ink)
                        .accessibilityIdentifier("econ-clock")
                }
            }
        }
        .onAppear { readDraft(); keepRun() }
        .onDisappear { if grade == nil && started != nil { EconKept.drawings[keptKey] = (drawA, drawB) } }
        .task {
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(1)); now = Date() }
        }
        .onChange(of: planText) { keep() }
        .onChange(of: a) { keep() }
        .onChange(of: b) { keep() }
        .sheet(item: $showDiagram) { d in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let img = Econ.picture(d.id, dark: scheme == .dark) { Image(uiImage: img).resizable().scaledToFit() }
                        ForEach(d.check, id: \.self) { Label($0, systemImage: "checkmark").font(.nx(.callout)) }
                        Text(d.explain).font(.nx(.callout)).foregroundStyle(Kit.muted)
                    }
                    .padding()
                }
                .navigationTitle(d.title)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showDiagram = nil } } }
            }
        }
    }

    @ViewBuilder
    private var questionCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(unitName).font(.nx(.caption)).foregroundStyle(Kit.faint)
            Text("(a) \(question.a) [10]").font(.nx(.body, .semibold))
            Text("(b) \(question.b) [15]").font(.nx(.body, .semibold))
            let fit = Econ.diagramsFor(question.a + " " + question.b, unit: question.unit)
            if !fit.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(fit.prefix(4)) { d in
                            Button(d.title) { showDiagram = d }.buttonStyle(.kit).font(.nx(.caption))
                        }
                    }
                }
                .accessibilityIdentifier("econ-fit")
            }
        }
        .padding(14)
        .kitSurface()
    }

    @ViewBuilder
    private var writing: some View {
        if started == nil {
            Button(plan ? "Start the 10 minutes" : "Start the clock: 1 h 15 min") { started = Date(); keepRun(); keep() }
                .buttonStyle(.kitPrimary)
                .accessibilityIdentifier("econ-start")
        }
        box(plan ? "Your plan for both parts" : "Plan (not marked)", text: $planText, id: "econ-plan", lines: plan ? 10 : 4)
        if !plan {
            box("(a) Your answer", text: $a, id: "econ-a", lines: 10)
            EconPadBox(title: "Diagram for (a)", drawing: $drawA)
            box("(b) Your answer", text: $b, id: "econ-b", lines: 12)
            EconPadBox(title: "Diagram for (b)", drawing: $drawB)
        }
        if let problem { Text(problem).foregroundStyle(Theme.late).font(.nx(.callout)).accessibilityIdentifier("econ-mark-problem") }
        HStack {
            Picker("Model", selection: $model) {
                Text("Sonnet").tag("sonnet")
                Text("Opus").tag("opus")
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 220)
            Spacer()
            Button { Task { await mark() } } label: {
                if marking { HStack { ProgressView(); Text("Claude is marking…") } } else { Text(plan ? "Check the plan" : "Mark it") }
            }
            .buttonStyle(.kitClaude)
            .disabled(marking)
            .accessibilityIdentifier("econ-mark")
        }
        Text("\(words(planText) + words(a) + words(b)) words").font(.nx(.caption)).foregroundStyle(Kit.faint)
    }

    private func box(_ title: String, text: Binding<String>, id: String, lines: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.nx(.caption, .medium)).foregroundStyle(Kit.muted)
            TextEditor(text: text)
                .font(.nx(.body))
                .frame(minHeight: CGFloat(lines) * 22)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Kit.paper, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).stroke(Kit.line))
                .accessibilityIdentifier(id)
        }
    }

    private func words(_ s: String) -> Int { s.split(whereSeparator: \.isWhitespace).count }

    private func mark() async {
        marking = true; problem = nil
        defer { marking = false }
        var args: [(String, JSONValue)] = [("id", .string(workstreamId)), ("question", .string(question.id)), ("mode", .string(plan ? "plan" : "answer")),
                                           ("plan", .string(planText)), ("a", .string(a)), ("b", .string(b)), ("model", .string(model))]
        if let s = started { args.append(("minutes", .number(max(1, Date().timeIntervalSince(s) / 60)))) }
        if let p = Econ.png(drawA) { args.append(("drawA", .string(p))) }
        if let p = Econ.png(drawB) { args.append(("drawB", .string(p))) }
        do {
            let v = try await Econ.job("econMark", args, folder: store.folder)
            grade = v["grade"]
            if let u = draftURL { try? FileManager.default.removeItem(at: u) }
            EconKept.started[keptKey] = nil
            EconKept.drawings[keptKey] = nil
            RunningNow.shared.clear("econ:" + keptKey)
        } catch { problem = "\(error)" }
    }

    // the unmarked answer, kept in the subject's folder as the laptop keeps it (study/econ/drafts/<answer|plan>-<question>.md)
    private func readDraft() {
        guard !loaded else { return }
        loaded = true
        // what this session kept (the clock, the drawings), then the draft file
        if let s = EconKept.started[keptKey] { started = s }
        if let d = EconKept.drawings[keptKey] { drawA = d.a; drawB = d.b }
        guard let u = draftURL, let text = try? FolderAccess.read(u) else { return }
        let t = text.replacingOccurrences(of: "\r\n", with: "\n")
        guard let head = t.range(of: " -->\n<!-- plan -->\n"), let ra = t.range(of: "\n<!-- a -->\n"), let rb = t.range(of: "\n<!-- b -->\n") else { return }
        if let brace = t[..<head.lowerBound].range(of: "{"), let h = try? JSONValue.parse(String(t[brace.lowerBound..<head.lowerBound])), let c = h["clock"]?.number, c > 0 {
            if started == nil { started = Date(timeIntervalSince1970: c / 1000) }
        }
        planText = String(t[head.upperBound..<ra.lowerBound])
        a = String(t[ra.upperBound..<rb.lowerBound])
        b = String(t[rb.upperBound...]).replacingOccurrences(of: "\n$", with: "", options: .regularExpression)
    }

    /// the clock outside the page, and a Running now row that goes back to the subject's Study
    private func keepRun() {
        guard let s = started, grade == nil else { return }
        EconKept.started[keptKey] = s
        let until: Date = s.addingTimeInterval(TimeInterval(limit))
        RunningNow.shared.put(.init(id: "econ:" + keptKey, label: plan ? "Economics plan" : "Economics Paper 1", detail: unitName, until: until, since: nil, screen: .studyPage(workstreamId)))
    }

    private func keep() {
        guard loaded, grade == nil, let u = draftURL, store.snapshot.readOnlyReason == nil else { return }
        let clock: JSONValue = started.map { .number(($0.timeIntervalSince1970 * 1000).rounded()) } ?? .null
        let head = JSONValue.object([("saved", .number((Date().timeIntervalSince1970 * 1000).rounded())), ("clock", clock)]).text
        let text = "<!-- Nexus (Economics › Paper 1): your unmarked answer, saved as you write \(head) -->\n<!-- plan -->\n\(planText)\n<!-- a -->\n\(a)\n<!-- b -->\n\(b)\n"
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FolderAccess.write(u, text)
    }
}

/// Claude's marking: each part's mark and band, what earned it, what held it back and what to do next; the elements; the overall.
struct EconGradeView: View {
    let grade: JSONValue
    private static let names = ["terms": "Key terms", "diagram": "Diagram", "theory": "Theory explained", "application": "Applied to the question",
                                "examples": "Real-world examples", "evaluation": "Evaluation", "judgement": "Judgement", "structure": "Structure"]
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(Int(grade["total"]?.number ?? 0))").font(.nx(size: 44, .bold, display: true)).monospacedDigit()
                Text("/ \(Int(grade["max"]?.number ?? 25))").font(.nx(.title3)).foregroundStyle(Kit.muted)
                Spacer()
            }
            .accessibilityIdentifier("econ-grade")
            if let o = grade["overall"]?.string, !o.isEmpty { Text(o).font(.nx(.body)) }
            ForEach(["a", "b"], id: \.self) { k in
                if let p = grade[k], grade["planOnly"]?.bool != true || p["mark"]?.number != nil {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("(\(k))").font(.nx(.headline))
                            Text("\(Int(p["mark"]?.number ?? 0))/\(Int(p["max"]?.number ?? 0))").font(.nx(.headline)).monospacedDigit()
                            if let band = p["band"]?.string, !band.isEmpty { Text("band \(band)").font(.nx(.caption)).foregroundStyle(Kit.muted) }
                        }
                        list("Earned it", p["met"], Theme.accent)
                        list("Held it back", p["missed"], Theme.soon)
                        list("Next time", p["next"], Kit.ink)
                    }
                    .padding(14)
                    .kitSurface()
                }
            }
            let els = grade["elements"]?.array ?? []
            if !els.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("What the examiner looks for").font(.nx(.headline))
                    ForEach(Array(els.enumerated()), id: \.offset) { _, e in
                        let v = e["verdict"]?.string ?? ""
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: v == "strong" ? "checkmark.circle.fill" : v == "partial" ? "circle.lefthalf.filled" : "xmark.circle")
                                .foregroundStyle(v == "strong" ? Theme.accent : v == "partial" ? Theme.soon : Theme.late)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("(\(e["part"]?.string ?? "")) " + (Self.names[e["key"]?.string ?? ""] ?? (e["key"]?.string ?? ""))).font(.nx(.subheadline, .medium))
                                if let c = e["comment"]?.string, !c.isEmpty { Text(c).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                            }
                        }
                    }
                }
            }
            Text("Saved with your diagrams in study/econ/essays; it shows under Marked.").font(.nx(.caption)).foregroundStyle(Kit.faint)
        }
    }

    @ViewBuilder
    private func list(_ title: String, _ v: JSONValue?, _ tint: Color) -> some View {
        let items = v?.array?.compactMap(\.string) ?? []
        if !items.isEmpty {
            Text(title).font(.nx(.caption, .medium)).foregroundStyle(tint)
            ForEach(items, id: \.self) { Text("• " + $0).font(.nx(.callout)) }
        }
    }
}

/// A marked piece as the backend wrote it (study/econ/essays/*.md).
struct EconEssayView: View {
    @Environment(NexusStore.self) private var store
    let path: String
    var body: some View {
        ScrollView {
            Text((try? FolderAccess.read(store.folder.appendingPathComponent(path))).map { (try? AttributedString(markdown: $0, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString($0) } ?? AttributedString("This piece is no longer in the folder."))
                .font(.nx(.body))
                .textSelection(.enabled)
                .frame(maxWidth: 760, alignment: .leading)
                .padding()
                .frame(maxWidth: .infinity)
        }
        .navigationTitle((path as NSString).lastPathComponent.replacingOccurrences(of: ".md", with: ""))
    }
}

// MARK: - the evaluation drill

struct EconDrillView: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let topic: Econ.Topic
    @State private var claim = ""
    @State private var text = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var result: JSONValue?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(topic.title).font(.nx(.title3, .semibold))
                if !topic.pro.isEmpty { points("For", topic.pro) }
                if !topic.con.isEmpty { points("Against", topic.con) }
                Text("The claim to evaluate").font(.nx(.caption, .medium)).foregroundStyle(Kit.muted)
                WrittenField(text: $claim, placeholder: "e.g. Raising interest rates is the best way to bring inflation down", boxed: true, id: "econ-claim")
                Text("A few lines: both sides, an angle or two, an example, a judgement").font(.nx(.caption, .medium)).foregroundStyle(Kit.muted)
                TextEditor(text: $text)
                    .frame(minHeight: 180)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(Kit.paper, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).stroke(Kit.line))
                    .accessibilityIdentifier("econ-drill-text")
                if let problem { Text(problem).foregroundStyle(Theme.late).font(.nx(.callout)) }
                Button { Task { await check() } } label: {
                    if busy { HStack { ProgressView(); Text("Claude is reading it…") } } else { Text("Check my evaluation") }
                }
                .buttonStyle(.kitClaude)
                .disabled(busy)
                .accessibilityIdentifier("econ-drill-check")
                if let r = result {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(Int(r["score"]?.number ?? 0)) / 4").font(.nx(size: 32, .bold, display: true)).accessibilityIdentifier("econ-drill-score")
                        if let c = r["comment"]?.string { Text(c) }
                        if let used = r["used"]?.array?.compactMap(\.string), !used.isEmpty { Text("Used: " + used.joined(separator: ", ")).font(.nx(.callout)).foregroundStyle(Theme.accent) }
                        if let missed = r["missed"]?.array?.compactMap(\.string), !missed.isEmpty { Text("Missed: " + missed.joined(separator: ", ")).font(.nx(.callout)).foregroundStyle(Theme.soon) }
                        if let n = r["next"]?.string, !n.isEmpty { Text("Next: " + n).font(.nx(.callout)) }
                    }
                    .padding(14)
                    .kitSurface()
                }
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.immediately)
        .accessibilityIdentifier("econ-page")
        .navigationTitle("Evaluation drill")
        .onAppear { if claim.isEmpty { claim = topic.title } }
    }

    private func points(_ title: String, _ p: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.nx(.caption, .medium)).foregroundStyle(Kit.muted)
            ForEach(p, id: \.self) { Text("• " + $0).font(.nx(.callout)) }
        }
    }

    private func check() async {
        busy = true; problem = nil
        defer { busy = false }
        do {
            result = try await Econ.job("econDrill", [("id", .string(workstreamId)), ("topic", .string(topic.title)), ("claim", .string(claim)), ("text", .string(text))], folder: store.folder)
        } catch { problem = "\(error)" }
    }
}

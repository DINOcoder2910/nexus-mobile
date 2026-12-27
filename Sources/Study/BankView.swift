import SwiftUI
import NexusCore

/// Where a question of the bank opens (a paper and its question).
struct BankTarget: Hashable, Identifiable {
    var paper: String
    var q: String
    /// back to the questions list at this question (a board opened from the list), not to its page
    var list = false
    /// that list was one paper's
    var inPaper: String?
    var id: String { paper + "#" + q }
}

/// The question bank (a subject's Study › Question bank), as the laptop's `Bank.tsx` has it, in five tabs (BankTabs.swift): Practise
/// (BankPractise: sets of whole questions, one at a time), Questions (each with its unit, type, marks, command term and difficulty,
/// filtered; what is listed can be practised as it stands), Papers (the ones you're working on on top: pinned, or written on in the
/// last two weeks and not all done, each with how much of it is written on and done), Tests and Mistakes. One paper's bank (`paper`)
/// has no tabs: the paper, then its questions. A question opens on its own page (BankQuestionView). A paper not sorted yet has Sort it, and
/// one with no markscheme Write a markscheme: both run here on the laptop's own backend (BankLibrary), as everything it shows does.
/// The questions are cards, or since Dec 26 2026 a table (`table`), under the same filters.
struct BankView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    let workstreamId: String
    /// One paper only (its questions), or every paper.
    var paper: String?

    @State private var filter = BankFilter()
    @State private var order: String
    @State private var rows: [BankRow] = []
    @State private var open: BankTarget?
    @State private var openPaper: String?
    @Environment(\.pushPage) private var pushPage
    /// every question shown in full (the default), or one line each; the ones folded or opened against that
    @AppStorage("bank.full") private var full = true
    @State private var against: Set<String> = []
    /// the questions as "cards" or in the one "table"; there, the rows' version, their cells, and on a narrow screen the ones opened
    @AppStorage("bank.look") private var look = "cards"
    @State private var rowsAt = 0
    @State private var cells = BankCells()
    @State private var opened: Set<String> = []
    /// each question's markscheme part under it
    @AppStorage("bank.markschemes") private var showMs = false
    /// finding papers (the practice sheet finder's filters, and where each is from), their order, and all of them shown
    @State private var pf: PaperFilter
    /// the paper whose board is being made (finding a board already holding it reads the subject's boards): "Opening…" on it
    @State private var opening: String?
    /// The paper whose label is open (SheetLabelView: what it is, in his words).
    @State private var labelling: String?
    @State private var pOrder: String
    @State private var allPapers = false
    /// Make a test (TestMakerView: the papers, units and so many of each kind; Claude's own new questions are its last choice),
    /// and the test made, opened
    @State private var making = false
    @State private var openTest: String?
    /// a practice set, where it opens as a page of this view's own (the iPhone)
    @State private var openSet: BankSetTarget?
    /// Practise these was pressed: the set is being made
    @State private var practising = false
    /// the subjects whose papers were all made boards this run (makeBoards: every paper is a board, Dec 14 2026)
    nonisolated(unsafe) private static var boarded: Set<String> = []
    /// the paper whose first pages show (Peek)
    @State private var peek: String?
    /// the big filter sheets (All filters, Dec 14): the questions' and the papers'
    @State private var bigQ = false
    @State private var bigP = false

    private var lib: BankLibrary { BankLibrary.shared }
    /// Each subject's order of the questions, kept while the app runs (opening a question or a paper and coming back keeps it).
    nonisolated(unsafe) private static var orders: [String: String] = [:]
    /// Each subject's papers' filters and order, kept while the app runs.
    nonisolated(unsafe) private static var paperFilters: [String: PaperFilter] = [:]
    nonisolated(unsafe) private static var paperOrders: [String: String] = [:]
    /// each list whose table opened this run on the view it was left on (settle)
    nonisolated(unsafe) private static var settled: Set<String> = []
    /// the orders bank.rs knows, as the laptop's Bank.tsx names them
    static let orderNames: [(id: String, label: String)] = [("", "Paper order"), ("origin", "Where it's from"), ("number", "Question number"), ("unit", "Unit"), ("recent", "Last worked on"), ("added", "Newest added")]
    /// the papers' orders, as the laptop's Bank.tsx names them: their folder, where they're from, their first unit, A–Z
    static let paperOrderNames: [(id: String, label: String)] = [("", "Folder"), ("origin", "Where it's from"), ("unit", "Unit"), ("added", "Newest added"), ("az", "A–Z")]
    /// the papers shown before Show all (the questions of every paper are below them)
    static let fold = 12

    /// On the iPad a question and a paper's list open as pages of the stack's path (Screen), so a board opened from them closes
    /// back to them, and Back goes one page at a time (Dec 2 2026); on the iPhone (and outside a screen) as pages of their own.
    private var pages: ((Screen) -> Void)? { Device.isPhone ? nil : pushPage }
    private func show(_ t: BankTarget) {
        // a small "Opening…" sign until the question is in (BankQuestionView), and a second press meanwhile pushes nothing more
        // (each press used to push the question again)
        let label = (t.q.first?.isNumber == true ? "Q" : "") + t.q + " · " + BoardOpening.name(t.paper)
        guard BoardOpening.shared.start(BoardOpening.questionKey(t.paper, t.q), label) else { return }
        if let go = pages { go(.bankQuestion(workstreamId, t.paper, t.q)) } else { open = t }
    }
    private func showPaper(_ p: String) {
        if let go = pages { go(.bank(workstreamId, p)) } else { openPaper = p }
    }

    init(workstreamId: String, paper: String? = nil) {
        self.workstreamId = workstreamId
        self.paper = paper
        _order = State(initialValue: Self.orders[workstreamId] ?? "")
        _pf = State(initialValue: Self.paperFilters[workstreamId] ?? PaperFilter())
        _pOrder = State(initialValue: Self.paperOrders[workstreamId] ?? "")
        // as the list last was (back from a board): its filters and its questions from the start, so it opens where it was
        let key = workstreamId + "|" + (paper ?? "")
        _filter = State(initialValue: BankLibrary.shared.filters[key] ?? BankFilter())
        _rows = State(initialValue: BankLibrary.shared.shownRows[key]?.rows ?? [])
    }

    private func showSet(_ id: String) {
        if let go = pages { go(.bankSet(workstreamId, id)) } else { openSet = BankSetTarget(id: id) }
    }

    /// The tab it is on: the one picked last, else Practise once a paper is sorted. One paper's bank has none.
    private var tab: BankTab {
        lib.tabs[workstreamId] ?? (lib.bank(workstreamId)?.papers.contains(where: \.sorted) == false ? .papers : .practise)
    }
    private var tabPicked: Binding<BankTab> { Binding(get: { tab }, set: { lib.tabs[workstreamId] = $0 }) }
    /// the questions are on the page
    private var listsQuestions: Bool { paper != nil || tab == .questions }

    private var listKey: String { workstreamId + "|" + (paper ?? "") }

    // the list and its own modifiers; body adds the page destinations, the board pass and the alert (train 16: one chain was too long
    // for the type checker once Make a test, All filters and Link repeats met)
    @ViewBuilder private var listBody: some View {
        let b = lib.bank(workstreamId)
        // (a ZStack: a page that turns from loading into its tabs would run each .task again)
        ZStack { place(b) }
        .onAppear { if let f = lib.filters[listKey] { filter = f } }
        .onChange(of: store.openBoard?.path) { _, _ in opening = nil }
        .onChange(of: filter) { _, f in lib.filters[listKey] = f }
        // filters set from outside (Study block, Practise now) while it is already here
        .onChange(of: lib.filters[listKey]) { _, f in if let f, f != filter { leaveView(); filter = f } }
        .onChange(of: pf) { _, f in Self.paperFilters[workstreamId] = f }
        .onChange(of: pOrder) { _, o in Self.paperOrders[workstreamId] = o }
        // a board opened from the list closed (the iPhone, where the list stays under it): its new ink shows
        .onChange(of: store.openBoard == nil) { _, closed in
            guard closed else { return }
            BankClip.forget()
            BankClip.forgetPictures()
            if lib.returnTo?.target.list == true { lib.returnTo = nil; lib.lastAt = nil }
        }
        // the All filters sheets hang here, off the List: a sheet on a List row is dropped when the row is rebuilt (a filter
        // change reloads the rows just as All filters is pressed), so the press opened nothing (Dec 16)
        .sheet(isPresented: $bigQ) {
            BankAllFilters(title: "All filters: questions", countText: Self.plural(rows.count, "question"), idPrefix: "bank-fm", presets: questionPresets(),
                           sections: qSheetSections(), all: $filter.all, or: $filter.or, match: $filter.match, not: $filter.not,
                           addedWords: qAddedWords, clearAdded: clearQAdded, setKeys: filter.setKeys) { filter = BankFilter(find: filter.find) }
        }
        .sheet(isPresented: $bigP) {
            BankAllFilters(title: "All filters: papers", countText: Self.plural(pSheetCount(), "paper"), idPrefix: "bank-pfm", presets: pSheetPresets(),
                           sections: pSheetSections(), all: $pf.all, or: $pf.or, match: $pf.match, not: $pf.not,
                           addedWords: pAddedWords, clearAdded: clearPAdded, setKeys: pf.setKeys) { pf = PaperFilter(find: pf.find) }
        }
        .navigationTitle(paper.flatMap { p in b?.papers.first { $0.path == p }?.title } ?? "Question bank")
        .navigationBarTitleDisplayMode(.inline)
        .studyRefresh(store)
        .task(id: StudyLibrary.shared.study(workstreamId)?.sheets.sheets.count ?? -1) { lib.refresh(workstreamId, store: store) }
        .task(id: "\(listsQuestions)|\(filter)|\(order)|\(paper ?? "")|\(lib.version)") {
            guard listsQuestions else { return }
            let ask = "\(filter)|\(order)|\(lib.version)"
            // the questions shown last time, for the same ask: nothing to read again
            if let shown = lib.shownRows[listKey], shown.ask == ask, !rows.isEmpty, rows.map(\.id) == shown.rows.map(\.id) { return }
            var f = filter
            f.paper = paper ?? ""
            let got = await lib.questions(workstreamId, f, order: order, folder: store.folder)
            if !Task.isCancelled {
                rows = got
                rowsAt += 1
                lib.shownRows[listKey] = (ask, got)
            }
        }
        .toolbar {
            if listsQuestions { ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("Order", selection: Binding(get: { order }, set: { setOrder($0) })) {
                        ForEach(orderChoices, id: \.id) { o in Text(o.label).tag(o.id) }
                    }
                } label: { Label("Order", systemImage: "arrow.up.arrow.down") }
                .accessibilityIdentifier("bank-order")
            } }
        }
    }

    private func setOrder(_ o: String) { order = o; Self.orders[workstreamId] = o }
    /// (Units mixed is the laptop's: here while a view of his has it on)
    private var orderChoices: [(id: String, label: String)] { order == "mixed" ? Self.orderNames + [(id: "mixed", label: "Units mixed")] : Self.orderNames }

    /// One paper's page, or the tabs and what the picked one holds.
    @ViewBuilder private func place(_ b: BankLibrary.Bank?) -> some View {
        if let b, paper == nil {
            VStack(spacing: 0) {
                BankTabBar(tab: tabPicked, holds: Self.holds(b))
                switch tab {
                case .practise:
                    BankPractise(workstreamId: workstreamId, open: showSet, browse: { browse($0) }, papers: { lib.tabs[workstreamId] = .papers })
                case .questions: questionsPage(b).id("questions")
                case .papers: list(b).id("papers")
                case .tests: MathsPrepHome(workstreamId: workstreamId, embedded: true)
                case .mistakes: MistakesView(workstreamId: workstreamId, practise: showSet)
                }
            }
            .background(Kit.page)
        } else {
            questionsPage(b)
        }
    }

    /// The questions, as cards or as a table.
    @ViewBuilder private func questionsPage(_ b: BankLibrary.Bank?) -> some View {
        if let b, look == "table" { table(b) } else { list(b) }
    }

    /// "4,085 questions from 61 papers"
    static func holds(_ b: BankLibrary.Bank) -> String {
        let total = b.papers.reduce(0) { $0 + $1.questions }, sorted = b.papers.filter(\.sorted).count
        if b.papers.isEmpty { return "No papers yet" }
        return "\(total.formatted()) \(total == 1 ? "question" : "questions") from \(plural(sorted, "paper"))"
    }

    /// The Questions tab on one unit's (Practise's map).
    private func browse(_ unit: String) {
        var f = BankFilter()
        f.unit = unit
        leaveView()
        filter = f
        lib.preset(workstreamId, f)
    }

    /// The questions as they are listed (their filters and order), as a set: the first 30 of a long list.
    private func practiseThese(_ b: BankLibrary.Bank) {
        guard !practising else { return }
        practising = true
        var f = filter
        f.paper = paper ?? ""
        let title = paper.map { p in b.papers.first { $0.path == p }?.title ?? BoardOpening.name(p) } ?? filterWords(b)
        let ask = PracticeSets.Ask(n: 30, pick: .any, title: title.isEmpty ? "From the list" : title)
        Task { @MainActor in
            if let made = await PracticeRun.make(store, workstreamId, ask, filter: f) { showSet(made) }
            practising = false
        }
    }

    /// What the questions are filtered to, in a few words: "R1.2 · Structured".
    private func filterWords(_ b: BankLibrary.Bank) -> String {
        var out: [String] = filter.find.isEmpty ? [] : ["“\(filter.find)”"]
        for l in questionLists(b) {
            for id in l.picked.prefix(3) {
                let named: String? = l.options.first { $0.id == id }?.label
                out.append(l.key == "unit" ? id : named ?? id)
            }
        }
        return out.prefix(4).joined(separator: " · ")
    }

    private func list(_ b: BankLibrary.Bank?) -> some View {
        ScrollViewReader { proxy in
            List {
                if let b {
                    content(b)
                } else {
                    HStack(spacing: 8) { ProgressView(); Text("Opening the question bank…").foregroundStyle(.secondary) }
                        .accessibilityIdentifier("bank-loading")
                }
            }
            .listStyle(.insetGrouped)
            // back from a board opened from this list: at the question again
            .onChange(of: rows.map(\.id)) { _, ids in backAt(ids, proxy) }
            // the questions already there (shownRows): straight to it
            .onAppear { backAt(rows.map(\.id), proxy) }
        }
    }

    var body: some View {
        listBody
        // only where a question and a paper open as pages of their own (see StudyPage.pageDestinations)
        .pageDestinations(pages == nil) { page in
            page
                .navigationDestination(item: $open) { t in BankQuestionView(workstreamId: workstreamId, paper: t.paper, q: t.q) }
                .navigationDestination(item: $openPaper) { p in BankView(workstreamId: workstreamId, paper: p) }
                .navigationDestination(item: $openSet) { t in BankSetView(workstreamId: workstreamId, set: t.id) }
        }
        .navigationDestination(item: $openTest) { key in MathsPrepPaperView(workstreamId: workstreamId, paper: key) }
        // every paper is a board (Dec 14 2026): those without one get theirs, once a run. One paper a call with a pause between,
        // after the bank's own reads: the backend answers one call at a time, so one long call held every other screen (Dec 15,
        // train 16: Learn stayed blank behind it)
        .task(id: workstreamId) { await boardPapers() }
        .alert("Question bank", isPresented: problemShown) {
            Button("OK", role: .cancel) {}
        } message: { Text(lib.problem ?? "") }
    }

    private var problemShown: Binding<Bool> {
        Binding(get: { lib.problem != nil }, set: { if !$0 { lib.problem = nil } })
    }

    /// every paper is a board: those without one get theirs, once a run, after the bank's own reads (makeBoards)
    private func boardPapers() async {
        guard paper == nil, !Self.boarded.contains(workstreamId) else { return }
        try? await Task.sleep(for: .seconds(3))
        guard !Task.isCancelled, let b = lib.bank(workstreamId) else { return }
        let todo = b.papers.filter { $0.isPdf && $0.boards.isEmpty && !$0.isClass && !$0.hidden }.map(\.path)
        if await Self.makeBoards(todo, store: store, workstreamId: workstreamId) {
            Self.boarded.insert(workstreamId)
            lib.refresh(workstreamId, store: store)
        }
    }

    /// Makes the boards of these papers, one backend call each with a pause between, so other screens' calls go in between;
    /// stops when the task is cancelled (the next open goes on). True when every one was tried.
    static func makeBoards(_ pdfs: [String], store: NexusStore, workstreamId: String) async -> Bool {
        guard MathsPrepLibrary.shared.canWrite(store) else { return false }
        let folder = store.folder
        var made = 0
        for pdf in pdfs {
            if Task.isCancelled { break }
            let got = await Task.detached(priority: .utility) {
                try? SharedBackend.shared.call("writeOnIt", [("pdf", .string(pdf))], folder: folder)
            }.value
            if got?["made"]?.bool == true { made += 1 }
            try? await Task.sleep(for: .milliseconds(250))
        }
        if made > 0 {
            if let w = store.snapshot.workstreams[workstreamId] { store.didWrite(touched: [w.folder]) } else { store.didWrite() }
        }
        return !Task.isCancelled
    }

    /// Back from a board opened from this list: at its question again, at once.
    private func backAt(_ ids: [String], _ proxy: ScrollViewProxy) {
        // not while a board opens: the column starts its stack again just before the board shows (App.swift, detailRound), and where the
        // bank is the screen itself that new list took the place, so the board closed to the top of the bank (Dec 22 2026)
        guard store.openBoard == nil, let at = lib.lastAt, ids.contains(at) else { return }
        lib.lastAt = nil
        if lib.returnTo?.target.list == true { lib.returnTo = nil }
        DispatchQueue.main.async { proxy.scrollTo(at, anchor: .top) }
    }

    // the All filters sheets' parts, each its own small piece so listBody's chain stays short for the type checker (train 16 run 1)
    private func qSheetSections() -> [BankMenuSection] { lib.bank(workstreamId).map { questionSections($0) } ?? [] }
    private var qAddedWords: String {
        filter.addedFrom.isEmpty && filter.addedTo.isEmpty ? "" : BankAdded.words(filter.added, from: filter.addedFrom, to: filter.addedTo)
    }
    private func clearQAdded() { filter.added = ""; filter.addedFrom = ""; filter.addedTo = "" }
    private func pSheetCount() -> Int { lib.bank(workstreamId).map { paperMatches($0) } ?? 0 }
    private func pSheetPresets() -> [BankFilterPreset] { lib.bank(workstreamId).map { paperPresets($0) } ?? [] }
    private func pSheetSections() -> [BankMenuSection] { lib.bank(workstreamId).map { paperSections($0) } ?? [] }
    private var pAddedWords: String {
        pf.addedFrom.isEmpty && pf.addedTo.isEmpty ? "" : BankAdded.words(pf.added, from: pf.addedFrom, to: pf.addedTo)
    }
    private func clearPAdded() { pf.added = ""; pf.addedFrom = ""; pf.addedTo = "" }

    /// how many papers the papers' filters keep (the count on their All filters sheet)
    private func paperMatches(_ b: BankLibrary.Bank) -> Int {
        let exam = BankTrees.examPapers(b)
        return b.papers.filter { !$0.hidden && pf.keeps($0, exam: exam) }.count
    }

    /// What is on the page: one paper and its questions, or the picked tab's papers or questions.
    @ViewBuilder
    private func content(_ b: BankLibrary.Bank) -> some View {
        problemNote(b)
        if let paper {
            thisPaper(b, paper)
            questions(b)
        } else if tab == .papers {
            papersList(b)
        } else {
            questions(b)
        }
    }

    @ViewBuilder private func problemNote(_ b: BankLibrary.Bank) -> some View {
        if let problem = b.problem {
            ProblemNote(what: "The question bank did not open whole.", safe: "Your papers and marks are as they were.", details: problem) {
                lib.refresh(workstreamId, store: store)
            }
            .bareRow()
        }
    }

    @ViewBuilder
    private func thisPaper(_ b: BankLibrary.Bank, _ paper: String) -> some View {
        Section {
            ForEach(b.papers.filter { $0.path == paper }) { p in paperRow(p, origins: b.origins) }
            makeTest(paper)
        } header: { SectionTitle(title: "This paper") }
    }

    private func makeTest(_ paper: String) -> some View {
        Button { making = true } label: {
            Label("Make a test from this paper", systemImage: "doc.badge.plus").font(.nx(.callout, .medium))
        }
        .tint(Theme.accent)
        .accessibilityIdentifier("bank-make-test")
        .sheet(isPresented: $making) {
            TestMakerView(workstreamId: workstreamId, start: [paper]) { key in openTest = key }
        }
    }

    @ViewBuilder
    private func papersList(_ b: BankLibrary.Bank) -> some View {
        let shown = b.papers.filter { !$0.hidden }
        let exam = BankTrees.examPapers(b)
        let papers = shown.filter { pf.keeps($0, exam: exam) }
        let pinned = BankLibrary.Paper.workingOn(b.papers)
        if shown.isEmpty {
            EmptyNote(title: "No papers yet", detail: "Put them in the subject's sheets folder, or upload one from its Study page.", icon: "doc.on.doc").bareRow()
        }
        if !pinned.isEmpty {
            Section {
                ForEach(pinned) { p in PaperCard(workstreamId: workstreamId, paper: p, today: Days.today(), open: { show($0) }) }
            } header: { SectionTitle(title: "Working on") }
            .accessibilityIdentifier("bank-working")
        }
        if shown.count > 1 {
            Section {
                paperFilters(b, matched: papers.count, of: shown.count)
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                if pf.any && papers.isEmpty {
                    Button("No paper matches. Clear the filters") { pf = PaperFilter() }
                        .font(.nx(.callout)).accessibilityIdentifier("bank-papers-none")
                }
            } header: { SectionTitle(title: "Papers", count: pf.any ? papers.count : shown.count) }
            // the papers under their headings (their folder, where they're from, their unit; one list A–Z), the first few
            // while there are many and you aren't looking for some
            let folded = !pf.any && !allPapers && papers.count > Self.fold
            let cut = Self.cut(Self.paperGroups(papers, pOrder, b), to: folded ? Self.fold : Int.max)
            ForEach(cut, id: \.key) { g in
                Section {
                    ForEach(g.list) { p in paperRow(p, origins: b.origins) }
                    if g.key == cut.last?.key && papers.count > Self.fold && !pf.any {
                        Button(folded ? "Show all \(papers.count) papers" : "Show only the first \(Self.fold)") { allPapers.toggle() }
                            .font(.nx(.callout, .medium)).tint(Theme.accent)
                            .accessibilityIdentifier(folded ? "bank-papers-show" : "bank-papers-hide")
                    }
                } header: {
                    if !g.title.isEmpty {
                        SectionTitle(title: g.title, count: g.total)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("bank-paper-group-" + g.key)
                    }
                }
            }
        } else if !papers.isEmpty {
            Section {
                ForEach(papers) { p in paperRow(p, origins: b.origins) }
            } header: { SectionTitle(title: "Papers") }
        }
    }

    @ViewBuilder
    private func questions(_ b: BankLibrary.Bank) -> some View {
        let groups = Self.groups(rows, order, units: b.units, origins: b.origins)
        Section {
            filters(b)
                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
            if rows.isEmpty {
                Text(noQuestions(b))
                    .font(.nx(.callout)).foregroundStyle(.secondary)
            } else {
                practiseRow(b)
                listControls
                if groups.isEmpty { ForEach(rows) { r in card(r) } }
            }
        } header: { SectionTitle(title: "Questions", count: rows.count) }
        // sorted by question number or unit: a section for each, headed by it, with how many
        ForEach(groups, id: \.key) { g in
            Section {
                ForEach(g.rows) { r in card(r) }
            } header: {
                SectionTitle(title: g.title, count: g.rows.count)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("bank-q-head-" + g.key)
            }
        }
    }

    private func noQuestions(_ b: BankLibrary.Bank) -> String {
        b.papers.contains(where: \.sorted) ? "No question matches." : "Once the laptop has sorted a paper, its questions show here, each with its unit, type, marks and how much you have written."
    }

    // MARK: the Table look

    /// Table (the laptop's BankTable.tsx, Dec 26 2026): the questions the filters leave, in the one table (DataTable) with its own views,
    /// filter, order and groups; a narrow screen has them as cards of one line. Its saved views are the bank's (NexusCore BankViews).
    private func table(_ b: BankLibrary.Bank) -> some View {
        let made = cells.of(rows, rowsAt)
        return DataTable(tableSpec(b), rows: made.rows) {
            problemNote(b)
            if let paper { thisPaper(b, paper) }
            SwiftUI.Section {
                tableHead(b).listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
            } header: { SectionTitle(title: "Questions", count: rows.count) }
        } lead: {
            VStack(alignment: .leading, spacing: 10) {
                problemNote(b)
                tableHead(b)
                if let paper { makeTest(paper) }
            }
        } menu: { r in
            tableMenu(r)
        } row: { r in
            tableRow(r, made)
        }
        .accessibilityElement(children: .contain)
        .onAppear { settle() }
    }

    private func tableHead(_ b: BankLibrary.Bank) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            filters(b)
            if rows.isEmpty {
                Text(noQuestions(b)).font(.nx(.callout)).foregroundStyle(Kit.muted)
            } else {
                practiseRow(b).buttonStyle(.borderless)
            }
        }
    }

    @ViewBuilder private func tableRow(_ c: BankTable.Row, _ made: BankCells) -> some View {
        if let r = made.row(c.id) {
            BankQuestionCard(workstreamId: workstreamId, r: r, inPaper: paper, folded: !opened.contains(r.id), showMs: showMs,
                             fold: { if opened.contains(r.id) { opened.remove(r.id) } else { opened.insert(r.id) } },
                             open: { show(BankTarget(paper: r.paper, q: r.q)) })
                .listRowInsets(EdgeInsets(top: 6, leading: 10, bottom: 8, trailing: 10))
        }
    }

    @ViewBuilder private func tableMenu(_ r: BankTable.Row) -> some View {
        Button { show(BankTarget(paper: r.paper, q: r.q)) } label: { Label("Open", systemImage: "arrow.up.right") }
        Divider()
        ForEach(BankTable.marks) { m in
            let on = r.mark == m.id
            Button { lib.mark(store, workstreamId, paper: r.paper, q: r.q, on ? nil : m.id) } label: {
                if on { Label(m.name, systemImage: "checkmark") } else { Text(m.name) }
            }
            .disabled(!lib.canWrite(store))
        }
    }

    /// Where this list's table stands: a paper's own page keeps its place apart from the subject's.
    private var tableOf: String { paper == nil ? workstreamId : listKey }

    private func tableSpec(_ b: BankLibrary.Bank) -> TableSpec<BankTable.Row> {
        let units = b.units.map { TableOption($0.code, $0.code + " " + $0.title) }
        let papers = Dictionary(b.papers.map { ($0.path, $0.title) }, uniquingKeysWith: { $1 })
        let origins = Dictionary(b.origins.map { ($0.key, $0.label) }, uniquingKeysWith: { $1 })
        let columns = BankTable.columns(units: units, papers: papers, origins: origins)
        let kinds = Dictionary(columns.map { ($0.id, $0.kind) }, uniquingKeysWith: { $1 })
        let views = BankTable.views.map { TablePageView(id: $0.id, name: $0.name, look: $0.look, empty: $0.empty) }
        let subject = workstreamId, now = viewFilters
        let keeping = TableKeeping(
            path: BankViews.path, blank: BankViews.blank,
            list: { BankViews.tables($0, subject: subject) },
            saveNew: { text, name, look in try BankViews.save(text, name: name, filters: now, subject: subject, look: look, known: kinds) },
            update: { text, id, look in
                let name = BankViews.list(text, subject: subject).first { $0.id == id }?.name ?? ""
                return try BankViews.save(text, id: id, name: name, filters: now, subject: subject, look: look, known: kinds).text
            },
            rename: { text, id, name in try TableViews.rename(text, id: id, name: name) },
            drop: { text, id in try TableViews.drop(text, id: id) },
            pressed: { pressed($0) },
            differs: { v in
                let f = BankViews.filters(v.whole ?? v.raw)
                var was = BankFilter.ofView(f).forView
                was["sort"] = f["sort"]
                return was.filter { !$0.value.isEmpty } != now.filter { !$0.value.isEmpty }
            })
        return TableSpec(page: BankViews.page, one: "question", many: "questions", columns: columns, views: views, of: tableOf,
                         open: { show(BankTarget(paper: $0.paper, q: $0.q)) }, ownHead: true, keeping: keeping)
    }

    // MARK: saved views

    /// the filters and the order on now, as a view has them
    private var viewFilters: [String: String] {
        var f = filter.forView
        f["sort"] = order
        return f
    }

    /// one of his views pressed over the table: its filters come with it, and one of the Cards goes back to those
    private func pressed(_ id: String) {
        let url = store.folder.appendingPathComponent(BankViews.path)
        if let v = BankViews.list(try? FolderAccess.read(url), subject: workstreamId).first(where: { $0.id == id }) { apply(v) }
    }

    private func apply(_ v: TableSavedView) {
        let f = BankViews.filters(v.raw), inTable = BankViews.isTable(v.raw)
        filter = BankFilter.ofView(f)
        setOrder(f["sort"] ?? "")
        // (set before the table shows, so it isn't taken for a view left from before)
        Self.settled.insert(tableOf)
        TableState.of(BankViews.page, tableOf).go(inTable ? v.id : BankTable.views[0].id)
        look = inTable ? "table" : "cards"
    }

    /// The table remembers the view it was left on and the bank not its filters, so the first time in a run the two are put together: the
    /// view's filters come on, or with filters asked for already (Practise now), and on one paper's page, the table starts in order.
    private func settle() {
        guard Self.settled.insert(tableOf).inserted else { return }
        let state = TableState.of(BankViews.page, tableOf)
        guard !state.current.isEmpty, !BankTable.views.contains(where: { $0.id == state.current }) else { return }
        if paper == nil && !filter.any { pressed(state.current) } else { leaveView() }
    }

    /// other filters were asked for than those of the view he is on: the table goes back to the bank's own first view
    private func leaveView() {
        let state = TableState.of(BankViews.page, tableOf)
        if !BankTable.views.contains(where: { $0.id == state.current }) { state.go(BankTable.views[0].id) }
    }

    private func practiseRow(_ b: BankLibrary.Bank) -> some View {
        Button { practiseThese(b) } label: {
            Label(paper == nil ? "Practise these" : "Practise this paper", systemImage: "play.fill").font(.nx(.callout, .semibold))
        }
        .tint(Theme.accent)
        .disabled(practising)
        .accessibilityHint("One question at a time, marked as you go")
        .accessibilityIdentifier("bank-practise-these")
    }

    private func card(_ r: BankRow) -> some View {
        BankQuestionCard(workstreamId: workstreamId, r: r, inPaper: paper, folded: full == against.contains(r.id), showMs: showMs,
                         fold: { if against.contains(r.id) { against.remove(r.id) } else { against.insert(r.id) } },
                         open: { show(BankTarget(paper: r.paper, q: r.q)) })
            .id(r.id)
            .listRowInsets(EdgeInsets(top: 6, leading: 10, bottom: 8, trailing: 10))
    }

    struct QGroup { var key: String; var title: String; var rows: [BankRow] }

    /// The rows (in bank.rs' order, each with its `group`) cut where the group changes: "Question 3", "R3.2 Electron transfer
    /// reactions", "NotebookLM", and "No question number" / "No unit yet" for the rest. None in the papers' order or last worked on.
    static func groups(_ rows: [BankRow], _ order: String, units: [(code: String, title: String)], origins: [BankLibrary.Choice] = []) -> [QGroup] {
        guard order == "number" || order == "unit" || order == "origin" || order == "added" else { return [] }
        var out: [QGroup] = []
        for r in rows {
            let k = r.group ?? ""
            if out.last?.key == (k.isEmpty ? "none" : k) { out[out.count - 1].rows.append(r); continue }
            let title = order == "added" ? (k.isEmpty ? "Day added not known" : "Added " + when(k))
                : order == "origin" ? (origins.first { $0.key == k }?.label ?? "Other")
                : order == "number" ? (k.isEmpty ? "No question number" : "Question \(k)")
                : k.isEmpty ? "No unit yet" : ([k] + units.filter { $0.code == k }.map(\.title)).joined(separator: " ")
            out.append(QGroup(key: k.isEmpty ? "none" : k, title: title, rows: [r]))
        }
        return out
    }

    struct PGroup { var key: String; var title: String; var list: [BankLibrary.Paper]; var total: Int }

    /// The papers under headings, as the laptop's Bank.tsx has them: in their folder's order (the sheets folder's first, then each
    /// notebook folder's printouts), by where they're from, by their first unit in the syllabus' order, or one list A–Z.
    static func paperGroups(_ papers: [BankLibrary.Paper], _ order: String, _ b: BankLibrary.Bank) -> [PGroup] {
        var out: [PGroup] = []
        func put(_ key: String, _ title: String, _ p: BankLibrary.Paper) {
            if let i = out.firstIndex(where: { $0.key == key }) { out[i].list.append(p); out[i].total += 1 } else { out.append(PGroup(key: key, title: title, list: [p], total: 1)) }
        }
        switch order {
        case "origin":
            let at = { (p: BankLibrary.Paper) in b.origins.firstIndex { $0.key == p.origin.first } ?? 999 }
            for p in papers.enumerated().sorted(by: { (at($0.element), $0.offset) < (at($1.element), $1.offset) }).map(\.element) {
                let o = b.origins.first { $0.key == p.origin.first }
                put(o?.key ?? "other", o?.label ?? "Other", p)
            }
        case "unit":
            let at = { (p: BankLibrary.Paper) in b.units.firstIndex { u in p.covers.contains { PaperFilter.sameUnit(u.code, $0) } } ?? 9999 }
            for p in papers.enumerated().sorted(by: { (at($0.element), $0.offset) < (at($1.element), $1.offset) }).map(\.element) {
                let i = at(p)
                put(i < b.units.count ? b.units[i].code : "none", i < b.units.count ? b.units[i].code + " " + b.units[i].title : "No unit yet", p)
            }
        case "added":
            // newest added first, a heading per day (a day not known last)
            var byDay: [(day: String, at: Int, paper: BankLibrary.Paper)] = []
            for (i, p) in papers.enumerated() { byDay.append((day: p.added ?? "", at: i, paper: p)) }
            byDay.sort { a, b in a.day != b.day ? a.day > b.day : a.at < b.at }
            for x in byDay {
                let title: String = x.day.isEmpty ? "Day added not known" : "Added " + when(x.day)
                put(x.day.isEmpty ? "none" : x.day, title, x.paper)
            }
        case "az":
            for p in papers.sorted(by: { $0.title.localizedStandardCompare($1.title) == .orderedAscending }) { put("all", "", p) }
        default:
            for p in papers where p.whereOn == nil { put("sheets", "", p) }
            let wheres = Set(papers.compactMap(\.whereOn)).sorted()
            for w in wheres { for p in papers where p.whereOn == w { put("w:" + w, w.isEmpty ? "Notebooks" : w, p) } }
        }
        return out
    }

    /// The groups cut to their first `n` papers (each keeps its whole count for its heading).
    static func cut(_ groups: [PGroup], to n: Int) -> [PGroup] {
        var left = n
        return groups.compactMap { g in
            guard left > 0 else { return nil }
            var x = g
            x.list = Array(g.list.prefix(left))
            left -= x.list.count
            return x
        }
    }

    // MARK: finding papers

    /// Find a paper, the papers' order, and Filters: one sheet with where it's from, what it is, its unit, level, markscheme and
    /// syllabus (as the laptop's paper filters and the practice sheet finder have them); what's picked shows as chips under it.
    private func paperFilters(_ b: BankLibrary.Bank, matched: Int, of all: Int) -> some View {
        let lists = paperLists(b)
        let orders: Options = Self.paperOrderNames.map { (id: $0.id, label: $0.label) }
        let orderName: String = orders.first { $0.id == pOrder }?.label ?? "Folder"
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Find a paper", text: $pf.find)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("bank-find-paper")
                    if !pf.find.isEmpty {
                        Button { pf.find = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Clear the words")
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Kit.hover, in: RoundedRectangle(cornerRadius: 9))
                Menu {
                    Picker("Order", selection: $pOrder) { ForEach(orders, id: \.id) { Text($0.label).tag($0.id) } }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.nx(.callout)).foregroundStyle(Theme.accent)
                        .padding(.horizontal, 8).padding(.vertical, 7)
                }
                .accessibilityLabel("Order: \(orderName)")
                .accessibilityIdentifier("bank-papers-order")
            }
            BankFilterBar(idPrefix: "bank-pf", presets: paperPresets(b), lists: lists, all: $pf.all, match: $pf.match, added: $pf.added,
                          addedFrom: $pf.addedFrom, addedTo: $pf.addedTo, or: $pf.or, not: $pf.not, setKeys: pf.setKeys,
                          chips: srcChips(b, $pf.src), openAll: { bigP = true }) { pf = PaperFilter(find: pf.find) }
            let picked = b.origins.first { $0.key == pf.origin }
            Text((picked.map { "\($0.label): \($0.hint). " } ?? "") + (pf.any ? "\(Self.plural(matched, "paper")) of \(all). " : "")
                 + "Where a paper is from is read off its folder and name; if one is wrong, set it on the laptop with the paper's tag button.")
                .font(.nx(.caption)).foregroundStyle(Kit.faint)
                .accessibilityIdentifier("bank-papers-hint")
        }
    }

    /// The papers' pick lists, each choice with how many papers it has where the laptop counts them.
    private func paperLists(_ b: BankLibrary.Bank) -> [BankFilterList] {
        var origins: Options = []
        for o in b.origins { origins.append((id: o.key, label: "\(o.label) (\(o.n))")) }
        var kinds: Options = []
        for k in b.kinds { kinds.append((id: k.key, label: "\(k.label) (\(k.n))")) }
        return [
            BankFilterList(key: "origin", title: "Source", options: origins, value: $pf.origin),
            BankFilterList(key: "kind", title: "What it is", options: kinds, value: $pf.kind),
            BankFilterList(key: "unit", title: "Unit", options: Self.anyless(Self.unitOptions(b)), value: $pf.unit),
            BankFilterList(key: "level", title: "Level", options: Self.anyless(Self.levelOptions), value: $pf.level),
            BankFilterList(key: "ms", title: "Markscheme", options: Self.anyless(Self.msOptions), value: $pf.ms),
            BankFilterList(key: "era", title: "Syllabus", options: Self.anyless(Self.eraOptions), value: $pf.era),
        ].filter { !$0.options.isEmpty }
    }

    private func paperPresets(_ b: BankLibrary.Bank) -> [BankFilterPreset] {
        [
            preset("ms", "With a markscheme", "checkmark.seal", on: pf.ms == "with") { pf.ms = pf.ms == "with" ? "" : "with" },
            preset("new", "New syllabus", "sparkles", on: pf.era == "2025") { pf.era = pf.era == "2025" ? "" : "2025" },
            preset("hl", "HL", "arrow.up.circle", on: pf.level == "HL") { pf.level = pf.level == "HL" ? "" : "HL" },
        ]
    }

    private func preset(_ id: String, _ label: String, _ icon: String, on: Bool, _ toggle: @escaping () -> Void) -> BankFilterPreset {
        BankFilterPreset(id: id, label: label, icon: icon, isOn: on, toggle: toggle)
    }

    /// Sort all: the papers not sorted yet, one after another on this device (as Sort it), so their questions join the list
    @ViewBuilder private func sortAllButton(_ b: BankLibrary.Bank) -> some View {
        let todo = b.papers.filter { !$0.sorted && $0.isPdf && !$0.hidden }.map(\.path)
        if let s = lib.sortingAll {
            Button { lib.stopSortAll() } label: {
                Label("\(s.done + 1) of \(s.of) · Stop", systemImage: "stop.circle").lineLimit(1)
            }
            .font(.nx(.callout, .medium))
            .softButton()
            .tint(Theme.accent)
            .accessibilityIdentifier("bank-sort-all-stop")
        } else if !todo.isEmpty {
            Button { lib.sortAll(store, workstreamId, papers: todo) } label: {
                Label("Sort all \(todo.count)", systemImage: "wand.and.stars").lineLimit(1)
            }
            .font(.nx(.callout, .semibold))
            .mainButton()
            .tint(Theme.accent)
            .accessibilityLabel("Sort all \(todo.count) papers not sorted yet")
            .accessibilityIdentifier("bank-sort-all")
        }
        if lib.sortingAll == nil && lib.canLinkRepeats(store) {
            if let l = lib.linking {
                Text(l).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
                    .accessibilityIdentifier("bank-link-repeats-progress")
            } else {
                Button { lib.linkRepeats(store, workstreamId) } label: {
                    Label("Link repeats", systemImage: "link").lineLimit(1)
                }
                .font(.nx(.callout))
                .softButton()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Link repeats")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("bank-link-repeats")
            }
        }
    }

    /// a choice list without its first "any" line
    static func anyless(_ o: Options) -> Options { o.filter { !$0.id.isEmpty } }

    static let msOptions: Options = [(id: "", label: "Markscheme or not"), (id: "with", label: "With a markscheme"), (id: "none", label: "No markscheme found")]
    static let eraOptions: Options = [(id: "", label: "Any syllabus"), (id: "2025", label: "New syllabus (2025)"), (id: "pre-2025", label: "Old syllabus (before 2025)"), (id: "unknown", label: "Syllabus not said")]

    /// Collapse all / Show all in full, and Show markschemes.
    private var listControls: some View {
        HStack(spacing: 8) {
            Button {
                full.toggle()
                against = []
            } label: {
                Label(full ? "Collapse all" : "Show all in full", systemImage: full ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
            }
            .accessibilityIdentifier("bank-fold-all")
            Spacer(minLength: 8)
            Button { showMs.toggle() } label: {
                Label("Markschemes", systemImage: showMs ? "checkmark.seal.fill" : "checkmark.seal")
            }
            .accessibilityValue(showMs ? "on" : "off")
            .accessibilityIdentifier("bank-show-ms")
        }
        .font(.nx(.callout, .medium))
        .buttonStyle(.borderless)
        .tint(Theme.accent)
    }

    private func paperRow(_ p: BankLibrary.Paper, origins: [BankLibrary.Choice]) -> some View {
        HStack(alignment: .top, spacing: 12) {
            // its first page (Dec 8): tap to open it, as its title
            if p.isPdf {
                Button { openBoard(p) } label: { PaperThumb(root: store.folder, path: p.path) }
                    .buttonStyle(.plain)
            }
            paperDetails(p, origins: origins)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bank-paper")
    }

    /// what the paper is, in chips: beside its title on the iPad, on a line of their own on the iPhone (squeezed in, both were cut)
    @ViewBuilder private func paperChips(_ p: BankLibrary.Paper, _ origins: [BankLibrary.Choice]) -> some View {
        if p.isClass { Chip(text: "class", color: Theme.soon) }
        if p.working { Chip(text: "working on", color: Theme.accent) }
        if !p.isClass {
            ForEach(p.origin, id: \.self) { o in
                Chip(text: origins.first { $0.key == o }?.label ?? o, color: Theme.soon).accessibilityIdentifier("bank-paper-origin-" + o)
            }
        }
    }

    private func paperDetails(_ p: BankLibrary.Paper, origins: [BankLibrary.Choice]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Button { openBoard(p) } label: {
                    Text(p.title).font(.nx(.body, .medium)).foregroundStyle(.primary).multilineTextAlignment(.leading)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("bank-paper-title")
                if opening == p.path {
                    HStack(spacing: 4) { ProgressView().controlSize(.mini); Text("Opening…").font(.nx(.caption)).foregroundStyle(.secondary) }
                        .accessibilityIdentifier("bank-paper-opening")
                }
                if !Device.isPhone { paperChips(p, origins) }
                Spacer(minLength: 4)
                if p.isPdf {
                    Button { peek = p.path } label: { Image(systemName: "doc.viewfinder").foregroundStyle(Theme.accent) }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Peek: its first pages")
                        .accessibilityIdentifier("bank-paper-peek")
                        .popover(isPresented: Binding(get: { peek == p.path }, set: { if !$0 { peek = nil } })) {
                            PaperPeek(root: store.folder, path: p.path, title: p.title)
                        }
                }
                Button { lib.pin(store, workstreamId, paper: p.path, on: !p.pinned) } label: {
                    Image(systemName: p.pinned ? "pin.fill" : "pin").foregroundStyle(p.pinned ? Theme.accent : .secondary)
                }
                .buttonStyle(.borderless)
                .disabled(!lib.canWrite(store))
                .accessibilityLabel(p.pinned ? "No longer working on it" : "Working on it")
                .accessibilityIdentifier("bank-pin")
                // what it is, in his words (the laptop's About): its name, kind, units, who it's from
                if !p.isClass, StudyLibrary.shared.study(workstreamId)?.labels.ready == true {
                    Button { labelling = p.path } label: { Image(systemName: "tag").foregroundStyle(.secondary) }
                        .buttonStyle(.borderless)
                        .disabled(!lib.canWrite(store))
                        .accessibilityLabel("Say what this paper is")
                        .accessibilityIdentifier("bank-paper-label")
                        .sheet(isPresented: Binding(get: { labelling == p.path }, set: { if !$0 { labelling = nil } })) {
                            SheetLabelView(workstreamId: workstreamId, paper: p.path, shown: p.title).environment(store)
                        }
                }
            }
            if Device.isPhone && (p.isClass || p.working || !p.origin.isEmpty) { FlowRow(spacing: 6) { paperChips(p, origins) } }
            let facts = Self.factsLine(p)
            if !facts.isEmpty { Text(facts).font(.nx(.caption)).foregroundStyle(.secondary) }
            FlowRow(spacing: 8) {
                if p.sorted {
                    Text("\(p.written) of \(p.questions) written on · \(p.done) done").font(.nx(.caption)).foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("bank-paper-written")
                    if let l = p.lastWritten { Text("last written \(Self.when(l))").font(.nx(.caption)).foregroundStyle(Kit.faint) }
                    if let a = p.added { Text("added \(Self.when(a))").font(.nx(.caption)).foregroundStyle(Kit.faint).accessibilityIdentifier("bank-paper-added") }
                } else if !p.isPdf {
                    Text("No questions yet").font(.nx(.caption)).foregroundStyle(Kit.faint)
                } else if lib.busy[p.path] == nil {
                    Text("Not sorted yet").font(.nx(.caption)).foregroundStyle(Kit.faint)
                }
            }
            // sorting and writing a markscheme run here, on the laptop's own code (BankLibrary.sort / writeMarkscheme)
            if p.isPdf && !p.isClass {
                FlowRow(spacing: 6) {
                    if let b = lib.busy[p.path] {
                        HStack(spacing: 4) { ProgressView().controlSize(.mini); Text(b).font(.nx(.caption)).foregroundStyle(.secondary) }
                            .accessibilityIdentifier("bank-paper-busy")
                    } else {
                        if !p.sorted && !p.hidden {
                            Button { lib.sort(store, workstreamId, paper: p.path) } label: { Chip(text: "Sort it", icon: "wand.and.stars", color: Theme.accent) }
                                .buttonStyle(.borderless).fixedSize()
                                .disabled(!lib.canWrite(store))
                                .accessibilityIdentifier("bank-paper-sort")
                        }
                        if p.markscheme == nil {
                            Button { lib.writeMarkscheme(store, workstreamId, paper: p.path) } label: { Chip(text: "Write a markscheme", icon: "checklist", color: Theme.soon) }
                                .buttonStyle(.borderless).fixedSize()
                                .disabled(!lib.canWrite(store))
                                .accessibilityIdentifier("bank-paper-markscheme")
                        }
                    }
                }
                if let s = lib.said[p.path] {
                    Text(s).font(.nx(.caption)).foregroundStyle(Kit.muted).accessibilityIdentifier("bank-paper-said")
                }
            }
            if p.sorted {
                FlowRow(spacing: 6) {
                    if paper == nil {
                        Button { showPaper(p.path) } label: { Chip(text: Self.plural(p.questions, "question"), icon: "list.bullet", color: Theme.accent) }
                            .buttonStyle(.borderless)
                            .fixedSize().accessibilityIdentifier("bank-paper-questions")
                    }
                    if let q = p.bookmark {
                        Button { show(BankTarget(paper: p.path, q: q)) } label: { Chip(text: "Go on at \(BankRow.qName(q))", icon: "bookmark.fill", color: Theme.accent) }
                            .buttonStyle(.borderless)
                            .fixedSize().accessibilityIdentifier("bank-paper-continue")
                    }
                }
            }
        }
    }

    /// The paper's board, or Write on it for a paper with none yet.
    private func openBoard(_ p: BankLibrary.Paper) {
        if let b = p.boards.first { store.openBoard = .init(path: b, focus: nil); return }
        guard p.isPdf, opening == nil else { return }
        opening = p.path
        store.writeOn(pdf: p.path)
        // the board opens over the list; if it doesn't (a toast instead), the sign goes after a while
        let path = p.path
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { if opening == path { opening = nil } }
    }

    // MARK: the filters

    /// Find a question, and Filters: one sheet with every filter the laptop's bank has (Unit and Marked up front there, the rest
    /// behind More filters) and quick picks; what's picked shows as chips under the find field, each one tap to take off.
    private func filters(_ b: BankLibrary.Bank) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            let line = Device.isPhone ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            line {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Find a question", text: $filter.find)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("bank-find")
                    if !filter.find.isEmpty {
                        Button { filter.find = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Clear the words")
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Kit.hover, in: RoundedRectangle(cornerRadius: 9))
                if paper == nil { HStack(spacing: 8) { sortAllButton(b) } }
            }
            looks
            BankFilterBar(idPrefix: "bank-f", presets: questionPresets(), lists: questionLists(b), all: $filter.all, match: $filter.match,
                          added: $filter.added, addedFrom: $filter.addedFrom, addedTo: $filter.addedTo, or: $filter.or, not: $filter.not, setKeys: filter.setKeys,
                          chips: srcChips(b, $filter.src) + marksChips() + rareChips(), openAll: { bigQ = true }) {
                filter = BankFilter(find: filter.find)
            }
        }
    }

    /// Cards or Table, and his saved views (the table's own strip has them while there are rows)
    private var looks: some View {
        HStack(spacing: 8) {
            Picker("Look", selection: $look) {
                Text("Cards").tag("cards")
                Text("Table").tag("table")
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .accessibilityIdentifier("bank-look")
            Spacer(minLength: 8)
            if look != "table" || rows.isEmpty {
                BankViewsMenu(subject: workstreamId, table: look == "table", filters: viewFilters, apply: { apply($0) })
            }
        }
    }

    /// a chip for each filter only a view of the laptop's sets
    private func rareChips() -> [BankBarChip] {
        func words(_ v: String, _ names: [String: String]) -> String { v.split(separator: "|").map { names[String($0)] ?? String($0) }.joined(separator: ", ") }
        var out: [BankBarChip] = []
        if !filter.syllabus.isEmpty {
            out.append(BankBarChip(id: "syllabus", label: words(filter.syllabus, ["old": "Old syllabus", "none": "No syllabus"])) { filter.syllabus = "" })
        }
        if !filter.use.isEmpty { out.append(BankBarChip(id: "use", label: words(filter.use, ["test": "Tests", "practice": "Practice"])) { filter.use = "" }) }
        if !filter.ibdp.isEmpty { out.append(BankBarChip(id: "ibdp", label: words(filter.ibdp, ["yes": "IB", "no": "Not IB"])) { filter.ibdp = "" }) }
        return out
    }

    /// a chip for each single paper or exam paper picked in All filters (the Source pill shows the places)
    private func srcChips(_ b: BankLibrary.Bank, _ src: Binding<String>) -> [BankBarChip] {
        src.wrappedValue.split(separator: "|").map(String.init).map { x in
            BankBarChip(id: "src-\(x.hashValue)", label: BankTrees.srcWords(b, x)) { src.wrappedValue = BankTrees.flip(src.wrappedValue, x) }
        }
    }
    private func marksChips() -> [BankBarChip] {
        filter.marks.isEmpty ? [] : [BankBarChip(id: "marks", label: filter.marks.replacingOccurrences(of: "-", with: "–").replacingOccurrences(of: "|", with: ", ") + " marks") { filter.marks = "" }]
    }

    /// Source in the big sheet: the places (the pill's) and single papers and exam papers, as one list
    private func srcBinding(_ origin: Binding<String>, _ src: Binding<String>) -> Binding<String> {
        Binding(get: { BankTrees.srcValue(origin.wrappedValue, src.wrappedValue) },
                set: { v in let x = BankTrees.fromSrc(v); origin.wrappedValue = x.origin; src.wrappedValue = x.src })
    }
    private static let srcHint = "Where its paper is from. Open a place to pick a folder (a tutor's, a topic's), one paper, or one exam paper such as May 2025 TZ1 HL Paper 1B."

    /// The questions' filters in All filters, each a list you open down where it has one.
    private func questionSections(_ b: BankLibrary.Bank) -> [BankMenuSection] {
        let src = srcBinding($filter.origin, $filter.src)
        var out = [
            BankMenuSection(key: "origin", title: "Source", nodes: BankTrees.source(b), value: src, hint: Self.srcHint,
                            words: src.wrappedValue.split(separator: "|").map { x in x.hasPrefix("o:") ? b.origins.first { "o:\($0.key)" == x }?.label ?? String(x) : BankTrees.srcWords(b, String(x)) }.joined(separator: ", ")),
            BankMenuSection(key: "unit", title: "Unit", nodes: BankTrees.units(b), value: $filter.unit, anyAll: true, hint: "Open a theme to pick its subtopics one by one, or tick the theme for all of them.",
                            words: filter.unit.replacingOccurrences(of: "|", with: ", ")),
            BankMenuSection(key: "marks", title: "Marks", nodes: BankTrees.marks, value: $filter.marks, words: filter.marks.replacingOccurrences(of: "|", with: ", ")),
            BankMenuSection(key: "mark", title: "Marked", nodes: BankTrees.flat(Self.anyless(Self.markOptions)), value: $filter.mark),
            BankMenuSection(key: "paperNo", title: "Paper", nodes: BankTrees.papers(b.paperNos), value: $filter.paperNo),
            BankMenuSection(key: "type", title: "Type", nodes: BankTrees.flat(Self.anyless(Self.typeOptions(b))), value: $filter.type),
            BankMenuSection(key: "command", title: "Command term", nodes: BankTrees.commands(b.commands), value: $filter.command),
            BankMenuSection(key: "difficulty", title: "Difficulty", nodes: BankTrees.flat(Self.anyless(Self.difficultyOptions)), value: $filter.difficulty),
            BankMenuSection(key: "level", title: "Level", nodes: BankTrees.flat(Self.anyless(Self.levelOptions)), value: $filter.level),
            BankMenuSection(key: "written", title: "Written", nodes: BankTrees.flat(Self.anyless(Self.writtenOptions)), value: $filter.written),
            BankMenuSection(key: "pace", title: "Timed", nodes: BankTrees.flat(Self.paceOptions), value: $filter.pace),
            BankMenuSection(key: "worked", title: "Worked example", nodes: [BankTreeNode(id: "yes", label: "Worked examples"), BankTreeNode(id: "no", label: "Not worked examples")], value: $filter.worked),
        ]
        if b.subject == "maths" {
            out.append(BankMenuSection(key: "gdc", title: "Calculator", nodes: [BankTreeNode(id: "C", label: "Calculator"), BankTreeNode(id: "N", label: "No calculator")], value: $filter.gdc))
        }
        return out.filter { !$0.nodes.isEmpty }
    }

    /// The papers' filters in All filters.
    private func paperSections(_ b: BankLibrary.Bank) -> [BankMenuSection] {
        let src = srcBinding($pf.origin, $pf.src)
        return [
            BankMenuSection(key: "origin", title: "Source", nodes: BankTrees.source(b), value: src, hint: Self.srcHint,
                            words: src.wrappedValue.split(separator: "|").map { x in x.hasPrefix("o:") ? b.origins.first { "o:\($0.key)" == x }?.label ?? String(x) : BankTrees.srcWords(b, String(x)) }.joined(separator: ", ")),
            BankMenuSection(key: "kind", title: "What it is", nodes: b.kinds.map { BankTreeNode(id: $0.key, label: $0.label, n: $0.n) }, value: $pf.kind),
            BankMenuSection(key: "unit", title: "Unit", nodes: BankTrees.units(b), value: $pf.unit, anyAll: true, words: pf.unit.replacingOccurrences(of: "|", with: ", ")),
            BankMenuSection(key: "level", title: "Level", nodes: BankTrees.flat(Self.anyless(Self.levelOptions)), value: $pf.level),
            BankMenuSection(key: "ms", title: "Markscheme", nodes: BankTrees.flat(Self.anyless(Self.msOptions)), value: $pf.ms),
            BankMenuSection(key: "era", title: "Syllabus", nodes: BankTrees.flat(Self.anyless(Self.eraOptions)), value: $pf.era),
        ].filter { !$0.nodes.isEmpty }
    }

    /// The questions' pick lists, in the order he reaches for them: unit and how it went first, then what kind of question.
    private func questionLists(_ b: BankLibrary.Bank) -> [BankFilterList] {
        let today = Days.today()
        var out: [BankFilterList] = [
            BankFilterList(key: "unit", title: "Unit", options: Self.anyless(Self.unitOptions(b)), value: $filter.unit),
            BankFilterList(key: "origin", title: "Source", options: Self.anyless(Self.originOptions(b)), value: $filter.origin),
            BankFilterList(key: "mark", title: "Marked", options: Self.anyless(Self.markOptions), value: $filter.mark),
            BankFilterList(key: "markedBefore", title: "Marked a while ago", options: [(id: Days.add(today, -3), label: "3 or more days ago"), (id: Days.add(today, -7), label: "A week or more ago")],
                           value: $filter.markedBefore, single: true),
            BankFilterList(key: "written", title: "Written", options: Self.anyless(Self.writtenOptions), value: $filter.written),
            BankFilterList(key: "pace", title: "Timed", options: Self.paceOptions, value: $filter.pace),
            BankFilterList(key: "difficulty", title: "Difficulty", options: Self.anyless(Self.difficultyOptions), value: $filter.difficulty),
            BankFilterList(key: "type", title: "Type", options: Self.anyless(Self.typeOptions(b)), value: $filter.type),
            BankFilterList(key: "command", title: "Command term", options: Self.anyless(Self.commandOptions(b)), value: $filter.command),
            BankFilterList(key: "level", title: "Level", options: Self.anyless(Self.levelOptions), value: $filter.level),
        ]
        var paperNos: Options = []
        for p in b.paperNos { paperNos.append((id: p, label: "Paper \(p)")) }
        out.append(BankFilterList(key: "paperNo", title: "Paper", options: paperNos, value: $filter.paperNo))
        out.append(BankFilterList(key: "worked", title: "Worked example", options: [(id: "yes", label: "Worked examples"), (id: "no", label: "Not worked examples")], value: $filter.worked))
        if b.subject == "maths" {
            out.append(BankFilterList(key: "gdc", title: "Calculator", options: [(id: "C", label: "Calculator"), (id: "N", label: "No calculator")], value: $filter.gdc))
        }
        return out.filter { !$0.options.isEmpty }
    }

    /// One tap for what he looks for most: what's left, the hard ones (again once a few days have passed), what ran over time.
    private func questionPresets() -> [BankFilterPreset] {
        let ago = Days.add(Days.today(), -3)
        return [
            preset("left", "Not done yet", "circle", on: filter.mark == "none") { filter.mark = filter.mark == "none" ? "" : "none" },
            preset("hard", "My hard ones", "flame", on: filter.mark == "hard" && filter.markedBefore.isEmpty) {
                let on = filter.mark == "hard" && filter.markedBefore.isEmpty
                filter.mark = on ? "" : "hard"
                filter.markedBefore = ""
            },
            preset("again", "Hard, try again", "arrow.counterclockwise", on: filter.mark == "hard" && filter.markedBefore == ago) {
                let on = filter.mark == "hard" && filter.markedBefore == ago
                filter.mark = on ? "" : "hard"
                filter.markedBefore = on ? "" : ago
            },
            preset("review", "Review later", "bookmark", on: filter.mark == "review") { filter.mark = filter.mark == "review" ? "" : "review" },
            preset("over", "Ran over time", "timer", on: filter.pace == "over") { filter.pace = filter.pace == "over" ? "" : "over" },
            preset("blank", "Nothing written", "pencil.slash", on: filter.written == "none") { filter.written = filter.written == "none" ? "" : "none" },
        ]
    }

    static let paceOptions: Options = [(id: "over", label: "Ran over exam pace"), (id: "within", label: "Within exam pace"), (id: "none", label: "Not timed yet")]

    typealias Options = [(id: String, label: String)]
    static func unitOptions(_ b: BankLibrary.Bank) -> Options {
        var out: Options = [(id: "", label: "Any unit")]
        for u in b.units { out.append((id: u.code, label: u.code + " " + u.title)) }
        return out
    }
    /// the types and command terms the laptop's bank knows (bank.rs TYPES, COMMANDS)
    static func typeOptions(_ b: BankLibrary.Bank) -> Options { [(id: "", label: "Any type")] + b.types.map { t -> (id: String, label: String) in (id: t, label: BankRow.typeWord[t] ?? t) } }
    static func commandOptions(_ b: BankLibrary.Bank) -> Options { [(id: "", label: "Any command")] + b.commands.map { c -> (id: String, label: String) in (id: c, label: c.prefix(1).uppercased() + String(c.dropFirst())) } }
    static let markOptions: Options = [(id: "", label: "Marked or not"), (id: "none", label: "Not marked yet"), (id: "done", label: "Done"), (id: "hard", label: "Hard"), (id: "review", label: "Review later")]
    static let writtenOptions: Options = [(id: "", label: "Written or not"), (id: "none", label: "Nothing written"), (id: "started", label: "Started"), (id: "plenty", label: "Written on")]
    static let difficultyOptions: Options = [(id: "", label: "Any difficulty"), (id: "easy", label: "Easy"), (id: "medium", label: "Medium"), (id: "hard", label: "Hard")]
    /// where its paper is from (bank.rs ORIGINS, those any paper is from)
    static func originOptions(_ b: BankLibrary.Bank) -> Options { [(id: "", label: "From anywhere")] + b.origins.map { (id: $0.key, label: $0.label) } }
    static let levelOptions: Options = [(id: "", label: "HL or SL"), (id: "SL", label: "SL"), (id: "HL", label: "HL")]

    /// A filter's menu: several choices at once (kept as "a|b", as the laptop's bank takes them; any of them matches); a choice
    /// tapped again goes, and the first line (its "any") clears them.
    static func toggled(_ value: String, _ id: String) -> String {
        guard !id.isEmpty else { return "" }
        var on = value.split(separator: "|").map(String.init)
        if let i = on.firstIndex(of: id) { on.remove(at: i) } else { on.append(id) }
        return on.joined(separator: "|")
    }


    static func plural(_ n: Int, _ word: String) -> String { n == 1 ? "1 \(word)" : "\(n) \(word)s" }

    /// "05 Reactivity 1 — Energetics · May 2023 · Paper 2 · HL · class 2026-11-20"
    static func factsLine(_ p: BankLibrary.Paper) -> String {
        var parts: [String] = []
        if let u = p.unit { parts.append(u) }
        parts.append(BankRow.paperFacts(p.facts))
        if p.isClass, let d = p.facts["classDate"]?.string { parts.append("class " + BankView.when(d)) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// "today", "yesterday", "Mon 17 Nov"
    static func when(_ day: String) -> String {
        let today = Days.today()
        if day == today { return "today" }
        if Days.isIso(day), Days.between(day, today) == 1 { return "yesterday" }
        return Days.label(day)
    }
}

/// One question as the bank lists it: its number, its paper, what it was sorted as, how much is written, its mark.
struct QuestionRowView: View {
    let r: BankRow

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(BankRow.qName(r.q)).font(.nx(.callout, .semibold)).monospacedDigit()
                .frame(minWidth: 54, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(r.title).font(.nx(.callout)).lineLimit(1)
                    if r.bookmark { Image(systemName: "bookmark.fill").imageScale(.small).foregroundStyle(Theme.accent) }
                }
                Text(r.meta).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 4)
            if r.written != "none" {
                Text(r.written == "some" ? "started" : "written").font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
            if let m = r.mark { Chip(text: BankRow.markWord[m] ?? m, color: BankMarks.color(m), strong: true) }
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }
}

enum BankMarks {
    static func color(_ m: String) -> Color { m == "done" ? Theme.accent : m == "hard" ? Theme.late : Theme.soon }
}

/// A paper you're working on: how much is written, and Go on at its bookmark (or open it).
struct PaperCard: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let paper: BankLibrary.Paper
    let today: String
    let open: (BankTarget) -> Void

    var body: some View {
        let p = paper
        VStack(alignment: .leading, spacing: 6) {
            Text(p.title).font(.nx(.body, .medium))
            let facts = [BankRow.paperFacts(p.facts), p.lastWritten.map { "last written \(BankView.when($0))" } ?? ""].filter { !$0.isEmpty }
            if !facts.isEmpty { Text(facts.joined(separator: " · ")).font(.nx(.caption)).foregroundStyle(.secondary) }
            if p.questions > 0 { ProgressView(value: Double(p.written) / Double(p.questions)).tint(Theme.accent) }
            HStack {
                Text(p.questions > 0 ? "\(p.written) of \(p.questions) written on" : "Questions not sorted yet").font(.nx(.caption)).foregroundStyle(Kit.muted)
                Spacer()
                if let q = p.bookmark {
                    Button { open(BankTarget(paper: p.path, q: q)) } label: { Chip(text: "Go on at \(BankRow.qName(q))", icon: "bookmark.fill", color: Theme.accent) }
                        .buttonStyle(.borderless).accessibilityIdentifier("bank-paper-continue")
                } else if let b = p.boards.first {
                    Button { store.openBoard = .init(path: b, focus: nil) } label: { Chip(text: "Open", icon: "pencil.and.scribble", color: Theme.accent) }
                        .buttonStyle(.borderless)
                } else if p.isPdf {
                    // as the laptop's Open: the paper's board, made the first time (Write on it)
                    Button { store.writeOn(pdf: p.path) } label: { Chip(text: "Open", color: Theme.accent) }
                        .buttonStyle(.borderless)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bank-working-card")
    }
}

/// Study's home: the bank in a few lines (Open, the papers you're working on, what you marked Review later).
struct BankGlance: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    @Binding var open: BankTarget?
    @State private var review: [BankRow] = []

    @Environment(\.pushPage) private var pushPage

    /// The whole bank: on the iPad a page of the stack's path (Screen.bank), as the Study pages (Dec 2 2026).
    @ViewBuilder
    private func bankLink<L: View>(@ViewBuilder _ label: () -> L) -> some View {
        if pushPage != nil, !Device.isPhone {
            NavigationLink(value: Screen.bank(workstreamId, nil), label: label)
        } else {
            NavigationLink(destination: { BankView(workstreamId: workstreamId) }, label: label)
        }
    }

    var body: some View {
        let lib = BankLibrary.shared
        if let b = lib.bank(workstreamId), !b.papers.isEmpty {
            Section {
                bankLink {
                    Label {
                        HStack {
                            Text("Question bank")
                            Spacer()
                            Text(BankView.plural(b.papers.reduce(0) { $0 + $1.questions }, "question")).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "list.number") }
                }
                .accessibilityIdentifier("study-bank")
                ForEach(BankLibrary.Paper.workingOn(b.papers)) { p in PaperCard(workstreamId: workstreamId, paper: p, today: Days.today(), open: { open = $0 }) }
                if !review.isEmpty {
                    ForEach(review.prefix(5)) { r in
                        Button { open = BankTarget(paper: r.paper, q: r.q) } label: { QuestionRowView(r: r) }
                            .buttonStyle(.plain)
                    }
                }
            } header: {
                SectionTitle(title: "Question bank")
            } footer: {
                if review.isEmpty && !b.papers.contains(where: \.working) {
                    Text("Papers you write on show here while you work on them (or pin one to keep it); questions marked Review later show here too.")
                }
            }
            .task(id: lib.version) {
                var f = BankFilter()
                f.mark = "review"
                let got = await lib.questions(workstreamId, f, folder: store.folder)
                if !Task.isCancelled { review = got }
            }
        }
    }
}

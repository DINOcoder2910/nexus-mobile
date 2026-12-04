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

/// The question bank (a subject's Study › Question bank), as the laptop's `Bank.tsx` has it: the papers first, the ones you're working
/// on on top (pinned, or written on in the last two weeks and not all done), each with how much of it is written on and done; below them the questions, each with its unit, type, marks,
/// command term and difficulty, filtered. A question opens on its own page (BankQuestionView). Sorting a paper is the laptop's: a paper
/// it hasn't sorted shows "Sort it on the laptop". What it shows comes from the laptop's own backend (BankLibrary).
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
    /// each question's markscheme part under it
    @AppStorage("bank.markschemes") private var showMs = false

    private var lib: BankLibrary { BankLibrary.shared }
    /// Each subject's order of the questions, kept while the app runs (opening a question or a paper and coming back keeps it).
    nonisolated(unsafe) private static var orders: [String: String] = [:]
    /// the orders bank.rs knows, as the laptop's Bank.tsx names them
    static let orderNames: [(id: String, label: String)] = [("", "Paper order"), ("number", "Question number"), ("unit", "Unit"), ("recent", "Last worked on")]

    /// On the iPad a question and a paper's list open as pages of the stack's path (Screen), so a board opened from them closes
    /// back to them, and Back goes one page at a time (Dec 2 2026); on the iPhone (and outside a screen) as pages of their own.
    private var pages: ((Screen) -> Void)? { Device.isPhone ? nil : pushPage }
    private func show(_ t: BankTarget) {
        if let go = pages { go(.bankQuestion(workstreamId, t.paper, t.q)) } else { open = t }
    }
    private func showPaper(_ p: String) {
        if let go = pages { go(.bank(workstreamId, p)) } else { openPaper = p }
    }

    init(workstreamId: String, paper: String? = nil) {
        self.workstreamId = workstreamId
        self.paper = paper
        _order = State(initialValue: Self.orders[workstreamId] ?? "")
        // as the list last was (back from a board): its filters and its questions from the start, so it opens where it was
        let key = workstreamId + "|" + (paper ?? "")
        _filter = State(initialValue: BankLibrary.shared.filters[key] ?? BankFilter())
        _rows = State(initialValue: BankLibrary.shared.shownRows[key]?.rows ?? [])
    }

    private var listKey: String { workstreamId + "|" + (paper ?? "") }

    var body: some View {
        let b = lib.bank(workstreamId)
        ScrollViewReader { proxy in
            List {
                if let b {
                    content(b)
                }
            }
            .listStyle(.insetGrouped)
            // back from a board opened from this list: at the question again
            .onChange(of: rows.map(\.id)) { _, ids in backAt(ids, proxy) }
            // the questions already there (shownRows): straight to it
            .onAppear { backAt(rows.map(\.id), proxy) }
        }
        .onAppear { if let f = lib.filters[listKey] { filter = f } }
        .onChange(of: filter) { _, f in lib.filters[listKey] = f }
        // a board opened from the list closed (the iPhone, where the list stays under it): its new ink shows
        .onChange(of: store.openBoard == nil) { _, closed in
            guard closed else { return }
            BankClip.forget()
            BankClip.forgetPictures()
            if lib.returnTo?.target.list == true { lib.returnTo = nil; lib.lastAt = nil }
        }
        .navigationTitle(paper.flatMap { p in b?.papers.first { $0.path == p }?.title } ?? "Question bank")
        .navigationBarTitleDisplayMode(.inline)
        .studyRefresh(store)
        .task(id: StudyLibrary.shared.study(workstreamId)?.sheets.sheets.count ?? -1) { lib.refresh(workstreamId, store: store) }
        .task(id: "\(filter)|\(order)|\(paper ?? "")|\(lib.version)") {
            let ask = "\(filter)|\(order)|\(lib.version)"
            // the questions shown last time, for the same ask: nothing to read again
            if let shown = lib.shownRows[listKey], shown.ask == ask, !rows.isEmpty, rows.map(\.id) == shown.rows.map(\.id) { return }
            var f = filter
            f.paper = paper ?? ""
            let got = await lib.questions(workstreamId, f, order: order, folder: store.folder)
            if !Task.isCancelled {
                rows = got
                lib.shownRows[listKey] = (ask, got)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("Order", selection: Binding(get: { order }, set: { order = $0; Self.orders[workstreamId] = $0 })) {
                        ForEach(Self.orderNames, id: \.id) { o in Text(o.label).tag(o.id) }
                    }
                } label: { Label("Order", systemImage: "arrow.up.arrow.down") }
                .accessibilityIdentifier("bank-order")
            }
        }
        // only where a question and a paper open as pages of their own (see StudyPage.pageDestinations)
        .pageDestinations(pages == nil) { page in
            page
                .navigationDestination(item: $open) { t in BankQuestionView(workstreamId: workstreamId, paper: t.paper, q: t.q) }
                .navigationDestination(item: $openPaper) { p in BankView(workstreamId: workstreamId, paper: p) }
        }
        .alert("Question bank", isPresented: Binding(get: { lib.problem != nil }, set: { if !$0 { lib.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(lib.problem ?? "") }
    }

    /// Back from a board opened from this list: at its question again, at once.
    private func backAt(_ ids: [String], _ proxy: ScrollViewProxy) {
        guard let at = lib.lastAt, ids.contains(at) else { return }
        lib.lastAt = nil
        DispatchQueue.main.async { proxy.scrollTo(at, anchor: .top) }
    }

    @ViewBuilder
    private func content(_ b: BankLibrary.Bank) -> some View {
        let papers = paper.map { p in b.papers.filter { $0.path == p } } ?? b.papers
        let total = b.papers.reduce(0) { $0 + $1.questions }, sortedN = b.papers.filter(\.sorted).count
        let groups = Self.groups(rows, order, units: b.units)
        Section {
            Text(b.papers.isEmpty ? "No papers yet: put them in the sheets folder, or upload one."
                 : "\(Self.plural(total, "question")) from \(Self.plural(sortedN, "paper")) sorted, of \(b.papers.count). The laptop sorts a paper (its decision model, and Claude for what it is unsure of); your marks, pins and places are kept on every device.")
                .font(.nx(.callout)).foregroundStyle(.secondary)
                .accessibilityIdentifier("bank-lede")
            if let problem = b.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.nx(.callout)).foregroundStyle(Theme.late)
            }
        }
        if paper == nil {
            let pinned = BankLibrary.Paper.workingOn(b.papers)
            if !pinned.isEmpty {
                Section {
                    ForEach(pinned) { p in PaperCard(workstreamId: workstreamId, paper: p, today: Days.today(), open: { show($0) }) }
                } header: { SectionTitle(title: "Working on") }
                .accessibilityIdentifier("bank-working")
            }
        }
        Section {
            ForEach(papers) { p in paperRow(p) }
        } header: { SectionTitle(title: paper == nil ? "Papers" : "This paper", count: papers.count) }
        Section {
            filters(b)
                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
            if rows.isEmpty {
                Text(b.papers.contains(where: \.sorted) ? "No question matches." : "Once the laptop has sorted a paper, its questions show here, each with its unit, type, marks and how much you have written.")
                    .font(.nx(.callout)).foregroundStyle(.secondary)
            } else {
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

    private func card(_ r: BankRow) -> some View {
        BankQuestionCard(workstreamId: workstreamId, r: r, inPaper: paper, folded: full == against.contains(r.id), showMs: showMs,
                         fold: { if against.contains(r.id) { against.remove(r.id) } else { against.insert(r.id) } },
                         open: { show(BankTarget(paper: r.paper, q: r.q)) })
            .id(r.id)
            .listRowInsets(EdgeInsets(top: 6, leading: 10, bottom: 8, trailing: 10))
    }

    struct QGroup { var key: String; var title: String; var rows: [BankRow] }

    /// The rows (in bank.rs' order, each with its `group`) cut where the group changes: "Question 3", "R3.2 Electron transfer
    /// reactions", and "No question number" / "No unit yet" for the rest. None in the papers' order or last worked on.
    static func groups(_ rows: [BankRow], _ order: String, units: [(code: String, title: String)]) -> [QGroup] {
        guard order == "number" || order == "unit" else { return [] }
        var out: [QGroup] = []
        for r in rows {
            let k = r.group ?? ""
            if out.last?.key == (k.isEmpty ? "none" : k) { out[out.count - 1].rows.append(r); continue }
            let title = order == "number" ? (k.isEmpty ? "No question number" : "Question \(k)")
                : k.isEmpty ? "No unit yet" : ([k] + units.filter { $0.code == k }.map(\.title)).joined(separator: " ")
            out.append(QGroup(key: k.isEmpty ? "none" : k, title: title, rows: [r]))
        }
        return out
    }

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
                Label(showMs ? "Hide markschemes" : "Show markschemes", systemImage: showMs ? "checkmark.seal.fill" : "checkmark.seal")
            }
            .accessibilityValue(showMs ? "on" : "off")
            .accessibilityIdentifier("bank-show-ms")
        }
        .font(.nx(.callout, .medium))
        .buttonStyle(.borderless)
        .tint(Theme.accent)
    }

    private func paperRow(_ p: BankLibrary.Paper) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Button { openBoard(p) } label: {
                    Text(p.title).font(.nx(.body, .medium)).foregroundStyle(.primary).multilineTextAlignment(.leading)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("bank-paper-title")
                if p.isClass { Chip(text: "class", color: Theme.soon) }
                if p.working { Chip(text: "working on", color: Theme.accent) }
                Spacer(minLength: 4)
                Button { lib.pin(store, workstreamId, paper: p.path, on: !p.pinned) } label: {
                    Image(systemName: p.pinned ? "pin.fill" : "pin").foregroundStyle(p.pinned ? Theme.accent : .secondary)
                }
                .buttonStyle(.borderless)
                .disabled(!lib.canWrite(store))
                .accessibilityLabel(p.pinned ? "No longer working on it" : "Working on it")
                .accessibilityIdentifier("bank-pin")
            }
            let facts = Self.factsLine(p)
            if !facts.isEmpty { Text(facts).font(.nx(.caption)).foregroundStyle(.secondary) }
            HStack(spacing: 8) {
                if p.sorted {
                    Text("\(p.written) of \(p.questions) written on · \(p.done) done").font(.nx(.caption)).foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("bank-paper-written")
                    if let l = p.lastWritten { Text("last written \(Self.when(l))").font(.nx(.caption)).foregroundStyle(Kit.faint) }
                } else {
                    Text(p.isPdf ? "Not sorted yet: sort it on the laptop (Study › Question bank)" : "No questions yet").font(.nx(.caption)).foregroundStyle(Kit.faint)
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
        .padding(.vertical, 3)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bank-paper")
    }

    /// The paper's board, or Write on it for a paper with none yet.
    private func openBoard(_ p: BankLibrary.Paper) {
        if let b = p.boards.first { store.openBoard = .init(path: b, focus: nil) } else if p.isPdf { store.writeOn(pdf: p.path) }
    }

    // MARK: the filters

    private func filters(_ b: BankLibrary.Bank) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find a question", text: $filter.find)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("bank-find")
                if filter.any { Button("Clear") { filter = .init() }.font(.nx(.callout)).buttonStyle(.borderless) }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9))
            if size == .regular {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("Unit", $filter.unit, Self.unitOptions(b))
                        chip("Type", $filter.type, Self.typeOptions(b))
                        chip("Command", $filter.command, Self.commandOptions(b))
                        chip("Marked", $filter.mark, Self.markOptions)
                        chip("Written", $filter.written, Self.writtenOptions)
                        chip("Difficulty", $filter.difficulty, Self.difficultyOptions)
                        chip("From", $filter.source, Self.sourceOptions)
                        chip("Level", $filter.level, Self.levelOptions)
                    }
                }
            } else {
                filterMenu(b)
            }
        }
    }

    /// The iPhone's filters: one Filter menu with each filter as a submenu (as the practice sheets have it there).
    private func filterMenu(_ b: BankLibrary.Bank) -> some View {
        let n = [filter.unit, filter.type, filter.command, filter.mark, filter.written, filter.difficulty, filter.source, filter.level].filter { !$0.isEmpty }.count
        return Menu {
            Menu("Unit") { Picker("Unit", selection: $filter.unit) { ForEach(Self.unitOptions(b), id: \.id) { Text($0.label).tag($0.id) } } }
            Menu("Type") { Picker("Type", selection: $filter.type) { ForEach(Self.typeOptions(b), id: \.id) { Text($0.label).tag($0.id) } } }
            Menu("Command") { Picker("Command", selection: $filter.command) { ForEach(Self.commandOptions(b), id: \.id) { Text($0.label).tag($0.id) } } }
            Menu("Marked") { Picker("Marked", selection: $filter.mark) { ForEach(Self.markOptions, id: \.id) { Text($0.label).tag($0.id) } } }
            Menu("Written") { Picker("Written", selection: $filter.written) { ForEach(Self.writtenOptions, id: \.id) { Text($0.label).tag($0.id) } } }
            Menu("Difficulty") { Picker("Difficulty", selection: $filter.difficulty) { ForEach(Self.difficultyOptions, id: \.id) { Text($0.label).tag($0.id) } } }
            Menu("From") { Picker("From", selection: $filter.source) { ForEach(Self.sourceOptions, id: \.id) { Text($0.label).tag($0.id) } } }
            Menu("Level") { Picker("Level", selection: $filter.level) { ForEach(Self.levelOptions, id: \.id) { Text($0.label).tag($0.id) } } }
        } label: {
            Label(n == 0 ? "Filter" : "Filter (\(n))", systemImage: n == 0 ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                .font(.nx(.callout, n == 0 ? .regular : .semibold))
                .foregroundStyle(Theme.accent)
        }
        .accessibilityIdentifier("bank-filter")
    }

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
    static let sourceOptions: Options = [(id: "", label: "Papers and class"), (id: "papers", label: "Papers"), (id: "class", label: "Class boards")]
    static let levelOptions: Options = [(id: "", label: "HL or SL"), (id: "SL", label: "SL"), (id: "HL", label: "HL")]

    private func chip(_ title: String, _ value: Binding<String>, _ options: Options) -> some View {
        let on = !value.wrappedValue.isEmpty
        let text = on ? (options.first { $0.id == value.wrappedValue }?.label ?? value.wrappedValue) : (options.first?.label ?? title)
        return Menu {
            Picker(title, selection: value) { ForEach(options, id: \.id) { Text($0.label).tag($0.id) } }
        } label: {
            HStack(spacing: 4) {
                Text(text).lineLimit(1)
                Image(systemName: "chevron.down").imageScale(.small)
            }
            .font(.nx(.callout, on ? .semibold : .regular))
            .foregroundStyle(on ? Theme.accent : .primary)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(on ? Theme.accent.opacity(0.14) : Color(uiColor: .tertiarySystemFill), in: Capsule())
        }
        .accessibilityIdentifier("bank-filter-" + title.lowercased())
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

import SwiftUI
import NexusCore

/// What a subject's Study holds, first on its page: the subject's own tools grouped by when you'd use them, always in the order
/// Learn · Practise · Write · Exam (a group a subject has nothing for is left out), as the laptop's Study shelf (nexus
/// desktop/src/screens/study/Shelf.tsx). Each row goes straight to its page, so nothing sits behind one "Spanish" or "English"
/// row (Dec 5 2026: he couldn't find Spanish's text types, which were inside Writing). The tools stay tailored per subject:
/// the same places, not the same tools.
struct StudyShelfSections: View {
    let study: StudyLibrary.Study
    /// on the Study page itself (Dec 28 2026): the pinned tools as buttons in a line and All tools under them, not a list's sections
    var page = false
    /// the page's two columns of tools, where there is room
    var wide = false
    /// Find a tool, from the page's bar
    var finding = false
    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    /// this subject's mistakes (mistakeStack), nil on a core without it
    @State private var mistakes: MistakeStack.Stack?
    /// Find a tool's words
    @State private var find = ""
    @FocusState private var typing: Bool
    /// All tools open (the laptop's nexus-study-alltools, kept on this device); the UI tests start with it open, every launch, as
    /// they reach every row
    @AppStorage("study-alltools") private var kept = false
    @State private var testWhole = true
    private static let testing = ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("-Nexus") }
    private var whole: Bool { Self.testing ? testWhole : (kept || examOpen) }
    /// the subject's next paper within 7 days (the backend's `exams`), nil outside an exam week
    @State private var paper: (date: String, days: Int)?
    /// In a class's exam week its Study opens with every tool out (the laptop's Shelf.tsx, Roadmap i7bmhnia, Dec 10 2026);
    /// Fewer tools folds it for that paper only, kept here by subject and the paper's date (the laptop's nexus-study-examfold)
    @AppStorage("study-examfold") private var foldsRaw = "{}"
    private var folds: [String: String] { (try? JSONDecoder().decode([String: String].self, from: Data(foldsRaw.utf8))) ?? [:] }
    private var examOpen: Bool { paper.map { folds[workstreamId] != $0.date } ?? false }
    private func setFold(_ date: String?) {
        var f = folds
        f[workstreamId] = date
        if let d = try? JSONEncoder().encode(f), let t = String(data: d, encoding: .utf8) { foldsRaw = t }
    }

    private var workstreamId: String { study.workstream.id }
    private var spanish: Bool { SpanishLibrary.shared.workstream(workstreamId) != nil }
    private var english: Bool { EnglishLibrary.shared.workstream(workstreamId) != nil }
    private var econ: Bool { Econ.has(store, study.workstream) }
    private var maths: Bool { MathsPrepLibrary.isMaths(study.workstream.name) }
    /// every subject has the question bank (Dec 12 2026: Economics, English and Spanish too, as the laptop's `hasBank`); each
    /// subject's papers (1A/1B/2, 1-3, 1-2) come from the laptop core's bankHome `paperNos`
    private var bank: Bool { true }

    /// One tool of the shelf, by the laptop's key (Shelf.tsx `shelfOf`), so a pin made on either device shows on both.
    struct Tool: Hashable { var key: String; var group: String; var title: String; var sub: String }

    /// The subject's tools in shelf order (Learn, Practise, Write, Exam): what the launcher pins and finds, and All tools lists.
    var tools: [Tool] { Self.tools(study, store: store, mistakes: mistakes != nil) }

    /// (static: a tool's own bar lists them too, StudyToolHost)
    static func tools(_ study: StudyLibrary.Study, store: NexusStore, mistakes: Bool) -> [Tool] {
        let workstreamId = study.workstream.id
        let spanish = SpanishLibrary.shared.workstream(workstreamId) != nil, english = EnglishLibrary.shared.workstream(workstreamId) != nil
        let econ = Econ.has(store, study.workstream), maths = MathsPrepLibrary.isMaths(study.workstream.name)
        let learnCourse = econ || maths || study.isChemistry || study.isPhysics || LearnMap.isSpanish(study.workstream)
        var t: [Tool] = []
        func add(_ g: String, _ k: String, _ title: String, _ sub: String) { t.append(Tool(key: k, group: g, title: title, sub: sub)) }
        if learnCourse {
            add("learn", "learn", "Learn the course", LearnMap.shared.courses[workstreamId]?.line ?? "every unit: lessons, live figures, checks")
            if econ { add("learn", "econ-bench", "Workbench", "a market or a policy, every lens on it") }
            else if study.isPhysics { add("learn", "physics-bench", "Workbench", "a setup, every quantity worked out") }
            else if maths { add("learn", "maths-bench", "Workbench", "a function or equation, every tool on it") }
        }
        if spanish { add("learn", "es-types", "Text types", "each type: layout, phrases, a model") }
        if english {
            add("learn", "english", "Quote bank", "quotes by theme and character")
            add("learn", "english-map", "Map", "themes and characters, linked")
            add("learn", "english-types", "Text types", "what to look for in each")
        }
        if econ {
            add("learn", "econ-terms", "Key terms", "definitions, by unit")
            add("learn", "econ-examples", "Real-world examples", "with their numbers")
        }
        if study.isChemistry {
            add("learn", "lab", "Chemistry lab", "substances and reactions, through lenses")
            add("learn", "chem-tools", "Chemistry tools", "VSEPR, enthalpies, molecules, acids and bases")
        }
        if study.isPhysics || maths { add("learn", "grapher", "Grapher", "graphs in 2D and 3D") }
        if spanish {
            add("practise", "spanish", "Check and tutor", "check sentences, the tutor, your skills")
            add("practise", "oral", "Oral practice", "past orals, a recording, the hearing check")
            add("practise", "listen", "Listening", "Paper 2: a voice reads, you answer")
        }
        if english { add("practise", "english-skills", "Your skills", "next steps, from feedback") }
        if econ {
            add("practise", "econ-diagrams", "Diagrams", "draw them from memory")
            add("practise", "econ-eval", "Evaluation", "angles, for and against, drills")
        }
        add("practise", "bank", "Question bank", "every past question, by unit")
        // (the three with questions that can be answered aloud; the page itself says so for any other)
        if econ || study.isChemistry || study.isPhysics { add("practise", "walk", "Study walk", "questions in your AirPods, answered out loud") }
        if maths { add("practise", "maths-drill", "No-calculator drill", "three-minute rounds") }
        if spanish { add("write", "es-writing", "Writing", "a piece to a prompt, marked") }
        if english {
            add("write", "english-p1", "Paper 1", "unseen texts: plan, write, marked")
            add("write", "english-p2", "Paper 2 essays", "your marked essays")
        }
        if econ { add("write", "econ-p1", "Paper 1", "(a) and (b), written and marked") }
        if spanish { add("exam", "es-paper", "Paper 1", "two tasks, timed, marked") }
        if maths { add("exam", "maths-papers", "Practice papers", "made from your question bank, timed, marked") }
        if study.isPhysics { add("exam", "physics", "Paper 1", "1A drills and mocks, 1B") }
        if study.isChemistry { add("exam", "paper1", "Paper 1", "1A multiple choice, 1B, timed") }
        if mistakes { add("exam", "mistakes", "Mistakes", "every subject's, in one stack") }
        add("exam", "cram", "Cram", "the last hours before the paper")
        return t
    }

    /// the pinned tools: the ones pinned (on either device), else the first of each group
    private var pins: [Tool] {
        let all = tools
        if let saved = SidebarLayoutModel.shared.layout.study[workstreamId] { return saved.compactMap { k in all.first { $0.key == k } } }
        var seen = Set<String>()
        return all.filter { seen.insert($0.group).inserted }
    }

    private var found: [Tool] {
        let q = find.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        let all = tools
        return Array((all.filter { $0.title.lowercased().contains(q) } + all.filter { !$0.title.lowercased().contains(q) && $0.sub.lowercased().contains(q) }).prefix(8))
    }

    var body: some View {
        if page { onPage } else { sections }
    }

    @ViewBuilder private var sections: some View {
        // the launcher (the laptop's Dec 9 Study: Start studying, the pinned tools, Find a tool, All tools)
        Section {
            StartStudyingRow(workstreamId: workstreamId)
            ForEach(pins, id: \.key) { t in
                link(t).accessibilityIdentifier("pin-\(t.key)").contextMenu { pinMenu(t.key) }
                subRows(t)
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find a tool", text: $find).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("shelf-find")
            }
            ForEach(found, id: \.key) { t in link(t).accessibilityIdentifier("found-\(t.key)").contextMenu { pinMenu(t.key) } }
            if !find.isEmpty && found.isEmpty {
                Text("No tool here is called that. Go anywhere (⌘K) finds every subject's tools.").font(.nx(.caption)).foregroundStyle(.secondary)
            }
            Button { turnTools() } label: {
                Label(whole ? "Fewer tools" : "All tools · \(tools.count)", systemImage: whole ? "chevron.up" : "chevron.down")
            }
            .accessibilityIdentifier("shelf-all")
            if examOpen, let p = paper {
                // one element read as its words (a Label's own label is its symbol's name, "Itunes U": train 12 run 3)
                Label(Self.examWeekLine(p.days), systemImage: "graduationcap")
                    .font(.nx(.footnote)).foregroundStyle(.secondary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Self.examWeekLine(p.days))
                    .accessibilityIdentifier("shelf-examweek")
            }
        } header: {
            HStack {
                SectionTitle(title: "Study")
                Spacer()
                StudyBlockLengthMenu()
            }
        }
        // (the mistakes' reader sits on the launcher, which is always there)
        .task(id: "\(workstreamId)|\(BankLibrary.shared.version)") {
            mistakes = await MistakesView.read(workstreamId, folder: store.folder)
        }
        .task(id: "\(workstreamId)|\(store.snapshot.loadedAt)") { paper = await Self.examWeek(workstreamId, folder: store.folder) }
        if whole {
            if learn { group("Learn", "understand it", id: "learn") { learnRows } }
            if practise { group("Practise", "make it stick", id: "practise") { practiseRows } }
            if write { group("Write", "answers, marked", id: "write") { writeRows } }
            group("Exam", "close to the paper", id: "exam") { examRows }
        }
    }

    /// All tools, opened or folded
    private func turnTools() {
        let open = !whole
        // in an exam week the fold is kept for this paper only; opening again takes it away
        if let p = paper {
            setFold(open ? nil : p.date)
            if open && !Self.testing { return }
        }
        if Self.testing { testWhole = open } else { kept = open }
    }

    // MARK: on the Study page

    private var onPage: some View {
        VStack(alignment: .leading, spacing: 10) {
            if finding { finder }
            HStack(alignment: .top, spacing: 8) {
                FlowRow(spacing: 8) {
                    ForEach(pins, id: \.key) { t in chip(t) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { turnTools() } label: {
                    Label(whole ? "Fewer tools" : "All tools · \(tools.count)", systemImage: whole ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(StudyChipStyle(plain: true))
                .accessibilityIdentifier("shelf-all")
            }
            subChips
            if examOpen, let p = paper {
                Text(Self.examWeekLine(p.days)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("shelf-examweek")
            }
            if whole { allTools }
        }
        .readsLearn(study.workstream, store: store)
        .task(id: "\(workstreamId)|\(BankLibrary.shared.version)") {
            mistakes = await MistakesView.read(workstreamId, folder: store.folder)
        }
        .task(id: "\(workstreamId)|\(store.snapshot.loadedAt)") { paper = await Self.examWeek(workstreamId, folder: store.folder) }
        // (a search closed from the bar starts empty the next time)
        .onChange(of: finding) { _, on in if !on { find = "" } }
    }

    private var finder: some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField("Find a tool", text: $find)
                .textFieldStyle(.kit)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .focused($typing)
                .accessibilityIdentifier("shelf-find")
                .onAppear { typing = true }
            ForEach(found, id: \.key) { t in link(t).accessibilityIdentifier("found-\(t.key)").contextMenu { pinMenu(t.key) } }
            if !find.isEmpty && found.isEmpty {
                Text("No tool here is called that. Go anywhere (⌘K) finds every subject's tools.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
        .buttonStyle(StudyRowStyle())
    }

    /// a pinned tool, as a button; Chemistry tools and the grapher's are one for each of their pages
    @ViewBuilder private func chip(_ t: Tool) -> some View {
        if t.key == "chem-tools" || t.key == "grapher" {
            ForEach(ToolCatalog.tools.filter { ToolCatalog.chemistry.contains($0.name) == (t.key == "chem-tools") && $0.name != "cells" }, id: \.name) { c in
                host("tool:" + c.name) { Label(c.title, systemImage: StudyTools.icon(c.name)) }
                    .disabled(StudyTools.pageURL(c.name, root: store.folder) == nil)
                    .buttonStyle(StudyChipStyle())
                    .accessibilityIdentifier("pin-\(t.key)")
                    .contextMenu { pinMenu(t.key) }
            }
        } else {
            chipLink(t)
                .buttonStyle(StudyChipStyle())
                .accessibilityIdentifier("pin-\(t.key)")
                .contextMenu { pinMenu(t.key) }
        }
    }

    @ViewBuilder private func chipLink(_ t: Tool) -> some View {
        let label = Label(t.title, systemImage: Self.icon(t.key))
        if t.key == "bank", pushPage != nil, !Device.isPhone {
            NavigationLink(value: Screen.bank(workstreamId, nil)) { label }
        } else {
            host(t.key) { label }
        }
    }

    /// the pinned tools' own pages, quieter, on a line of their own
    @ViewBuilder private var subChips: some View {
        let some: [Tool] = pins.filter { ["lab", "oral", "english"].contains($0.key) }
        if !some.isEmpty {
            FlowRow(spacing: 2) {
                ForEach(some, id: \.key) { t in subRows(t) }
            }
            .buttonStyle(StudyChipStyle(plain: true))
        }
    }

    @ViewBuilder private var allTools: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                StartStudyingRow(workstreamId: workstreamId).buttonStyle(StudyRowStyle())
                StudyBlockLengthMenu()
            }
            if wide {
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 14) { firstTools }.frame(maxWidth: .infinity, alignment: .topLeading)
                    VStack(alignment: .leading, spacing: 14) { lastTools }.frame(maxWidth: .infinity, alignment: .topLeading)
                }
            } else {
                firstTools
                lastTools
            }
        }
    }

    @ViewBuilder private var firstTools: some View {
        if learn { pageGroup("Learn", "understand it", id: "learn") { learnRows } }
        if write { pageGroup("Write", "answers, marked", id: "write") { writeRows } }
    }

    @ViewBuilder private var lastTools: some View {
        if practise { pageGroup("Practise", "make it stick", id: "practise") { practiseRows } }
        pageGroup("Exam", "close to the paper", id: "exam") { examRows }
    }

    private func pageGroup<C: View>(_ title: String, _ when: String, id: String, @ViewBuilder _ rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            StudyHead(title: title, note: when).accessibilityIdentifier("shelf-\(id)")
            rows()
        }
        .buttonStyle(StudyRowStyle())
    }

    /// the subject's next paper in the next 7 days, from the backend's `exams` (as Exams reads it)
    static func examWeek(_ id: String, folder: URL) async -> (date: String, days: Int)? {
        let v = try? await Task.detached(priority: .utility) { try SharedBackend.shared.call("exams", [], folder: folder) }.value
        var row: JSONValue? = nil
        for x in v?["subjects"]?.array ?? [] where x["id"]?.string == id { row = x }
        guard let s = row else { return nil }
        var papers: [JSONValue] = s["exams"]?.array ?? []
        if let e = s["exam"] { papers.append(e) }
        var best: (date: String, days: Int)? = nil
        for e in papers {
            guard let d = e["date"]?.string, let n = e["days"]?.number else { continue }
            let days: Int = Int(n)
            if days < 0 || days > 7 { continue }
            if let b = best, b.days <= days { continue }
            best = (d, days)
        }
        return best
    }

    /// "Paper in 3 days: every tool is out until it's over"
    static func examWeekLine(_ days: Int) -> String {
        let when: String
        switch days {
        case 0: when = "Paper today"
        case 1: when = "Paper tomorrow"
        default: when = "Paper in \(days) days"
        }
        return "\(when): every tool is out until it's over"
    }

    /// a pinned tool's own pages, as small rows under its pin (the laptop's links under a pin, Roadmap in3ow3t6): the lab's
    /// Molecules, VSEPR chart, Enthalpies and Acids and bases; the oral's Speak live, Practice and Hearing check
    @ViewBuilder private func subRows(_ t: Tool) -> some View {
        switch t.key {
        case "lab":
            ForEach(ToolCatalog.tools.filter { ToolCatalog.chemistry.contains($0.name) }, id: \.name) { c in
                host("tool:" + c.name) { sub(c.title) }
                    .disabled(StudyTools.pageURL(c.name, root: store.folder) == nil)
                    .accessibilityIdentifier("pinsub-lab-\(c.name)")
            }
        case "oral":
            NavigationLink { OralLivePage(workstreamId: workstreamId) } label: { sub("Speak live") }.accessibilityIdentifier("pinsub-oral-live")
            NavigationLink { OralPracticePage(workstreamId: workstreamId) } label: { sub("Practice an oral") }.accessibilityIdentifier("pinsub-oral-practice")
            NavigationLink { OralListeningTest(workstreamId: workstreamId) } label: { sub("Hearing check") }.accessibilityIdentifier("pinsub-oral-test")
        case "english":
            host("english-map") { sub("Map") }.accessibilityIdentifier("pinsub-english-map")
        default:
            EmptyView()
        }
    }

    private func sub(_ title: String) -> some View {
        Text(title).font(.nx(.subheadline)).foregroundStyle(page ? Kit.muted : Theme.accent).padding(.leading, page ? 0 : 36)
    }

    private func pin(_ t: Tool, on: Bool) {
        var keys = pins.map(\.key).filter { $0 != t.key }
        if on { keys.append(t.key) }
        SidebarLayoutModel.shared.saveStudy(store, id: workstreamId, keys: keys)
    }

    /// a tool's row with where it goes (the pinned and found rows; All tools keeps its own rows below)
    @ViewBuilder private func link(_ t: Tool) -> some View {
        let label = row(t.title, t.sub, Self.icon(t.key))
        switch t.key {
        case "learn": host(t.key) { label }.readsLearn(study.workstream, store: store)
        case "chem-tools": StudyToolRows(workstreamId: workstreamId)
        case "grapher": StudyToolRows(chemistry: false, workstreamId: workstreamId)
        case "bank":
            if pushPage != nil, !Device.isPhone {
                NavigationLink(value: Screen.bank(workstreamId, nil)) { label }
            } else {
                host(t.key) { label }
            }
        default: host(t.key) { label }
        }
    }

    /// the way into a tool: its page in the one frame, whose name lists the subject's other tools (StudyToolHost)
    private func host<L: View>(_ key: String, @ViewBuilder _ label: () -> L) -> some View {
        NavigationLink(destination: { StudyToolHost(workstreamId: workstreamId, key: key) }, label: label)
    }

    static func icon(_ key: String) -> String {
        switch key {
        case "learn": return "graduationcap"
        case "econ-bench", "physics-bench", "maths-bench": return "slider.horizontal.3"
        case "es-types", "english-types": return "text.book.closed"
        case "english": return "bookmark"
        case "english-map": return "point.3.connected.trianglepath.dotted"
        case "econ-terms", "bank": return "rectangle.stack"
        case "econ-examples": return "globe"
        case "lab", "chem-tools": return "flask"
        case "grapher": return "function"
        case "spanish": return "character.bubble"
        case "oral": return "mic"
        case "listen": return "headphones"
        case "english-skills": return "gauge.with.dots.needle.33percent"
        case "econ-diagrams": return "pencil.and.outline"
        case "econ-eval": return "scalemass"
        case "maths-drill": return "gauge.with.dots.needle.67percent"
        case "es-writing": return "pencil.and.list.clipboard"
        case "english-p1", "maths-papers": return "doc.text"
        case "english-p2": return "pencil.line"
        case "econ-p1": return "chart.line.uptrend.xyaxis"
        case "physics": return "checklist"
        case "walk": return "figure.walk"
        case "mistakes": return "arrow.uturn.backward.circle"
        case "cram": return "lightbulb"
        default: return key.hasPrefix("tool:") ? StudyTools.icon(String(key.dropFirst(5))) : "clock"
        }
    }

    private var learn: Bool { spanish || english || learnCourse }
    /// a subject with a Learn course (the laptop's learn/registry.ts learnSubjectOf: economics, maths, chemistry, physics, Spanish, and the
    /// university courses Nexus teaches from scratch)
    private var learnCourse: Bool { econ || maths || study.isChemistry || study.isPhysics || LearnMap.isUniversity(study.workstream) || LearnMap.isSpanish(study.workstream) }
    private var practise: Bool { spanish || english || econ || bank }
    private var write: Bool { spanish || english || econ }

    private func group<C: View>(_ title: String, _ when: String, id: String, @ViewBuilder _ rows: () -> C) -> some View {
        Section {
            rows()
        } header: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                SectionTitle(title: title)
                Text(when).font(.nx(.footnote)).foregroundStyle(.secondary).textCase(nil)
            }
            .accessibilityIdentifier("shelf-\(id)")
        }
    }

    private func row(_ title: String, _ sub: String, _ icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.accent).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(sub).font(.nx(.caption)).foregroundStyle(.secondary)
            }
        }
    }

    /// pin or unpin from the top of Study (All tools' rows, held)
    private func pinMenu(_ key: String) -> some View {
        let on = pins.contains { $0.key == key }
        return Button(on ? "Unpin from Study" : "Pin to the top of Study", systemImage: on ? "pin.slash" : "pin") {
            if let t = tools.first(where: { $0.key == key }) { pin(t, on: !on) }
        }
    }

    @ViewBuilder private var learnRows: some View {
        if learnCourse {
            // the laptop's Learn, whole: every unit's lessons, live figures, checks, the tutor and notes (Sources/Learn/LearnWeb.swift)
            // its line as the laptop's shelf has it: lessons done and the next one (LearnMap, read with the row)
            let line = LearnMap.shared.courses[workstreamId]?.line ?? "every unit: lessons, live figures, checks"
            host("learn") { row("Learn the course", line, "graduationcap") }
                .accessibilityIdentifier("study-learn")
                .readsLearn(study.workstream, store: store)
            // the laptop's workbench for the subject, inside the same page (nexus desktop/src/learn/pad/benches.tsx)
            if let bench: String = econ ? "econ:bench" : study.isPhysics ? "physics:bench" : maths ? "maths:bench" : nil {
                host(bench.replacingOccurrences(of: ":", with: "-")) {
                    row("Workbench", econ ? "a market or a policy, every lens on it" : maths ? "a function or equation, every tool on it" : "a setup, every quantity worked out", "slider.horizontal.3")
                }
                .accessibilityIdentifier("study-bench")
            }
        }
        if spanish {
            host("es-types") {
                row("Text types", "each type: layout, phrases, a model", "text.book.closed")
            }
            .accessibilityIdentifier("study-es-types")
        }
        if english {
            host("english") { row("Quote bank", "quotes by theme and character", "bookmark") }
                .accessibilityIdentifier("study-english")
            host("english-map") { row("Map", "themes and characters, linked", "point.3.connected.trianglepath.dotted") }
                .accessibilityIdentifier("study-english-map")
            host("english-types") { row("Text types", "what to look for in each", "lightbulb") }
                .accessibilityIdentifier("study-english-types")
        }
        if econ {
            host("econ-terms") { row("Key terms", "definitions, by unit", "rectangle.stack") }
                .accessibilityIdentifier("study-econ-terms")
            host("econ-examples") { row("Real-world examples", "with their numbers", "globe") }
                .accessibilityIdentifier("study-econ-examples")
        }
        if study.isChemistry {
            host("lab") { row("Chemistry lab", "substances and reactions, through lenses", "flask") }
                .accessibilityIdentifier("study-chemlab")
            StudyToolRows(workstreamId: workstreamId)
        }
        if study.isPhysics || maths { StudyToolRows(chemistry: false, workstreamId: workstreamId) } // the grapher
    }

    @ViewBuilder private var practiseRows: some View {
        if spanish {
            host("spanish") { row("Check and tutor", "check sentences, the tutor, your skills", "character.bubble") }
                .accessibilityIdentifier("study-spanish")
            host("oral") { row("Oral practice", "past orals, a recording, the hearing check", "mic") }
                .accessibilityIdentifier("study-oral-page")
            host("listen") { row("Listening", "Paper 2: a voice reads, you answer", "headphones") }
                .accessibilityIdentifier("study-listening")
        }
        if english {
            host("english-skills") { row("Your skills", "next steps, from feedback", "gauge.with.dots.needle.33percent") }
                .accessibilityIdentifier("study-english-skills")
        }
        if econ {
            host("econ-diagrams") { row("Diagrams", "draw them from memory", "pencil.and.outline") }
                .accessibilityIdentifier("study-econ-diagrams")
            host("econ-eval") { row("Evaluation", "angles, for and against, drills", "scalemass") }
                .accessibilityIdentifier("study-econ-evaluation")
        }
        if bank {
            // the bank keeps destinations of its own: on the iPad's path stack it goes as a page (BankGlance does the same)
            let label = row("Question bank", "every past question, by unit", "rectangle.stack")
            Group {
                if pushPage != nil, !Device.isPhone {
                    NavigationLink(value: Screen.bank(workstreamId, nil)) { label }
                } else {
                    host("bank") { label }
                }
            }
            .accessibilityIdentifier("study-shelf-bank")
        }
        if tools.contains(where: { $0.key == "walk" }) {
            host("walk") { row("Study walk", "questions in your AirPods, answered out loud", "figure.walk") }.accessibilityIdentifier("study-shelf-walk")
        }
        if maths {
            host("maths-drill") { row(MathsDrillRound.going(workstreamId) ? "Back to your drill round" : "No-calculator drill", MathsDrillRound.going(workstreamId) ? "still going" : "three-minute rounds", "gauge.with.dots.needle.67percent") }
                .accessibilityIdentifier("tool-maths-drill")
        }
    }

    @ViewBuilder private var writeRows: some View {
        if spanish {
            host("es-writing") {
                row("Writing", "a piece to a prompt, marked", "pencil.and.list.clipboard")
            }
            .accessibilityIdentifier("study-es-writing")
        }
        if english {
            host("english-p1") { row("Paper 1", "unseen texts: plan, write, marked", "doc.text") }
                .accessibilityIdentifier("study-english-paper1")
            host("english-p2") { row("Paper 2 essays", "your marked essays", "pencil.line") }
                .accessibilityIdentifier("study-english-essays")
        }
        if econ {
            host("econ-p1") { row("Paper 1", "(a) and (b), written and marked", "chart.line.uptrend.xyaxis") }
                .accessibilityIdentifier("study-econ")
        }
    }

    @ViewBuilder private var examRows: some View {
        if spanish {
            host("es-paper") { row("Paper 1", "two tasks, timed, marked", "clock") }
                .accessibilityIdentifier("study-es-paper")
        }
        if maths {
            host("maths-papers") { row("Practice papers", "made from your question bank, timed, marked", "doc.text") }
                .accessibilityIdentifier("tool-maths-papers")
        }
        if study.isPhysics {
            host("physics") { row("Paper 1", "1A drills and mocks, 1B", "checklist") }
                .accessibilityIdentifier("study-physics")
        }
        if study.isChemistry {
            host("paper1") { row("Paper 1", "1A multiple choice, 1B, timed", "clock") }
                .accessibilityIdentifier("study-paper1")
        }
        // the subject's mistakes, on a core that keeps the stack (an older one has no mistakeStack: no row)
        if let m = mistakes {
            host("mistakes") { row("Mistakes", MistakeStack.line(m), "arrow.uturn.backward.circle") }
                .accessibilityIdentifier("study-mistakes")
        }
        host("cram") { row("Cram", "the last hours before the paper", "lightbulb") }
            .accessibilityIdentifier("study-cram")
            .contextMenu { pinMenu("cram") }
    }
}

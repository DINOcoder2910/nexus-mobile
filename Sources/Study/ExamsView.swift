import SwiftUI
import NexusCore

/// Exams on the iPad and iPhone (redrawn Dec 28 2026, the laptop's screens/exams/ExamsPage.tsx; backend exams.rs through
/// SharedBackend): the road to the last paper across the top, under it the papers by month, and at the side the one he picked:
/// practise it, where its units stand, what to do next, its day (ExamSides). Tests are the classes' own, Sat holds how each paper went
/// and its score. Place an exam puts the calendar in the side (ExamPlacing), which also stands there while none is placed. An exam is
/// a starred task tagged exam in its subject's tasks, so it also counts down on Home and Today. Opened from Study and Go anywhere.
struct ExamsView: View {
    @Environment(\.pushPage) private var pushPage

    var body: some View { ExamsScreen(push: pushPage).modifier(ExamPages(push: pushPage)) }
}

private struct ExamsScreen: View {
    let push: ((Screen) -> Void)?

    private typealias Tab = ExamsRows.Which

    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.space) private var space
    @Environment(\.examGo) private var go
    @State private var model = ExamsModel()
    @State private var tabSet: Tab?
    @State private var side: ExamSide?
    /// he closed what stands at the side by itself (the next paper)
    @State private var closed = false
    @State private var panes = PanesState()
    @State private var look = ExamPlacing.Look()
    @State private var width: CGFloat = 0
    @State private var listWidth: CGFloat = 0

    private var slim: Bool { Device.isPhone || across == .compact }
    private var phone: Bool { Device.isPhone && across == .compact }

    /// The rows of the page, worked out once a drawing.
    private struct Page {
        var papers: [ExamsPage.Of<ExamsPage.Exam>]
        var over: [ExamsPage.Of<ExamsPage.Exam>] = []
        var coming: [ExamsPage.Of<ExamsPage.Exam>] = []
        var tests: [ExamsPage.Of<ExamsPage.Test>]?
        var sat: [ExamsPage.Of<ExamsPage.Sat>]
        var tab: Tab
        /// what stands at the side until he picks: the paper to ask about, else the next one
        var first: ExamSide?
        /// what is picked, or stands at the side
        var on: String?
    }

    private var page: Page {
        var p = Page(papers: model.papers, tests: ExamsPage.tests(model.subjects), sat: ExamsPage.sat(model.subjects), tab: .finals)
        for x in p.papers { if model.isOver(x.it) { p.over.append(x) } else { p.coming.append(x) } }
        p.tab = tabSet ?? (p.papers.isEmpty && !p.sat.isEmpty ? .sat : .finals)
        if p.tab == .tests && p.tests == nil { p.tab = .finals }
        switch p.tab {
        case .finals: p.first = (p.over.first ?? p.coming.first).map { .paper($0.id) }
        case .tests: p.first = p.tests?.first.map { .test($0.id) }
        case .sat: p.first = p.sat.last.map { .sat($0.id) }
        }
        switch side ?? (closed || panes.restHidden || slim ? nil : p.first) {
        case .paper(let id), .test(let id), .sat(let id): p.on = id
        default: break
        }
        return p
    }

    var body: some View {
        let page = page
        VStack(spacing: 0) {
            if !slim { top(page) }
            columns(page)
        }
        .background(Kit.page)
        .safeAreaInset(edge: .top, spacing: 0) {
            if slim { tabs(page).padding(.horizontal, space.colPad).padding(.vertical, 8).background(Kit.page) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .navigationTitle("Exams")
        .navigationBarTitleDisplayMode(.inline)
        .barKeepsTheme()
        .phoneName("Exams")
        .toolbar { bar(page) }
        .task(id: store.snapshot.loadedAt) { await model.load(store) }
        // (taken away, or sat now: nothing to stand beside the list any more)
        .onChange(of: model.subjects) { _, _ in if let side, !isThere(side) { self.side = nil } }
    }

    private func isThere(_ s: ExamSide) -> Bool {
        switch s {
        case .place: return true
        case .paper(let id): return model.papers.contains { $0.id == id }
        case .test(let id): return ExamsPage.tests(model.subjects)?.contains { $0.id == id } ?? false
        case .sat(let id): return ExamsPage.sat(model.subjects).contains { $0.id == id }
        }
    }

    // MARK: the bar

    private var tabPick: Binding<Tab> {
        Binding(get: { page.tab }, set: { t in tabSet = t; side = nil; closed = false })
    }

    private func tabNames(_ page: Page) -> [(Tab, String)] {
        func named(_ name: String, _ n: Int) -> String { n > 0 ? "\(name) \(n)" : name }
        var out: [(Tab, String)] = [(.finals, "Finals")]
        if let t = page.tests { out.append((.tests, named("Tests", t.count))) }
        out.append((.sat, named("Sat", page.sat.count)))
        return out
    }

    private func tabs(_ page: Page) -> some View {
        Picker("Which exams", selection: tabPick) {
            ForEach(tabNames(page), id: \.0) { Text($0.1).tag($0.0) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("exams-tabs")
    }

    /// where they don't fit (upright, or half the screen): the open one, with the others in its menu
    private func tabMenu(_ page: Page) -> some View {
        Menu {
            Picker("Which exams", selection: tabPick) { ForEach(tabNames(page), id: \.0) { Text($0.1).tag($0.0) } }
        } label: {
            HStack(spacing: 5) {
                Text(tabNames(page).first { $0.0 == page.tab }?.1 ?? "Finals").font(.nx(.headline, .semibold))
                Image(systemName: "chevron.down").font(.nx(.caption2, .semibold))
            }
            .foregroundStyle(Kit.ink)
        }
        .accessibilityIdentifier("exams-tabs")
    }

    @ToolbarContentBuilder private func bar(_ page: Page) -> some ToolbarContent {
        // beside the open sidebar there is no room for the two pages: they are under ⋯
        let roomy: Bool = !slim && width >= 1000
        if !slim {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 14) {
                    if roomy { Text("Exams").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink) }
                    if width >= 760 { tabs(page).frame(width: page.tests == nil ? 200 : 280) } else { tabMenu(page) }
                }
            }
        }
        if roomy {
            ToolbarItem(placement: .topBarTrailing) { mistakes }
            if model.hasPapers {
                ToolbarItem(placement: .topBarTrailing) { Button("All papers") { go(.papers) }.accessibilityIdentifier("exams-all-papers") }
            }
        }
        if !model.subjects.isEmpty {
            ToolbarItem(placement: .topBarTrailing) { placeButton(words: !slim && width >= 760) }
        }
        ToolbarItem(placement: .topBarTrailing) { more(page, roomy) }
    }

    @ViewBuilder private func placeButton(words: Bool) -> some View {
        if words {
            Button { place(nil) } label: { Label("Place an exam", systemImage: "plus").labelStyle(.titleAndIcon) }.accessibilityIdentifier("exams-place")
        } else {
            Button { place(nil) } label: { Image(systemName: "plus") }.accessibilityLabel("Place an exam").accessibilityIdentifier("exams-place")
        }
    }

    /// a subject's Mistakes is a page of its own here, so which one is asked first
    private var mistakes: some View {
        Menu {
            ForEach(model.subjects) { s in Button(s.name) { go(.tool(s.id, "mistakes")) } }
        } label: { Text("Mistakes") }
            .accessibilityIdentifier("exams-mistakes")
    }

    private func more(_ page: Page, _ roomy: Bool) -> some View {
        Menu {
            if !roomy {
                if !model.subjects.isEmpty { mistakes }
                if model.hasPapers {
                    Button { go(.papers) } label: { Label("All papers", systemImage: "doc.on.doc") }.accessibilityIdentifier("exams-all-papers")
                }
            }
            if model.forecast.contains(where: { $0.grade != nil }) {
                Button { showForecast() } label: { Label("Grade forecast", systemImage: "gauge.with.dots.needle.50percent") }
                    .accessibilityIdentifier("exams-forecast")
            }
            Button { Task { await model.load(store) } } label: { Label("Read again", systemImage: "arrow.clockwise") }
        } label: { Image(systemName: "ellipsis") }
            .accessibilityLabel("More")
            .accessibilityIdentifier("exams-more")
    }

    /// at the side it is what shows with nothing picked; where there is no side, a sheet
    private func showForecast() {
        if panes.restHidden { panes.showRest = true } else { side = nil; closed = true }
    }

    // MARK: picking

    private func place(_ pick: ExamRoad.Pick?) {
        tabSet = .finals
        look = ExamPlacing.Look(pick: pick, at: pick?.id.flatMap { id in model.papers.first { $0.id == id } }.map { ExamRoad.monthOf($0.it.date) })
        side = .place
    }

    private var acts: ExamActs {
        ExamActs(model: model, place: place, pick: { s in
            if case .sat = s { tabSet = .sat }
            side = s
        }, close: closeSide)
    }

    /// (where there is no side to stand in, nothing was closed)
    private func closeSide() {
        if !panes.restHidden { closed = true }
        side = nil
    }

    /// what is picked; gone from the side it is closed, so the next paper doesn't take its place at once
    private var picked: Binding<ExamSide?> {
        Binding(get: { side }, set: { now in
            if let now { side = now } else { closeSide() }
        })
    }

    /// from the sheet of likely grades: it goes first, or the page would open under it
    private var leaving: ((Screen) -> Void)? {
        guard let push else { return nil }
        return { to in
            panes.showRest = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { push(to) }
        }
    }

    // MARK: the columns

    private func columns(_ page: Page) -> some View {
        let acts = acts
        return Panes(picked: picked, state: $panes) {
            list(page, acts)
        } side: { s in
            sideView(s, page, acts, close: acts.close).modifier(ExamPages(push: push))
        } rest: {
            rest(page, acts)
        }
    }

    @ViewBuilder private func sideView(_ s: ExamSide, _ page: Page, _ acts: ExamActs, close: @escaping () -> Void) -> some View {
        switch s {
        case .place:
            ExamPlacing(model: model, look: $look, placed: { id in side = id.map { ExamSide.paper($0) } ?? .place }, close: close)
        case .paper(let id):
            if let p = page.papers.first(where: { $0.id == id }) { ExamPaperSide(acts: acts, p: p, close: close) }
        case .test(let id):
            if let t = page.tests?.first(where: { $0.id == id }) { ExamTestSide(model: model, t: t, close: close) }
        case .sat(let id):
            if let x = page.sat.first(where: { $0.id == id }) { ExamSatSide(model: model, x: x, close: close) }
        }
    }

    /// With nothing picked: the calendar while none is placed, else the next paper; once that is closed, every likely grade.
    @ViewBuilder private func rest(_ page: Page, _ acts: ExamActs) -> some View {
        if panes.restHidden {
            ExamForecasts(rows: model.forecast).modifier(ExamPages(push: leaving))
        } else if !closed, let first = page.first {
            sideView(first, page, acts, close: acts.close).id(first)
        } else if !closed, page.tab == .finals, !model.subjects.isEmpty {
            sideView(.place, page, acts, close: acts.close)
        } else if model.forecast.contains(where: { $0.grade != nil }) {
            ExamForecasts(rows: model.forecast)
        } else if model.loaded {
            Text("Pick an exam to see it here.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .frame(maxWidth: .infinity).padding(.top, 60)
        }
    }

    private func list(_ page: Page, _ acts: ExamActs) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if slim { top(page) }
                if let problem = model.problem {
                    ProblemNote(what: problem, id: "exams-problem") { Task { await model.load(store) } }
                        .padding(.horizontal, space.colPad).padding(.top, space.partGap)
                }
                if model.loaded {
                    ExamsRows(acts: acts, tab: page.tab, over: page.over, coming: page.coming, tests: page.tests ?? [], sat: page.sat,
                              on: page.on, wide: listWidth >= 700, open: push)
                } else {
                    LoadingNote(what: "Reading your exams").padding(space.colPad)
                }
            }
            .padding(.bottom, Device.isPhone ? PhonePlus.room : 72)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { listWidth = $0 }
        .accessibilityIdentifier("exams-list")
    }

    // MARK: the road, or the day's card

    @ViewBuilder private func top(_ page: Page) -> some View {
        let today: [JSONValue] = page.tab == .finals ? model.finals.filter { $0["days"]?.int == 0 } : []
        if !today.isEmpty {
            VStack(spacing: 10) {
                ForEach(Array(today.enumerated()), id: \.offset) { _, r in PaperDayCard(r: r, now: model.now) }
            }
            .padding(.horizontal, space.colPad).padding(.vertical, 12)
        } else if page.tab == .tests {
            if let first = page.tests?.first {
                let said = ExamsPage.headline("your next test, \(first.it.title)", date: first.it.date, time: first.it.time, days: first.it.days, short: phone)
                ExamRoadView(lights: testLights(page.tests ?? []), count: said.count, rest: said.rest, on: page.on) { side = .test($0) }
            }
        } else if page.tab == .finals, !model.subjects.isEmpty {
            if let first = page.coming.first {
                let begun: Bool = !page.sat.isEmpty || !page.over.isEmpty
                let said = ExamsPage.headline(ExamsPage.firstWords(page.coming, begun: begun), date: first.it.date, time: first.it.time, days: first.it.days, short: phone)
                ExamRoadView(lights: paperLights(page.coming), count: said.count, rest: said.rest, on: page.on) { side = .paper($0) }
            } else if page.sat.isEmpty {
                ExamRoadView(lights: [], count: "Place your exams", rest: "Pick a subject, then press its day. Each exam lights up here.", on: nil) { _ in }
            }
        }
    }

    private func paperLights(_ coming: [ExamsPage.Of<ExamsPage.Exam>]) -> [ExamRoadView.Light] {
        zip(coming, ExamsPage.roadItems(coming, short: slim)).map { p, item in
            let full = "\(ExamRoad.dayWords(p.it.date)), \(p.subject.name) \(p.it.paper), \(ExamRoad.until(p.it.days))"
            return ExamRoadView.Light(item: item, color: store.color(workstream: p.subject.id), full: full)
        }
    }

    private func testLights(_ tests: [ExamsPage.Of<ExamsPage.Test>]) -> [ExamRoadView.Light] {
        tests.map { t in
            let full = "\(ExamRoad.dayWords(t.it.date)), \(t.subject.name): \(t.it.title), \(ExamRoad.until(t.it.days))"
            return ExamRoadView.Light(item: .init(id: t.id, date: t.it.date, label: t.it.title), color: store.color(workstream: t.subject.id), full: full)
        }
    }
}

/// The way into Exams from Study. On the iPad Exams is a page of the stack's path, so what it opens stands on top of it.
struct ExamsRow: View {
    @Environment(\.pushPage) private var pushPage

    var body: some View {
        Group {
            if pushPage != nil, !Device.isPhone {
                NavigationLink(value: Screen.exams) { label }
            } else {
                NavigationLink(destination: { ExamsView() }) { label }
            }
        }
        .accessibilityIdentifier("study-exams")
    }

    private var label: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text("Exams").font(.nx(.body))
                Text("Each subject's paper, day and time, and how the ones sat went").font(.nx(.caption)).foregroundStyle(.secondary)
            }
        } icon: { Image(systemName: "calendar.badge.clock") }
    }
}

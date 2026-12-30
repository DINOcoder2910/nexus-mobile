import NexusCore
import SwiftUI

/// What stands in the side of Applications: a school, or a day of the season.
enum AppsPick: Hashable {
    case school(String)
    /// a deadline's date, or `noDate`: the open work with none
    case day(String)
    static let noDate = "none"
}

/// Applications (redrawn Dec 28 2026, the laptop's Applications.tsx, one layout in Normal and Compact): the season as one thin line
/// (SeasonView.swift) over three tabs. Schools is every school by what it waits for (SchoolsList) with the picked one beside it
/// (SchoolSide); Essays the board with the write order beside it (EssaysTab); Research every school of the database (ResearchView). On
/// the iPhone the picked one is a page, and the season scrolls away with the list. A school's own page is SchoolPage.
struct ApplicationsView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.space) private var space
    var go: (Screen) -> Void
    @AppStorage("apps.tab") private var kept = "schools"
    @State private var memo = AppsPageMemo()
    @State private var picked: AppsPick?
    @State private var find = ""
    /// the results and offers stand where the list was
    @State private var results: ResultsShown?
    @State private var adding = false
    /// the essays have to scroll to the submitted ones
    @State private var toSent = false
    @State private var width: CGFloat = 0

    enum ResultsShown { case list, compared }
    private var slim: Bool { Device.isPhone || across == .compact }
    /// (the Tracker of before is Schools now)
    private var tab: String { ["essays", "research"].contains(kept) ? kept : "schools" }
    private static let tabNames = [("schools", "Schools"), ("essays", "Essays"), ("research", "Research")]

    var body: some View {
        let data = AppsData.shared
        let page = memo.page(store, data)
        VStack(spacing: 0) {
            if seasonStands(page) {
                SeasonView(season: page.season, today: page.model.today, picked: tab == "schools" ? picked : nil, pick: show)
                Kit.line.frame(height: 1)
            }
            open(page)
        }
        .background(Kit.page)
        // the iPhone has the tabs across the width under the bar, as the Roadmap has
        .safeAreaInset(edge: .top, spacing: 0) {
            if slim { tabs.padding(.horizontal, space.colPad).padding(.vertical, 8).background(Kit.page) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .searchable(text: $find, prompt: tab == "schools" ? "Find a school" : tab == "essays" ? "Find a school or a prompt" : "Find a school or a city")
        .navigationTitle("Applications")
        .navigationBarTitleDisplayMode(.inline)
        .barKeepsTheme()
        .phoneName("Applications")
        .toolbar { bar(page) }
        .sheet(isPresented: $adding) { AddSchoolSheet { id in after { show(.school(id)) } } }
        .task { data.loadDB() }
        // (what he looks for is in the list, not in the results)
        .onChange(of: find) { _, now in if !now.isEmpty { results = nil } }
        // removed, or its last work done: nothing to stand beside the list any more
        .onChange(of: store.snapshot.loadedAt) { _, _ in if let picked, !memo.page(store, data).holds(picked) { self.picked = nil } }
    }

    /// over the tabs where there is height for it; on an iPhone it is the list's first row
    private func seasonStands(_ page: AppsPage) -> Bool { !slim && tab != "research" && !page.model.applying.isEmpty }

    @ViewBuilder private func open(_ page: AppsPage) -> some View {
        switch tab {
        case "research": ResearchView(page: page, query: $find, slim: slim, width: width, go: go)
        case "essays": EssaysTab(page: page, find: find, season: slim, toSent: $toSent, pick: show, go: go)
        default: schools(page)
        }
    }

    // MARK: Schools

    private func schools(_ page: AppsPage) -> some View {
        Panes(picked: $picked) {
            if let results {
                ResultsPane(model: page.model, compared: results == .compared, back: { self.results = nil }, go: go)
            } else {
                SchoolsList(page: page, find: find, picked: picked, season: slim && !page.model.applying.isEmpty, pick: show, results: { showResults(page) },
                            research: { choose("research") }, go: go)
            }
        } side: { p in side(p, page) }
    }

    @ViewBuilder private func side(_ p: AppsPick, _ page: AppsPage) -> some View {
        switch p {
        case .school(let id):
            if let s = page.model.school(id) { SchoolSide(school: s, page: page, pick: show, close: { picked = nil }, go: go) }
        case .day(let day):
            if let g = page.gate(day) { SeasonDayDetail(gate: g, model: page.model, pick: show) { picked = nil } }
        }
    }

    /// picks it, beside the schools
    private func show(_ p: AppsPick) {
        if tab != "schools" { choose("schools") }
        picked = p
    }

    private func showResults(_ page: AppsPage) {
        choose("schools")
        picked = nil
        results = OfferTable.admits(page.model.applying).count > 1 ? .compared : .list
    }

    /// once a sheet has gone: a page pushed while one closes is lost
    private func after(_ act: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            act()
        }
    }

    // MARK: the bar

    private func choose(_ t: String) {
        kept = t
        find = ""
        results = nil
    }

    private var tabs: some View {
        Picker("Show", selection: Binding(get: { tab }, set: { choose($0) })) {
            ForEach(Self.tabNames, id: \.0) { Text($0.1).tag($0.0) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("apps-tab")
    }

    /// where the three don't fit: the open one, with the others in its menu
    private var tabMenu: some View {
        Menu {
            Picker("Show", selection: Binding(get: { tab }, set: { choose($0) })) { ForEach(Self.tabNames, id: \.0) { Text($0.1).tag($0.0) } }
        } label: {
            HStack(spacing: 5) {
                Text(Self.tabNames.first { $0.0 == tab }?.1 ?? "Schools").font(.nx(.headline, .semibold))
                Image(systemName: "chevron.down").font(.nx(.caption2, .semibold))
            }
            .foregroundStyle(Kit.ink)
        }
        .accessibilityIdentifier("apps-tab")
    }

    private var writable: Bool { store.snapshot.readOnlyReason == nil }

    @ToolbarContentBuilder private func bar(_ page: AppsPage) -> some ToolbarContent {
        if !slim {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 14) {
                    // (beside the open sidebar the tabs and Find need all of it; the sidebar says where he is)
                    if width >= 1000 { Text("Applications").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink) }
                    if width >= 760 { tabs.frame(width: 270) } else { tabMenu }
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button { adding = true } label: {
                if width >= 1000 { Label("Add a school", systemImage: "plus").labelStyle(.titleAndIcon) } else { Image(systemName: "plus") }
            }
            .disabled(!writable)
            .accessibilityLabel("Add a school")
            .accessibilityIdentifier("apps-add")
        }
        ToolbarItem(placement: .topBarTrailing) { more(page) }
    }

    private func more(_ page: AppsPage) -> some View {
        let m = page.model
        return Menu {
            if m.applying.contains(where: { $0.applied != nil || AppsResults.decision($0.raw) != nil }) {
                Button { showResults(page) } label: { Label("Results and offers", systemImage: "envelope.open") }.accessibilityIdentifier("apps-more-results")
            }
            if !m.sentRows.isEmpty {
                Button { choose("essays"); toSent = true } label: { Label("Submitted essays", systemImage: "doc.text") }.accessibilityIdentifier("apps-more-sent")
            }
            if AppsData.askHandler != nil && writable {
                Button { ask(m) } label: { Label("Ask Claude about your list", systemImage: "sparkles") }.accessibilityIdentifier("apps-more-ask")
            }
        } label: { Image(systemName: "ellipsis") }
            .accessibilityLabel("More")
            .accessibilityIdentifier("apps-more")
    }

    private func ask(_ m: AppsModel) {
        let folder = store.folder
        AppsData.askHandler?("your applications", m.claudeContext(current: nil, notesExist: { DataFolder.text(folder, $0.folder + "/notes.md") != nil }))
    }
}

/// The results and offers where the list was, with the way back over them.
private struct ResultsPane: View {
    let model: AppsModel
    let compared: Bool
    let back: () -> Void
    var go: (Screen) -> Void
    @Environment(\.space) private var space
    @Environment(NexusStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap - 8) {
                Button(action: back) { Label("Schools", systemImage: "chevron.left") }
                    .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                    .accessibilityIdentifier("apps-results-back")
                ResultsRow(model: model, comparing: compared, go: go)
            }
            .padding(.horizontal, space.colPad)
            .padding(.top, 10).padding(.bottom, Device.isPhone ? PhonePlus.room : 72)
        }
        .refreshable { store.reload() }
    }
}

/// Everything Applications draws out of the folder, worked out once for each read of it.
struct AppsPage {
    let model: AppsModel
    let season: AppsSeason
    let groups: [SchoolGroups.Group]
    /// every school of the database and yours, and yours by its id
    let rows: [UniRow]
    private let rowOf: [String: UniRow]

    init(_ model: AppsModel, db: UniDB?) {
        self.model = model
        season = model.season
        let rows = model.rows(db)
        var of: [String: UniRow] = [:]
        for r in rows { if let id = r.s?.id ?? r.dropped?.id, of[id] == nil { of[id] = r } }
        self.rows = rows
        rowOf = of
        groups = model.schoolGroups { s in of[s.id].flatMap { Unis.tierOf($0) }.flatMap { Unis.tierNames[$0] } ?? "" }
    }

    func row(_ school: String) -> UniRow? { rowOf[school] }
    func gate(_ day: String) -> Gate? { day == AppsPick.noDate ? season.undated : season.gates.first { $0.date == day } }
    func holds(_ p: AppsPick) -> Bool {
        switch p {
        case .school(let id): return model.schools.contains { $0.id == id }
        case .day(let d): return gate(d) != nil
        }
    }
}

/// the page as last worked out, while the folder, the day and the database are the same
@MainActor
final class AppsPageMemo {
    private var key = ""
    private var page: AppsPage?

    func page(_ store: NexusStore, _ data: AppsData) -> AppsPage {
        let k = "\(store.snapshot.loadedAt.timeIntervalSince1970)|\(store.today)|\(data.dbVersion)"
        if k == key, let page { return page }
        let p = AppsPage(data.model(store), db: data.db)
        (key, page) = (k, p)
        return p
    }
}

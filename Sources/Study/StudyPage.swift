import SwiftUI
import NexusCore

/// A class's Study tab (Dec 28 2026, the laptop's StudyHome.tsx): its units at the left by theme, and the picked one as the page, with
/// the one thing to do next lit. A narrow iPad keeps the page and brings the units up from a Units button; the iPhone has a list that
/// opens with the unit he is on, and each unit is a page of its own. Which unit, which card is lit and what fits: NC StudyUnitPlan.
/// (Its own two columns, not Panes: there a narrow iPad keeps the list, here it keeps the page. And Panes pushes with a destination
/// of its own, which a page already in the iPad's path loses, docs/ci-lessons.md.)
struct StudyPage: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    let workstreamId: String
    /// it is a tab of the class's page, whose bar has the name
    var inPage = false

    /// Update what's covered (UnitsUpdate.swift): its sheet sits on the page
    @State private var updatingUnits = false
    /// the units, brought up from the bar while their column has no room; what a tap in them opens once they are gone
    @State private var unitsUp = false
    @State private var afterUnits: (() -> Void)?
    @State private var finding = false
    @State private var width: CGFloat = 0
    @State private var nav = SubjectNav.shared
    @Environment(\.space) private var space
    @State private var openTheme: String?
    @State private var openUnit: String?
    @State private var openQuestion: BankTarget?
    /// back to the bank's questions list (a board opened from it closed)
    @State private var openList: BankTarget?
    /// back to a maths practice paper (a board opened from it closed)
    @State private var openMathsPaper: String?
    @Environment(\.pushPage) private var pushPage

    /// What the units card and the bank open: on top, in the stack's path (Screen.studyTheme…), so it stays and Back goes one page
    /// at a time; pushed by this page where there is no path (a page of its own outside a screen).
    private var themeLink: Binding<String?> {
        Binding(get: { openTheme }, set: { v in if let v, let pushPage { pushPage(.studyTheme(workstreamId, v)) } else { openTheme = v } })
    }
    private var unitLink: Binding<String?> {
        Binding(get: { openUnit }, set: { v in if let v, let pushPage { pushPage(.studyUnit(workstreamId, v)) } else { openUnit = v } })
    }
    private var questionLink: Binding<BankTarget?> {
        Binding(get: { openQuestion }, set: { v in
            if let v, let pushPage { pushPage(.bankQuestion(workstreamId, v.paper, v.q)) } else { openQuestion = v }
        })
    }

    private var lib: StudyLibrary { StudyLibrary.shared }

    private var slim: Bool { Device.isPhone || size == .compact }
    /// the units column's width, while it stands
    private var column: CGFloat? { slim ? nil : StudyUnitPlan.unitsColumn(Double(width)).map { CGFloat($0) } }
    private func unit(_ s: StudyLibrary.Study) -> StudyUnits.Unit? { StudyUnitPlan.unit(nav.unit(for: workstreamId), in: s.units ?? []) }

    var body: some View {
        Group {
            if let s = lib.study(workstreamId) {
                if slim && s.units?.isEmpty == false { list(s) } else if slim || width > 0 { beside(s) } else { Color.clear }
            } else {
                EmptyNote(title: "No study folder here", detail: "A workstream's Study comes from its study/ folder, which the laptop's Study tab makes.", icon: "questionmark.folder")
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Kit.page)
        // where there is no stack path to open them in (see themeLink): on the page, not on the list inside it (the list is one of
        // two layouts and goes while the folder is read again, taking every page it opened with it). Only there: a page in a stack's
        // path that has item destinations of its own made the stack drop what was added to the path after it (Dec 2 2026).
        .pageDestinations(pushPage == nil) { page in
            page
                .navigationDestination(item: $openTheme) { code in UnitDetailView(workstreamId: workstreamId, code: code) }
                .navigationDestination(item: $openUnit) { code in UnitDetailView(workstreamId: workstreamId, code: code) }
                .navigationDestination(item: $openQuestion) { t in BankQuestionView(workstreamId: workstreamId, paper: t.paper, q: t.q) }
                .navigationDestination(item: $openList) { t in BankView(workstreamId: workstreamId, paper: t.inPaper) }
        }
        // back to a maths practice paper after its board (MathsPrepLibrary.returnTo)
        .navigationDestination(item: $openMathsPaper) { key in MathsPrepPaperView(workstreamId: workstreamId, paper: key) }
        .onAppear { NavTrace.note("study appear") }
        .onDisappear { NavTrace.note("study gone") }
        .onChange(of: openTheme) { _, v in NavTrace.note("theme \(v ?? "nil")") }
        .navigationTitle(lib.study(workstreamId).map { "\($0.workstream.name) · Study" } ?? "Study")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(StudyName(name: Device.isPhone && size == .compact && !inPage ? lib.study(workstreamId)?.workstream.name : nil, dot: store.color(workstream: workstreamId)))
        .studyRefresh(store)
        .task(id: lib.study(workstreamId)?.sheets.sheets.count ?? -1) {
            // the question bank: read with the study folder, and again when sync brings a change (BankLibrary)
            if lib.study(workstreamId) != nil { BankLibrary.shared.refresh(workstreamId, store: store) }
        }
        .onAppear {
            // back from a board opened at a question (Write on it): that question again
            if store.openBoard == nil, let r = BankLibrary.shared.returnTo, r.workstream == workstreamId {
                BankLibrary.shared.returnTo = nil
                if r.target.list {
                    if let pushPage { pushPage(.bank(workstreamId, r.target.inPaper)) } else { openList = r.target }
                } else { questionLink.wrappedValue = r.target }
            }
            // back from a board opened at a practice paper's question: that paper again
            if store.openBoard == nil, let r = MathsPrepLibrary.shared.returnTo, r.workstream == workstreamId {
                MathsPrepLibrary.shared.returnTo = nil
                openMathsPaper = r.paper
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if let s = lib.study(workstreamId) {
                    if !slim && column == nil && s.units?.isEmpty == false {
                        Button("Units") { unitsUp = true }.accessibilityIdentifier("study-units")
                    }
                    Button { finding.toggle() } label: { Label("Find a tool", systemImage: "magnifyingglass") }
                        .accessibilityIdentifier("study-find-tool")
                }
            }
        }
        .sheet(isPresented: $unitsUp, onDismiss: { afterUnits?(); afterUnits = nil }) { unitsSheet }
        .sheet(isPresented: $updatingUnits) {
            if let s = StudyLibrary.shared.study(workstreamId) { UnitsUpdateSheet(study: s) }
        }
    }

    /// the question bank with a filter set (Practise now): the bank keeps its filters per list, so it opens on them
    private func openBank(_ f: BankFilter?) {
        if let f { BankLibrary.shared.preset(workstreamId, f) }
        if let pushPage { pushPage(.bank(workstreamId, nil)) } else { openList = BankTarget(paper: "", q: "", list: true) }
    }

    // MARK: the iPad

    private func beside(_ s: StudyLibrary.Study) -> some View {
        let u = unit(s)
        return HStack(spacing: 0) {
            if let column, u != nil {
                ScrollView { units(s, picked: u?.code).padding(space.colPad) }
                    .frame(width: column)
                    .accessibilityIdentifier("study-units-column")
                Kit.line.frame(width: 1).ignoresSafeArea(edges: .bottom).accessibilityHidden(true)
            }
            StudyUnitBody(workstreamId: workstreamId, code: u?.code, width: width - (u == nil ? 0 : column ?? 0), openBank: openBank) { wide in
                VStack(alignment: .leading, spacing: space.partGap) {
                    problems(s)
                    StudyShelfSections(study: s, page: true, wide: wide, finding: finding)
                }
            } side: { waiting(s) }
            // another unit starts at its top, with nothing of the last one's
            .id(u?.code ?? "")
            .refreshable { lib.load(store) }
        }
    }

    private func units(_ s: StudyLibrary.Study, picked: String?) -> some View {
        StudyUnitsList(study: s, picked: picked, pick: { pick($0) }, openTheme: { c in after { themeLink.wrappedValue = c } }, update: { after { updatingUnits = true } })
    }

    private func pick(_ code: String) {
        nav.units[workstreamId] = code
        if slim { unitLink.wrappedValue = code } else { unitsUp = false }
    }

    /// once the units' sheet is gone, or at once where they stand on the page
    private func after(_ go: @escaping () -> Void) {
        if unitsUp { afterUnits = go; unitsUp = false } else { go() }
    }

    @ViewBuilder private var unitsSheet: some View {
        if let s = lib.study(workstreamId) {
            NavigationStack {
                ScrollView { units(s, picked: unit(s)?.code).padding(20) }
                    .background(Kit.page)
                    .navigationTitle("Units")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { unitsUp = false } } }
            }
        }
    }

    // MARK: the iPhone

    private func list(_ s: StudyLibrary.Study) -> some View {
        ScrollViewReader { to in
            ScrollView {
                let phone = Device.isPhone && size == .compact
                PartStack(phone: phone, spacing: space.partGap + 4, close: 8) {
                    problems(s)
                    if let u = unit(s) { StudyUnitNow(study: s, unit: u, open: { pick(u.code) }, openBank: openBank).id(u.code) }
                    StudyWeekCards(study: s)
                    PractiseNowSection(workstreamId: workstreamId, openBank: openBank)
                    units(s, picked: nil)
                    StudyShelfSections(study: s, page: true, finding: finding).id("tools")
                    StudySheetsPart(study: s, code: nil, headOnly: true) { _ in }
                    more(s)
                }
                .padding(.horizontal, phone ? phoneEdge : space.colPad)
                .padding(.vertical, 12)
                // (the last row scrolls clear of the +)
                .padding(.bottom, phone ? PhonePlus.room : 0)
            }
            .accessibilityIdentifier("study-list")
            .refreshable { lib.load(store) }
            .onChange(of: finding) { _, on in if on { to.scrollTo("tools", anchor: .top) } }
        }
        .readsLearn(s.workstream, store: store)
        .readsStand(workstreamId, store: store)
    }

    // MARK: what both have

    /// what is waiting in the class, whichever unit is the page
    @ViewBuilder private func waiting(_ s: StudyLibrary.Study) -> some View {
        StudyWeekCards(study: s)
        PractiseNowSection(workstreamId: workstreamId, openBank: openBank)
        more(s)
    }

    @ViewBuilder private func more(_ s: StudyLibrary.Study) -> some View {
        StudyCourseCard(workstream: s.workstream)
        VStack(alignment: .leading, spacing: 4) {
            ExamReadinessSection(workstreamId: workstreamId)
            BankGlance(workstreamId: workstreamId, open: questionLink)
        }
        .buttonStyle(StudyRowStyle())
        .font(.nx(.callout))
    }

    @ViewBuilder private func problems(_ s: StudyLibrary.Study) -> some View {
        if let e = s.unitsError {
            ProblemNote(what: "The list of units could not be read.", safe: "Its sheets and cards still work.", details: e)
        } else if s.units?.isEmpty != false {
            Text("No units yet. List the syllabus units in study/units.yaml (code, title, status: done, partial or not-yet) and each one gathers its sheets here.")
                .font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
        }
        if s.reviewBroken {
            ProblemNote(what: "Your review progress could not be read.", safe: "The next review keeps the old file aside first, so nothing is lost.")
        }
    }
}

/// The class's name in the iPhone's bar, when its Study stands as a page of its own.
private struct StudyName: ViewModifier {
    let name: String?
    let dot: Color
    func body(content: Content) -> some View {
        if let name { content.phoneHead(name, dot: dot, taken: 60) } else { content }
    }
}

/// The unit he is on, at the top of the iPhone's list: what it is, and its lit card's button.
private struct StudyUnitNow: View {
    let study: StudyLibrary.Study
    let unit: StudyUnits.Unit
    let open: () -> Void
    let openBank: (BankFilter?) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @State private var reads = StudyUnitReads()

    private var phone: Bool { Device.isPhone && size == .compact }

    var body: some View {
        let ways = StudyWay.of(study, unit, reads)
        let lit = StudyWay.lit(ways, unit)
        VStack(alignment: .leading, spacing: 10) {
            Button(action: open) { what(ways.first { $0.id == lit }?.facts ?? "") }
                .buttonStyle(.plain)
                .accessibilityIdentifier("study-now")
            if let w = ways.first(where: { $0.id == lit }) {
                StudyWayButton(way: w, lit: true, workstreamId: study.id, openBank: openBank)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.accentWash, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .task(id: "\(unit.code)|\(BankLibrary.shared.version)") { await reads.load(study.id, unit.code, folder: store.folder) }
    }

    private func what(_ facts: String) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                let code = unit.code + (unit.code == StudyUnits.current(study.units ?? []) ? ", now" : "")
                if phone {
                    Text(unit.title).font(.nx(.headline)).foregroundStyle(Kit.ink).lineLimit(2)
                    Text(facts.isEmpty ? code : code + ". " + facts).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                } else {
                Text(code).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                Text(unit.title).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                if !facts.isEmpty { Text(facts).font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true) }
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Kit.faint).accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }
}

/// One unit as the kit's chip: done (a tick on the accent's wash), partly (half a circle on amber's), not yet (a ring on a tone),
/// or the one studied now (outlined in the subject's colour, "· now").
struct UnitChip: View {
    let code: String
    let status: String
    let color: Color
    /// the unit's question bank: a thin bar under the code for how much of it is done (the laptop's `.ubar.chip`)
    var bank: StandLibrary.UnitBank? = nil

    var body: some View {
        HStack(spacing: 6) {
            UnitMark(status: status, color: fg)
            Text(code).font(.nx(size: 14, .semibold, display: true, relativeTo: .subheadline)).monospacedDigit()
            if status == "now" { Text("· now").font(.nx(.caption, .medium)).opacity(0.85) }
        }
        .foregroundStyle(fg)
        .padding(.leading, 9)
        .padding(.trailing, 11)
        .frame(height: 30)
        .background(bg, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            if status == "now" { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(color, lineWidth: 2) }
        }
        .overlay(alignment: .bottom) {
            if let bank, bank.questions > 0 {
                UnitBar(share: bank.share, height: 3).foregroundStyle(fg).padding(.horizontal, 9).padding(.bottom, 3)
            }
        }
    }

    private var fg: Color {
        switch status {
        case "done": return Theme.accent
        case "partial": return Theme.soon
        case "now": return color
        default: return Kit.muted
        }
    }

    private var bg: Color {
        switch status {
        case "done": return Kit.accentWash
        case "partial": return Kit.warnWash
        case "now": return Kit.page
        default: return Kit.hover
        }
    }
}

/// The chip's mark: a tick, half a circle, or a ring.
struct UnitMark: View {
    let status: String
    let color: Color

    var body: some View {
        Group {
            switch status {
            case "done":
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
            case "partial":
                ZStack {
                    Circle().strokeBorder(color, lineWidth: 1.8)
                    Circle().trim(from: 0.25, to: 0.75).fill(color).rotationEffect(.degrees(180)).padding(1)
                }
                .frame(width: 12, height: 12)
            default:
                Circle().strokeBorder(color, lineWidth: 1.8).frame(width: 12, height: 12)
            }
        }
        .foregroundStyle(color)
        .frame(width: 13, height: 13)
    }
}

func sheetCount(_ n: Int) -> String { "\(n) \(n == 1 ? "sheet" : "sheets")" }

// MARK: Practice classifying, from the Study page

/// A row for each deck with a practice list.
struct PracticeRows: View {
    let study: StudyLibrary.Study

    var body: some View {
        ForEach(study.decks) { f in
            if let d = f.deck, !d.practice.isEmpty {
                NavigationLink {
                    PracticeView(workstreamId: study.id, path: f.path)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "square.grid.2x2").foregroundStyle(.secondary).frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Practice classifying")
                            Text("\(d.title): \(d.practice.count) to sort, unscheduled").font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                .accessibilityIdentifier("study-practice-" + d.id)
            }
        }
    }
}

extension View {
    /// A page's own item destinations, only where its links don't open pages in the stack's path (`pushPage`): in a path, a page with
    /// item destinations made the stack drop the pages added to the path after it ("Go on at", a theme: the push never showed,
    /// Dec 2 2026).
    @ViewBuilder
    func pageDestinations<V: View>(_ on: Bool, _ add: (Self) -> V) -> some View {
        if on { add(self) } else { self }
    }
}

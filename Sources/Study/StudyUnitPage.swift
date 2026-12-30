import SwiftUI
import QuickLook
import NexusCore

/// A unit as a page of its own (the iPhone's Study, and from Exams or a link): StudyUnitBody with its own way to the bank. A theme's
/// code gives every sheet in that theme.
struct UnitDetailView: View {
    @Environment(\.pushPage) private var pushPage
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let code: String
    @State private var bankOpen = false

    var body: some View {
        StudyUnitBody(workstreamId: workstreamId, code: code, openBank: openBank, tools: { _ in EmptyView() }, side: { EmptyView() })
            .navigationTitle(code)
            .navigationBarTitleDisplayMode(.inline)
            .studyRefresh(store)
            // only where there is no stack path to open it in (docs/ci-lessons.md)
            .pageDestinations(pushPage == nil) { page in
                page.navigationDestination(isPresented: $bankOpen) { BankView(workstreamId: workstreamId) }
            }
    }

    private func openBank(_ f: BankFilter?) {
        if let f { BankLibrary.shared.preset(workstreamId, f) }
        if let pushPage { pushPage(.bank(workstreamId, nil)) } else { bankOpen = true }
    }
}

/// A unit's page (the laptop's UnitPage): what it is and how far it is covered, the three cards, the tools, its sheets, the classes
/// that covered it and what to ask Claude; `side` (the week's cards, Practise now) beside those where there is room, under them where
/// there is not. With no code (a class without units) it is the class's own cards, tools and sheets.
struct StudyUnitBody<Tools: View, Side: View>: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    let workstreamId: String
    let code: String?
    let openBank: (BankFilter?) -> Void
    /// given whether there is room for two columns of them
    let tools: (Bool) -> Tools
    let side: Side

    @State private var width: CGFloat = 0
    @State private var reads = StudyUnitReads()
    @State private var preview: URL?
    @State private var pdf: PdfOpen?
    /// the unit's Learn lessons with an explainer video here (LessonVideoViews.swift), and the one playing
    @State private var videos: [LessonVideos.Lesson] = []
    @State private var playing: LessonVideos.Lesson?

    init(workstreamId: String, code: String?, width: CGFloat = 0, openBank: @escaping (BankFilter?) -> Void, @ViewBuilder tools: @escaping (Bool) -> Tools, @ViewBuilder side: () -> Side) {
        self.workstreamId = workstreamId
        self.code = code
        self.openBank = openBank
        self.tools = tools
        self.side = side()
        // (known where the page stands beside the units: another unit is drawn right the first time)
        _width = State(initialValue: width)
    }

    private var study: StudyLibrary.Study? { StudyLibrary.shared.study(workstreamId) }
    private var besides: Bool { Side.self != EmptyView.self && StudyUnitPlan.besides(Double(width)) }

    var body: some View {
        ScrollView {
            if let s = study {
                page(s)
                    .padding(.horizontal, Device.isPhone ? space.colPad : space.colPad + 8)
                    .padding(.vertical, space.partGap)
                    .frame(maxWidth: 1180, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityIdentifier("study-unit-page")
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Kit.page)
        .task(id: "\(code ?? "")|\(BankLibrary.shared.version)") {
            if let code { await reads.load(workstreamId, code, folder: store.folder) }
        }
        .readsLearn(store.workstream(workstreamId), store: store)
        .readsStand(workstreamId, store: store)
        .task(id: "videos " + (code ?? "")) {
            guard let code else { return }
            let all: [LessonVideos.Lesson] = await LessonVideoLoad.of(store.folder, classFolder: store.workstream(workstreamId)?.folder)
            videos = LessonVideos.of(all, unit: code)
        }
        .fullScreenCover(item: $playing) { lesson in LessonPlayerView(lesson: lesson, root: store.folder) }
        .quickLookPreview($preview)
        .pdfPage($pdf)
    }

    private func page(_ s: StudyLibrary.Study) -> some View {
        let u = s.units?.first { $0.code == code }
        let ways = StudyWay.of(s, u, reads)
        return VStack(alignment: .leading, spacing: space.partGap) {
            if let u {
                StudyUnitHead(workstreamId: workstreamId, unit: u, theme: s.themes.first { $0.units.contains { $0.code == u.code } })
            } else if let t = s.themes.first(where: { $0.code == code }) {
                themeHead(t)
            }
            // (a theme's page is its sheets only)
            if (u != nil || code == nil) && !ways.isEmpty {
                StudyWaysRow(ways: ways, lit: StudyWay.lit(ways, u), across: width >= 560, workstreamId: workstreamId, openBank: openBank)
            }
            tools(width >= 620)
            if besides {
                HStack(alignment: .top, spacing: space.colPad + 12) {
                    parts(s, u).frame(maxWidth: .infinity, alignment: .topLeading)
                    sides.frame(width: min(340, (width * 0.34).rounded()), alignment: .topLeading)
                }
            } else {
                parts(s, u)
                sides
            }
        }
    }

    private var sides: some View { VStack(alignment: .leading, spacing: space.partGap) { side } }

    private func themeHead(_ t: StudyUnits.Theme) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t.name.main).font(.nx(.title2, .bold)).foregroundStyle(Kit.ink)
            if let sub = t.name.sub { Text(sub).font(.nx(.callout)).foregroundStyle(Kit.muted) }
        }
    }

    @ViewBuilder private func parts(_ s: StudyLibrary.Study, _ u: StudyUnits.Unit?) -> some View {
        // (the lectures the Learn it card opens aren't offered twice)
        let taught = u.map { LearnMap.shared.courses[s.id]?.unit($0.code) != nil } ?? false
        let rest = taught ? reads.links : Array(reads.links.dropFirst())
        VStack(alignment: .leading, spacing: space.partGap) {
            StudySheetsPart(study: s, code: code, extra: u?.sheets ?? []) { PdfOpen.route($0, root: store.folder, pdf: $pdf, preview: $preview) }
            if !videos.isEmpty || !rest.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    LessonVideosSection(lessons: videos, playing: $playing)
                    CourseLearnSection(links: rest)
                }
                .buttonStyle(StudyRowStyle())
            }
            if let u {
                StudyFromClass(workstreamId: workstreamId, code: u.code)
                StudyAskRow(workstream: s.workstream, unit: u, school: reads.links.isEmpty)
            }
        }
    }
}

/// The unit's code and theme, how far it is covered, its title and its note.
private struct StudyUnitHead: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let unit: StudyUnits.Unit
    let theme: StudyUnits.Theme?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { place; Spacer(minLength: 12); status.fixedSize() }
                VStack(alignment: .leading, spacing: 8) { place; status }
            }
            Text(unit.title).font(.nx(.title2, .bold)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("unit-title")
            note.font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .accessibilityIdentifier("unit-far")
        }
    }

    private var place: some View {
        Text(theme.map { unit.code + ", " + $0.name.main } ?? unit.code).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
    }

    private var note: Text {
        let far = unit.status == "done" ? "Covered." : unit.status == "partial" ? "Partly covered." : "Not covered yet."
        let first = unit.notes.isEmpty ? Text(far) : Text(written: unit.notes)
        return unit.evidence.isEmpty ? first : first + Text(" How we know: " + unit.evidence)
    }

    @ViewBuilder private var status: some View {
        if StudyLibrary.shared.canWrite(store) {
            Picker("In class", selection: Binding(get: { unit.status }, set: { set($0) })) {
                Text("Not yet").tag("not-yet")
                Text("Partly").tag("partial")
                Text("Done").tag("done")
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("unit-status")
        } else {
            Text(StudyUnits.statusLabel(unit.status)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
        }
    }

    /// how far the class got with this unit: its status line in study/units.yaml (the laptop's In class switch, shared backend)
    private func set(_ status: String) {
        do {
            _ = try SharedBackend.shared.call("studyUnitStatus", [("id", .string(workstreamId)), ("code", .string(unit.code)), ("status", .string(status))], folder: store.folder)
            store.didWrite()
            StudyLibrary.shared.load(store)
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
    }
}

/// Sheets and papers: this unit's, the way to all of them, and Add.
struct StudySheetsPart: View {
    @Environment(NexusStore.self) private var store
    let study: StudyLibrary.Study
    let code: String?
    var extra: [String] = []
    /// only the way to all of them (the iPhone's list)
    var headOnly = false
    let open: (URL) -> Void
    @State private var uploading = false

    var body: some View {
        let list = code.map { StudySheets.sheetsFor(unit: $0, in: study.sheets.sheets, extra: extra) } ?? []
        let all = study.sheets.sheets.count
        VStack(alignment: .leading, spacing: 4) {
            StudyHead(title: "Sheets and papers") {
                Button { uploading = true } label: { Label("Add", systemImage: "plus") }
                    .buttonStyle(StudyChipStyle(plain: true))
                    .disabled(!StudyLibrary.shared.canWrite(store))
                    .accessibilityLabel("Upload a sheet")
                    .accessibilityIdentifier("study-upload")
            }
            if all > 0 {
                FlowRow(spacing: 2) {
                    NavigationLink { SheetsBrowser(workstreamId: study.id) } label: { Text(headOnly ? "All \(sheetCount(all))" : "\(list.count) of \(all) here, see all") }
                        .accessibilityIdentifier("study-sheets")
                    if let code, !list.isEmpty {
                        NavigationLink { SheetsBrowser(workstreamId: study.id, unit: code) } label: { Text("These as a table") }
                            .accessibilityIdentifier("study-sheets-unit")
                    }
                }
                .buttonStyle(StudyChipStyle(plain: true))
                .foregroundStyle(Kit.muted)
                .padding(.leading, -8)
            }
            ForEach(list) { sh in
                SheetRow(sheet: sh, root: store.folder, onUnit: nil, workstreamId: study.id, open: open).padding(.vertical, 6)
                if sh.id != list.last?.id { Kit.line.frame(height: 1) }
            }
            if list.isEmpty && !headOnly { quiet }
        }
        .sheet(isPresented: $uploading) { UploadSheetView(workstreamId: study.id) }
    }

    private var quiet: some View {
        Text(code.map { "A sheet lands here by itself when \($0), its topic or its unit's folder is in its name. Sheets are kept in \(study.config.sheets)." }
             ?? "Sheets are kept in \(study.config.sheets). With units added, each one shows its own here.")
            .font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
    }
}

/// The class recordings that covered this unit, newest first (nexus reading.rs readingUnitClasses through SharedBackend; no Claude).
private struct StudyFromClass: View {
    struct Class: Equatable { var path: String; var title: String; var when: String }
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let code: String
    @State private var classes: [Class] = []
    @State private var whole = false

    var body: some View {
        // (always a view, so its task runs)
        VStack(alignment: .leading, spacing: 0) {
            if !classes.isEmpty {
                StudyHead(title: "From class") {
                    if classes.count > 4 {
                        Button(whole ? "Fewer" : "All \(classes.count)") { whole.toggle() }.buttonStyle(StudyChipStyle(plain: true))
                    }
                }
                ForEach(whole ? classes : Array(classes.prefix(4)), id: \.path) { c in
                    NavigationLink { RecordingPage(path: c.path) } label: { row(c) }
                        .buttonStyle(StudyRowStyle())
                        .accessibilityIdentifier("unit-class")
                }
            }
        }
        .task(id: code) { await load() }
    }

    private func row(_ c: Class) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(c.title)
                if !c.when.isEmpty { Text(c.when).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
        } icon: { Image(systemName: "mic") }
    }

    private func load() async {
        let folder = store.folder, id = workstreamId, c = code
        for _ in 0..<30 {
            guard let v = try? await Task.detached(priority: .utility) { try SharedBackend.shared.call("readingUnitClasses", [("id", .string(id)), ("code", .string(c))], folder: folder) }.value else { return }
            if let b = v["building"], b != .null {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                continue
            }
            var out: [Class] = []
            for r in v["classes"]?.array ?? [] {
                guard let p = r["path"]?.string else { continue }
                out.append(Class(path: p, title: r["title"]?.string ?? "Class", when: r["when"]?.string ?? ""))
            }
            classes = out
            return
        }
    }
}

/// What to ask Claude about the unit (the laptop's `ibAsks`, word for word): the panel opens with the words, unsent.
private struct StudyAskRow: View {
    let workstream: Workstream
    let unit: StudyUnits.Unit
    /// a school unit (a course's goes nowhere next at university: it is there)
    let school: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Ask Claude").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            FlowRow(spacing: 8) {
                ForEach(asks, id: \.id) { a in
                    Button(a.label) { ClaudeChatSession.open(looking: "\(workstream.name) (\(workstream.folder)), unit \(unit.code) \(unit.title)", draft: a.text) }
                        .buttonStyle(StudyChipStyle(claude: true))
                        .accessibilityIdentifier("unit-ask-" + a.id)
                }
            }
        }
    }

    private struct Ask { let id, label, text: String }
    private var asks: [Ask] {
        let u = "\(unit.code) \(unit.title)", s = workstream.name
        var out = [
            Ask(id: "teach", label: "Explain it", text: "Explain \(u) for my subject \(s): the idea first with an intuition or a picture, then what the exam wants (the facts, equations with their conditions, definitions in the markscheme's words), the classic mistakes, and one worked exam-style example."),
            Ask(id: "problems", label: "Exam questions", text: "Set me 4 exam-style questions on \(u) (my subject \(s)), easier to harder, with their marks, one at a time. Mark each answer I give against markscheme points before the next, show where marks would be lost, and at the end tell me what to work on."),
            Ask(id: "cards", label: "Make cards", text: "Make flashcards for \(u) in my subject \(s): definitions, key facts and equations with their conditions, and the standard methods, one idea per card. Put them in \(workstream.folder)/study/decks/: the deck for \(unit.code) if there is one, else a new deck named for it, written like the decks already there."),
        ]
        if school {
            out.append(Ask(id: "next", label: "Where it goes next", text: "I'm going to study engineering. Show me where \(u) (\(s)) goes at first-year university level: what the school course leaves out or simplifies, the next idea built on it, and one problem at that level for me to try."))
        }
        return out
    }
}

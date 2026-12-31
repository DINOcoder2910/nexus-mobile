import SwiftUI
import NexusCore

/// A class's Home (Dec 28 2026, the laptop's ClassPage.tsx): the band in its colour (ClassBand), then what to do next and what he
/// worked on last, and beside it what is coming, what its teachers wrote and what waits to be gone over (ClassSide).
///
/// Side by side from PanesPlan's width on, each scrolling by itself. On a narrower iPad the side comes over the page from a button in
/// the bar; on an iPhone, and in a slim split, its parts follow Next up. (Not Panes itself: nothing is picked here, and the band
/// stands over both columns.)
struct ClassHome<Extras: View, Facts: View>: View {
    let workstream: Workstream
    /// the class's own (SubjectNotebooks.match)
    let notebooks: [String]
    let actions: NotebookActions
    let wsActions: WorkstreamActions
    let noteActions: ClassNoteActions
    let go: (Screen) -> Void
    let open: (SubjectPage.Tab) -> Void
    /// what a class shows when it has it: Spanish, sources, sites
    @ViewBuilder let extras: Extras
    /// what its syllabus said, for a course made from one: under what is next
    @ViewBuilder let facts: Facts

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var width: CGFloat?
    /// the side, over the page on a narrow iPad
    @State private var over = false
    @State private var mistakes: MistakeStack.Stack?

    private var slim: Bool { Device.isPhone || size == .compact }
    private var phone: Bool { Device.isPhone && size == .compact }
    private var plan: PanesPlan? { width.map { PanesPlan.at($0, slim: slim) } }
    private var folded: Bool { if case .over = plan { return true } else { return false } }

    var body: some View {
        Group {
            if let plan { arranged(plan) } else { Color.clear }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .toolbar {
            if folded {
                ToolbarItem(placement: .primaryAction) {
                    Button { over.toggle() } label: { Label("What’s coming", systemImage: "sidebar.right") }
                        .accessibilityIdentifier("class-side-open")
                }
            }
        }
        .onChange(of: folded) { _, now in if !now { over = false } }
        .task(id: "\(workstream.id)|\(BankLibrary.shared.version)") {
            mistakes = await MistakesView.read(workstream.id, folder: store.folder)
        }
    }

    // MARK: how it stands in the width it has

    @ViewBuilder
    private func arranged(_ plan: PanesPlan) -> some View {
        switch plan {
        case .columns(_, let side):
            VStack(spacing: 0) {
                band
                HStack(spacing: 0) {
                    ScrollView { inColumn { nextUp; facts; rest } }
                        .frame(maxWidth: .infinity)
                    Kit.line.frame(width: 1)
                    ScrollView { inColumn { besides } }
                        .frame(width: side)
                }
            }
        case .over(let w):
            onePage { nextUp; facts; rest }
                .overlay(alignment: .trailing) { overPage(w) }
        case .pushed:
            onePage { nextUp; facts; besides; rest }
        }
    }

    private func onePage(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                band
                inColumn(content)
            }
        }
    }

    private func inColumn(@ViewBuilder _ content: () -> some View) -> some View {
        ClassStack(spacing: phone ? 0 : space.partGap + 6) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, phone ? phoneEdge : space.colPad)
            .padding(.top, phone ? 6 : space.partGap)
            // (the iPhone's tabs, and an iPad page's feedback button, stand over the end)
            .padding(.bottom, Device.isPhone ? 90 : 64)
    }

    private func overPage(_ w: CGFloat) -> some View {
        ZStack(alignment: .trailing) {
            if over {
                Color.clear.contentShape(Rectangle()).onTapGesture { over = false }.accessibilityHidden(true)
                ScrollView { inColumn { besides } }
                    .frame(width: w)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background { Kit.page.shadow(color: .black.opacity(0.18), radius: 18, x: -4).ignoresSafeArea(edges: .bottom) }
                    .overlay(alignment: .leading) { Kit.line.frame(width: 1) }
                    .transition(still ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(Kit.snap, value: over)
    }

    private var band: some View {
        ClassBand(workstream: workstream, slim: slim, go: go, mistakes: mistakes != nil)
    }

    // MARK: the page

    @ViewBuilder
    private var nextUp: some View {
        ClaudeAsksCard(subject: workstream.id)
        ClassNextUp(workstream: workstream) { open(.tasks) }
    }

    @ViewBuilder
    private var rest: some View {
        ClassLatest(workstream: workstream, notebooks: notebooks, actions: actions, open: open)
        ClassNotesPart(workstream: workstream, actions: noteActions)
        InDrive(workstream: workstream, calm: true)
    }

    private var besides: some View {
        ClassSide(workstream: workstream, wsActions: wsActions, mistakes: mistakes, go: go) { extras }
    }
}

/// Parts under one another with air between the ones that show something: a part with nothing to say (no recordings to go over, no
/// sources) stands in the page to read its data, and takes no room.
struct ClassStack: Layout {
    let spacing: CGFloat

    private func heights(_ width: CGFloat?, _ subviews: Subviews) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width: CGFloat = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let shown = heights(width, subviews).filter { $0 > 0 }
        let gaps = CGFloat(max(0, shown.count - 1)) * spacing
        return CGSize(width: width, height: shown.reduce(0, +) + gaps)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for (v, h) in zip(subviews, heights(bounds.width, subviews)) {
            v.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: h))
            if h > 0 { y += h + spacing }
        }
    }
}

// MARK: - Next up

/// The class's next five tasks as calm rows, Add, and all of them in its Tasks.
private struct ClassNextUp: View {
    let workstream: Workstream
    let all: () -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @State private var width: CGFloat = 0

    /// planned soonest, then due soonest, then the file's order (the questions a Claude left stand over it, ClaudeAsksCard)
    private var tasks: [NexusTask] {
        let open = store.planning.open.filter { $0.shows(in: workstream.id) && !Projects.isQuestion($0) }
        func when(_ t: NexusTask) -> String { ([t.plannedDays.min(), t.due].compactMap { $0 }.min()) ?? "9999" }
        return open.sorted { (when($0), $0.order) < (when($1), $1.order) }
    }

    var body: some View {
        let list = tasks
        let phone = Device.isPhone && size == .compact, editable = store.snapshot.readOnlyReason == nil
        let add = ProjectQuietButton(title: phone ? "Add a task" : "Add", icon: "plus", id: "subject-next-add") {
            store.capture = .init(workstream: workstream.id, parent: nil, plan: nil)
        }
        VStack(alignment: .leading, spacing: phone ? 0 : 4) {
            PagePart("Next up", page: "class", id: "next", count: list.isEmpty ? nil : "\(list.count)", startsOpen: true) {
                HStack(spacing: 8) {
                    ProjectHead(title: "Next up", said: list.isEmpty ? nil : "\(list.count)")
                    if editable { add }
                }
            } content: {
            if list.isEmpty {
                Text("No open tasks.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            ForEach(Array(list.prefix(5).enumerated()), id: \.element.id) { i, t in
                if i > 0 { Kit.line.frame(height: 1).padding(.leading, 38) }
                TaskRow(task: t, calm: TaskRow.Calm(wide: width >= TaskRow.Calm.columns, inset: 0), showWorkstream: false)
            }
            if list.count > 5 {
                ProjectQuietButton(title: "All \(list.count)", icon: "chevron.right", id: "subject-next-all", run: all)
            }
            if phone && editable { add }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("subject-next")
    }
}

// MARK: - Pages and files

/// The pages and files touched last, as one line of pictures; the counts and All go to the parts that hold them.
private struct ClassLatest: View {
    let workstream: Workstream
    let notebooks: [String]
    let actions: NotebookActions
    let open: (SubjectPage.Tab) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @State private var read: ClassPages.Read?
    @State private var width: CGFloat = 0
    @State private var opened: ClassPages.Item?

    private static let gap: CGFloat = 14
    private var fits: Int {
        let least: CGFloat = Device.isPhone ? 136 : 150
        return max(2, Int((width + Self.gap) / (least + Self.gap)))
    }

    var body: some View {
        let files = (read?.files ?? []).filter { !$0.study }
        let pages = read?.pages ?? []
        let all = (pages + files).sorted { $0.edited > $1.edited }
        VStack(alignment: .leading, spacing: 6) {
            PagePart("Pages and files", page: "class", id: "latest", count: all.isEmpty ? nil : "\(all.count)", gap: 6) { head(pages.count, files.count) } content: {
                if Device.isPhone && size == .compact && !all.isEmpty { HStack(spacing: 18) { counts(pages.count, files.count) } }
                if read != nil && all.isEmpty { none }
                if width > 0 && !all.isEmpty { line(Array(all.prefix(fits))) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("class-latest")
        .classOpens($opened)
        .task(id: "\(workstream.id)|\(notebooks.joined(separator: "|"))|\(store.notebooksVersion)|\(store.snapshot.loadedAt.timeIntervalSince1970)") {
            let r = await ClassPages.read(workstream, notebooks: notebooks, root: store.folder)
            if !Task.isCancelled { read = r }
        }
    }

    /// on one line, or the counts under it where large words don't fit
    private func head(_ pages: Int, _ files: Int) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { title; counts(pages, files); Spacer(minLength: 0); more(pages, files) }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) { title; Spacer(minLength: 0); more(pages, files) }
                HStack(spacing: 14) { counts(pages, files) }
            }
        }
        .frame(minHeight: 44)
    }

    private var title: some View {
        Text("Pages and files").font(.nx(.headline)).foregroundStyle(Kit.ink).fixedSize().accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func counts(_ pages: Int, _ files: Int) -> some View {
        if pages > 0 { ProjectQuietButton(title: pages == 1 ? "1 page" : "\(pages) pages", id: "class-latest-pages") { open(.notebooks) }.fixedSize() }
        if files > 0 { ProjectQuietButton(title: files == 1 ? "1 file" : "\(files) files", id: "class-latest-files") { open(.files) }.fixedSize() }
    }

    @ViewBuilder
    private func more(_ pages: Int, _ files: Int) -> some View {
        if pages + files > 0 {
            ProjectQuietButton(title: "All", icon: "chevron.right", id: "class-latest-all") { open(pages > 0 ? .notebooks : .files) }.fixedSize()
        }
    }

    private var none: some View {
        HStack(spacing: 6) {
            Text("No pages or files yet.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            ProjectQuietButton(title: "Start a page in Notebooks", id: "class-latest-start") { open(.notebooks) }
        }
    }

    private func line(_ items: [ClassPages.Item]) -> some View {
        HStack(alignment: .top, spacing: Self.gap) {
            ForEach(items) { i in
                ClassTile(item: i, actions: actions, tint: store.color(workstream: workstream.id)) { opened = $0 }
                    .frame(maxWidth: .infinity)
            }
            // (a few stay the size of many)
            ForEach(items.count..<max(items.count, fits), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
        }
    }
}

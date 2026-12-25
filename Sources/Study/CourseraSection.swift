import SwiftUI
import NexusCore

/// What the course's page and the browser's bar ask of the shared backend (coursera.rs) for a Coursera course.
@MainActor
enum CourseraCalls {
    /// a course's outline with his ticks; nil when it isn't a Coursera course Nexus knows, or this app's core is older than that
    static func outline(_ ws: String, folder: URL) async -> CourseraOutline? {
        guard case .success(let v) = await ChemP1.call("coursera", [("id", .string(ws))], folder: folder) else { return nil }
        return CourseraOutline(v)
    }

    /// what the page at `url` is; nil when it isn't one of a course he has
    static func at(_ url: String, folder: URL) async -> CourseraHere? {
        guard CourseraAddress(url) != nil, case .success(let v) = await ChemP1.call("courseraAt", [("url", .string(url))], folder: folder) else { return nil }
        return CourseraHere(v)
    }

    static func tick(_ store: NexusStore, ws: String, item: CourseraItem, done: Bool, words: String? = nil, undone: @escaping @MainActor () -> Void = {}) async {
        await change(store, "courseraTick", ws, [("item", .string(item.id)), ("done", .bool(done))], words ?? "\(done ? "Ticked" : "Unticked") “\(item.title)”", undone)
    }

    static func tickAll(_ store: NexusStore, ws: String, module: CourseraModule, done: Bool) async {
        await change(store, "courseraTickAll", ws, [("module", .string(module.code)), ("done", .bool(done))], "\(done ? "Ticked" : "Unticked") all of “\(module.title)”", {})
    }

    /// One change: the files written go to sync, and the bar says what was done, with Undo.
    private static func change(_ store: NexusStore, _ cmd: String, _ ws: String, _ args: [(String, JSONValue)], _ words: String, _ undone: @escaping @MainActor () -> Void) async {
        if let r = store.snapshot.readOnlyReason { store.toast = .init(message: r); return }
        switch await ChemP1.call(cmd, [("id", .string(ws))] + args, folder: store.folder) {
        case .success(let v):
            // (the first tick also makes the course's study folder, which `changed` doesn't list: sync looks at everything then)
            let paths = (v["changed"]?.array ?? []).compactMap(\.string)
            let first = StudyLibrary.shared.study(ws) == nil
            store.reload()
            if first { store.didWrite(listChanged: true); StudyLibrary.shared.load(store) } else { store.didWrite(touched: paths + [NexusStore.actionsFile]) }
            var undo: NexusStore.ToastAction?
            if let id = v["action"]?["id"]?.string {
                undo = NexusStore.ToastAction(label: "Undo", testId: "toast-undo-action", run: { [weak store] in
                    Task { @MainActor in if await store?.undoAction(id) == true { undone() } }
                })
            }
            store.toast = .init(message: words, action: undo)
        case .failure(let e):
            store.toast = .init(message: "That tick was not saved: " + ((e as? SharedBackend.Failure)?.description ?? e.localizedDescription))
        }
    }
}

/// Coursera on a course's Overview (the laptop's study/Coursera.tsx): what is next, the outline with his own ticks, the same lecture
/// on YouTube, the textbook's page, cards due, the workbench and the links. Nexus never reads Coursera: it knows the outline it
/// ships with and opens addresses, in Nexus's own Browser. Claude is offered on lectures and readings only, by topic and textbook.
/// SubjectPage reads the outline and shows this only when there is one.
struct CourseraSection: View {
    let outline: CourseraOutline
    let workstream: Workstream
    let go: (Screen) -> Void
    /// the subject's Study tab, where its cards are
    let study: () -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.browserTab) private var browserTab
    @State private var folds: [String: Bool] = [:]
    @State private var pdf: PdfOpen?
    @State private var busy: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            nextCard
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Outline").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                    Spacer()
                    Text(size).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                }
                ForEach(outline.courses) { c in course(c) }
                Text("These ticks are your own: Nexus can’t see what Coursera has marked.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            tools
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coursera")
        .pdfPage($pdf)
    }

    private var size: String {
        let n = outline.modules.count
        return (outline.courses.count > 1 ? "\(outline.courses.count) courses, " : "") + "\(n) modules"
    }

    // MARK: what is next

    private var nextCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let i = outline.next {
                let m = outline.modules.first { $0.code == outline.nextModule }
                Text("Next" + (m.map { " · \($0.code) \($0.title)" } ?? "")).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                Text(i.title).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
            } else {
                Text(outline.by).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                Text("Everything is ticked").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
            }
            ProgressView(value: outline.count.share).tint(Theme.accent).accessibilityLabel(outline.count.line)
            HStack(spacing: 12) {
                Text(outline.count.line).font(.nx(.subheadline)).monospacedDigit().foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("csr-progress")
                Spacer(minLength: 0)
                Button { web(outline.next?.url ?? outline.url) } label: {
                    if let i = outline.next {
                        Label(i.go + (i.minutes.map { " · \(Coursera.time($0))" } ?? ""), systemImage: Self.icon(i.kind))
                    } else {
                        Text("Open the course")
                    }
                }
                .buttonStyle(.kitPrimary)
                .accessibilityIdentifier("csr-continue")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface()
    }

    // MARK: the outline

    @ViewBuilder
    private func course(_ c: CourseraCourse) -> some View {
        if outline.courses.count > 1 {
            HStack(alignment: .firstTextBaseline) {
                Text(c.name).font(.nx(.headline)).foregroundStyle(Kit.ink)
                Spacer(minLength: 8)
                Text(c.count.words).font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted)
            }
            .padding(.top, 8)
        }
        ForEach(c.modules) { m in module(m) }
    }

    private func isOpen(_ m: CourseraModule) -> Bool { folds[m.code] ?? (m.code == outline.nextModule) }

    private func module(_ m: CourseraModule) -> some View {
        let open = isOpen(m)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Button { withAnimation(.snappy) { folds[m.code] = !open } } label: { moduleHead(m, open: open) }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(m.code) \(m.title), \(m.count.words)")
                    .accessibilityValue(open ? "open" : "folded")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("csr-mod-\(m.code)")
                Menu {
                    Button { run(m.code) { await CourseraCalls.tickAll(store, ws: outline.id, module: m, done: true) } } label: { Label("Tick all of it", systemImage: "checkmark.circle") }
                        .disabled(m.count.all)
                    Button { run(m.code) { await CourseraCalls.tickAll(store, ws: outline.id, module: m, done: false) } } label: { Label("Untick all of it", systemImage: "circle") }
                        .disabled(m.count.done == 0)
                } label: { dots }
                .accessibilityLabel("More for \(m.title)")
                .accessibilityIdentifier("csr-more-\(m.code)")
            }
            .padding(.leading, 14).padding(.trailing, 4)
            if open {
                ForEach(m.items) { i in
                    Kit.line.frame(height: 1).padding(.leading, 52)
                    item(i, in: m)
                }
            }
        }
        .kitSurface()
        .clipShape(RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
    }

    private func moduleHead(_ m: CourseraModule, open: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: open ? "chevron.down" : "chevron.right").font(.nx(.caption, .semibold)).foregroundStyle(Kit.faint).frame(width: 14)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(m.code)  \(m.title)").font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                Text(m.count.words).font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private var dots: some View {
        Image(systemName: "ellipsis").font(.nx(.callout)).foregroundStyle(Kit.muted).frame(width: 40, height: 44).contentShape(Rectangle())
    }

    private func item(_ i: CourseraItem, in m: CourseraModule) -> some View {
        HStack(alignment: .top, spacing: 2) {
            Button { run(i.id) { await CourseraCalls.tick(store, ws: outline.id, item: i, done: i.done == nil) } } label: {
                Image(systemName: i.done == nil ? "circle" : "checkmark.circle.fill").font(.system(size: 20))
                    .foregroundStyle(i.done == nil ? Kit.faint : Theme.accent).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(busy.contains(i.id))
            .accessibilityLabel("Done: \(i.title)")
            .accessibilityValue(i.done == nil ? "not ticked" : "ticked")
            .accessibilityIdentifier("csr-tick-\(i.id)")
            VStack(alignment: .leading, spacing: 0) {
                Button { web(i.url) } label: { itemTitle(i) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens on Coursera")
                    .accessibilityIdentifier("csr-item-\(i.id)")
                if i.youtube != nil || (i.page != nil && outline.book != nil) { elsewhere(i) }
            }
            if i.help {
                Menu {
                    Button { ask(m, i, practice: false) } label: { Label("Explain this with the tutor", systemImage: "sparkles") }
                    Button { ask(m, i, practice: true) } label: { Label("Set me practice problems", systemImage: "pencil") }
                } label: { dots }
                .accessibilityLabel("More for \(i.title)")
                .accessibilityIdentifier("csr-item-more-\(i.id)")
            } else {
                Color.clear.frame(width: 40, height: 1)
            }
        }
        .padding(.leading, 6).padding(.trailing, 4)
        .background(i.id == outline.next?.id ? Kit.accentWash : Color.clear)
        .accessibilityElement(children: .contain)
    }

    private func itemTitle(_ i: CourseraItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: Self.icon(i.kind)).font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(width: 18)
            Text(i.title).font(.nx(.callout)).foregroundStyle(i.done == nil ? Kit.ink : Kit.muted).multilineTextAlignment(.leading)
            Spacer(minLength: 6)
            if let n = i.minutes { Text(Coursera.time(n)).font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted) }
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    /// the same lecture on YouTube, and where the textbook covers it
    private func elsewhere(_ i: CourseraItem) -> some View {
        HStack(spacing: 8) {
            if let y = i.youtubeURL {
                Button("YouTube") { youtube(y) }.accessibilityIdentifier("csr-yt-\(i.id)")
            }
            if let p = i.page, let b = outline.book {
                Button("Book p. \(b.printed(p))") { book(b, at: p) }.accessibilityIdentifier("csr-page-\(i.id)")
            }
        }
        .buttonStyle(.bordered).controlSize(.small)
        .padding(.leading, 26).padding(.bottom, 10)
    }

    static func icon(_ k: CourseraItem.Kind) -> String {
        switch k {
        case .video: "play.circle"
        case .reading: "doc.text"
        case .practice: "pencil"
        case .quiz: "questionmark.circle"
        case .discussion: "bubble.left.and.bubble.right"
        case .peer: "person.2"
        case .other: "square"
        }
    }

    // MARK: beside it: cards, the bench, the book, the links

    private var tools: some View {
        VStack(alignment: .leading, spacing: 0) {
            let due = StudyLibrary.shared.due(outline.id)
            if due > 0 {
                Button(action: study) { row("rectangle.on.rectangle", "Cards due", "\(due) to review") }
                    .accessibilityIdentifier("csr-cards")
                line
            }
            if let b = Coursera.bench(outline.set) {
                NavigationLink { CourseBenchView(workstream: workstream, at: b.at, title: b.name) } label: { row("cube", b.name, b.sub) }
                    .accessibilityIdentifier("csr-bench")
                line
            }
            if let b = outline.book {
                Button { book(b, at: nil) } label: { row("book.closed", b.title, b.path == nil ? "the authors’ free PDF, \(b.pages) pages" : "\(b.pages) pages, in Files") }
                    .accessibilityIdentifier("csr-book")
                line
            }
            ForEach(outline.links) { l in
                Button { link(l.url) } label: { row("link", l.title, nil) }
                    .accessibilityIdentifier("csr-link")
                if l != outline.links.last { line }
            }
        }
        .buttonStyle(.plain)
        .kitSurface()
    }

    private var line: some View { Kit.line.frame(height: 1).padding(.leading, 48) }

    private func row(_ icon: String, _ title: String, _ sub: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Kit.muted).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                if let sub { Text(sub).font(.nx(.footnote)).foregroundStyle(Kit.muted).multilineTextAlignment(.leading) }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.nx(.caption)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    // MARK: what a press does

    /// one change at a time for each thing pressed (a second tap while the first is being written would turn it back)
    private func run(_ key: String, _ work: @escaping @MainActor () async -> Void) {
        guard busy.insert(key).inserted else { return }
        Task { @MainActor in
            await work()
            busy.remove(key)
        }
    }

    private func web(_ address: String) {
        guard let u = URL(string: address) else { return }
        BrowserModel.page(browserTab).open(u)
        go(.browser)
    }

    private func youtube(_ address: String) {
        YouTubeModel.shared.start()
        YouTubeModel.shared.go(address)
        go(.youtube)
    }

    private func link(_ address: String) {
        if YouTube.isVideo(address) { youtube(address) } else { web(address) }
    }

    /// The textbook at a page of its PDF (from 1). Not saved yet: the authors' own address, since this app's core can't download
    /// (it has no TLS; the laptop's Get it brings the file here by sync).
    private func book(_ b: CourseraBook, at page: Int?) {
        if let p = b.path { pdf = PdfOpen(path: p, page: page.map { max(0, $0 - 1) }) } else { web(b.url) }
    }

    private func ask(_ m: CourseraModule, _ i: CourseraItem, practice: Bool) {
        guard let words = Coursera.ask(outline, m, i, practice: practice) else { return }
        ClaudeChatSession.open(looking: "\(workstream.name) (\(workstream.folder))", draft: words)
    }
}

/// A course's workbench (Robot, Six Sigma): the laptop's own page (nexus desktop/src/screens/study/coursebench/), built into
/// Resources/Tools/coursebench.html by tools/coursebench/copy.sh and shown as Learn's page is.
struct CourseBenchView: View {
    let workstream: Workstream
    let at: String
    let title: String
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        LearnWebView(workstream: workstream, at: at, folder: store.folder, dark: scheme == .dark, press: LearnPress(), page: "coursebench") { m in
            if let words = m["claude"] as? String {
                // after the web view's tap has finished, as a SwiftUI button's open would be
                Task { @MainActor in ClaudeChatSession.open(looking: "\(title) · \(workstream.name)", draft: words) }
            } else if m["study"] != nil {
                dismiss()
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

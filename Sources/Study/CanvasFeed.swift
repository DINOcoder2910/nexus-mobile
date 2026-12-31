import SwiftUI
import NexusCore

/// Courses › From Canvas, as the laptop's `CanvasFeed.tsx` has it: a university student's assignments as tasks, from Canvas's own
/// calendar link. The link and the checking stay on the computer that keeps it (nexus `canvasfeed.rs`, `study/canvas.yaml`); here he
/// sees how it stands and settles what waits for him. A task moved, removed or added again changes at once; a course picked here
/// gets its tasks when that computer next checks. `canvasStart` never says `here`, so this device never takes over keeping it.
struct CanvasFeedView: View {
    @Environment(NexusStore.self) private var store
    @State private var page: CanvasPage?
    @State private var failed: String?
    @State private var busy = false
    /// subjects picked for new courses, before Use it
    @State private var picked: [String: String] = [:]
    @Environment(\.horizontalSizeClass) private var across
    /// the iPhone's parts, kept as he left them
    private let folds = PhoneFolds("canvas")

    private var phone: Bool { Device.isPhonePage(across) }

    private var by: String { Device.isPhone ? "iphone" : "ipad" }
    private var canWrite: Bool { StudyLibrary.shared.canWrite(store) }

    var body: some View {
        List(plain: phone) {
            if let failed { Section { ProblemNote(what: failed, id: "canvas-failed", action: { Task { await load() } }).padding(.horizontal, phone ? phoneEdge : 0).bareRow() }.flatRow(phone, line: false) }
            if let page {
                if let p = page.problem {
                    Section {
                        ProblemNote(what: "What Nexus knows of your Canvas tasks can't be read, so nothing new is made.",
                                    safe: "Your tasks are as you left them.", details: p, id: "canvas-problem").padding(.horizontal, phone ? phoneEdge : 0).bareRow()
                    }
                    .flatRow(phone, line: false)
                } else if page.on {
                    stands(page)
                } else {
                    Section {
                        EmptyNote(title: "Not set up yet",
                                  detail: "On your laptop, open Courses › From Canvas and paste Canvas's calendar link once. Each assignment becomes a task in its course, and its day follows Canvas.",
                                  icon: "graduationcap")
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("canvas-off")
                            .padding(.horizontal, phone ? phoneEdge : 0).bareRow()
                    }
                    .flatRow(phone, line: false)
                }
            } else if failed == nil {
                Section { LoadingNote(what: "Looking at your Canvas courses") }.flatRow(phone, line: false)
            }
        }
        .flatOnPhone(phone, grouped: true)
        .navigationTitle("From Canvas")
        .phoneName("From Canvas", taken: 24)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        // a task ticked or changed in its panel, or the folder read again after a sync
        .onChange(of: store.snapshot.loadedAt) { _, _ in if !busy { Task { await load() } } }
    }

    // MARK: how it stands

    @ViewBuilder
    private func stands(_ p: CanvasPage) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                (Text(p.total + " ") + Text(p.picks ?? "").fontWeight(.semibold))
                    .font(.nx(.callout)).foregroundStyle(Kit.ink)
                    .accessibilityIdentifier("canvas-lede")
                Text("Your computer \(p.by) keeps these in step. A course you pick here gets its tasks at its next check.")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("canvas-elsewhere")
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .flatRow(phone, line: false, top: 8, bottom: 8)
        if !p.waiting.isEmpty {
            part(p.waiting.count == 1 ? "A new course" : "New courses", "waiting") { ForEach(p.waiting) { c in fresh(c, p) } }
        }
        if !p.open.isEmpty {
            part("Canvas has another day", "open") { ForEach(p.open) { x in moved(x) } }
        }
        if !p.gone.isEmpty {
            part("No longer on Canvas", "gone") {
                ForEach(p.gone) { x in
                    row(x, says: Text(x.due.map { "Due \(Days.pageName($0))" } ?? "")) {
                        act("Remove", "canvas-remove") { settle([x.id], "remove") }
                        quiet("Keep it", "canvas-gone-keep") { settle([x.id], "keep") }
                    }
                }
            }
        }
        if !p.settled.isEmpty {
            part("Courses", "settled", count: p.settled.count) { ForEach(p.settled) { c in course(c, p) } }
        }
        if !p.aside.isEmpty {
            part("Moved on Canvas, left as they are", "aside") { ForEach(p.aside) { x in moved(x) } }
        }
        if !p.deleted.isEmpty {
            part("Removed from your tasks", "deleted") {
                ForEach(p.deleted) { x in
                    row(x, says: Text("Due \(CanvasPage.when(x.due ?? "", x.time))")) {
                        act("Add again", "canvas-again") { settle([x.id], "again") }
                    }
                }
                if p.deleted.count > 1 {
                    Button("Add all again") { settle(p.deleted.map(\.id), "again") }
                        .disabled(busy || !canWrite)
                        .accessibilityIdentifier("canvas-again-all")
                }
            }
        }
    }

    /// a part of the page: a section in its card, on the iPhone a fold of plain rows
    @ViewBuilder
    private func part<Rows: View>(_ title: String, _ id: String, count: Int? = nil, @ViewBuilder rows: () -> Rows) -> some View {
        if phone {
            FoldHead(title, count: count.map(String.init), held: folds(id)).flatRow(true, line: false)
            if folds(id).wrappedValue { Group { rows() }.flatRow(true, top: 6, bottom: 6) }
        } else {
            Section { rows() } header: { SectionTitle(title: title, count: count) }
        }
    }

    /// a course Canvas has and he hasn't placed: pick, then Use it (nothing is written before that press, as on the laptop)
    private func fresh(_ c: CanvasPage.Course, _ p: CanvasPage) -> some View {
        let pick: String? = picked[c.id] ?? c.pick
        return VStack(alignment: .leading, spacing: 10) {
            Text(c.name).font(.nx(.headline)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
            beside {
                picker(c, p, pick) { picked[c.id] = $0 }
                Button(pick == "" ? "Leave it out" : "Use it") { if let pick { choose(c, pick, p) } }
                    .mainButton()
                    .disabled(busy || !canWrite || pick == nil)
                    .accessibilityIdentifier("canvas-course-go")
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private func course(_ c: CanvasPage.Course, _ p: CanvasPage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle().fill(c.subject.map { store.color(workstream: $0) } ?? Kit.muted).frame(width: 9, height: 9).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.subjectName ?? c.name).font(.nx(.body, .medium)).foregroundStyle(c.leave ? Kit.muted : Kit.ink)
                    if c.subjectName != nil { Text(c.name).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                }
                Spacer(minLength: 8)
                if !c.leave { Text(CanvasPage.many(c.tasks, "task")).font(.nx(.callout)).foregroundStyle(Kit.muted) }
            }
            picker(c, p, c.pick) { s in if s != c.pick { choose(c, s, p) } }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
    }

    private func picker(_ c: CanvasPage.Course, _ p: CanvasPage, _ pick: String?, set: @escaping (String) -> Void) -> some View {
        Picker("The subject \(c.name) goes to", selection: Binding<String?>(get: { pick }, set: { if let s = $0 { set(s) } })) {
            if pick == nil { Text("Pick a subject").tag(String?.none) }
            ForEach(p.subjects) { s in Text(s.name).tag(String?.some(s.id)) }
            Text("Leave out").tag(String?.some(""))
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .disabled(busy || !canWrite)
        .accessibilityIdentifier("canvas-pick")
    }

    private func moved(_ x: CanvasPage.Item) -> some View {
        let said = CanvasPage.said(x)
        return row(x, says: Text(said.mine.isEmpty ? "" : said.mine + " ") + Text(said.canvas).fontWeight(.semibold)) {
            act("Take it", "canvas-take") { settle([x.id], "take") }
            quiet("Keep mine", "canvas-keep") { settle([x.id], "keep") }
        }
    }

    private func row<A: View>(_ x: CanvasPage.Item, says: Text, @ViewBuilder _ acts: () -> A) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let t = x.task {
                Button { store.openTaskId = t } label: { title(x) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the task")
                    .accessibilityIdentifier("canvas-item")
            } else {
                title(x)
            }
            ((x.subject.map { Text($0 + " · ") } ?? Text("")) + says)
                .font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            beside { acts() }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private func title(_ x: CanvasPage.Item) -> some View {
        Text(x.title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
    }

    /// side by side, or under each other where large type leaves no room
    private func beside<V: View>(@ViewBuilder _ what: () -> V) -> some View {
        let v = what()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { v }
            VStack(alignment: .leading, spacing: 8) { v }
        }
    }

    private func act(_ words: String, _ id: String, _ run: @escaping () -> Void) -> some View {
        Button(words, action: run).softButton().disabled(busy || !canWrite).accessibilityIdentifier(id)
    }

    private func quiet(_ words: String, _ id: String, _ run: @escaping () -> Void) -> some View {
        Button(words, action: run)
            .buttonStyle(.borderless).font(.nx(.callout)).foregroundStyle(Kit.ink)
            .padding(.horizontal, 6).frame(minHeight: 32)
            .disabled(busy || !canWrite)
            .accessibilityIdentifier(id)
    }

    // MARK: the backend

    private static func words(_ e: Error) -> String {
        let w = (e as? SharedBackend.Failure)?.description ?? e.localizedDescription
        return w.hasPrefix("unknown command") ? "From Canvas needs the laptop's newer core in this app; it comes with the next update." : w
    }

    private func load() async {
        switch await ChemP1.call("canvasTasks", [], folder: store.folder) {
        case .success(let v): page = CanvasPage(v); failed = nil
        case .failure(let e): failed = Self.words(e)
        }
    }

    /// One change; its answer is the page as it is now. False when it didn't happen (its words are on the page).
    private func change(_ cmd: String, _ args: [(String, JSONValue)]) async -> CanvasPage? {
        busy = true
        defer { busy = false }
        switch await ChemP1.call(cmd, args, folder: store.folder) {
        case .success(let v):
            let p = CanvasPage(v)
            page = p; failed = nil
            store.didWrite()
            store.reload()
            return p
        case .failure(let e):
            failed = Self.words(e)
            return nil
        }
    }

    private func settle(_ ids: [String], _ what: String) {
        guard !busy else { return }
        let by = self.by, folder = store.folder
        Task {
            guard let p = await change("canvasSettle", [("ids", .array(ids.map { .string($0) })), ("do", .string(what)), ("by", .string(by))]),
                  let id = p.didId else { return }
            var t = NexusStore.Toast(message: p.didWords ?? "Done")
            t.action = .init(label: "Undo", testId: "canvas-undo") { [store] in
                Task {
                    switch await ChemP1.call("duetUndo", [("id", .string(id)), ("by", .string(by))], folder: folder) {
                    case .success:
                        store.didWrite()
                        store.reload()
                        store.toast = .init(message: "Undone")
                        await load()
                    case .failure(let e): store.toast = .init(message: Self.words(e))
                    }
                }
            }
            store.toast = t
        }
    }

    private func choose(_ c: CanvasPage.Course, _ subject: String, _ p: CanvasPage) {
        guard !busy else { return }
        Task {
            guard await change("canvasStart", [("courses", .object([(c.id, .string(subject))]))]) != nil else { return }
            picked[c.id] = nil
            store.toast = .init(message: subject.isEmpty ? "\(c.name) is left out" : "Your laptop makes the tasks at its next check")
        }
    }
}

/// The way in from Courses: how much waits for him, or quietly where the link is added.
struct CanvasFeedRow: View {
    let page: CanvasPage
    @Environment(\.pushPage) private var pushPage

    var body: some View {
        link {
            Label {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("From Canvas").font(.nx(.body))
                        Text(page.line).font(.nx(.caption)).foregroundStyle(.secondary)
                    }
                    if page.on && page.toDecide > 0 {
                        Spacer(minLength: 8)
                        Text("\(page.toDecide)").font(.nx(.callout, .semibold)).foregroundStyle(Theme.accent).accessibilityHidden(true)
                    }
                }
            } icon: { Image(systemName: "tray.and.arrow.down").foregroundStyle(page.on ? Theme.accent : Kit.muted) }
        }
        .accessibilityIdentifier("courses-canvas")
    }

    /// on the iPad a page of the stack's path, as Courses is (CoursesRow)
    @ViewBuilder
    private func link<L: View>(@ViewBuilder _ label: () -> L) -> some View {
        if pushPage != nil, !Device.isPhone {
            NavigationLink(value: Screen.canvas, label: label)
        } else {
            NavigationLink(destination: { CanvasFeedView() }, label: label)
        }
    }
}

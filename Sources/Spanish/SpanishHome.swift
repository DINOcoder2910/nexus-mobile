import SwiftUI
import NexusCore

/// The Spanish screen (the laptop's Study › Spanish for a workstream whose study.yaml says `language: spanish`). Everything the laptop
/// has is here on both devices; each has its own layout:
/// - iPad: the checker at the top left with History opening under it, the tutor below it; Writing and Skills (the weakest first, all of
///   them a tap away) on the right; SpanishDict opens as a panel on the right; Add a card and the tutor's files sit in the bar.
/// - iPhone: the checker at the top, the tutor's chats under it, then History, Writing and Skills as pages; SpanishDict is a sheet; the
///   less used things (Add a card, SpanishDict, Teach me the imperative, the model, the tutor's files) are in the … menu.
struct SpanishHome: View {
    let workstreamId: String
    var body: some View {
        SpanishHost(workstreamId: workstreamId) { SpanishHomeContent(workstreamId: workstreamId) }
    }
}

enum SpanishRoute: Hashable { case history, chat, writing, skills, oral, listening }

struct SpanishHomeContent: View {
    let workstreamId: String
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.spanish) private var actions
    @State private var route: SpanishRoute?
    @State private var historyOpen = false
    @State private var pageWidth: CGFloat = 0
    @State private var allChats = false
    @State private var addingPrompt = false
    @State private var question = ""
    @State private var draft = ""
    @FocusState private var typing: Bool
    var lib: SpanishLibrary { .shared }
    var wide: Bool { size == .regular }

    var body: some View {
        Group {
            if let w = lib.workstream(workstreamId) {
                if wide { ipad(w) } else { iphone(w) }
            } else {
                notSetUp
            }
        }
        .studyTool("Spanish", id: workstreamId, here: "spanish")
        .toolbar { if lib.workstream(workstreamId) != nil { toolbar } }
        .spanishKeyboardDone()
        .navigationDestination(item: $route) { r in
            switch r {
            case .chat: SpanishChatView(workstreamId: workstreamId)
            case .writing: SpanishHost(workstreamId: workstreamId) { SpanishWritingList(workstreamId: workstreamId) }
            // From History or Skills the chat takes their place (one destination: a second one nested inside it hangs the iPhone)
            case .history: SpanishHistoryList(workstreamId: workstreamId, onMove: moveToChat)
            case .skills: SpanishHost(workstreamId: workstreamId) { SpanishSkillsPage(workstreamId: workstreamId, onPractise: { openChat(first: $0) }) }
            case .oral: OralPage(workstreamId: workstreamId)
            case .listening: ListenPage(workstreamId: workstreamId)
            }
        }
        .sheet(isPresented: $addingPrompt) { SpanishPromptSheet(workstreamId: workstreamId) }
        .alert("Spanish", isPresented: Binding(get: { lib.problem != nil }, set: { if !$0 { lib.problem = nil } })) {
            Button("OK") { lib.problem = nil }
        } message: { Text(lib.problem ?? "") }
        .task(id: store.snapshot.loadedAt) {
            await lib.refreshSoon(store)
            if let w = lib.workstream(workstreamId) ?? store.workstream(workstreamId) { OralLibrary.shared.refreshIfChanged(store, w) }
        }
    }

    // MARK: the two layouts

    /// Two columns when there is room; one when the page is narrow (SpanishDict open beside it, Split View).
    private func ipad(_ w: Workstream) -> some View {
        let twoColumns = pageWidth == 0 || pageWidth >= 880
        let layout = twoColumns ? AnyLayout(HStackLayout(alignment: .top, spacing: 20)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
        return ScrollView {
            layout {
                VStack(alignment: .leading, spacing: 20) {
                    card { checker(w) }
                    card { tutor(w) }
                }
                .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 20) {
                    card { writing }
                    card { skills }
                    card { oral }
                    card { listening }
                }
                .frame(width: twoColumns ? 360 : nil)
                .frame(maxWidth: twoColumns ? nil : .infinity)
            }
            .padding(20)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
        .background(Kit.page)
    }

    private func iphone(_ w: Workstream) -> some View {
        List {
            Section { checker(w) } header: { Text("Check a sentence").textCase(nil) }
            Section { tutorRows } header: { Text("Tutor").textCase(nil) } footer: { Text("Explains in English, checks what you write, remembers what you have done.") }
            Section {
                let d = lib.data(workstreamId)
                go(.history, "History", "clock", d.entries.isEmpty ? "" : "\(d.entries.count)")
                go(.writing, "Writing", "pencil.and.list.clipboard", d.prompts.isEmpty ? "" : "\(d.prompts.count) \(d.prompts.count == 1 ? "prompt" : "prompts")")
                let sh = SpanishCheck.solidShare(d.stats, d.status)
                go(.skills, "Skills", "chart.bar", "\(sh.solid) of \(sh.of) solid")
                let orals = OralLibrary.shared.home(workstreamId).rows.count
                go(.oral, "Oral practice", "mic", orals == 0 ? "" : "\(orals) \(orals == 1 ? "oral" : "orals")")
                go(.listening, "Listening", "headphones", "")
            }
        }
        .listStyle(.insetGrouped)
    }

    private func card<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) { c() }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: 14))
    }

    private func go(_ r: SpanishRoute, _ title: String, _ icon: String, _ note: String) -> some View {
        Button { route = r } label: {
            HStack {
                Label(title, systemImage: icon).foregroundStyle(Color.primary)
                Spacer()
                Text(note).foregroundStyle(.secondary).font(.nx(.callout))
                Image(systemName: "chevron.right").font(.nx(.caption, .semibold)).foregroundStyle(.tertiary)
            }
        }
        .accessibilityIdentifier("spanish-go-\(title)")
    }

    // MARK: the checker

    @ViewBuilder
    private func checker(_ w: Workstream) -> some View {
        let d = lib.data(workstreamId)
        let st = SpanishCheck.streak(d.entries)
        if wide {
            HStack(alignment: .firstTextBaseline) {
                Text("Check a sentence").font(.nx(.title3, .semibold))
                Text(d.entries.isEmpty ? "" : st > 0 ? "\(st) clean \(st == 1 ? "sentence" : "sentences") in a row" : "\(d.entries.count) \(d.entries.count == 1 ? "sentence" : "sentences") checked")
                    .font(.nx(.caption)).foregroundStyle(.secondary)
                Spacer()
                Button { typing = false; withAnimation { historyOpen.toggle() } } label: { Label("History", systemImage: "clock") }
                    .softButton().controlSize(.small)
                    .accessibilityIdentifier("spanish-history-toggle")
            }
        } else if !d.entries.isEmpty {
            Text(st > 0 ? "\(st) clean \(st == 1 ? "sentence" : "sentences") in a row" : "\(d.entries.count) \(d.entries.count == 1 ? "sentence" : "sentences") checked")
                .font(.nx(.caption)).foregroundStyle(.secondary)
        }
        TextField("The question it answers (optional)", text: $question)
            .autocorrectionDisabled()
            .textFieldStyle(.kit)
            .accessibilityIdentifier("spanish-question")
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Write in Spanish", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.sentences)
                .textFieldStyle(.kit)
                .focused($typing)
                .onSubmit(check)
                .accessibilityIdentifier("spanish-sentence")
            Button("Check", action: check)
                .mainButton()
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("spanish-check")
            if !Device.isPhone { ClaudeModeChip(small: true).padding(.bottom, 6) }
        }
        // under the box on the iPhone: beside it the box showed "Write in Spani…"
        if Device.isPhone { ClaudeModeChip(small: true) }
        if let run = lib.current[workstreamId] {
            SpanishResultView(run: run).padding(.top, 4)
        } else {
            Text("Mistakes are underlined in red, accents in amber, what you did well in green. Tap any word for its meaning.")
                .font(.nx(.footnote)).foregroundStyle(.secondary)
        }
        if wide && historyOpen {
            Divider()
            SpanishHistoryList(workstreamId: workstreamId, onMove: moveToChat, inline: true)
        }
    }

    private func check() {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { typing = true; return }
        let run = SpanishCheckRun(text: t, question: question.trimmingCharacters(in: .whitespacesAndNewlines))
        lib.current[workstreamId] = run
        draft = ""
        SpanishKeyboard.hide()
        Task { await run.run(store, wsId: workstreamId) }
    }

    // MARK: the tutor

    @ViewBuilder
    private func tutor(_ w: Workstream) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Tutor").font(.nx(.title3, .semibold))
            Text("explains in English, checks what you write, remembers what you have done").font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            SpanishModelMenu().controlSize(.small)
        }
        tutorRows
        HStack(spacing: 6) {
            Text("What the tutor knows:").font(.nx(.caption)).foregroundStyle(.secondary)
            fileButton("your profile", Spanish.P.profile)
            fileButton("the course", Spanish.P.course)
            fileButton("the skills", Spanish.P.skills)
        }
    }

    @ViewBuilder
    private var tutorRows: some View {
        let d = lib.data(workstreamId)
        let open = lib.chats[workstreamId].flatMap { $0.closed ? nil : $0 }
        let buttons = HStack(spacing: 10) {
            if let o = open {
                Button { route = .chat } label: { Label(o.title == "Tutor chat" ? "Back to the open chat" : "Back to: \(o.title)", systemImage: "arrow.right") }
                    .mainButton()
                    .accessibilityIdentifier("spanish-continue")
            }
            if open == nil {
                Button { openChat() } label: { Label("New chat", systemImage: "plus") }.mainButton().accessibilityIdentifier("spanish-new-chat")
            } else {
                Button { openChat() } label: { Label("New chat", systemImage: "plus") }.softButton().accessibilityIdentifier("spanish-new-chat")
            }
            if wide {
                Button("Teach me the imperative") { openChat(first: Self.imperative) }.buttonStyle(.borderless)
            }
        }
        if wide { buttons } else { buttons.buttonStyle(.borderless) }
        if d.chats.isEmpty {
            Text("No chats yet. Each chat is kept as its own file, with a summary the tutor reads next time.").font(.nx(.footnote)).foregroundStyle(.secondary)
        } else {
            let lim = allChats ? d.chats.count : (wide ? 5 : 3)
            ForEach(d.chats.prefix(lim)) { c in
                Button { openChat(path: c.path) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(c.title).font(.nx(.callout, .medium)).foregroundStyle(Color.primary)
                            Spacer()
                            Text(Days.label(String(c.started.prefix(10)))).font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                        if !c.summary.isEmpty { Text(c.summary).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(2) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, wide ? 4 : 0)
            }
            if d.chats.count > lim {
                Button("Show all \(d.chats.count)") { allChats = true }.font(.nx(.callout)).buttonStyle(.borderless)
            }
        }
    }

    static let imperative = "Teach me the imperative from scratch: the positive commands first, then the negative ones."

    private func fileButton(_ title: String, _ rel: String) -> some View {
        Button(title) { actions.showFile((lib.workstream(workstreamId)?.folder ?? "") + "/" + rel, title.capitalized) }
            .font(.nx(.caption)).buttonStyle(.borderless)
    }

    // MARK: Oral, Writing and Skills (the iPad's right column)

    private var listening: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Listening").font(.nx(.title3, .semibold))
                Spacer()
                Button("Open") { route = .listening }.controlSize(.small).buttonStyle(.bordered).accessibilityIdentifier("spanish-listening")
            }
            Text("Paper 2: a Spanish voice reads three texts, each three times, and you answer. Then the marks and the script.")
                .font(.nx(.callout)).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var oral: some View {
        let h = OralLibrary.shared.home(workstreamId)
        HStack(alignment: .firstTextBaseline) {
            Text("Oral practice").font(.nx(.title3, .semibold))
            Spacer()
            Button("Open") { route = .oral }.controlSize(.small).softButton().accessibilityIdentifier("spanish-oral")
        }
        if let r = h.rows.first {
            Text("Last: \(r.title) · \(r.when)" + (r.total.map { " · \(OralRowView.mark($0))/\(OralRowView.mark(r.max))" } ?? "")).font(.nx(.caption)).foregroundStyle(.secondary)
        }
        Text("Past orals and their marks, Add a recording, the hearing check. Practice orals with the examiner's voice are on the laptop.")
            .font(.nx(.footnote)).foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var writing: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Writing").font(.nx(.title3, .semibold))
            Spacer()
            Button { addingPrompt = true } label: { Label("Add a prompt", systemImage: "plus") }.controlSize(.small).softButton()
        }
        Text("IB Paper 1: 70–150 words · A Language /6 · B Message /6 · C Conceptual understanding /3").font(.nx(.caption)).foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 10) { SpanishPromptRows(workstreamId: workstreamId) }
            .buttonStyle(.plain)
    }

    @ViewBuilder
    private var skills: some View {
        let d = lib.data(workstreamId)
        let sh = SpanishCheck.solidShare(d.stats, d.status)
        HStack(alignment: .firstTextBaseline) {
            Text("Skills").font(.nx(.title3, .semibold))
            Spacer()
            Button("All skills") { route = .skills }.controlSize(.small).accessibilityIdentifier("spanish-all-skills")
        }
        Text("\(sh.solid) of \(sh.of) taught skills solid · \(d.entries.count) \(d.entries.count == 1 ? "sentence" : "sentences") checked").font(.nx(.caption)).foregroundStyle(.secondary)
        let weak = SpanishCheck.weakest(d.stats, 6)
        if weak.isEmpty {
            Text("Check a few sentences and the skills that need practice show here.").font(.nx(.footnote)).foregroundStyle(.secondary)
        }
        ForEach(weak, id: \.id) { s in
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(Spanish.skillName(s.id)).font(.nx(.callout))
                    Text("\(s.stat.accuracy)% · \(SpanishCheck.statWords[s.stat.status] ?? s.stat.status)").font(.nx(.caption)).foregroundStyle(.secondary)
                }
                Spacer()
                Button(d.status[s.id] == "reteach" ? "Teach me" : "Practise") {
                    let name = Spanish.skillName(s.id).lowercased()
                    openChat(first: d.status[s.id] == "reteach" ? "Teach me \(name) (\(s.id)) from scratch." : "Let's practise \(name) (\(s.id)).")
                }
                .controlSize(.small).softButton()
                .disabled(d.status[s.id] == "not-yet")
            }
        }
    }

    // MARK: the bar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if wide {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { actions.addCard(SpanishCards.Draft(deck: lib.defaultDeck(workstreamId))) } label: { Label("Add a card", systemImage: "rectangle.stack.badge.plus") }
                    .accessibilityIdentifier("spanish-add-card")
                Button { actions.dict("") } label: { Label("SpanishDict", systemImage: "book") }
                    .accessibilityIdentifier("spanish-dict")
            }
        } else {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { actions.addCard(SpanishCards.Draft(deck: lib.defaultDeck(workstreamId))) } label: { Label("Add a card", systemImage: "rectangle.stack.badge.plus") }
                    Button { actions.dict("") } label: { Label("SpanishDict", systemImage: "book") }
                    Button { openChat(first: Self.imperative) } label: { Label("Teach me the imperative", systemImage: "graduationcap") }
                    Button { addingPrompt = true } label: { Label("Add a writing prompt", systemImage: "plus") }
                    Picker(selection: Binding(get: { SpanishModel.current }, set: { SpanishModel.current = $0 })) {
                        ForEach(SpanishModel.all, id: \.id) { m in Text(m.label).tag(m.id) }
                    } label: { Label("Tutor model", systemImage: "cpu") }
                    .pickerStyle(.menu)
                    Section("What the tutor knows") {
                        Button("Your profile") { actions.showFile(folder + "/" + Spanish.P.profile, "Your profile") }
                        Button("The course") { actions.showFile(folder + "/" + Spanish.P.course, "The course") }
                        Button("The skills") { actions.showFile(folder + "/" + Spanish.P.skills, "The skills") }
                    }
                } label: { Label("More", systemImage: "ellipsis.circle") }
                .accessibilityIdentifier("spanish-more")
            }
        }
    }

    private var folder: String { lib.workstream(workstreamId)?.folder ?? "" }

    // MARK: opening a chat

    private func openChat(path: String? = nil, first: String = "") {
        if prepareChat(path: path, first: first) { route = .chat }
    }

    /// Opens (or starts) the chat and sends the first message; the caller shows the chat page.
    @discardableResult
    private func prepareChat(path: String? = nil, first: String = "") -> Bool {
        if let path {
            guard let f = lib.readChat(store, path) else { store.toast = .init(message: "That chat file is gone."); return false }
            if lib.chats[workstreamId]?.path != path || lib.chats[workstreamId]?.closed == true { lib.chats[workstreamId] = SpanishChat(wsId: workstreamId, file: f) }
        } else {
            if let old = lib.chats[workstreamId], !old.closed, old.hasTutor { store.toast = .init(message: "The chat you had open is saved; End chat there to update your memory.") }
            lib.chats[workstreamId] = SpanishChat(wsId: workstreamId, model: SpanishModel.current)
        }
        if !first.isEmpty { lib.chats[workstreamId]?.send(store, first) }
        return true
    }

    private func moveToChat(_ entries: [SpanishCheck.Entry]) {
        guard !entries.isEmpty else { return }
        historyOpen = false
        openChat(first: SpanishCheck.moveToChatText(entries))
    }

    // MARK: not a Spanish workstream (yet)

    @ViewBuilder
    private var notSetUp: some View {
        if let w = store.workstream(workstreamId) {
            VStack(spacing: 16) {
                // it sets itself up (the checker's log, the tutor's memory, the course, the decks), only where no file is
                EmptyNote(title: lib.canWrite(store) ? "Setting up Spanish study in \(w.name)…" : "\(w.name) has no Spanish study yet",
                          detail: lib.canWrite(store) ? nil : "It sets itself up once the data folder can be written to.", icon: "character.bubble")
            }
            .task(id: w.id) { if lib.canWrite(store) { lib.setUp(store, w) } }
        } else {
            EmptyNote(title: "This workstream is gone", icon: "questionmark.folder")
        }
    }
}

/// All the skills, on their own page (both devices).
struct SpanishSkillsPage: View {
    let workstreamId: String
    var onPractise: (String) -> Void
    @Environment(NexusStore.self) private var store
    @State private var lesson: String?
    var body: some View {
        let d = SpanishLibrary.shared.data(workstreamId)
        let sh = SpanishCheck.solidShare(d.stats, d.status)
        List {
            Section {
                Text("\(sh.solid) of \(sh.of) taught skills solid · \(d.entries.count) \(d.entries.count == 1 ? "sentence" : "sentences") checked. Tap a skill's status to change what has been taught.")
                    .font(.nx(.footnote)).foregroundStyle(.secondary)
            }
            SpanishSkillsList(workstreamId: workstreamId, onPractise: onPractise, onLesson: { lesson = $0 })
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Skills")
        .navigationDestination(item: $lesson) { id in
            if let w = store.workstream(workstreamId) { LearnView(workstream: w, at: id) }
        }
    }
}

/// The workstream page's Spanish row (or nothing, for a workstream without Spanish study).
struct SpanishWorkstreamSection: View {
    let workstreamId: String?
    var body: some View {
        if let id = workstreamId, SpanishLibrary.shared.workstream(id) != nil {
            Section {
                NavigationLink { SpanishHome(workstreamId: id) } label: {
                    Label("Spanish: check, tutor, writing, skills", systemImage: "character.bubble")
                }
                .accessibilityIdentifier("workstream-spanish")
            }
        }
    }
}

/// A workstream whose name or folder says Spanish (as the laptop's) sets up its own Spanish study the first time its page opens:
/// only the files that aren't there are written (SpanishLibrary.setUp), so nothing he changed is replaced. (Was a "Set up Spanish
/// study" item in the … menu, 2026-12-05: he asked why he had to press it for each subject; the laptop's autoSetup.ts does the same.)
struct SpanishAutoSetup: ViewModifier {
    let workstreamId: String?
    @Environment(NexusStore.self) private var store
    func body(content: Content) -> some View {
        content.task(id: workstreamId) {
            guard let id = workstreamId, SpanishLibrary.shared.workstream(id) == nil, let w = store.workstream(id),
                  Spanish.offersSetup(name: w.name, folder: w.folder), SpanishLibrary.shared.canWrite(store) else { return }
            if SpanishLibrary.shared.setUp(store, w) > 0 { store.toast = .init(message: "Spanish study is ready in \(w.name).") }
        }
    }
}

extension View {
    func spanishAutoSetup(_ workstreamId: String?) -> some View { modifier(SpanishAutoSetup(workstreamId: workstreamId)) }
}

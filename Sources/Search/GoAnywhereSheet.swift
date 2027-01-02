import SwiftUI
import NexusCore

/// The one box: the laptop's Ctrl K on the iPad (⌘K, or the sidebar's magnifier) and the iPhone (Go anywhere on the Subjects tab).
/// One field goes anywhere: every place, subject (and its tabs), school, notebook and board, open tasks, a typed day (opens the
/// Calendar on it), the guide's paragraphs, and two verbs at the foot: Capture "…" (a task or an idea, filed by its words) and Ask
/// Claude "…". A leading + only captures, a leading ? only asks. Ranking and verbs are the laptop's (NexusCore GoAnywhere).
/// With a keyboard: ↑ ↓ move, ↩ opens, esc closes.
/// A feature's name typed whole (capture, tasks, today, timer, ideas, settings: NexusCore GoAnywhere.Feature) lights up with Tab: Tab (or a tap
/// on its row) goes into it, and the box does it right there, the laptop's Alt+Space launcher way (add the task as the capture box
/// reads it, tick today's tasks off, start or stop a timer, add an idea). Backspace on an empty field, or esc, comes back out.
/// In Capture and Tasks the line's dates, times and lengths are lit under the field as it is typed (the capture box's reading), and
/// "claude" then Tab (or its chip) adds a Claude chip: its words go to Claude with the task the line makes. Without the chip nothing
/// here uses Claude (his Dec 15 ask, as the laptop's Alt+Space).
struct GoAnywhereSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// Settings › Look › Glass: the sheet is see-through glass, or solid paper
    @AppStorage(Glass.key) private var glass = true
    /// Where a place opens: the window's screen (the iPhone pushes it on its tab).
    let go: (Screen) -> Void
    /// A command of the app's (App.runShortcut: the keyboard's commands and the box's own, such as Shut down the day).
    var run: (String) -> Void = { _ in }

    @State private var query = ""
    @State private var hi = 0
    /// The feature the box is inside (a name and Tab): it does the thing right here.
    @State private var feature: GoAnywhere.Feature?
    /// What was just done inside a feature (today's ticks stay in the box, one after another).
    @State private var did: String?
    /// Every notebook and board, read once as the box opens (off the main thread).
    @State private var boards: [NotebookFind.Entry] = []
    /// The ideas (nexus-ideas.yaml), read once as the box opens.
    @State private var ideas: [Idea] = []
    /// Every other file by name (PDFs, documents, pictures…), read once as the box opens.
    @State private var files: [String] = []
    /// The recordings, read as the box opens.
    @State private var recs: [Recordings.Entry] = []
    /// Earlier Claude chats, read as the box opens: the laptop's (claude/chats in the data folder) with their words, and this
    /// device's own earlier conversations.
    @State private var laptopChats: [LaptopChats.Found] = []
    @State private var earlier: [ClaudeArchive.File] = []
    /// Gmail's own search for the words (through the hub, a moment after typing stops), while Mail is connected.
    @State private var mailFound: [MailBox.Row] = []
    /// What holds the words inside it (notes, boards' writing, what was said in recordings, ideas, task notes): the laptop's
    /// `search`, run by the shared backend, a moment after typing stops.
    @State private var inside: [Inside] = []
    /// the flashcards, Learn lessons and question bank questions that say the words (the laptop's Lens: backend `lens`), for `insideFor`
    @State private var lens = LensAnswer()
    @State private var insideFor = ""
    /// what is linked to the hub the words name, in the time range they name (the laptop's Ctrl K "Linked to …", Dec 14)
    @State private var linked: Linked?
    @State private var linkedFor = ""
    @State private var mailFor = ""
    /// Capture's place prefix ("columbia P1 idea …"): the laptop's `captureAim`, read by the shared backend for the line in the box
    @State private var aim: AimRead?
    @State private var aimFor = ""
    /// the line as money spent ("lunch 1200 yen"), and the line it was read from
    @State private var spend: Spending.Reading?
    @State private var spendFor = ""
    @FocusState private var focused: Bool
    /// the Claude chip in Capture and Tasks (nil: none): what Claude should do with what the line makes
    @State private var claudeAsk: String?
    @FocusState private var askFocused: Bool
    /// the line goes on after the chip (his Dec 16 picture, "write stuff before and after"): its words are the line's too
    @State private var claudeAfter = ""
    @FocusState private var afterFocused: Bool
    /// the whole line: before the chip, then after it
    private var line: String { claudeAsk != nil && !claudeAfter.isEmpty ? query + " " + claudeAfter : query }
    /// What was opened from here lately, newest first ("id|id"): shown before anything is typed.
    @AppStorage("goAnywhereRecent") private var recentRaw = ""
    /// the types switched off in Show (NexusCore SearchTypes, the laptop's Ctrl K Show strip), kept on this device
    @AppStorage("goAnywhereOff") private var offRaw = ""
    @State private var showTypes = false
    /// the small tools ("upper hello", "qr …", "speed test"; GoTools)
    @State private var tools = GoTools()

    enum Act {
        case screen(Screen)
        case subjectTab(String, SubjectPage.Tab)
        case board(String)
        case task(String)
        case capture(String)
        case ask(String)
        case day(String)
        case boardSearch(String)
        case newTask
        case file(String)
        case recording(String, Double?)
        case idea(String)
        case mail(String)
        case mailSearch(String)
        case sayIt
        case command(String)
        case photo
        /// an earlier conversation on this device (taken back up) or a laptop Claude chat (read)
        case earlierChat(UUID)
        case laptopChat(String)
        /// a feature, done right here (a name and Tab)
        case enterFeature(GoAnywhere.Feature)
        case addTask(String)
        case addIdea(String)
        /// the Claude chip's words with no line: to Claude alone
        case claudeDo(String)
        /// keep the line in the Brain at the place its first words name (the laptop's `captureAimFile`)
        case fileAim(String)
        /// "lunch 1200 yen": logged in Money › Spending (SpendIn)
        case logSpend(String)
        case tick(String)
        case startTimer(String, Int?, String?)
        case startTaskTimer(String, Int?)
        case stopTimer
        /// Settings, its find field showing these words (settings + Tab)
        case settingsFind(String)
        /// a small tool's answer: copied, and the box closes (the laptop's Enter)
        case copyText(String)
        case tool(GoTools.Do)
    }

    struct Item: Identifiable {
        let id: String
        let title: String
        var sub: String? = nil
        var icon: String? = nil
        var dot: Color? = nil
        var key: String? = nil
        var head: String? = nil
        let act: Act
        /// other words the box finds it by, not shown ("ship queue" for Roadmap)
        var also: String? = nil
        /// a picture found by what is in it: its data-folder path, shown small in place of the icon
        var pic: String? = nil
    }

    var body: some View {
        let shown: [Item] = items
        VStack(spacing: 0) {
            field(shown)
            if let l = litLine { l }
            if showTypes { typeStrip }
            Divider()
            HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { k, it in
                            if let head = it.head {
                                Text(head)
                                    .font(.nx(.caption)).fontWeight(.semibold)
                                    .foregroundStyle(Kit.muted)
                                    .padding(.horizontal, 14)
                                    .padding(.top, k == 0 ? 4 : 12)
                                    .padding(.bottom, 2)
                            }
                            if case .tool(.paste) = it.act {
                                GoPasteRow(item: it, lit: k == hi, tools: tools).id(it.id)
                            } else {
                                row(it, lit: k == hi).id(it.id)
                            }
                            // the iPhone: the code, a long answer or the test's numbers under the tool's rows
                            if Device.isPhone, k == lastAnswer(shown), let t = toolNow {
                                GoToolSide(tools: tools, tool: t.tool, rest: t.rest, item: hi <= k ? shown[hi] : shown[0])
                            }
                        }
                    }
                    .padding(8)
                }
                .scrollDismissesKeyboard(.never)
                .accessibilityIdentifier("go-list")
                .onChange(of: hi) { _, now in
                    if now < shown.count { proxy.scrollTo(shown[now].id) }
                }
            }
            // the iPad: the row the arrows are on, read beside the list (GoPreview; the laptop's Search side column, Dec 16 2026)
            if !Device.isPhone {
                Divider()
                if let t = toolNow, hi < shown.count, GoTools.isAnswer(shown[hi]) {
                    GoToolSide(tools: tools, tool: t.tool, rest: t.rest, item: shown[hi])
                        .frame(width: 340)
                } else {
                    GoPreview(item: hi < shown.count ? shown[hi] : nil, query: query, open: { run($0) })
                        .frame(width: 340)
                }
            }
            }
            if !Device.isPhone { footer }
        }
        .background(glass ? Color.clear : Kit.paper)
        // a task ticked, planned or deleted from its row's menu: the Undo shows here, not behind the box
        .modifier(SheetUndoBar())
        .presentationBackground(glass ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Kit.paper))
        .presentationDetents([.large])
        .goWideOnPad()
        .presentationDragIndicator(Device.isPhone ? .visible : .hidden)
        .onAppear {
            focused = true
            // "Look up in Nexus" on chosen words opens the box on them
            if let t = store.goAnywhereText { query = t; store.goAnywhereText = nil }
        }
        .task {
            let root = store.folder
            let entries: [NotebookFind.Entry] = await Task.detached(priority: .userInitiated) { NotebookScan.read(root).findEntries }.value
            boards = entries
            let file = root.appendingPathComponent(Ideas.file)
            let parsed: Ideas.Parsed = await Task.detached(priority: .userInitiated) { Ideas.parse(try? FolderAccess.read(file)) }.value
            ideas = parsed.items.filter { $0.sameAs == nil }
            recs = Recordings.list(root)
            let names: [String] = await Task.detached(priority: .utility) { GoAnywhereSheet.files(root) }.value
            files = names
            earlier = ClaudeArchive.list(key: "main")
            let chats: [LaptopChats.Found] = await Task.detached(priority: .utility) { LaptopChats.withWords(root, kind: "main") }.value
            laptopChats = chats
            // his own tools, by name
            await MyTools.shared.load(store)
            await TripsModel.shared.load(store)
            // each class's Learn lessons (the laptop's Ctrl K has them: entry.ts learnPlaces)
            let version = "\(store.snapshot.loadedAt.timeIntervalSince1970)"
            for w in store.snapshot.workstreams.values where !w.finished && StudyLibrary.shared.study(w.id) != nil {
                await LearnMap.shared.load(w, version: version, folder: root)
            }
        }
        .task(id: query) { await searchMail() }
        .task(id: "in:" + query) { await searchInside() }
        .task(id: "aim:" + query) { await readAim() }
        .task(id: "spend:" + query) { await readSpend() }
        .task(id: "lk:" + query) { await searchLinked() }
        .onChange(of: query) { _, now in hi = 0; tools.typed(feature == nil ? now : "") }
        .onDisappear { tools.left() }
    }

    /// the small tool the line starts with, and the words after it
    private var toolNow: (tool: SmallTools.Tool, rest: String)? { feature == nil ? SmallTools.toolOf(query) : nil }

    private func lastAnswer(_ shown: [Item]) -> Int? { shown.lastIndex(where: GoTools.isAnswer) }

    // MARK: the field

    private func field(_ shown: [Item]) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.nx(.title3)).foregroundStyle(Kit.muted)
            if let f = feature {
                Button { leaveFeature() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: f.icon).font(.nx(.caption))
                        Text(f.name).font(.nx(.subheadline)).fontWeight(.semibold)
                    }
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Kit.accentWash, in: Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .layoutPriority(1)
                .accessibilityLabel("Leave \(f.name)")
                .accessibilityIdentifier("go-feature")
            }
            TextField(feature?.hint ?? "Go anywhere, capture, or ask Claude", text: $query)
                .font(.nx(.title3))
                // (beside the Claude field: the line keeps room for its words, the two fields share the rest)
                .frame(minWidth: claudeAsk != nil ? 120 : nil)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($focused)
                .onSubmit { if hi < shown.count { run(shown[hi]) } }
                .onKeyPress(keys: [.upArrow, .downArrow], phases: .down) { press in
                    if press.key == .downArrow { hi = min(hi + 1, max(0, shown.count - 1)) } else { hi = max(0, hi - 1) }
                    return .handled
                }
                .onKeyPress(.escape) {
                    if feature != nil && !query.isEmpty { query = "" } else if feature != nil { leaveFeature() } else { dismiss() }
                    return .handled
                }
                // a feature's name, then Tab: into it; "claude" at the end of a Capture or Tasks line, then Tab: the Claude chip
                .onKeyPress(.tab) {
                    if claudeTab { openAsk(); return .handled }
                    if claudeAsk != nil { askFocused = true; return .handled }
                    guard feature == nil, let f = GoAnywhere.feature(query) else { return .ignored }
                    enter(f)
                    return .handled
                }
                .onKeyPress(.delete) {
                    guard feature != nil, query.isEmpty else { return .ignored }
                    if claudeAsk != nil { dropAsk() } else { leaveFeature() }
                    return .handled
                }
                .accessibilityIdentifier("go-field")
            if claudeAsk != nil {
                // the chip in the line, its words typed inside it (a tap on its name takes it off)
                HStack(spacing: 6) {
                    Button { dropAsk(); focused = true } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "sparkles").font(.nx(.caption))
                            Text("Claude").font(.nx(.subheadline)).fontWeight(.semibold)
                        }
                        .foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .accessibilityLabel("Remove Claude")
                    .accessibilityIdentifier("go-claude-chip")
                    TextField("What Claude should do", text: Binding(get: { claudeAsk ?? "" }, set: { if claudeAsk != nil { claudeAsk = $0 } }))
                        .font(.nx(.body))
                        .frame(minWidth: 110)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .focused($askFocused)
                        .onSubmit { if hi < shown.count { run(shown[hi]) } }
                        .onKeyPress(.delete) {
                            guard (claudeAsk ?? "").isEmpty else { return .ignored }
                            dropAsk(); focused = true
                            return .handled
                        }
                        .onKeyPress(.tab) { afterFocused = true; return .handled }
                        .accessibilityIdentifier("go-claude-field")
                }
                .padding(.leading, 10).padding(.trailing, 12).padding(.vertical, 5)
                .background(Kit.accentWash, in: Capsule())
                .layoutPriority(1)
                // the line goes on after the chip
                TextField("", text: $claudeAfter)
                    .font(.nx(.title3))
                    .frame(minWidth: 80)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .focused($afterFocused)
                    .onSubmit { if hi < shown.count { run(shown[hi]) } }
                    .onKeyPress(.delete) {
                        guard claudeAfter.isEmpty else { return .ignored }
                        askFocused = true
                        return .handled
                    }
                    .onKeyPress(.tab) { focused = true; return .handled }
                    .accessibilityIdentifier("go-claude-after")
            }
            if claudeTab {
                Button(action: openAsk) {
                    HStack(spacing: 5) {
                        if !Device.isPhone {
                            Text("Tab").font(.nx(.caption)).fontWeight(.semibold)
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Theme.accent, in: Capsule())
                        }
                        Image(systemName: "sparkles").font(.nx(.caption))
                        Text("Claude").font(.nx(.subheadline)).fontWeight(.semibold)
                    }
                    .foregroundStyle(Theme.accent)
                    .padding(.leading, 4).padding(.trailing, 10).padding(.vertical, 4)
                    .background(Kit.accentWash, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Claude does more with it")
                .accessibilityIdentifier("go-claude-tab")
            }
            // the feature a typed name would Tab into, lit at the end of the field
            if feature == nil, !Device.isPhone, let f = GoAnywhere.feature(query) {
                HStack(spacing: 5) {
                    Text("Tab").font(.nx(.caption)).fontWeight(.semibold)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Theme.accent, in: Capsule())
                    Image(systemName: f.icon).font(.nx(.caption))
                    Text(f.name).font(.nx(.subheadline)).fontWeight(.semibold)
                }
                .foregroundStyle(Theme.accent)
                .padding(.leading, 4).padding(.trailing, 10).padding(.vertical, 4)
                .background(Kit.accentWash, in: Capsule())
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("go-tabto")
            }
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Kit.muted) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Clear")
            }
            // Show: which types of result the box lists (Dec 11, as the laptop's Ctrl K)
            Button { withAnimation(.easeOut(duration: 0.15)) { showTypes.toggle() } } label: {
                // (the iPhone's narrow box: the icon alone, its words read aloud)
                if Device.isPhone {
                    Image(systemName: "slider.horizontal.3").font(.nx(.title3))
                        .foregroundStyle(showTypes || !offRaw.isEmpty ? Theme.accent : Kit.muted)
                } else {
                    Label(SearchTypes.buttonTitle(offRaw), systemImage: "slider.horizontal.3")
                        .font(.nx(.caption))
                        .foregroundStyle(showTypes ? Kit.ink : Kit.muted)
                }
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(SearchTypes.buttonTitle(offRaw))
            .accessibilityIdentifier("go-types")
            // Say it, straight from the box
            Button {
                dismiss()
                afterClose { store.sayIt = true }
            } label: { Image(systemName: "mic").font(.nx(.title3)).foregroundStyle(Kit.muted) }
            .buttonStyle(.borderless)
            .accessibilityLabel("Say it")
            .accessibilityIdentifier("go-mic")
            if Device.isPhone {
                Button("Cancel") { dismiss() }.font(.nx(.body))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    /// the Show strip: each type of result a switch, lit while on; All on when any is off (kept in goAnywhereOff)
    private var typeStrip: some View {
        let off = SearchTypes.off(offRaw)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(SearchTypes.all, id: \.id) { k in
                    let on = !off.contains(k.id)
                    Button { offRaw = SearchTypes.toggled(offRaw, k.id); hi = 0 } label: {
                        HStack(spacing: 4) {
                            Image(systemName: on ? "checkmark" : k.icon).font(.system(size: 10, weight: .semibold))
                            Text(k.label).font(.nx(.caption))
                        }
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .foregroundStyle(on ? Theme.accent : Kit.faint)
                        .background(on ? Kit.accentWash : Color.clear, in: Capsule())
                        .overlay(Capsule().strokeBorder(on ? Color.clear : Kit.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("go-type-" + k.id)
                    .accessibilityValue(on ? "on" : "off")
                }
                if !off.isEmpty {
                    Button("All on") { offRaw = ""; hi = 0 }
                        .font(.nx(.caption)).foregroundStyle(Theme.accent)
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("go-types-all")
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 10)
    }

    private var footer: some View {
        HStack(spacing: 14) {
            hint("↑↓", "move")
            hint("↩", "open")
            hint("+", "capture")
            hint("?", "ask Claude")
            hint("tab", feature == nil ? "do it here" : "")
            Spacer()
            hint("esc", "close")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Kit.hover)
    }

    private func hint(_ key: String, _ what: String) -> some View {
        HStack(spacing: 4) {
            Text(key).font(.nx(.caption)).monospaced()
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(Kit.paper, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            Text(what).font(.nx(.caption)).foregroundStyle(Kit.muted)
        }
    }

    // MARK: a row

    private func row(_ it: Item, lit: Bool) -> some View {
        Button { run(it) } label: {
            HStack(spacing: 12) {
                Group {
                    if let dot = it.dot {
                        Circle().fill(dot).frame(width: 10, height: 10)
                    } else if let pic = it.pic {
                        FoundPicture(path: pic, root: store.folder)
                    } else {
                        Image(systemName: it.icon ?? "circle").font(.nx(.body)).foregroundStyle(lit ? Kit.ink : Kit.muted)
                    }
                }
                .frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(it.title).font(.nx(.body)).foregroundStyle(Kit.ink).lineLimit(2)
                    if let sub = it.sub, !sub.isEmpty {
                        Text(sub).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if let key = it.key, !Device.isPhone {
                    Text(key).font(.nx(.caption)).foregroundStyle(Kit.muted).monospaced()
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(lit ? Kit.accentWash : Color.clear, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { menu(it) }
        .accessibilityIdentifier(testId(it))
    }

    /// A result's hold menu: Open, with a task's or a file's own actions. What does something in place (an answer, a command, a new
    /// task) has none.
    @ViewBuilder
    private func menu(_ it: Item) -> some View {
        let open = Button { run(it) } label: { Label("Open", systemImage: "arrow.up.right.square") }
        switch it.act {
        case .task(let id), .tick(let id):
            if let t = store.task(id) { TaskMenu(task: t, leaving: { leave($0) }) }
        case .file(let path):
            open
            FileItems(url: store.folder.appendingPathComponent(path), rel: path, leaving: { leave($0) })
        case .screen, .subjectTab, .board, .day, .recording, .idea, .mail, .earlierChat, .laptopChat:
            open
        default:
            EmptyView()
        }
    }

    /// Closes the box, then does what opens a page or a sheet of its own.
    private func leave(_ f: @escaping @MainActor () -> Void) {
        dismiss()
        afterClose(f)
    }

    private func testId(_ it: Item) -> String {
        if it.id.hasPrefix("lk:") { return "go-linked" }
        switch it.act {
        case .day: return "go-day"
        case .capture: return "go-capture"
        case .ask: return "go-ask"
        case .board: return "go-board"
        case .task: return "go-task"
        case .boardSearch: return "go-search-boards"
        case .newTask: return "go-new-task"
        case .file: return "go-file"
        case .recording: return "go-recording"
        case .idea: return "go-idea"
        case .mail: return "go-mail"
        case .mailSearch: return "go-mail-search"
        case .sayIt: return "go-say-it"
        case .command(let id): return "go-cmd-" + id.replacingOccurrences(of: "app.", with: "")
        case .photo: return "go-photo"
        case .earlierChat, .laptopChat: return "go-claude-chat"
        case .enterFeature(let f): return "go-tab-" + f.rawValue
        case .addTask: return "go-fx-task"
        case .addIdea: return "go-fx-idea"
        case .claudeDo: return "go-fx-claude"
        case .fileAim: return "go-fx-aim"
        case .logSpend: return "go-log-spend"
        case .tick: return "go-fx-tick"
        case .startTimer, .startTaskTimer: return "go-fx-start"
        case .stopTimer: return "go-fx-stop"
        case .settingsFind: return "go-fx-setting"
        case .copyText, .tool: return "go-" + it.id.replacingOccurrences(of: "c:", with: "").replacingOccurrences(of: ":", with: "-")
        case .screen(let s):
            if case .guide = s, it.id.hasPrefix("g:") { return "go-guide" }
            if it.id.hasPrefix("fe:") { return "go-named-feature" }   // (go-feature is the one the box is inside of)
            if it.id.hasPrefix("qb:") { return "go-question" }
            return "go-" + it.id.replacingOccurrences(of: ":", with: "-")
        case .subjectTab: return "go-" + it.id.replacingOccurrences(of: ":", with: "-")
        }
    }

    // MARK: what it lists

    /// The places, subjects and schools, their tabs and the commands, before ranking.
    private var everything: [Item] {
        var out: [Item] = Self.places(store)
        out.append(contentsOf: Self.subjects(store))
        let newTask = Item(id: "c:new-task", title: "Capture", sub: "a task, an idea, a photo; Claude sorts it", icon: "plus.bubble",
                           key: Self.keyText("app.newTask"), act: .newTask)
        out.append(newTask)
        if store.snapshot.isDataFolder {
            out.append(Item(id: "c:say-it", title: "Say it", sub: "talk a few things at once; Claude files the tasks and ideas", icon: "mic", act: .sayIt))
            out.append(Item(id: "c:live", title: LiveSession.shared.on ? "Stop Nexus Live" : "Nexus Live", sub: "talk while you work: it opens places as you say them, Claude does the rest", icon: "waveform",
                            key: Self.keyText("app.live"), act: .command("app.live"), also: "voice talk speak microphone hands free"))
            out.append(Item(id: "c:photo", title: "Capture a photo", sub: "the Capture box on the camera", icon: "camera", act: .photo))
        }
        out.append(contentsOf: commands)
        out.append(contentsOf: GoTools.names)
        return out
    }

    /// The laptop's commands that mean something here (its commands.ts names), and the keyboard's, with their keys.
    private var commands: [Item] {
        func cmd(_ id: String, _ title: String, _ icon: String, sub: String? = nil) -> Item {
            Item(id: "c:" + id, title: title, sub: sub, icon: icon, key: Self.keyText(id), act: .command(id))
        }
        let writable = store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil
        var out: [Item] = []
        if writable {
            out.append(cmd("app.shutdown", "Shut down the day", "moon.stars", sub: "what got done, what's left, tomorrow"))
            out.append(cmd("app.newNotebook", "New notebook", "book.closed"))
        }
        if store.snapshot.isDataFolder { out.append(cmd("app.weekFilm", "Your week as a film", "film", sub: "a week, a month or the year, with music, and a video to save")) }
        out.append(cmd("app.nexusPdf", "Open Nexus PDF", "doc.richtext", sub: "read, mark up, sign and arrange any PDF"))
        out.append(cmd("app.search", "Search tasks", "magnifyingglass"))
        if store.toast?.change != nil { out.append(cmd("app.undo", "Undo the last change", "arrow.uturn.backward", sub: store.toast?.message)) }
        if !TimeTracker.shared.running.isEmpty { out.append(cmd("app.stopTimer", "Stop the timer", "stop.circle")) }
        out.append(Item(id: "c:goals", title: "Weekly goals", sub: "time a week for each course, in Time", icon: "target", act: .screen(.time)))
        out.append(cmd("app.editSidebar", "Edit sidebar", "slider.horizontal.3", sub: "what shows, in what order, pins"))
        if !Device.isPhone { out.append(cmd("app.sidebar", "Show or hide the sidebar", "sidebar.left")) }
        out.append(cmd("app.reload", "Read the data folder again", "arrow.clockwise"))
        out.append(Item(id: "c:keys", title: "Keyboard shortcuts", sub: "Settings › Shortcuts", icon: "keyboard", act: .screen(.settings)))
        return out
    }

    /// (Nexus Live opens a place by its name from these too: LiveSession)
    static func places(_ store: NexusStore) -> [Item] {
        let s = store.snapshot
        var out: [Item] = []
        func place(_ id: String, _ title: String, _ icon: String, _ screen: Screen, key: String? = nil, sub: String? = nil, also: String? = nil) {
            out.append(Item(id: "p:" + id, title: title, sub: sub, icon: icon, key: key.flatMap { keyText($0) }, act: .screen(screen), also: also))
        }
        place("home", "Home", "house", .home)
        place("today", "Today", "sun.max", .today, key: "app.today")
        if s.isDataFolder { place("daypage", "Today’s page", "square.and.pencil", .dayPage(store.today), sub: "a page to write on, one for each day", also: "today's page day page journal diary") }
        place("planner", "Planner", "rectangle.split.3x1", .planner, key: "app.planner")
        place("tasks", "Tasks", "checklist", .tasks, key: "app.tasks")
        place("calendar", "Calendar", "calendar", .calendar)
        if s.isDataFolder && s.workstreams.values.contains(where: { $0.kind == "school" }) {
            place("applications", "Applications", "graduationcap", .applications, sub: "schools, essays, deadlines")
        }
        if StudyLibrary.shared.hasStudy { place("study", "Study", "rectangle.on.rectangle.angled", .study) }
        if s.isDataFolder { place("exams", "Exams", "calendar.badge.clock", .exams, sub: "each subject's paper, day and time") }
        place("courses", "Courses", "graduationcap", .courses, sub: "beyond IB: university and engineering courses")
        if s.isDataFolder { place("syllabus", "From a syllabus", "doc.badge.plus", .syllabus, sub: "make a university course from its syllabus") }
        if s.isDataFolder {
            place("inbox", "Inbox", "tray", .inbox, key: "app.inbox")
            place("someday", "Someday", "moon.zzz", .someday, key: "app.someday")
            place("recordings", "Recordings", "waveform", .recordings)
            place("drop", "Drop", "paperplane", .drop, sub: "files between your devices")
            place("mail", "Mail", "envelope", .mail)
            place("messages", "Messages", "bubble.left.and.bubble.right", .messages)
            if !ClientsLibrary.shared.clients.isEmpty { place("clients", "Clients", "briefcase", .clients, sub: "what they say, what they asked for, their updates") }
            place("claude", "Claude", "sparkles", .claude)
        }
        place("ideas", "Roadmap", "lightbulb", .ideas, also: "Ideas asks project status ship queue shipping what is shipping landed")
        place("time", "Time", "timer", .time, sub: "tracked time")
        if s.isDataFolder { place("habits", "Habits", "leaf", .habits, sub: "streaks and goals, sleep beside study") }
        if s.introCourse {
            place(IntroCourse.id, IntroCourse.name, "atom", .learn(IntroCourse.id, ""), sub: "motion, forces, momentum and energy, a topic at a time", also: "physics course lessons mechanics learn")
        }
        if s.isDataFolder { place("stickies", "Sticky notes", "note.text", .stickyNotes, sub: "the notes on your laptop's desktop", also: "stickies post-it") }
        if s.isDataFolder { place("workshop", "Workshop", "cube", .workshop(""), sub: "the things you build: 3D model, parts and cost, print files, build steps") }
        // (the place alone: nothing in the Wallet is ever listed here)
        if s.isDataFolder { place("wallet", "Wallet", "wallet.pass", .wallet, sub: "passes, cards, IDs, passwords and keys", also: "boarding pass ticket passport card pin password key") }
        if s.isDataFolder { place("smarthome", "Smart home", "lightbulb.2", .smartHome, sub: "the lights, speakers, wake-up light and schedules", also: "lamp lamps bulb alexa echo homepod") }
        place("travel", "Travel", "airplane", .travel, sub: "currencies, a live translator, Japanese phrases", also: "currency converter translate translator camera japan trip yen exchange rate")
        if s.isDataFolder { place("printer", "3D printer", "printer", .printer, sub: "live, its camera, the print archive") }
        if s.isDataFolder { place("second", "Second screen", "rectangle.on.rectangle", .second, sub: "the day or the timer on this device, propped beside the laptop", also: "other screen monitor beside") }
        if s.isDataFolder { place("history", "History", "clock.arrow.circlepath", .history, sub: "what you, Claude and Nexus updates changed, with Undo; What Claude did, Actions") }
        if s.isDataFolder { place("money", "Money", "indianrupeesign.circle", .money, sub: "what to do now, every money stream") }
        if s.isDataFolder { place("spending", "Spending", "yensign.circle", .spending, sub: "what you spent, by month and by trip, and receipts", also: "money spend spent expense expenses receipt receipts trip trips cost") }
        if s.isDataFolder {
            place("trips", "Trips", "globe", .trips(""), sub: "a page for each trip: its days, packing, bookings, spending", also: "trip travel holiday packing itinerary")
            for t in TripsModel.shared.trips { place("trip-\(t.id)", t.name, "globe", .trips(t.id), sub: "Trip · \(Days.label(t.start)) to \(Days.label(t.end))", also: "trip") }
        }
        if s.isDataFolder { place("paying", "What I pay for", "creditcard", .paying, sub: "subscriptions, free trials, what charges next", also: "money subscription subscriptions trial trials renew renewal cancel bills paying") }
        if s.isDataFolder { place("invoices", "Invoices", "doc.text", .invoices, sub: "quotes and invoices, what is unpaid, what is late", also: "money invoice quote quotes bill bills client paid unpaid") }
        if s.isDataFolder { place("budget", "University budget", "chart.pie", .budget, sub: "add what you spent, the month, what each school costs", also: "money spend spending spent expense university cost offers pays") }
        if s.isDataFolder {
            place("mytools", "Your tools", "square.grid.2x2", .mytools(""), sub: "small tools Claude makes for you on your own data", also: "make a tool build a tool custom tools my tools")
            for t in MyTools.shared.list { place("mytool-\(t.id)", t.name, t.symbol, .mytools(t.id), sub: "Your tools · \(t.about)") }
        }
        if s.isDataFolder { place("reports", "Reports", "chart.bar.xaxis", .reports, sub: "monthly figures as a dashboard, and a report of every month", also: "live report dashboard sheet excel csv company numbers") }
        if s.isDataFolder { place("studio", "Studio", "film", .studio(""), sub: "launch films, ads and films from your laptop, to say yes to, share and trim", also: "video editor film cut trim comment ad ads advert storyboard launch") }
        if s.isDataFolder { place("library", "Research library", "bookmark", .library, sub: "papers and sources for an IA, the EE or a paper, cited in APA, MLA or BibTeX") }
        if s.isDataFolder { place("books", "Books", "books.vertical", .books, sub: "your .epub books, where you stopped and what you highlighted", also: "epub ebook reader read reading shelf novel") }
        if s.isDataFolder {
            place("cards", "Cards", "square.stack", .cards(.all), sub: "every card of your Brain, by tag", also: "card library notes tags database table")
            for t in CardStore.tagNames(store.folder) { place("cards-\(t)", t, "tag", .cards(.tag(t)), sub: "Cards · a tag") }
        }
        if !IAFacts.all(store).isEmpty { place("ias", "IAs", "text.book.closed", .ias, sub: "each IA's feedback, words and dates", also: "internal assessment teacher comments") }
        place("youtube", "YouTube", "play.rectangle", .youtube)
        place("browser", "Browser", "globe", .browser, sub: "course spaces, bookmarks, Read later")
        place("search-boards", "Search boards", "magnifyingglass", .boardSearch, key: "app.notebooks", sub: "handwriting, typed words, PDFs")
        place("files", "Files", "folder", .files(""), sub: "the data folder")
        place("settings", "Settings", "gearshape", .settings, key: "app.settings")
        if s.isDataFolder { place("voice", "My writing voice", "text.quote", .voice, sub: "Settings › writing that sounds like you, not AI") }
        place("guide", "How Nexus works", "questionmark.circle", .guide)
        place("whats-new", "What's new", "sparkles", .guide, sub: "what the last updates brought to this \(WhatsNew.deviceName)")
        return out
    }

    /// Each subject (with its tabs, shown once a word is typed) and each school, which opens its own page.
    static func subjects(_ store: NexusStore) -> [Item] {
        let s = store.snapshot
        guard s.isDataFolder else { return [] }
        var out: [Item] = []
        for g in s.groups {
            for w in s.workstreams(in: g) where !w.finished {
                if w.kind == "school" {
                    out.append(Item(id: "s:" + w.id, title: w.name, sub: g.label, icon: "graduationcap", act: .screen(.school(w.id))))
                    continue
                }
                let dot = store.color(workstream: w.id)
                out.append(Item(id: "s:" + w.id, title: w.name, sub: g.label, dot: dot, act: .screen(.subject(w.id))))
                out.append(tab(w, .tasks, "Tasks", "checklist", dot))
                out.append(tab(w, .notebooks, "Notebooks", "book.closed", dot))
                if StudyLibrary.shared.study(w.id) != nil {
                    out.append(tab(w, .study, "Study", "rectangle.on.rectangle.angled", dot))
                }
                // the Learn course, all its lessons, in one step ("econ learn", "learn")
                if LearnMap.learnable(w) {
                    out.append(Item(id: "t:\(w.id):learn", title: "\(w.name) › Learn", sub: "every unit's lessons", icon: "graduationcap", dot: dot,
                                    act: .screen(.learn(w.id, ""))))
                }
                if BankLibrary.shared.bank(w.id) != nil {
                    out.append(Item(id: "t:\(w.id):bank", title: "\(w.name) › Question bank", icon: "list.number", dot: dot,
                                    act: .screen(.bank(w.id, nil))))
                }
                if Grades.has(store, w) { out.append(tab(w, .grades, "Grades", "chart.bar", dot)) }
                out.append(tab(w, .files, "Files", "folder", dot))
            }
        }
        return out
    }

    private static func tab(_ w: Workstream, _ t: SubjectPage.Tab, _ name: String, _ icon: String, _ dot: Color) -> Item {
        Item(id: "t:\(w.id):\(t.rawValue)", title: "\(w.name) › \(name)", icon: icon, dot: dot, act: .subjectTab(w.id, t))
    }

    /// "⌘1": the key a place has now (Settings › Shortcuts), on the iPad.
    private static func keyText(_ id: String) -> String? {
        guard !Device.isPhone, let k = ShortcutCenter.shared.keys(id).first else { return nil }
        return ShortcutKeys.display(k, device: "ipad")
    }

    /// What shows: with nothing typed, what was opened lately and then every place and subject; with words, the laptop's order:
    /// the day, the best places and subjects, notebooks and boards, tasks, the guide, then Capture, Ask and Search boards.
    private var items: [Item] {
        let q = (feature != nil ? line : query).trimmingCharacters(in: .whitespacesAndNewlines)
        if let f = feature { return featureItems(f, q) }
        let all = everything
        if q.isEmpty {
            var recent: [Item] = recents(all)
            if !recent.isEmpty { recent[0].head = "Recent" }
            let seen = Set(recent.map(\.id))
            var rest: [Item] = Array(all.filter { !$0.id.hasPrefix("t:") && !seen.contains($0.id) }.prefix(40))
            if !recent.isEmpty && !rest.isEmpty { rest[0].head = "Everything" }
            return recent + rest
        }
        let (verb, words) = GoAnywhere.verb(q)
        var capture = Item(id: "do:capture", title: "Capture “\(words)”", sub: "a task or an idea, filed by its words", icon: "plus.circle",
                           act: .capture(words))
        capture.head = "Do"
        var ask = Item(id: "do:ask", title: "Ask Claude “\(words)”", sub: "in Claude, ready to send", icon: "sparkles", act: .ask(words))
        switch verb {
        case .capture: return words.isEmpty ? [] : [capture, ask]
        case .ask:
            ask.head = "Do"
            return words.isEmpty ? [] : [ask]
        case .none: break
        }
        var out: [Item] = []
        // a small tool's word in front: its answers before everything else, what is found by the same words under them (the laptop's)
        let tooled: [Item] = toolNow.map { tools.rows($0.tool, $0.rest) } ?? []
        out.append(contentsOf: tooled)
        // an amount of money ("1000 yen"): what it is in the other currency
        out.append(contentsOf: tools.money(q))
        if let row = spendRow(q) { out.append(row) }
        // a feature's name: first, for Tab (or a tap) to go into it
        if let f = GoAnywhere.feature(q) {
            out.append(Item(id: "tab:" + f.rawValue, title: f.verb, sub: (Device.isPhone ? "tap, then type: " : "Tab, then type: ") + f.hint.lowercased(),
                            icon: f.icon, key: Device.isPhone ? nil : "Tab", head: "Do it here", act: .enterFeature(f)))
        }
        if let iso = GoAnywhere.day(q, today: store.today) {
            out.append(Item(id: "d:" + iso, title: "\(GoAnywhere.dayTitle(iso, today: store.today)) in the Calendar", sub: "opens the Calendar on that day",
                            icon: "calendar", head: "Day", act: .day(iso)))
            if store.snapshot.isDataFolder {
                out.append(Item(id: "dp:" + iso, title: "The page of \(GoAnywhere.dayTitle(iso, today: store.today))", sub: "what you write on that day",
                                icon: "square.and.pencil", act: .screen(.dayPage(iso))))
            }
        }
        // a time range read in the words puts what is linked first (nothing else answers "last week"); a hub with words after the places
        let lk: [Item] = linkedFor == q ? (linked?.rows ?? []) : []
        // (a bare day, "today", is a range too, but its place and its Calendar day come first: nine linked rows above Today hid it)
        let bareDay: Bool = GoAnywhere.day(q, today: store.today) != nil || q.trimmingCharacters(in: .whitespaces).lowercased() == "today" // (GoAnywhere.day has no "today": the pattern is the laptop's DAYISH)
        let lkFirst = linkedFor == q && linked?.ranged == true && !bareDay
        if lkFirst { out.append(contentsOf: lk) }
        let named: [Item] = tooled.isEmpty ? all : all.filter { !GoTools.isName($0) }
        out.append(contentsOf: GoAnywhere.best(named, q, limit: 24) { it in it.also.map { "\(it.title) \($0)" } ?? it.title })
        if !lkFirst { out.append(contentsOf: lk) }
        // a setting by its words: two or more name it well enough to come before what is yours, one word doesn't
        let settings: [Item] = settingRows(q)
        let settingsFirst: Bool = q.contains(" ")
        if settingsFirst { out.append(contentsOf: settings) }
        let found = NotebookFind.search(q, in: boards, recent: RecentBoards.list(store.folder), limit: 8)
        for (k, e) in found.enumerated() {
            let board = e.kind == .board
            let sub = e.place.isEmpty ? (board ? "Board" : "Notebook") : e.place
            out.append(Item(id: (board ? "b:" : "n:") + e.path, title: e.name, sub: sub, icon: board ? "scribble.variable" : "book.closed",
                            head: k == 0 ? "Notebooks and boards" : nil, act: board ? .board(e.path) : .screen(.notebook(e.path))))
        }
        let fileNames: [String] = GoAnywhere.best(files, q, limit: 8) { GoAnywhereSheet.fileTitle($0) }
        for (k, f) in fileNames.enumerated() {
            let parent = (f as NSString).deletingLastPathComponent
            out.append(Item(id: "f:" + f, title: GoAnywhereSheet.fileTitle(f), sub: parent.isEmpty ? "Data folder" : parent,
                            icon: GoAnywhereSheet.fileIcon(f), head: k == 0 ? "Files" : nil, act: .file(f)))
        }
        for (k, t) in openTasks(q).enumerated() {
            let ws = store.snapshot.workstream(of: t)?.name ?? "Inbox"
            out.append(Item(id: "x:" + t.id, title: t.title, sub: ws, icon: "circle", head: k == 0 ? "Tasks" : nil, act: .task(t.id)))
        }
        let foundIdeas: [Idea] = GoAnywhere.best(ideas, q, limit: 4) { "\($0.title ?? "") \($0.text)" }
        for (k, x) in foundIdeas.enumerated() {
            let title: String = x.title ?? x.text
            let sub: String = x.done != nil ? "Idea · done" : (x.topic.map { "Idea · \($0)" } ?? "Idea")
            out.append(Item(id: "i:" + x.id, title: title, sub: sub, icon: "lightbulb", head: k == 0 ? "Ideas" : nil, act: .idea(x.id)))
        }
        let foundRecs: [Recordings.Entry] = GoAnywhere.best(recs, q, limit: 4) { "\($0.meta.title) \(recSubject($0))" }
        for (k, r) in foundRecs.enumerated() {
            let parts: [String] = [recSubject(r), String(r.meta.started.prefix(10))].filter { !$0.isEmpty }
            out.append(Item(id: "r:" + r.path, title: r.meta.title, sub: parts.isEmpty ? "Recording" : parts.joined(separator: " · "),
                            icon: "waveform", head: k == 0 ? "Recordings" : nil, act: .recording(r.path, nil)))
        }
        let foundLessons: [(Workstream, LearnMap.Lesson)] = GoAnywhere.best(learnLessons, q, limit: 6) { "\($0.1.title) \($0.0.name)" }
        for (k, x) in foundLessons.enumerated() {
            let (w, l) = x
            out.append(Item(id: "l:\(w.id):\(l.id)", title: l.title, sub: "\(w.name) › Learn › Unit \(l.unit)", icon: "graduationcap",
                            dot: store.color(workstream: w.id), head: k == 0 ? "Lessons" : nil, act: .screen(.learn(w.id, l.id))))
        }
        // then the ones that say the words inside, each opening at the section that does (Dec 24 2026)
        let said: LensAnswer = insideFor == q ? lens : LensAnswer()
        let byName: Set<String> = Set(foundLessons.map { "\($0.0.id):\($0.1.id)" })
        for (k, l) in said.lessons.filter({ !byName.contains("\($0.subjectId):\($0.lessonId)") }).enumerated() {
            out.append(Item(id: "l:\(l.subjectId):\(l.lessonId)", title: l.line, sub: l.sub, icon: "graduationcap", dot: store.color(workstream: l.subjectId),
                            head: k == 0 && foundLessons.isEmpty ? "Lessons" : nil, act: .screen(.learn(l.subjectId, l.place))))
        }
        for (k, x) in said.questions.enumerated() {
            out.append(Item(id: "qb:\(x.paper)#\(x.q)", title: x.line, sub: x.sub, icon: "list.bullet.rectangle", dot: store.color(workstream: x.subjectId),
                            head: k == 0 ? "Question bank" : nil, act: .screen(.bankQuestion(x.subjectId, x.paper, x.q))))
        }
        // a feature by its name: its card (what it does, where it is, one thing to try); before what is found inside when the words name it
        let feats = GoAnywhere.featuresNamed(q, in: FeaturesModel.named)
        let featureRows: [Item] = feats.hits.enumerated().map { k, f in
            Item(id: "fe:" + f.id, title: f.name, sub: f.place, icon: "sparkles.rectangle.stack", head: k == 0 ? "Features" : nil, act: .screen(.guide))
        }
        if feats.sure { out.append(contentsOf: featureRows) }
        // found inside: what holds the words, past what was found by its name above
        let shownIds = Set(out.map(\.id))
        let more: [Inside] = (insideFor == q ? inside : []).filter { !shownIds.contains($0.shownId) }
        for (k, f) in more.prefix(6).enumerated() {
            out.append(Item(id: "in:" + f.kind + ":" + f.key, title: f.title, sub: f.sub, icon: f.icon, head: k == 0 ? "Found inside" : nil, act: f.act, pic: f.picture?.file))
        }
        for (k, c) in said.cards.enumerated() {
            out.append(Item(id: "fc:" + c.id, title: c.front, sub: c.sub, icon: "rectangle.on.rectangle.angled", dot: store.color(workstream: c.subjectId),
                            head: k == 0 ? "Flashcards" : nil, act: .screen(.studyPage(c.subjectId))))
        }
        out.append(contentsOf: claudeChats(q))
        if !settingsFirst { out.append(contentsOf: settings) }
        if !feats.sure { out.append(contentsOf: featureRows) }
        if q.count >= 3 {
            let paragraphs: [(section: String, text: String)] = GuideChapters.all.map { (section: $0.title, text: $0.text) }
            for (k, h) in GoAnywhere.guideHits(q, in: paragraphs).enumerated() {
                out.append(Item(id: "g:\(k)", title: h.text, sub: h.section, icon: "questionmark.circle", head: k == 0 ? "In the guide" : nil,
                                act: .screen(.guide)))
            }
        }
        if MailService.shared.status.connected && q.count >= 3 {
            let rows: [MailBox.Row] = mailFor == q ? mailFound : []
            for (k, m) in rows.enumerated() {
                out.append(Item(id: "m:" + m.id, title: m.subject.isEmpty ? "(no subject)" : m.subject, sub: m.from, icon: "envelope",
                                head: k == 0 ? "Mail" : nil, act: .mail(m.id)))
            }
            out.append(Item(id: "do:mail", title: "Search mail for “\(q)”", icon: "envelope.badge", head: rows.isEmpty ? "Mail" : nil,
                            act: .mailSearch(q)))
        }
        out.append(capture)
        out.append(ask)
        out.append(Item(id: "do:search", title: "Search boards for “\(q)”", sub: "handwriting, typed words and PDFs", icon: "magnifyingglass",
                        act: .boardSearch(q)))
        if !tooled.isEmpty && out[tooled.count].head == nil { out[tooled.count].head = "Also found" }
        // the types switched off in Show leave their rows out (Dec 11); Found inside keeps its head on its first row left
        let off = SearchTypes.off(offRaw)
        if off.isEmpty { return out }
        var kept: [Item] = out.filter { GoTools.isAnswer($0) || !off.contains(SearchTypes.of(goId: $0.id)) }
        if let k = kept.firstIndex(where: { $0.id.hasPrefix("in:") }) { kept[k].head = "Found inside" }
        return kept
    }

    /// Settings' sections that have the words typed (NexusCore SettingsFind.named), each opening Settings on them.
    private func settingRows(_ q: String) -> [Item] {
        let found: [SettingsFind.Section] = SettingsFind.named(q)
        return found.enumerated().map { (k, x) in
            Item(id: "set:" + x.key, title: x.name, sub: "Settings · has “\(q)”", icon: "gearshape", head: k == 0 ? "Settings" : nil, act: .settingsFind(q))
        }
    }

    /// Every class's Learn lessons that LearnMap has read (the box reads them as it opens), classes by name.
    private var learnLessons: [(Workstream, LearnMap.Lesson)] {
        let classes: [Workstream] = store.snapshot.workstreams.values.sorted { $0.name < $1.name }
        var out: [(Workstream, LearnMap.Lesson)] = []
        for w in classes {
            for l in LearnMap.shared.courses[w.id]?.lessons ?? [] { out.append((w, l)) }
        }
        return out
    }

    /// Earlier Claude chats by their words (the laptop's Ctrl K, round 5): this device's own earlier conversations first (one
    /// opens where it left off), then the laptop's (one opens to read); at most four of each.
    private func claudeChats(_ q: String) -> [Item] {
        let w: String = q.lowercased()
        var out: [Item] = []
        var mine = 0
        for f in earlier where mine < 4 {
            var words: String = ""
            for it in f.items where it.kind == .user || it.kind == .claude { words += it.text.lowercased() + "\n" }
            if !words.contains(w) { continue }
            let first: String = f.items.first { $0.kind == .user }?.text ?? "Conversation"
            let title: String = String(first.prefix(80))
            let when: String = f.updated.formatted(date: .abbreviated, time: .omitted)
            out.append(Item(id: "ce:\(f.id.uuidString)", title: title, sub: "Claude chat · \(when)", icon: "sparkles",
                            head: out.isEmpty ? "Claude chats" : nil, act: .earlierChat(f.id)))
            mine += 1
        }
        for c in LaptopChats.matching(laptopChats, q, limit: 4) {
            let when: String = Date(timeIntervalSince1970: c.at / 1000).formatted(date: .abbreviated, time: .omitted)
            out.append(Item(id: "cc:" + c.id, title: c.title, sub: "Claude chat from the laptop · \(when)", icon: "sparkles",
                            head: out.isEmpty ? "Claude chats" : nil, act: .laptopChat(c.id)))
        }
        return out
    }

    private func recSubject(_ r: Recordings.Entry) -> String {
        guard let s = r.meta.subject else { return "" }
        return store.workstream(s)?.name ?? ""
    }

    /// Gmail's search for the words, a moment after typing stops (the laptop's Ctrl K does the same).
    private func searchMail() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard MailService.shared.status.connected, q.count >= 3, GoAnywhere.verb(q).verb == .none, !SearchTypes.off(offRaw).contains("mail") else { return }
        try? await Task.sleep(for: .milliseconds(350))
        if Task.isCancelled { return }
        guard let v = try? await MailService.shared.call("mailList", [("q", .string(q))]) else { return }
        if Task.isCancelled { return }
        mailFound = Array(MailBox.rows(v).prefix(4))
        mailFor = q
    }

    struct Inside {
        let kind: String
        let key: String
        let title: String
        let sub: String
        let at: String?
        /// a picture found by what is in it (Dec 17 2026): the row shows it, small, and opens what it belongs to
        var picture: PictureFound? = nil

        /// The id this thing has when it is found by its name (so it shows once).
        var shownId: String {
            switch kind {
            case "task": return "x:" + key
            case "board": return "b:" + key
            case "recording": return "r:" + key
            case "idea": return "i:" + ideaId
            default: return "f:" + key
            }
        }
        var ideaId: String { key.components(separatedBy: "#").last ?? key }
        var icon: String {
            switch kind {
            case "task": return "circle"
            case "board": return "scribble.variable"
            case "recording": return "waveform"
            case "idea": return "lightbulb"
            case "picture": return "photo"
            default: return "doc.text"
            }
        }
        var act: Act {
            if let p = picture {
                switch p.opens {
                case .file(let f): return .file(f)
                case .board(let b): return .board(b)
                case .recording(let r, let at): return .recording(r, at)
                }
            }
            switch kind {
            case "task": return .task(key)
            case "board": return .board(key)
            case "recording": return .recording(key, at.flatMap(Double.init))
            case "idea": return .idea(ideaId)
            default: return .file(key)
            }
        }

        /// The G14's answer (hub /v1/search): only what its meaning found (the words' half is the backend's own search), keyed as
        /// the laptop keys them (meaning.rs: a task by its id, an idea by file#id, the rest by path).
        static func meant(_ v: JSONValue) -> [Inside] {
            var out: [Inside] = []
            for x in v["results"]?.array ?? [] {
                let found: [JSONValue] = x["found"]?.array ?? []
                guard found.contains(where: { $0.string == "meaning" }), let path = x["path"]?.string, !path.contains("..") else { continue }
                let kind: String = x["kind"]?.string ?? "note"
                let anchor: String = x["anchor"]?.string ?? ""
                let key: String = kind == "task" ? anchor : (kind == "idea" ? path + "#" + anchor : path)
                if key.isEmpty { continue }
                var parts: [String] = []
                if let place = x["place"]?.string, !place.isEmpty { parts.append(place) }
                parts.append("by meaning")
                out.append(Inside(kind: kind == "pdf" ? "file" : kind, key: key, title: x["title"]?.string ?? key, sub: parts.joined(separator: " · "), at: nil))
            }
            return out
        }

        /// The pictures in the G14's answer, each with the class it was taken in or where it is in its recording.
        static func pictures(_ v: JSONValue) -> [Inside] {
            PictureFound.read(v).map { p in
                let sub = [p.line, p.place].filter { !$0.isEmpty }.joined(separator: " · ")
                return Inside(kind: "picture", key: p.file, title: p.title, sub: sub, at: nil, picture: p)
            }
        }

        /// The backend's answer: each item with the words around the hit as its second line.
        static func read(_ v: JSONValue) -> [Inside] {
            var out: [Inside] = []
            for x in v["items"]?.array ?? [] {
                guard let kind = x["kind"]?.string, let key = x["key"]?.string else { continue }
                var words = ""
                for p in x["pieces"]?.array ?? [] { words += p["t"]?.string ?? "" }
                let said: String = words.trimmingCharacters(in: .whitespacesAndNewlines)
                var parts: [String] = []
                if let subject = x["subject"]?["name"]?.string, !subject.isEmpty { parts.append(subject) }
                if !said.isEmpty { parts.append("…" + said + "…") }
                let at: String? = x["at"]?.string
                out.append(Inside(kind: kind, key: key, title: x["title"]?.string ?? key, sub: parts.joined(separator: " · "), at: at))
            }
            return out
        }
    }

    /// The backend's `searchLinked` (nexus desktop/backend linkfind.rs, Dec 14 2026, Roadmap iotf2pqg): the hub the words name
    /// ("econ", "Mr Lopez") and the time range ("last week", "since Dec 1"), and what is linked to it then, newest first. Shown for
    /// a range, or a hub with more words ("econ decisions"); a subject's name alone stays its place.
    struct Linked {
        var rows: [Item]
        var ranged: Bool

        static func read(_ v: JSONValue, today: String) -> Linked? {
            let hub: String? = v["hub"]?["title"]?.string
            let when: String? = v["when"]?["label"]?.string
            let words: Int = (v["words"]?.array?.count ?? 0) + (v["kinds"]?.array?.count ?? 0)
            let items: [JSONValue] = v["items"]?.array ?? []
            guard !items.isEmpty, when != nil || (hub != nil && words > 0) else { return nil }
            let total: Int = Int(v["total"]?.number ?? Double(items.count))
            var head: String
            switch (hub, when) {
            case let (h?, w?): head = "Linked to \(h) · \(w)"
            case let (h?, nil): head = "Linked to \(h)"
            case let (nil, w?): head = w.prefix(1).uppercased() + w.dropFirst()
            default: head = ""
            }
            if total > items.count { head += " · \(items.count) of \(total)" }
            let said: [String: String] = ["decided": "Decided", "done": "Done", "recorded": "Recorded", "kept": "Kept", "noted": "Noted", "added": "Added",
                                          "changed": "Changed", "linked": "Linked", "due": "Due", "planned": "Planned"]
            var rows: [Item] = []
            for (k, x) in items.enumerated() {
                guard let key = x["key"]?.string, let kind = x["kind"]?.string else { continue }
                let day: String = x["day"]?.string ?? ""
                let what: String = x["what"]?.string ?? ""
                var parts: [String] = ["\(said[what] ?? what) \(GoAnywhere.dayTitle(day, today: today))"]
                if let s = x["subject"]?["name"]?.string, s != hub { parts.append(s) }
                if let via = x["via"]?.string, kind != "decision", kind != "log", via != "part of", !via.isEmpty { parts.append(via) }
                rows.append(Item(id: "lk:" + key, title: x["title"]?.string ?? key, sub: parts.joined(separator: " · "), icon: icon(kind),
                                 head: k == 0 ? head : nil, act: act(kind: kind, key: key, open: x["open"])))
            }
            return Linked(rows: rows, ranged: when != nil)
        }

        static func icon(_ kind: String) -> String {
            switch kind {
            case "decision": return "checkmark.seal"
            case "log": return "clock.arrow.circlepath"
            case "task", "exam": return "circle"
            case "board": return "scribble.variable"
            case "recording": return "waveform"
            case "idea": return "lightbulb"
            case "pdf": return "doc.richtext"
            case "lesson": return "graduationcap"
            case "brain": return "sparkles"
            case "mail": return "envelope"
            default: return "doc.text"
            }
        }

        /// where a row opens: the thing itself, a decision its subject's page, a Brain log line the Brain
        static func act(kind: String, key: String, open: JSONValue?) -> Act {
            let path: String = open?["path"]?.string ?? ""
            let id: String = open?["id"]?.string ?? ""
            switch open?["kind"]?.string ?? "" {
            case "task": return .task(id)
            case "board": return .board(path)
            case "recording": return .recording(path, nil)
            case "idea": return .idea(id)
            case "mail": return .mail(id.replacingOccurrences(of: "gmail/", with: ""))
            case "subject": return .screen(.subject(id))
            case "brain": return .screen(.ideas)
            case "lesson":
                let parts = key.components(separatedBy: "/")
                if parts.count > 1, parts[0] == "file:classes", !id.isEmpty { return .screen(.learn(parts[1], id)) }
                return .file(path)
            default: return path.isEmpty ? .screen(.ideas) : .file(path)
            }
        }
    }

    private func searchLinked() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 4, GoAnywhere.verb(q).verb == .none else { return }
        try? await Task.sleep(for: .milliseconds(250))
        if Task.isCancelled { return }
        let root = store.folder
        let today = store.today
        let v: JSONValue? = await Task.detached(priority: .userInitiated) {
            try? SharedBackend.shared.call("searchLinked", [("q", .string(q)), ("limit", .number(8))], folder: root)
        }.value
        if Task.isCancelled { return }
        linked = v.flatMap { Linked.read($0, today: today) }
        linkedFor = q
    }

    /// The words inside notes, boards, recordings, ideas and tasks, as the laptop's Ctrl K finds them (its `search`, without PDFs).
    private func searchInside() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 3, GoAnywhere.verb(q).verb == .none else { return }
        try? await Task.sleep(for: .milliseconds(200))
        if Task.isCancelled { return }
        let root = store.folder
        let found: [Inside] = await Task.detached(priority: .userInitiated) {
            let kinds: [JSONValue] = ["note", "board", "recording", "idea", "task"].map { .string($0) }
            guard let v = try? SharedBackend.shared.call("search", [("q", .string(q)), ("limit", .number(4)), ("kinds", .array(kinds))], folder: root) else { return [] }
            return Inside.read(v)
        }.value
        // the flashcards, lessons and bank questions that say them (a backend from before one answers without it, and none show)
        let said: LensAnswer = await Task.detached(priority: .userInitiated) {
            guard let v = try? SharedBackend.shared.call("lens", [("q", .string(q))], folder: root) else { return LensAnswer() }
            return LensAnswer(TestHooks.lensDemo(q) ?? v)
        }.value
        if Task.isCancelled { return }
        inside = found
        lens = said
        insideFor = q
        // then what only its meaning finds, asked of the G14 through the hub (Dec 16 2026, as the laptop's Ctrl K): a question in
        // his own words that no note holds every word of. With no hub or the G14 away nothing more shows: words only.
        let meant: [Inside] = await meaning(q)
        if Task.isCancelled || insideFor != q || meant.isEmpty { return }
        let have = Set(found.map { $0.kind + ":" + $0.key })
        let fresh = meant.filter { !have.contains($0.kind + ":" + $0.key) }
        // up to 3 things that mean it, then up to 2 pictures (so pictures never push the notes out, nor the other way)
        let extra: [Inside] = Array(fresh.filter { $0.picture == nil }.prefix(3)) + Array(fresh.filter { $0.picture != nil }.prefix(2))
        inside = found + extra
    }

    /// The G14's search by meaning (hub /v1/search, nexus-search): only what its meaning found, each row saying "by meaning",
    /// and the pictures found by what is in them (unless Pictures is switched off in Show)
    private func meaning(_ q: String) async -> [Inside] {
        let pictures = !SearchTypes.off(offRaw).contains("picture")
        guard let v = await MeaningSearch.ask(q, pictures: pictures) else { return [] }
        return Inside.meant(v) + (pictures ? Inside.pictures(v) : [])
    }

    // MARK: files

    nonisolated static let fileKinds: Set<String> = ["pdf", "md", "txt", "docx", "doc", "pptx", "ppt", "xlsx", "xls", "csv", "png", "jpg", "jpeg",
                                         "heic", "gif", "mp4", "mov", "m4a", "mp3", "html"]

    /// Every file of those kinds under the data folder (not inside boards, not hidden), as data-folder paths.
    nonisolated static func files(_ root: URL) -> [String] {
        let base = root.resolvingSymlinksInPath().standardizedFileURL
        guard let e = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var out: [String] = []
        var seen = 0
        for case let u as URL in e {
            seen += 1
            if seen > 60_000 { break }
            let ext = u.pathExtension.lowercased()
            if ext == "board" || e.level == 1 && WalletFiles.has(u.lastPathComponent) { e.skipDescendants(); continue }
            guard fileKinds.contains(ext) else { continue }
            let full = u.resolvingSymlinksInPath().standardizedFileURL.path
            if full.hasPrefix(base.path + "/") { out.append(String(full.dropFirst(base.path.count + 1))) }
        }
        return out
    }

    /// "Test 2.pdf"; a note without its ".md".
    static func fileTitle(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent
        return name.lowercased().hasSuffix(".md") ? String(name.dropLast(3)) : name
    }

    static func fileIcon(_ path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "pdf": return "doc.richtext"
        case "md", "txt": return "doc.text"
        case "png", "jpg", "jpeg", "heic", "gif": return "photo"
        case "mp4", "mov": return "film"
        case "m4a", "mp3": return "waveform"
        case "epub": return "book"
        default: return "doc"
        }
    }

    /// The open tasks whose title holds the words, best first (six at most).
    private func openTasks(_ q: String) -> [NexusTask] {
        let s = store.snapshot
        guard s.isDataFolder else { return [] }
        let open: [NexusTask] = s.tasks.values.filter { !$0.done }.sorted { $0.title < $1.title }
        return GoAnywhere.best(open, q, limit: 6) { $0.title }
    }

    // MARK: recent

    private func recents(_ all: [Item]) -> [Item] {
        let ids: [String] = recentRaw.split(separator: "|").map(String.init)
        var out: [Item] = []
        for id in ids {
            if let it = all.first(where: { $0.id == id }) { out.append(it); continue }
            if id.hasPrefix("b:") || id.hasPrefix("n:") {
                let path = String(id.dropFirst(2))
                guard FileManager.default.fileExists(atPath: store.folder.appendingPathComponent(path).path) else { continue }
                let board = id.hasPrefix("b:")
                let e = NotebookFind.Entry(kind: board ? .board : .notebook, path: path)
                out.append(Item(id: id, title: e.name, sub: e.place.isEmpty ? nil : e.place, icon: board ? "scribble.variable" : "book.closed",
                                act: board ? .board(path) : .screen(.notebook(path))))
            } else if id.hasPrefix("f:") {
                let path = String(id.dropFirst(2))
                guard FileManager.default.fileExists(atPath: store.folder.appendingPathComponent(path).path) else { continue }
                let parent = (path as NSString).deletingLastPathComponent
                out.append(Item(id: id, title: GoAnywhereSheet.fileTitle(path), sub: parent.isEmpty ? "Data folder" : parent,
                                icon: GoAnywhereSheet.fileIcon(path), act: .file(path)))
            } else if id.hasPrefix("x:"), let t = store.task(String(id.dropFirst(2))), !t.done {
                out.append(Item(id: id, title: t.title, sub: store.snapshot.workstream(of: t)?.name ?? "Inbox", icon: "circle", act: .task(t.id)))
            }
        }
        return out
    }

    private func remember(_ it: Item) {
        guard !it.id.hasPrefix("fx:"), !it.id.hasPrefix("tab:") else { return }
        guard !it.id.hasPrefix("do:"), !it.id.hasPrefix("d:"), !it.id.hasPrefix("g:"), !it.id.hasPrefix("m:") else { return }
        guard !it.id.hasPrefix("fe:"), !it.id.hasPrefix("ce:"), !it.id.hasPrefix("cc:") else { return }
        var ids: [String] = recentRaw.split(separator: "|").map(String.init).filter { $0 != it.id }
        ids.insert(it.id, at: 0)
        recentRaw = ids.prefix(8).joined(separator: "|")
    }

    // MARK: opening

    private func run(_ it: Item) {
        // inside a feature: going in, and today's ticks, stay in the box
        switch it.act {
        case .enterFeature(let f): enter(f); return
        case .tick(let id):
            if let t = store.task(id) { store.toggleDone(t); did = "Done: \(t.title)" }
            query = ""
            return
        case .tool(let what): runTool(what); return
        case .copyText(let text):
            UIPasteboard.general.string = text
            dismiss()
            store.toast = NexusStore.Toast(message: "Copied")
            return
        default: break
        }
        remember(it)
        let act = it.act
        // the Claude chip's words (Capture and Tasks), taken before the sheet closes
        let asked: String? = parses ? claudeAsk.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } : nil
        claudeAsk = nil
        claudeAfter = ""
        if it.id == "p:whats-new" { WhatsNew.shared.pending = true }
        // (a paragraph of the guide: the chapter it is in)
        if it.id.hasPrefix("g:"), let c = GuideChapters.named(it.sub ?? "") { GuideDoor.shared.ask = .chapter(c.id) }
        if it.id.hasPrefix("fe:") { GuideDoor.shared.ask = .feature(String(it.id.dropFirst(3))) }
        dismiss()
        switch act {
        case .screen(let s): go(s)
        case .subjectTab(let id, let t):
            SubjectNav.shared.tabs[id] = t
            go(.subject(id))
        case .board(let path): store.openBoard = .init(path: path)
        case .task(let id): afterClose { store.openTaskId = id }
        case .capture(let text): afterClose { store.capture = .init(workstream: nil, parent: nil, plan: nil, text: text) }
        case .newTask: afterClose { store.capture = .init(workstream: nil, parent: nil, plan: nil) }
        case .ask(let text): afterClose { ClaudeChatSession.open(looking: nil, draft: text, typed: true) }
        case .day(let iso):
            store.calendarDay = iso
            go(.calendar)
        case .boardSearch(let q):
            store.boardQuery = q
            go(.boardSearch)
        case .file(let path):
            store.fileOpen = path
            go(.files((path as NSString).deletingLastPathComponent))
        case .recording(let path, let at):
            store.recordingOpen = path
            store.recordingAt = at
            go(.recordings)
        case .idea(let id):
            store.ideaFocus = id
            go(.ideas)
        case .mail(let id):
            MailService.shared.openNext = id
            go(.mail)
        case .mailSearch(let q):
            MailService.shared.searchNext = q
            go(.mail)
        case .sayIt: afterClose { store.sayIt = true }
        case .command(let id): afterClose { run(id) }
        case .photo: afterClose { store.capture = .init(workstream: nil, parent: nil, plan: nil, camera: true) }
        case .earlierChat(let id):
            if let f = ClaudeArchive.list(key: "main").first(where: { $0.id == id }) {
                ClaudeChatSession.shared.conversation("main").resume(f)
            }
            ClaudePlaceRoute.shared.chat()
            go(.claude)
        case .laptopChat(let id):
            ClaudeChatSession.shared.laptopOpen = id
            ClaudePlaceRoute.shared.tab = .chats
            go(.claude)
        case .addTask(let line):
            let made: String? = addTask(line)
            if let a = asked { handToClaude(a, made: made) }
        case .fileAim(let line): fileAim(line)
        case .logSpend(let line): Task { [store] in _ = await SpendIn.log(line, store) }
        case .addIdea(let text):
            let said = Ideas.captureKind(text, hasFacts: false)
            let words: String = said.kind == "idea" ? said.text : text
            let ok: Bool = IdeasFile.add(words, store: store, undo: "Added “\(words)” to Roadmap")
            if let a = asked { handToClaude(a, made: ok ? "the idea “\(words)” (on Roadmap)" : nil) }
        case .claudeDo(let words): handToClaude(words, made: nil)
        case .startTimer(let title, let goal, let subject): TimeTracker.shared.start(title: title, goal: goal, subject: subject, store: store)
        case .startTaskTimer(let id, let goal):
            if let t = store.task(id) { TimeTracker.shared.start(t, goal: goal, store: store) }
        case .stopTimer: TimeTracker.shared.stop(store: store)
        case .settingsFind(let q):
            store.settingsFind = q
            go(.settings)
        case .enterFeature, .tick, .copyText, .tool: break
        }
    }

    /// A small tool's row: another go, the test's start and stop and a tool's name stay in the box; the code's picture is copied.
    private func runTool(_ what: GoTools.Do) {
        switch what {
        case .none, .paste: break
        case .again: tools.goes += 1; focused = true
        case .start(let t): query = t.starts; hi = 0; focused = true
        // (the iPhone's keyboard would stand over the numbers)
        case .speed: tools.speed.start(); focused = !Device.isPhone
        case .stop: tools.speed.stop(); focused = !Device.isPhone
        case .qr(let text):
            guard let picture = tools.qr(text) else { return }
            UIPasteboard.general.image = picture
            dismiss()
            store.toast = NexusStore.Toast(message: "Copied the QR code")
        }
    }

    // MARK: a feature, done right here

    private func enter(_ f: GoAnywhere.Feature) {
        feature = f
        claudeAsk = nil
        claudeAfter = ""
        query = ""
        did = nil
        hi = 0
        focused = true
    }

    private func leaveFeature() {
        feature = nil
        claudeAsk = nil
        claudeAfter = ""
        query = ""
        did = nil
        hi = 0
    }

    /// Capture and Tasks read the line the capture box's way
    private var parses: Bool { feature == .capture || feature == .tasks }

    /// "claude" at the end of a Capture or Tasks line: Tab (or the chip) makes it the Claude chip
    private var claudeTab: Bool {
        parses && claudeAsk == nil && query.range(of: #"(^|\s)claude\s*$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// the chip taken off: the words after it join the line where they were
    private func dropAsk() {
        if !claudeAfter.isEmpty { query = query + " " + claudeAfter }
        claudeAfter = ""
        claudeAsk = nil
    }

    private func openAsk() {
        query = query.replacingOccurrences(of: #"\s*claude\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
        if claudeAsk == nil { claudeAsk = "" }
        askFocused = true
    }

    /// The line with what the capture box reads lit (dates and times amber, lengths and the rest on a tone, a dropped time struck
    /// through), under the field as it is typed: the capture sheet's own colours
    private var litLine: AnyView? {
        guard parses, !line.trimmingCharacters(in: .whitespaces).isEmpty, store.snapshot.isDataFolder else { return nil }
        let p = CaptureParse.parseLine(line, in: store.snapshot, today: store.today, plan: nil, commands: false)
        guard p.kind == .task, !p.spans.isEmpty else { return nil }
        let chars = Array(line)
        var spans = p.spans.filter { $0.start >= 0 && $0.end <= chars.count && $0.start < $0.end }.sorted { $0.start < $1.start }
        spans = spans.reduce(into: []) { out, s in if let l = out.last, s.start < l.end { return }; out.append(s) }
        var out = Text("")
        var at = 0
        for s in spans {
            if s.start > at { out = out + Text(String(chars[at..<s.start])).foregroundColor(Kit.ink) }
            let w = String(chars[s.start..<s.end])
            switch s.kind {
            case .due, .plan, .time: out = out + Text(w).foregroundColor(Theme.soon).fontWeight(.medium)
            case .dropped: out = out + Text(w).foregroundColor(Kit.faint).strikethrough()
            case .ws: out = out + Text(w).foregroundColor(Theme.accent).fontWeight(.medium)
            case .key: out = out + Text(w).foregroundColor(Theme.key).fontWeight(.semibold)
            case .sub: out = out + Text(w).foregroundColor(Kit.faint)
            default: out = out + Text(w).foregroundColor(Kit.muted).fontWeight(.medium)
            }
            at = s.end
        }
        if at < chars.count { out = out + Text(String(chars[at...])).foregroundColor(Kit.ink) }
        return AnyView(
            out.font(.nx(.callout)).lineLimit(2)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 14).padding(.bottom, 8)
                .accessibilityIdentifier("go-lit")
        )
    }

    /// What `captureAim` read from a line: where it goes (its label, "Columbia › P1 Why Columbia"), what it is, and the words after.
    struct AimRead {
        let label: String
        let hub: String
        let what: String
        let essays: Bool
        let rest: String
        /// "Read later" or "Research library": the places that aren't a hub (aim.rs `system`), else nil
        let target: String?
        let forHub: Bool
        /// days to work on something ("work on math ia next week", Sources/Calendar/Stretches.swift), not a place
        var stretch: StretchLine?
        static func read(_ v: JSONValue?) -> AimRead? {
            guard let v, let label = v["label"]?.string, let hub = v["hub"]?["name"]?.string else { return nil }
            return AimRead(label: label, hub: hub, what: v["what"]?.string ?? "idea", essays: v["essays"]?.bool ?? false,
                           rest: v["rest"]?.string ?? "", target: v["target"]?.string, forHub: v["hub"]?["ws"]?.string != nil,
                           stretch: StretchLine(aim: v))
        }
        /// where it goes, in a few words (the laptop's aimWhere)
        var placed: String {
            if stretch != nil { return "a bar across those days in the Planner and the Calendar, a line on Today" }
            if target == "Read later" { return "in your Brain’s and the Browser’s Read later" }
            if target == "Research library" { return forHub ? "in your Research library, for \(hub)" : "in your Research library" }
            let an: String = what == "source" ? "a source" : what == "quote" ? "a quote" : what == "note" ? "a note" : "an idea"
            let linked: String = essays && hub != "Essays" ? "\(hub) and Essays" : hub
            return "kept in your Brain as \(an), linked to \(linked)"
        }
    }

    /// "lunch 1200 yen" as it would be logged, for Go anywhere and its Capture; nothing for a task or a bare amount.
    private func readSpend() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard feature == nil || feature == .capture, q.count >= 4, q.contains(where: \.isNumber) else { spend = nil; spendFor = ""; return }
        try? await Task.sleep(for: .milliseconds(120))
        if Task.isCancelled { return }
        let found = await SpendIn.read(.capture, q, store)
        if Task.isCancelled { return }
        spend = found
        spendFor = q
    }

    private func spendRow(_ q: String) -> Item? {
        guard store.snapshot.readOnlyReason == nil, let r = spend, spendFor == q.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return Item(id: "spend:log", title: "Log it in Spending", sub: Spending.words(r), icon: "yensign.circle", head: "Spending", act: .logSpend(q))
    }

    /// The place a Capture line starts with, read by the laptop's own backend (aim.rs) a moment after typing stops; nothing on a
    /// core without it (the call fails and the rows stay task and idea).
    private func readAim() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard feature == .capture, q.count >= 5, store.snapshot.isDataFolder else { aim = nil; aimFor = ""; return }
        try? await Task.sleep(for: .milliseconds(120))
        if Task.isCancelled { return }
        let root = store.folder
        let found: AimRead? = await Task.detached(priority: .userInitiated) {
            AimRead.read(try? SharedBackend.shared.call("captureAim", [("text", .string(q))], folder: root))
        }.value
        if Task.isCancelled { return }
        aim = found
        aimFor = q
    }

    /// Keeps the line in the Brain at its place (topics, place, the prompt it names), as the laptop's Capture does; Undo takes it out.
    private func fileAim(_ q: String) {
        if let line = aim?.stretch, aimFor == q {
            Task { [store] in _ = await StretchBoard.plan(line, store) }
            return
        }
        let root = store.folder
        let args: [(String, JSONValue)] = [("text", .string(q)), ("from", .string(SharedBackend.device ?? "ipad"))]
        do {
            let r = try SharedBackend.shared.call("captureAimFile", args, folder: root)
            let id: String? = r["item"]?["id"]?.string
            let label: String = r["aim"]?["label"]?.string ?? "your Brain"
            store.reload()
            var bar = NexusStore.Toast(message: StretchLine(aim: r["aim"])?.words ?? "Kept in \(label)")
            // its own undo calls (brainRemove, paperSet remove, the Read later bookmark off), run by captureUndo; an older core: the item
            var older: [JSONValue] = []
            if let id { older.append(JSONValue.array([JSONValue.string("brainRemove"), JSONValue.object([("id", JSONValue.string(id))])])) }
            let calls: JSONValue = r["undo"] ?? JSONValue.array(older)
            bar.action = NexusStore.ToastAction(label: "Undo", testId: "toast-undo-action") { [store] in
                let undo: JSONValue = .array([.object([("kind", .string("calls")), ("calls", calls)])])
                _ = try? SharedBackend.shared.call("captureUndo", [("undo", undo)], folder: root)
                store.reload()
            }
            store.toast = bar
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? "Couldn't keep that in your Brain")
        }
    }

    /// The line read the way the capture box reads it (NexusCore CaptureParse), and where it would land.
    private func taskLine(_ q: String) -> (CaptureParsed, CaptureLanding)? {
        guard store.snapshot.isDataFolder, !q.isEmpty else { return nil }
        let p = CaptureParse.parseLine(q, in: store.snapshot, today: store.today, plan: nil, commands: false)
        guard p.kind == .task, p.ok else { return nil }
        return (p, CaptureParse.land(p, in: store.snapshot))
    }

    /// A task from the line, as the capture box adds it (its subtasks too); the bar says where it went, with Undo. What it made, for
    /// the Claude chip: "the task “…” (id …, in …)"
    @discardableResult
    private func addTask(_ q: String) -> String? {
        guard let read = taskLine(q) else { return nil }
        let p: CaptureParsed = read.0
        let l: CaptureLanding = read.1
        guard let id = store.add(title: p.title, workstream: l.workstream?.id, due: p.facts.due, plan: p.facts.planEntries, key: p.facts.key,
                                 est: p.facts.est, extras: p.facts) else { return nil }
        for sub in p.subtasksToAdd {
            _ = store.add(title: sub.title, workstream: l.workstream?.id, parent: store.task(id), due: sub.facts.due, plan: sub.facts.planEntries,
                          key: sub.facts.key, est: sub.facts.est, extras: sub.facts)
        }
        return "the task “\(p.title)” (id \(id), in \(l.workstream?.name ?? "Inbox"))"
    }

    /// The Claude chip's words, and what "it" and "here" are (the laptop's askLine, nexus sortit.ts), to Nexus's Claude at once
    private func handToClaude(_ words: String, made: String?) {
        let line: String = made.map { "\(words)\n(“It” and “here” mean what the same capture just made: \($0).)" } ?? words
        afterClose { ClaudeChatSession.ask(words, prompt: line) }
    }

    private func featureItems(_ f: GoAnywhere.Feature, _ q: String) -> [Item] {
        var out: [Item] = []
        let writable = store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil
        func taskRow() {
            guard writable, let read = taskLine(q) else { return }
            let p: CaptureParsed = read.0
            let chips: [String] = CaptureParse.chips(p, landing: read.1, today: store.today).map { $0.kind == .ws ? "to " + $0.text : $0.text }
            out.append(Item(id: "fx:task", title: "Add the task “\(p.title)”", sub: chips.joined(separator: " · "), icon: "checklist", act: .addTask(q)))
        }
        func ideaRow() {
            guard writable, !q.isEmpty else { return }
            out.append(Item(id: "fx:idea", title: "Add “\(q)” to Roadmap", sub: "your list of asks and ideas", icon: "lightbulb", act: .addIdea(q)))
        }
        switch f {
        case .capture:
            // a line that starts with a place ("columbia P1 idea", "essay idea", "columbia sources") goes there and nowhere else
            // (a line that says "task:" or "idea:" stays that, whatever days it names)
            if let row = spendRow(q), !Ideas.captureKind(q, hasFacts: false).said { out.append(row) }
            if writable, let a = aim, aimFor == q, let line = a.stretch, !Ideas.captureKind(q, hasFacts: false).said {
                out.append(Item(id: "fx:aim", title: line.words, sub: a.placed, icon: "calendar.day.timeline.left", act: .fileAim(q)))
                break
            }
            if writable, let a = aim, aimFor == q, a.stretch == nil {
                let rest = a.rest.isEmpty ? "…" : a.rest
                out.append(Item(id: "fx:aim", title: "File “\(rest)” in \(a.label)", sub: a.placed, icon: a.target == "Research library" ? "books.vertical" : "tray.and.arrow.down", act: .fileAim(q)))
                break
            }
            var dated = false
            if let read = taskLine(q) {
                let facts: CaptureFacts = read.0.facts
                dated = !facts.plan.isEmpty || facts.due != nil || facts.est != nil
            }
            let guess = Ideas.captureKind(q, hasFacts: dated)
            if guess.kind == "idea" { ideaRow(); taskRow() } else { taskRow(); ideaRow() }
        case .tasks:
            let open: [NexusTask] = q.count >= 2 ? openTasks(q) : []
            let named = q.count >= 3 && open.contains { $0.title.lowercased().hasPrefix(q.lowercased()) }
            if !named { taskRow() }
            for t in open {
                out.append(Item(id: "x:" + t.id, title: t.title, sub: store.snapshot.workstream(of: t)?.name ?? "Inbox", icon: "circle", act: .task(t.id)))
            }
            if named { taskRow() }
            if q.isEmpty { out.append(Item(id: "fx:open", title: "Open Tasks", sub: "Nexus", icon: "checklist", act: .screen(.tasks))) }
        case .today:
            let list: [NexusTask] = store.planning.dayPlan(on: store.today).filter { !$0.isDone(on: store.today) }
            for t in list where q.isEmpty || GoAnywhere.score(q, "\(t.title) \(store.snapshot.workstream(of: t)?.name ?? "")") >= 0 {
                let parts: [String?] = [store.snapshot.workstream(of: t)?.name, t.est, t.due == store.today ? "due today" : nil]
                let bits: [String] = parts.compactMap { $0 }
                out.append(Item(id: "fx:tick:" + t.id, title: t.title, sub: bits.joined(separator: " · "), icon: "circle", act: .tick(t.id)))
            }
            if list.isEmpty { out.append(Item(id: "fx:open", title: "Nothing left on today's list", sub: "opens Today", icon: "sun.max", act: .screen(.today))) }
        case .timer:
            if let going = TimeTracker.shared.running.first, q.isEmpty || "stop".hasPrefix(q.lowercased()) {
                out.append(Item(id: "fx:stop", title: "Stop the timer: “\(TimeTracker.shared.title(going, in: store.snapshot))”", sub: going.goal.map { "a \($0) min focus" },
                                icon: "stop.circle", act: .stopTimer))
            }
            let (goal, words) = GoAnywhere.readTimer(q)
            let len: String = goal.map { "\($0) min " } ?? ""
            let lw = words.lowercased()
            let classes: [Workstream] = store.snapshot.workstreams.values.filter { !$0.finished }.sorted { $0.name < $1.name }
            // a class by its name, the start of it, or its first word ("spanish" for Spanish ab initio)
            let typed: [String] = lw.split(separator: " ").map(String.init)
            var subject: Workstream?
            if lw.count >= 3 {
                for w in classes {
                    let n: String = w.name.lowercased()
                    let first: String = n.split(separator: " ").first.map(String.init) ?? n
                    if lw.contains(n) || n.hasPrefix(lw) || (first.count >= 4 && typed.contains(first)) { subject = w; break }
                }
            }
            if q.isEmpty {
                out.append(Item(id: "fx:start", title: "Start a 25 min focus", sub: "or type what and how long: “physics 25m”", icon: "timer",
                                act: .startTimer("Focus", 25, nil)))
            } else if let w = subject {
                out.append(Item(id: "fx:start", title: "Start a \(len)timer on \(w.name)", sub: goal.map { "a focus session, \($0) min" } ?? "counts up until you stop it",
                                icon: "timer", dot: store.color(workstream: w.id), act: .startTimer(w.name, goal, w.id)))
            } else {
                out.append(Item(id: "fx:start", title: words.isEmpty ? "Start a \(len)focus" : "Start a \(len)timer: “\(words)”",
                                sub: goal.map { "a focus session, \($0) min" } ?? "counts up until you stop it", icon: "timer",
                                act: .startTimer(words.isEmpty ? "Focus" : words, goal, nil)))
            }
            if words.count >= 2 {
                for t in openTasks(words) {
                    out.append(Item(id: "fx:start:" + t.id, title: "Start a \(len)timer on “\(t.title)”", sub: store.snapshot.workstream(of: t)?.name ?? "Inbox",
                                    icon: "circle", act: .startTaskTimer(t.id, goal)))
                }
            }
        case .ideas:
            ideaRow()
            let found: [Idea] = q.count >= 2 ? GoAnywhere.best(ideas, q, limit: 8) { "\($0.title ?? "") \($0.text)" } : []
            for x in found {
                out.append(Item(id: "i:" + x.id, title: x.title ?? x.text, sub: x.topic.map { "Idea · \($0)" } ?? "Idea", icon: "lightbulb", act: .idea(x.id)))
            }
            if q.isEmpty { out.append(Item(id: "fx:open", title: "Open Roadmap", sub: "Nexus", icon: "lightbulb", act: .screen(.ideas))) }
        case .settings:
            // Settings' sections the words find, the way its own find field does (a typo forgiven); a tap opens Settings showing them
            let found: [SettingsFind.Section] = SettingsFind.found(q)
            for x in found {
                out.append(Item(id: "fx:set:" + x.key, title: x.name, sub: q.isEmpty ? "Settings" : "Settings · has “\(q)”", icon: "gearshape", act: .settingsFind(q)))
            }
            if found.isEmpty { out.append(Item(id: "fx:set:none", title: "No setting has “\(q)”", sub: "Open Settings", icon: "gearshape", act: .settingsFind(""))) }
        }
        // with the Claude chip: what the line makes (a task, or an idea), then Claude; with no line, the words go to Claude alone
        if parses, let a = claudeAsk {
            let words: String = a.trimmingCharacters(in: .whitespacesAndNewlines)
            let then: String = words.isEmpty ? "then Claude, with what you type after the chip" : "then Claude: “\(words.count > 50 ? String(words.prefix(49)) + "…" : words)”"
            out = out.filter { $0.id == "fx:task" || $0.id == "fx:idea" }.map { (x: Item) -> Item in
                var y: Item = x
                let was: String = x.sub ?? ""
                y.sub = was.isEmpty ? then : was + " · " + then
                return y
            }
            if q.isEmpty, !words.isEmpty {
                out.append(Item(id: "fx:claude", title: "Do it in Nexus: “\(words)”", sub: "Nexus’s Claude: each change shows, with Undo", icon: "sparkles", act: .claudeDo(words)))
            }
        }
        if let did, !out.isEmpty { out[0].head = did }
        if out.isEmpty { out.append(Item(id: "fx:hint", title: f.hint, icon: f.icon, act: .enterFeature(f))) }
        return out
    }

    /// A sheet that comes after this one waits for it to close (two sheets at once: the second never shows).
    private func afterClose(_ f: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            f()
        }
    }
}

extension View {
    /// On the iPad the box opens as a page-sized sheet (iOS 18), so the list keeps its width beside the preview.
    @ViewBuilder func goWideOnPad() -> some View {
        if #available(iOS 18.0, *), !Device.isPhone { self.presentationSizing(.page) } else { self }
    }
}

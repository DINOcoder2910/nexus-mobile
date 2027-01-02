import SwiftUI
import PhotosUI
import NexusCore

/// Add a task. The line is read as the laptop reads it (NexusCore's CaptureParse): "physics hw sheet by fri; q1-5 by thu on wed 45m"
/// is "physics hw sheet", due Friday, in the workstream its words name, with a subtask "q1-5" due Thursday, planned Wednesday, 45
/// minutes. A preview under the line shows what was read. The field buttons (workstream, deadline, planned day, ★, estimate) show
/// what the task will have, typed or picked; a value picked with them wins over the typed one, until a new one is typed. A typed
/// repeat, waiting on and #tags are written too. Return adds it and keeps the sheet open for the next one.
struct CaptureSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let start: NexusStore.CaptureStart
    /// for a place that keeps the task (a sticky note): opens as a task, closes on Add and says which task it made (id, title)
    var onAdded: ((String, String) -> Void)? = nil
    /// with `onAdded`: opens as a task. False (/capture in a text box) lets it read the words as Capture does
    var asTask = true

    @State private var title = ""
    /// the line as read, and where it lands (updated as it is typed)
    @State private var parsed = CaptureParsed(kind: .empty)
    @State private var landed: CaptureLanding?
    // what the buttons picked; each `...Picked` false = use the typed value (or the context's)
    @State private var workstream: String?
    @State private var workstreamPicked = false
    @State private var due: String?
    @State private var duePicked = false
    @State private var plan: String?
    @State private var planPicked = false
    @State private var key = false
    @State private var keyPicked = false
    @State private var est: String?
    @State private var estPicked = false
    /// the checklist whose items go in as subtasks (ChecklistSheets.swift)
    @State private var list: String?
    @State private var added: [String] = []
    @State private var pickingDue = false
    @State private var pickingPlan = false
    @FocusState private var focused: Bool
    // the Claude field ("claude" then Tab, or its chip; the laptop's Capture since Dec 15): what Claude should do with what the line
    // makes. Only the line is sorted; these words go to Claude with the task it made (captureApply `ask`)
    @State private var claudeAsk: String?
    @FocusState private var askFocused: Bool
    // Task or Idea: picked with the switch, else the line's own reading (Ideas.captureKind); a photo makes it an idea
    @State private var kindPick: String?
    @State private var photoItems: [PhotosPickerItem] = []
    /// the photos after the first (Dec 11 2026, papers from photos: a paper's pages and its markscheme in one capture); a photo
    /// taken or picked while there is one already joins them
    @State private var more: [UIImage] = []
    /// the photo comes from the camera, a document scan or the library (one menu by the line, Dec 10 2026: the one Capture box)
    @State private var snapping = false
    @State private var library = false
    @State private var opened = false
    /// the last sort's Undo, offered in the sheet too (the toast shows under the sheet); `undone` once pressed
    @State private var sortUndo: JSONValue?
    @State private var undone = false
    @State private var photo: UIImage?
    /// a photo of an answer to have marked (Study/RedPen)
    @State private var markingAnswer: RedPenAsk?
    // Capture to a project (Dec 10 2026, the laptop's too): the open projects, the last written to first; a pick by hand wins over
    // what the words say (projPicked: false = the words' reading; projPick nil then = not a project, to Ideas or the Brain)
    @State private var projects: [ProjChip] = []
    @State private var projPicked = false
    @State private var projPick: String?
    @State private var allProj = false
    @State private var saving = false
    /// the person whose "Waits for next time" chip was pressed away: it is an ordinary task then
    @State private var askOff: String?
    /// "wallet" was said and it isn't sure he means his Wallet: asked before anything is saved; the line he said No to
    @State private var walletAsk = false
    @State private var walletNo: String?
    /// why the Wallet didn't take it, said here: the app's own alert can't come up over this sheet
    @State private var walletProblem: String?
    /// a photo came from Photos or another app, so its original stays there
    @State private var fromElsewhere = false
    /// the last sort, for its Filed list: where each part went, Move it, Not what I meant (Dec 11 2026)
    @State private var filedOut: SortIt.Outcome?
    @State private var filedWords = ""
    @State private var fixing = false
    @State private var fixText = ""
    /// The line as days to work on something ("work on math ia next week", the laptop's captureAim; Stretches.swift), and the line it
    /// was read from
    @State private var stretch: StretchLine?
    @State private var stretchFor = ""
    /// The line as money spent ("lunch 1200 yen"), read with it: logged in Money › Spending, not made a task (Sources/Money/SpendIn.swift)
    @State private var spend: Spending.Reading?
    /// the photo as a receipt, in Spending's form
    @State private var receipt: SpendDraft?
    @State private var spendPage: Spending.Page?
    /// the box opens with the caret in it, which also brings it up from under the keyboard and the box at the sheet's foot
    @State private var fixFocused = false
    struct ProjChip: Identifiable, Equatable { let id: String; let name: String; let last: String }
    private static let projChips = 6
    /// the last written to first, then by name
    private static func lastFirst(_ a: ProjChip, _ b: ProjChip) -> Bool {
        if a.last != b.last { return a.last > b.last }
        return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
    }
    /// "Goes to paper_binder’s log with the photo. Its Claude sees it there."
    private func goesToProject(_ name: String) -> Text {
        let rest: String = photo == nil ? "’s log. Its Claude sees it there." : "’s log with the photo. Its Claude sees it there."
        let lead: Text = Text("Goes to ")
        let named: Text = Text(name).fontWeight(.semibold).foregroundColor(Kit.ink)
        return lead + named + Text(rest)
    }

    var parent: NexusTask? { store.task(start.parent) }

    // MARK: task or idea

    /// a subtask is always a task
    private var canIdea: Bool { parent == nil }
    private var hasFacts: Bool { parsed.kind == .task && (parsed.facts.due != nil || !parsed.facts.planEntries.isEmpty || parsed.facts.est != nil || parsed.facts.ask != nil || askOff != nil) }
    private var guess: Ideas.CaptureKind { Ideas.captureKind(title, hasFacts: hasFacts) }
    /// Since Dec 10 2026 Claude sorts every line (his ask: "use Claude every time to look at what I'm saying"), unless "task:" /
    /// "idea:" was typed or a kind picked; a photo too, unless Idea is picked
    private var kind: String {
        // a meeting's Capture is always sorted with the meeting (Claude reads it beside the recording)
        if kindPick == "sort" || start.recording != nil { return "sort" }
        if photo != nil { return kindPick == "idea" ? "idea" : "sort" }
        // (a checklist picked says it: its items go under a task)
        if kindPick == nil && list != nil { return "task" }
        return kindPick ?? (guess.said ? guess.kind : "sort")
    }
    /// sorted because nothing said otherwise
    private var auto: Bool { kind == "sort" && kindPick == nil }
    private var hasWords: Bool { photo != nil || !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var isIdea: Bool { canIdea && kind == "idea" && hasWords }
    /// Sort it: Claude files it (SortIt.run, the laptop's sortit.ts): a task, an event, an idea, a project's log, a change, a job
    private var isSort: Bool { canIdea && kind == "sort" && hasWords }
    /// (Keep left the sheet Dec 10 2026, his call: Sort it keeps in the Brain what belongs there)
    private var isNote: Bool { isIdea || isSort }
    /// the note's words: the line without a typed "idea:"
    private var noteWords: String { guess.kind == "idea" ? guess.text : title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var toProj: Ideas.CaptureProject {
        // (a line sorted by default with a day or time read in it is left to Claude, which knows the projects too)
        isNote && !(auto && hasFacts) ? Ideas.captureProject(noteWords, projects: projects.map { (id: $0.id, name: $0.name) }) : Ideas.CaptureProject(project: nil, ask: false)
    }
    /// the project it goes to: picked, else the one its words name
    private var proj: ProjChip? {
        guard isNote, let id = projPicked ? projPick : toProj.project else { return nil }
        return projects.first { $0.id == id }
    }
    private var askProj: Bool { isNote && proj == nil && !projPicked && toProj.ask && !projects.isEmpty }
    /// A line that can plan days: typed here with nothing said about what it is ("task:", a kind or a project picked, a photo, a meeting)
    private var canStretch: Bool { canIdea && kindPick == nil && list == nil && !guess.said && photo == nil && start.recording == nil && !projPicked }
    /// "add to wallet", in the line or in the Claude field: it goes to the Wallet and nowhere else (Sources/Wallet/WalletIn.swift). Asked
    /// before anything that files, plans or sends the line.
    private var wallet: WalletCatch.Says {
        let ask = claudeAsk ?? ""
        switch (WalletCatch.read(title), WalletCatch.read(ask)) {
        case (.yes(let a), .yes(let b)): return .yes([a, b].filter { !$0.isEmpty }.joined(separator: "\n"))
        case (.yes(let a), _): return .yes([a, ask.trimmingCharacters(in: .whitespacesAndNewlines)].filter { !$0.isEmpty }.joined(separator: "\n"))
        case (_, .yes(let b)): return .yes([lineWords, b].filter { !$0.isEmpty }.joined(separator: "\n"))
        case (.no, .no): return .no
        default: return .maybe
        }
    }
    private var toWallet: Bool { if case .yes = wallet { return true } else { return false } }
    private var lineWords: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// what it will plan, once the line is read
    private var planning: StretchLine? { canStretch && stretchFor == lineWords ? stretch : nil }
    /// what it will log, once the line is read
    private var spending: Spending.Reading? { canStretch && stretchFor == lineWords ? spend : nil }
    private var canAdd: Bool { toWallet || isNote || (parsed.kind == .task && parsed.ok) }

    /// Task | Idea, over the card
    private var kindSwitch: some View {
        Picker("Sort it, task or idea", selection: Binding(get: { kind }, set: { k in kindPick = k; if k == "task" { photo = nil; photoItems = []; more = [] } })) {
            Label("Sort it", systemImage: "sparkles").tag("sort")
            Label("Task", systemImage: "checkmark").tag("task")
            Label("Idea", systemImage: "lightbulb").tag("idea")
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 400)
        .accessibilityIdentifier("capture-kind")
    }

    /// What a line that plans days will be: a bar across them, nothing to tick each day.
    private func stretchCard(_ s: StretchLine) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(s.words).font(.nx(size: 18, .semibold)).foregroundStyle(Kit.ink)
                .accessibilityIdentifier("capture-stretch")
            Text("A bar across those days in the Planner and the Calendar, and a line on Today. Pick Task to make it a task.")
                .font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.page, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Kit.line))
        .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
    }

    private func spendCard(_ r: Spending.Reading) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Spending.words(r)).font(.nx(size: 18, .semibold)).foregroundStyle(Kit.ink).monospacedDigit()
                .accessibilityIdentifier("capture-spend")
            Text("Logged in Money › Spending. Pick Task to make it a task.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.page, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Kit.line))
        .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
    }

    private func addSpend(_ words: String) {
        saving = true
        let said: String = spending.map { Spending.words($0) } ?? words
        Task { @MainActor in
            let done: Bool = await SpendIn.log(words, store, leave: { dismiss() })
            saving = false
            guard done else { return }
            added.append(said)
            title = ""
            focused = true
        }
    }

    /// The photo is a receipt: read on this device and put in Spending's form, with the lists its pickers need.
    private func openReceipt(_ img: UIImage) {
        let folder = store.folder
        Task { @MainActor in
            let v = await Task.detached(priority: .userInitiated) { try? SharedBackend.shared.call("spending", [], folder: folder) }.value
            spendPage = v.flatMap { Spending.page($0) }
            receipt = SpendDraft(picture: img, today: store.today)
        }
    }

    private func readStretch(_ words: String) async {
        let found: StretchLine? = await StretchBoard.line(words, store)
        let paid: Spending.Reading? = await SpendIn.read(.capture, words, store)
        guard words == lineWords else { return }
        spend = paid
        stretch = found
        stretchFor = words
    }

    private func addStretch(_ s: StretchLine) {
        saving = true
        Task { @MainActor in
            let done: Bool = await StretchBoard.plan(s, store)
            saving = false
            guard done else { return }
            added.append(s.words)
            title = ""
            focused = true
        }
    }

    /// The idea that will be added: its words, the photo, where it goes.
    private var ideaCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if toWallet {
                    Label("Goes in your Wallet", systemImage: "lock").foregroundStyle(Kit.ink).accessibilityIdentifier("capture-wallet")
                } else {
                    Text(isSort ? "Claude sorts" : "Add an idea").font(.nx(.subheadline)).foregroundStyle(Kit.faint)
                    Text(guess.kind == "idea" ? guess.text : title.trimmingCharacters(in: .whitespacesAndNewlines)).foregroundColor(Kit.ink)
                }
            }
            .font(.nx(size: 18, .semibold))
            if let photo {
                ZStack(alignment: .topTrailing) {
                    Image(uiImage: photo).resizable().scaledToFill()
                        .frame(width: 160, height: 110).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Button { self.photo = nil; photoItems = []; more = [] } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Kit.muted)
                            .frame(width: 24, height: 24).background(.thinMaterial, in: Circle())
                    }
                    .buttonStyle(.plain).padding(5).accessibilityLabel(more.isEmpty ? "Take the photo off" : "Take the photos off")
                }
                .overlay(alignment: .bottomLeading) {
                    if !more.isEmpty {
                        Text("+\(more.count)").font(.nx(.caption, .semibold)).foregroundStyle(Kit.ink)
                            .padding(.horizontal, 7).padding(.vertical, 3).background(.thinMaterial, in: Capsule()).padding(6)
                            .accessibilityLabel("\(more.count + 1) photos")
                            .accessibilityIdentifier("capture-photo-count")
                    }
                }
                .accessibilityIdentifier("capture-photo")
                if more.isEmpty && store.snapshot.isDataFolder && start.recording == nil && !toWallet {
                    Button { openReceipt(photo) } label: { Label("It’s a receipt", systemImage: "yensign.circle").frame(minHeight: 30) }
                        .softButton()
                        .accessibilityIdentifier("capture-receipt")
                }
            }
            if toWallet {
                Text("Locked at once, and kept nowhere else. Claude doesn’t see it.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                if saving { ProgressView().controlSize(.small) }
                if let walletProblem { Text(walletProblem).font(.nx(.footnote)).foregroundStyle(Theme.late).accessibilityIdentifier("capture-wallet-problem") }
            } else if let proj {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    goesToProject(proj.name)
                        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    Spacer(minLength: 4)
                    Button("Not a project") { projPicked = true; projPick = nil }
                        .font(.nx(.footnote)).accessibilityIdentifier("capture-project-off")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("capture-project")
            } else if askProj {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Which project is it for?").font(.nx(.footnote)).fontWeight(.semibold).foregroundColor(Kit.ink)
                    Text(isSort ? "Or Add lets Claude sort it." : "Or Add puts it on Roadmap.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(allProj ? projects : Array(projects.prefix(Self.projChips))) { p in
                                Button(p.name) { projPicked = true; projPick = p.id }
                                    .font(.nx(.footnote)).foregroundStyle(Kit.ink)
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Kit.line.opacity(0.6), in: Capsule())
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("capture-project-\(p.id)")
                            }
                            if !allProj && projects.count > Self.projChips {
                                Button("\(projects.count - Self.projChips) more") { allProj = true }
                                    .font(.nx(.footnote)).padding(.horizontal, 10).padding(.vertical, 5)
                                    .accessibilityIdentifier("capture-project-more")
                            }
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("capture-ask-project")
            } else {
                HStack(spacing: 8) {
                    if isSort && saving { ProgressView().controlSize(.small) }
                    Text(noteLine)
                        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(isSort ? (start.recording != nil ? "capture-meeting" : "capture-sort") : "capture-idea-line")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.page, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Kit.line))
        .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("capture-idea")
    }
    private var noteLine: String {
        if isSort {
            if saving { return "Claude is sorting it…" }
            if start.recording != nil { return "Claude sorts it and keeps it with “\(start.recordingTitle)” too, so its page shows it. One Undo." }
            return "Claude sorts it: a task, an event, an idea, a project’s log, a change to what’s there, a job for Claude Code or your Brain. One Undo."
        }
        return photo == nil ? "Goes to Roadmap. Claude sorts it into a topic." : "Goes to Roadmap with the photo (kept in Capture). Claude sorts it into a topic."
    }

    /// the workstream of the place the sheet was opened from
    var context: String? { parent?.workstream ?? start.workstream }

    // MARK: what the task will have

    var effWorkstream: String? { workstreamPicked ? workstream : (landed?.workstream?.id ?? context) }
    var effDue: String? { duePicked ? due : parsed.facts.due }
    var effPlan: [PlanEntry] {
        if planPicked { return plan.map { [PlanEntry(day: $0)] } ?? [] }
        if parsed.kind == .task { return parsed.facts.planEntries }
        return start.plan.map { [PlanEntry(day: $0)] } ?? []
    }
    var effKey: Bool { keyPicked ? key : parsed.facts.key }
    var effEst: String? { estPicked ? est : parsed.facts.est }
    /// whom it waits for, unless the chip was pressed away
    var effAsk: String? { askOff == nil ? parsed.facts.ask : nil }
    var estOptions: [String] {
        let base = ["15m", "30m", "45m", "1h", "1h30", "2h", "3h"]
        if let e = effEst, !base.contains(e) { return base + [e] }
        return base
    }

    var body: some View {
        NavigationStack {
            page
            .modifier(ChecklistLeaves(kind: kindPick, photo: photo != nil, picked: $list))
            .fullScreenCover(isPresented: $snapping) {
                SnapCamera { image in
                    snapping = false
                    if let image { addPhoto(image) }
                    focused = true
                }
                .ignoresSafeArea()
            }
            .task(id: title) {
                try? await Task.sleep(for: .milliseconds(120))
                if !Task.isCancelled && canStretch && wallet == .no { await readStretch(lineWords) }
            }
            .photosPicker(isPresented: $library, selection: $photoItems, maxSelectionCount: 30, matching: .images)
            .sheet(item: $receipt) { d in
                SpendSheet(start: d, categories: spendPage?.categories ?? [], trips: spendPage?.trips ?? [], currencies: Spending.currencies("", spendPage)) {
                    photo = nil
                    added.append("The receipt, in Spending")
                }
                .environment(store)
            }
            .walletCovered(toWallet)
            .walletAsk($walletAsk) { yes in
                if yes { keepInWallet(lineWords) } else { walletNo = title; addIt() }
            }
            .onChange(of: title) {
                reparse()
                walletProblem = nil
                if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && photo == nil { kindPick = onAdded != nil && asTask ? "task" : nil; projPicked = false; projPick = nil }
            }
            .onChange(of: photoItems) {
                let items = photoItems
                guard !items.isEmpty else { return }
                photoItems = []
                fromElsewhere = true
                Task {
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) { addPhoto(img) }
                        else { store.problem = "Couldn't read that photo." }
                    }
                }
            }
        }
    }

    // apart from the body: with every box, sheet and onChange in one chain the Mac's compiler can run past its time (docs/ci-lessons.md)
    private var page: some View {
            ScrollView {
                ScrollViewReader { slide in
                VStack(alignment: .leading, spacing: 14) {
                    if canIdea && !toWallet && start.recording == nil && (!title.isEmpty || photo != nil) { kindSwitch }
                    if toWallet { ideaCard } else if let spending { spendCard(spending) } else if let planning { stretchCard(planning) } else if isNote { ideaCard } else {
                        card
                        fields
                    }
                    if !isNote && !toWallet && (pickingDue || pickingPlan) { picker }
                    if let f = filedOut, !undone { filedBlock(f).id("filed") }
                    if !added.isEmpty || undone {
                        VStack(alignment: .leading, spacing: 6) {
                            if !added.isEmpty { Text("Added").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted) }
                            ForEach(added, id: \.self) { Label($0, systemImage: "checkmark").font(.nx(.callout)).foregroundStyle(Kit.muted) }
                            if let u = sortUndo, filedOut == nil {
                                Button("Undo the last one") { takeBack(u) }
                                    .font(.nx(.callout, .semibold)).accessibilityIdentifier("capture-undo")
                            } else if undone {
                                Text("Taken back.").font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("capture-undone")
                            }
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20)
                // where it was filed, and its Undo and Not what I meant, come into view above the box and the keyboard
                .onChange(of: filedOut == nil) { _, none in if !none { withAnimation(.snappy) { slide.scrollTo("filed", anchor: .bottom) } } }
                .onChange(of: fixFocused) { _, on in if on { withAnimation(.snappy) { slide.scrollTo("filed", anchor: .bottom) } } }
                }
            }
            .background(Kit.page)
            // every add's bar (Added.swift: where it went, Undo) shows over the sheet, not under it, and above the box he types in; what
            // Claude just sorted stands under Filed with its own Undo, so its bar isn't said a second time
            .overlay(alignment: .bottom) {
                if filedOut == nil || store.toast?.action?.testId != "toast-sort-undo" { UndoBar().animation(.snappy, value: store.toast) }
            }
            .modifier(OwnsUndoBar())
            .safeAreaInset(edge: .bottom, spacing: 0) { inputBar }
            .navigationTitle(start.recording != nil ? "Capture for \(start.recordingTitle)" : parent != nil ? "New subtask" : isIdea ? "New idea" : "Capture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(added.isEmpty && !undone && filedOut == nil ? "Cancel" : "Close") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add", action: addIt).disabled(!canAdd) }
            }
            .onAppear {
                if title.isEmpty, let text = start.text { title = text }
                if photo == nil, let d = start.photo, let img = UIImage(data: d) { photo = img; fromElsewhere = true }
                if onAdded != nil && asTask { kindPick = "task" }
                reparse()
                // the Action button's Capture anything, Go's Photo and the +'s Photo open on the camera; else the keyboard is up
                if start.camera && !opened && UIImagePickerController.isSourceTypeAvailable(.camera) { snapping = true } else { focused = true }
                opened = true
                if parent == nil { loadProjects() }
            }
    }

    // MARK: the line, and what was read

    /// The line at the bottom, as the laptop's capture bar: a plus, the words, and the round Add.
    /// "claude" at the end of the line: Tab (or the chip) opens the Claude field
    private var claudeTab: Bool {
        parent == nil && claudeAsk == nil && title.range(of: #"(^|\s)claude\s*$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private func openAsk() {
        title = title.replacingOccurrences(of: #"\s*claude\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
        if claudeAsk == nil { claudeAsk = "" }
        askFocused = true
    }

    private var inputBar: some View {
        VStack(spacing: 0) {
            if claudeAsk != nil { askBar }
            lineBar
        }
    }

    private var askBar: some View {
        HStack(spacing: 8) {
            Label("Claude", systemImage: "sparkles").font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.claude)
            TextField("What Claude should do with it: “a subtask check doppler effect with Khan Academy links”", text: Binding(get: { claudeAsk ?? "" }, set: { if claudeAsk != nil { claudeAsk = $0 } }), axis: .vertical)
                .font(.nx(size: 16))
                .lineLimit(1...3)
                .focused($askFocused)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit(addIt)
                .accessibilityIdentifier("capture-ask-field")
            Button { claudeAsk = nil; focused = true } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Kit.faint) }
                .buttonStyle(.borderless)
                .accessibilityLabel("Close the Claude field")
                .accessibilityIdentifier("capture-ask-close")
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(Kit.page, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.claude.opacity(0.45), lineWidth: 1.5))
        .padding(.horizontal, 16).padding(.top, 6)
    }

    private var lineBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            if canIdea {
                Menu {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { snapping = true } label: { Label("Take a photo", systemImage: "camera") }
                            .accessibilityIdentifier("capture-camera")
                    }
                    if ScanCamera.isSupported {
                        Button {
                            ScanCamera.present(from: nil) { pages in if let page = SortIt.stitch(pages) { addPhoto(page) } }
                        } label: { Label("Scan a page", systemImage: "doc.viewfinder") }
                            .accessibilityIdentifier("capture-scan")
                    }
                    Button { library = true } label: { Label(photo == nil ? "Choose photos" : "Add photos", systemImage: "photo.on.rectangle") }
                        .accessibilityIdentifier("capture-library")
                    Button { markingAnswer = RedPenAsk() } label: { Label("Mark my answer", systemImage: "checkmark.seal") }
                        .accessibilityIdentifier("capture-redpen")
                } label: {
                    Image(systemName: "camera").font(.system(size: 16, weight: .medium)).foregroundStyle(Kit.muted).frame(width: 30, height: 38)
                }
                .accessibilityLabel("Add a photo")
                .accessibilityIdentifier("capture-photo-pick")
                .sheet(item: $markingAnswer) { RedPenPhotoSheet(ask: $0) }
            } else {
                Image(systemName: "plus").font(.system(size: 15, weight: .medium)).foregroundStyle(Kit.faint).padding(.bottom, 9)
            }
            TextField(parent == nil ? "Anything, Claude sorts it: “chem lab report by fri”, “dentist sat 4pm”, “task: …”" : "Subtask", text: $title, axis: .vertical)
                .font(.nx(size: 18))
                .lineLimit(1...4)
                .focused($focused)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit(addIt)
                .onKeyPress(.tab) { if claudeTab { openAsk(); return .handled }; return .ignored }
                .padding(.vertical, 7)
                .accessibilityIdentifier("capture-field")
                // (a box of several lines takes Return as a new line, whatever its key says: the ✓ key adds, as it promises)
                .onChange(of: title) { was, now in
                    let same = zip(was, now).prefix { $0.0 == $0.1 }.count
                    guard now.count == was.count + 1, now.dropFirst(same).first == "\n" else { return }
                    title = was
                    if canAdd { addIt() }
                }
            if claudeTab {
                Button(action: openAsk) {
                    Label("Claude", systemImage: "sparkles").font(.nx(.caption, .semibold)).foregroundStyle(Theme.claude)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(Theme.claudeTint, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.bottom, 7)
                .accessibilityLabel("Words for Claude")
                .accessibilityIdentifier("capture-claude-tab")
            }
            Button(action: addIt) {
                Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(canAdd ? Theme.accent : Kit.faint, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canAdd)
            .accessibilityLabel("Add it")
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 8)
        .background(Kit.page, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.accent.opacity(focused ? 0.55 : 0.2), lineWidth: 1.5))
        .shadow(color: .black.opacity(0.08), radius: 10, y: 2)
        .padding(.horizontal, 16).padding(.bottom, 10).padding(.top, 6)
        .background(Kit.page.opacity(0.94))
    }

    /// The line with what it set lit up: deadlines and planned days amber, the rest on a tone, a dropped time struck through.
    private var lit: Text {
        let chars = Array(title)
        var spans = parsed.spans.filter { $0.start >= 0 && $0.end <= chars.count && $0.start < $0.end }.sorted { $0.start < $1.start }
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
        return out
    }

    /// What will be added: the title, the chips of what it read, its subtasks, the warnings, and where it goes.
    @ViewBuilder
    private var card: some View {
        let main = chips
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(parent.map { "Under “\($0.text)”" } ?? "Add a task").font(.nx(.subheadline)).foregroundStyle(Kit.faint)
                if parsed.kind == .task && parsed.ok {
                    (effKey ? Text("★ ").foregroundColor(Theme.key) : Text(""))
                        + Text(parsed.title).foregroundColor(Kit.ink)
                }
            }
            .font(.nx(size: 18, .semibold))
            if title.isEmpty {
                Text("Type a task the way you'd say it: “physics sheet by fri 45m”, “email Ms Chen on mon 4pm”, “lab ★”. A “;” starts a subtask.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
            } else {
                lit.font(.nx(.callout)).padding(.horizontal, 10).padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityIdentifier("capture-lit")
            }
            if !main.isEmpty {
                FlowRow(spacing: 6) { ForEach(Array(main.enumerated()), id: \.offset) { _, c in chipView(c) } }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("capture-chips")
            }
            if list != nil { CaptureChecklistChip(picked: $list) }
            ForEach(Array(parsed.subtasksToAdd.enumerated()), id: \.offset) { _, s in
                HStack(spacing: 8) {
                    Circle().strokeBorder(Kit.faint, lineWidth: 1.5).frame(width: 11, height: 11)
                    Text(s.title).font(.nx(.callout)).foregroundStyle(Kit.ink)
                    let extra = subChips(s).map(\.text).joined(separator: " · ")
                    if !extra.isEmpty { Text("· " + extra).font(.nx(.callout)).foregroundStyle(Kit.faint) }
                }
            }
            ForEach(Array(warnings.enumerated()), id: \.offset) { _, w in
                Label(w, systemImage: "questionmark.circle").font(.nx(.footnote)).foregroundStyle(Theme.soon)
            }
            if parent == nil && parsed.kind == .task { goesTo }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.page, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Kit.line))
        .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
        .animation(Kit.snap, value: parsed)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("capture-preview")
    }

    /// What the line said that needs a look.
    private var warnings: [String] {
        guard parsed.kind == .task else { return [] }
        return parsed.flags.compactMap { f in
            switch f.code {
            case .timeDropped: return "\(f.text ?? f.time ?? "The time") left out: a deadline is a whole day (use “on” to plan a time)"
            case .pastDate: return "\(f.text ?? "That date") is before today"
            case .ambiguous: return "“\(f.text ?? "")” kept as a word: say “by \(f.text ?? "")” for the day"
            case .noTitle: return nil
            }
        }
    }

    /// "Goes to Chemistry HL  classes/chemistry/tasks.yaml", and the other places it could go.
    private var goesTo: some View {
        let ws = effWorkstream
        let file = store.workstream(ws)?.tasksFile ?? "inbox.yaml"
        let others = (landed?.alternatives ?? []).filter { $0?.id != ws }.prefix(3)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { goesWords(ws, file); Spacer(minLength: 8); alternatives(Array(others)) }
            VStack(alignment: .leading, spacing: 6) { goesWords(ws, file); alternatives(Array(others)) }
        }
        .font(.nx(.footnote))
    }

    private func goesWords(_ ws: String?, _ file: String) -> some View {
        (Text("Goes to ").foregroundColor(Kit.muted) + Text(store.workstream(ws)?.name ?? "Inbox").foregroundColor(Kit.ink).fontWeight(.semibold)
            + Text("  " + file).foregroundColor(Kit.faint))
            .lineLimit(1)
            .accessibilityIdentifier("capture-goes")
    }

    private func alternatives(_ list: [Workstream?]) -> some View {
        HStack(spacing: 10) {
            ForEach(Array(list.enumerated()), id: \.offset) { _, w in
                Button(w?.name ?? "Inbox") { workstream = w?.id; workstreamPicked = true }
                    .foregroundStyle(Kit.muted).buttonStyle(.plain)
            }
        }
    }

    // MARK: the field buttons

    private var fields: some View {
        FlowRow(spacing: 8) {
            if parent == nil {
                Menu {
                    Picker("Workstream", selection: Binding(get: { effWorkstream }, set: { workstream = $0; workstreamPicked = true })) {
                        Text("Inbox").tag(String?.none)
                        ForEach(store.snapshot.groups) { g in
                            Section(g.label) {
                                ForEach(store.snapshot.workstreams(in: g).filter { !$0.finished || $0.id == effWorkstream }) { w in
                                    Text(w.name).tag(Optional(w.id))
                                }
                            }
                        }
                    }
                } label: { fieldLabel(store.workstream(effWorkstream)?.name ?? "Inbox", icon: "folder", on: effWorkstream != nil, dot: store.color(workstream: effWorkstream)) }
            }
            dayMenu("Deadline", icon: "flag", value: Binding(get: { effDue }, set: { due = $0; duePicked = true }), picking: $pickingDue, other: $pickingPlan)
            dayMenu("Planned", icon: "calendar", value: Binding(get: { effPlan.first?.day }, set: { plan = $0; planPicked = true }), picking: $pickingPlan, other: $pickingDue)
            Button { key = !effKey; keyPicked = true } label: { fieldLabel(effKey ? "★ Key date" : "☆ Key date", icon: nil, on: effKey, tint: Theme.key) }
                .buttonStyle(.plain)
            Menu {
                Picker("Estimate", selection: Binding(get: { effEst }, set: { est = $0; estPicked = true })) {
                    Text("None").tag(String?.none)
                    ForEach(estOptions, id: \.self) { Text($0).tag(Optional($0)) }
                }
            } label: { fieldLabel(effEst ?? "Estimate", icon: "clock", on: effEst != nil) }
            CaptureChecklistMenu(picked: $list) { fieldLabel(list ?? "Checklist", icon: "checklist", on: list != nil) }
        }
    }

    private func fieldLabel(_ text: String, icon: String?, on: Bool, dot: Color? = nil, tint: Color = Theme.accent) -> some View {
        HStack(spacing: 6) {
            if let dot, on { SubjectDot(color: dot, size: 7) } else if let icon { Image(systemName: icon).font(.system(size: 12)) }
            Text(text).lineLimit(1)
        }
        .font(.nx(.subheadline, on ? .medium : .regular))
        .foregroundStyle(on ? (dot ?? tint) : Kit.muted)
        .padding(.horizontal, 12).frame(height: 32)
        .background(on ? (dot ?? tint).opacity(0.13) : Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func dayMenu(_ label: String, icon: String, value: Binding<String?>, picking: Binding<Bool>, other: Binding<Bool>) -> some View {
        let today = store.today
        return Menu {
            Button("None") { value.wrappedValue = nil; picking.wrappedValue = false }
            Button("Today") { value.wrappedValue = today }
            Button("Tomorrow") { value.wrappedValue = Days.add(today, 1) }
            Button("Pick a day…") { other.wrappedValue = false; picking.wrappedValue = true; if value.wrappedValue == nil { value.wrappedValue = Days.add(today, 1) } }
        } label: {
            fieldLabel(value.wrappedValue.map { label + " " + Days.relative($0, today: today) } ?? label, icon: icon, on: value.wrappedValue != nil,
                       tint: label == "Deadline" ? Theme.soon : Theme.accent)
        }
    }

    @ViewBuilder
    private var picker: some View {
        let due = pickingDue
        let value = due ? Binding(get: { effDue }, set: { self.due = $0; duePicked = true }) : Binding(get: { effPlan.first?.day }, set: { plan = $0; planPicked = true })
        if let v = value.wrappedValue {
            DatePicker(due ? "Deadline" : "Planned", selection: Binding(get: { Days.date(v) ?? Date() }, set: { value.wrappedValue = Days.iso($0) }), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .padding(10)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    /// The chips for what the line says, with the buttons' picks in place of the typed values.
    private var chips: [CaptureChip] {
        guard parsed.kind == .task else { return [] }
        var shown = parsed
        shown.facts.due = effDue
        shown.facts.plan = effPlan.map(\.raw)
        shown.facts.key = effKey
        shown.facts.est = effEst
        shown.facts.ask = effAsk
        var out = CaptureParse.chips(shown, landing: parent == nil ? landed : nil, today: store.today)
        if workstreamPicked, let i = out.firstIndex(where: { $0.kind == .ws }) {
            out[i].workstream = workstream
            out[i].text = store.workstream(workstream)?.name ?? "Inbox"
            out[i].tail = ""
        }
        return out
    }

    private func subChips(_ s: CaptureSubtask) -> [CaptureChip] {
        var p = CaptureParsed(kind: .task)
        p.ok = s.ok; p.title = s.title; p.facts = s.facts; p.flags = s.flags
        return CaptureParse.chips(p, landing: nil, today: store.today)
    }

    /// A chip as the laptop's preview draws it: the subject outlined in its colour ("from “chem”" when guessed), a deadline amber.
    @ViewBuilder
    private func chipView(_ c: CaptureChip) -> some View {
        if c.kind == .ask {
            Button { withAnimation(Kit.snap) { askOff = parsed.facts.ask?.lowercased() } } label: { chipFace(c).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(c.text)
                .accessibilityHint("Press to keep it as an ordinary task")
                .accessibilityIdentifier("capture-ask-chip")
        } else {
            chipFace(c)
        }
    }

    @ViewBuilder
    private func chipFace(_ c: CaptureChip) -> some View {
        let tone: Color = {
            switch c.kind {
            case .ws: return store.color(workstream: c.workstream)
            case .due, .key: return c.kind == .key ? Theme.key : Theme.soon
            case .plan: return Theme.accent
            default: return Kit.muted
            }
        }()
        HStack(spacing: 5) {
            if c.kind == .ws { SubjectDot(color: tone, size: 7) }
            Text(c.kind == .dropped ? c.text + " left out" : c.text).fontWeight(c.kind == .ws ? .semibold : .regular)
            if !c.tail.isEmpty { Text(c.tail).foregroundStyle(Kit.faint) }
            if c.kind == .ask { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(Kit.faint) }
        }
        .font(.nx(.subheadline))
        .foregroundStyle(tone)
        .strikethrough(c.kind == .dropped)
        .padding(.horizontal, 10).frame(height: 30)
        .background(c.kind == .ws ? Color.clear : tone.opacity(c.kind == .est || c.kind == .tag || c.kind == .subs || c.kind == .every || c.kind == .waiting || c.kind == .ask || c.kind == .dropped ? 0.10 : 0.13),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(c.kind == .ws ? tone : .clear, lineWidth: 1.5))
    }

    // MARK: reading the line

    private func reparse() {
        let old = parsed
        let oldTag = landed?.how == .tag ? landed?.workstream?.id : nil
        // a leading / or > is part of the title here: the iPad has no Claude panel or command palette
        // a typed "task:" is read without it (blanked, so the lit parts keep their places in the line)
        let said = Ideas.captureKind(title, hasFacts: false)
        var line = title
        if said.said && said.kind == "task" {
            let trimmedEnd = String(title.reversed().drop { $0.isWhitespace }.reversed())
            let lead = max(0, trimmedEnd.count - said.text.count)
            line = String(repeating: " ", count: lead) + String(title.dropFirst(lead))
        }
        let p = CaptureParse.parseLine(line, in: store.snapshot, today: store.today, plan: start.plan, commands: false)
        let l = CaptureParse.land(p, in: store.snapshot, context: context)
        // typing a new value after picking one wins, as on the laptop (a workstream only by a #tag, not by a guess from the words)
        if let d = p.facts.due, d != old.facts.due { duePicked = false }
        let typedPlan = p.spans.contains { $0.part == 0 && ($0.kind == .plan || $0.kind == .time) }
        if typedPlan && p.facts.plan != old.facts.plan { planPicked = false }
        if let e = p.facts.est, e != old.facts.est { estPicked = false }
        if p.facts.key && !old.facts.key { keyPicked = false }
        if askOff != nil, p.facts.ask?.lowercased() != askOff { askOff = nil }
        if l.how == .tag, l.workstream?.id != oldTag { workstreamPicked = false }
        parsed = p
        landed = l
    }

    // MARK: adding

    /// A photo taken, scanned or picked: the first is the capture's photo, the next ones join it (a paper's pages).
    private func addPhoto(_ img: UIImage) {
        if photo == nil { photo = img } else { more.append(img) }
    }

    /// The photos after the first when they didn't go to the question bank with it (an idea, a project's log and the Brain keep
    /// one photo): into Drop, so none is lost; the words that say so.
    private func extrasToDrop(_ imgs: [UIImage]) -> String? {
        guard !imgs.isEmpty else { return nil }
        let dir = store.folder.appendingPathComponent(DropFolder.folder, isDirectory: true)
        var touched: [String] = []
        for img in imgs {
            guard let data = img.jpegData(compressionQuality: 0.88) else { continue }
            var name = "Photo \(DropRow.stampName()).jpg"
            var n = 2
            while FileManager.default.fileExists(atPath: dir.appendingPathComponent(name).path) { name = "Photo \(DropRow.stampName()) \(n).jpg"; n += 1 }
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try FolderAccess.writeData(dir.appendingPathComponent(name), data)
                touched.append(DropFolder.folder + "/" + name)
            } catch { continue }
        }
        guard !touched.isEmpty else { return nil }
        store.didWrite(listChanged: true, touched: touched)
        AppServices.sync.wake(touched: touched)
        return touched.count == 1 ? "The other photo is in Drop" : "The other \(touched.count) photos are in Drop"
    }

    /// An idea into Ideas (Claude sorts it with the next batch), with the photo in Capture/ when there is one.
    private func addIdea() {
        let words = guess.kind == "idea" ? guess.text : title.trimmingCharacters(in: .whitespacesAndNewlines)
        var file: String?
        if let photo {
            guard let data = photo.jpegData(compressionQuality: 0.85) else { store.problem = "Couldn't save the photo."; return }
            var n = 1
            var rel = "Capture/\(store.today) \(n).jpg"
            while FileManager.default.fileExists(atPath: store.folder.appendingPathComponent(rel).path) { n += 1; rel = "Capture/\(store.today) \(n).jpg" }
            do { try FolderAccess.writeData(store.folder.appendingPathComponent(rel), data) }
            catch { store.problem = "Couldn't save the photo: \(error.localizedDescription)"; return }
            file = rel
        }
        // one line onto Ideas through the shared backend (never the file whole), then where it went with Undo
        guard let x = Added.addIdea(words, store: store, file: file) else { return }
        Added.idea(store, id: x.id, text: x.text)
        added.append("Idea: " + x.text)
        if let rest = extrasToDrop(more) { added.append(rest) }
        title = ""
        kindPick = nil
        photo = nil
        photoItems = []
        more = []
        focused = true
    }

    /// The open projects for the chips and the words' reading, the last written to (a dated note in its folder) first.
    private func loadProjects() {
        let folder: URL = store.folder
        var out: [ProjChip] = []
        for w in store.snapshot.workstreams.values where w.kind == "project" && !w.parked && !w.finished {
            var last: String = ""
            for f in DataFolder.files(folder, in: w.folder) {
                let name: String = (f.path as NSString).lastPathComponent
                if let day = Projects.dated(name)?.date, day > last { last = day }
            }
            out.append(ProjChip(id: w.id, name: w.name, last: last))
        }
        out.sort(by: Self.lastFirst)
        projects = out
    }

    /// An idea for a project: a dated note in its log (kind idea) through projLog, the photo in its files/, with Undo.
    private func addToProject(_ p: ProjChip) {
        guard store.snapshot.readOnlyReason == nil else { store.problem = "The data folder is read-only here."; return }
        let words = noteWords
        var args: [(String, JSONValue)] = [("id", .string(p.id)), ("kind", .string("idea")), ("text", .string(words))]
        if let photo {
            // every photo goes to the log (projLog takes many)
            var pics: [JSONValue] = []
            for img in [photo] + more {
                guard let data = NotebookEntrySheet.jpeg(img) else { store.problem = "Couldn't save the photo."; return }
                pics.append(.object([("name", .string("Photo.jpg")), ("data", .string(data.base64EncodedString()))]))
            }
            args.append(("photos", .array(pics)))
        }
        let withPhoto = photo != nil
        let photoWord = more.isEmpty ? " with the photo" : " with the \(more.count + 1) photos"
        let folder = store.folder
        saving = true
        Task { @MainActor in
            do {
                let v: JSONValue = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                    try SharedBackend.shared.call("projLog", args, folder: folder)
                }.value
                store.reload()
                let rel: String = v["path"]?.string ?? ""
                store.didWrite(listChanged: true, touched: rel.isEmpty ? [] : [rel])
                let undo: JSONValue = v["undo"] ?? .array([])
                var toast = NexusStore.Toast(message: "Added to \(p.name)’s log" + (withPhoto ? photoWord : ""))
                toast.action = .init(label: "Undo", testId: "toast-project-undo") {
                    _ = try? SharedBackend.shared.call("projLog", [("undo", undo)], folder: folder)
                    store.reload()
                    store.didWrite(listChanged: true)
                }
                store.toast = toast
                added.append("\(p.name): " + (words.isEmpty ? "Photo" : words))
                title = ""
                kindPick = nil
                photo = nil
                photoItems = []
                more = []
                projPicked = false
                projPick = nil
                allProj = false
                focused = true
            } catch {
                let why: String = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
                store.problem = "Couldn't add it to \(p.name): \(why)"
            }
            saving = false
        }
    }

    /// Claude sorts it (SortIt.run): the sheet lists where each part went, with Undo. When Claude can't (offline, out of
    /// messages) a line that reads as a task is added as one, else it goes to Ideas, as before.
    private func addSort() {
        guard store.snapshot.isDataFolder, store.snapshot.readOnlyReason == nil else { store.problem = "Open the data folder to capture here."; return }
        let words: String = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let pic: UIImage? = photo
        let extra: [UIImage] = pic == nil ? [] : more
        let folder: URL = store.folder
        let asTask: Bool = pic == nil && guess.kind == "task" && parsed.kind == .task && parsed.ok
        let said: String = (claudeAsk ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        saving = true
        Task { @MainActor in
            let r: SortIt.Outcome = await SortIt.run(words: words, photo: pic, more: extra, voice: false, folder: folder, recording: start.recording, ask: said)
            // the Claude field's words, with the task the line made (the backend words it), go to Claude at once
            // (a core older than the field gives no rest for it: worded here then)
            if r.sorted, !said.isEmpty { claudeAsk = nil; ClaudeChatSession.ask(r.rest.contains(said) ? r.rest : SortIt.askLine(said, r.done)) }
            store.reload()
            saving = false
            // the photos after the first went with it only to the question bank: elsewhere they wait in Drop
            let rest: String? = r.papers ? nil : extrasToDrop(extra)
            if r.sorted {
                store.didWrite(listChanged: true)
                filedOut = r
                filedWords = words
                fixing = false
                sortUndo = r.undo
                undone = false
                if let rest { added.append(rest) }
                if let u = r.undo {
                    var toast = NexusStore.Toast(message: (r.filed + (rest.map { [$0] } ?? [])).joined(separator: " · "))
                    toast.action = .init(label: "Undo", testId: "toast-sort-undo") {
                        _ = try? SharedBackend.shared.call("captureUndo", [("undo", u)], folder: folder)
                        store.reload()
                        store.didWrite(listChanged: true)
                    }
                    store.toast = toast
                }
                title = ""
                kindPick = nil
                photo = nil
                photoItems = []
                more = []
                projPicked = false
                projPick = nil
                focused = true
                return
            }
            // (a meeting's capture stays in the Brain, kept with the meeting, for Claude to sort later)
            guard let id = r.keptId, pic == nil, auto, start.recording == nil else { store.problem = [r.problem, rest].compactMap { $0 }.joined(separator: ". "); return }
            _ = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("brainRemove", [("id", .string(id))], folder: folder) }.value
            if asTask { addTask() } else { addIdea() }
            store.toast = NexusStore.Toast(message: "Claude couldn’t sort it just now, so it was added as it reads.")
        }
    }

    /// Where the last sort put each part (the laptop's Filed card, filed.tsx): Move it re-files one part with no new call to Claude;
    /// Not what I meant takes it back and Claude sorts it again with what he says; Undo takes it all back.
    @ViewBuilder private func filedBlock(_ f: SortIt.Outcome) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Filed").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted)
            ForEach(Array(f.done.enumerated()), id: \.offset) { _, d in
                if !(d["kind"]?.string == "brain" && f.done.count > 1 && d["item"]?.number == nil) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Label(SortIt.line(d), systemImage: "checkmark").font(.nx(.callout)).foregroundStyle(Kit.muted)
                        Spacer(minLength: 4)
                        if SortIt.movable(d), let i = d["item"]?.number, !saving {
                            Menu {
                                moveChoices(item: Int(i))
                            } label: {
                                Text("Move").font(.nx(.callout, .semibold))
                            }
                            .accessibilityIdentifier("capture-move")
                        }
                    }
                }
            }
            if saving {
                Text("Working on it…").font(.nx(.callout)).foregroundStyle(Kit.muted)
            } else if fixing {
                HStack(spacing: 8) {
                    WrittenField(text: $fixText, placeholder: "What should it do instead?", boxed: true, id: "capture-fix-field", hint: "go", focus: $fixFocused) { sortAgain() }
                        .onAppear { fixFocused = true }
                    Button("Redo") { sortAgain() }.font(.nx(.callout, .semibold)).disabled(fixText.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("capture-fix-go")
                }
            } else {
                HStack(spacing: 16) {
                    if let u = f.undo {
                        Button("Undo") { takeBack(u) }.font(.nx(.callout, .semibold)).accessibilityIdentifier("capture-undo")
                    }
                    if f.keptId != nil {
                        Button("Not what I meant…") { fixing = true; fixText = "" }.font(.nx(.callout, .semibold)).accessibilityIdentifier("capture-fix")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain).accessibilityIdentifier("capture-filed")
    }

    /// Move it's places: a task in the Inbox or any class, a project's log, an idea, a job for Claude Code, the Brain.
    @ViewBuilder private func moveChoices(item: Int) -> some View {
        let places = store.snapshot.workstreams.values.filter { !$0.parked && !$0.finished && $0.id != "inbox" }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        Section("A task in") {
            Button { moveIt(item, .task("")) } label: { Label("Inbox", systemImage: "tray") }.accessibilityIdentifier("capture-move-inbox")
            ForEach(places.filter { $0.kind != "project" }, id: \.id) { w in
                Button { moveIt(item, .task(w.id)) } label: { Label(w.name, systemImage: "folder") }.accessibilityIdentifier("capture-move-task-\(w.id)")
            }
        }
        let projects = places.filter { $0.kind == "project" }
        if !projects.isEmpty {
            Section("A project’s log") {
                ForEach(projects, id: \.id) { w in
                    Button { moveIt(item, .project(w.id)) } label: { Label(w.name, systemImage: "hammer") }.accessibilityIdentifier("capture-move-project-\(w.id)")
                }
            }
        }
        Section {
            Button { moveIt(item, .idea) } label: { Label("An idea on Roadmap", systemImage: "lightbulb") }.accessibilityIdentifier("capture-move-idea")
            Button { moveIt(item, .build) } label: { Label("For Claude Code to build", systemImage: "terminal") }.accessibilityIdentifier("capture-move-build")
            Button { moveIt(item, .brain) } label: { Label("Keep it in my Brain", systemImage: "sparkles") }.accessibilityIdentifier("capture-move-brain")
        }
    }

    private func refiled(_ r: SortIt.Outcome) {
        filedOut = r
        sortUndo = r.undo
        undone = false
        fixing = false
        saving = false
        // (the first sort's Undo bar would take back what is no longer there)
        store.toast = nil
        store.reload()
        store.didWrite(listChanged: true)
    }

    private func moveIt(_ item: Int, _ to: SortIt.Target) {
        guard let f = filedOut, !saving else { return }
        let folder: URL = store.folder
        let words = filedWords
        let rec = start.recording
        saving = true
        Task { @MainActor in
            do { refiled(try await SortIt.move(f, item: item, to: to, words: words, folder: folder, recording: rec)) }
            catch { saving = false; store.reload(); store.problem = "Couldn’t move it: \(error.localizedDescription)" }
        }
    }

    private func sortAgain() {
        let fix = fixText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let f = filedOut, !fix.isEmpty, !saving else { return }
        // (Claude has read it by now, so this can't quietly make it look as if it hadn't)
        if case .yes = WalletCatch.read(fix) {
            store.problem = "This was captured the usual way, so Claude has read it. Press Undo, then capture it again with “add to wallet”."
            return
        }
        let folder: URL = store.folder
        let words = filedWords
        let rec = start.recording
        saving = true
        Task { @MainActor in
            do { refiled(try await SortIt.again(f, fix: fix, words: words, folder: folder, recording: rec)) }
            catch { saving = false; store.reload(); store.problem = "Couldn’t sort it again: \(error.localizedDescription)" }
        }
    }

    /// The last sort taken back (captureUndo), from the sheet's own button.
    private func takeBack(_ u: JSONValue) {
        let folder: URL = store.folder
        sortUndo = nil
        Task { @MainActor in
            let r = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("captureUndo", [("undo", u)], folder: folder) }.value
            let failed = (r?["failed"]?.array ?? []).compactMap(\.string)
            if !failed.isEmpty { store.problem = "Some of it couldn't be taken back (\(failed.joined(separator: "; ")))." }
            undone = true
            store.toast = nil
            store.reload()
            store.didWrite(listChanged: true)
        }
    }

    private func addIt() {
        if saving { return }
        // before anything reads, plans, files or sends the line
        switch wallet {
        case .yes(let words): keepInWallet(words); return
        case .maybe where walletNo != title: walletAsk = true; return
        default: break
        }
        // Add right after typing: the line is read first, so days to work on something aren't sent to Claude
        let words: String = lineWords
        if canStretch && !words.isEmpty && stretchFor != words {
            saving = true
            Task { @MainActor in
                let found: StretchLine? = await StretchBoard.line(words, store)
                spend = await SpendIn.read(.capture, words, store)
                saving = false
                stretch = found
                stretchFor = words
                if words == lineWords { addIt() }
            }
            return
        }
        sortUndo = nil
        undone = false
        if let f = filedOut { added.append(contentsOf: f.filed) }
        filedOut = nil
        fixing = false
        if spending != nil, (claudeAsk ?? "").isEmpty { addSpend(words); return }
        if let s = planning, (claudeAsk ?? "").isEmpty { addStretch(s); return }
        if let p = proj { addToProject(p); return }
        if isSort { addSort(); return }
        if isIdea { addIdea(); return }
        addTask()
    }

    /// The line and its photos into the Wallet, and out of this sheet once they are in. Nothing of them is said back or can be had from Undo.
    private func keepInWallet(_ words: String) {
        let images: [UIImage] = photo.map { [$0] + more } ?? []
        if words.isEmpty && images.isEmpty {
            // only "add to wallet": its own form, empty
            title = ""
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { store.walletIn = .init(start: .new) }
            return
        }
        saving = true
        walletProblem = nil
        Task { @MainActor in
            let things = await WalletIn.things(images)
            guard things.count == images.count else { saving = false; walletProblem = "A photo couldn’t be read. Nothing was kept."; return }
            let r = await WalletIn.keep(said: words, things: things, original: fromElsewhere && !images.isEmpty)
            saving = false
            switch r {
            case .failed(let why): walletProblem = why
            case .kept(let what, let line):
                if let f = filedOut { added.append(contentsOf: f.filed) }
                filedOut = nil
                sortUndo = nil
                undone = false
                title = ""
                claudeAsk = nil
                walletNo = nil
                kindPick = nil
                photo = nil
                photoItems = []
                more = []
                fromElsewhere = false
                stretch = nil
                stretchFor = ""
                added.append(line)
                store.toast = .wallet(line, what, store)
                focused = true
            }
        }
    }

    private func addTask() {
        var p = parsed
        p.facts.ask = effAsk
        guard p.kind == .task, p.ok else { return }
        let ws = effWorkstream
        let made: (id: String, subs: Int)?
        if let l = store.checklist(list) {
            made = store.addParsed(p, list: l, workstream: ws, parent: parent, due: effDue, plan: effPlan, key: effKey, est: effEst)
        } else {
            made = store.addParsed(p, workstream: ws, parent: parent, due: effDue, plan: effPlan, key: effKey, est: effEst)
        }
        guard let got = made else { return }
        let id = got.id, subs = got.subs
        added.append(subs == 0 ? p.title : subs == 1 ? "\(p.title) (+1 subtask)" : "\(p.title) (+\(subs) subtasks)")
        // the Claude field with a task added as typed: Claude gets the words and which task it is
        let said: String = (claudeAsk ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !said.isEmpty { claudeAsk = nil; ClaudeChatSession.ask("\(said)\n(“It” and “here” mean what the same capture just made: the task “\(p.title)” (id \(id)).)") }
        if let onAdded { onAdded(id, p.title); dismiss(); return }
        title = ""
        list = nil
        due = nil; duePicked = false
        key = false; keyPicked = false
        est = nil; estPicked = false
        pickingDue = false
        askOff = nil
        focused = true
    }
}

extension NexusStore {
    /// A read line added: the task, and its `; a; b` subtasks, each with its own facts, under it. The capture box's add, and a sticky
    /// note's "/task words".
    func addParsed(_ p: CaptureParsed, workstream: String?, parent: NexusTask? = nil, due: String?, plan: [PlanEntry], key: Bool, est: String?) -> (id: String, subs: Int)? {
        guard let id = add(title: p.title, workstream: workstream, parent: parent, due: due, plan: plan, key: key, est: est, extras: p.facts) else { return nil }
        var subs = 0
        for s in p.subtasksToAdd {
            let sid = add(title: s.title, workstream: workstream, parent: task(id), due: s.facts.due, plan: s.facts.planEntries,
                          key: s.facts.key, est: s.facts.est, extras: s.facts)
            if sid != nil { subs += 1 }
        }
        return (id, subs)
    }
}

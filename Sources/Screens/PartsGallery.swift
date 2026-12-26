import SwiftUI
import NexusCore

/// Settings > About > Parts (Dec 23 2026): the iPad's and iPhone's twins of the laptop's parts (nexus desktop/src/parts, each
/// `<Name>.part.ts` names its twin in `ipad`), drawn by the shared views the screens use, with made-up data in their main states. The
/// pictures UITests/PartsGalleryTests takes of them show on the laptop's Parts page. tools/reuse/check.mjs keeps screens on these.
///
/// They are pictures: nothing in one can be pressed, and its tasks are in a store of their own (PartsExample), never in his folder.
///
/// Not here, since there is no shared view to draw yet: ClaudeResult, PaperClock, Place, Triage; WaitChip is drawn inside TaskRow; Menu,
/// PageHead and ToolBar are iOS's own bars and menus, which show only around a page.
struct PartsGallery: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("The pieces every screen is made of. A change to one shows everywhere it is used.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
                ForEach(Part.all.filter { !$0.onItsOwn }) { p in
                    VStack(alignment: .leading, spacing: 8) {
                        SectionTitle(title: p.name)
                        Text(p.use).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        PartStage(part: p)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Kit.page)
        .navigationTitle("Parts")
        .accessibilityIdentifier("parts-gallery")
    }
}

/// One part's picture: just the part on the app's background, one element ("part-Chip") a UI test can photograph.
private struct PartStage: View {
    let part: Part
    @State private var store = PartsExample.store()

    var body: some View {
        part.draw()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Kit.page)
            .environment(store)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(part.name)
            .accessibilityIdentifier("part-" + part.name)
    }
}

/// `-NexusTestParts [Chip]` (TestHooks.parts): one part on a page of its own, in place of the app; Next goes to the one after it.
struct PartPage: View {
    @State private var at: Int

    init(_ name: String) { _at = State(initialValue: Part.all.firstIndex { $0.name == name } ?? 0) }

    var body: some View {
        let part = Part.all[at]
        VStack(spacing: 12) {
            // (above the part: the keyboard CaptureBox opens covers the foot of the page)
            Button("Next") { at = min(at + 1, Part.all.count - 1) }
                .buttonStyle(.kit)
                .accessibilityIdentifier("parts-next")
            PartStage(part: part).id(part.name)
                .frame(maxWidth: 560)
            Spacer(minLength: 0)
        }
        .padding(.top, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Kit.page.ignoresSafeArea())
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
    }
}

/// A twin of a laptop part: the laptop's name, what it is for, and its main states.
struct Part: Identifiable {
    let name: String
    let use: String
    /// takes the keyboard as it shows, so only its own page draws it
    var onItsOwn = false
    let draw: @MainActor () -> AnyView
    var id: String { name }

    init<V: View>(_ name: String, _ use: String, onItsOwn: Bool = false, @ViewBuilder _ content: @escaping @MainActor () -> V) {
        self.name = name
        self.use = use
        self.onItsOwn = onItsOwn
        draw = { AnyView(content()) }
    }

    @MainActor static let all: [Part] = controls + words + tasks + rest

    @MainActor private static let controls: [Part] = [
        Part("Button", "An action with words. One green one a screen at most.") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Button("Save") {}.buttonStyle(.kitPrimary)
                    Button("Open") {}.buttonStyle(.kit)
                    Button("Ask Claude") {}.buttonStyle(.kitClaude)
                }
                HStack(spacing: 10) {
                    Button("Small") {}.buttonStyle(KitButtonStyle(small: true))
                    Button("Plain") {}.buttonStyle(KitButtonStyle(kind: .plain))
                }
            }
        },
        Part("Seg", "A choice between two to five options that shows them all.") {
            KitSwitch(items: [("week", "Week"), ("month", "Month"), ("year", "Year")], selection: .constant("week"))
        },
        Part("Switch", "One on or off that acts at once. iOS's own, in Nexus's green.") {
            VStack(spacing: 12) {
                Toggle("Live words", isOn: .constant(true))
                Toggle("Someday", isOn: .constant(false))
            }
            .frame(maxWidth: 320)
        },
        Part("DateField", "Any day to pick: a due day, an exam, a reminder. iOS's own.") {
            DatePicker("Due", selection: .constant(PartsExample.day), displayedComponents: .date).frame(maxWidth: 320)
        },
        Part("Icon", "Every icon: Apple's SF Symbols, in the colour of the words beside them.") {
            HStack(spacing: 18) {
                ForEach(["checkmark.circle", "calendar", "book", "doc.text", "magnifyingglass", "sparkles", "gearshape"], id: \.self) { Image(systemName: $0) }
            }
            .font(.nx(.title3)).foregroundStyle(Kit.ink)
        },
    ]

    @MainActor private static let words: [Part] = [
        Part("Chip", "A small fact beside something: a day, a length, a subject, a state.") {
            HStack(spacing: 6) {
                Chip(text: "45m")
                Chip(text: "tomorrow", icon: "calendar", color: Theme.planned)
                Chip(text: "due today", color: Theme.soon)
                Chip(text: "2 days late", color: Theme.late, strong: true)
            }
        },
        Part("FromChip", "Where a task came from, and how long it has waited in the Inbox.") {
            InboxFrom(task: PartsExample.from)
        },
        Part("Section", "A section of a page: its title, and a quiet count or line beside it.") {
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle(title: "This week", count: 4)
                SectionHead(title: "Key dates", note: "starred, soonest first")
            }
        },
        Part("Card", "Things on a page that belong together, told apart by tone, with no line.") {
            VStack(alignment: .leading, spacing: 4) {
                Text("Chemistry HL").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                Text("Two lessons and a worksheet this week").font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .kitSurface()
        },
        Part("DataTable", "Any list of the same kind of thing: views, a filter, an order, groups. A wide iPad can show it as a table.") {
            DataTableExample()
        },
        Part("Made", "When something Claude wrote was made.") {
            VStack(alignment: .leading, spacing: 6) {
                MadeAgo(at: Date())
                MadeAgo(at: Date().addingTimeInterval(-2 * 3600))
            }
            .font(.nx(.footnote)).foregroundStyle(Kit.faint)
        },
        Part("Empty", "What a list or a place says when it holds nothing yet.") {
            EmptyNote(title: "Nothing due", detail: "Tasks with a deadline show here.")
        },
        Part("Loading", "Something being fetched or made: what is happening, in words. Claude's work is in Claude's colour, with its time and Stop.") {
            VStack(alignment: .leading, spacing: 18) {
                LoadingNote(what: "Opening the paper", now: true)
                LoadingNote(what: "Getting your mail", rows: 3, now: true)
                LoadingNote(what: "Claude is writing the questions", claude: true, since: Date().addingTimeInterval(-24), onStop: {}, now: true)
            }
        },
        Part("Problem", "Something that didn't work, said where it happened: what, what is still safe, and the one thing to press.") {
            VStack(alignment: .leading, spacing: 12) {
                ProblemNote(what: "The laptop didn't answer", safe: "What you wrote is kept here.", action: {})
                ProblemNote(what: "This page couldn't be saved", safe: "Your last saved version is still there.", details: "No space left on the device", tone: .bad, action: {})
            }
        },
    ]

    @MainActor private static let tasks: [Part] = [
        Part("TaskLine", "Every place that shows one task: Today, Tasks, the Planner, a subject.") {
            VStack(alignment: .leading, spacing: 14) {
                TaskRow(task: PartsExample.open, swipes: .none)
                TaskRow(task: PartsExample.late, swipes: .none)
                TaskRow(task: PartsExample.waiting, swipes: .none)
                TaskRow(task: PartsExample.done, swipes: .none)
                TaskRow(task: PartsExample.steps, size: .card, swipes: .none)
                TaskRow(task: PartsExample.open, size: .lane, swipes: .none).frame(maxWidth: 240)
            }
        },
        Part("Subtasks", "A task's steps, at every depth, with a line to add one.") {
            PanelChecklist(task: PartsExample.steps)
        },
        Part("TaskTimer", "The one task timer: the time so far, or what is left of a focus.") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) { TimerDot(); TimerClock(entry: PartsExample.timer(goal: nil)) }
                HStack(spacing: 8) { TimerDot(); TimerClock(entry: PartsExample.timer(goal: 50)) }
            }
            .font(.nx(.callout)).foregroundStyle(Kit.ink)
        },
    ]

    @MainActor private static let rest: [Part] = [
        Part("Toast", "What just happened, at the foot of the screen, with Undo. It goes by itself.") {
            JustMoved()
        },
        Part("Tile", "A board as a tile in a grid: its picture, its name, when it was edited.") {
            BoardCard(b: .init(name: "Redox lesson", path: "notebooks/Example/Redox lesson.board"), actions: NotebookActions(), share: {})
                .frame(width: 220)
        },
        // last: it brings the keyboard up
        Part("CaptureBox", "Putting anything into Nexus in words: a task with its day and length, an idea, a note.", onItsOwn: true) {
            CaptureSheet(start: .init(text: "Read chapter 3 fri 30m")).frame(height: 330)
        },
    ]
}

/// The undo bar with something to say; it takes itself away after a few seconds, so its words are given again.
private struct JustMoved: View {
    @State private var store = PartsExample.store()

    var body: some View {
        // (the clear colour: a bar with nothing to say draws nothing, and a view that draws nothing never appears, so `say` didn't run)
        ZStack { Color.clear; UndoBar() }
            .frame(maxWidth: .infinity)
            .frame(height: 80)
            .environment(store)
            .onAppear(perform: say)
            .onChange(of: store.toast == nil) { _, gone in if gone { say() } }
    }

    private func say() {
        store.toast = .init(message: "Moved “Redox worksheet” to tomorrow", action: .init(label: "Undo", testId: "parts-undo", run: {}))
    }
}

/// The made-up data the parts are drawn with. Its subjects come from the sample folder, written in the device's temporary folder.
@MainActor
enum PartsExample {
    static let today = Days.today()
    static var day: Date { Days.date(Days.add(today, 3)) ?? Date() }

    static func store() -> NexusStore { NexusStore(example: snapshot) }

    private static let snapshot: Snapshot = {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-parts-example", isDirectory: true)
        try? SampleFolder.make(at: root, today: today)
        var s = DataFolder.load(root)
        for t in [open, late, waiting, done, from, steps] + stepList { s.tasks[t.id] = t }
        return s
    }()

    private static func task(_ id: String, _ title: String, _ ws: String?, _ fill: (inout NexusTask) -> Void) -> NexusTask {
        let file: String = ws.map { "classes/\($0)/tasks.yaml" } ?? "inbox.yaml"
        var t = NexusTask(id: "part-" + id, title: title, file: file, workstream: ws)
        fill(&t)
        return t
    }

    static let open = task("open", "Redox worksheet", "chemistry-hl") { $0.plan = [.init(day: today, time: "16:00")]; $0.est = "1h" }
    static let late = task("late", "Lab report", "physics-hl") { $0.due = Days.add(today, -2); $0.key = true }
    static let waiting = task("waiting", "Reference letter", "physics-hl") { $0.waitingOn = "Ms Sutton"; $0.waitingSince = Days.add(today, -3) }
    static let done = task("done", "Flashcards for R3.2", "chemistry-hl") { $0.done = true; $0.doneOn = today }
    static let from = task("from", "Send the trip form back", nil) { $0.sourceLabel = "Mail"; $0.added = Days.add(today, -9) }
    static let steps = task("steps", "Physics problem sheet", "physics-hl") {
        $0.due = Days.add(today, 2); $0.est = "2h"; $0.children = ["part-s1", "part-s2", "part-s3"]
    }
    private static let stepList: [NexusTask] = [
        task("s1", "Questions 1 to 5", "physics-hl") { $0.parent = "part-steps"; $0.depth = 1; $0.done = true; $0.doneOn = today },
        task("s2", "Questions 6 to 10", "physics-hl") { $0.parent = "part-steps"; $0.depth = 1 },
        task("s3", "Check the answers", "physics-hl") { $0.parent = "part-steps"; $0.depth = 1 },
    ]

    static func timer(goal: Int?) -> TimeLog.Entry {
        var e = TimeLog.Entry(task: "part-open", title: "Redox worksheet", start: TimeLog.stamp(Date().addingTimeInterval(-18 * 60)))
        e.goal = goal
        return e
    }
}

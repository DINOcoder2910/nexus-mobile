import AppIntents
import SwiftUI
import NexusCore

/// Adding to Nexus from anywhere: Siri ("Add to Nexus"), the Shortcuts app, the Action button and Spotlight run these in the
/// app's own process (no extension, so nothing extra to sign when sideloading). The line is filed as the one Capture box files it
/// (Dec 10 2026): Claude sorts it (SortIt.run) unless "task:" or "idea:" was said; when Claude can't answer in time, it is read
/// as before (a task, or an idea when it reads like one).
struct AddToNexusIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Nexus"
    static let description = IntentDescription("Captures a line the way the Capture box does: Claude sorts it into a task, an event, an idea, a project's log or your Brain. Say “task: …” or “idea: …” to choose.")
    static let openAppWhenRun = false

    @Parameter(title: "Task or idea", requestValueDialog: "What should I add?")
    var text: String

    static var parameterSummary: some ParameterSummary { Summary("Add \(\.$text) to Nexus") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppServices.start()
        let store = AppServices.store
        let sync = AppServices.sync
        store.reloadIfChanged()
        // for the Wallet: before anything reads or files it. Siri can't ask twice, so a line that may be meant for it goes there only
        // when it holds something secret
        if let words = WalletCatch.siri(text) {
            switch await WalletIn.keep(said: words) {
            case .failed(let why): return .result(dialog: IntentDialog(stringLiteral: why))
            case .kept(_, let line):
                await sync.backgroundCycle(store)
                return .result(dialog: IntentDialog(stringLiteral: line))
            }
        }
        // a thought ("what if…", "idea: …", a question with no date) goes to Ideas, as the Capture sheet files it
        let p = CaptureParse.parseLine(text, in: store.snapshot, today: store.today, plan: nil, commands: false)
        let dated = p.kind == .task && (p.facts.due != nil || !p.facts.planEntries.isEmpty || p.facts.est != nil)
        let k = Ideas.captureKind(text, hasFacts: dated)
        // "work on math ia next week": days to work on something, as the Capture box plans it (Sources/Calendar/Stretches.swift)
        if !k.said, let line = await StretchBoard.line(text, store), await StretchBoard.plan(line, store) {
            await sync.backgroundCycle(store)
            return .result(dialog: IntentDialog(stringLiteral: "\(line.words)."))
        }
        // "lunch 1200 yen": money spent, logged as the Capture box does
        if !k.said, let paid = await SpendIn.read(.capture, text, store), await SpendIn.log(text, store) {
            await sync.backgroundCycle(store)
            return .result(dialog: IntentDialog(stringLiteral: "Logged \(Spending.words(paid))."))
        }
        if !k.said {
            // the one Capture box's way: Claude sorts it (a short wait: Siri can't hold on for long)
            let r = await SortIt.run(words: text, photo: nil, voice: true, folder: store.folder, wait: 20)
            if r.sorted {
                store.reload()
                await sync.backgroundCycle(store)
                let filed = r.filed.joined(separator: "; ")
                return .result(dialog: IntentDialog(stringLiteral: filed.isEmpty ? "Sorted." : "Sorted: \(filed)."))
            }
            // Claude couldn't: take it out of the Brain and read it as before
            if let id = r.keptId { _ = try? SharedBackend.shared.call("brainRemove", [("id", .string(id))], folder: store.folder) }
        }
        if k.kind == "idea" {
            guard IdeasFile.add(k.text, store: store) else {
                return .result(dialog: IntentDialog(stringLiteral: store.problem ?? "Couldn't save that idea. Is the Nexus folder set up?"))
            }
            await sync.backgroundCycle(store)
            return .result(dialog: IntentDialog(stringLiteral: "Saved in Ideas. Claude sorts it in a few minutes."))
        }
        let added = QuickAdd.add(k.said ? k.text : text, store: store)
        guard let added else {
            return .result(dialog: IntentDialog(stringLiteral: store.problem ?? "Couldn't add that. Is the Nexus folder set up?"))
        }
        // send it to the hub now: the app may go back to sleep straight after
        await sync.backgroundCycle(store)
        return .result(dialog: IntentDialog(stringLiteral: "Added “\(added.title)” to \(added.place)."))
    }
}

/// Opens the add sheet (for the Action button when typing is easier than speaking).
struct OpenAddSheetIntent: AppIntent {
    static let title: LocalizedStringResource = "New Nexus task"
    static let description = IntentDescription("Opens Nexus on the add sheet.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        WindowRouter.shared.addSheet = true
        return .result()
    }
}

/// An idea into Ideas without opening the app (Siri: "Add an idea to Nexus", the Action button): dictate it, it is saved as written
/// and sent to the hub; Claude sorts it with the next batch (on the laptop, a few minutes later).
struct AddIdeaIntent: AppIntent {
    static let title: LocalizedStringResource = "Add an idea to Nexus"
    static let description = IntentDescription("Saves an idea in Nexus's Ideas, as you said it. Claude sorts it into a topic later.")
    static let openAppWhenRun = false

    @Parameter(title: "Idea", requestValueDialog: "What's the idea?")
    var text: String

    static var parameterSummary: some ParameterSummary { Summary("Add \(\.$text) to Nexus's Ideas") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppServices.start()
        let store = AppServices.store
        store.reloadIfChanged()
        guard IdeasFile.add(text, store: store) else {
            return .result(dialog: IntentDialog(stringLiteral: store.problem ?? "Couldn't save that idea. Is the Nexus folder set up?"))
        }
        await AppServices.sync.backgroundCycle(store)
        return .result(dialog: IntentDialog(stringLiteral: "Saved in Ideas. Claude sorts it in a few minutes."))
    }
}

/// Opens Ideas with the keyboard up (for the Action button when typing or the keyboard's dictation suits better).
struct OpenIdeasIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Nexus Ideas"
    static let description = IntentDescription("Opens Nexus on Ideas, ready to type or dictate an idea.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        WindowRouter.shared.ideas = true
        return .result()
    }
}

/// Starts recording a meeting (Siri: "Record a meeting in Nexus", the Action button): Nexus opens with the recording running; Stop
/// is on every screen, and the sound is turned into words and prepared by Claude for review when it stops.
struct StartRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "Record a meeting in Nexus"
    static let description = IntentDescription("Starts recording a meeting in Nexus. It is turned into words on this device and prepared for review when you stop.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppServices.start()
        await RecordingService.shared.start(.meeting)
        return .result()
    }
}

/// The quick page (for the iPhone's Action button): Record, Film, New task and Idea in big buttons, then the day's events, tasks and numbers.
struct OpenQuickPageIntent: AppIntent {
    static let title: LocalizedStringResource = "Open the Nexus quick page"
    static let description = IntentDescription("Opens Nexus on its quick page: record, film a class, a new task, an idea, and today at a glance.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        WindowRouter.shared.quick = true
        return .result()
    }
}

struct NexusShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddToNexusIntent(),
                    phrases: ["Add to \(.applicationName)", "Add a task to \(.applicationName)", "Capture in \(.applicationName)",
                              "New \(.applicationName) task"],
                    shortTitle: "Add to Nexus", systemImageName: "plus.circle")
        AppShortcut(intent: OpenAddSheetIntent(),
                    phrases: ["Open the \(.applicationName) add sheet", "Type a task in \(.applicationName)"],
                    shortTitle: "New task", systemImageName: "square.and.pencil")
        AppShortcut(intent: SaveTextToNexusIntent(),
                    phrases: ["Save this to \(.applicationName)", "Save a link to \(.applicationName)"],
                    shortTitle: "Save to Nexus", systemImageName: "square.and.arrow.down")
        AppShortcut(intent: AddIdeaIntent(),
                    phrases: ["Add an idea to \(.applicationName)", "New idea in \(.applicationName)", "Save an idea in \(.applicationName)"],
                    shortTitle: "Add an idea", systemImageName: "lightbulb")
        AppShortcut(intent: OpenIdeasIntent(),
                    phrases: ["Open \(.applicationName) ideas", "Type an idea in \(.applicationName)"],
                    shortTitle: "Ideas", systemImageName: "lightbulb.max")
        AppShortcut(intent: OpenQuickPageIntent(),
                    phrases: ["Open the \(.applicationName) quick page", "\(.applicationName) quick page"],
                    shortTitle: "Quick page", systemImageName: "bolt.circle")
        AppShortcut(intent: StartRecordingIntent(),
                    phrases: ["Record a meeting in \(.applicationName)", "Start a \(.applicationName) recording"],
                    shortTitle: "Record a meeting", systemImageName: "mic.circle")
        // your laptop (LaptopIntents.swift; ten is the most an app may list)
        AppShortcut(intent: RingLaptopIntent(),
                    phrases: ["Ring my laptop with \(.applicationName)", "Find my laptop with \(.applicationName)"],
                    shortTitle: "Ring my laptop", systemImageName: "laptopcomputer")
        AppShortcut(intent: SendClipboardToLaptopIntent(),
                    phrases: ["Send my clipboard to the laptop with \(.applicationName)", "\(.applicationName) send clipboard to laptop"],
                    shortTitle: "Send clipboard to laptop", systemImageName: "doc.on.clipboard")
        AppShortcut(intent: PasteFromLaptopIntent(),
                    phrases: ["Paste from my laptop with \(.applicationName)", "\(.applicationName) paste from laptop"],
                    shortTitle: "Paste from laptop", systemImageName: "clipboard")
    }
}

/// Ring my laptop (Siri, Shortcuts, the Action button), without opening Nexus: a ring in this device's file, sent to the hub at once;
/// the laptop's window comes up and rings until Stop there.
struct RingLaptopIntent: AppIntent {
    static let title: LocalizedStringResource = "Ring my laptop"
    static let description = IntentDescription("Rings your laptop through Nexus sync until you press Stop there.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppServices.start()
        AppServices.store.reloadIfChanged()
        let words = await DeviceLinkService.shared.ringLaptop()
        return .result(dialog: IntentDialog(stringLiteral: words))
    }
}

/// One idea added to nexus-ideas.yaml from outside the Ideas screen (the shortcut, Say it, the check-in, Feedback): one line on the
/// end through the shared backend's `ideaAdd` (Added.swift, Dec 10: the whole-file write could clash with a Roadmap change made on
/// another device and park the idea in a conflict copy); read, added and written whole (Ideas.swift) only for the old To-do list's
/// first idea or a backend without it.
@MainActor
enum IdeasFile {
    /// `screen`: app feedback (FeedbackSheet), filed under "App feedback" with the screen; `undo`: the bar's message, with Undo.
    /// photo: a data-folder path (Capture/…) the idea points at (the Capture sheet)
    static func add(_ text: String, store: NexusStore, file photo: String? = nil, screen: String? = nil, undo: String? = nil) -> Bool {
        guard store.snapshot.isDataFolder, store.snapshot.readOnlyReason == nil else { return false }
        let file = store.folder.appendingPathComponent(Ideas.file)
        // (the UI check: its ideas are written first, as the Ideas screen would, so the one added here stays)
        if IdeasModel.testSeed && !IdeasModel.seededThisLaunch { IdeasModel.seededThisLaunch = true; try? FolderAccess.write(file, IdeasModel.seed(Days.today())) }
        let cur = try? FolderAccess.read(file)
        // a list that doesn't read is never written to: it says so and waits for a fix
        if let cur, let e = Ideas.parse(cur).error { store.problem = Ideas.file + " " + e + ", so the idea wasn't saved."; return false }
        if cur != nil, let x = try? Added.line(text, store: store, file: photo, screen: screen) {
            if let undo { Added.idea(store, id: x.id, text: x.text); store.toast?.message = undo }
            return true
        }
        let parsed: Ideas.Parsed
        if let cur { parsed = Ideas.parse(cur) }
        else { parsed = Ideas.parse(nil, todo: try? FolderAccess.read(store.folder.appendingPathComponent(Ideas.todoFile))) }
        if let e = parsed.error { store.problem = Ideas.file + " " + e + ", so the idea wasn't saved."; return false }
        let next = Ideas.add(parsed.items, text, today: Days.today(), now: Ideas.stamp(), from: Device.name, file: photo, screen: screen)
        guard next != parsed.items else { return false }
        let before = cur ?? Ideas.serialize(parsed.items)
        let after = Ideas.serialize(next)
        do {
            try FolderAccess.write(file, after); store.didWrite()
            if let undo { store.toast = NexusStore.Toast(message: undo, change: Change(file: Ideas.file, before: before, after: after, message: undo)) }
            return true
        } catch { store.problem = "Couldn't save \(Ideas.file): \(error.localizedDescription)"; return false }
    }
}

/// One line added as the add sheet adds it: the laptop's capture reading (dates, times, estimate, ★, #workstream, `; subtasks`),
/// landing where the sheet would put it.
@MainActor
enum QuickAdd {
    static func add(_ line: String, store: NexusStore) -> (title: String, place: String)? {
        guard store.snapshot.isDataFolder, store.snapshot.readOnlyReason == nil else { return nil }
        if case .yes = WalletCatch.read(line) { store.problem = "That is for the Wallet, so no task was made. Add it from Capture."; return nil }
        let p = CaptureParse.parseLine(line, in: store.snapshot, today: store.today, plan: nil, commands: false)
        guard p.kind == .task, p.ok else { return nil }
        let l = CaptureParse.land(p, in: store.snapshot)
        let ws = l.workstream?.id
        guard let id = store.add(title: p.title, workstream: ws, due: p.facts.due, plan: p.facts.planEntries, key: p.facts.key, est: p.facts.est,
                                 extras: p.facts)
        else { return nil }
        for s in p.subtasksToAdd {
            store.add(title: s.title, workstream: ws, parent: store.task(id), due: s.facts.due, plan: s.facts.planEntries,
                      key: s.facts.key, est: s.facts.est, extras: s.facts)
        }
        return (p.title, l.workstream?.name ?? "the Inbox")
    }

    /// Where a task titled this goes when nothing else names its place: the class, school or area its words point to (a #tag, a
    /// name, college words), else nil for the Inbox. The laptop's `home_for` (Flow map suggestion 1: one placing rule for every add).
    static func home(_ title: String, store: NexusStore) -> String? {
        let p = CaptureParse.parseLine(title, in: store.snapshot, today: store.today, plan: nil, commands: false)
        guard p.kind == .task else { return nil }
        return CaptureParse.land(p, in: store.snapshot).workstream?.id
    }
}

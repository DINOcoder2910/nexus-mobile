import SwiftUI
import NexusCore

/// The one place the screens read the data folder from and send edits to. Every edit is a line-level patch of one task file
/// (NexusCore's TaskEditor); after it the folder is read again, so what the screens show is always what the files say.
///
/// Each iPad window has its own store (so a task panel, the add sheet and Undo belong to the window they are in), and one more,
/// `AppServices.store`, serves sync, reminders, Spotlight and Siri. They keep each other current through two notices: `wrote`
/// (this store changed the folder: the others read it again, sync sends it) and `readAgain` (the folder changed underneath).
@Observable
final class NexusStore {
    static let wrote = Notification.Name("NexusStore.wrote")
    static let readAgain = Notification.Name("NexusStore.readAgain")
    static let folderChanged = Notification.Name("NexusStore.folderChanged")

    private(set) var snapshot: Snapshot
    private(set) var today: String
    private(set) var folder: URL
    private(set) var pickedFolder: Bool
    private var fingerprint = ""

    /// The last edit, for the undo bar.
    var toast: Toast?
    /// Sheets up in this window that show the undo bar themselves (SheetUndoBar): the window's own stays away meanwhile.
    var sheetBars = 0
    /// An edit's Actions log line being written (NexusStore+Actions.swift), by its bar, so the bar's Undo marks it undone there.
    @ObservationIgnored var recorded: [UUID: Task<String?, Never>] = [:]
    /// An edit that could not be made, shown as an alert.
    var problem: String?
    /// The task whose panel is open.
    var openTaskId: String?
    /// Where an opened task shows (TaskOpen.swift, Dec 20 2026): beside the screen, in the list, over the page or full screen.
    var taskOpenAs: TaskOpenAs = TaskOpenAs.saved
    /// Opened in the list: the task whose row shows it under itself (TaskRow).
    var inlineTaskId: String?
    /// The window has room for the side panel beside the screen (TaskBeside tells it); without, the panel opens over the page.
    var roomBeside = false
    /// The screens that show the opened task in a side column of their own (Tasks), the one he used last at the end (TaskOpen.swift).
    var taskColumns: [UUID] = []
    /// A list's swipe asked for a task's ⋯ (taskSwipes): its row shows the choices.
    var taskMenuId: String?
    /// The capture sheet, with what it starts from.
    var capture: CaptureStart?
    /// The one box (⌘K on the iPad, Go anywhere on the iPhone's Subjects tab; GoAnywhereSheet) is open.
    var goAnywhere = false
    /// words the box opens on (the edit menu's Look up in Nexus), taken once
    var goAnywhereText: String?
    /// A day the Calendar opens on next (the one box's "Fri 12 Dec in the Calendar"); the Calendar takes it and clears it.
    var calendarDay: String?
    /// Words Search boards starts with next (the one box's last row); Search boards takes them and clears them.
    var boardQuery: String?
    /// Words Settings' find field starts with next (⌘K's settings + Tab); Settings takes them and clears them.
    var settingsFind: String?
    /// A recording Recordings opens next (its folder; the one box, a nexus://recording link), and where in it to start.
    var recordingOpen: String?
    var recordingAt: Double?
    /// An idea Ideas scrolls to and lights next (the one box, a nexus://idea link).
    var ideaFocus: String?
    /// A file Files opens next (data-folder path; the one box's Files): a PDF on its page, anything else in Quick Look.
    var fileOpen: String?
    /// Say it (SayItSheet) is open: a few things said at once, filed as tasks and ideas by Claude.
    var sayIt = false
    /// Share to Nexus's sheet (ShareInSheet): what was shared, waiting for where it goes.
    var shareIn: ShareIn?
    /// the Wallet's Add over whatever shows: a shared pass or picture filled in, or "add to wallet" with nothing yet
    var walletIn: WalletIn.Sheet?
    /// App feedback's sheet (FeedbackSheet), from the screen it names.
    var feedback: FeedbackStart?
    /// The evening shutdown, asked for from the one box (Shut down the day).
    var shutDown = false
    /// Called after the app wrote to the data folder (sync sends it soon after), with the paths written (relative to the folder)
    /// when the writer named them, nil when anything may have changed.
    @ObservationIgnored var onWrite: (([String]?) -> Void)?
    /// Called after every read of the folder (the shared store: reminders and Spotlight follow it).
    @ObservationIgnored var onReload: (() -> Void)?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// The board open over everything (full screen), and where to look first. A board on its way shows the "Opening…" sign
    /// (OpeningSign.swift) until its controller has read it, and a second press on the same board meanwhile keeps the one on its
    /// way (each press used to open it again once they loaded).
    var openBoard: BoardTarget? {
        didSet {
            guard !keepingBoard, let now = openBoard, now.id != oldValue?.id else { return }
            BoardOpening.shared.pdfFound()
            let key = BoardOpening.boardKey(now.path)
            // (only a press asking for the very same thing: the same board somewhere else, at a question to solve, recording or with
            // the tutor, still goes, as the long-PDF test's board re-aimed at page 20 while opening; TutorPanelTests, Dec 14)
            if let was = oldValue, was.path == now.path, was.focus == now.focus, was.focusEnd == nil, now.focusEnd == nil,
               was.solve == now.solve, was.record == now.record, was.tutor == now.tutor, BoardOpening.shared.isOpening(key) {
                keepingBoard = true
                openBoard = was
                keepingBoard = false
                return
            }
            if oldValue?.path != now.path { BoardOpening.shared.start(key, BoardOpening.name(now.path)) }
        }
    }
    @ObservationIgnored private var keepingBoard = false
    /// Goes up when a notebook, section or board was made, renamed or removed, so the lists read the folder again.
    var notebooksVersion = 0

    struct BoardTarget: Identifiable {
        let id = UUID()
        /// The board folder, relative to the data folder ("notebooks/Chem/R3/Lesson 1.board").
        var path: String
        /// A place on the board (board units) to show first, e.g. a search hit.
        var focus: CGRect?
        /// A link's end on the board to show first (its box is known once the board is read).
        var focusEnd: JSONValue? = nil
        /// Solve full screen from a question: `focus` across the width, the status bar hidden, Esc back (BoardController.solving).
        var solve = false
        /// Record as it opens (the class card's Record, ClassCard.swift): the board's recorder starts once it has arrived.
        var record = false
        /// Open the board's tutor panel once it has arrived (Learn's "Work it out with the tutor on a board", LearnWeb.swift).
        var tutor = false
        /// The bank's questions this one is among: Previous and Next question on the board (BoardController+Run.swift).
        var run: QuestionRun? = nil
    }

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        var message: String
        var change: Change?
        /// "All subtasks done. Tick “X” too?"
        var offerParent: String?
        /// a button beside the words (the laptop's toast action: a stopped project timer's Log it), and a second one
        var action: ToastAction?
        var also: ToastAction?
        static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
    }

    /// A toast's button: its words, its test id, and what a press does (the bar closes after it).
    struct ToastAction {
        var label: String
        var testId: String
        var run: @MainActor () -> Void
    }

    struct FeedbackStart: Identifiable {
        let id = UUID()
        var screen: String
        /// the screen as it was when the button was pressed (FeedbackPictures.screen)
        var shot: UIImage? = nil
    }
    struct CaptureStart: Identifiable {
        let id = UUID()
        var workstream: String?
        var parent: String?
        var plan: String?
        /// The words the line starts with (the one box's Capture "…").
        var text: String? = nil
        /// A photo it starts with (Share to Nexus › Capture), as JPEG or PNG bytes.
        var photo: Data? = nil
        /// Opens straight on the camera (the Action button's Capture anything, Go's Photo, the + hold menu's Photo).
        var camera = false
        /// A meeting's or class's Capture (its page's Capture button): the recording it is kept with too (nexus sortit.rs `recording`)
        var recording: String? = nil
        var recordingTitle = ""
    }

    init() {
        let (url, picked) = FolderAccess.current()
        folder = url
        pickedFolder = picked
        today = Days.today()
        // a new window takes the read another store made of the same files (launch makes two stores, each new window one more)
        let t0 = Date()
        let got = Self.sharedRead(url, fresh: false)
        snapshot = got.0
        fingerprint = got.1
        HangWatch.note("store: first read in \(Int(Date().timeIntervalSince(t0) * 1000)) ms\(got.2 ? " (kept)" : "")")
        TimeTracker.shared.load(url)
        ShortcutCenter.shared.onWrite = { NotificationCenter.default.post(name: NexusStore.wrote, object: nil) }
        loadShortcuts()
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: Self.wrote, object: nil, queue: .main) { [weak self] n in
            guard let self, (n.object as AnyObject?) !== self else { return }
            if (n.userInfo?["list"] as? Bool) == true { notebooksVersion += 1 }
            reloadIfChanged()
        })
        observers.append(nc.addObserver(forName: Self.readAgain, object: nil, queue: .main) { [weak self] n in
            guard let self, (n.object as AnyObject?) !== self else { return }
            // (files no task screen reads may have come: a recording, a deck)
            if !reloadIfChanged() { filesRead += 1 }
        })
        observers.append(nc.addObserver(forName: Self.folderChanged, object: nil, queue: .main) { [weak self] n in
            guard let self, (n.object as AnyObject?) !== self else { return }
            let (url, picked) = FolderAccess.current()
            folder = url; pickedFolder = picked
            reload()
        })
    }

    /// A store of made-up tasks for the Parts gallery (PartsGallery.swift): it reads no folder and follows no other store.
    init(example: Snapshot) {
        folder = example.root
        pickedFolder = false
        today = Days.today()
        snapshot = example
    }

    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

    /// This store changed the folder: tell sync (through `onWrite` or the notice) and the other windows. Code that writes to
    /// the folder itself (study grades, boards) calls this after.
    /// `touched`: the files or folders written, relative to the folder, when the writer knows them all (sync then looks at those
    /// only, not at every file in the folder).
    func didWrite(listChanged: Bool = false, touched: [String]? = nil) {
        onWrite?(touched)
        var info: [String: Any] = [:]
        if listChanged { info["list"] = true }
        if let touched { info["touched"] = touched }
        NotificationCenter.default.post(name: Self.wrote, object: self, userInfo: info.isEmpty ? nil : info)
    }

    /// Both devices' shortcuts files, read with the folder (Settings › Shortcuts, the keys the app runs).
    private func loadShortcuts() {
        ShortcutCenter.shared.load(root: folder, canWrite: snapshot.isDataFolder && snapshot.readOnlyReason == nil)
    }

    var planning: Planning {
        let s = snapshot, day = today
        if let p = planningKept, p.today == day, p.dayStart == Days.dayStartHour, p.s.loadedAt == s.loadedAt, p.s.root == s.root { return p }
        let p = Planning(s, today: day)
        planningKept = p
        return p
    }
    var editor: TaskEditor { TaskEditor(root: folder, read: FolderAccess.read, write: FolderAccess.write) }
    var folderName: String { pickedFolder ? folder.lastPathComponent : Device.defaultFolder }

    // MARK: reading

    /// Reads the folder again (after an edit, on coming back to the app, or when the files changed underneath).
    func reload() { reload(fresh: true) }

    /// The folder read again after this window's own edit of the tasks: nothing but task files changed.
    private func tasksWritten() { reload(fresh: true, tasksOnly: true) }

    /// `fresh`: read the files even when another store just read them at the same fingerprint (after this store's own edit, which
    /// may not move a file's size or time); otherwise the shared read is taken.
    private func reload(fresh: Bool, stamp known: String? = nil, tasksOnly: Bool = false) {
        let t0 = Date()
        readCount += 1
        if !tasksOnly { filesRead += 1 }
        today = Days.today()
        let got = Self.sharedRead(folder, fresh: fresh, stamp: known)
        snapshot = got.0
        fingerprint = got.1
        HangWatch.note("store: read the folder again in \(Int(Date().timeIntervalSince(t0) * 1000)) ms\(got.2 ? " (kept)" : "")")
        loadShortcuts()
        TimeTracker.shared.load(folder)
        // the iPhone's Live Activity shows today's tasks too (LiveActivities.swift)
        LiveActivities.refresh()
        onReload?()
    }

    /// Goes up at each read of the folder but the one after this window's own task edit, so what only follows other files (the
    /// notebooks, the languages' study, the decks, how many recordings wait) isn't looked at again for every tick.
    private(set) var filesRead = 0

    /// The last read of the folder, shared by every store (each window has one, and the app one more): after a change each store
    /// used to read and parse every task file again on the main thread, one after the other (three reads in a row in his iPad's
    /// freeze reports, Dec 18 2026). Now the first reads it and the others take that read while the files' fingerprint is the same.
    private static var lastRead: (folder: URL, fingerprint: String, snapshot: Snapshot)?

    /// The folder's snapshot and fingerprint, and whether the snapshot was another store's read. The fingerprint is taken first, so
    /// a file changing during the read shows as a change at the next look.
    private static func sharedRead(_ url: URL, fresh: Bool, stamp known: String? = nil) -> (Snapshot, String, Bool) {
        let stamp = known ?? DataFolder.fingerprint(url)
        if !fresh, let r = lastRead, r.folder == url, r.fingerprint == stamp { return (r.snapshot, stamp, true) }
        let s = DataFolder.load(url)
        lastRead = (url, stamp, s)
        return (s, stamp, false)
    }

    /// Today's planning, kept until the folder is read again or the day turns (each screen asks `store.planning` many times a redraw).
    @ObservationIgnored private var planningKept: Planning?
    @ObservationIgnored private var treeCache: (key: String, tree: [Notebook])?

    /// The notebooks under `notebooks/`, read again only after the folder was read again or a notebook or board was made, renamed or
    /// removed. The sidebar and a notebook's page asked for them on every redraw, and with many notebooks (a OneNote import) reading
    /// them is a walk of hundreds of folders on the main thread (the Nov 14 freeze after coming back to the app).
    func notebooks() -> [Notebook] {
        let key = "\(folder.path)|\(notebooksVersion)|\(filesRead)"
        if let c = treeCache, c.key == key { return c.tree }
        let tree = Notebook.list(folder)
        treeCache = (key, tree)
        return tree
    }

    /// Cheap check for another writer; reloads only when something changed. True when the files changed.
    @discardableResult
    func reloadIfChanged() -> Bool {
        take(DataFolder.fingerprint(folder))
    }

    /// `reloadIfChanged` with the files looked at off the main thread, for the look every few seconds while the app is open. A read
    /// made meanwhile (an edit here) is newer than what was looked at: then this look is dropped.
    @MainActor
    func lookForChanges() async -> Bool {
        let root = folder, reads = readCount
        let now = await Task.detached(priority: .utility) { DataFolder.fingerprint(root) }.value
        guard root == folder, reads == readCount else { return false }
        return take(now)
    }

    private func take(_ now: String) -> Bool {
        let changed = now != fingerprint
        if changed || Days.today() != today { reload(fresh: false, stamp: now) }
        return changed
    }

    /// Every read of the folder, of any kind.
    @ObservationIgnored private var readCount = 0

    func useFolder(_ url: URL) {
        do { try FolderAccess.pick(url) } catch { problem = "Couldn't keep access to that folder: \(error.localizedDescription)"; return }
        folder = url; pickedFolder = true
        reload()
        NotificationCenter.default.post(name: Self.folderChanged, object: self)
    }

    func useDefaultFolder() {
        FolderAccess.useDefault()
        let (url, picked) = FolderAccess.current()
        folder = url; pickedFolder = picked
        reload()
        NotificationCenter.default.post(name: Self.folderChanged, object: self)
    }

    /// A board (or a notebook) was written: let sync send it.
    func boardsChanged(listChanged: Bool = false, touched: [String]? = nil) {
        if listChanged { notebooksVersion += 1 }
        didWrite(listChanged: listChanged, touched: touched)
    }

    func makeSample() {
        do { try SampleFolder.make(at: folder, today: today) } catch { problem = error.localizedDescription }
        // the sample folder (a first look, and every UI test) opens a task over the page until one is picked: the UI tests that
        // open a task scroll and close it as a sheet; TaskOpenTests picks the side panel itself
        if !TaskOpenAs.picked { TaskOpenAs.save(.overlay); taskOpenAs = .overlay }
        reload()
        didWrite()
    }

    // MARK: lookups for the screens

    func task(_ id: String?) -> NexusTask? { id.flatMap { snapshot.tasks[$0] } }
    func workstream(_ id: String?) -> Workstream? { id.flatMap { snapshot.workstreams[$0] } }
    func workstreamName(_ t: NexusTask) -> String { workstream(t.workstream)?.name ?? "Inbox" }
    func color(_ t: NexusTask) -> Color { color(workstream: t.workstream) }
    func color(workstream id: String?) -> Color {
        guard let w = workstream(id) else { return .secondary }
        return Theme.workstream(w.color, key: w.id)
    }
    func canEdit(_ t: NexusTask) -> Bool { t.hasId && snapshot.canEdit(t.file) }
    func open(_ t: NexusTask) { openTaskId = t.id }

    // MARK: edits (each reloads and shows the undo bar)

    @discardableResult
    private func perform(_ make: (TaskEditor, Snapshot) throws -> Change) -> Bool {
        do {
            let c = try make(editor, snapshot)
            tasksWritten()
            // (the files named: sync then looks at those only and the shared backend takes in those only. Unnamed, every tick made
            // both go over the whole folder: `Backend.reload` in his iPad's freeze reports, Dec 21 2026)
            didWrite(touched: c.paths)
            toast = Toast(message: c.message, change: c, offerParent: c.offerParent)
            recordAction(c)
            return true
        } catch {
            problem = "\(error)"
            reload()
            return false
        }
    }

    /// Done or not done. A repeat is ticked for its day (`day`, a Planner card's, else today; or its coming day) only, so it comes
    /// back (NexusCore TaskEditor).
    func toggleDone(_ t: NexusTask, on day: String? = nil) {
        if t.isDone(on: day ?? today) { perform { try $0.untick(t, in: $1, today: today, on: day) } } else {
            TimeTracker.shared.ticked(t, store: self) // a timer on it (or a subtask the tick ticks) stops
            perform { try $0.tick(t, in: $1, today: today, on: day) }
        }
    }

    func plan(_ t: NexusTask, on day: String, time: String? = nil) { perform { try $0.plan(t, on: day, time: time, in: $1) } }
    func unplan(_ t: NexusTask, from day: String) { perform { try $0.unplan(t, from: day, in: $1) } }
    func setPlan(_ t: NexusTask, _ plan: [PlanEntry]) { perform { try $0.setPlan(t, plan, in: $1) } }
    /// Moves a planned day (the Planner's drag); `from` nil adds the day.
    func move(_ t: NexusTask, from: String?, to: String) { perform { try $0.move(t, from: from, to: to, in: $1) } }
    /// Several tasks' plans as one step with one Undo: the evening shutdown's Close the day, the Weekly review's All to tomorrow.
    /// False when nothing was written.
    @discardableResult
    func setPlans(_ plans: [(task: NexusTask, plan: [PlanEntry])], message: String) -> Bool {
        guard !plans.isEmpty else { return false }
        return perform { try $0.setPlans(plans, in: $1, message: message) }
    }
    /// Even out: every move as one step (the Planner's Even out the week), with one Undo.
    func evenOut(_ moves: [WeekPlan.Move]) {
        let plans = WeekPlan.plans(after: moves).filter { canEdit($0.task) }
        guard !plans.isEmpty else { toast = Toast(message: "Nothing here can move: it has a time, or no day before its deadline has room"); return }
        let what: String = plans.count == 1 ? "Moved \"\(plans[0].task.text)\" to a day with room" : "Moved \(plans.count) tasks to days with room"
        perform { try $0.setPlans(plans, in: $1, message: what) }
    }
    /// Gives a task a time on a day (planning it that day), or takes the time off (nil): Today's day card.
    func setTime(_ t: NexusTask, on day: String, _ time: String?) {
        var p = t.plan.filter { $0.day != day }
        p.append(PlanEntry(day: day, time: time))
        perform { try $0.setPlan(t, p, in: $1, message: time.map { "At \(Self.clockText($0)): \(t.text)" } ?? "No time: \(t.text)") }
    }

    /// Plans a task today at a time in one write, taking it off the day it slipped from (`from`; else the latest earlier planned day,
    /// or tomorrow): a drop on Today's hours, and Slipped's "Put them there".
    func planToday(_ t: NexusTask, at time: String, from: String? = nil) {
        let tomorrow = Days.add(today, 1)
        let off = from ?? t.plannedDays.filter { $0 < today }.max() ?? (t.plannedDays.contains(tomorrow) && !t.plannedDays.contains(today) ? tomorrow : nil)
        var p = t.plan.filter { $0.day != today && $0.day != off }
        p.append(PlanEntry(day: today, time: time))
        perform { try $0.setPlan(t, p, in: $1, message: "At \(Self.clockText(time)) today: \(t.text)") }
    }

    /// Your own order of a day's untimed tasks (Today's drag), kept in the synced `nexus-day-order.yaml` as on the laptop.
    func setDayOrder(_ day: String, _ ids: [String]) {
        guard snapshot.readOnlyReason == nil else { problem = snapshot.readOnlyReason; return }
        let url = folder.appendingPathComponent(DayOrder.file)
        let text = DayOrder.text(DayOrder.with(snapshot.dayOrder, day: day, keys: ids), today: today)
        do {
            try FolderAccess.write(url, text)
            reload()
            didWrite(touched: [DayOrder.file])
        } catch {
            problem = "Couldn't save your order: \(error.localizedDescription)"
        }
    }

    /// "16:00" as "4:00", as the new look's lists show a time.
    static func clockText(_ hm: String) -> String {
        guard let m = DayOrder.minutes(hm) else { return hm }
        let h = (m / 60) % 12
        return "\(h == 0 ? 12 : h):" + String(format: "%02d", m % 60)
    }
    func setDue(_ t: NexusTask, _ day: String?) { perform { try $0.setDue(t, day, in: $1) } }
    func setKey(_ t: NexusTask, _ on: Bool) { perform { try $0.setKey(t, on, in: $1) } }
    func setSomeday(_ t: NexusTask, _ on: Bool) { perform { try $0.setSomeday(t, on, in: $1) } }
    func setSometime(_ t: NexusTask, _ value: String?) { perform { try $0.setSometime(t, value, in: $1) } }
    /// its other places (`also:`, one task several places)
    func setAlso(_ t: NexusTask, _ ids: [String]) { perform { try $0.setAlso(t, ids, in: $1) } }
    func setTitle(_ t: NexusTask, _ title: String) { perform { try $0.setTitle(t, title, in: $1) } }
    func setEstimate(_ t: NexusTask, _ est: String?) { perform { try $0.setEstimate(t, est, in: $1) } }
    func setWaiting(_ t: NexusTask, on who: String?, since: String?) { perform { try $0.setWaiting(t, on: who, since: since, in: $1) } }
    /// whom to ask it when you next meet them (NexusCore AskNext)
    func setAsk(_ t: NexusTask, _ who: String?) { perform { try $0.setAsk(t, who, in: $1) } }
    func setRepeat(_ t: NexusTask, _ r: NexusCore.Repeat?) { perform { try $0.setRepeat(t, r, in: $1, today: today) } }
    func setTags(_ t: NexusTask, _ tags: [String]) { perform { try $0.setTags(t, tags, in: $1) } }
    func setNote(_ t: NexusTask, _ note: String?) { perform { try $0.setNote(t, note, in: $1) } }
    /// The task's notes board (Boards/TaskNotesBoard.swift); here because `perform` is private to this file.
    func setBoard(_ t: NexusTask, _ board: String?) { perform { try $0.setBoard(t, board, in: $1) } }
    /// Where it came from (`source: {url, label}`): the page shared into Nexus, as the laptop links a task to its mail or board.
    func setSource(_ t: NexusTask, url: String?, label: String?) { perform { try $0.setSource(t, url: url, label: label, in: $1) } }
    /// Deletes a task and everything under it (Undo on the bar puts it back): the task panel's Delete.
    func delete(_ t: NexusTask) { perform { try $0.delete(t, in: $1) } }
    /// Moves a task with its subtasks to another subject's list (nil: the Inbox): the task panel's subject menu.
    func moveTask(_ t: NexusTask, to workstream: String?) { perform { try $0.moveTask(t, to: workstream, in: $1) } }
    /// Several moves as one step with one Undo (the Inbox's "File N where they point").
    func moveTasks(_ moves: [(task: NexusTask, to: String?)], message: String) { perform { try $0.moveTasks(moves, in: $1, message: message) } }
    /// Several edits as one step with one Undo (the Inbox: NexusCore TaskEditor.together).
    func together(_ message: String, _ steps: [(TaskEditor, Snapshot) throws -> Change]) {
        guard !steps.isEmpty else { return }
        perform { editor, s in try editor.together(steps.map { step in { try step($0, s) } }, message: message) }
    }
    /// The checklist's moves: under the one above, back out after its parent, up or down among the ones beside it.
    func nest(_ t: NexusTask) { perform { try $0.nest(t, in: $1) } }
    func unnest(_ t: NexusTask) { perform { try $0.unnest(t, in: $1) } }
    func shift(_ t: NexusTask, by step: Int) { perform { try $0.shift(t, by: step, in: $1) } }

    /// Adds a task to a workstream (nil = the Inbox) or under `parent`. Returns its id. `extras` (a typed repeat, waiting on, #tags)
    /// are written straight after, in the same Undo.
    @discardableResult
    func add(title: String, workstream: String?, parent: NexusTask? = nil, due: String? = nil, plan: [PlanEntry] = [], key: Bool = false, est: String? = nil,
             extras: CaptureFacts? = nil) -> String? {
        let file = parent?.file ?? self.workstream(workstream)?.tasksFile ?? "inbox.yaml"
        do {
            var (c, id) = try editor.add(title: title, to: file, parent: parent, due: due, plan: plan, key: key, est: est, in: snapshot, today: today)
            if let x = extras, x.every != nil || x.waiting != nil || !x.tags.isEmpty || x.sometime != nil || x.ask != nil {
                let s = DataFolder.load(folder)
                if let t = s.tasks[id] {
                    do {
                        if let r = x.every {
                            c.after = try editor.setRepeat(t, r.rule, in: s, today: today).after
                        }
                        if let w = x.waiting { c.after = try editor.setWaiting(t, on: w.on, since: w.since, in: s).after }
                        if !x.tags.isEmpty { c.after = try editor.setTags(t, x.tags, in: s).after }
                        if let v = x.sometime { c.after = try editor.setSometime(t, v, in: s).after }
                        if let who = x.ask { c.after = try editor.setAsk(t, who, in: s).after }
                    } catch {
                        problem = "Added, but couldn't write all of it: \(error)"
                    }
                }
            }
            tasksWritten()
            didWrite(touched: c.paths)
            // every add's bar (Added.swift): where it went, Open, and the change's own Undo
            let place = parent.map { "“\($0.text)”" } ?? self.workstream(workstream)?.name ?? "the Inbox"
            let waits: String? = task(id)?.isQuietAsk == true ? task(id)?.ask : nil
            var bar = Toast(message: waits.map { Added.waits(title, $0) } ?? Added.words(title, place), change: c)
            bar.action = ToastAction(label: "Open", testId: "toast-added-open") { [weak self] in self?.openTaskId = id }
            toast = bar
            recordAction(c)
            return id
        } catch {
            problem = "\(error)"
            return nil
        }
    }

    /// `add` for a task that came from somewhere else (a message's task card), one thing, one task (TaskPlace, Dec 17 2026): a task
    /// he already has for it gets "Also from <from>" in its note instead of a second task; a step of a task he has (an essay prompt)
    /// goes inside it with its day. Returns the task's id (the one made, or the one he had).
    @discardableResult
    func addPlaced(title: String, workstream: String?, due: String? = nil, from: String) -> String? {
        let place = TaskPlace.find(title: title, due: due, subject: workstream, folder: folder)
        if case .same(let id, let have) = place, let t = snapshot.tasks[id] {
            if let n = TaskPlace.linkedNote(t.note, from: from, title: title, note: nil) {
                perform { e, s in var c = try e.setNote(t, n, in: s); c.message = "Already a task: “\(have)”, noted there"; return c }
            } else {
                toast = Toast(message: "Already a task: “\(have)”")
            }
            return id
        }
        if case .under(let id, _) = place, let parent = snapshot.tasks[id] {
            return add(title: title, workstream: parent.workstream, parent: parent, due: due)
        }
        return add(title: title, workstream: workstream, due: due)
    }

    /// What a text save that didn't write the file says to the editor: `kept` when the words are safe in a conflict copy.
    struct TextSaveNote { let message: String; let kept: Bool }

    /// Writes a whole text file of the data folder (a workstream's notes.md), with Undo on the bar. `base` is the text as the
    /// editor opened it: when the file has changed since (a laptop edit synced in), the file is left alone and `text` goes to
    /// a conflict copy beside it, named as the hub names them; the returned note tells the editor.
    @discardableResult
    func writeText(_ rel: String, _ text: String, base: String? = nil, message: String) -> TextSaveNote? {
        if let r = snapshot.readOnlyReason { return TextSaveNote(message: r, kept: false) }
        let url = folder.appendingPathComponent(rel)
        let before = (try? FolderAccess.read(url)) ?? ""
        guard text != before else { return nil }
        if let base, before != base {
            let device = UserDefaults.standard.string(forKey: "sync.deviceName") ?? Device.name
            let now = Date()
            var n = 1
            var copy = SyncPaths.conflictCopyPath(rel, device: device, at: now, n: n)
            while n < 50 && FileManager.default.fileExists(atPath: folder.appendingPathComponent(copy).path) {
                n += 1
                copy = SyncPaths.conflictCopyPath(rel, device: device, at: now, n: n)
            }
            do {
                try FolderAccess.write(folder.appendingPathComponent(copy), text)
                reload()
                didWrite(touched: [copy])
                let name = (copy as NSString).lastPathComponent
                return TextSaveNote(message: "This file changed on another device while you were editing, so it was left as it is. Your version is saved beside it as “\(name)”.", kept: true)
            } catch {
                return TextSaveNote(message: "This file changed on another device while you were editing, and your version couldn't be saved beside it (\(error.localizedDescription)). Your text is still here: copy it before closing.", kept: false)
            }
        }
        do {
            try FolderAccess.write(url, text)
            reload()
            didWrite(touched: [rel])
            toast = Toast(message: message, change: Change(file: rel, before: before, after: text, message: message))
            return nil
        } catch {
            return TextSaveNote(message: "Couldn't save \(rel): \(error.localizedDescription). Your text is still here.", kept: false)
        }
    }

    // MARK: workstream edits (NexusCore WorkstreamEditor: the laptop's New workstream, Rename, Move, Park, Colour, decisions, sessions)

    var workstreamEditor: WorkstreamEditor { WorkstreamEditor(root: folder, read: FolderAccess.read, write: FolderAccess.write) }

    /// One workstream edit: written, the folder read again, sync told, the undo bar shown. Returns false when it couldn't be made.
    @discardableResult
    private func performWs(list: Bool = false, _ make: (WorkstreamEditor, Snapshot) throws -> Change) -> Bool {
        do {
            let c = try make(workstreamEditor, snapshot)
            reload()
            didWrite(listChanged: list, touched: list ? nil : c.paths)
            toast = Toast(message: c.message, change: c)
            recordAction(c)
            return true
        } catch {
            problem = "\(error)"
            reload()
            return false
        }
    }

    /// A new workstream in a group; returns its id.
    func createWorkstream(in group: String, name: String) -> String? {
        var id: String?
        performWs(list: true) { ed, s in let (c, made) = try ed.create(group: group, name: name, in: s); id = made; return c }
        return id
    }
    /// A client's own project (ClientProject), started from its overview; Undo on the bar.
    func startProject(for c: Client) {
        performWs(list: true) { try $0.createProject(client: c.id, named: c.name, in: $1).0 }
    }
    func renameWorkstream(_ w: Workstream, to name: String) { performWs { try $0.rename(w, to: name, in: $1) } }
    func moveWorkstream(_ w: Workstream, to group: String) { performWs(list: true) { try $0.move(w, to: group, in: $1) } }
    func parkWorkstream(_ w: Workstream, _ on: Bool) { performWs { try $0.park(w, on, in: $1) } }
    func colorWorkstream(_ w: Workstream, _ color: String?) { performWs { try $0.color(w, color, in: $1) } }
    func weekGoal(_ w: Workstream, _ minutes: Int?) { performWs { try $0.weekGoal(w, minutes, in: $1) } }
    func moveProject(_ w: Workstream, to stage: String) { performWs { try $0.stage(w, stage, today: today, in: $1) } }
    @discardableResult
    func setMilestone(_ w: Workstream, goal: String, next: String, due: String?) -> Bool { performWs { try $0.milestone(w, goal: goal, next: next, due: due, in: $1) } }
    func addDecision(_ w: Workstream, _ text: String) { performWs { try $0.decision(w, text, date: today, in: $1) } }
    /// Change a decision where it stands, or take it out (`to` empty); Undo on the bar.
    func changeDecision(_ w: Workstream, date: String?, _ what: String, to: String) {
        performWs { try $0.changeDecision(w, date: date, what, to: to, in: $1) }
    }
    /// A person's new session note (and its task when asked); returns the note's path.
    func newSession(_ w: Workstream, title: String, task: Bool) -> String? {
        var path: String?
        performWs { ed, s in let (c, p) = try ed.session(w, title: title, date: today, task: task, in: s, today: today); path = p; return c }
        return path
    }

    func undo() {
        guard let c = toast?.change else { return }
        let was = toast?.id
        do { try editor.undo(c); markRecordedUndone(was); toast = Toast(message: "Undone") } catch { problem = "\(error)" }
        reload()
        didWrite(listChanged: c.moved != nil || c.created, touched: c.created ? nil : c.paths)
    }

    func tickOfferedParent() {
        guard let id = toast?.offerParent, let p = task(id) else { return }
        perform { try $0.tick(p, in: $1, today: today) }
    }
}

import SwiftUI
import NexusCore

/// Time tracking on the iPad and the iPhone (nexus docs/data-format.md "Time tracking"; the pure half is NexusCore TimeLog): every
/// device's `time/<device>/<month>.yaml`, read with the folder, the one timer that runs, and start / stop / add / change / remove.
/// This device writes `time/ipad/…` or `time/iphone/…`; stopping a timer another device started sets `end` on that device's line
/// (one timer runs at a time across the devices). Shared by every window; each write tells sync through the window's store.
@Observable
final class TimeTracker {
    static let shared = TimeTracker()

    /// Every session in every file.
    private(set) var entries: [TimeLog.Entry] = [] { didSet { ended = nil } }
    /// what the ended sessions add up to by task, kept until a session changes
    @ObservationIgnored private var ended: [String: TimeInterval]?
    /// Files that do not parse (or were written by a newer Nexus), said on the Time screen.
    private(set) var problems: [String] = []
    /// Since when the study watch counts (`study-watch.yaml`; no file yet: the first watch).
    private(set) var watch = StudyWatch.File()
    /// Time's Timer tab shows, which has the running timer large
    var onDial = false
    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private var stamp = ""
    private static let months = KeptFiles<[TimeLog.Entry]>()

    /// This device's name in the files.
    static var device: String { Device.isPhone ? "iphone" : "ipad" }

    // MARK: reading

    /// Reads the time files again when any changed (the store calls this on every read of the folder).
    func load(_ root: URL, force: Bool = false) {
        var files: [(rel: String, url: URL)] = []
        let watchFile = root.appendingPathComponent(StudyWatch.path)
        var key = root.path + "|watch:" + (FolderScan.stamp(watchFile.path) ?? "")
        for d in FolderScan.folders(root.path + "/" + TimeLog.dir) {
            for f in FolderScan.items(root.path + "/" + TimeLog.dir + "/" + d) {
                let rel = "\(TimeLog.dir)/\(d)/\(f.name)"
                guard TimeLog.device(ofPath: rel) != nil else { continue }
                key += "|\(rel):\(FolderScan.stamp(root.path + "/" + rel) ?? "")"
                files.append((rel, root.appendingPathComponent(rel)))
            }
        }
        guard force || key != stamp || folder != root else { return }
        folder = root; stamp = key
        var all: [TimeLog.Entry] = [], bad: [String] = []
        for (rel, url) in files {
            guard let text = try? FolderAccess.read(url) else { continue }
            do {
                // (a month that is over never changes: only the files that did are parsed again)
                all += try Self.months.get(url.path, Data(text.utf8)) { text -> [TimeLog.Entry] in
                    let dev = TimeLog.device(ofPath: rel) ?? ""
                    return try TimeLog.parse(text).entries.map { var e = $0; e.path = rel; e.device = dev; return e }
                }
            } catch {
                bad.append("\(rel) \(error)")
            }
        }
        entries = all
        problems = bad
        watch = StudyWatch.read(try? FolderAccess.read(watchFile))
        // the running timer on the iPhone's Lock Screen (LiveActivities.swift), and the focus Shortcuts can ask about (FocusMode.swift)
        LiveActivities.refresh()
        FocusMode.update(after: self)
    }

    // MARK: what is there

    var running: [TimeLog.Entry] { TimeLog.running(entries) }
    var current: TimeLog.Entry? { running.first }
    func isRunning(_ id: String) -> Bool { entries.contains { $0.running && $0.task == id } }

    /// The task and every subtask under it.
    static func ids(under id: String, in s: Snapshot) -> Set<String> { s.withSubtasks(id) }

    /// Seconds spent on a task (and its subtasks), a running timer counted to `now`.
    func seconds(_ id: String, in s: Snapshot, subs: Bool = true, now: Date = Date()) -> TimeInterval {
        let ids = subs ? Self.ids(under: id, in: s) : [id]
        return entries.filter { ids.contains($0.task) }.reduce(0) { $0 + $1.seconds(now: now) }
    }

    /// Seconds by the task they were tracked on, for a list of tasks.
    func byTask() -> [String: TimeInterval] {
        let going = running, kept = ended ?? TimeLog.byTask(entries.filter { !$0.running })
        ended = kept
        return kept.merging(TimeLog.byTask(going)) { $0 + $1 }
    }

    func sessions(of id: String, in s: Snapshot, subs: Bool = true) -> [TimeLog.Entry] {
        let ids = subs ? Self.ids(under: id, in: s) : [id]
        return entries.filter { ids.contains($0.task) }.sorted { ($0.startDate ?? .distantPast) > ($1.startDate ?? .distantPast) }
    }

    func title(_ e: TimeLog.Entry, in s: Snapshot) -> String {
        if let t = s.tasks[e.task] { return t.text }
        return e.title.isEmpty ? "A task that is gone" : e.title
    }

    // MARK: writing

    /// One file changed from what is on disk now (nil from `change`: nothing to write). The undo bar gets the change.
    @discardableResult
    private func edit(_ rel: String, store: NexusStore, message: String? = nil, _ change: (String?) -> String?) -> Bool {
        guard store.snapshot.readOnlyReason == nil else { store.problem = store.snapshot.readOnlyReason; return false }
        let url = store.folder.appendingPathComponent(rel)
        let before = try? FolderAccess.read(url)
        guard let after = change(before), after != before else { return false }
        do {
            try FolderAccess.write(url, after)
        } catch {
            store.problem = "Couldn't save \(rel): \(error.localizedDescription)"
            return false
        }
        load(store.folder, force: true)
        store.didWrite(touched: [rel])
        if let message {
            var c = Change(file: rel, before: before ?? "", after: after, message: message)
            // (a new month's file stays, empty, after an Undo; the watch's own file goes again)
            c.created = before == nil && rel == StudyWatch.path
            store.toast = .init(message: message, change: c)
        }
        return true
    }

    /// A finished study watch: the next one counts from now, with Undo.
    func anotherWatch(store: NexusStore) {
        edit(StudyWatch.path, store: store, message: "Started another watch") { StudyWatch.another($0, now: Date()) }
    }

    private func put(_ e: TimeLog.Entry, _ next: TimeLog.Entry?, store: NexusStore, message: String? = nil) -> Bool {
        edit(e.path, store: store, message: message) { text in
            guard let text else { return nil }
            return TimeLog.replace(text, was: e, with: next.map { TimeLog.Entry(task: e.task, title: e.title, start: $0.start, end: $0.end, goal: $0.goal, note: $0.note) })
        }
    }

    private func stopAll(_ list: [TimeLog.Entry], at: Date, store: NexusStore, message: String? = nil) {
        for (i, e) in list.enumerated() {
            var x = e
            x.end = TimeLog.stamp((e.startDate ?? at) > at ? (e.startDate ?? at) : at)
            _ = put(e, x, store: store, message: i == 0 ? message : nil)
        }
    }

    /// A timer on `task` (a focus of `goal` minutes when given); every timer that runs stops first.
    func start(_ task: NexusTask, goal: Int? = nil, store: NexusStore) {
        let now = Date()
        let was = running
        if !was.isEmpty { stopAll(was, at: now, store: store) }
        var at = now
        while entries.contains(where: { $0.task == task.id && $0.start == TimeLog.stamp(at) }) { at = at.addingTimeInterval(1) }
        let e = TimeLog.Entry(task: task.id, title: task.title, start: TimeLog.stamp(at), goal: goal)
        let rel = TimeLog.file(device: Self.device, start: at)
        edit(rel, store: store) { TimeLog.append($0, device: Self.device, e) }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if FocusMode.counts(goal: goal) { FocusMode.runShortcut(on: true) }
    }

    /// A timer on a subject with words, or on words only (a study group's session joined in Messages), a focus of `goal` minutes:
    /// kept on `study:<subject>` (or `study:` with no subject), as the laptop's `timeStart {study?, title, goal}` writes it; every
    /// timer that runs stops first.
    func start(title: String, goal: Int?, subject: String? = nil, store: NexusStore) {
        let now = Date()
        let was = running
        if !was.isEmpty { stopAll(was, at: now, store: store) }
        let task: String = Self.study + (subject ?? "")
        var at = now
        while entries.contains(where: { $0.task == task && $0.start == TimeLog.stamp(at) }) { at = at.addingTimeInterval(1) }
        let e = TimeLog.Entry(task: task, title: title, start: TimeLog.stamp(at), goal: goal)
        edit(TimeLog.file(device: Self.device, start: at), store: store) { TimeLog.append($0, device: Self.device, e) }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if FocusMode.counts(goal: goal) { FocusMode.runShortcut(on: true) }
    }

    /// Resume on a session: its task, or its subject and words, timed again from now (a new session on the same thing, so its
    /// time adds up), as the laptop's `timeContinue {device, task, start}`. A session on a task that is gone can't be resumed.
    func resume(_ e: TimeLog.Entry, store: NexusStore) {
        if let t = store.task(e.task) { start(t, store: store); return }
        guard e.task.hasPrefix(Self.study) else { return }
        let subject = String(e.task.dropFirst(Self.study.count))
        start(title: e.title, goal: nil, subject: subject.isEmpty ? nil : subject, store: store)
    }

    /// Resume is offered on a stopped session whose task (or subject words) can be timed, and not while that same thing runs.
    func canResume(_ e: TimeLog.Entry, store: NexusStore) -> Bool {
        let onTask = store.task(e.task) != nil
        guard !e.running, onTask || e.task.hasPrefix(Self.study) else { return false }
        return !running.contains { $0.task == e.task && (onTask || $0.title == e.title) }
    }

    /// Stops every timer that runs (Undo on the bar: it runs on).
    func stop(store: NexusStore) {
        let list = running
        guard let first = list.first else { return }
        let wasFocus = focus != nil || FocusMode.everyTimer
        defer { if wasFocus { FocusMode.runShortcut(on: false) } }
        let seconds: TimeInterval = first.seconds()
        let words = TimeLog.spent(seconds)
        stopAll(list, at: Date(), store: store, message: "Stopped: \(words.isEmpty ? "under a minute" : words) on \(title(first, in: store.snapshot))")
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        offerLogIt(first, seconds: seconds, store: store)
    }

    /// A stopped timer on a side project's task (a minute or more): the bar offers Log it, a progress line in the project's log
    /// through the laptop's `projLog` (Undo takes the note away), and, when the project keeps an engineering notebook (an entry
    /// already, or a team), Notebook entry: its page with the template's Goal and Hours filled (the laptop's timer.tsx
    /// offerLogIt). A core without projLog offers neither.
    private func offerLogIt(_ e: TimeLog.Entry, seconds: TimeInterval, store: NexusStore) {
        guard store.snapshot.readOnlyReason == nil, let ws = Projects.logItProject(task: e.task, seconds: seconds, in: store.snapshot) else { return }
        let folder = store.folder
        let said: String = self.title(e, in: store.snapshot)
        let line: String = Projects.logItTitle(said, project: ws.name)
        let standing = Projects.standing(DataFolder.text(folder, ws.folder + "/workstream.yaml") ?? "")
        let files: [String] = DataFolder.files(folder, in: ws.folder).map { $0.path }
        let log = Projects.log(folder: ws.folder, files: files) { DataFolder.text(folder, $0) }
        let notebook: Bool = Projects.keepsNotebook(standing, log: log)
        let hours: String = Projects.hours(seconds)
        let team: String = standing.team ?? ""
        Task { @MainActor in
            let can: Bool = await Task.detached(priority: .utility) { SharedBackend.shared.knows("projLog", folder: folder) }.value
            guard can, let was = store.toast else { return }
            // a new bar (a new id), so it stays the longer time a bar with something to press gets
            var toast = NexusStore.Toast(message: was.message, change: was.change)
            toast.action = .init(label: "Log it", testId: "toast-log-it") {
                TimeTracker.logIt(ws, title: line, seconds: seconds, store: store)
            }
            if notebook {
                toast.also = .init(label: "Notebook entry", testId: "toast-notebook") {
                    NotebookAsk.shared.pending = .init(project: ws.id, goal: line, hours: hours, team: team)
                    if let url = URL(string: "nexus://subject/\(ws.id)") { WindowRouter.shared.link = url }
                }
            }
            store.toast = toast
        }
    }

    /// Log it: the progress line through projLog, off the main thread, with Undo (the note it wrote goes).
    private static func logIt(_ ws: Workstream, title: String, seconds: TimeInterval, store: NexusStore) {
        let folder = store.folder
        let args: [(String, JSONValue)] = Projects.logItArgs(project: ws.id, title: title, seconds: seconds)
        let name: String = ws.name
        Task { @MainActor in
            do {
                let v: JSONValue = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                    try SharedBackend.shared.call("projLog", args, folder: folder)
                }.value
                store.reload()
                let rel: String = v["path"]?.string ?? ""
                let said: String = v["title"]?.string ?? title
                let message = "Logged “\(said)” in \(name)'s log"
                if rel.isEmpty {
                    store.didWrite(listChanged: true)
                    store.toast = .init(message: message)
                } else {
                    store.didWrite(listChanged: true, touched: [rel])
                    let after: String = DataFolder.text(folder, rel) ?? ""
                    var change = Change(file: rel, before: "", after: after, message: message)
                    change.created = true
                    store.toast = .init(message: message, change: change)
                }
            } catch {
                let why: String = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
                store.toast = .init(message: "Could not log that: \(why)")
            }
        }
    }

    func toggle(_ task: NexusTask, store: NexusStore) {
        if isRunning(task.id) { stop(store: store) } else { start(task, store: store) }
    }

    /// A task (and the subtasks the tick ticks) was ticked off here: its timer stops.
    func ticked(_ task: NexusTask, store: NexusStore) {
        let ids = Self.ids(under: task.id, in: store.snapshot)
        let hit = running.filter { ids.contains($0.task) }
        guard !hit.isEmpty else { return }
        stopAll(hit, at: Date(), store: store)
    }

    /// Done with the running timer's task: ticked, which stops the timer (Undo on the bar), and iOS's own Focus let go as Stop does.
    func done(_ task: NexusTask, store: NexusStore) {
        guard !task.isDone(on: store.today) else { return }
        let wasFocus: Bool = focus != nil || FocusMode.everyTimer
        store.toggleDone(task)
        if wasFocus && current == nil { FocusMode.runShortcut(on: false) }
    }

    /// Time put in by hand: [from, to) on `task`.
    func add(_ task: NexusTask, from: Date, to: Date, store: NexusStore) {
        guard to > from else { store.problem = "The end has to be after the start."; return }
        let e = TimeLog.Entry(task: task.id, title: task.title, start: TimeLog.stamp(from), end: TimeLog.stamp(to))
        edit(TimeLog.file(device: Self.device, start: from), store: store, message: "Added \(TimeLog.spent(to.timeIntervalSince(from))) to \(task.text)") {
            TimeLog.append($0, device: Self.device, e)
        }
    }

    /// Time put in by hand on a class or project, not a task (a class, an hour at the library): a `study:<id>` session, as the
    /// laptop's Time screen "Add time" writes it.
    func addStudy(_ w: Workstream, from: Date, to: Date, store: NexusStore) {
        guard to > from else { store.problem = "The end has to be after the start."; return }
        let e = TimeLog.Entry(task: Self.study + w.id, title: "\(w.name): study", start: TimeLog.stamp(from), end: TimeLog.stamp(to))
        edit(TimeLog.file(device: Self.device, start: from), store: store, message: "Added \(TimeLog.spent(to.timeIntervalSince(from))) to \(w.name)") {
            TimeLog.append($0, device: Self.device, e)
        }
    }

    /// Time a study tool counted itself (a practice set), on the subject with the tool's own title and no word about it: at least a
    /// minute, and nothing while a timer runs, which counts it already (the laptop's logStudy). True when it was put in or needn't be.
    @discardableResult
    func studied(_ w: Workstream, title: String, seconds: Double, to: Date = Date(), store: NexusStore) -> Bool {
        if current != nil { return true }
        guard seconds >= 60 else { return false }
        let from = to.addingTimeInterval(-seconds)
        let e = TimeLog.Entry(task: Self.study + w.id, title: title, start: TimeLog.stamp(from), end: TimeLog.stamp(to))
        return edit(TimeLog.file(device: Self.device, start: from), store: store) { TimeLog.append($0, device: Self.device, e) }
    }
    /// The laptop's prefix for time on a subject rather than a task (backend time.rs STUDY).
    static let study = "study:"

    /// A session's times changed (`to` nil: it keeps running).
    func change(_ e: TimeLog.Entry, from: Date, to: Date?, store: NexusStore) {
        if let to, to <= from { store.problem = "The end has to be after the start."; return }
        let next = TimeLog.Entry(task: e.task, title: e.title, start: TimeLog.stamp(from), end: to.map { TimeLog.stamp($0) }, goal: e.goal, note: e.note)
        _ = put(e, next, store: store, message: "Changed a session of \(title(e, in: store.snapshot))")
    }

    /// A session changed in place (Time › Sessions): its times when `times` moved, and what got done, in one edit with Undo. The id it
    /// has after it; nil when nothing was written.
    func amend(_ e: TimeLog.Entry, times: SessionTimes, note: String, store: NexusStore) -> String? {
        var x = e
        if times.moved {
            x.start = TimeLog.stamp(times.start)
            x.end = times.end.map { TimeLog.stamp($0) }
        }
        let n = note.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        x.note = n.isEmpty ? nil : n
        return put(e, x, store: store, message: "Changed a session of \(title(e, in: store.snapshot))") ? x.id : nil
    }

    /// What a session's time counts toward: a class or project, "" the Inbox, "__gone" what is no longer there.
    static func place(_ e: TimeLog.Entry, in s: Snapshot) -> String {
        if let t = s.tasks[e.task] { return t.workstream ?? "" }
        guard e.task.hasPrefix(study) else { return "__gone" }
        let id = String(e.task.dropFirst(study.count))
        return id.isEmpty ? "" : s.workstreams[id] == nil ? "__gone" : id
    }

    // MARK: the daily goal

    /// The daily goal is the Study habit's when there is one: its goal changed on its line of habits/habits.yaml, with Undo.
    func dayGoal(_ h: HabitBoard.Habit, _ minutes: Int, store: NexusStore) {
        var found = true
        let ok = edit("habits/habits.yaml", store: store, message: "\(h.name): \(TimeLog.spent(TimeInterval(minutes * 60))) a day") { text in
            let next = text.flatMap { TimeGoalRules.habitGoal($0, id: h.id, minutes: minutes) }
            found = next != nil
            return next
        }
        if ok { store.reload() } else if !found { store.problem = "\(h.name) isn't in habits/habits.yaml as Nexus writes it. Change its goal in Habits." }
    }

    // MARK: a break

    /// The timer stopped for a break from the Time screen: kept while the app runs, as the laptop's `timerBreak` keeps its own.
    struct Break {
        let entry: TimeLog.Entry
        let since: Date
        var studied: TimeInterval { max(0, since.timeIntervalSince(entry.startDate ?? since)) }
    }
    private var rest: Break?

    /// The break going on: over once anything runs, or ran since (a timer started on another device too).
    var onBreak: Break? {
        guard let rest, current == nil else { return nil }
        for e in entries where e.start != rest.entry.start {
            if let s = e.startDate, s >= rest.since { return nil }
        }
        return rest
    }

    /// Break: the timer stops, and Back to it starts the same thing again.
    func takeBreak(store: NexusStore) {
        guard let e = current else { return }
        stop(store: store)
        guard current == nil else { return }
        // stamps are whole seconds
        rest = Break(entry: e, since: Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down)))
    }

    /// Back to it: a plain timer on the same thing, a new session so its time adds up (the laptop's `timerResume`).
    func backFromBreak(store: NexusStore) {
        guard let b = rest else { return }
        rest = nil
        // a task that is gone goes on as words, as the laptop's does
        if store.task(b.entry.task) == nil, !b.entry.task.hasPrefix(Self.study) {
            start(title: b.entry.title, goal: nil, store: store)
        } else {
            resume(b.entry, store: store)
        }
    }

    func endBreak() { rest = nil }

    // MARK: focus

    /// The running timer when it is a focus.
    var focus: TimeLog.Entry? { current.flatMap { $0.goal != nil ? $0 : nil } }

    /// The running timer made a focus of `minutes` (0: a plain timer again).
    func setFocus(_ minutes: Int, store: NexusStore) {
        guard let e = current else { return }
        var x = e
        x.goal = minutes > 0 ? minutes : nil
        guard put(e, x, store: store) else { return }
        if (e.goal == nil) != (x.goal == nil) && !FocusMode.everyTimer { FocusMode.runShortcut(on: x.goal != nil) }
    }

    /// What was done in a session, kept on its line.
    func setNote(_ e: TimeLog.Entry, _ note: String, store: NexusStore) {
        var x = e
        let n = note.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        x.note = n.isEmpty ? nil : n
        _ = put(e, x, store: store)
    }

    /// The newest focus that ended today with no note: the Time screen asks what was done.
    func focusToNote(now: Date = Date()) -> TimeLog.Entry? {
        let cal = Calendar.current
        return entries.filter { $0.goal != nil && $0.note == nil && $0.endDate.map { cal.isDate($0, inSameDayAs: now) } == true }
            .max { ($0.endDate ?? .distantPast) < ($1.endDate ?? .distantPast) }
    }

    func remove(_ e: TimeLog.Entry, store: NexusStore) {
        let words = TimeLog.spent(e.seconds())
        _ = put(e, nil, store: store, message: "Removed \(words.isEmpty ? "a session" : words) on \(title(e, in: store.snapshot))")
    }
}

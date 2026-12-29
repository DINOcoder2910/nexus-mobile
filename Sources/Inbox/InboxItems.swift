import SwiftUI
import NexusCore

/// A task in the Inbox with what the queue says of it, and where it probably goes.
struct InboxTask: Identifiable {
    let task: NexusTask
    let row: InboxQueue.Row
    let guess: Workstream?
    /// the task most like it, when that is where the guess came from
    let like: String?
    var id: String { task.id }
}

/// A meeting, call or class Claude has prepared: it waits until he reviews it.
struct InboxRecording: Identifiable, Equatable {
    let path: String
    let kind: Recordings.Kind
    let title: String
    /// "Today, 9:34"
    let when: String
    let tasks: Int
    let subject: String?
    var id: String { path }

    static func waiting(_ folder: URL) -> [InboxRecording] {
        Recordings.list(folder).filter { $0.status == .review }.map { e in
            let text = try? FolderAccess.read(folder.appendingPathComponent(e.path).appendingPathComponent(Recordings.proposalFile))
            let p = text.flatMap { try? JSONValue.parse($0) }.flatMap { Recordings.Proposal(json: $0) }
            let title = p.map(\.title) ?? ""
            return InboxRecording(path: e.path, kind: e.meta.kind, title: title.isEmpty ? e.meta.title : title,
                                  when: e.meta.startedDate.map(RecordingWhen.nice) ?? "", tasks: p?.tasks.count ?? 0, subject: p?.subject ?? e.meta.subject)
        }
    }

    /// "Meeting today, 9:34, 2 tasks"
    var quiet: String {
        var at = when
        for w in ["Today", "Yesterday"] where at.hasPrefix(w) { at = w.lowercased() + at.dropFirst(w.count) }
        let first = at.isEmpty ? kind.word : "\(kind.word) \(at)"
        return tasks > 0 ? "\(first), \(InboxQueue.plural(tasks, "task"))" : first
    }
}

/// Everything in the Inbox, whatever its kind: one queue.
enum InboxItem: Identifiable {
    case task(InboxTask)
    case date(RadarCard.Item)
    case recording(InboxRecording)
    case file(DropRow)

    enum Kind: String, CaseIterable {
        case tasks, dates, recs, files
        var name: String {
            switch self {
            case .tasks: return "Tasks"
            case .dates: return "Dates"
            case .recs: return "Recordings"
            case .files: return "Files"
            }
        }
    }

    var id: String {
        switch self {
        case .task(let t): return t.id
        case .date(let d): return "date \(d.id)"
        case .recording(let r): return "rec \(r.path)"
        case .file(let f): return "file \(f.rel)"
        }
    }
    var kind: Kind {
        switch self {
        case .task: return .tasks
        case .date: return .dates
        case .recording: return .recs
        case .file: return .files
        }
    }
}

/// The Inbox's tasks, worked out once for each reading of the folder (a guess reads the title as capture would).
@MainActor
final class InboxMemo {
    private struct Key: Equatable { let loaded: Date; let today: String; let like: [String: InboxGuesses.Like] }
    private var key: Key?
    private var kept: (now: [InboxTask], later: [InboxTask]) = ([], [])

    func read(_ store: NexusStore) -> (now: [InboxTask], later: [InboxTask]) {
        let k = Key(loaded: store.snapshot.loadedAt, today: store.today, like: InboxGuesses.shared.like)
        if k == key { return kept }
        key = k
        let all = store.planning.top(of: nil).filter { !$0.done && !$0.someday }.map { Self.item($0, store) }
        kept = (all.filter { !InboxLater.isLater($0.task, today: store.today) }, all.filter { InboxLater.isLater($0.task, today: store.today) })
        return kept
    }

    private static func item(_ t: NexusTask, _ store: NexusStore) -> InboxTask {
        let added = t.added.map { String($0.prefix(10)) }.flatMap { Days.isIso($0) ? $0 : nil }
        let row = InboxQueue.Row(title: t.text, sender: InboxQueue.sender(t.sourceLabel), via: InboxFrom.via(t), waitingOn: t.waitingOn, due: t.due, days: t.plannedDays,
                                 est: t.estHours.map { Int(($0 * 60).rounded()) } ?? 0, age: added.map { Days.between($0, store.today) })
        return InboxTask(task: t, row: row, guess: InboxFiling.guess(t, store: store), like: InboxFiling.like(t))
    }
}

/// What filing does to tasks, each one step with one Undo.
@MainActor
enum InboxDo {
    typealias Step = (TaskEditor, Snapshot) throws -> Change

    /// what is chosen at the side, all of it together
    static func apply(_ t: InboxTask, _ d: InboxQueue.Draft, _ store: NexusStore) {
        var steps: [Step] = []
        let task = t.task, today = store.today
        if d.someday { steps.append { try $0.setSomeday(task, true, in: $1) } }
        if let plan = InboxQueue.plan(task.plan, t.row, d, today: today) { steps.append { try $0.setPlan(task, plan, in: $1) } }
        if d.est != t.row.est {
            let est = d.est > 0 ? "\(d.est)m" : nil
            steps.append { try $0.setEstimate(task, est, in: $1) }
        }
        // (last: it takes the task to another file)
        if let to = d.place { steps.append { try $0.moveTask(task, to: to, in: $1) } }
        store.together(InboxQueue.said(t.row, d, place: store.workstream(d.place)?.name, today: today), steps)
    }

    static func file(_ list: [InboxTask], in w: Workstream, _ store: NexusStore) {
        let words = list.count == 1 ? "Filed in \(w.name)" : "\(InboxQueue.plural(list.count, "task")) filed in \(w.name)"
        store.together(words, list.map { t in { try $0.moveTask(t.task, to: w.id, in: $1) } })
    }

    static func fileAll(_ list: [InboxTask], _ store: NexusStore) {
        let moves: [(task: NexusTask, to: String?)] = list.compactMap { t in t.guess.map { (task: t.task, to: $0.id) } }
        store.moveTasks(moves, message: "Filed \(InboxQueue.plural(moves.count, "task"))")
    }

    static func later(_ list: [InboxTask], _ day: String, _ store: NexusStore) {
        let on = InboxQueue.dayName(day, today: store.today)
        store.together(list.count == 1 ? "Planned for \(on): \(InboxQueue.short(list[0].task.text))" : "\(InboxQueue.plural(list.count, "task")) back \(on)",
                       list.map { t in { try $0.plan(t.task, on: day, in: $1) } })
    }

    static func done(_ list: [InboxTask], _ store: NexusStore) {
        guard list.count > 1 else { if let t = list.first { store.toggleDone(t.task) }; return }
        let today = store.today
        for t in list { TimeTracker.shared.ticked(t.task, store: store) }
        store.together("\(InboxQueue.plural(list.count, "task")) done", list.map { t in { try $0.tick(t.task, in: $1, today: today) } })
    }

    static func someday(_ list: [InboxTask], _ store: NexusStore) {
        store.together("Parked \(InboxQueue.plural(list.count, "task")) in Someday", list.map { t in { try $0.setSomeday(t.task, true, in: $1) } })
    }
}

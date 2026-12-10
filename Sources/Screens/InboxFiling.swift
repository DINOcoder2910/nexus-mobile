import SwiftUI
import NexusCore

/// The laptop's Inbox filing (Home.tsx InboxList / InboxScreen): each Inbox task gets "File in <subject>" when its words point at
/// one (where capture would land it now: a #tag or the subject's name in the title), a Move to… menu of every subject, and the
/// Inbox page gets "File N where they point". Each is one edit with Undo on the bar.
@MainActor
enum InboxFiling {
    /// The subject a task's title points at (the laptop's `guess_for`), else To sort's second guess: the subject whose own tasks
    /// share its telling words (the laptop's home.rs `like_guess`, read through the shared backend's `inbox`), or nil.
    static func guess(_ t: NexusTask, store: NexusStore) -> Workstream? {
        let s = store.snapshot
        let p = CaptureParse.parseLine(t.title, in: s, today: store.today, plan: nil, commands: false)
        if p.kind == .task {
            let l = CaptureParse.land(p, in: s)
            if l.how == .tag || l.how == .words, let w = l.workstream { return w }
        }
        guard t.hasId, let like = InboxGuesses.shared.like[t.id] else { return nil }
        return store.workstream(like.ws)
    }

    /// The task most like it, when the guess came from like tasks ("like “Common App portal login”").
    static func like(_ t: NexusTask) -> String? { InboxGuesses.shared.like[t.id]?.example }

    /// Every subject that isn't parked, in the sidebar's order.
    static func subjects(_ s: Snapshot) -> [Workstream] {
        var out: [Workstream] = []
        for g in s.groups { for w in s.workstreams(in: g) where !w.parked { out.append(w) } }
        return out
    }

    /// The Inbox's open top-level tasks that point at a subject, with it.
    static func guessed(_ rows: [NexusTask], store: NexusStore) -> [(task: NexusTask, to: Workstream)] {
        var out: [(task: NexusTask, to: Workstream)] = []
        for t in rows where t.hasId { if let w = guess(t, store: store) { out.append((task: t, to: w)) } }
        return out
    }

    static func fileAll(_ rows: [NexusTask], store: NexusStore) {
        let g = guessed(rows, store: store)
        guard !g.isEmpty else { return }
        let moves: [(task: NexusTask, to: String?)] = g.map { (task: $0.task, to: Optional($0.to.id)) }
        store.moveTasks(moves, message: g.count == 1 ? "Filed 1 task" : "Filed \(g.count) tasks")
    }
}

/// "File in <subject>" (when its words point at one) and the Move to… menu, beside an Inbox task.
struct InboxFileControls: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask
    var compact = false

    var body: some View {
        let guess = InboxFiling.guess(task, store: store)
        let readOnly = store.snapshot.readOnlyReason != nil || !store.canEdit(task)
        HStack(spacing: 6) {
            if let w = guess {
                Button { store.moveTask(task, to: w.id) } label: {
                    HStack(spacing: 5) {
                        Circle().fill(store.color(workstream: w.id)).frame(width: 8, height: 8)
                        Text(compact ? w.name : "File in \(w.name)").lineLimit(1)
                    }
                    .font(.nx(.caption, .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("inbox-file")
                .accessibilityLabel("File in \(w.name)")
                .help(InboxFiling.like(task).map { "Best guess: \(w.name) has “\($0)”" } ?? "Its words point at \(w.name)")
            }
            Menu {
                Section("Move to") {
                    ForEach(InboxFiling.subjects(store.snapshot)) { w in
                        Button { store.moveTask(task, to: w.id) } label: { Text(w.name) }
                    }
                }
            } label: {
                Image(systemName: "folder").font(.nx(.callout)).frame(width: 30, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("inbox-move")
            .accessibilityLabel("Move to…")
        }
        .disabled(readOnly)
    }
}

/// "File N where they point", shown when more than one Inbox task names its subject.
struct InboxFileAllButton: View {
    @Environment(NexusStore.self) private var store
    let rows: [NexusTask]

    var body: some View {
        let n = InboxFiling.guessed(rows, store: store).count
        if n > 1 {
            Button { InboxFiling.fileAll(rows, store: store) } label: {
                Label("File \(n) where they point", systemImage: "tray.and.arrow.up")
            }
            .disabled(store.snapshot.readOnlyReason != nil)
            .accessibilityIdentifier("inbox-file-all")
        }
    }
}

/// Where an Inbox task came from (Mail, its link's label or site) and, after a week, how long it has waited: the laptop's Inbox
/// chips (home.rs `via` / `age`).
struct InboxFrom: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask

    static func via(_ t: NexusTask) -> String? {
        if t.email != nil { return "Mail" }
        if let l = t.sourceLabel?.trimmingCharacters(in: .whitespaces), !l.isEmpty { return l }
        guard let u = t.sourceURL, let host = URL(string: u)?.host else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// days since it was added, when the file says
    private func age() -> Int? {
        guard let a = task.added, a.count >= 10 else { return nil }
        let day = String(a.prefix(10))
        guard Days.isIso(day) else { return nil }
        let n: Int = Days.between(day, store.today)
        return n
    }

    var body: some View {
        let days = age()
        HStack(spacing: 6) {
            if let v = Self.via(task) {
                Text(v).font(.nx(.caption)).foregroundStyle(Theme.accent)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Kit.accentWash, in: Capsule())
                    .accessibilityIdentifier("inbox-via")
            }
            if let a = days, a > 7 {
                Text("\(a) days here").font(.nx(.caption)).foregroundStyle(Theme.soon)
                    .accessibilityIdentifier("inbox-old")
            }
        }
    }
}

/// Not now (the laptop's Inbox, round 7): plan an Inbox task for a later day; until then it waits out of the list.
@MainActor
enum InboxLater {
    /// planned only for days after today
    static func isLater(_ t: NexusTask, today: String) -> Bool {
        let days = t.plannedDays.filter { Days.isIso($0) }
        guard !days.isEmpty else { return false }
        return days.allSatisfy { $0 > today }
    }

    /// the soonest day one of them comes back
    static func back(_ tasks: [NexusTask], today: String) -> String {
        var soonest = Days.add(today, 1)
        var first = true
        for t in tasks {
            for d in t.plannedDays where Days.isIso(d) && d > today {
                if first || d < soonest { soonest = d; first = false }
            }
        }
        return soonest
    }

    /// Tomorrow, next Monday, in a week
    static func days(_ today: String) -> [(label: String, day: String)] {
        let monday = Days.add(Days.weekStart(today), 7)
        return [(label: "Tomorrow", day: Days.add(today, 1)), (label: "Next Monday", day: monday), (label: "In a week", day: Days.add(today, 7))]
    }

    @ViewBuilder
    static func menu(_ t: NexusTask, store: NexusStore) -> some View {
        let options = days(store.today)
        Section("Not now: back on") {
            ForEach(options.indices, id: \.self) { i in
                let o = options[i]
                Button { store.plan(t, on: o.day) } label: { Label("\(o.label) (\(Days.label(o.day)))", systemImage: "clock.arrow.circlepath") }
            }
        }
    }
}

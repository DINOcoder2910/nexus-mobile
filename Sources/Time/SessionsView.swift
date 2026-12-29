import SwiftUI
import NexusCore

/// Every session (Dec 26 2026, the laptop's time/Sessions.tsx): this week, this month or all of them, by subject, task or day, with the
/// hours added up, in the one table (DataTable, NexusCore SessionTable). The Time screen opens on a day; this is where he looks back.
struct SessionsView: View {
    @Environment(NexusStore.self) private var store
    @State private var rows: [SessionTable.Row] = []
    @State private var loaded = false
    @State private var sheet: SessionSheet.Mode?
    private var tracker: TimeTracker { .shared }

    var body: some View {
        DataTable(spec, rows: rows, loaded: loaded) { r in
            SessionMenu(entry: r.entry) { sheet = .change(r.entry) }
        } row: { r in
            SessionRow(entry: r.entry) { sheet = .change(r.entry) }
        }
        .navigationTitle("Every session")
        .sheet(item: $sheet) { m in SessionSheet(mode: m) }
        .onChange(of: tracker.entries, initial: true) { read() }
        .onChange(of: store.snapshot.loadedAt) { read() } // (a task renamed or moved)
        .refreshable { store.reload() }
    }

    private func read() {
        let s = store.snapshot, now = Date()
        rows = tracker.entries.map { SessionTable.Row($0, title: tracker.title($0, in: s), subject: subject($0), now: now) }
        loaded = true
    }

    /// study time counts toward the class it names
    private func subject(_ e: TimeLog.Entry) -> String? {
        guard e.task.hasPrefix(TimeTracker.study) else { return store.task(e.task)?.workstream }
        let id = String(e.task.dropFirst(TimeTracker.study.count))
        return store.workstream(id) == nil ? nil : id
    }

    private var spec: TableSpec<SessionTable.Row> {
        let places = store.snapshot.groups.flatMap(\.workstreams).compactMap { store.workstream($0) }
        let columns = SessionTable.columns(subjects: places.map { TableOption($0.id, $0.name, mark: $0.color) })
        let views = SessionTable.views(today: store.today).map { TablePageView(id: $0.id, name: $0.name, look: $0.look, empty: $0.empty) }
        return TableSpec(page: "time-sessions", one: "session", many: "sessions", columns: columns, views: views, findPrompt: "Find a session",
                         open: { sheet = .change($0.entry) }, empty: "Nothing tracked yet.")
    }
}

/// A session in a list: a tap changes it, Resume times it again, a swipe or a hold has the rest.
struct SessionRow: View {
    @Environment(NexusStore.self) private var store
    let entry: TimeLog.Entry
    var showDay = true
    let change: () -> Void
    private var tracker: TimeTracker { .shared }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: change) { SessionLine(entry: entry, showDay: showDay) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("session-row")
            // Resume: the same task or subject timed again from now (the laptop's Time screen has it too)
            if tracker.canResume(entry, store: store) {
                Button { tracker.resume(entry, store: store) } label: {
                    HStack(spacing: 4) { Image(systemName: "play.fill").imageScale(.small); Text("Resume") }.font(.nx(.caption)).lineLimit(1).fixedSize()
                }
                .softButton().controlSize(.small).tint(Theme.accent)
                .accessibilityLabel("Resume \(tracker.title(entry, in: store.snapshot))")
                .accessibilityIdentifier("session-resume")
            }
        }
        .swipeActions { Button(role: .destructive) { tracker.remove(entry, store: store) } label: { Label("Remove", systemImage: "trash") } }
        .contextMenu { SessionMenu(entry: entry, change: change) }
    }
}

struct SessionMenu: View {
    @Environment(NexusStore.self) private var store
    let entry: TimeLog.Entry
    let change: () -> Void

    var body: some View {
        let tracker = TimeTracker.shared
        if tracker.canResume(entry, store: store) { Button { tracker.resume(entry, store: store) } label: { Label("Resume", systemImage: "play") } }
        Button(action: change) { Label("Change its times", systemImage: "clock") }
        Button(role: .destructive) { tracker.remove(entry, store: store) } label: { Label("Remove", systemImage: "trash") }
    }
}

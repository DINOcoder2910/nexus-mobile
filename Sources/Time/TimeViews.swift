import SwiftUI
import NexusCore

// The time tracking screens on the iPad and the iPhone: the running timer (a pill over the iPhone's tabs, a row at the top of the
// iPad's sidebar), the task panel's Time section, the session sheet (add or change one), the task picker, and the Time screen. Each
// device has its own layout; everything is reachable on both, the less-used parts (a session's times, adding by hand) behind a tap.

/// A running timer's clock, every second.
struct TimerClock: View {
    let entry: TimeLog.Entry
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            // a focus counts down ("32:10 left", then "5:02 over"; FocusMode.swift)
            Text(entry.goal != nil ? FocusMode.left(entry, now: ctx.date) : TimeLog.clock(entry.seconds(now: ctx.date))).monospacedDigit()
        }
    }
}

/// The running dot: still, with a halo (the clock beside it is what moves; a dot that pulsed for hours redrew every screen it was on).
struct TimerDot: View {
    var body: some View {
        Circle().fill(Theme.accent).frame(width: 8, height: 8)
            .background { Circle().fill(Theme.accent.opacity(0.18)).frame(width: 16, height: 16) }
            .accessibilityHidden(true)
    }
}

/// Stop, inside a ring that fills as the task's estimate (or the focus) is used up: how far along it is, at a glance.
private struct StopRing: View {
    let entry: TimeLog.Entry
    /// seconds spent on the task before this session, and what it should take
    let before: Double
    let whole: Double?

    var body: some View {
        ZStack {
            Circle().stroke(Kit.line, lineWidth: 2.5)
            if let whole, whole > 0 {
                TimelineView(.periodic(from: .now, by: 15)) { ctx in
                    let part: Double = (before + Double(entry.seconds(now: ctx.date))) / whole
                    Circle().trim(from: 0, to: CGFloat(min(1, part)))
                        .stroke(part > 1 ? Theme.soon : Theme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
            Image(systemName: "stop.fill").font(.system(size: 12)).foregroundStyle(Kit.ink)
        }
        .frame(width: 34, height: 34)
        .contentShape(Circle())
    }
}

/// The running timer as a pill (the iPhone, over every tab): its task (tap opens it), its clock, Stop.
struct RunningTimerPill: View {
    /// its clock without the task's name (beside the tab bar of an iPhone on its side)
    var short = false
    @Environment(NexusStore.self) private var store
    private var tracker: TimeTracker { .shared }

    var body: some View {
        if let c = tracker.current {
            HStack(spacing: 10) {
                TimerDot()
                Button { if store.task(c.task) != nil { store.openTaskId = c.task } } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        if !short { Text(tracker.title(c, in: store.snapshot)).font(.nx(.subheadline, .semibold)).lineLimit(1) }
                        TimerClock(entry: c).font(.nx(.caption)).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint(short ? tracker.title(c, in: store.snapshot) : "")
                Button { tracker.stop(store: store) } label: {
                    StopRing(entry: c, before: before(c), whole: whole(c))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stop the timer")
            }
            .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
            .overlay { Capsule().strokeBorder(Kit.line).allowsHitTesting(false) }
            .shadow(color: .black.opacity(0.10), radius: 10, y: 4)
            .accessibilityIdentifier("timer-pill")
        }
    }

    /// a focus fills its own ring; a plain timer fills the task's estimate, earlier sessions counted
    private func before(_ c: TimeLog.Entry) -> Double {
        if c.goal != nil { return 0 }
        let own: Double = c.seconds()
        return max(0, tracker.seconds(c.task, in: store.snapshot) - own)
    }

    private func whole(_ c: TimeLog.Entry) -> Double? {
        if let g = c.goal { return Double(g) * 60 }
        guard let t = store.task(c.task), let hours = store.planning.estimate(t) else { return nil }
        return hours * 3600
    }
}

/// The running timer at the top of the iPad's sidebar (and the More list): its task, its clock, Stop.
struct SidebarTimerRow: View {
    @Environment(NexusStore.self) private var store
    private var tracker: TimeTracker { .shared }

    var body: some View {
        if let c = tracker.current {
            HStack(spacing: 10) {
                TimerDot()
                Button { if store.task(c.task) != nil { store.openTaskId = c.task } } label: {
                    Text(tracker.title(c, in: store.snapshot)).lineLimit(1).foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 4)
                TimerClock(entry: c).font(.nx(.callout)).foregroundStyle(.secondary)
                Button { tracker.stop(store: store) } label: { Image(systemName: "stop.circle.fill").font(.nx(.title3)) }.accessibilityLabel("Stop")
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                    .accessibilityLabel("Stop the timer")
            }
            .accessibilityIdentifier("timer-row")
        }
    }
}

// MARK: - the time worked on a task

/// Under Takes in the opened task: what was timed against what it should take, each session (tap to change it), and Add time.
struct TaskTimeSection: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask
    @State private var sheet: SessionSheet.Mode?
    private var tracker: TimeTracker { .shared }

    var body: some View {
        let s = store.snapshot
        let all = tracker.sessions(of: task.id, in: s)
        let spent = tracker.seconds(task.id, in: s)
        let own = tracker.seconds(task.id, in: s, subs: false)
        let est = store.planning.estimate(task)
        VStack(alignment: .leading, spacing: 8) {
            if spent > 0 {
                Text(TimeLog.spent(spent) + (est.map { " of \(hoursText($0))" } ?? "") + " spent"
                     + (spent - own >= 60 ? ", \(TimeLog.spent(spent - own)) of it on its steps" : ""))
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            ForEach(all.prefix(8)) { e in
                Button { sheet = .change(e) } label: { SessionLine(entry: e, showTask: e.task != task.id) }
                    .buttonStyle(.plain)
                    .swipeActions { Button(role: .destructive) { tracker.remove(e, store: store) } label: { Label("Remove", systemImage: "trash") } }
            }
            if all.count > 8 { Text("\(all.count - 8) more on the Time screen").font(.nx(.caption)).foregroundStyle(.secondary) }
            Button { sheet = .add(task.id, day: store.today) } label: { Label("Add time…", systemImage: "plus.circle") }
                .font(.nx(.subheadline))
                .sheet(item: $sheet) { m in SessionSheet(mode: m) }
        }
    }
}

/// One session: "Mon 16 Nov · 14:05 – 14:50   45m   iPad".
struct SessionLine: View {
    @Environment(NexusStore.self) private var store
    let entry: TimeLog.Entry
    var showTask = true
    var showDay = true

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                if showTask {
                    HStack(spacing: 6) {
                        Circle().fill(store.color(workstream: store.task(entry.task)?.workstream)).frame(width: 7, height: 7)
                        Text(TimeTracker.shared.title(entry, in: store.snapshot)).lineLimit(1)
                    }
                }
                Text((showDay ? dayWords(entry) + " · " : "") + "\(TimeLog.hm(entry.start)) – \(entry.end.map { TimeLog.hm($0) } ?? "now")"
                     + (entry.goal.map { " · Focus \($0)m" } ?? ""))
                    .font(showTask ? .caption : .callout).foregroundStyle(.secondary)
                if let n = entry.note {
                    Text(written: n).font(.nx(.caption)).foregroundStyle(.primary.opacity(0.75)).lineLimit(2)
                        .accessibilityIdentifier("session-note")
                }
            }
            Spacer(minLength: 6)
            if entry.running {
                TimerClock(entry: entry).font(.nx(.callout)).foregroundStyle(Theme.accent)
            } else {
                Text(TimeLog.spentShort(entry.seconds())).font(.nx(.callout)).monospacedDigit()
            }
            if entry.device != TimeTracker.device {
                Text(TimeLog.deviceName(entry.device)).font(.nx(.caption2)).foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
    }

    private func dayWords(_ e: TimeLog.Entry) -> String {
        guard let d = e.startDate else { return "" }
        return Days.label(Days.today(now: d))
    }
}

// MARK: - add or change a session

struct SessionSheet: View {
    enum Mode: Identifiable {
        case add(String, day: String)
        case change(TimeLog.Entry)
        var id: String { switch self { case .add(let t, let d): return "add|\(t)|\(d)"; case .change(let e): return e.id } }
    }
    let mode: Mode
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var start = Date()
    @State private var end = Date()
    @State private var running = false
    private var tracker: TimeTracker { .shared }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(taskTitle).font(.nx(.headline))
                }
                Section {
                    DatePicker("Start", selection: $start, in: ...Date())
                    if running {
                        LabeledContent("End", value: "still running")
                    } else {
                        DatePicker("End", selection: $end, in: ...Date().addingTimeInterval(60))
                        LabeledContent("Lasts", value: end > start ? (TimeLog.spent(end.timeIntervalSince(start)).isEmpty ? "under a minute" : TimeLog.spent(end.timeIntervalSince(start))) : "–")
                    }
                } footer: {
                    if case .add = mode { Text("Saved in this \(Device.name)'s time file; it syncs to the laptop.") }
                }
                if case .change(let e) = mode {
                    Section {
                        Button("Remove this session", role: .destructive) { tracker.remove(e, store: store); dismiss() }
                    }
                }
            }
            .navigationTitle(isAdd ? "Add time" : "A session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(isAdd ? "Add" : "Save") { save() }.disabled(!running && end <= start) }
            }
            .onAppear(perform: fill)
        }
        .presentationDetents([.medium, .large])
    }

    private var isAdd: Bool { if case .add = mode { return true }; return false }
    private var taskTitle: String {
        switch mode {
        case .add(let id, _):
            if id.hasPrefix(TimeTracker.study) { return store.workstream(String(id.dropFirst(TimeTracker.study.count)))?.name ?? "A class" }
            return store.task(id)?.text ?? "A task"
        case .change(let e): return tracker.title(e, in: store.snapshot)
        }
    }

    private func fill() {
        switch mode {
        case .add(_, let day):
            if day == store.today {
                let now = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970 / 300) * 300)
                end = now; start = now.addingTimeInterval(-30 * 60)
            } else {
                let d = Days.date(day) ?? Date()
                end = Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: d) ?? d
                start = end.addingTimeInterval(-30 * 60)
            }
        case .change(let e):
            start = e.startDate ?? Date(); end = e.endDate ?? Date(); running = e.running
        }
    }

    private func save() {
        switch mode {
        case .add(let id, _):
            if id.hasPrefix(TimeTracker.study), let w = store.workstream(String(id.dropFirst(TimeTracker.study.count))) {
                tracker.addStudy(w, from: start, to: end, store: store)
            } else if let t = store.task(id) { tracker.add(t, from: start, to: end, store: store) }
        case .change(let e):
            tracker.change(e, from: start, to: running ? nil : end, store: store)
        }
        dismiss()
    }
}

/// "Add time…" on the Time screen: which task (open tasks, searchable), then the session sheet.
struct TaskPickSheet: View {
    let day: String
    var picked: (String) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        NavigationStack {
            let q = query.lowercased()
            let open = store.snapshot.tasks.values.filter { !$0.done && $0.hasId && (q.isEmpty || $0.text.lowercased().contains(q)) }
                .sorted { $0.order < $1.order }.prefix(60)
            // time on a class or project itself (a class, revision with no task), as the laptop's Add time
            let subs = store.snapshot.workstreams.values.filter { !$0.parked && !$0.finished && $0.kind != "school" && (q.isEmpty || $0.name.lowercased().contains(q)) }
                .sorted { $0.name < $1.name }
            List {
                if !subs.isEmpty {
                    Section("A course or project") {
                        ForEach(subs, id: \.id) { w in
                            Button { picked(TimeTracker.study + w.id); dismiss() } label: {
                                HStack(spacing: 10) {
                                    Circle().fill(store.color(workstream: w.id)).frame(width: 8, height: 8)
                                    Text(w.name).lineLimit(1).foregroundStyle(.primary)
                                }
                            }
                            .accessibilityIdentifier("time-pick-ws-\(w.id)")
                        }
                    }
                }
                Section("A task") {
                    ForEach(Array(open)) { t in
                        Button { picked(t.id); dismiss() } label: {
                            HStack(spacing: 10) {
                                Circle().fill(store.color(t)).frame(width: 8, height: 8)
                                Text(t.text).lineLimit(1).foregroundStyle(.primary)
                                Spacer()
                                Text(store.workstreamName(t)).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Which class or task?")
            .navigationTitle("Add time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

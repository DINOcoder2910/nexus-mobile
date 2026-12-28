import SwiftUI
import NexusCore

/// Place tasks, as on the laptop's Calendar: the open tasks not planned yet, grouped by when they are due, with a search. On the
/// iPad it is a column beside the grid and a task drags onto a time; on either device a row's calendar button asks for a day and a time.
/// The rows stand on the page itself with hairlines between them.
struct PlaceTasksList: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    /// The day a tap starts from (the day the Calendar is on).
    let day: String
    var close: (() -> Void)?

    @State private var find = ""
    @State private var placing: NexusTask?
    @State private var opened: NexusTask?

    private static let most = 60

    private func openTask(_ t: NexusTask) { if close != nil { opened = t } else { store.open(t) } }

    private var pool: [NexusTask] {
        store.planning.bank.filter { $0.waitingOn == nil && store.canEdit($0) }
    }

    struct DueGroup: Identifiable {
        let label: String
        let tasks: [NexusTask]
        var id: String { label }
    }

    private var groups: [DueGroup] {
        let q = find.trimmingCharacters(in: .whitespaces).lowercased()
        let shown = pool.filter { q.isEmpty || $0.text.lowercased().contains(q) || store.workstreamName($0).lowercased().contains(q) }
            .sorted { ($0.due ?? "9999", $0.order) < ($1.due ?? "9999", $1.order) }
        let today = store.today, week = Days.add(today, 7)
        let cut = Array(shown.prefix(Self.most))
        let late = cut.filter { ($0.due ?? "9999") < today }
        let soon = cut.filter { $0.due.map { $0 >= today && $0 <= week } ?? false }
        let later = cut.filter { $0.due.map { $0 > week } ?? false }
        let none = cut.filter { $0.due == nil }
        let all: [DueGroup] = [DueGroup(label: "Overdue", tasks: late), DueGroup(label: "Due this week", tasks: soon),
                            DueGroup(label: "Due later", tasks: later), DueGroup(label: "No due date", tasks: none)]
        return all.filter { !$0.tasks.isEmpty }
    }

    var body: some View {
        let all = pool
        let g = groups
        List {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(Kit.muted)
                    TextField("Find a task", text: $find).autocorrectionDisabled()
                    if !find.isEmpty {
                        Button { find = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }.buttonStyle(.plain).accessibilityLabel("Clear")
                    }
                }
                .font(.nx(.subheadline))
                .padding(.horizontal, 10).frame(minHeight: max(36, space.tap))
                .kitSurface(Kit.hover, radius: Kit.controlRadius)
                // (the column's head says how on the iPad)
                if close != nil {
                    Text("The calendar button gives a task a day and a time.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
            }
            .modifier(PlaceLine(line: false))
            if all.isEmpty {
                Text("Nothing unplanned. Everything open is planned, waiting, repeating or done.").font(.nx(.subheadline)).foregroundStyle(Kit.muted).modifier(PlaceLine(line: false))
            } else if g.isEmpty {
                Text("No task matches.").font(.nx(.subheadline)).foregroundStyle(Kit.muted).modifier(PlaceLine(line: false))
            }
            ForEach(g) { group in
                Section {
                    ForEach(group.tasks) { t in row(t).modifier(PlaceLine()) }
                } header: {
                    HStack {
                        Text(group.label).foregroundStyle(group.label == "Overdue" ? Theme.late : Kit.muted)
                        Spacer()
                        Text("\(group.tasks.count)").foregroundStyle(Kit.muted)
                    }
                    .font(.nx(.footnote, .medium)).textCase(nil)
                    .padding(.horizontal, space.colPad).padding(.vertical, 6)
                    // (a plain list keeps the head in sight: the page's tone behind it, or the rows show through)
                    .background(Kit.page)
                    .listRowInsets(EdgeInsets())
                }
            }
            if all.count > Self.most && find.isEmpty {
                Text("\(all.count - Self.most) more: type to find one.").font(.nx(.footnote)).foregroundStyle(Kit.muted).modifier(PlaceLine(line: false))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Kit.page)
        .environment(\.defaultMinListRowHeight, 1)
        .navigationTitle("Place tasks")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let close { ToolbarItem(placement: .cancellationAction) { Button("Close", action: close) } }
        }
        .sheet(item: $placing) { t in
            PlaceAtTime(task: t, day: day).presentationDetents([.medium])
        }
        // in the iPhone's sheet the task opens over it (the window's own task sheet can't show while this one is up)
        .sheet(item: $opened) { t in TaskDetailView(taskId: t.id) }
    }

    /// A row, as the laptop's: the ring ticks it, a tap opens it, the clock button plans it at a day and a time (or drag it).
    private func row(_ t: NexusTask) -> some View {
        HStack(spacing: 10) {
            TickRing(task: t, size: 20)
            Button { openTask(t) } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text((t.key ? "★ " : "") + t.text).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                        HStack(spacing: 4) {
                            Text(store.workstreamName(t))
                            if let d = t.due { Text("· due " + Days.relative(d, today: store.today)) }
                            if let e = t.est { Text("· " + e) }
                        }
                        .font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("place-open")
            Button { placing = t } label: { Image(systemName: "calendar.badge.plus").font(.nx(.body)).foregroundStyle(Kit.muted).frame(width: space.tap, height: space.tap).contentShape(Rectangle()) }
                .buttonStyle(.borderless)
                .accessibilityLabel("Plan at a time")
                .accessibilityIdentifier("place-at")
        }
        .frame(minHeight: space.row - 8)
        .draggable(t.id) {
            Text(t.text).font(.nx(.callout)).padding(8)
                .background(store.color(t).opacity(0.2), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

/// A line of the list on the page's own tone, the column's air at its sides.
private struct PlaceLine: ViewModifier {
    @Environment(\.space) private var space
    var line = true

    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets(top: 4, leading: space.colPad, bottom: 4, trailing: max(8, space.colPad - 8)))
            .listRowBackground(Color.clear)
            .listRowSeparator(line ? .visible : .hidden)
            .listRowSeparatorTint(Kit.line)
    }
}

/// A day and a time for one task, then it is planned then (Undo on the bar).
private struct PlaceAtTime: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let task: NexusTask
    @State private var when: Date

    init(task: NexusTask, day: String) {
        self.task = task
        let base = Days.date(day) ?? Date()
        let c = Calendar.current
        let now = Date()
        // the next whole hour on today, 9:00 on another day
        let hour = Days.iso(now) == day ? min(23, c.component(.hour, from: now) + 1) : 9
        _when = State(initialValue: c.date(bySettingHour: hour, minute: 0, second: 0, of: base) ?? base)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section { Text(task.text).font(.nx(.headline)) }
                DatePicker("Day", selection: $when, displayedComponents: .date)
                DatePicker("Time", selection: $when, displayedComponents: .hourAndMinute)
            }
            .navigationTitle("Plan it")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Place") {
                        let c = Calendar.current
                        let minute = c.component(.hour, from: when) * 60 + c.component(.minute, from: when)
                        let day = store.planning.planDay(date: Days.iso(when), minute: minute), time = DayLayout.hhmm(minute)
                        var plan = task.plan.filter { $0.day != day }
                        plan.append(PlanEntry(day: day, time: time))
                        plan.sort { $0.day < $1.day }
                        store.setPlan(task, plan)
                        dismiss()
                    }
                }
            }
        }
    }
}

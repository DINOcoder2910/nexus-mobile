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

// MARK: - the task panel's Time section

struct TaskTimeSection: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask
    let editable: Bool
    @State private var sheet: SessionSheet.Mode?
    private var tracker: TimeTracker { .shared }

    var body: some View {
        let s = store.snapshot
        let all = tracker.sessions(of: task.id, in: s)
        let spent = tracker.seconds(task.id, in: s)
        let own = tracker.seconds(task.id, in: s, subs: false)
        let est = store.planning.estimate(task)
        let mine = tracker.running.first { $0.task == task.id }
        let other = mine == nil ? tracker.current : nil
        Section {
            HStack(spacing: 12) {
                if let mine {
                    Button { tracker.stop(store: store) } label: {
                        HStack(spacing: 6) { Image(systemName: "stop.fill").imageScale(.small); TimerClock(entry: mine) }
                            .lineLimit(1).fixedSize()
                    }
                    .mainButton()
                    .accessibilityIdentifier("task-timer")
                } else {
                    Button { tracker.start(task, store: store) } label: { Label("Start timer", systemImage: "play.fill") }
                        .softButton()
                        .disabled(!task.hasId || store.snapshot.readOnlyReason != nil)
                        .accessibilityIdentifier("task-timer")
                }
                Spacer()
                if spent > 0 {
                    Text(TimeLog.spent(spent) + (est.map { " of \(hoursText($0))" } ?? "") + " spent")
                        .font(.nx(.callout)).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                } else {
                    Text("Nothing yet").font(.nx(.callout)).foregroundStyle(.secondary)
                }
            }
            if spent - own >= 60 {
                Text("\(TimeLog.spent(spent - own)) on its subtasks").font(.nx(.caption)).foregroundStyle(.secondary)
            }
            if let other {
                Text("A timer runs on “\(tracker.title(other, in: s))”: starting this one stops it.").font(.nx(.caption)).foregroundStyle(.secondary)
            }
            ForEach(all.prefix(8)) { e in
                Button { sheet = .change(e) } label: { SessionLine(entry: e, showTask: e.task != task.id) }
                    .buttonStyle(.plain)
                    .swipeActions { Button(role: .destructive) { tracker.remove(e, store: store) } label: { Label("Remove", systemImage: "trash") } }
            }
            if all.count > 8 { Text("\(all.count - 8) more on the Time screen").font(.nx(.caption)).foregroundStyle(.secondary) }
            Button { sheet = .add(task.id, day: store.today) } label: { Label("Add time…", systemImage: "plus.circle") }
                .sheet(item: $sheet) { m in SessionSheet(mode: m) }
        } header: { Text("Time") }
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
                    Text(n).font(.nx(.caption)).foregroundStyle(.primary.opacity(0.75)).lineLimit(2)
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

// MARK: - the Time screen

struct TimeView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @State private var week: String?
    @State private var day: String?
    @State private var pickTask = false
    @State private var sheet: SessionSheet.Mode?
    @State private var note = ""
    @State private var skipped: String?
    @State private var noting: TimeLog.Entry?
    @State private var goalsOpen = false
    /// Start studying: what you're on, in your words, and the class it counts toward (the laptop's Time screen)
    @State private var studyWords = ""
    @State private var studySubject: String?
    private var tracker: TimeTracker { .shared }

    var body: some View {
        let today = store.today
        let monday = week ?? Days.weekStart(today)
        let days = (0..<7).map { Days.add(monday, $0) }
        let shown = day.flatMap { days.contains($0) ? $0 : nil } ?? (days.contains(today) ? today : days[0])
        let all = tracker.entries
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            let now = ctx.date
            let per = days.map { TimeLog.daySeconds(all, $0, now: now) }
            List {
                Section {
                    header(days: days, per: per, today: today, now: now, all: all)
                    if let c = tracker.current { runningCard(c) }
                    else if let e = tracker.focusToNote(now: now), e.id != skipped { askCard(e) }
                    weekBars(days: days, per: per, shown: shown, today: today)
                }
                if tracker.current == nil { startStudying }
                // no timer running: today's open tasks, each with Start, so the Time screen starts one itself (Dec 4 2026 rounds, as the laptop)
                if tracker.current == nil {
                    let open = Array(store.planning.todayPlan.filter { !$0.done }.prefix(4))
                    if !open.isEmpty {
                        Section {
                            ForEach(open) { t in
                                HStack {
                                    // the whole name, over two lines when it needs them (the two buttons left it "Redox works…")
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Circle().fill(store.color(t)).frame(width: 7, height: 7)
                                        Text(t.title).lineLimit(2)
                                    }
                                    Spacer(minLength: 8)
                                    Button { tracker.start(t, store: store) } label: {
                                        if Device.isPhone { Image(systemName: "play.fill").frame(minHeight: 20) } else { Label("Start", systemImage: "play.fill") }
                                    }
                                        .softButton().controlSize(.small)
                                        .accessibilityLabel("Start")
                                        .accessibilityIdentifier("time-start")
                                    // the laptop's Focus 25m: a countdown, notices held (your Focus shortcut, when set up)
                                    Button { tracker.start(t, goal: 25, store: store) } label: { Text("Focus 25m").lineLimit(1).fixedSize() }
                                        .softButton().controlSize(.small).tint(Theme.accent)
                                        .accessibilityIdentifier("time-focus25")
                                }
                            }
                        } header: { Text("Start a timer on") }
                    }
                }
                Section {
                    NavigationLink { FocusSetupView() } label: {
                        Label("Focus on this \(Device.isPhone ? "iPhone" : "iPad")", systemImage: "moon.circle")
                    }
                    .accessibilityIdentifier("focus-setup-link")
                } footer: { Text("Your allowed apps while focusing, and back to Nexus when you open another one.") }
                // today's planned tasks with an estimate: time spent on each against it (as the laptop's Against the plan)
                let planned = againstPlan()
                if !planned.isEmpty {
                    Section {
                        ForEach(planned, id: \.task.id) { row in planRow(row) }
                    } header: { Text("Against the plan") } footer: { Text(planTotal(planned)) }
                }
                if !tracker.problems.isEmpty {
                    Section { ForEach(tracker.problems, id: \.self) { Text($0).font(.nx(.caption)).foregroundStyle(Theme.soon) } }
                }
                if size == .regular {
                    Section {
                        HStack(alignment: .top, spacing: 28) {
                            VStack(alignment: .leading, spacing: 4) { dayList(shown, all: all, today: today, now: now) }.frame(maxWidth: .infinity)
                            VStack(alignment: .leading, spacing: 4) { byWorkstream(days: days, all: all, now: now) }.frame(maxWidth: 380)
                        }
                        .padding(.vertical, 6)
                    }
                } else {
                    Section { dayList(shown, all: all, today: today, now: now) } header: { Text(shown == today ? "Today" : Days.label(shown)) }
                    Section { byWorkstream(days: days, all: all, now: now) } header: { Text(days.contains(today) ? "This week by workstream" : "That week by workstream") }
                }
            }
            .listStyle(.insetGrouped)
        }
        .navigationTitle("Time")
        // the habits (for the Study habit's streak), read again when the folder changes
        .task(id: "time-habits-\(store.snapshot.loadedAt.timeIntervalSince1970)") { await TodayHabitsLibrary.shared.load(store) }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Button { pickTask = true } label: { Label("Add time…", systemImage: "plus") }
                    Button { week = Days.add(monday, -7); day = nil } label: { Label("The week before", systemImage: "chevron.left") }
                    Button { week = Days.add(monday, 7); day = nil } label: { Label("The week after", systemImage: "chevron.right") }
                    if !days.contains(today) { Button { week = nil; day = nil } label: { Label("This week", systemImage: "calendar") } }
                } label: { Label("More", systemImage: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $pickTask) { TaskPickSheet(day: shown) { id in DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { sheet = .add(id, day: shown) } } }
        .sheet(item: $sheet) { m in SessionSheet(mode: m) }
        .sheet(isPresented: $goalsOpen) { WeeklyGoalsSheet() }
        .alert("What did you get done?", isPresented: Binding(get: { noting != nil }, set: { if !$0 { noting = nil } })) {
            TextField("Q1–5, notes on R3.2…", text: $note)
            Button("Keep it") { if let e = noting { tracker.setNote(e, note, store: store) }; noting = nil }
            Button("Cancel", role: .cancel) { noting = nil }
        }
        .refreshable { store.reload() }
    }

    /// A planned task with its estimate and the time spent on it (seconds).
    struct PlanSpent { let task: NexusTask; let estimate: TimeInterval; let spent: TimeInterval }

    private func againstPlan() -> [PlanSpent] {
        var out: [PlanSpent] = []
        for t in store.planning.todayPlan {
            guard let hours = store.planning.estimate(t), hours > 0 else { continue }
            let est: TimeInterval = hours * 3600
            let spent: TimeInterval = tracker.seconds(t.id, in: store.snapshot)
            out.append(PlanSpent(task: t, estimate: est, spent: spent))
        }
        return out
    }

    private func planTotal(_ rows: [PlanSpent]) -> String {
        var est: TimeInterval = 0
        var spent: TimeInterval = 0
        for r in rows { est += r.estimate; spent += r.spent }
        return "\(TimeLog.spent(spent)) of \(TimeLog.spent(est)) estimated"
    }

    private func planRow(_ r: PlanSpent) -> some View {
        let over: Bool = r.spent > r.estimate
        let part: Double = r.estimate > 0 ? min(1, r.spent / r.estimate) : 0
        return HStack(spacing: 10) {
            if r.task.done { Image(systemName: "checkmark").font(.nx(.caption)).foregroundStyle(.secondary) }
            Text(r.task.title).lineLimit(1).foregroundStyle(r.task.done ? .secondary : .primary)
            Spacer(minLength: 8)
            ProgressView(value: part).frame(width: Device.isPhone ? 48 : 80).tint(over ? Theme.soon : Color.accentColor)
            Text("\(r.spent > 0 ? TimeLog.spent(r.spent) : "–") / \(TimeLog.spent(r.estimate))")
                .font(.nx(.caption)).monospacedDigit().foregroundStyle(over ? Theme.soon : .secondary)
                .lineLimit(1).fixedSize()
                .frame(minWidth: Device.isPhone ? 60 : 84, alignment: .trailing)
        }
        .accessibilityIdentifier("time-plan-row")
    }

    private func header(days: [String], per: [TimeInterval], today: String, now: Date, all: [TimeLog.Entry]) -> some View {
        let week = per.reduce(0, +)
        let todayS = days.firstIndex(of: today).map { per[$0] } ?? 0
        let thisWeek = days.contains(today)
        return VStack(alignment: .leading, spacing: 4) {
            Text(thisWeek ? "This week" : "\(Days.label(days[0])) – \(Days.label(days[6]))").font(.nx(.title2, .bold))
            Text(thisWeek ? "\(TimeLog.spent(todayS).isEmpty ? "0m" : TimeLog.spent(todayS)) today · \(TimeLog.spent(week).isEmpty ? "0m" : TimeLog.spent(week)) this week"
                          : "\(TimeLog.spent(week).isEmpty ? "0m" : TimeLog.spent(week)) that week")
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("time-hero")
            // the streak, as the laptop's Time screen: the Study habit's own (weeks for a few-days-a-week habit), else days with 30 minutes
            if thisWeek {
                Text(streakLine(all, today: today, now: now))
                    .font(.nx(.caption))
                    .foregroundStyle(Theme.accent)
                    .accessibilityIdentifier("time-streak")
            }
        }
        .padding(.vertical, 4)
    }

    private func streakLine(_ all: [TimeLog.Entry], today: String, now: Date) -> String {
        let habit: HabitBoard.Habit? = TodayHabitsLibrary.shared.board.flatMap { HabitBoard.studyHabit($0) }
        return TimeLog.streakLine(studyHabit: habit, entries: all, today: today, now: now)
    }

    /// Start studying without a task (Dec 2026, the laptop's Time screen): a few words for what you're on and a class chip, so the
    /// time lands on that class (`study:<class>`, as a study group's session does); words alone count as plain study time.
    private var startStudying: some View {
        let classes = store.snapshot.workstreams.values.filter { $0.kind == "class" && !$0.parked && !$0.finished }.sorted { $0.name < $1.name }
        let words = studyWords.trimmingCharacters(in: .whitespacesAndNewlines)
        let subject = studySubject.flatMap { id in classes.first { $0.id == id } }
        let title = words.isEmpty ? (subject?.name ?? "") : words
        return Section {
            TextField("What are you studying?", text: $studyWords)
                .submitLabel(.go)
                .onSubmit { startStudy(title, subject: subject?.id, goal: nil) }
                .accessibilityIdentifier("time-study-words")
            if !classes.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(classes, id: \.id) { w in
                            let on = studySubject == w.id
                            Button { studySubject = on ? nil : w.id } label: {
                                HStack(spacing: 5) {
                                    Circle().fill(store.color(workstream: w.id)).frame(width: 7, height: 7)
                                    Text(w.name).lineLimit(1)
                                }
                                .font(.nx(.footnote, on ? .semibold : .regular))
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(on ? Theme.accent.opacity(0.18) : Kit.hover, in: Capsule())
                                .foregroundStyle(on ? Theme.accent : Kit.ink)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("time-study-chip-\(w.id)")
                        }
                    }
                }
            }
            HStack {
                Button { startStudy(title, subject: subject?.id, goal: nil) } label: { Label("Start studying", systemImage: "play.fill") }
                    .mainButton().controlSize(.small)
                    .disabled(title.isEmpty)
                    .accessibilityIdentifier("time-study-start")
                Button { startStudy(title, subject: subject?.id, goal: 25) } label: { Text("Focus 25m") }
                    .softButton().controlSize(.small).tint(Theme.accent)
                    .disabled(title.isEmpty)
                    .accessibilityIdentifier("time-study-focus25")
            }
            .buttonStyle(.borderless)
        } header: { Text("Start studying") }
    }

    /// Under a running timer: its task's class, or for study time (Start studying, a group's session) the class it counts toward.
    static func placeWords(_ c: TimeLog.Entry, _ store: NexusStore) -> String {
        if let t = store.task(c.task) { return store.workstreamName(t) }
        guard c.task.hasPrefix(TimeTracker.study) else { return "not in the folder any more" }
        let id = String(c.task.dropFirst(TimeTracker.study.count))
        guard !id.isEmpty else { return "study time" }
        return store.snapshot.workstreams[id]?.name ?? "study time"
    }

    private func startStudy(_ title: String, subject: String?, goal: Int?) {
        guard !title.isEmpty else { return }
        tracker.start(title: title, goal: goal, subject: subject, store: store)
        studyWords = ""
        studySubject = nil
    }

    @ViewBuilder
    private func runningCard(_ c: TimeLog.Entry) -> some View {
        HStack(spacing: 12) {
            TimerDot()
            VStack(alignment: .leading, spacing: 2) {
                Button { if store.task(c.task) != nil { store.openTaskId = c.task } } label: {
                    Text(tracker.title(c, in: store.snapshot)).font(.nx(.headline)).lineLimit(1).foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
                Text(Self.placeWords(c, store))
                    + Text(c.device != TimeTracker.device ? " · started on \(TimeLog.deviceWords(c.device))" : "")
            }
            .font(.nx(.caption)).foregroundStyle(.secondary)
            Spacer()
            TimerClock(entry: c).font(.nx(.title2, .semibold))
            Button { tracker.stop(store: store) } label: {
                HStack(spacing: 6) { Image(systemName: "stop.fill").imageScale(.small); Text("Stop") }.lineLimit(1).fixedSize()
            }
                .mainButton()
                .accessibilityIdentifier("time-stop")
        }
        .padding(.vertical, 4)
        // a focus: its length, or the lengths to make it one
        HStack(spacing: 8) {
            if let g = c.goal {
                Image(systemName: "moon.fill").foregroundStyle(Theme.accent)
                Text("Focus · \(g) min").font(.nx(.subheadline, .semibold))
                Spacer()
                Button("Plain timer") { tracker.setFocus(0, store: store) }.softButton().accessibilityIdentifier("focus-off")
            } else {
                Text("Make it a focus").font(.nx(.subheadline)).foregroundStyle(.secondary)
                Spacer()
                ForEach([25, 50, 90], id: \.self) { m in
                    Button("\(m)m") { tracker.setFocus(m, store: store) }.softButton().accessibilityIdentifier("focus-\(m)")
                }
            }
        }
        // the timer turned the Study focus mode on (its only effect on notices): say so, and turn it off or on for this timer
        TimerStudyRow(key: c.start)
    }

    /// A focus just ended: what was done, kept on its line.
    private func askCard(_ e: TimeLog.Entry) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Focus done · \(TimeLog.spent(e.seconds()))").font(.nx(.headline))
                Text(tracker.title(e, in: store.snapshot)).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button("What did you get done?") { note = ""; noting = e }.mainButton().accessibilityIdentifier("focus-ask")
            Button { skipped = e.id } label: { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Skip")
        }
        .padding(.vertical, 4)
    }

    private func weekBars(days: [String], per: [TimeInterval], shown: String, today: String) -> some View {
        let top = max(per.max() ?? 0, 3600)
        return HStack(alignment: .bottom, spacing: Device.isPhone ? 6 : 14) {
            ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                Button { day = d } label: {
                    VStack(spacing: 5) {
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(d == shown ? 0.22 : 0.1))
                            RoundedRectangle(cornerRadius: 6).fill(Theme.accent.opacity(d > today ? 0.4 : 1))
                                .frame(height: max(0, CGFloat(per[i] / top) * (Device.isPhone ? 72 : 96)))
                        }
                        .frame(width: Device.isPhone ? 24 : 30, height: Device.isPhone ? 72 : 96)
                        Text(String(Days.shortDay(d).prefix(Device.isPhone ? 1 : 3))).font(.nx(.caption2, d == today ? .bold : .regular))
                            .foregroundStyle(d == today ? Theme.accent : .secondary)
                        Text(TimeLog.spentShort(per[i]).isEmpty ? "–" : TimeLog.spentShort(per[i])).font(.nx(.caption2)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(Days.label(d)): \(TimeLog.spent(per[i]).isEmpty ? "nothing" : TimeLog.spent(per[i]))")
            }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func dayList(_ shown: String, all: [TimeLog.Entry], today: String, now: Date) -> some View {
        let list = TimeLog.sessions(on: shown, all, now: now)
        if size == .regular {
            HStack {
                Text(shown == today ? "Today" : Days.label(shown)).font(.nx(.headline))
                Spacer()
                Text(TimeLog.spentShort(TimeLog.daySeconds(all, shown, now: now))).foregroundStyle(.secondary)
            }
            .padding(.bottom, 4)
        }
        if list.isEmpty {
            Text(shown > today ? "That day is still to come." : "Nothing tracked that day.").font(.nx(.callout)).foregroundStyle(.secondary)
        }
        ForEach(list) { e in
            let canResume = tracker.canResume(e, store: store)
            HStack(spacing: 10) {
                Button { sheet = .change(e) } label: { SessionLine(entry: e, showDay: false) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("session-row")
                // Resume: the same task or subject timed again from now (the laptop's Time screen has it too)
                if canResume {
                    Button { tracker.resume(e, store: store) } label: {
                        HStack(spacing: 4) { Image(systemName: "play.fill").imageScale(.small); Text("Resume") }.font(.nx(.caption)).lineLimit(1).fixedSize()
                    }
                    .softButton().controlSize(.small).tint(Theme.accent)
                    .accessibilityLabel("Resume \(tracker.title(e, in: store.snapshot))")
                    .accessibilityIdentifier("session-resume")
                }
            }
            .padding(.vertical, size == .regular ? 4 : 0)
            .swipeActions { Button(role: .destructive) { tracker.remove(e, store: store) } label: { Label("Remove", systemImage: "trash") } }
            .contextMenu {
                if canResume { Button { tracker.resume(e, store: store) } label: { Label("Resume", systemImage: "play") } }
                Button { sheet = .change(e) } label: { Label("Change its times", systemImage: "clock") }
                Button(role: .destructive) { tracker.remove(e, store: store) } label: { Label("Remove", systemImage: "trash") }
            }
        }
    }

    @ViewBuilder
    private func byWorkstream(days: [String], all: [TimeLog.Entry], now: Date) -> some View {
        let s = store.snapshot
        let key: (TimeLog.Entry) -> String = { e in s.tasks[e.task].map { $0.workstream ?? "" } ?? "__gone" }
        let groups = TimeLog.grouped(all, days: days, now: now, key: key)
        // the week before, beside each
        let before = Dictionary(TimeLog.grouped(all, days: days.map { Days.add($0, -7) }, now: now, key: key).map { ($0.key, $0.seconds) }, uniquingKeysWith: +)
        if size == .regular { Text(days.contains(store.today) ? "This week by workstream" : "That week by workstream").font(.nx(.headline)).padding(.bottom, 4) }
        if groups.isEmpty {
            Text("Nothing tracked yet. Start a timer from a task: hold it for its menu, or open it.").font(.nx(.callout)).foregroundStyle(.secondary)
        }
        let top = groups.first?.seconds ?? 1
        let thisWeek = days.contains(store.today)
        // this week, a subject with a goal shows before any time is spent on it (as on the laptop)
        let rows: [WsRow] = Self.rows(groups.map { ($0.key, $0.seconds) }, s, thisWeek: thisWeek)
        ForEach(rows) { g in
            // a weekly goal: the bar fills toward it and the time reads spent / goal (this week only)
            let w: Workstream? = g.key.isEmpty || g.key == "__gone" ? nil : store.workstream(g.key)
            let goal: TimeInterval? = thisWeek ? w?.weekGoal.map { TimeInterval($0 * 60) } : nil
            HStack(spacing: 10) {
                Circle().fill(g.key == "__gone" ? Color.secondary : store.color(workstream: g.key.isEmpty ? nil : g.key)).frame(width: 8, height: 8)
                Text(g.key == "__gone" ? "Tasks no longer there" : g.key.isEmpty ? "Inbox" : (w?.name ?? g.key)).lineLimit(1)
                Spacer(minLength: 8)
                GeometryReader { geo in
                    Capsule().fill(Color.secondary.opacity(0.12))
                        .overlay(alignment: .leading) {
                            Capsule().fill(g.key == "__gone" ? Color.secondary : store.color(workstream: g.key.isEmpty ? nil : g.key))
                                .frame(width: max(4, geo.size.width * CGFloat(min(1, g.seconds / (goal ?? top)))))
                        }
                }
                .frame(width: size == .regular ? 120 : 70, height: 6)
                Text(goal.map { "\(TimeLog.spentOrZero(g.seconds)) / \(TimeLog.spent($0))" } ?? TimeLog.spentOrZero(g.seconds)).font(.nx(.callout)).monospacedDigit()
                    .foregroundStyle(goal.map { g.seconds >= $0 } == true ? Color.primary : Color.secondary).frame(minWidth: 56, alignment: .trailing)
                    .accessibilityIdentifier(goal == nil ? "time-ws-spent" : "time-ws-goal")
                if let b = before[g.key], b > 0 {
                    Text("\(g.seconds > b ? "↑" : g.seconds < b ? "↓" : "=") \(TimeLog.spent(b))").font(.nx(.caption2)).monospacedDigit().foregroundStyle(.tertiary)
                        .frame(minWidth: 52, alignment: .trailing)
                        .accessibilityLabel("The week before: \(TimeLog.spent(b))")
                }
            }
            .padding(.vertical, 2)
            .contextMenu { if let w { GoalChoices(w: w) } }
        }
        // a weekly goal for any class or project, set here as on the laptop's Time › By subject
        if thisWeek {
            Button { goalsOpen = true } label: { Label("Weekly goals", systemImage: "target").font(.nx(.callout)) }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("time-goal-set")
                .padding(.top, 4)
        }
    }

    struct WsRow: Identifiable {
        let key: String
        let seconds: TimeInterval
        var id: String { key }
    }

    /// The week's rows: what time went to, then (this week) each subject with a goal that has no time yet, as on the laptop.
    static func rows(_ spent: [(String, TimeInterval)], _ s: Snapshot, thisWeek: Bool) -> [WsRow] {
        var out: [WsRow] = []
        var seen = Set<String>()
        for (k, sec) in spent {
            out.append(WsRow(key: k, seconds: sec))
            seen.insert(k)
        }
        guard thisWeek else { return out }
        var idle: [Workstream] = []
        for w in s.workstreams.values where w.weekGoal != nil && !w.parked && !w.finished && !seen.contains(w.id) { idle.append(w) }
        idle.sort { $0.name < $1.name }
        let none: TimeInterval = 0
        for w in idle { out.append(WsRow(key: w.id, seconds: none)) }
        return out
    }
}

/// A subject's weekly goal: 1 to 10 hours, or none (workstream.yaml `week_goal`, as the laptop's Time › By subject writes it).
struct GoalChoices: View {
    @Environment(NexusStore.self) private var store
    let w: Workstream

    /// The goals offered, in minutes (the laptop's field takes any; these cover a class to a big project).
    static let minutes: [Int] = [60, 120, 180, 300, 480, 600]

    var body: some View {
        ForEach(Self.minutes, id: \.self) { m in
            let h: Int = m / 60
            Button { store.weekGoal(w, m) } label: {
                if w.weekGoal == m { Label("\(h) h", systemImage: "checkmark") } else { Text("\(h) h") }
            }
        }
        if w.weekGoal != nil {
            Button(role: .destructive) { store.weekGoal(w, nil) } label: { Label("No goal", systemImage: "xmark") }
        }
    }
}

/// Weekly goals for every class and project (Time › Weekly goals).
struct WeeklyGoalsSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(open) { w in
                        HStack(spacing: 10) {
                            Circle().fill(store.color(workstream: w.id)).frame(width: 8, height: 8)
                            Text(w.name).lineLimit(1)
                            Spacer(minLength: 8)
                            Menu { GoalChoices(w: w) } label: { Text(said(w)).monospacedDigit() }
                                .accessibilityIdentifier("goal-" + w.id)
                        }
                    }
                } footer: {
                    Text("Time › This week shows each bar filling toward its goal. The laptop shows the same goals.")
                }
            }
            .navigationTitle("Weekly goals")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private var open: [Workstream] {
        var out: [Workstream] = []
        for w in store.snapshot.workstreams.values where !w.parked && !w.finished && w.kind != "school" { out.append(w) }
        out.sort { $0.name < $1.name }
        return out
    }

    private func said(_ w: Workstream) -> String {
        guard let m = w.weekGoal else { return "No goal" }
        let sec: TimeInterval = TimeInterval(m) * 60
        return TimeLog.spent(sec) + " a week"
    }
}

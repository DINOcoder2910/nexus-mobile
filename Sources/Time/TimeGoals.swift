import SwiftUI
import NexusCore

/// The one daily goal. With a Study habit it is that habit's own (habits/habits.yaml, so every device has it); without one it is a
/// setting of this device, as the laptop's `dayGoalMin` is one of that computer.
@MainActor
enum TimeDayGoal {
    static let key = "nexus.time.dayGoalMin"

    static var habit: HabitBoard.Habit? { TodayHabitsLibrary.shared.board.flatMap { HabitBoard.studyHabit($0) } }

    static func minutes(own: Int) -> Int { habit.map { Int($0.goal.rounded()) } ?? own }
    static func seconds(own: Int) -> TimeInterval? {
        let m = minutes(own: own)
        return m > 0 ? TimeInterval(m * 60) : nil
    }

    static func set(_ minutes: Int, store: NexusStore) {
        if let habit {
            guard minutes > 0 else { store.toast = .init(message: "This is your habit \(habit.name): put it away in Habits to have no goal"); return }
            TimeTracker.shared.dayGoal(habit, minutes, store: store)
            return
        }
        let was = UserDefaults.standard.integer(forKey: key)
        UserDefaults.standard.set(minutes, forKey: key)
        store.toast = .init(message: minutes > 0 ? "\(TimeLog.spent(TimeInterval(minutes * 60))) a day" : "No daily goal",
                            action: .init(label: "Undo", testId: "toast-undo-action") { UserDefaults.standard.set(was, forKey: key) })
    }
}

/// Time's Goals tab (redrawn Dec 28 2026, the laptop's time/Goals.tsx): hours a week for every class and project (workstream.yaml
/// `week_goal`) with what the week has toward them, the daily goal with its streak, and the hours a paper in the next three weeks
/// suggests. The rules: NexusCore TimeGoalRules.
struct TimeGoals: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @AppStorage(TimeDayGoal.key) private var ownGoal = 0
    @State private var exams: [TimeGoalRules.Exam] = []
    @State private var width: CGFloat = 0

    var body: some View {
        let two: Bool = width >= 820
        let lines = two ? AnyLayout(HStackLayout(alignment: .top, spacing: 0)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
        let side: CGFloat = (width * 0.34).rounded()
        TimelineView(.everyMinute) { t in
            ScrollView {
                if width > 0 {
                    lines {
                        week(t.date, wide: (two ? width - side : width) >= 560).frame(width: two ? width - side : width)
                        VStack(alignment: .leading, spacing: 0) {
                            day(t.date)
                            papers
                        }
                        .frame(width: two ? side : width)
                        .overlay(alignment: .top) { if !two { Kit.line.frame(height: 1) } }
                    }
                    .overlay(alignment: .leading) { if two { Kit.line.frame(width: 1).offset(x: width - side) } }
                    .padding(.vertical, space.partGap / 2)
                    // (the feedback button and the iPhone's + float over the last line)
                    .padding(.bottom, Device.isPhone ? PhonePlus.room : 56)
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        // (a ScrollView is as wide as what it holds: nothing until its width is known, then never less than it was, so the least is said too)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .refreshable { store.reload() }
        .task(id: store.snapshot.loadedAt) { await readExams() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("time-goals")
    }

    // MARK: every week

    private struct Line: Identifiable {
        let id: String
        let name: String
        let seconds: TimeInterval
        let w: Workstream?
    }

    private func week(_ now: Date, wide: Bool) -> some View {
        let all = rows(now)
        let top: TimeInterval = max(1, all.map(\.seconds).max() ?? 1)
        return TimePart("Every week", say: wide ? "hours for each class; empty takes a goal off" : "empty takes a goal off") {
            VStack(alignment: .leading, spacing: 0) {
                if all.isEmpty { quiet("Add a class or project first.") }
                ForEach(all) { l in
                    TimeGoalRow(name: l.name, color: l.w == nil ? Kit.muted : store.color(workstream: l.id), seconds: l.seconds, top: top, w: l.w, wide: wide)
                    if l.id != all.last?.id { Kit.line.frame(height: 1) }
                }
            }
        }
    }

    /// Every class and project, also those with no time yet, in the sidebar's order; time on anything else after them.
    private func rows(_ now: Date) -> [Line] {
        let s = store.snapshot
        let days: [String] = (0..<7).map { Days.add(Days.weekStart(store.today), $0) }
        let spent = TimeLog.grouped(TimeTracker.shared.entries, days: days, now: now) { TimeTracker.place($0, in: s) }
        let time = Dictionary(spent.map { ($0.key, $0.seconds) }, uniquingKeysWith: +)
        var ids: [String] = s.groups.flatMap(\.workstreams)
        let known = Set(ids)
        ids += s.workstreams.values.filter { !known.contains($0.id) }.sorted { $0.name < $1.name }.map(\.id)
        var out: [Line] = []
        for id in ids {
            guard let w = s.workstreams[id], !w.parked, !w.finished, w.kind != "school" else { continue }
            out.append(Line(id: id, name: w.name, seconds: time[id] ?? 0, w: w))
        }
        let have = Set(out.map(\.id))
        for x in spent where x.seconds > 0 && !have.contains(x.key) {
            let name: String = x.key == "__gone" ? "Tasks no longer there" : x.key.isEmpty ? "Inbox" : s.workstreams[x.key]?.name ?? x.key
            out.append(Line(id: x.key, name: name, seconds: x.seconds, w: nil))
        }
        return out
    }

    // MARK: every day

    private func day(_ now: Date) -> some View {
        let habit = TimeDayGoal.habit
        let goal = TimeDayGoal.seconds(own: ownGoal)
        let streak = TimeLog.streakLine(studyHabit: habit, entries: TimeTracker.shared.entries, today: store.today, goal: goal, now: now)
        return TimePart("Every day") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    HoursBox(minutes: TimeDayGoal.minutes(own: ownGoal), most: TimeGoalRules.mostADay, label: "Hours a day", id: "day-goal",
                             wrong: "A daily goal is hours, like 3 or 2.5") { TimeDayGoal.set($0, store: store) }
                        .frame(width: 84)
                    Text("hours a day").font(.nx(.callout)).foregroundStyle(Kit.muted)
                }
                quiet(streak + ".").accessibilityIdentifier("day-goal-streak")
                quiet(habit.map { "It is your habit \($0.name), on every device." }
                      ?? "Kept on this \(Device.name). Add a Study habit in Habits to have one goal on every device.")
                    .accessibilityIdentifier("day-goal-where")
            }
        }
    }

    // MARK: before exams

    private var papers: some View {
        let fresh = exams.filter { store.workstream($0.id)?.weekGoal == nil }
        return TimePart("Before exams") {
            VStack(alignment: .leading, spacing: 10) {
                if exams.isEmpty { quiet("A paper in the next three weeks suggests its hours here.") }
                ForEach(exams) { x in
                    HStack(spacing: 10) {
                        Text(x.name).foregroundStyle(Kit.ink).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        Text(Days.label(x.date)).foregroundStyle(Kit.muted)
                        Text("\(x.hours)h a week").foregroundStyle(Kit.ink).monospacedDigit()
                    }
                    .font(.nx(.subheadline))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("exam-goal-" + x.id)
                }
                if !fresh.isEmpty {
                    Button { take(fresh) } label: {
                        Label(fresh.count == 1 ? "Set this goal" : "Set these \(fresh.count) goals", systemImage: "graduationcap")
                    }
                    .softButton()
                    .accessibilityIdentifier("time-goals-exams")
                }
            }
        }
    }

    private func take(_ fresh: [TimeGoalRules.Exam]) {
        func put(_ on: Bool) { for x in fresh { if let w = store.workstream(x.id) { store.weekGoal(w, on ? x.hours * 60 : nil) } } }
        put(true)
        guard store.problem == nil else { return }
        let words = fresh.count == 1 ? "a weekly goal for \(fresh[0].name)" : "\(fresh.count) weekly goals"
        store.toast = .init(message: "Set \(words) from exam dates", action: .init(label: "Undo", testId: "toast-undo-action") {
            put(false)
            store.toast = .init(message: "Undone")
        })
    }

    private func readExams() async {
        let folder = store.folder
        let v = try? await Task.detached(priority: .utility) { try SharedBackend.shared.call("exams", [], folder: folder) }.value
        if let v { exams = TimeGoalRules.exams(v) }
    }

    private func quiet(_ words: String) -> some View {
        Text(words).font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
    }
}

/// A class's week: its bar toward its goal (against the busiest class without one), and the goal in a box.
private struct TimeGoalRow: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    let name: String
    let color: Color
    let seconds: TimeInterval
    let top: TimeInterval
    /// nil: time on something that can't have a goal
    let w: Workstream?
    let wide: Bool

    private var goal: TimeInterval? { w?.weekGoal.map { TimeInterval($0 * 60) } }

    var body: some View {
        let part: Double = min(1, seconds / max(1, goal ?? top))
        let met: Bool = goal.map { seconds >= $0 } ?? false
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(name).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                if wide { bar(part).frame(maxWidth: .infinity) }
                Text(TimeLog.spentOrZero(seconds)).font(.nx(.subheadline)).monospacedDigit().foregroundStyle(met ? Kit.ink : Kit.muted)
                    .lineLimit(1).fixedSize().frame(minWidth: wide ? 62 : 0, alignment: .trailing)
                    .accessibilityIdentifier("goal-spent")
                if let w {
                    HStack(spacing: 6) {
                        Text("of").foregroundStyle(Kit.muted)
                        HoursBox(minutes: w.weekGoal, most: TimeGoalRules.mostAWeek, label: "Hours a week for \(w.name)", id: "goal-" + w.id,
                                 wrong: "A goal is hours a week, like 5 or 2.5") { store.weekGoal(w, $0 > 0 ? $0 : nil) }
                            .frame(width: 64)
                        Text("h").foregroundStyle(Kit.muted)
                    }
                    .font(.nx(.subheadline))
                } else if wide {
                    Color.clear.frame(width: 104, height: 1)
                }
            }
            if !wide { bar(part).padding(.leading, 18) }
        }
        .padding(.vertical, wide ? 4 : 8)
        .frame(minHeight: max(space.row, space.tap + 8))
    }

    private func bar(_ part: Double) -> some View {
        GeometryReader { g in
            Capsule().fill(Kit.selected)
                .overlay(alignment: .leading) { if part > 0 { Capsule().fill(color).frame(width: max(5, g.size.width * CGFloat(part))) } }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

/// Hours in a box: kept once he leaves it (Return, another box, another tab); empty is none.
private struct HoursBox: View {
    let minutes: Int?
    let most: Int
    let label: String
    let id: String
    let wrong: String
    let save: (Int) -> Void
    @Environment(NexusStore.self) private var store
    @State private var text = ""
    @FocusState private var typing: Bool

    private var said: String { TimeGoalRules.hours(minutes) }

    var body: some View {
        TextField("–", text: $text)
            .textFieldStyle(.kit)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            // (not the number pad: the iPhone's has no Return)
            .keyboardType(.numbersAndPunctuation)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .focused($typing)
            // (the field alone takes a press, and the kit's edge round it is a third of a box this small)
            .simultaneousGesture(TapGesture().onEnded { typing = true })
            .onSubmit { typing = false }
            .onChange(of: typing) { _, on in if !on { keep() } }
            .onChange(of: minutes, initial: true) { if !typing { text = said } }
            .onDisappear { if typing { keep() } }
            .accessibilityLabel(label)
            .accessibilityIdentifier(id)
    }

    private func keep() {
        // (as it was shown: 100 minutes stand as 1.7, and stay 100)
        guard text != said else { return }
        let was = minutes ?? 0
        let m = TimeGoalRules.minutes(text)
        // what is kept comes back through `minutes`; what isn't leaves the box as it was
        text = said
        guard let m, m <= most else { store.toast = .init(message: wrong); return }
        if m != was { save(m) }
    }
}

/// A subject's weekly goal picked from a held row on the Timer tab: 1 to 10 hours, or none (workstream.yaml `week_goal`).
struct GoalChoices: View {
    @Environment(NexusStore.self) private var store
    let w: Workstream

    /// The goals offered, in minutes (the Goals tab's box takes any; these cover a class to a big project).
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

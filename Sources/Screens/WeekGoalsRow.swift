import SwiftUI
import NexusCore

/// The week's goals over the Planner's days (nexus PlanTools.tsx WeekGoals): up to three, ticked, typed and taken off here, kept in
/// reviews/<Monday>.goals.md, which the Weekly review shows. Each change is made on the file as it is now, so a goal the laptop
/// added meanwhile stays.
struct WeekGoalsRow: View {
    @Environment(NexusStore.self) private var store
    let monday: String
    /// One under the other (the iPhone), or in a line.
    let stacked: Bool
    /// As the file has them; the Planner reads them with the folder (a week with none has its flag button instead of this row).
    @Binding var goals: [WeekGoals.Goal]
    /// The box stands open for the first one.
    @Binding var open: Bool
    @State private var draft = ""
    @FocusState private var typing: Bool

    private var path: String { WeekGoals.path(monday) }
    private var writable: Bool { store.snapshot.readOnlyReason == nil }

    var body: some View {
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: 2) {
                    if !goals.isEmpty { head }
                    ForEach(Array(goals.enumerated()), id: \.offset) { _, g in row(g) }
                    if canAdd(goals) { field(goals) }
                }
            } else {
                FlowRow(spacing: 14) {
                    head.frame(minHeight: 36)
                    ForEach(Array(goals.enumerated()), id: \.offset) { _, g in row(g) }
                    if canAdd(goals) { field(goals).frame(width: 250) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("week-goals")
        .task { if open { typing = true } }
    }

    private func canAdd(_ g: [WeekGoals.Goal]) -> Bool { writable && g.count < WeekGoals.most }
    static func read(_ store: NexusStore, _ monday: String) -> [WeekGoals.Goal] { WeekGoals.parse(DataFolder.text(store.folder, WeekGoals.path(monday)) ?? "") }

    private var head: some View {
        HStack(spacing: 6) {
            Image(systemName: "flag").imageScale(.small)
            Text("Goals, week of \(Apps.short(monday))")
        }
        .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
        .lineLimit(1)
    }

    private func row(_ g: WeekGoals.Goal) -> some View {
        HStack(spacing: 2) {
            Button { change { all in if let i = all.firstIndex(of: g) { all[i].done.toggle() } } } label: {
                HStack(spacing: 8) {
                    Image(systemName: g.done ? "checkmark.circle.fill" : "circle").font(.nx(.title3)).foregroundStyle(g.done ? Theme.accent : Kit.faint)
                    Text(g.text).strikethrough(g.done, color: Kit.faint).foregroundStyle(g.done ? Kit.muted : Kit.ink)
                        .multilineTextAlignment(.leading)
                }
                .font(.nx(.callout))
                .frame(minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(g.text)
            .accessibilityValue(g.done ? "Done" : "Not done")
            .accessibilityIdentifier("week-goal")
            if stacked { Spacer(minLength: 4) }
            if writable {
                Button { change { all in if let i = all.firstIndex(of: g) { all.remove(at: i) } } } label: {
                    Image(systemName: "xmark").font(.nx(.caption, .medium)).foregroundStyle(Kit.faint)
                        .frame(width: 32, height: 36).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(g.text)")
                .accessibilityIdentifier("week-goal-remove")
            }
        }
        .disabled(!writable)
    }

    private func field(_ g: [WeekGoals.Goal]) -> some View {
        HStack(spacing: 8) {
            Image(systemName: g.isEmpty && stacked ? "flag" : "plus").imageScale(.small).foregroundStyle(Kit.faint)
            TextField(g.isEmpty ? "Up to 3 goals for this week" : "Another goal", text: $draft)
                .focused($typing)
                .submitLabel(.done)
                .onSubmit(add)
                .onChange(of: typing) { if !typing { add(); open = false } }
                .accessibilityIdentifier("week-goal-add")
        }
        .font(.nx(.callout))
        .frame(minHeight: 36)
    }

    private func add() {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        draft = ""
        change { all in if all.count < WeekGoals.most { all.append(.init(text: t)) } }
    }

    private func change(_ edit: (inout [WeekGoals.Goal]) -> Void) {
        let was = Self.read(store, monday)
        var now = was
        edit(&now)
        if now == was { goals = was; return }
        let words: String = now.count > was.count ? "Goal added" : now.count < was.count ? "Goal taken off" : now.filter(\.done).count > was.filter(\.done).count ? "Goal met" : "Goal not met yet"
        if let note = store.writeText(path, WeekGoals.text(now), message: words) { store.problem = note.message } else { goals = now }
    }
}

/// The week's sum has a day (or days) over the free time: what doesn't fit goes to days with room before each deadline, with one
/// Undo for all of it (NexusCore EvenOut.swift, the laptop's Even out).
struct EvenOutButton: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    /// The days over their free time.
    let days: [String]
    /// the least side it takes a press on (a redrawn screen gives `space.tap`)
    var tap: CGFloat = 0
    /// beside the week's sum on the iPhone, which has said which days: "Even out"
    var short = false
    /// On a day's own head: quiet, "Even out" or its icon alone.
    enum Head { case words, icon }
    var head: Head?

    var body: some View {
        if let head { onHead(head) } else { button }
    }

    @ViewBuilder
    private func onHead(_ h: Head) -> some View {
        if let day = days.first, store.snapshot.readOnlyReason == nil {
            Button(action: go) {
                HStack(spacing: 4) {
                    Image(systemName: "rectangle.split.2x1").font(.system(size: 11))
                    if h == .words { Text("Even out").font(.nx(.footnote)) }
                }
                .foregroundStyle(Theme.soon).lineLimit(1).fixedSize()
                .frame(minWidth: 30, minHeight: 32)
                .contentShape(Rectangle().inset(by: -6))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Even out \(TodayView.weekday(day))")
            .accessibilityHint("Moves what doesn't fit to days with room, before each deadline")
            .accessibilityIdentifier("even-day")
        }
    }

    @ViewBuilder
    private var button: some View {
        if !days.isEmpty && store.snapshot.readOnlyReason == nil {
            let words: String = days.count == 1 ? "Even out \(TodayView.weekday(days[0]))" : "Even out the week"
            Button(action: go) {
                Text(short ? "Even out" : words).lineLimit(1).fixedSize()
            }
            .buttonStyle(KitTapStyle(least: tap))
            .accessibilityLabel(words)
            .accessibilityHint("Moves what doesn't fit to days with room, before each deadline")
            .accessibilityIdentifier("even-week")
        }
    }

    private func go() { Self.run(days, store, cal) }

    static func run(_ days: [String], _ store: NexusStore, _ cal: CalendarStore) {
        guard let span = WeekPlan.evenSpan(days) else { return }
        let evs = PlanNumbers.events(cal, from: span.start, through: Days.add(span.start, span.count - 1))
        let w = PlanNumbers.week(store, start: span.start, days: span.count, events: evs)
        let moves = WeekPlan.evenOut(w, days: days, off: store.snapshot.daysOff)
        withAnimation(Kit.spring) { store.evenOut(moves) }
    }
}

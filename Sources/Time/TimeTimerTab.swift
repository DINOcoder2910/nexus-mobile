import SwiftUI
import NexusCore

/// Time's first tab: the timer, with the study watch beside it (under it on a narrow page), and the day, the week and the school year
/// below (TimeOverview.swift). Where each stands at which width is NexusCore TimeLayout.
struct TimeTimerTab: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Binding var week: String?
    @Binding var day: String?
    /// a session's times, to change them
    let change: (TimeLog.Entry) -> Void
    /// a block filled with what is due, or back to the one that runs (Sources/Study/StartStudy.swift)
    let study: () -> Void
    let goals: () -> Void

    /// the ended focus whose question was skipped (kept, so the stage doesn't ask again on the next visit)
    @AppStorage("time-focus-skipped") private var skipped = ""
    @State private var width: CGFloat = 0
    private var tracker: TimeTracker { .shared }

    var body: some View {
        let layout = TimeLayout.at(width, phone: Device.isPhone)
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            ScrollView {
                VStack(spacing: 0) {
                    if width > 0 { top(layout, now: ctx.date) }
                    TimeOverview(week: $week, day: $day, columns: layout.columns, now: ctx.date, change: change, goals: goals)
                }
            }
            .refreshable { store.reload() }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // (the dial says what runs, with Stop: the iPhone's pill said it again over it)
        .onAppear { tracker.onDial = true }
        .onDisappear { tracker.onDial = false }
    }

    @ViewBuilder
    private func top(_ layout: TimeLayout, now: Date) -> some View {
        if let watch = layout.watch {
            HStack(spacing: 0) {
                stage(layout, now: now).frame(maxWidth: .infinity, maxHeight: .infinity)
                StudyWatchPlace(now: now).frame(width: watch).frame(maxHeight: .infinity)
            }
            .frame(minHeight: space.compact ? 360 : 400)
            .fixedSize(horizontal: false, vertical: true)
        } else {
            stage(layout, now: now)
            StudyWatchPlace(now: now, tall: Device.isPhone && !layout.beside ? 420 : 400)
        }
    }

    /// Running, on a break, a focus just ended, or the dial to set. Dark in light mode too, as the watch is.
    private func stage(_ layout: TimeLayout, now: Date) -> some View {
        let studies: Bool = StudyLibrary.shared.hasStudy && store.snapshot.readOnlyReason == nil
        return Group {
            if let c = tracker.current {
                TimeRunning(entry: c, layout: layout, block: StudyBlockView.running(nil) != nil ? study : nil)
            } else if let b = tracker.onBreak {
                TimeOnBreak(rest: b, layout: layout)
            } else if let e = tracker.focusToNote(now: now), e.id != skipped {
                TimeFocusDone(entry: e, layout: layout) { skipped = e.id }
                    .id(e.id) // (another focus's question doesn't get this one's half-written answer)
            } else {
                starter(layout, study: studies ? study : nil)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func starter(_ layout: TimeLayout, study: (() -> Void)?) -> some View {
        let all: [TimeLog.Entry] = tracker.entries
        let open: [NexusTask] = Array(store.planning.todayPlan.filter { !$0.done && $0.hasId }.prefix(5))
        let subjects: [Workstream] = TimeLog.sessionSubjects(store.snapshot, entries: all)
        let last: TimeLog.Entry? = TimeDial.lastStopped(all).flatMap { tracker.canResume($0, store: store) ? $0 : nil }
        return TimeStarter(layout: layout, tasks: open, subjects: subjects, last: last, study: study)
    }
}

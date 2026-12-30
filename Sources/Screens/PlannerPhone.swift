import NexusCore
import SwiftUI

// The parts of the iPhone's Planner (Dec 30 2026, "so crowded and nothing is collapsible"): a day's quiet lines and rows, and the month
// that the page's name opens. The page itself is PlannerView's `phonePage`; the iPad uses none of this.

/// A quiet line in a day that opens to what it stands for, where a task's ring and words would be: "4 events, first 8:30".
struct DayQuietLine<Content: View>: View {
    let icon: String
    let words: String
    let id: String
    @Binding var open: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        Button { withAnimation(.snappy(duration: 0.25)) { open.toggle() } } label: {
            HStack(spacing: FramedLine.gap) {
                Image(systemName: icon).font(.system(size: 15)).foregroundStyle(Kit.muted).frame(width: FramedLine.mark)
                Text(words).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(Kit.muted)
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(open ? "Open" : "Closed")
        .accessibilityIdentifier(id)
        if open { content() }
    }
}

/// An event of a day: when, and its name. `alone`: it is the day's only one, with the sign the line of several has.
struct DayEventRow: View {
    let event: CalEvent
    let day: String
    var alone = false
    let open: (EventSheet?) -> Void

    var body: some View {
        Button { open(event.sheet) } label: {
            HStack(spacing: FramedLine.gap) {
                Image(systemName: "calendar").font(.system(size: 15)).foregroundStyle(Kit.muted).opacity(alone ? 1 : 0).frame(width: FramedLine.mark)
                Text((event.allDay ? "" : PlannerView.eventClock(event, day)) + event.title)
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { EventMenu(event: event) { open($0) } }
        .accessibilityLabel((event.allDay ? "" : PlannerView.eventClock(event, day)) + event.title)
        .accessibilityIdentifier("plan-event")
    }
}

/// A deadline on its day, for a task that isn't planned that day: a flag where the ring would be, its name, and what it still needs.
struct DayDueRow: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask

    var body: some View {
        let planned: Bool = task.plannedDays.contains { $0 >= store.today }
        Button { store.open(task) } label: {
            HStack(spacing: FramedLine.gap) {
                Image(systemName: task.key ? "star.fill" : "flag").font(.system(size: 15))
                    .foregroundStyle(task.key ? Theme.key : planned ? store.color(task) : Theme.soon).frame(width: FramedLine.mark)
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.text).font(.nx(size: 15.5)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                    Text(planned ? "deadline" : "deadline · no time planned").font(.nx(.footnote)).foregroundStyle(planned ? Kit.muted : Theme.soon).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 7)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { TaskMenu(task: task) }
        .accessibilityLabel("Deadline: \(task.text)")
        .accessibilityValue(planned ? "" : "no time planned")
    }
}

/// What comes back, on one day: its ring for that day and its name.
struct DayRepeatRow: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask
    let day: String

    var body: some View {
        HStack(spacing: FramedLine.gap) {
            RepeatTick(task: task, day: day, size: 19).frame(width: FramedLine.mark)
            Button { store.open(task) } label: {
                Text(task.text).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu { TaskMenu(task: task, day: day) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plan-repeat")
    }
}

/// What the page's name opens: a view back, today, a view on, and the month to go to any day.
struct PlannerJump: View {
    @Environment(\.dismiss) private var dismiss
    let today: String
    let days: [String]
    /// it is a week: its steps are called by their week
    let week: Bool
    let step: (Int) -> Void
    /// nil: back to today
    let go: (String?) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 8) {
                        press(week ? "Week before" : "Earlier", "week-prev") { step(-1) }
                        press(week ? "This week" : "Today", "jump-today") { go(nil) }
                        press(week ? "Week after" : "Later", "week-next") { step(1) }
                    }
                    SmallMonth(today: today, focus: days.first ?? today, shown: Set(days)) { d in go(d); dismiss() }
                }
                .padding(18)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Kit.page)
            .navigationTitle("Go to")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func press(_ words: String, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button { act(); dismiss() } label: { Text(words).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, minHeight: 32) }
            .buttonStyle(KitButtonStyle(kind: .tone, small: true))
            .accessibilityIdentifier(id)
    }
}

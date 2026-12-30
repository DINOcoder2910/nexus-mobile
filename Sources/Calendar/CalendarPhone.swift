import NexusCore
import SwiftUI

/// The iPhone's Calendar: everything of the shown days that has no time (all-day events, what is due, what he is working on) as one
/// quiet line that opens (Dec 30 2026; before, these took half the screen). Nothing there: no line. A day alone opens to calm rows,
/// several days to the band and the bars over their columns.
struct AllDayPhoneLine<Band: View>: View {
    @Environment(NexusStore.self) private var store
    let days: [String]
    let today: String
    let allDay: (String) -> [CalThing]
    let load: WeekPlan.Day?
    let stretches: StretchBoard?
    let tap: (CalThing) -> Void
    let show: (EventSheet) -> Void
    @ViewBuilder let band: () -> Band

    /// Each thing once, though it is on several of the days; what is due first.
    private var things: [CalThing] {
        var seen = Set<String>()
        let all = days.flatMap { allDay($0) }.filter { th in
            if case .event(let e) = th.kind { return seen.insert("e|" + e.id).inserted }
            return seen.insert(th.id).inserted
        }
        return all.filter { $0.task != nil } + all.filter { $0.task == nil }
    }

    private var bars: [Stretch] {
        guard let stretches, let first = days.first, let last = days.last else { return [] }
        return stretches.rows(PlannerShow()).filter { $0.from <= last && $0.to >= first }
    }

    var body: some View {
        let things = things, bars = bars
        let on = bars.filter { !$0.done }
        let due = things.filter { $0.task != nil }, events = things.filter { $0.task == nil }
        if let line = AllDayLine(due: due.map(\.title), events: events.map(\.title), projects: (on.isEmpty ? bars : on).map(\.title)) {
            PhoneLine(page: "calendar", id: "allday", openTitle: "All day and projects") {
                square(things.first?.color ?? bars.first.map { color($0) } ?? Theme.accent)
                Text(line.name).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                Text(([line.more > 0 ? "+\(line.more)" : ""] + line.rest.map { "· " + $0 }).filter { !$0.isEmpty }.joined(separator: " "))
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1).layoutPriority(1)
            } content: {
                if days.count == 1 { day(things, bars) } else { UpTo(most: 240) { band() } }
            }
        }
    }

    private func day(_ things: [CalThing], _ bars: [Stretch]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            UpTo(most: 240) {
                VStack(spacing: 0) {
                    ForEach(things) { th in
                        Button { tap(th) } label: { row(th.color, th.title, until(th), faint: false) }
                            .buttonStyle(.plain)
                            .calendarMenu(th, show: show)
                            .accessibilityIdentifier(th.task == nil ? "cal-allday" : "cal-allday-task")
                    }
                    ForEach(bars) { r in
                        Button { stretches?.open(r) } label: { row(color(r), r.title, r.done ? "done" : "until \(Stretches.day(r.to))", faint: r.done) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("stretch-row")
                    }
                }
            }
            if let load, !load.past {
                DayLoad(day: load, size: 13, bar: false).padding(.horizontal, 18).padding(.vertical, 6)
                    .accessibilityIdentifier("cal-day-load")
            }
            if let stretches {
                Button { stretches.start(from: days.first ?? today) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "plus").font(.system(size: 13, weight: .medium)).frame(width: 12)
                        Text("Work on something").font(.nx(.body))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("stretch-add")
            }
        }
    }

    private func row(_ color: Color, _ title: String, _ note: String?, faint: Bool) -> some View {
        HStack(spacing: 10) {
            square(color).frame(width: 12)
            Text(title).font(.nx(.body)).foregroundStyle(faint ? Kit.faint : Kit.ink).lineLimit(1)
            Spacer(minLength: 8)
            if let note { Text(note).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1).layoutPriority(1) }
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func square(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10).accessibilityHidden(true)
    }

    private func color(_ r: Stretch) -> Color { r.place == nil ? Theme.accent : store.color(workstream: r.place?.id) }

    private func until(_ th: CalThing) -> String? {
        guard case .event(let e) = th.kind else { return "due" }
        guard let last = e.days.last, let day = days.first, last > day else { return nil }
        return "until \(Stretches.day(last))"
    }
}

/// The hours on the iPhone run to the screen's end under the tab bar, and their last row scrolls clear of it and of the +.
struct PhoneRunsUnder: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.contentMargins(.bottom, PhonePlus.room, for: .scrollContent).feedsPhoneFoot() } else { content }
    }
}

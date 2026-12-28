import EventKit
import SwiftUI
import NexusCore

/// The Calendar's left column (Dec 28 2026, the laptop's new layout): the month with the days shown marked, the device's calendars each
/// with its colour's box, and what the days show. On the iPad it stands beside the days or comes over them (PlanColumns), on the
/// iPhone it is a sheet from the head.
struct CalendarLeft: View {
    @Environment(CalendarStore.self) private var cal
    @Environment(\.space) private var space
    let today: String
    /// The day the Calendar is on: the month opens on its month and follows it.
    let focus: String
    /// The days standing in the hours (none in the Month and the Agenda, which mark nothing).
    let shown: [String]
    let mode: CalMode
    let pick: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap) {
                SmallMonth(today: today, focus: focus, shown: Set(shown), pick: pick)
                calendars
                shows
            }
            .padding(.horizontal, space.colPad).padding(.vertical, space.partGap / 2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func name(_ words: String) -> some View {
        Text(words).font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private var calendars: some View {
        let groups = cal.bySource
        return VStack(alignment: .leading, spacing: 0) {
            name("Calendars")
            if groups.isEmpty { Text("None yet.").font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
            ForEach(groups) { (g: CalendarStore.CalSource) in account(g, named: groups.count > 1) }
        }
    }

    @ViewBuilder
    private func account(_ g: CalendarStore.CalSource, named: Bool) -> some View {
        if named {
            Text(g.source).font(.nx(.caption)).foregroundStyle(Kit.faint).lineLimit(1).padding(.top, 6)
        }
        ForEach(g.calendars, id: \.calendarIdentifier) { (c: EKCalendar) in
            CheckLine(words: c.title, on: cal.isShown(c), color: Color(cgColor: c.cgColor), id: "cal-calendar") {
                cal.setShown(c, !cal.isShown(c))
            }
        }
    }

    private var shows: some View {
        VStack(alignment: .leading, spacing: 0) {
            name("Show")
            CheckLine(words: "Work and deadlines", on: cal.showTasks, color: Kit.muted, id: "cal-show-tasks") { cal.showTasks.toggle() }
            if mode.timed {
                CheckLine(words: "Open time", on: cal.showOpen, color: Kit.muted, id: "cal-show-open") { cal.showOpen.toggle() }
            }
            if mode == .week {
                CheckLine(words: "Weekends", on: cal.weekends, color: Kit.muted, id: "cal-show-weekends") { cal.weekends.toggle() }
            }
        }
    }
}

/// A box in its colour and its name: the whole line switches it.
private struct CheckLine: View {
    @Environment(\.space) private var space
    let words: String
    let on: Bool
    let color: Color
    let id: String
    let toggle: () -> Void

    var body: some View {
        Button { withAnimation(Kit.snap) { toggle() } } label: {
            HStack(spacing: 10) {
                box
                Text(words).font(.nx(.subheadline)).foregroundStyle(on ? Kit.ink : Kit.muted).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(minHeight: max(space.tap, space.row - 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(words)
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private var box: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        return shape.fill(on ? color : Color.clear)
            .overlay { shape.strokeBorder(color, lineWidth: 1.5) }
            .overlay {
                if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Kit.page) }
            }
            .frame(width: 18, height: 18)
    }
}

/// A small month, Monday first: today filled, the days shown on a tone of their own; a press goes to the day.
private struct SmallMonth: View {
    @Environment(\.space) private var space
    let today: String
    let focus: String
    let shown: Set<String>
    let pick: (String) -> Void
    /// The month looked at with ‹ ›, until the Calendar goes to another day.
    @State private var month: String?

    private static let letters = ["M", "T", "W", "T", "F", "S", "S"]

    var body: some View {
        let first: String = DayLayout.monthStart(month ?? focus)
        let days: [String] = DayLayout.monthGrid(first)
        VStack(spacing: 2) {
            head(first)
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(Self.letters[i]).font(.nx(.caption2)).foregroundStyle(Kit.muted).frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            .padding(.bottom, 2)
            ForEach(0..<(days.count / 7), id: \.self) { r in
                HStack(spacing: 2) {
                    ForEach(0..<7, id: \.self) { c in cell(days[r * 7 + c], in: first) }
                }
            }
        }
        .onChange(of: focus) { _, _ in month = nil }
    }

    private func head(_ first: String) -> some View {
        HStack(spacing: 0) {
            Text((Days.date(first) ?? Date()).formatted(.dateTime.month(.wide).year()))
                .font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                .accessibilityIdentifier("cal-small-month")
            Spacer(minLength: 0)
            turn("chevron.left", "Month before", -1, first)
            turn("chevron.right", "Month after", 1, first)
        }
    }

    private func turn(_ icon: String, _ words: String, _ n: Int, _ first: String) -> some View {
        Button { month = DayLayout.addMonths(first, n) } label: {
            Image(systemName: icon).font(.system(size: 12, weight: .medium)).foregroundStyle(Kit.muted)
                .frame(width: space.tap, height: space.tap).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(words)
    }

    private func cell(_ day: String, in first: String) -> some View {
        let isToday: Bool = day == today
        let marked: Bool = shown.contains(day)
        let inMonth: Bool = day.prefix(7) == first.prefix(7)
        let ink: Color = isToday ? Kit.onAccent : inMonth ? Kit.ink : Kit.faint
        let back: Color = isToday ? Theme.accent : marked ? Kit.selected : Color.clear
        return Button { pick(day) } label: {
            Text(String(Int(day.suffix(2)) ?? 0))
                .font(.nx(.footnote, isToday ? .semibold : .regular)).monospacedDigit()
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity, minHeight: max(30, space.tap - 2))
                .background(back, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Days.label(day) + (isToday ? ", today" : ""))
        .accessibilityAddTraits(marked ? .isSelected : [])
        .accessibilityIdentifier("cal-small-day")
    }
}

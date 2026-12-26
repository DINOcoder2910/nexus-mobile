import SwiftUI
import NexusCore

/// The Planner's tools from the laptop (desktop PlanTools.tsx): Find time, and what the Weekly review (WeeklyReviewSheet.swift) shares
/// with it. Free time is worked out here with this device's own calendars (EventKit), as the
/// Planner draws it, so it counts the events the iPad sees; the rest is the laptop's own backend over the data folder.
enum PlanTools {
    /// a day's timed events as busy stretches, as the Planner counts them
    @MainActor
    static func spans(_ cal: CalendarStore, from first: String, through last: String) -> (String) -> [TodayPlan.Span] {
        var byDay: [String: [TodayPlan.Span]] = [:]
        if cal.eventsOnPlan {
            for e in cal.events(from: first, through: last) where !e.allDay {
                for d in e.days where d >= first && d <= last {
                    if let c = DayLayout.clip(start: e.start, end: e.end, day: d) { byDay[d, default: []].append(TodayPlan.Span(c.start, max(c.end, c.start + 15))) }
                }
            }
        }
        return { byDay[$0] ?? [] }
    }

    static var nowMinutes: Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// to the quarter hour, "0m" for none (the laptop's about)
    static func about(_ min: Int) -> String {
        let q: Int = (min + 7) / 15 * 15
        let d = dur(q)
        return d.isEmpty ? "0m" : d
    }

    static func clock(_ m: Int) -> String { String(format: "%d:%02d", m / 60, m % 60) }

    /// "1h 30m", as the laptop's dur
    static func dur(_ min: Int) -> String {
        guard min > 0 else { return "" }
        let h = min / 60, m = min % 60
        return h > 0 ? (m > 0 ? "\(h)h \(m)m" : "\(h)h") : "\(m)m"
    }
}

/// Find time (the laptop's FindTime): free stretches of 30 minutes, an hour or two hours in the next week; a stretch opens its day.
struct FindTimeSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @Environment(\.dismiss) private var dismiss
    var onDay: (String) -> Void
    @State private var want = 60

    var body: some View {
        let today = store.today
        let slots = WeekPlan.findTime(store.planning, start: today, now: PlanTools.nowMinutes, minutes: want, days: 7,
                                      events: PlanTools.spans(cal, from: today, through: Days.add(today, 6)))
        let days = slots.reduce(into: [String]()) { if $0.last != $1.day { $0.append($1.day) } }
        NavigationStack {
            List {
                Section {
                    Picker("How long", selection: $want) {
                        Text("30m").tag(30); Text("1h").tag(60); Text("2h").tag(120)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("find-time-want")
                } footer: {
                    Text("Between your events and timed tasks, 8 am to 10 pm, from now. Tap one to open its day in the Planner.")
                }
                if slots.isEmpty {
                    Text("No free \(PlanTools.dur(want)) in the next week.").foregroundStyle(.secondary).accessibilityIdentifier("find-time-none")
                }
                ForEach(days, id: \.self) { d in
                    Section(DayWords.day(d)) {
                        ForEach(slots.filter { $0.day == d }, id: \.span) { s in
                            Button { onDay(d); dismiss() } label: {
                                HStack {
                                    Text("\(PlanTools.clock(s.span.start)) – \(PlanTools.clock(s.span.end))").monospacedDigit().foregroundStyle(Kit.ink)
                                    Spacer()
                                    Text(PlanTools.dur(s.span.minutes)).foregroundStyle(.secondary)
                                }
                                .font(.nx(.callout))
                            }
                            .accessibilityIdentifier("find-time-slot")
                        }
                    }
                }
            }
            .navigationTitle("Find time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

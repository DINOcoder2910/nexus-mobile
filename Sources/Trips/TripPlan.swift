import EventKit
import SwiftUI
import NexusCore

/// Every day of the trip with the calendar's events on the trip's clock, his own time small beside it when that differs. An event opens
/// as the Calendar opens it, a day's name opens the Calendar on that day, + adds to it in the system's own form. No classes.
struct TripPlan: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @Environment(\.horizontalSizeClass) private var across
    let trip: Spending.Trip
    /// the trip's own day now
    let day: String
    /// in one column the days gone by stand behind a line, so that today is near the top
    let folds: Bool
    let go: (Screen) -> Void
    @State private var sheet: EventSheet?
    @State private var earlier = false

    private var phone: Bool { Device.isPhonePage(across) }
    private var away: Bool { TripRules.away(trip.rules, here: SecondHours.here) }
    private var sample: Bool { TestHooks.tripSample }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if cal.canRead || sample { days } else { ask }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .eventSheet($sheet, store: cal)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trips-plan")
    }

    /// the calendar isn't read here yet: asked once by iOS, after that in its Settings
    private var ask: some View {
        VStack(spacing: 6) {
            EmptyNote(title: "Your calendar isn’t connected", detail: "Flights, bookings and plans from it show here, day by day.", icon: "calendar", tight: true)
            Button {
                if cal.notAsked {
                    Task { await cal.requestAccess() }
                } else if let u = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(u)
                }
            } label: { Text("Connect a calendar").frame(minHeight: 30) }
                .mainButton()
                .fixedSize()
                .accessibilityIdentifier("trips-connect")
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trips-nocal")
    }

    @ViewBuilder private var days: some View {
        // (a day more at each end: over there it may be another date)
        let found: [CalEvent] = cal.events(from: Days.add(trip.start, -1), through: Days.add(trip.end, 1)).filter { !$0.id.hasPrefix("timetable|") }
        let byId: [String: CalEvent] = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let plan: [TripRules.Day] = TripRules.plan(trip.rules, found.map(Self.event), here: SecondHours.here)
        let on: Bool = trip.start < day && day <= trip.end
        let gone: [TripRules.Day] = folds && on ? plan.filter { $0.day < day } : []
        if !gone.isEmpty {
            Button { withAnimation(.snappy(duration: 0.25)) { earlier.toggle() } } label: {
                HStack(spacing: 8) {
                    Text(gone.count == 1 ? "The day before" : "The \(gone.count) days before").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
                    Spacer(minLength: 8)
                    FoldChevron(open: earlier)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(earlier ? "Open" : "Closed")
            .accessibilityIdentifier("trips-earlier")
            if earlier { ForEach(gone) { one($0, byId) } }
        }
        ForEach(gone.isEmpty ? plan : plan.filter { $0.day >= day }) { one($0, byId) }
    }

    private static func event(_ e: CalEvent) -> TripRules.Event {
        var no = false
        for p in e.event?.attendees ?? [] where p.isCurrentUser && p.participantStatus == EKParticipantStatus.declined { no = true }
        let first: String = Days.iso(e.start)
        // (an all-day event's last day is the last one it touches)
        let last: String = e.allDay ? (e.days.last ?? first) : Days.iso(e.end)
        return TripRules.Event(id: e.id, title: e.title, day: first, endDay: last, start: e.allDay ? nil : time(e.start), end: e.allDay ? nil : time(e.end),
                               allDay: e.allDay, declined: no)
    }

    private static func time(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    // MARK: a day

    private func one(_ d: TripRules.Day, _ byId: [String: CalEvent]) -> some View {
        let past: Bool = d.day < day, now: Bool = d.day == day
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button { store.calendarDay = d.day; go(.calendar) } label: {
                    Text(Days.label(d.day)).font(.nx(.headline, .semibold)).foregroundStyle(past ? Kit.muted : Kit.ink)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens this day in the Calendar")
                .accessibilityIdentifier("trips-day-\(d.day)")
                if now { Text("Today").font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.accent).accessibilityIdentifier("trips-today") }
                Spacer(minLength: 8)
                if !cal.writableCalendars.isEmpty {
                    Button { add(d.day) } label: {
                        Image(systemName: "plus").font(.system(size: 14, weight: .medium)).foregroundStyle(Kit.muted)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add to \(Days.label(d.day))")
                    .accessibilityIdentifier("trips-add-\(d.day)")
                }
            }
            ForEach(d.rows) { r in
                TripLine()
                if let e = byId[r.id] { row(r, e, past: past) }
            }
            if d.rows.isEmpty { TripLine() }
        }
        .id("trip-day-\(d.day)")
    }

    private func row(_ r: TripRules.Row, _ e: CalEvent, past: Bool) -> some View {
        let there: String = r.start.map(TripsModel.clock) ?? "All day"
        var mine = ""
        if away, r.start != nil, let s = r.event.start {
            mine = (r.event.day == r.day ? "" : Days.shortDay(r.event.day) + " ") + TripsModel.clock(s)
        }
        let till: String = r.till.map { " to \(Days.label($0))" } ?? ""
        let place: String = (e.location ?? "").split(whereSeparator: { $0 == "," || $0.isNewline }).first.map(String.init) ?? ""
        let said: String = [there, mine.isEmpty ? "" : "\(mine) here", e.title + till, place].filter { !$0.isEmpty }.joined(separator: ", ")
        return Button { if let s = e.sheet { sheet = s } } label: {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(there).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                    if !mine.isEmpty { Text(mine).font(.nx(.caption)).foregroundStyle(Kit.faint) }
                }
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 72, alignment: .trailing)
                RoundedRectangle(cornerRadius: 1.5).fill(e.color).frame(width: 3, height: 24)
                if phone {
                    VStack(alignment: .leading, spacing: 1) {
                        title(e.title, till)
                        if !place.isEmpty { Text(place).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                } else {
                    title(e.title, till)
                    Spacer(minLength: 10)
                    if !place.isEmpty { Text(place).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1) }
                }
            }
            .padding(.vertical, 6)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(past ? 0.6 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(said)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("trips-event")
    }

    private func title(_ words: String, _ till: String) -> some View {
        Text("\(words)\(Text(till).foregroundStyle(Kit.muted))")
            .font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
    }

    /// 9am over there, in the system's own form (which is on this device's clock)
    private func add(_ day: String) {
        if let d = Zones.moment(day: day, time: "09:00", zone: trip.zone ?? SecondHours.here) { sheet = .new(d) }
    }
}

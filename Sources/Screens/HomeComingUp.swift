import NexusCore
import SwiftUI

/// Home's Coming up (the laptop's ComingUp and KeyDates in Home.tsx, Dec 28 2026; its rules are NexusCore's HomeComing.swift): the next
/// seven days, a day a row, with what is due and what is on the calendar, "+2" for the rest; then the starred dates, soonest first.
struct HomeComingUp: View {
    var go: (Screen) -> Void = { _ in }
    /// the column's width
    let width: CGFloat
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across
    @State private var eventSheet: EventSheet?
    @State private var allKeys = false

    private var phone: Bool { Device.isPhonePage(across) }
    private var narrow: Bool { width < 420 }
    /// the day's name before its things
    private var nameWide: CGFloat { narrow ? 92 : 104 }

    var body: some View {
        let events: [String: [CalEvent]] = coming()
        let days: [HomeComing.Day] = HomeComing.days(today: store.today, due: { store.planning.due(on: $0) }, events: { Self.plain(events[$0] ?? [], on: $0) })
        VStack(alignment: .leading, spacing: 0) {
            if phone {
                PhoneFold("Coming up", page: "home", id: "coming", count: days.isEmpty ? nil : DayWords.plural(days.count, "day"), trail: { toCalendar }) {
                    week(days, events)
                }
            } else {
                HStack {
                    SectionHead(title: "Coming up")
                    Spacer(minLength: 8)
                    toCalendar
                }
                week(days, events)
            }
            keys.padding(.top, phone ? 6 : space.colPad)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-coming")
        .eventSheet($eventSheet, store: cal)
    }

    // MARK: the seven days

    /// each day's events, all-day ones first, as the Calendar has them
    private func coming() -> [String: [CalEvent]] {
        var out: [String: [CalEvent]] = [:]
        for n in 1...HomeComing.ahead {
            let day: String = Days.add(store.today, n)
            out[day] = TodayEvents.allDay(cal, day) + TodayEvents.spans(cal, day).sorted { $0.start < $1.start }.map(\.event)
        }
        return out
    }

    private static func plain(_ events: [CalEvent], on day: String) -> [HomeComing.Event] {
        events.map { e in
            let start: Int? = e.allDay ? nil : DayLayout.clip(start: e.start, end: e.end, day: day)?.start
            return HomeComing.Event(id: e.id, title: e.title, start: start)
        }
    }

    private func day(_ d: HomeComing.Day, _ events: [CalEvent]) -> some View {
        // the name before them, "+2" after them
        let room: Double = Double(width - nameWide - 12 - 44)
        let show: Int = HomeComing.onLine(d.things, width: room)
        let rest: Int = d.things.count - show
        return HStack(spacing: 8) {
            Button { calendar(d.date) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(d.name).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                    Text(d.short).font(.nx(.footnote)).foregroundStyle(Kit.faint)
                }
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: nameWide, alignment: .leading)
                .frame(minHeight: space.tap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(Days.label(d.date)), in the Calendar")
            .accessibilityIdentifier("home-coming-name")
            HStack(spacing: 14) {
                ForEach(d.things.prefix(show)) { t in thing(t, events) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if rest > 0 {
                Button { calendar(d.date) } label: {
                    Text("+\(rest)").font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted)
                        .frame(minWidth: max(32, space.tap - 8), minHeight: space.tap, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(rest) more that day")
                .accessibilityIdentifier("home-coming-more")
            }
        }
        .frame(minHeight: space.row)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-coming-day")
    }

    private var toCalendar: some View {
        Button { go(.calendar) } label: {
            Text("Calendar").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                .frame(minHeight: space.tap).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home-calendar")
    }

    @ViewBuilder
    private func week(_ days: [HomeComing.Day], _ events: [String: [CalEvent]]) -> some View {
        if days.isEmpty {
            Text("Nothing due and no events in the next week.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .frame(minHeight: space.row)
                .accessibilityIdentifier("home-coming-none")
        }
        ForEach(days) { d in
            day(d, events[d.date] ?? [])
            if d.id != days.last?.id { Rectangle().fill(Kit.line).frame(height: 1) }
        }
    }

    /// The Calendar on that day.
    private func calendar(_ day: String) {
        store.calendarDay = day
        go(.calendar)
    }

    private func thing(_ t: HomeComing.Thing, _ events: [CalEvent]) -> some View {
        let task: NexusTask? = t.task.flatMap { store.task($0) }
        let event: CalEvent? = events.first { "event-" + $0.id == t.id }
        return Button { open(t, task, event) } label: {
            HStack(spacing: 6) {
                if let task {
                    Image(systemName: "flag").font(.system(size: 11, weight: .semibold)).foregroundStyle(store.color(task))
                } else {
                    SubjectDot(color: event?.color ?? Theme.accent)
                }
                if t.star { Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(Theme.key) }
                Text(t.title).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(1)
                if !t.after.isEmpty { Text(t.after).font(.nx(.footnote)).foregroundStyle(Kit.faint).lineLimit(1).layoutPriority(1) }
            }
            .frame(minHeight: space.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([t.title, task == nil ? "" : "due", t.star ? "key date" : "", t.after].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(t.task == nil ? "home-coming-event" : "home-coming-task")
    }

    /// The task, or what the event opens on the sky.
    private func open(_ t: HomeComing.Thing, _ task: NexusTask?, _ event: CalEvent?) {
        if let task { store.open(task) } else { eventSheet = HomeSkyView.follow(t.title, event, store, go) }
    }

    // MARK: the key dates

    /// The starred dates (exams count down in Finals), and the next application while it is over a week off; "n more" shows them all.
    @ViewBuilder
    private var keys: some View {
        let dates: [NexusTask] = DayLibrary.shared.keyDates(store.planning)
        let app = HomeComing.later(DayLibrary.shared.home)
        if !dates.isEmpty || app != nil {
            VStack(alignment: .leading, spacing: 0) {
                if phone {
                    PhoneFold("Key dates", page: "home", id: "keys", count: "\(dates.count + (app == nil ? 0 : 1))", trail: { keysAll(dates.count) }) {
                        keyRows(dates, app)
                    }
                } else {
                    HStack {
                        SectionHead(title: "Key dates")
                        Spacer(minLength: 8)
                        keysAll(dates.count)
                    }
                    .frame(minHeight: space.tap)
                    keyRows(dates, app)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home-keys")
        }
    }

    @ViewBuilder
    private func keysAll(_ count: Int) -> some View {
        if count > HomeComing.keys {
            Button { withAnimation(Kit.spring) { allKeys.toggle() } } label: {
                Text(allKeys ? "Show fewer" : "\(count - HomeComing.keys) more").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
                    .frame(minHeight: space.tap).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home-keys-all")
        }
    }

    @ViewBuilder
    private func keyRows(_ dates: [NexusTask], _ app: (name: String, days: Int)?) -> some View {
        ForEach(allKeys ? dates : Array(dates.prefix(HomeComing.keys))) { t in key(t) }
        if let app { application(app.name, app.days) }
    }

    private func key(_ t: NexusTask) -> some View {
        let n: Int = Days.between(store.today, t.due ?? store.today)
        let when: Text = Text(HomeComing.inDays(n)).font(.nx(.footnote, n <= 2 ? .semibold : .regular)).foregroundColor(n < 0 ? Theme.late : n <= 2 ? Theme.soon : Kit.muted)
        return TaskRow(task: t, compact: true, after: AnyView(when.lineLimit(1).fixedSize()), testId: "home-key")
            .frame(minHeight: space.tap)
    }

    private func application(_ name: String, _ days: Int) -> some View {
        Button { go(.applications) } label: {
            HStack(spacing: 10) {
                Image(systemName: "building.columns").font(.system(size: 13)).foregroundStyle(Kit.muted).frame(width: 18)
                Text(name).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(1)
                Spacer(minLength: 8)
                Text(HomeComing.inDays(days)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            .frame(minHeight: space.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home-key-app")
    }
}

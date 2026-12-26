import EventKit
import SwiftUI
import NexusCore

/// How the Calendar shows time: the laptop's Day, 3 days, Week, Month and a list (its Agenda). The iPhone has no Week (seven
/// columns don't fit a phone's width).
enum CalMode: String, CaseIterable, Identifiable {
    case day, three, week, month, list
    var id: String { rawValue }

    var label: String {
        switch self {
        case .day: return "Day"
        case .three: return "3 days"
        case .week: return "Week"
        case .month: return "Month"
        case .list: return "List"
        }
    }

    /// Every view on both devices; the iPhone's Week is drawn narrow (TimeGridView.narrow).
    static var available: [CalMode] { allCases }
}

/// Something drawn on the calendar: an event from the device's calendars, a task planned at a time, or a deadline.
struct CalThing: Identifiable {
    enum Kind {
        case event(CalEvent)
        case task(NexusTask)
        case deadline(NexusTask)
    }
    let id: String
    let kind: Kind
    let title: String
    /// Minutes from midnight on the day it is drawn on (0 for all-day things).
    let start: Int
    let end: Int
    let allDay: Bool
    let color: Color

    var task: NexusTask? {
        switch kind {
        case .task(let t), .deadline(let t): return t
        case .event: return nil
        }
    }
    /// The day it is drawn on (the id's last part), which a repeat's tick is for.
    var day: String? { id.split(separator: "|").last.map(String.init) }

    var timeText: String {
        switch kind {
        case .event(let e): return e.timeText
        // as an event says it ("4:00 PM – 4:45 PM"): "16:00" beside those read as another kind of time
        case .task: return "\(Self.clock(start)) – \(Self.clock(end))"
        case .deadline: return "Deadline"
        }
    }

    private static func clock(_ minutes: Int) -> String {
        let day = Calendar.current.startOfDay(for: Date())
        let at = Calendar.current.date(bySettingHour: min(23, minutes / 60), minute: minutes % 60, second: 0, of: day) ?? day
        return at.formatted(date: .omitted, time: .shortened)
    }
}

/// The Calendar: the device's calendars (Google, the school's Microsoft 365, iCloud, subscribed links, whatever is added in iOS
/// Settings) with the tasks planned at a time and the deadlines. Tap an event for the system's event sheet (edit, delete), a
/// task for its panel; double-tap an empty time for a new event; drag a task block to plan it at another time.
struct CalendarView: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("calMode") private var modeRaw = Device.isPhone ? CalMode.day.rawValue : CalMode.week.rawValue
    /// The day the view is on; nil follows today.
    @State private var anchor: String?
    @State private var sheet: EventSheet?
    /// Place tasks: a drawer beside the grid on the iPad, a sheet on the iPhone.
    @State private var placing = false
    /// What he is working on over some days: the bars, their drag and editor (Stretches.swift).
    @State private var stretches = StretchBoard()
    /// The time now, in minutes: what is still open today, what is over, and the line across it.
    @State private var clock = PlanTools.nowMinutes

    private var mode: CalMode {
        guard let m = CalMode(rawValue: modeRaw), CalMode.available.contains(m) else { return .day }
        return m
    }
    /// Counted from the app's day, which turns after midnight: until then the small hours are still yesterday's, past its 24:00.
    private var now: Int { store.today == Days.iso(Date()) ? clock : clock + 24 * 60 }
    private var focus: String { anchor ?? store.today }
    private var compact: Bool { sizeClass == .compact }

    /// The days the view shows.
    private var days: [String] {
        switch mode {
        case .day: return [focus]
        case .three: return (0..<3).map { Days.add(focus, $0) }
        case .week:
            let s = Days.weekStart(focus)
            return (0..<7).map { Days.add(s, $0) }
        case .month: return DayLayout.monthGrid(focus)
        case .list: return (0..<21).map { Days.add(focus, $0) }
        }
    }

    var body: some View {
        let shown = days
        let p = store.planning
        // the laptop's study blocks only when the planned tasks aren't drawn themselves (else each would show twice), marked
        let events = cal.events(from: shown.first ?? focus, through: shown.last ?? focus, blocks: !cal.showTasks)
        HStack(spacing: 0) {
            grid(shown, events: events, p: p)
                .safeAreaInset(edge: .bottom, spacing: 0) { if compact { phoneAdd } }
            if placing && !compact {
                Divider()
                // a drawer, not a second navigation stack: its own small header
                VStack(spacing: 0) {
                    HStack {
                        Text("Place tasks").font(.nx(.headline))
                        Spacer()
                        Button { withAnimation(.snappy) { placing = false } } label: { Image(systemName: "xmark") }
                            .accessibilityLabel("Close Place tasks")
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    PlaceTasksList(day: focus)
                }
                .background(Kit.page)
                .frame(width: 320)
                .transition(.move(edge: .trailing))
            }
        }
        .sheet(isPresented: Binding(get: { placing && compact }, set: { if !$0 { placing = false } })) {
            NavigationStack { PlaceTasksList(day: focus, close: { placing = false }) }
                .presentationDetents([.medium, .large])
        }
        .background(Kit.page)
        .navigationTitle("Calendar")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .eventSheet($sheet, store: cal)
        .stretchHost(stretches, from: shown.first ?? focus, to: shown.last ?? focus)
        // a day picked in the one box ("Fri 12 Dec in the Calendar"): the view goes to it, in the mode it was in
        .onAppear { takeDay() }
        .task {
            while !Task.isCancelled {
                clock = PlanTools.nowMinutes
                try? await Task.sleep(for: .seconds(61 - Calendar.current.component(.second, from: Date())))
            }
        }
        .onChange(of: store.calendarDay) { _, _ in takeDay() }
    }

    private var calProblem: CalendarWords.Problem? {
        CalendarWords.problem(canRead: cal.canRead, notAsked: cal.notAsked, calendars: cal.calendars.count, shown: cal.calendars.count - cal.hiddenCount)
    }

    /// Today's timed events, study blocks aside (the laptop's lede counts the same).
    private func todaysTimed() -> Int {
        var n = 0
        for e in cal.events(on: store.today) where !e.allDay { n += 1 }
        return n
    }

    private func takeDay() {
        guard let day = store.calendarDay else { return }
        store.calendarDay = nil
        anchor = day == store.today ? nil : day
    }

    @ViewBuilder
    private func grid(_ shown: [String], events: [CalEvent], p: Planning) -> some View {
        VStack(spacing: 0) {
            head
            // the laptop's head since round 5: one line for today, and what is wrong as a card of its own under it
            let problem: CalendarWords.Problem? = calProblem
            if let line = CalendarWords.lede(todayEvents: todaysTimed(), hidden: cal.hiddenCount, problem: problem) {
                Text(line)
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.top, 2).padding(.bottom, 4)
                    .accessibilityIdentifier("cal-sum")
            }
            if let problem { CalendarAccessCard(problem: problem).padding([.horizontal, .top], 16) }
            // how full each day is, as the Planner says it; with the tasks hidden, or in the list, nothing says it
            let loads: [String: WeekPlan.Day] = cal.showTasks && mode != .list ? PlanNumbers.loads(store, cal, days: shown) : [:]
            switch mode {
            case .day, .three, .week:
                TimeGridView(days: shown, today: store.today, now: now, loads: loads,
                             timed: { timed(on: $0, events: events, p: p) },
                             allDay: { allDay(on: $0, events: events, p: p) },
                             tap: { open($0) }, openDay: { openDay($0) },
                             newEvent: { day, minute in sheet = .new(date(day, minute)) },
                             dropTask: { id, day, minute in plan(id, on: day, at: minute, shown: shown) },
                             stretches: cal.showTasks ? stretches : nil)
            case .month:
                MonthGridView(days: shown, month: DayLayout.monthStart(focus), today: store.today, compact: compact, now: now, loads: loads,
                              things: { allDay(on: $0, events: events, p: p) + timed(on: $0, events: events, p: p).sorted { $0.start < $1.start } },
                              openDay: { openDay($0) },
                              stretches: cal.showTasks ? stretches : nil)
            case .list:
                agenda(shown, events: events, p: p)
            }
        }
        // a swipe on the grid goes earlier or later (not on the drawer, where a task is dragged; not one that moved a bar or began
        // on the row of them, StretchTouch)
        .simultaneousGesture(DragGesture(minimumDistance: 40, coordinateSpace: .global).onEnded { v in
            if StretchTouchView.owns(v.startLocation) { return }
            let dx = v.translation.width, dy = v.translation.height
            if abs(dx) > 90 && abs(dx) > abs(dy) * 2 { withAnimation(.snappy) { step(dx < 0 ? 1 : -1) } }
        })
    }

    // MARK: toolbar

    /// Lanes, Time and Agenda, and Place tasks. The rest of the way round (which days, how many, a new event) is on the page's own
    /// head, as on the Planner: the bar held all of it before, the switch drawn over the buttons beside it.
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        PlanSwitchBar(on: mode == .list ? .agenda : .time)
        ToolbarItem(placement: .topBarLeading) {
            Button { withAnimation(.snappy) { placing.toggle() } } label: {
                if compact {
                    Image(systemName: placing ? "tray.full.fill" : "tray.full")
                } else {
                    Label("Place tasks", systemImage: placing ? "tray.full.fill" : "tray.full").labelStyle(.titleAndIcon)
                }
            }
            .accessibilityLabel("Place tasks")
            .disabled(!store.snapshot.isDataFolder)
        }
    }

    /// The days shown in large, ‹ Today ›, and how many days (the Planner's head).
    private var head: some View {
        HStack(alignment: .center, spacing: compact ? 6 : 10) {
            Text(title).font(.nx(size: compact ? 26 : 30, .bold, display: true)).foregroundStyle(Kit.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityIdentifier("cal-range")
            HStack(spacing: 2) {
                Button { withAnimation(.snappy) { step(-1) } } label: { Image(systemName: "chevron.left").frame(width: 32, height: 36).contentShape(Rectangle()) }
                    .accessibilityLabel("Earlier")
                Button("Today") { withAnimation(.snappy) { anchor = nil } }
                    .font(.nx(.subheadline, .medium)).lineLimit(1).fixedSize()
                    .foregroundStyle(anchor == nil ? Kit.muted : Theme.accent)
                    .disabled(anchor == nil)
                Button { withAnimation(.snappy) { step(1) } } label: { Image(systemName: "chevron.right").frame(width: 32, height: 36).contentShape(Rectangle()) }
                    .accessibilityLabel("Later")
            }
            .buttonStyle(.plain).foregroundStyle(Kit.muted)
            .layoutPriority(1)
            Spacer(minLength: 0)
            Menu {
                Picker("View", selection: $modeRaw) {
                    ForEach(CalMode.available) { m in Text(m.label).tag(m.rawValue) }
                }
                Toggle("Show tasks and deadlines", isOn: Binding(get: { cal.showTasks }, set: { cal.showTasks = $0 }))
                Button { PagePushes.ask(.dayPage(focus)) } label: { Label(focus == store.today ? "Today’s page" : "The page of \(TodayView.dayMonth(focus))", systemImage: "square.and.pencil") }
                    .accessibilityIdentifier("calendar-day-page")
                if cal.showTasks { StretchAddItem(board: stretches, today: store.today) }
            } label: {
                HStack(spacing: 5) {
                    Text(mode.label)
                    Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(Kit.muted)
                }
                .lineLimit(1).fixedSize()
            }
            .buttonStyle(KitButtonStyle(kind: .plain, small: true))
            .layoutPriority(1)
            .accessibilityLabel(mode.label)
            .accessibilityIdentifier("calendar-view")
            if !compact {
                if mode == .day {
                    Button { PagePushes.ask(.dayPage(focus)) } label: { Label("Day’s page", systemImage: "square.and.pencil") }
                        .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                        .accessibilityIdentifier("cal-day-page")
                }
                Button { sheet = .new(newEventStart()) } label: { Label("New event", systemImage: "plus") }
                    .buttonStyle(KitButtonStyle(kind: .primary, small: true))
            }
        }
        .padding(.horizontal, 16).padding(.top, 8)
    }

    /// The iPhone's new event, over the grid's foot where every other tab has its +. (A bottom toolbar held it: the tab bar covers
    /// it, so for weeks it could be neither seen nor tapped.)
    private var phoneAdd: some View {
        Button { sheet = .new(newEventStart()) } label: {
            Image(systemName: "plus")
                .font(.nx(.title2, .semibold))
                .foregroundStyle(Kit.onAccent)
                .frame(width: 56, height: 56)
                .background(Theme.accent, in: Circle())
                .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("New event")
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.trailing, 18).padding(.bottom, 18)
    }

    private var title: String {
        let shown = days
        switch mode {
        case .day: return Days.label(focus)
        case .month: return (Days.date(focus) ?? Date()).formatted(.dateTime.month(.wide).year())
        case .three, .week, .list: return PlannerView.range(shown.first ?? focus, shown.last ?? focus)
        }
    }

    private func step(_ n: Int) {
        let next: String
        switch mode {
        case .day: next = Days.add(focus, n)
        case .three: next = Days.add(focus, 3 * n)
        case .week, .list: next = Days.add(focus, 7 * n)
        case .month: next = DayLayout.addMonths(focus, n)
        }
        anchor = next == store.today ? nil : next
    }

    private func openDay(_ day: String) {
        withAnimation(.snappy) {
            anchor = day == store.today ? nil : day
            modeRaw = CalMode.day.rawValue
        }
    }

    // MARK: what each day shows

    private func timed(on day: String, events: [CalEvent], p: Planning) -> [CalThing] {
        var out: [CalThing] = events.filter { !$0.allDay }.compactMap { e in
            guard let c = DayLayout.clip(start: e.start, end: e.end, day: day) else { return nil }
            return CalThing(id: "e|\(e.id)|\(day)", kind: .event(e), title: e.shownTitle, start: c.start, end: min(24 * 60, max(c.end, c.start + 20)),
                            allDay: false, color: e.color)
        }
        if cal.showTasks {
            for t in p.planned(on: day) {
                guard let m = DayLayout.minutes(t.time(on: day)) else { continue }
                let length = Int(((p.estimate(t) ?? 0.5) * 60).rounded())
                out.append(CalThing(id: "t|\(t.id)|\(day)", kind: .task(t), title: t.text, start: m, end: min(24 * 60, m + max(15, length)),
                                    allDay: false, color: store.color(t)))
            }
        }
        return out
    }

    private func allDay(on day: String, events: [CalEvent], p: Planning) -> [CalThing] {
        var out: [CalThing] = events.filter { $0.allDay && $0.days.contains(day) }.map { e in
            CalThing(id: "e|\(e.id)|\(day)", kind: .event(e), title: e.shownTitle, start: 0, end: 0, allDay: true, color: e.color)
        }
        if cal.showTasks {
            // a task due on a day it is also planned at a time there shows once, as its block with a flag (Dec 20 2026, "no duplicates")
            let blocks = Set(p.planned(on: day).filter { DayLayout.minutes($0.time(on: day)) != nil }.map(\.id))
            for t in p.due(on: day) where !blocks.contains(t.id) {
                out.append(CalThing(id: "d|\(t.id)|\(day)", kind: .deadline(t), title: (t.key ? "★ " : "") + t.text, start: 0, end: 0,
                                    allDay: true, color: day < store.today ? Theme.late : t.key ? Theme.key : Theme.soon))
            }
        }
        return out
    }

    private func open(_ thing: CalThing) {
        switch thing.kind {
        case .event(let e): sheet = e.sheet
        case .task(let t), .deadline(let t): store.open(t)
        }
    }

    private func date(_ day: String, _ minute: Int) -> Date {
        (Days.date(day) ?? Date()).addingTimeInterval(Double(minute * 60))
    }

    /// A new event from the toolbar: the next whole hour today, 9:00 on another day.
    private func newEventStart() -> Date {
        if focus == store.today {
            let now = Date()
            let c = Calendar.current
            let hour = c.date(bySettingHour: c.component(.hour, from: now), minute: 0, second: 0, of: now) ?? now
            return hour.addingTimeInterval(3600)
        }
        return date(focus, 9 * 60)
    }

    /// A task dropped on a time: planned then. It moves from the day it was shown on here, if any (the drag carries only its id).
    private func plan(_ id: String, on day: String, at minute: Int, shown: [String]) -> Bool {
        guard let t = store.task(id), store.canEdit(t) else { return false }
        var plan = t.plan
        if let from = shown.first(where: { d in d != day && plan.contains { $0.day == d } }) {
            plan.removeAll { $0.day == from }
        }
        plan.removeAll { $0.day == day }
        plan.append(PlanEntry(day: day, time: DayLayout.hhmm(minute)))
        plan.sort { $0.day < $1.day }
        withAnimation(.snappy) { store.setPlan(t, plan) }
        return true
    }

    // MARK: the list

    private func agenda(_ shown: [String], events: [CalEvent], p: Planning) -> some View {
        let byDay: [DayThings] = shown.map { d in
            DayThings(day: d, things: allDay(on: d, events: events, p: p) + timed(on: d, events: events, p: p).sorted { $0.start < $1.start })
        }
        let any = byDay.contains { !$0.things.isEmpty }
        return List {
            if !any && (stretches.base.isEmpty || !cal.showTasks) {
                EmptyNote(title: "Nothing in these three weeks", detail: cal.canRead ? nil : "Allow access to your calendars to see events here.", icon: "calendar")
                    .listRowBackground(Color.clear)
            }
            if cal.showTasks && !stretches.base.isEmpty {
                StretchLines(board: stretches, rows: stretches.base, today: store.today)
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            ForEach(byDay) { entry in
                if !entry.things.isEmpty {
                    Section {
                        let open = openTimes(entry)
                        ForEach(entry.things) { th in
                            // today and tomorrow name their open hours where they fall between the rest
                            ForEach(open.filter { $0.before == th.id }) { openLine($0.open, entry.day) }
                            if let t = th.task {
                                HStack(alignment: .top) {
                                    TaskRow(task: t, day: entry.day, compact: true)
                                    if case .deadline = th.kind { Chip(text: "Deadline", icon: "flag", color: th.color) }
                                }
                            } else {
                                Button { self.open(th) } label: { EventLine(thing: th) }.buttonStyle(.plain)
                                    .opacity(isPast(th, entry.day) ? 0.55 : 1)
                            }
                        }
                        ForEach(open.filter { $0.before == nil }) { openLine($0.open, entry.day) }
                    } header: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text((entry.day == store.today ? "Today · " : entry.day == Days.add(store.today, 1) ? "Tomorrow · " : "") + Days.label(entry.day))
                                .font(.nx(.subheadline, .semibold)).textCase(nil)
                                .foregroundStyle(entry.day == store.today ? Theme.accent : .secondary)
                            let at = entry.things.filter { !$0.allDay }
                            if !at.isEmpty {
                                DayRibbon(things: at, now: entry.day == store.today ? now : nil, past: entry.day < store.today, height: 8)
                                    .frame(maxWidth: 360)
                            }
                        }
                        .padding(.bottom, 4)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { cal.reloadCalendars() }
    }
}

extension CalendarView {
    /// An open stretch of the list, before the thing it leads up to (nil: after the last).
    struct OpenAt: Identifiable {
        let open: OpenDay.Open
        let before: String?
        var id: Int { open.end }
    }

    /// The open hours of today and tomorrow, an hour at least.
    fileprivate func openTimes(_ entry: DayThings) -> [OpenAt] {
        guard entry.day == store.today || entry.day == Days.add(store.today, 1) else { return [] }
        let at = entry.things.filter { !$0.allDay }
        return OpenDay.open(at.map(\.seg), least: 60, after: entry.day == store.today ? now : 0).map { o in
            OpenAt(open: o, before: at.first { $0.start > o.start }?.id)
        }
    }

    fileprivate func openLine(_ o: OpenDay.Open, _ day: String) -> some View {
        OpenLine(day: day, open: o) { minute in sheet = .new(date(day, minute)) }
    }

    fileprivate func isPast(_ th: CalThing, _ day: String) -> Bool {
        day < store.today || (day == store.today && !th.allDay && th.end <= now)
    }
}

/// One day of the list and what it shows.
struct DayThings: Identifiable {
    let day: String
    let things: [CalThing]
    var id: String { day }
}

/// An event as a line: its colour, title, time and place. Today, the Planner and the Calendar's list use it.
struct EventLine: View {
    let thing: CalThing
    var small = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(thing.color).frame(width: 4).frame(minHeight: small ? 16 : 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(thing.title).font(small ? .caption : .body).lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: 4) {
                    Text(thing.timeText)
                    if !small, case .event(let e) = thing.kind, let place = e.location { Text("· " + place).lineLimit(1) }
                }
                .font(small ? .caption2 : .caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

extension CalThing {
    /// An event as a calendar thing, for the lines on Today and the Planner.
    init(event e: CalEvent, day: String) {
        let c = DayLayout.clip(start: e.start, end: e.end, day: day)
        self.init(id: "e|\(e.id)|\(day)", kind: .event(e), title: e.shownTitle, start: c?.start ?? 0, end: c?.end ?? 0, allDay: e.allDay, color: e.color)
    }
}

/// A calendar problem as a card under the lede (the laptop's since round 5): no access yet, access refused, no calendar on this
/// device, or every calendar switched off here; its words from NexusCore CalendarWords, and the one button that fixes it.
struct CalendarAccessCard: View {
    @Environment(CalendarStore.self) private var cal
    @Environment(\.openURL) private var openURL
    var problem: CalendarWords.Problem = .notAsked

    var body: some View {
        let card: CalendarWords.Card = CalendarWords.card(problem, device: Device.name)
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "calendar.badge.exclamationmark").font(.nx(.title2)).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 6) {
                Text(card.title).font(.nx(.headline))
                Text(card.detail).font(.nx(.callout)).foregroundStyle(.secondary)
                Button(card.button) { fix() }
                    .mainButton()
                    .controlSize(.small)
                    .accessibilityIdentifier("cal-problem-fix")
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cal-problem-\(problem.rawValue)")
    }

    private func fix() {
        switch problem {
        case .notAsked:
            Task { await cal.requestAccess() }
        case .allHidden:
            cal.hidden = []
        case .noAccess, .noCalendars:
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
    }
}

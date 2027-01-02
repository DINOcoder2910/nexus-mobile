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
        case .list: return "Agenda"
        }
    }

    /// The days stand side by side on the hours.
    var timed: Bool { self == .day || self == .three || self == .week }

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
    /// The day it is drawn on (the id's last part, so nothing may follow it there), which a repeat's tick is for.
    var day: String? { id.split(separator: "|").last.map(String.init) }

    var timeText: String {
        switch kind {
        case .event(let e): return e.timeText
        // as an event says it ("4:00 PM – 4:45 PM"): "16:00" beside those read as another kind of time
        case .task: return "\(Self.clock(start)) – \(Self.clock(end))"
        case .deadline: return "Deadline"
        }
    }

    /// Under its name in the hours: "9am · Room 204", and planned work's length ("10:30am · 1h 30m").
    var shortWhen: String {
        switch kind {
        case .event(let e):
            // what began the day before says when it is over instead of midnight
            let goesOn: Bool = start == 0 && (e.days.first ?? "") < (day ?? "")
            let at: String = goesOn ? "until " + TimeWords.clockAp(end) : TimeWords.clockAp(start)
            return e.location.map { at + " · " + $0 } ?? at
        case .task: return TimeWords.clockAp(start) + " · " + TimeWords.dur(end - start)
        case .deadline: return "Deadline"
        }
    }

    private static func clock(_ minutes: Int) -> String {
        let day = Calendar.current.startOfDay(for: Date())
        let at = Calendar.current.date(bySettingHour: min(23, minutes / 60), minute: minutes % 60, second: 0, of: day) ?? day
        return at.formatted(date: .omitted, time: .shortened)
    }
}

/// The Calendar (since Dec 28 2026 as the laptop's new layout: one bar, then the days down to the foot with hairlines, the month and
/// calendars at the left, Place tasks at the right, the week's open hours in the foot): the device's calendars (Google, the school's Microsoft 365, iCloud, subscribed links, whatever is added in iOS
/// Settings) with the tasks planned at a time and the deadlines. Tap an event for the system's event sheet (edit, delete), a
/// task for its panel; double-tap an empty time for a new event; drag a task block to plan it at another time.
struct CalendarView: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.space) private var space
    @AppStorage("calMode") private var modeRaw = Device.isPhone ? CalMode.day.rawValue : CalMode.week.rawValue
    /// The day the view is on; nil follows today.
    /// opened from another page, so the iPhone's bar has a back arrow too
    @Environment(\.isPresented) private var pushed
    @State private var anchor: String?
    @State private var sheet: EventSheet?
    @State private var pickingZone = false
    /// Place tasks: a column at the right on the iPad, a sheet on the iPhone.
    @State private var placing = false
    /// The left column where there is room for it beside the days (kept), and where it comes over them or is a sheet (not kept).
    @AppStorage("calLeft") private var leftKept = true
    @State private var leftOver = false
    /// The page's width on the iPad (0 until it is known).
    @State private var width: CGFloat = 0
    /// What he is working on over some days: the bars, their drag and editor (Stretches.swift).
    @State private var stretches = StretchBoard()
    /// The time now, in minutes: what is still open today, what is over, and the line across it.
    @State private var clock = PlanTools.nowMinutes

    private var mode: CalMode {
        guard let m = CalMode(rawValue: modeRaw), CalMode.available.contains(m) else { return .day }
        return m
    }
    /// The clock's date. A calendar shows real dates, though the app's day (store.today) is yesterday's until 4 am.
    @State private var date = Days.iso(Date())
    private var focus: String { anchor ?? date }
    private var compact: Bool { sizeClass == .compact }
    /// The iPhone's own page (Dec 30 2026); a narrow window on the iPad keeps the one before it.
    private var phone: Bool { Device.isPhone && compact }
    @Environment(\.verticalSizeClass) private var tall

    /// The days the view shows.
    private var days: [String] {
        switch mode {
        case .day: return [focus]
        case .three: return (0..<3).map { Days.add(focus, $0) }
        case .week: return CalendarDays.week(of: focus, weekends: cal.weekends)
        case .month: return DayLayout.monthGrid(focus)
        case .list: return (0..<21).map { Days.add(focus, $0) }
        }
    }

    var body: some View {
        let shown = days
        let p = store.planning
        // the laptop's study blocks only when the planned tasks aren't drawn themselves (else each would show twice), marked
        let events = cal.events(from: shown.first ?? focus, through: shown.last ?? focus, blocks: !cal.showTasks)
        page(shown, events: events, p: p)
        .background(Kit.page)
        .navigationTitle("Calendar")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .eventSheet($sheet, store: cal)
        .sheet(isPresented: $pickingZone) { SecondZonePick().environment(cal) }
        .stretchHost(stretches, from: shown.first ?? focus, to: shown.last ?? focus)
        // a day picked in the one box ("Fri 12 Dec in the Calendar"): the view goes to it, in the mode it was in
        .onAppear { takeDay() }
        .task {
            while !Task.isCancelled {
                clock = PlanTools.nowMinutes
                date = Days.iso(Date())
                try? await Task.sleep(for: .seconds(61 - Calendar.current.component(.second, from: Date())))
            }
        }
        .onChange(of: store.calendarDay) { _, _ in takeDay() }
    }

    @ViewBuilder
    private func page(_ shown: [String], events: [CalEvent], p: Planning) -> some View {
        // how full each day is, as the Planner says it; with the tasks hidden, or in the list, nothing says it
        let loads: [String: WeekPlan.Day] = cal.showTasks && (mode != .list || phone) ? PlanNumbers.loads(store, cal, days: counted(shown)) : [:]
        if phone {
            phonePage(shown, events: events, p: p, loads: loads)
        } else if compact {
            VStack(spacing: 0) {
                phoneHead
                grid(shown, events: events, p: p, loads: loads)
                    .safeAreaInset(edge: .bottom, spacing: 0) { phoneAdd }
                foot(shown, loads)
            }
            .sheet(isPresented: $placing) {
                NavigationStack { PlaceTasksList(day: focus, close: { placing = false }) }
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $leftOver) { leftSheet(shown) }
        } else {
            VStack(spacing: 0) {
                bar
                PlanColumns(left: leftOpen, side: placing, width: $width) {
                    grid(shown, events: events, p: p, loads: loads)
                } leftColumn: {
                    left(shown)
                } sideColumn: {
                    VStack(spacing: 0) {
                        PlanColumnHead(title: "Place tasks", hint: "drag one onto a time", closeName: "Close Place tasks", closeId: "place-close") {
                            withAnimation(.snappy) { placing = false }
                        }
                        PlaceTasksList(day: focus)
                    }
                }
                foot(shown, loads)
            }
        }
    }

    // MARK: the iPhone's page

    /// The strip's week; none where the grid names the week's days itself, or the iPhone is on its side.
    private var stripWeek: [String]? {
        switch mode {
        case .day, .three, .list: return tall == .compact ? nil : CalendarDays.week(of: focus, weekends: true)
        case .week, .month: return nil
        }
    }

    /// The days whose load is counted: those shown, and the strip's (in the list only the strip says it).
    private func counted(_ shown: [String]) -> [String] {
        guard phone, let week = stripWeek else { return shown }
        return mode == .list ? week : PhonePage.reach(shown, week)
    }

    private func phonePage(_ shown: [String], events: [CalEvent], p: Planning, loads: [String: WeekPlan.Day]) -> some View {
        VStack(spacing: 0) {
            PhoneSwitch(items: CalMode.available.map { .init(value: $0, title: $0.label, id: "cal-mode-\($0.rawValue)") },
                        selection: Binding(get: { mode }, set: { modeRaw = $0.rawValue }), id: "calendar-view")
            if let week = stripWeek {
                PhoneWeekStrip(week: week, today: date, picked: Set(mode == .three ? shown : [focus]), loads: loads,
                               ruled: !mode.timed, pick: { look(at: $0) }, turn: { look(at: Days.add(focus, 7 * $0)) })
            }
            if mode == .month {
                // (it has no scroll of its own: its last week ends over the +)
                grid(shown, events: events, p: p, loads: loads).padding(.bottom, PhonePlus.room - 10)
            } else {
                grid(shown, events: events, p: p, loads: loads)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottomTrailing) {
            FootPlace(low: false) { PhonePlus(label: "New event", id: "cal-new-event") { sheet = .new(newEventStart()) } }
                .padding(.trailing, 18).modifier(AboveUndoBar(rest: 18, lifted: 84))
        }
        .phoneHead(title, id: "cal-left", wordsId: "cal-range", hint: "Month and calendars", taken: trayInBar ? 166 : anchor == nil ? 112 : 178,
                   step: { n in withAnimation(.snappy) { step(n) } }, press: { leftOver = true })
        // the + on the low line, once the tab bar has gone, is drawn over the tabs (App.swift, lowFoot)
        .onChange(of: PhoneFootState.shared.newEvents) { _, _ in sheet = .new(newEventStart()) }
        .sheet(isPresented: $placing) {
            NavigationStack { PlaceTasksList(day: focus, close: { placing = false }) }
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $leftOver) { leftSheet(shown, words: footWords(shown, loads)) }
    }

    /// Place tasks has a button of its own on the iPhone: nothing else asks for the room ("31 Dec – 20 Jan" does)
    private var trayInBar: Bool { anchor == nil && !pushed && title.count <= 13 }

    private func look(at day: String) { anchor = day == date ? nil : day }

    @ToolbarContentBuilder
    private var phoneTools: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if anchor != nil {
                Button("Today") { withAnimation(.snappy) { anchor = nil } }.font(.nx(.subheadline, .medium))
            }
            Button { PlanSwitch.planner() } label: { Image(systemName: "rectangle.split.3x1") }
                .accessibilityLabel("Planner")
                .accessibilityIdentifier("calendar-planner")
            // (beside Today, a back arrow or a long name it is in ⋯: with one more iOS puts ⋯ itself inside a second ⋯)
            if trayInBar {
                Button { placing.toggle() } label: { Image(systemName: placing ? "tray.full.fill" : "tray.full") }
                    .accessibilityLabel("Place tasks")
                    .disabled(!store.snapshot.isDataFolder)
            }
            Menu {
                if !trayInBar {
                    Button { placing.toggle() } label: { Label("Place tasks", systemImage: "tray.full") }
                        .disabled(!store.snapshot.isDataFolder)
                }
                shows
            } label: { Image(systemName: "ellipsis") }
                .accessibilityLabel("More")
                .accessibilityIdentifier("cal-more")
        }
    }

    // MARK: the left column

    private var roomy: Bool { width >= PlanColumnsPlan.roomy }
    private var leftOpen: Bool { roomy ? leftKept : leftOver }

    private func foldLeft() {
        withAnimation(.snappy) { if roomy { leftKept.toggle() } else { leftOver.toggle() } }
    }

    private func left(_ shown: [String]) -> some View {
        CalendarLeft(today: date, focus: focus, shown: mode.timed ? shown : [], mode: mode) { goTo($0) }
    }

    /// The iPhone's: the same column as a sheet, with what the page's foot says elsewhere (`words`) at its top.
    private func leftSheet(_ shown: [String], words: Text? = nil) -> some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let words {
                    words.font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18).padding(.vertical, 8)
                        .accessibilityIdentifier("cal-sum")
                }
                left(shown)
            }
                .background(Kit.page)
                .navigationTitle("Month and calendars")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { leftOver = false } } }
        }
        .presentationDetents([.large])
    }

    /// A day pressed in the small month: the view goes to it, the Month to the day itself; a column over the days gives way.
    private func goTo(_ day: String) {
        withAnimation(.snappy) {
            anchor = day == date ? nil : day
            if mode == .month { modeRaw = CalMode.day.rawValue }
            leftOver = false
        }
    }

    // MARK: the foot

    /// The room left in the week shown, else today in one line; nothing while a card says what is wrong.
    @ViewBuilder
    private func foot(_ shown: [String], _ loads: [String: WeekPlan.Day]) -> some View {
        if let words = footWords(shown, loads) {
            PlanFoot { words.lineLimit(1).minimumScaleFactor(0.8).accessibilityIdentifier("cal-sum") }
        }
    }

    private func footWords(_ shown: [String], _ loads: [String: WeekPlan.Day]) -> Text? {
        if mode == .week, calProblem == nil, let room = CalendarDays.room(shown.compactMap { loads[$0] }) {
            let w = room.words(today: store.today)
            return Text(w.lead) + Text(w.much).fontWeight(.semibold).foregroundColor(Kit.ink) + Text(w.rest)
        }
        return CalendarWords.lede(todayEvents: todaysTimed(), hidden: cal.hiddenCount, problem: calProblem).map { Text($0) }
    }

    private var calProblem: CalendarWords.Problem? {
        CalendarWords.problem(canRead: cal.canRead, notAsked: cal.notAsked, calendars: cal.calendars.count, shown: cal.calendars.count - cal.hiddenCount)
    }

    /// Today's timed events, study blocks aside (the laptop's lede counts the same).
    private func todaysTimed() -> Int {
        var n = 0
        for e in cal.events(on: date) where !e.allDay { n += 1 }
        return n
    }

    private func takeDay() {
        guard let day = store.calendarDay else { return }
        store.calendarDay = nil
        anchor = day == date ? nil : day
    }

    private func grid(_ shown: [String], events: [CalEvent], p: Planning, loads: [String: WeekPlan.Day]) -> some View {
        VStack(spacing: 0) {
            if let problem = calProblem {
                CalendarAccessCard(problem: problem).padding(.horizontal, space.colPad).padding(.vertical, space.partGap / 2)
            }
            switch mode {
            case .day, .three, .week:
                TimeGridView(days: shown, today: date, now: clock, loads: loads,
                             timed: { timed(on: $0, events: events, p: p) },
                             allDay: { allDay(on: $0, events: events, p: p) },
                             tap: { open($0) }, openDay: { openDay($0) },
                             newEvent: { day, minute in sheet = .new(moment(day, minute)) },
                             dropTask: { id, day, minute in plan(id, on: day, at: minute, shown: shown) },
                             show: { sheet = $0 },
                             lit: cal.showOpen,
                             stretches: cal.showTasks ? stretches : nil,
                             phone: phone,
                             other: SecondHours(zone: cal.otherZone, day: shown.first ?? focus))
            case .month:
                MonthGridView(days: shown, month: DayLayout.monthStart(focus), today: date, compact: compact, now: clock, loads: loads,
                              things: { allDay(on: $0, events: events, p: p) + timed(on: $0, events: events, p: p).sorted { $0.start < $1.start } },
                              openDay: { openDay($0) },
                              show: { sheet = $0 },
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

    /// Lanes, Time and Agenda, and on the iPhone Place tasks. The rest of the way round (which days, how many, a new event) is on the
    /// page's own bar, as on the Planner.
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if phone { phoneTools } else { PlanSwitchBar(on: mode == .list ? .agenda : .time) }
        if compact && !phone {
            ToolbarItem(placement: .topBarLeading) {
                Button { placing.toggle() } label: { Image(systemName: placing ? "tray.full.fill" : "tray.full") }
                    .accessibilityLabel("Place tasks")
                    .disabled(!store.snapshot.isDataFolder)
            }
        }
    }

    // MARK: the bar

    /// What the bar has room for, the widest that fits.
    private struct Fit {
        /// "Week 52" beside the dates
        var week = false
        /// the five views side by side (else a menu)
        var views = false
        /// Place tasks and New event with their words
        var words = false
    }

    private var bar: some View {
        PlanBar {
            ViewThatFits(in: .horizontal) {
                barRow(Fit(week: true, views: true, words: true))
                barRow(Fit(views: true, words: true))
                barRow(Fit(views: true))
                barRow(Fit(week: true, words: true))
                barRow(Fit(words: true))
                barRow(Fit())
            }
        }
    }

    private func barRow(_ fit: Fit) -> some View {
        HStack(spacing: 8) {
            leftButton
            range(20)
            if fit.week, mode.timed {
                Text("Week \(CalendarDays.weekNumber(days.first ?? focus))")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).fixedSize()
                    .accessibilityIdentifier("cal-week-number")
            }
            stepper
            Spacer(minLength: 8)
            if fit.views { viewSwitch } else { viewMenu }
            placeButton(fit.words)
            newButton(fit.words)
            moreMenu
        }
    }

    private func range(_ size: CGFloat) -> some View {
        Text(title).font(.nx(size: size, .semibold, display: true)).foregroundStyle(Kit.ink)
            .lineLimit(1).minimumScaleFactor(0.7)
            .accessibilityIdentifier("cal-range")
    }

    private var leftButton: some View {
        let open: Bool = compact ? leftOver : leftOpen
        return Button { if compact { leftOver = true } else { foldLeft() } } label: {
            Image(systemName: "sidebar.left").font(.system(size: 15)).foregroundStyle(open ? Kit.ink : Kit.muted)
                .frame(width: space.tap, height: space.tap)
                .background(open && !compact ? Kit.hover : Color.clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Month and calendars")
        .accessibilityValue(open ? "Shown" : "Hidden")
        .accessibilityIdentifier("cal-left")
    }

    /// ‹ Today ›
    private var stepper: some View {
        HStack(spacing: 0) {
            stepButton("chevron.left", "Earlier", -1)
            Button { withAnimation(.snappy) { anchor = nil } } label: {
                Text("Today").font(.nx(.subheadline, .medium)).lineLimit(1).fixedSize()
                    .foregroundStyle(anchor == nil ? Kit.muted : Theme.accent)
                    .frame(minWidth: space.tap, minHeight: space.tap).contentShape(Rectangle())
            }
            .disabled(anchor == nil)
            stepButton("chevron.right", "Later", 1)
        }
        .buttonStyle(.plain)
        .layoutPriority(1)
    }

    private func stepButton(_ icon: String, _ words: String, _ n: Int) -> some View {
        Button { withAnimation(.snappy) { step(n) } } label: {
            Image(systemName: icon).font(.system(size: 14, weight: .medium)).foregroundStyle(Kit.muted)
                .frame(width: space.tap, height: space.tap).contentShape(Rectangle())
        }
        .accessibilityLabel(words)
    }

    private var viewSwitch: some View {
        KitSwitch(items: CalMode.available.map { ($0, $0.label) }, selection: Binding(get: { mode }, set: { modeRaw = $0.rawValue }))
            .fixedSize()
            .accessibilityElement(children: .contain)
            .accessibilityLabel(mode.label)
            .accessibilityIdentifier("calendar-view")
    }

    private var viewMenu: some View {
        Menu {
            Picker("View", selection: $modeRaw) {
                ForEach(CalMode.available) { m in Text(m.label).tag(m.rawValue) }
            }
            // (the iPad has these in its three dots)
            if compact { shows }
        } label: {
            HStack(spacing: 5) {
                Text(mode.label)
                Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(Kit.muted)
            }
            .lineLimit(1).fixedSize()
            .frame(minHeight: space.tap)
        }
        .buttonStyle(KitButtonStyle(kind: .plain, small: true))
        .layoutPriority(1)
        .accessibilityLabel(mode.label)
        .accessibilityIdentifier("calendar-view")
    }

    @ViewBuilder
    private var shows: some View {
        Toggle("Work and deadlines", isOn: Binding(get: { cal.showTasks }, set: { cal.showTasks = $0 }))
        if mode.timed { Toggle("Open time", isOn: Binding(get: { cal.showOpen }, set: { cal.showOpen = $0 })) }
        if mode == .week { Toggle("Weekends", isOn: Binding(get: { cal.weekends }, set: { cal.weekends = $0 })) }
        Button { pickingZone = true } label: {
            Text("Second time zone")
            Text(cal.otherZone.map { Zones.placeName($0) } ?? "None")
            Image(systemName: "globe")
        }
        .accessibilityIdentifier("cal-second-zone")
        if cal.showTasks { StretchAddItem(board: stretches, today: date) }
        Button { PagePushes.ask(.dayPage(focus)) } label: { Label(focus == store.today ? "Today’s page" : "The page of \(TodayView.dayMonth(focus))", systemImage: "square.and.pencil") }
            .accessibilityIdentifier("calendar-day-page")
    }

    private var moreMenu: some View {
        Menu { shows } label: {
            Image(systemName: "ellipsis").font(.system(size: 15, weight: .medium)).foregroundStyle(Kit.muted)
                .frame(width: space.tap, height: space.tap).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("More")
        .accessibilityIdentifier("cal-more")
    }

    private func placeButton(_ words: Bool) -> some View {
        Button { withAnimation(.snappy) { placing.toggle() } } label: {
            HStack(spacing: 6) {
                Image(systemName: placing ? "tray.full.fill" : "tray.full")
                if words { Text("Place tasks") }
            }
            .lineLimit(1).fixedSize()
        }
        .buttonStyle(KitButtonStyle(kind: placing ? .tone : .plain, small: true))
        .accessibilityLabel("Place tasks")
        .disabled(!store.snapshot.isDataFolder)
    }

    private func newButton(_ words: Bool) -> some View {
        Button { sheet = .new(newEventStart()) } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus")
                if words { Text("New event") }
            }
            .lineLimit(1).fixedSize()
        }
        .buttonStyle(KitButtonStyle(kind: .primary, small: true))
        .accessibilityLabel("New event")
    }

    /// A narrow window's on the iPad: the month and calendars, the dates, ‹ Today › and the view.
    private var phoneHead: some View {
        HStack(spacing: 0) {
            leftButton
            range(19)
            Spacer(minLength: 2)
            stepper
            viewMenu
        }
        .padding(.leading, 4).padding(.trailing, 4)
        .frame(minHeight: space.row)
        .overlay(alignment: .bottom) { PlanLine() }
    }

    /// A narrow window's new event, over the grid's foot. (A bottom toolbar held it: the tab bar covers it, so for weeks it could be
    /// neither seen nor tapped.)
    private var phoneAdd: some View {
        PhonePlus(label: "New event", id: "cal-new-event") { sheet = .new(newEventStart()) }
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
        anchor = next == date ? nil : next
    }

    private func openDay(_ day: String) {
        withAnimation(.snappy) {
            anchor = day == date ? nil : day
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
            for (t, m) in p.timed(onDate: day) {
                let length = Int(((p.estimate(t) ?? 0.5) * 60).rounded())
                out.append(CalThing(id: "t|\(t.id)|\(m)|\(day)", kind: .task(t), title: t.text, start: m, end: min(24 * 60, m + max(15, length)),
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
            let blocks = Set(p.timed(onDate: day).map(\.task.id))
            for t in p.due(on: day) where !blocks.contains(t.id) {
                out.append(CalThing(id: "d|\(t.id)|\(day)", kind: .deadline(t), title: (t.key ? "★ " : "") + t.text, start: 0, end: 0,
                                    allDay: true, color: day < date ? Theme.late : t.key ? Theme.key : Theme.soon))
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

    private func moment(_ day: String, _ minute: Int) -> Date {
        (Days.date(day) ?? Date()).addingTimeInterval(Double(minute * 60))
    }

    /// A new event from the toolbar: the next whole hour today, 9:00 on another day.
    private func newEventStart() -> Date {
        if focus == date {
            let now = Date()
            let c = Calendar.current
            let hour = c.date(bySettingHour: c.component(.hour, from: now), minute: 0, second: 0, of: now) ?? now
            return hour.addingTimeInterval(3600)
        }
        return moment(focus, 9 * 60)
    }

    /// A task dropped on a time: planned then (before 4 am: the night of the day before). It moves from the day it was shown on
    /// here, if any (the drag carries only its id).
    private func plan(_ id: String, on day: String, at minute: Int, shown: [String]) -> Bool {
        guard let t = store.task(id), store.canEdit(t) else { return false }
        var plan = t.plan
        let on = store.planning.planDay(date: day, minute: minute)
        // the days shown here, by the date each entry is drawn on
        if let from = plan.first(where: { $0.day != on && shown.contains(store.planning.date(of: $0)) }) {
            plan.removeAll { $0.day == from.day }
        }
        plan.removeAll { $0.day == on }
        plan.append(PlanEntry(day: on, time: DayLayout.hhmm(minute)))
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
            if cal.showTasks && !stretches.base.isEmpty && phone {
                PhoneFold("Working on", page: "calendar", id: "working", count: "\(stretches.base.filter { !$0.done }.count)", startsOpen: false) {
                    StretchLines(board: stretches, rows: stretches.base, today: date, bare: true)
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 18, bottom: 0, trailing: 18)).listRowBackground(Color.clear).listRowSeparator(.hidden)
            } else if cal.showTasks && !stretches.base.isEmpty {
                StretchLines(board: stretches, rows: stretches.base, today: date)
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
                                    TaskRow(task: t, day: th.allDay ? entry.day : p.planDay(date: entry.day, minute: th.start), compact: true)
                                    if case .deadline = th.kind { Chip(text: "Deadline", icon: "flag", color: th.color) }
                                }
                            } else {
                                Button { self.open(th) } label: { EventLine(thing: th) }.buttonStyle(.plain)
                                    .calendarMenu(th) { sheet = $0 }
                                    .opacity(isPast(th, entry.day) ? 0.55 : 1)
                            }
                        }
                        ForEach(open.filter { $0.before == nil }) { openLine($0.open, entry.day) }
                    } header: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text((entry.day == date ? "Today · " : entry.day == Days.add(date, 1) ? "Tomorrow · " : "") + Days.label(entry.day))
                                .font(.nx(.subheadline, .semibold)).textCase(nil)
                                .foregroundStyle(entry.day == date ? Theme.accent : .secondary)
                            let at = entry.things.filter { !$0.allDay }
                            if !at.isEmpty {
                                DayRibbon(things: at, now: entry.day == date ? clock : nil, past: entry.day < date, height: 8)
                                    .frame(maxWidth: 360)
                            }
                        }
                        .padding(.bottom, 4)
                    }
                    // (a plain list's rows are the system's black or white, not the page)
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(Kit.line)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .modifier(PhoneRunsUnder(on: phone))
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
        guard entry.day == date || entry.day == Days.add(date, 1) else { return [] }
        let at = entry.things.filter { !$0.allDay }
        return OpenDay.open(at.map(\.seg), least: 60, after: entry.day == date ? clock : 0).map { o in
            OpenAt(open: o, before: at.first { $0.start > o.start }?.id)
        }
    }

    fileprivate func openLine(_ o: OpenDay.Open, _ day: String) -> some View {
        OpenLine(day: day, open: o) { minute in sheet = .new(moment(day, minute)) }
    }

    fileprivate func isPast(_ th: CalThing, _ day: String) -> Bool {
        day < date || (day == date && !th.allDay && th.end <= clock)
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

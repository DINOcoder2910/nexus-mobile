import SwiftUI
import NexusCore

/// The Planner, as the new laptop app has it (nexus `desktop/src/screens/Planner.tsx`; its new layout Dec 28 2026): 2 days, 3 days, a
/// Week or a Month (five weeks), rolling from today; ‹ › step a whole view (the Month a week); All is every open task (PlannerAll.swift).
/// On the iPad the days fill the page: one bar, each day's head (its load bar on one scale, NexusCore DayShape, and what is fixed on it),
/// which stays while a lane per subject scrolls under it, what he is working on in its subject's lane, a repeat as one line of ticks, and
/// the sum with Even out at the foot. The task bank is a column at the right (Calendar/PlanColumns.swift): open by itself on a wide page,
/// closed on a narrower one, where it comes over the days. Drag a card to another day, a bank card onto a day to plan it, a card back to
/// the bank to take its day off. Show (a button; its row stays while something is hidden) hides planned work, deadlines, events, what he
/// is working on, a subject or a calendar (each device keeps its own, as the laptop does). The week's goals are WeekGoalsRow.swift. The
/// sums are NexusCore WeekPlan's and the Show row NexusCore PlannerShow, the same as the laptop's. In a narrow window on the iPad the days
/// stack under a strip of them (tap a day to go to it) with the bank under them, and the Month is a small grid: tap a day for its cards.
/// The iPhone's page (Dec 30 2026, `phonePage`, PlannerPhone.swift) is made of the shared parts (Kit/PhonePage.swift): the week's name in
/// the bar, the week as a strip, one quiet line, and each day a section that folds.
struct PlannerView: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var eventSheet: EventSheet?
    @Environment(\.space) private var space
    /// The bank, on the iPhone and on a page wide enough for it beside a whole week (PlanColumnsPlan.roomy).
    @AppStorage("plannerBankOpen") private var bankRoomy = !Device.isPhone
    /// The bank on a narrower page, where it takes the days' room or comes over them: he opens it when he needs it.
    @AppStorage("plannerBankNarrow") private var bankNarrow = false
    /// The iPad page's width (0 until it is known).
    @State private var width: CGFloat = 0
    @AppStorage("plannerBankFilter") private var filter = Filter.all.rawValue
    @AppStorage("plannerBankGroup") private var group = BankGroup.soonest.rawValue
    /// How many days: 2, 3, 7 or 35 (the Month); 0 is All, every open task under a week of days (PlannerAll.swift).
    @AppStorage("plannerSpan") private var span = 7
    /// What the Show row hides (PlannerShow.text).
    @AppStorage("plannerShow") private var showText = ""
    /// The Show row is open (it also stands while something is hidden).
    @State private var showing = false
    /// The week's goals; with none they take no line until "Set goals" is pressed (the work starts high).
    @State private var goals: [WeekGoals.Goal] = []
    @State private var goalsOpen = false
    /// The bands opened past their five lines: a day's (the iPhone), or "all" (side by side they open together).
    @State private var bandsOpen: Set<String> = []
    /// The first day shown; nil starts at today.
    @State private var start: String?
    @State private var find = ""
    /// How many of the bank's tasks are drawn: more as the page is scrolled down to them.
    @State private var bankShown = PlannerView.bankStep
    static let bankStep = 24
    /// The day a drag is over ("bank" for the bank).
    @State private var hot: String?
    /// The Month on the iPhone: the day whose cards show under the grid.
    @State private var picked: String?
    /// the Planner's tools (PlanTools.swift): Find time and the Weekly review
    @State private var finding = false
    @State private var reviewing = false
    /// what he is working on over some days: the bars, their drag and editor (Sources/Calendar/Stretches.swift)
    @State private var stretches = StretchBoard()

    // the iPhone's page
    @Environment(\.verticalSizeClass) private var tall
    @AppStorage("calMode") private var calMode = Device.isPhone ? CalMode.day.rawValue : CalMode.week.rawValue
    /// The days he opened or shut himself (NexusCore DayFolds).
    @AppStorage(PhonePage.foldKey("planner", "days")) private var dayFolds = ""
    /// The line of goals and what he works on is open.
    @AppStorage(PhonePage.foldKey("planner", "week")) private var weekOpen = false
    /// The days open by themselves, as the page came up: a tick or a drop doesn't open or shut a day under his finger.
    @State private var opensItself: Set<String> = []
    /// The quiet lines open in the days ("events 2026-12-30"), while the page stands.
    @State private var linesOpen: Set<String> = []
    /// The day of the strip he pressed last.
    @State private var looked: String?
    @State private var jumping = false

    enum Filter: String, CaseIterable { case all = "All", soon = "Due soon", key = "Key dates", slipped = "Slipped", noDate = "No date" }
    enum BankGroup: String, CaseIterable { case soonest = "Soonest", workstream = "Workstream", deadline = "Deadline" }
    static let spans: [(Int, String)] = [(2, "2 days"), (3, "3 days"), (7, "Week"), (35, "Month"), (0, "All")]

    private var stacked: Bool { sizeClass == .compact }
    private var phone: Bool { Device.isPhone && stacked }
    private var all: Bool { span == 0 }
    private var days: Int { !all && Self.spans.contains { $0.0 == span } ? span : 7 }
    private var show: PlannerShow { PlannerShow(text: showText) }
    private var roomy: Bool { stacked || width >= PlanColumnsPlan.roomy }
    private var bankOpen: Bool { !all && (roomy ? bankRoomy : bankNarrow) }
    private func toggleBank() {
        withAnimation(Kit.spring) { if roomy { bankRoomy.toggle() } else { bankNarrow.toggle() } }
    }

    var body: some View {
        let first = start ?? store.today
        let evs = PlanNumbers.events(cal, from: first, through: Days.add(first, days - 1))
        let w = PlanNumbers.week(store, start: first, days: days, events: evs)
        let shown = show.apply(w)
        let monday: String? = all ? nil : WeekGoals.monday(of: w.days.map(\.date))
        Group {
            if phone { phonePage(w, shown, evs, monday) } else if stacked { narrowPage(w, shown, evs, monday) } else { padPage(w, shown, evs, monday) }
        }
        .background(Kit.page)
        .task(id: "\(monday ?? "")|\(store.snapshot.loadedAt.timeIntervalSince1970)") { goals = monday.map { WeekGoalsRow.read(store, $0) } ?? [] }
        .navigationTitle("Planner")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if stacked && !phone { ToolbarItem(placement: .topBarTrailing) { toolsMenu } }
            // (the iPhone has it in its view menu)
            if !phone { PlanSwitchBar(on: .lanes) }
        }
        .sheet(isPresented: $finding) { FindTimeSheet { day in start = day } }
        .sheet(isPresented: $reviewing) { WeeklyReviewSheet() }
        .stretchHost(stretches, from: first, to: Days.add(first, days - 1))
        .eventSheet($eventSheet, store: cal)
    }

    // MARK: the page

    /// The bar, the days with the bank beside them, and the foot.
    private func padPage(_ w: WeekPlan.Week, _ shown: WeekPlan.Week, _ evs: [String: [CalEvent]], _ monday: String?) -> some View {
        VStack(spacing: 0) {
            bar(w)
            PlanColumns(left: false, side: bankOpen, width: $width) {
                VStack(spacing: 0) {
                    if let monday, !goals.isEmpty || goalsOpen {
                        WeekGoalsRow(monday: monday, stacked: false, goals: $goals, open: $goalsOpen)
                            .padding(.horizontal, space.colPad).padding(.vertical, 4)
                        PlanLine()
                    }
                    if !all && (showing || show.any) {
                        showRow(w, evs).padding(.horizontal, space.colPad).padding(.vertical, 6)
                        PlanLine()
                    }
                    padDays(w, shown, evs)
                }
            } leftColumn: { EmptyView() } sideColumn: { bankColumn(w) }
            if !all {
                PlanFoot {
                    sum(shown)
                    EvenOutButton(days: shown.overDays.map(\.date))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("planner")
    }

    @ViewBuilder
    private func padDays(_ w: WeekPlan.Week, _ shown: WeekPlan.Week, _ evs: [String: [CalEvent]]) -> some View {
        if all {
            ScrollView {
                PlannerAll(week: w, hot: $hot)
                    .padding(.horizontal, space.colPad).padding(.top, 12).padding(.bottom, 80)
            }
            .coordinateSpace(.named(PageOfHeads.space))
            .refreshable { store.reload() }
        } else if days == 35 {
            GeometryReader { g in
                VStack(spacing: 0) {
                    monthNames(shown, col: g.size.width / 7)
                    PlanLine()
                    ScrollView { month(shown, evs, width: g.size.width) }.refreshable { store.reload() }
                }
            }
        } else {
            grid(shown, evs)
        }
    }

    /// A narrow window's on the iPad: the head, the days under each other edge to edge, then the bank.
    private func narrowPage(_ w: WeekPlan.Week, _ shown: WeekPlan.Week, _ evs: [String: [CalEvent]], _ monday: String?) -> some View {
        GeometryReader { geo in
            ScrollViewReader { page in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 10) {
                        header(shown)
                        if let monday, !goals.isEmpty || goalsOpen { WeekGoalsRow(monday: monday, stacked: true, goals: $goals, open: $goalsOpen) }
                        if all { PlannerAll(week: w, hot: $hot) } else if showing || show.any { showRow(w, evs) }
                    }
                    .padding(.horizontal, space.colPad)
                    if all {
                        // every task is in the list already: no days and no bank under it
                        EmptyView()
                    } else if days == 35 {
                        month(shown, evs, width: geo.size.width - 2 * space.colPad)
                    } else {
                        stackedDays(shown, evs) { day in
                            withAnimation(Kit.spring) { page.scrollTo(Self.dayId(day), anchor: .top) }
                        }
                    }
                    if bankOpen { narrowBank(w) }
                }
                .padding(.top, 6).padding(.bottom, 80)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("planner")
            }
            .coordinateSpace(.named(PageOfHeads.space))
            .refreshable { store.reload() }
            }
        }
    }

    // MARK: the iPhone's page

    private static let side: CGFloat = 18

    /// The week's name in the bar, the week as a strip that stays, one quiet line, then the days, each folding, and the bank.
    private func phonePage(_ w: WeekPlan.Week, _ shown: WeekPlan.Week, _ evs: [String: [CalEvent]], _ monday: String?) -> some View {
        let dates: [String] = shown.days.map(\.date)
        let first: String = dates.first ?? w.today, last: String = dates.last ?? w.today
        let itself: String = "\(first)|\(days)|\(w.today)|\(store.snapshot.isDataFolder)"
        return GeometryReader { geo in
            ScrollViewReader { page in
                VStack(spacing: 0) {
                    // (All needs its days to drop on even with the iPhone on its side)
                    if days <= 7 && (all || tall != .compact) { phoneStrip(shown, first) { look(at: $0, dates, page) } }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            Color.clear.frame(height: 0).id("plan-top")
                            if all {
                                PlannerAll(week: w, hot: $hot, phone: true, acts: start == nil ? nil : AnyView(todayPress))
                            } else {
                                phoneNote(shown)
                                if showing || show.any { showRow(w, evs).padding(.horizontal, Self.side).padding(.vertical, 6) }
                                phoneWeek(dates, monday, w.today)
                                if days == 35 {
                                    month(shown, evs, width: geo.size.width - 2 * space.colPad).padding(.top, 8)
                                } else {
                                    ForEach(shown.days, id: \.date) { d in phoneDay(d, shown, evs).id(Self.dayId(d.date)) }
                                        .padding(.top, 4)
                                }
                                phoneBank(w).id("plan-bank")
                            }
                        }
                        .padding(.bottom, PhonePlus.room)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("planner")
                    }
                    .coordinateSpace(.named(PageOfHeads.space))
                    .refreshable { store.reload() }
                }
                .toolbar { phoneTools(w, page) }
                .onChange(of: showing) { _, on in if on { withAnimation(.snappy) { page.scrollTo("plan-top", anchor: .top) } } }
                .onChange(of: goalsOpen) { _, on in if on { withAnimation(.snappy) { page.scrollTo("plan-top", anchor: .top) } } }
            }
        }
        .phoneHead(all ? "All tasks" : days == 7 && start == nil ? "This week" : Self.range(first, last), id: "plan-jump", wordsId: "week-range",
                   hint: "Go to another week", taken: 156, step: { n in withAnimation(.snappy) { step(n) } }, press: { jumping = true })
        .sheet(isPresented: $jumping) {
            PlannerJump(today: w.today, days: dates, week: days == 7) { n in step(n) } go: { day in
                start = day == w.today ? nil : day
                picked = days == 35 ? day : nil
                looked = nil
                if let day, days < 35 { fold(day, open: true) }
            }
        }
        .onChange(of: itself, initial: true) {
            opensItself = DayFolds.byThemselves(w.days.map { d in (day: d.date, something: d.planned.contains { !$0.isRepeat } || !d.loneDeadlines.isEmpty) }, today: w.today)
        }
    }

    @ToolbarContentBuilder
    private func phoneTools(_ w: WeekPlan.Week, _ page: ScrollViewProxy) -> some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu {
                Picker("Days", selection: Binding(get: { all ? 0 : days }, set: { n in span = n; picked = nil; looked = nil })) {
                    ForEach(Self.spans, id: \.0) { s in Label(s.1, systemImage: Self.icon(s.0)).tag(s.0) }
                }
                Divider()
                Button { PlanSwitch.calendar(list: false, mode: $calMode) } label: { Label("Calendar", systemImage: "calendar.day.timeline.left") }
                    .accessibilityIdentifier("planner-calendar")
                Button { PlanSwitch.calendar(list: true, mode: $calMode) } label: { Label("Agenda", systemImage: "list.bullet") }
                    .accessibilityIdentifier("planner-agenda")
            } label: { Image(systemName: Self.icon(all ? 0 : days)) }
                .accessibilityLabel("View")
                .accessibilityValue(Self.spans.first { $0.0 == (all ? 0 : days) }?.1 ?? "Week")
                .accessibilityIdentifier("plan-view")
            if !all {
                // (the bank is at the page's end: the press opens it and goes there, its heading shuts it)
                Button { bankRoomy = true; reach("plan-bank", page) } label: { Image(systemName: "tray") }
                    .accessibilityLabel("Task bank")
                    .accessibilityValue("\(w.bank.count) to plan")
                    .accessibilityIdentifier("bank-toggle")
            }
            toolsMenu
        }
    }

    private static func icon(_ span: Int) -> String {
        switch span {
        case 2: return "rectangle.split.2x1"
        case 3: return "rectangle.split.3x1"
        case 35: return "square.grid.3x3"
        case 0: return "checklist"
        default: return "calendar"
        }
    }

    /// Seven days from the first shown; 2 and 3 days are the ones picked in it.
    private func phoneStrip(_ shown: WeekPlan.Week, _ first: String, press: @escaping (String) -> Void) -> some View {
        let week: [String] = (0..<7).map { Days.add(first, $0) }
        let strip: [WeekPlan.Day] = days == 7 ? shown.days
            : show.apply(PlanNumbers.week(store, start: first, days: 7, events: PlanNumbers.events(cal, from: first, through: week[6]))).days
        let loads: [String: WeekPlan.Day] = Dictionary(strip.map { ($0.date, $0) }, uniquingKeysWith: { a, _ in a })
        return PhoneWeekStrip(week: week, today: shown.today, picked: days == 7 ? [looked ?? shown.today] : Set(shown.days.map(\.date)), loads: loads,
                              drops: WeekStripDrop(hot: $hot) { ids, day in
                                  hot = nil
                                  return all ? PlannerAll.take(ids, on: day, store) : drop(ids, on: day, shown)
                              }, pick: press) { n in
            let next: String = Days.add(first, 7 * n)
            start = next == store.today ? nil : next
            looked = nil
        }
    }

    /// A day pressed on the strip: its section opens and comes up. From All he is back in the week; a day past the 2 or 3 shown is the
    /// first of the next ones.
    private func look(at day: String, _ dates: [String], _ page: ScrollViewProxy) {
        if all { span = 7 }
        if !dates.contains(day) { start = day == store.today ? nil : day }
        looked = day
        fold(day, open: true)
        reach(Self.dayId(day), page)
    }

    /// Scrolls to a part once it is drawn.
    private func reach(_ id: String, _ page: ScrollViewProxy) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(Kit.spring) { page.scrollTo(id, anchor: .top) }
        }
    }

    private var todayPress: some View {
        PhoneNoteButton(title: "Today", id: "week-today") { withAnimation(Kit.spring) { start = nil; picked = nil; looked = nil } }
    }

    /// "2h 45m planned, today is over", with Even out, and Today when he is away from it.
    private func phoneNote(_ w: WeekPlan.Week) -> some View {
        let over: [WeekPlan.Day] = w.overDays
        func name(_ d: WeekPlan.Day, short: Bool) -> String { d.date == w.today ? "today" : TodayView.weekday(d.date, short: short) }
        let few: String = over.count > 2 ? "\(over.count) days are over"
            : Self.join(over.map { name($0, short: over.count > 1) }) + (over.count == 1 ? " is over" : " are over")
        let span: String = days == 7 ? "" : days == 35 ? " in these five weeks" : " in these \(days) days"
        let whole: String = TimeWords.about(w.load) + " planned" + span
            + (over.isEmpty ? ". Every day fits its free time." : ", " + Self.join(over.map { name($0, short: false) }) + (over.count == 1 ? " is over" : " are over"))
        let lead: Text = Text(TimeWords.about(w.load) + " planned").foregroundColor(Kit.ink)
        let rest: Text = over.isEmpty ? Text(", every day fits") : Text(", ") + Text(few).foregroundColor(Theme.soon)
        return PhoneNote {
            (lead + rest).foregroundStyle(Kit.muted).lineLimit(2)
                .accessibilityLabel(whole)
                .accessibilityIdentifier("week-sum")
        } acts: {
            if !over.isEmpty && store.snapshot.readOnlyReason == nil {
                let dates: [String] = over.map(\.date)
                PhoneNoteButton(title: "Even out", id: "even-week", said: dates.count == 1 ? "Even out \(TodayView.weekday(dates[0]))" : "Even out the week",
                                hint: "Moves what doesn't fit to days with room, before each deadline") { EvenOutButton.run(dates, store, cal) }
            }
            if start != nil { todayPress }
        }
    }

    /// The week's goals and what he works on over these days, behind one line, there only when there are any.
    @ViewBuilder
    private func phoneWeek(_ dates: [String], _ monday: String?, _ today: String) -> some View {
        let first: String = dates.first ?? today, last: String = dates.last ?? today
        // (the Month has the bars in its weeks)
        let bars: Bool = days <= 7 && stretches.shown(dates, show)
        let goalsToo: Bool = monday != nil && (!goals.isEmpty || goalsOpen)
        if bars || goalsToo {
            let on: Int = bars ? stretches.base.filter { !$0.done && $0.from <= last && $0.to >= first }.count : 0
            PhoneLine(page: "planner", id: "week", openTitle: bars && goalsToo ? "Goals and working on" : bars ? "Working on" : "Goals") {
                Text(on == 0 && !goalsToo ? "Working on" : DayLine.week(goals: goals.count, met: goals.filter(\.done).count, working: on))
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
            } content: {
                VStack(alignment: .leading, spacing: 8) {
                    if goalsToo, let monday { WeekGoalsRow(monday: monday, stacked: true, goals: $goals, open: $goalsOpen).padding(.horizontal, Self.side) }
                    if bars {
                        StretchStrip(board: stretches, days: dates, today: today, show: show, look: dates.count > 3 ? .slim : .strip)
                            .padding(.horizontal, 8)
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("stretch-card")
                    }
                }
                .padding(.bottom, 8)
            }
        }
    }

    private func fold(_ day: String, open: Bool) {
        var f = DayFolds(text: dayFolds)
        f.set(day, open: open, today: store.today)
        dayFolds = f.text
    }

    /// A quiet line in a day, open or not.
    private func lineOpen(_ key: String) -> Binding<Bool> {
        Binding(get: { linesOpen.contains(key) }, set: { on in if on { linesOpen.insert(key) } else { linesOpen.remove(key) } })
    }

    /// A day: its heading folds it and takes a task dropped on it, open or shut. `alone`: the day picked under the Month; shut, it goes.
    private func phoneDay(_ d: WeekPlan.Day, _ w: WeekPlan.Week, _ evs: [String: [CalEvent]], alone: Bool = false) -> some View {
        let open: Bool = alone || DayFolds(text: dayFolds).open(d.date) ?? opensItself.contains(d.date)
        let isToday: Bool = d.date == w.today
        let events: [CalEvent] = shownEvents(evs, d.date)
        let cards: [NexusTask] = d.planned.filter { !$0.isRepeat }
        let line: String = DayLine.words(load: TimeWords.dur(d.load), free: TimeWords.about(d.free), tasks: cards.count, repeats: d.planned.count - cards.count,
                                          due: d.loneDeadlines.count, events: events.count, open: open)
        let words: String = d.past && line == "nothing yet" ? "nothing" : line
        return VStack(alignment: .leading, spacing: 0) {
            PhoneFold("\(TodayView.weekday(d.date, short: true)) \(Int(d.date.suffix(2)) ?? 0)", page: "planner", id: "day-\(d.date)", count: words,
                      ink: isToday ? Theme.accent : d.past ? Kit.muted : Kit.ink,
                      said: Days.label(d.date) + (isToday ? ", today" : "") + ", " + d.spoken + (open && d.load > 0 ? "" : ", " + words),
                      held: Binding(get: { open }, set: { on in if alone { picked = nil } else { fold(d.date, open: on) } })) {
                dayRows(d, w, events, cards)
            }
        }
        .padding(.horizontal, Self.side).padding(.bottom, open ? 8 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(hot == d.date ? Theme.accent.opacity(0.12) : Color.clear)
        .contentShape(Rectangle())
        .modifier(DayDrop(enabled: true, day: d.date, hot: $hot) { ids in self.drop(ids, on: d.date, w) })
    }

    /// What is on it: the events as a line, the deadlines, the tasks, and what comes back as a line.
    @ViewBuilder
    private func dayRows(_ d: WeekPlan.Day, _ w: WeekPlan.Week, _ events: [CalEvent], _ cards: [NexusTask]) -> some View {
        let timed: [CalEvent] = events.filter { !$0.allDay }.sorted { $0.start < $1.start }
        let inOrder: [CalEvent] = events.filter(\.allDay) + timed
        let due: [NexusTask] = DayBand.keyFirst(d.loneDeadlines) { $0.key }
        let at: Int? = w.days.firstIndex { $0.date == d.date }
        let back: [NexusTask] = RepeatDays.of(w.days.map(\.planned), days: w.days.map(\.date)).filter { r in at.map { r.line.days[$0] } ?? false }.map(\.task)
        if inOrder.count == 1 {
            DayEventRow(event: inOrder[0], day: d.date, alone: true) { eventSheet = $0 }
        } else if inOrder.count > 1 {
            let clock: String = timed.first.map { Self.eventClock($0, d.date).trimmingCharacters(in: .whitespaces) } ?? ""
            DayQuietLine(icon: "calendar", words: DayLine.events(inOrder.count, first: clock), id: "day-events", open: lineOpen("events " + d.date)) {
                ForEach(inOrder) { e in DayEventRow(event: e, day: d.date) { eventSheet = $0 } }
            }
        }
        ForEach(due) { t in DayDueRow(task: t) }
        ForEach(cards) { t in
            TaskRow(task: t, calm: .init(byDay: true, inset: 0), when: TodayPlan.clock(t.time(on: d.date)).map { .init(text: TimeWords.clockAp($0)) },
                    day: d.date, showWorkstream: false, showCrumb: false, showTime: false, swipes: .none)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("plan-card")
        }
        if !back.isEmpty {
            DayQuietLine(icon: "arrow.triangle.2.circlepath", words: DayLine.comesBack(back.count), id: "day-repeats", open: lineOpen("repeats " + d.date)) {
                ForEach(back) { t in DayRepeatRow(task: t, day: d.date) }
            }
        }
        if inOrder.isEmpty && due.isEmpty && cards.isEmpty && back.isEmpty {
            Text(show.shows(.plan) ? "Nothing planned" : "Planned work is hidden").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .frame(minHeight: 36, alignment: .leading)
        }
    }

    /// The task bank at the page's end. A planned card dropped on it, open or shut, loses its day.
    private func phoneBank(_ w: WeekPlan.Week) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PhoneFold("Task bank", page: "planner", id: "bank", count: "\(w.bank.count) to plan", held: $bankRoomy) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Hold one and drag it onto a day.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    ScrollView(.horizontal, showsIndicators: false) { filters(w) }
                    tools
                    bankCards(w)
                }
            }
        }
        .padding(.horizontal, Self.side).padding(.top, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(BankDrop(w: w, hot: $hot))
    }

    /// What is used now and then: ⋯ at the bar's end.
    private var toolsMenu: some View {
        Menu {
            Button { finding = true } label: { Label("Find time", systemImage: "magnifyingglass") }
                .accessibilityIdentifier("find-time")
            if phone && !all {
                Button { withAnimation(Kit.snap) { showing.toggle() } } label: { Label(showing ? "Close what is shown" : "Choose what is shown", systemImage: "slider.horizontal.3") }
                    .accessibilityIdentifier("plan-show-button")
            }
            Button { reviewing = true } label: { Label("Weekly review", systemImage: "calendar.badge.checkmark") }
                .accessibilityIdentifier("weekly-review")
            if !all && goals.isEmpty && !goalsOpen && store.snapshot.readOnlyReason == nil {
                Button { withAnimation(Kit.snap) { goalsOpen = true; if phone { weekOpen = true } } } label: { Label("Set goals for the week", systemImage: "flag") }
                    .accessibilityIdentifier("week-goals-button")
            }
            StretchAddItem(board: stretches, today: store.today)
            if store.snapshot.isDataFolder {
                Button { WeekFilmPage.open(store) } label: { Label("Your week as a film", systemImage: "film") }
                    .accessibilityIdentifier("week-film")
            }
        } label: {
            Image(systemName: "ellipsis").foregroundStyle(Kit.muted)
                .frame(width: space.tap, height: space.tap).contentShape(Rectangle())
        }
        .accessibilityLabel("Plan tools")
        .accessibilityIdentifier("plan-tools")
    }

    /// A day's events as the Show row leaves them.
    private func shownEvents(_ evs: [String: [CalEvent]], _ day: String) -> [CalEvent] {
        let s = show
        guard s.shows(.ev) else { return [] }
        return (evs[day] ?? []).filter { !s.calendars.contains($0.calendarName) }
    }

    // MARK: the header

    /// What the iPad's bar has room for.
    private struct Fit {
        var week = false
        var views = false
        var words = false
    }

    private func bar(_ w: WeekPlan.Week) -> some View {
        PlanBar {
            ViewThatFits(in: .horizontal) {
                barRow(w, Fit(week: true, views: true, words: true))
                barRow(w, Fit(views: true, words: true))
                barRow(w, Fit(views: true))
                barRow(w, Fit(words: true))
                barRow(w, Fit())
            }
        }
    }

    private func barRow(_ w: WeekPlan.Week, _ fit: Fit) -> some View {
        let first: String = w.days.first?.date ?? w.today, last: String = w.days.last?.date ?? w.today
        return HStack(spacing: 8) {
            title(first, last)
            if fit.week && days == 7 && !all {
                Text("Week \(CalendarDays.weekNumber(first))").font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).fixedSize()
            }
            steps
            Spacer(minLength: 8)
            if fit.views { spanSwitch } else { spanMenu }
            if !all { showButton(words: fit.words); bankButton(w, words: fit.words) }
            toolsMenu
        }
    }

    /// A narrow window's head: the days and ‹ Today ›, how many, and what they come to.
    private func header(_ w: WeekPlan.Week) -> some View {
        let first: String = w.days.first?.date ?? w.today, last: String = w.days.last?.date ?? w.today
        let over: [String] = w.overDays.map(\.date)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) { title(first, last); steps; Spacer(minLength: 4); if !all { bankButton(w, words: false) } }
            spanSwitch
            if !all {
                // (one row: a line of its own for the button pushes the days down)
                HStack(spacing: 8) {
                    sum(w).font(.nx(.callout)); Spacer(minLength: 0)
                    if !typeSize.isAccessibilitySize { EvenOutButton(days: over, short: true) }
                    showButton(words: false)
                }
                if typeSize.isAccessibilitySize { EvenOutButton(days: over) }
            }
        }
    }

    private func title(_ first: String, _ last: String) -> some View {
        Text(all ? "All tasks" : Self.range(first, last)).font(.nx(size: stacked ? 22 : 20, .semibold, display: true)).foregroundStyle(Kit.ink)
            .lineLimit(1).minimumScaleFactor(0.8)
            .accessibilityIdentifier("week-range")
    }

    /// ‹ Today ›
    private var steps: some View {
        HStack(spacing: 0) {
            stepButton("chevron.left", "Earlier", "week-prev", -1)
            Button { withAnimation(Kit.spring) { start = nil } } label: {
                Text("Today").font(.nx(.subheadline, .medium)).lineLimit(1).fixedSize()
                    .foregroundStyle(start == nil ? Kit.muted : Theme.accent)
                    .frame(minWidth: space.tap, minHeight: space.tap).contentShape(Rectangle())
            }
            .accessibilityIdentifier("week-today")
            stepButton("chevron.right", "Later", "week-next", 1)
        }
        .buttonStyle(.plain)
        .layoutPriority(1)
    }

    private func stepButton(_ icon: String, _ words: String, _ id: String, _ n: Int) -> some View {
        Button { withAnimation(Kit.spring) { step(n) } } label: {
            Image(systemName: icon).font(.system(size: 14, weight: .medium)).foregroundStyle(Kit.muted)
                .frame(width: space.tap, height: space.tap).contentShape(Rectangle())
        }
        .accessibilityLabel(words)
        .accessibilityIdentifier(id)
    }

    /// What is shown on the days: opens the row of pills.
    private func showButton(words: Bool) -> some View {
        Button { withAnimation(Kit.snap) { showing.toggle() } } label: {
            HStack(spacing: 6) {
                Image(systemName: "slider.horizontal.3")
                if words { Text("Show") }
            }
            .lineLimit(1).fixedSize()
        }
        .buttonStyle(KitButtonStyle(kind: showing || show.any ? .tone : .plain, small: true))
        .accessibilityLabel("Show")
        .accessibilityValue(show.any ? "something is hidden" : "")
        .accessibilityIdentifier("plan-show-button")
    }

    private func bankButton(_ w: WeekPlan.Week, words: Bool) -> some View {
        Button { toggleBank() } label: {
            HStack(spacing: 6) {
                Image(systemName: "tray")
                // the iPhone keeps it to the tray and the count, so the header stays on one line
                if words { Text("Task bank") }
                Text("\(w.bank.count)").foregroundStyle(Kit.muted)
            }
            .lineLimit(1).fixedSize()
        }
        .buttonStyle(KitButtonStyle(kind: bankOpen ? .tone : .plain, small: true))
        .accessibilityLabel("Task bank")
        .accessibilityValue("\(w.bank.count) to plan")
        .accessibilityIdentifier("bank-toggle")
    }

    /// "36h planned, Wednesday and Friday are over" (and over how many days, where that isn't the week)
    private func sum(_ w: WeekPlan.Week) -> some View {
        let over: [String] = w.overDays.map { $0.date == w.today ? "today" : TodayView.weekday($0.date) }
        let span: String = days == 7 ? "" : days == 35 ? " in these five weeks" : " in these \(days) days"
        let lead: Text = Text(TimeWords.about(w.load)).fontWeight(.medium).foregroundColor(Kit.ink) + Text(" planned" + span)
        let rest: Text = over.isEmpty ? Text(". Every day fits its free time.")
            : Text(", ") + Text(Self.join(over) + (over.count == 1 ? " is over" : " are over")).foregroundColor(Theme.soon).fontWeight(.medium)
        return (lead + rest)
            .foregroundStyle(Kit.muted)
            .lineLimit(stacked ? 3 : 1)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("week-sum")
    }

    /// 2 days, 3 days, Week, Month, All.
    private var spanSwitch: some View {
        KitSwitch(items: Self.spans, selection: Binding(get: { all ? 0 : days }, set: { n in span = n; picked = nil }))
            .fixedSize()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("plan-span")
    }

    /// The same as a menu, where the bar has no room for the switch.
    private var spanMenu: some View {
        Menu {
            Picker("Days", selection: Binding(get: { all ? 0 : days }, set: { n in span = n; picked = nil })) {
                ForEach(Self.spans, id: \.0) { s in Text(s.1).tag(s.0) }
            }
        } label: {
            HStack(spacing: 5) {
                Text(Self.spans.first { $0.0 == (all ? 0 : days) }?.1 ?? "Week")
                Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(Kit.muted)
            }
            .lineLimit(1).fixedSize()
        }
        .buttonStyle(KitButtonStyle(kind: .plain, small: true))
        .accessibilityIdentifier("plan-span")
    }

    /// ‹ › move a whole view; the Month a week.
    private func step(_ dir: Int) {
        let next = Days.add(start ?? store.today, dir * (days == 35 ? 7 : days))
        start = next == store.today ? nil : next
        picked = nil
    }

    static func range(_ a: String, _ b: String) -> String {
        let m = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        func mon(_ s: String) -> String { m[max(0, min(11, (Int(s.dropFirst(5).prefix(2)) ?? 1) - 1))] }
        func day(_ s: String) -> Int { Int(s.suffix(2)) ?? 0 }
        return mon(a) == mon(b) ? "\(day(a))–\(day(b)) \(mon(b))" : "\(day(a)) \(mon(a)) – \(day(b)) \(mon(b))"
    }

    static func month(_ s: String) -> String {
        ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][max(0, min(11, (Int(s.dropFirst(5).prefix(2)) ?? 1) - 1))]
    }

    static func join(_ words: [String]) -> String {
        words.count <= 1 ? words.joined() : words.dropLast().joined(separator: ", ") + " and " + words.last!
    }

    // MARK: the Show row

    /// Show: Working on, Planned, Deadlines, Events; the subjects with work on these days; the calendars with events on them (when more than
    /// one); Show everything while something is hidden. Tap a pill to hide it, again to bring it back.
    private func showRow(_ w: WeekPlan.Week, _ evs: [String: [CalEvent]]) -> some View {
        let s = show
        let wss = s.pills(w)
        var cals: [(String, Color?)] = []
        for d in w.days { for e in evs[d.date] ?? [] where !cals.contains(where: { $0.0 == e.calendarName }) { cals.append((e.calendarName, e.color)) } }
        for c in s.calendars.sorted() where !cals.contains(where: { $0.0 == c }) { cals.append((c, nil)) }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Text("Show").font(.nx(size: 12.5, .semibold)).foregroundStyle(Kit.faint).padding(.trailing, 2)
                pill("Working on", on: s.shows(.st), id: "show-st") { update { $0.flip(.st) } }
                pill("Planned", on: s.shows(.plan), id: "show-plan") { update { $0.flip(.plan) } }
                pill("Deadlines", on: s.shows(.dl), id: "show-dl") { update { $0.flip(.dl) } }
                pill("Events", on: s.shows(.ev), id: "show-ev") { update { $0.flip(.ev) } }
                if !wss.isEmpty && (s.shows(.plan) || s.shows(.dl)) {
                    gap
                    ForEach(wss, id: \.self) { k in
                        let id = k == PlannerShow.inbox ? nil : k
                        pill(store.workstream(id)?.name ?? (k == PlannerShow.inbox ? "Inbox" : k), on: !s.workstreams.contains(k), id: "show-ws-\(k)",
                             dot: k == PlannerShow.inbox ? Kit.faint : store.color(workstream: id)) { update { $0.flip(workstream: k) } }
                    }
                }
                if cals.count > 1 && s.shows(.ev) {
                    gap
                    ForEach(cals.indices, id: \.self) { i in
                        let name = cals[i].0
                        pill(name.isEmpty ? "Calendar" : name, on: !s.calendars.contains(name), id: "show-cal-\(name)", dot: cals[i].1 ?? Kit.faint) {
                            update { $0.flip(calendar: name) }
                        }
                    }
                }
                if s.any {
                    Button("Show everything") { withAnimation(Kit.snap) { showText = "" } }
                        .font(.nx(size: 12.5, .medium)).foregroundStyle(Theme.accent).buttonStyle(.plain).padding(.leading, 6)
                        .accessibilityIdentifier("show-all")
                }
            }
            .padding(.vertical, 2)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plan-show")
    }

    private var gap: some View { Rectangle().fill(Kit.ink.opacity(0.08)).frame(width: 1, height: 18).padding(.horizontal, 4) }

    private func update(_ f: (inout PlannerShow) -> Void) {
        var s = show
        f(&s)
        withAnimation(Kit.snap) { showText = s.text }
    }

    /// One pill: a tick (or the subject's dot) and its name, filled while shown, struck out and faint while hidden.
    private func pill(_ title: String, on: Bool, id: String, dot: Color? = nil, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 5) {
                if let dot { Circle().fill(dot).frame(width: 7, height: 7).opacity(on ? 1 : 0.4) }
                else { Image(systemName: on ? "checkmark" : "circle.dashed").font(.system(size: 9, weight: .bold)) }
                Text(title).strikethrough(!on, color: Kit.faint).lineLimit(1)
            }
            .font(.nx(size: 12.5, on ? .medium : .regular))
            .foregroundStyle(on ? Kit.ink : Kit.faint)
            .padding(.horizontal, 10).frame(height: 28)
            .background(on ? Kit.rests : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(Kit.ink.opacity(on ? 0 : 0.12), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(on ? "shown" : "hidden")
        .accessibilityIdentifier(id)
    }

    // MARK: the days side by side (2 days, 3 days, Week)

    /// The heads, then the lanes scrolling under them, on the days' lines and today's wash, which run down to the foot. Days too narrow
    /// for a card's name keep their width and scroll sideways, heads and all.
    private func grid(_ w: WeekPlan.Week, _ evs: [String: [CalEvent]]) -> some View {
        GeometryReader { g in
            let n = CGFloat(max(1, w.days.count))
            let col: CGFloat = max(118, g.size.width / n)
            let table = VStack(spacing: 0) {
                heads(w, evs, col)
                PlanLine()
                GeometryReader { v in
                    ScrollView {
                        lanes(w, col).frame(width: col * n, alignment: .topLeading).frame(minHeight: v.size.height, alignment: .top)
                    }
                    .refreshable { store.reload() }
                }
            }
            .frame(width: col * n, height: g.size.height)
            .background(alignment: .topLeading) { dayLines(w, col) }
            if col * n > g.size.width + 1 {
                ScrollView(.horizontal, showsIndicators: true) { table }.scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            } else {
                table
            }
        }
    }

    private func dayLines(_ w: WeekPlan.Week, _ col: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(w.days, id: \.date) { d in
                Rectangle().fill(d.date == w.today ? Kit.accentWash.opacity(0.7) : Color.clear)
                    .frame(width: col)
                    .overlay(alignment: .top) { if d.date == w.today { Rectangle().fill(Theme.accent).frame(height: 3) } }
                    .overlay(alignment: .leading) { if d.date != w.days.first?.date { PlanLine(upright: true) } }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Each day's name and load, then what is fixed on it (a deadline whose task is planned that same day is left out: its card in the
    /// lane says "due" already).
    private func heads(_ w: WeekPlan.Week, _ evs: [String: [CalEvent]], _ col: CGFloat) -> some View {
        let scale: Int = w.scale
        return row(w, col, drop: true) { d in
            VStack(alignment: .leading, spacing: 4) {
                DayHead(day: d, today: w.today, scale: scale, evens: col >= 168 ? .words : .icon)
                band(BandItem.of(d, shownEvents(evs, d.date)), d.date, key: "all")
            }
            .padding(.horizontal, 6).padding(.top, 5).padding(.bottom, 6)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plan-band")
    }

    private func band(_ items: [BandItem], _ day: String, key: String) -> some View {
        DayBandView(items: items, day: day, open: bandsOpen.contains(key)) {
            if bandsOpen.contains(key) { bandsOpen.remove(key) } else { bandsOpen.insert(key) }
        } openEvent: { eventSheet = $0 }
    }

    /// A lane per subject with work on these days, then one for what he is working on where nothing of it is planned.
    private func lanes(_ w: WeekPlan.Week, _ col: CGFloat) -> some View {
        let dates: [String] = w.days.map(\.date)
        let s = show
        let bars: [String] = StretchRoom.places(stretches, dates, s)
        let had: Set<String> = Set(w.lanes.map { PlannerShow.key($0.workstream) })
        let bare: [WeekPlan.Lane] = bars.filter { !had.contains($0) }
            .map { k in WeekPlan.Lane(workstream: k == PlannerShow.inbox ? nil : k, days: dates.map { _ in [] }) }
        let shown: [WeekPlan.Lane] = w.lanes + bare
        return VStack(alignment: .leading, spacing: 0) {
            if shown.isEmpty {
                Text(s.shows(.plan) ? "Nothing planned on these days. Drag a task from the task bank onto one." : "Planned work is hidden (Show).")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    .padding(.horizontal, 12).padding(.top, space.partGap)
            }
            ForEach(Array(shown.enumerated()), id: \.offset) { _, l in
                lane(l, w, col, bars: bars.contains(PlannerShow.key(l.workstream)))
            }
            // the rest of the days, down to the foot, takes a task too
            row(w, col, drop: true, fills: true) { _ in Color.clear.frame(minHeight: 64, maxHeight: .infinity) }
        }
    }

    /// A subject's days: its name, what he is working on of it, its cards, then a line of ticks for each task that comes back.
    private func lane(_ l: WeekPlan.Lane, _ w: WeekPlan.Week, _ col: CGFloat, bars: Bool) -> some View {
        let cards: [[NexusTask]] = l.days.map { $0.filter { !$0.isRepeat } }
        let dates: [String] = w.days.map(\.date)
        let repeats: [RepeatDays] = RepeatDays.of(l.days, days: dates)
        var mine = show
        mine.only = PlannerShow.key(l.workstream)
        return VStack(alignment: .leading, spacing: 0) {
            laneHead(l)
            if bars {
                StretchStrip(board: stretches, days: dates, today: w.today, show: mine, ruled: false, laned: true).frame(width: col * CGFloat(dates.count))
            }
            if cards.contains(where: { !$0.isEmpty }) {
                row(w, col, drop: true) { d in
                    let i: Int = w.days.firstIndex { $0.date == d.date } ?? 0
                    VStack(spacing: 6) { ForEach(cards[i]) { t in PlanCard(task: t, day: d.date, today: w.today, width: col - 12) } }
                        .padding(.horizontal, 6).padding(.vertical, 3)
                }
            }
            ForEach(repeats) { r in
                row(w, col, drop: true) { d in
                    repeatCell(r, w.days.firstIndex { $0.date == d.date } ?? 0, d.date, today: w.today).padding(.leading, 6)
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("plan-repeat")
            }
        }
        .padding(.top, space.partGap / 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lane")
    }

    /// A day of a repeat's line: its name where it starts, then a ring a day with a hairline between them.
    @ViewBuilder
    private func repeatCell(_ r: RepeatDays, _ i: Int, _ day: String, today: String) -> some View {
        if i == r.line.first {
            PlanCard(task: r.task, day: day, today: today, small: true, leads: true)
        } else {
            HStack(spacing: 8) {
                if r.line.days[i] { RepeatTick(task: r.task, day: day) }
                if r.line.runs(after: i) { RepeatRule(color: store.color(r.task)) }
            }
            .padding(.leading, r.line.days[i] ? 6 : 0).padding(.vertical, 2)
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .topLeading)
            // the ring stays its own size to VoiceOver: alone in a cell a task can be dropped on, it was read as wide as the day
            .accessibilityElement(children: .contain)
        }
    }

    /// One row of the days: a cell per day; `drop`: a task dropped on a cell is planned that day; `fills`: it takes the height that is left.
    private func row<C: View>(_ w: WeekPlan.Week, _ col: CGFloat, drop: Bool = false, fills: Bool = false,
                              @ViewBuilder _ cell: @escaping (WeekPlan.Day) -> C) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(w.days, id: \.date) { d in
                cell(d)
                    .frame(width: col, alignment: .topLeading)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(hot == d.date && drop ? Theme.accent.opacity(0.12) : Color.clear)
                    .contentShape(Rectangle())
                    .modifier(DayDrop(enabled: drop, day: d.date, hot: $hot) { ids in self.drop(ids, on: d.date, w) })
            }
        }
        .fixedSize(horizontal: false, vertical: !fills)
    }

    /// A subject's name (how many tasks and how long is said to VoiceOver alone: less to read).
    private func laneHead(_ l: WeekPlan.Lane) -> some View {
        let color = store.color(workstream: l.workstream)
        let name = store.workstream(l.workstream)?.name ?? "Inbox"
        let much: String = "\(l.count) \(l.count == 1 ? "task" : "tasks")" + (l.minutes > 0 ? ", " + TimeWords.dur(l.minutes) : "")
        return HStack(spacing: 8) {
            SubjectDot(color: color)
            Text(name).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name + (l.count > 0 ? ", " + much : ""))
        .accessibilityIdentifier("lane-head")
    }

    /// "9 ", "10:30 ": an event's start as the week says it.
    static func eventClock(_ e: CalEvent, _ day: String) -> String {
        guard let m = DayLayout.clip(start: e.start, end: e.end, day: day)?.start else { return "" }
        return TimeWords.clock(m).replacingOccurrences(of: ":00", with: "") + " "
    }

    // MARK: the days stacked (a narrow window on the iPad)

    private func stackedDays(_ w: WeekPlan.Week, _ evs: [String: [CalEvent]], jump: @escaping (String) -> Void) -> some View {
        VStack(spacing: 0) {
            PlannerStrip(week: w, show: show, stretches: stretches, hot: $hot, jump: jump) { ids, day in drop(ids, on: day, w) }
            ForEach(w.days, id: \.date) { d in stackedDay(d, w, evs).id(Self.dayId(d.date)) }
        }
    }

    /// Where the strip's day goes to.
    static func dayId(_ day: String) -> String { "plan-day-" + day }

    /// A day there. `repeats`: what comes back as rows of its own (the Month's picked day, which has no strip above it).
    private func stackedDay(_ d: WeekPlan.Day, _ w: WeekPlan.Week, _ evs: [String: [CalEvent]], repeats: Bool = false) -> some View {
        let wash: Color = hot == d.date ? Theme.accent.opacity(0.12) : d.date == w.today ? Kit.accentWash.opacity(0.7) : Color.clear
        // a Rectangle, not `.overlay(wash)`: iOS rounds a plain colour laid over inside a rounded card, and the page showed at the corners
        return HeadInSight(spacing: 8, back: AnyView(ZStack { Kit.page; Rectangle().fill(wash) }), reach: space.colPad) {
            DayHead(day: d, today: w.today, scale: w.scale, line: true).frame(maxWidth: .infinity, alignment: .leading)
        } rest: {
            let items: [BandItem] = BandItem.of(d, shownEvents(evs, d.date))
            let cards: [NexusTask] = d.planned.filter { repeats || !$0.isRepeat }
            if !items.isEmpty { band(items, d.date, key: d.date) }
            ForEach(cards) { t in PlanCard(task: t, day: d.date, today: w.today, small: t.isRepeat) }
            if cards.isEmpty && !d.past {
                Text(!show.shows(.plan) ? "Planned work is hidden" : d.planned.isEmpty ? "Nothing planned" : "Only what comes back")
                    .font(.nx(.caption)).foregroundStyle(Kit.faint)
            }
        }
        .padding(.horizontal, space.colPad).padding(.vertical, space.partGap / 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(wash)
        .overlay(alignment: .top) { if d.date == w.today { Rectangle().fill(Theme.accent).frame(height: 3) } else { PlanLine() } }
        .modifier(DayDrop(enabled: true, day: d.date, hot: $hot) { ids in self.drop(ids, on: d.date, w) })
    }

    // MARK: the Month

    /// The weekdays over the iPad's month.
    private func monthNames(_ w: WeekPlan.Week, col: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(w.days.prefix(7), id: \.date) { d in
                Text(TodayView.weekday(d.date, short: col < 110)).font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted).lineLimit(1)
                    .padding(.leading, 9).frame(width: col, height: 32, alignment: .leading)
            }
        }
    }

    /// Five weeks of days from the first shown, seven across, each with its load bar, its deadlines and its planned cards (every
    /// subject together), up to four and "+n more"; drop a card on a day to plan it there. On the iPad hairlines part the days, edge to
    /// edge. On the iPhone a day shows its number, its load bar and a dot per card; tap it for its cards under the grid.
    private func month(_ w: WeekPlan.Week, _ evs: [String: [CalEvent]], width: CGFloat) -> some View {
        let scale: Int = w.scale
        let spacing: CGFloat = stacked ? 3 : 0
        let col = max(30, (width - 6 * spacing) / 7)
        let rows = stride(from: 0, to: w.days.count, by: 7).map { Array(w.days[$0..<min($0 + 7, w.days.count)]) }
        let sel = picked.flatMap { p in w.days.first { $0.date == p } }
        return VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: spacing) {
                if stacked {
                    HStack(spacing: spacing) {
                        ForEach(w.days.prefix(7), id: \.date) { d in
                            Text(TodayView.weekday(d.date, short: true)).font(.nx(size: 12, .semibold)).foregroundStyle(Kit.faint)
                                .frame(width: col)
                        }
                    }
                }
                ForEach(rows.indices, id: \.self) { r in
                    HStack(alignment: .top, spacing: spacing) {
                        ForEach(rows[r], id: \.date) { d in
                            monthDay(d, w, evs, col: col, scale: scale, first: d.date == w.days.first?.date, week: rows[r].map(\.date))
                        }
                    }
                    .modifier(StretchWeek(board: stretches, week: rows[r].map(\.date), today: w.today, show: show, look: stacked ? .thin : .month, gap: spacing))
                    // (the days of a week are as tall as its fullest)
                    .fixedSize(horizontal: false, vertical: true)
                    .overlay(alignment: .bottom) { if !stacked { PlanLine() } }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("month")
            .padding(.horizontal, stacked ? space.colPad : 0)
            if phone, let sel { phoneDay(sel, w, evs, alone: true).accessibilityElement(children: .contain).accessibilityIdentifier("month-picked") }
            else if stacked, let sel { stackedDay(sel, w, evs, repeats: true).accessibilityIdentifier("month-picked") }
        }
    }

    private func monthDay(_ d: WeekPlan.Day, _ w: WeekPlan.Week, _ evs: [String: [CalEvent]], col: CGFloat, scale: Int, first: Bool, week: [String]) -> some View {
        let isToday = d.date == w.today
        let n = Int(d.date.suffix(2)) ?? 0
        let label = n == 1 || first ? "\(n) \(Self.month(d.date))" : "\(n)"
        // that day's own as cards; what comes back every day is a row of ticks under them
        let own = d.planned.filter { !$0.isRepeat }, back = d.planned.filter(\.isRepeat)
        let cards = own + back
        let nEv = shownEvents(evs, d.date).count
        let selected = picked == d.date
        let cell = RoundedRectangle(cornerRadius: stacked ? 9 : 0, style: .continuous)
        return VStack(alignment: .leading, spacing: stacked ? 3 : 4) {
            HStack(spacing: 4) {
                Text(stacked && n != 1 && !first ? "\(n)" : label)
                    .font(.nx(size: stacked ? 13 : 13.5, isToday ? .bold : .semibold))
                    .foregroundStyle(isToday ? Theme.accent : d.past ? Kit.faint : Kit.ink)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                if !stacked && d.load > 0 { Text(TimeWords.dur(d.load)).font(.nx(size: 11)).foregroundStyle(d.over ? Theme.soon : Kit.faint) }
            }
            LoadBar(day: d, height: stacked ? 3 : 5, scale: scale)
            StretchRoom(board: stretches, week: week, show: show, look: stacked ? .thin : .month)
            if stacked {
                // a dot per deadline (★ in the key colour) and per card, in its subject's colour
                let dots = d.loneDeadlines.map { $0.key ? Theme.key : Kit.muted } + cards.map { store.color($0) }
                HStack(spacing: 2) {
                    ForEach(Array(dots.prefix(5).enumerated()), id: \.offset) { _, c in Circle().fill(c).frame(width: 5, height: 5) }
                    if dots.count > 5 { Text("+").font(.nx(size: 9, .bold)).foregroundStyle(Kit.faint) }
                }
                .frame(height: 6)
                if nEv > 0 { Image(systemName: "calendar").font(.system(size: 8)).foregroundStyle(Kit.faint) }
            } else {
                ForEach(DayBand.keyFirst(d.loneDeadlines) { $0.key }) { t in BandDeadline(task: t) }
                ForEach(own.prefix(4)) { t in PlanCard(task: t, day: d.date, today: w.today, small: true) }
                if own.count > 4 { Text("+\(own.count - 4) more").font(.nx(size: 11)).foregroundStyle(Kit.faint) }
                if !back.isEmpty { monthRepeats(back, d.date, room: col - 14) }
                if nEv > 0 {
                    Label("\(nEv)", systemImage: "calendar").font(.nx(size: 11)).foregroundStyle(Kit.faint).labelStyle(.titleAndIcon)
                }
            }
        }
        .padding(stacked ? 5 : 7)
        .frame(width: col, alignment: .topLeading)
        .frame(minHeight: stacked ? 58 : 118, maxHeight: stacked ? nil : .infinity, alignment: .topLeading)
        .background { StretchMark(board: stretches, day: d.date).clipShape(cell) }
        .background(hot == d.date ? Theme.accent.opacity(0.14) : selected ? Theme.accent.opacity(0.10) : isToday ? Kit.accentWash.opacity(0.8)
            : stacked ? Kit.rests : Color.clear, in: cell)
        .overlay(cell.strokeBorder(selected ? Theme.accent.opacity(0.6) : .clear, lineWidth: 1.5))
        .overlay(alignment: .leading) { if !stacked && d.date != week.first { PlanLine(upright: true) } }
        .opacity(d.past ? 0.6 : 1)
        .contentShape(Rectangle())
        .onTapGesture { if stacked { withAnimation(Kit.snap) { picked = picked == d.date ? nil : d.date } } }
        .modifier(DayDrop(enabled: true, day: d.date, hot: $hot) { ids in self.drop(ids, on: d.date, w) })
        .accessibilityElement(children: stacked ? .combine : .contain)
        .accessibilityLabel("\(label), \(cards.count) planned")
        .accessibilityAddTraits(stacked ? .isButton : [])
        .accessibilityIdentifier("month-day")
    }

    /// What comes back on a day of the Month: a ring each (a long press says whose it is and has its menu).
    private func monthRepeats(_ tasks: [NexusTask], _ day: String, room: CGFloat) -> some View {
        let fits: Int = max(1, Int((room + 10) / 25))
        let shown: Int = tasks.count > fits ? max(1, fits - 1) : tasks.count
        return HStack(spacing: 10) {
            ForEach(tasks.prefix(shown)) { t in RepeatTick(task: t, day: day, size: 15, reach: 5) }
            if tasks.count > shown { Text("+\(tasks.count - shown)").font(.nx(size: 11)).foregroundStyle(Kit.faint) }
        }
        .padding(.leading, 6).padding(.vertical, 3)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("month-repeats")
    }

    // MARK: dropping

    /// A task dropped on a day: moved from the day of this week it was on (else the day it slipped from), or planned that day.
    private func drop(_ ids: [String], on day: String, _ w: WeekPlan.Week) -> Bool {
        hot = nil
        var done = false
        for id in ids {
            guard let t = store.task(id), store.canEdit(t) else { continue }
            let from = w.days.map(\.date).first { $0 != day && t.plannedDays.contains($0) }
                ?? (t.plannedDays.allSatisfy { $0 < store.today } ? t.plannedDays.max() : nil)
            if from == nil && t.plannedDays.contains(day) { continue }
            withAnimation(Kit.spring) { store.move(t, from: from, to: day) }
            done = true
        }
        return done
    }

    // MARK: the task bank

    /// The iPad's: a column of its own with its name and cross.
    private func bankColumn(_ w: WeekPlan.Week) -> some View {
        let side: CGFloat = space.colPad - 4
        return VStack(spacing: 0) {
            PlanColumnHead(title: "Task bank", hint: "drag onto a day", closeName: "Close the task bank", closeId: "bank-close") { toggleBank() }
            VStack(alignment: .leading, spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) { filters(w) }
                tools
            }
            .padding(.horizontal, side).padding(.bottom, 10)
            ScrollView { bankCards(w).padding(.horizontal, side).padding(.bottom, 80) }
                .coordinateSpace(.named(PageOfHeads.space))
        }
        .modifier(BankDrop(w: w, hot: $hot))
    }

    /// A narrow window's: under the days, on the page.
    private func narrowBank(_ w: WeekPlan.Week) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Task bank").font(.nx(size: 17, .semibold, display: true)).foregroundStyle(Kit.ink)
                Text("drag onto a day").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            ScrollView(.horizontal, showsIndicators: false) { filters(w) }
            tools
            bankCards(w)
        }
        .padding(.horizontal, space.colPad).padding(.top, space.partGap)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { PlanLine() }
        .modifier(BankDrop(w: w, hot: $hot))
    }

    private static func matches(_ t: NexusTask, _ f: Filter, _ w: WeekPlan.Week) -> Bool {
        switch f {
        case .all: return true
        case .soon: return t.due.map { Days.between(w.today, $0) <= 3 } ?? false
        case .key: return t.key
        case .slipped: return w.slipped.contains(t.id)
        case .noDate: return t.due == nil
        }
    }

    /// Its cards are plain rows, more of them as the page is scrolled down to them. Not a LazyVGrid: under the Month it measured its cards,
    /// let them go and measured them again without end, and the app hung (Dec 23 2026, docs/ci-lessons.md "PR 168 run 7").
    private func bankCards(_ w: WeekPlan.Week) -> some View {
        let f = Filter(rawValue: filter) ?? .all
        let g = BankGroup(rawValue: group) ?? .soonest
        let q = find.trimmingCharacters(in: .whitespaces).lowercased()
        let rows: [NexusTask] = w.bank.filter { t in
            (q.isEmpty || (t.text + " " + store.workstreamName(t)).lowercased().contains(q)) && Self.matches(t, f, w)
        }
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(BankSection.first(bankShown, of: groups(rows, g, w.today))) { grp in
                if !grp.label.isEmpty {
                    HStack(spacing: 6) {
                        if let ws = grp.workstream { SubjectDot(color: store.color(workstream: ws)) }
                        Text(grp.label).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.ink)
                        Text("\(grp.total ?? grp.tasks.count)").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    }
                    .padding(.top, 6)
                }
                ForEach(grp.tasks) { t in BankCard(task: t, today: w.today, slipped: w.slipped.contains(t.id)) }
            }
            if rows.count > bankShown {
                // two screens before its end the bank grows; a new sign each time, so it asks again
                Color.clear.frame(height: 1)
                    .onGeometryChange(for: Bool.self) { $0.frame(in: .named(PageOfHeads.space)).minY < 2400 } action: { near in
                        if near { bankShown += Self.bankStep }
                    }
                    .id(bankShown)
            }
            if rows.isEmpty {
                Text(w.bank.isEmpty ? "Everything open is planned." : "Nothing matches.").font(.nx(.callout)).foregroundStyle(Kit.muted).padding(.vertical, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func filters(_ w: WeekPlan.Week) -> some View {
        let now = Filter(rawValue: filter) ?? .all
        return HStack(spacing: 4) {
            ForEach(Filter.allCases, id: \.self) { f in
                let n: Int = w.bank.filter { Self.matches($0, f, w) }.count
                let on: Bool = f == now
                Button { withAnimation(Kit.snap) { filter = f.rawValue } } label: {
                    HStack(spacing: 5) {
                        Text(f == .all ? "To plan" : f.rawValue).foregroundStyle(on ? Kit.ink : Kit.muted)
                        Text("\(n)").foregroundStyle(on ? Kit.muted : Kit.faint)
                    }
                    .font(.nx(.subheadline, on ? .medium : .regular))
                    .padding(.horizontal, 10).frame(minHeight: space.tap)
                    .background(on ? Kit.hover : Color.clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("bank-filter-\(f.rawValue)")
            }
        }
        .fixedSize()
    }

    /// Find, and how the bank is grouped.
    private var tools: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(Kit.muted)
                TextField("Find a task", text: $find).font(.nx(.subheadline)).accessibilityIdentifier("bank-find")
            }
            .padding(.horizontal, 10).frame(minHeight: max(36, space.tap))
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            Menu {
                Picker("Group", selection: $group) {
                    ForEach(BankGroup.allCases, id: \.self) { Text($0.rawValue).tag($0.rawValue) }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(BankGroup(rawValue: group)?.rawValue ?? BankGroup.soonest.rawValue)
                    Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(Kit.muted)
                }
                .lineLimit(1).fixedSize()
            }
            .buttonStyle(KitButtonStyle(kind: .plain, small: true))
            .accessibilityIdentifier("bank-group")
        }
    }

    private struct BankSection: Identifiable {
        var label: String
        var workstream: String?
        var tasks: [NexusTask]
        /// how many it holds, drawn yet or not
        var total: Int?
        var id: String { label }

        /// The first `n` tasks, in their sections.
        static func first(_ n: Int, of all: [BankSection]) -> [BankSection] {
            var left = n, out: [BankSection] = []
            for s in all where left > 0 {
                out.append(BankSection(label: s.label, workstream: s.workstream, tasks: Array(s.tasks.prefix(left)), total: s.tasks.count))
                left -= s.tasks.count
            }
            return out
        }
    }

    private func groups(_ rows: [NexusTask], _ g: BankGroup, _ today: String) -> [BankSection] {
        let soonest = rows.enumerated().sorted { a, b in
            let da = a.element.due ?? "9999", db = b.element.due ?? "9999"
            return da != db ? da < db : a.offset < b.offset
        }.map(\.element)
        switch g {
        case .soonest:
            return [BankSection(label: "", tasks: soonest)]
        case .workstream:
            var out: [BankSection] = [], at: [String: Int] = [:]
            for t in rows {
                let k = store.workstreamName(t)
                if let i = at[k] { out[i].tasks.append(t) } else { at[k] = out.count; out.append(BankSection(label: k, workstream: t.workstream, tasks: [t])) }
            }
            return out
        case .deadline:
            var out: [BankSection] = [], at: [String: Int] = [:]
            for t in soonest {
                let k = t.due.map { d in Days.between(today, d) < 0 ? "Late" : Days.between(today, d) <= 7 ? "This week" : "Later" } ?? "No deadline"
                if let i = at[k] { out[i].tasks.append(t) } else { at[k] = out.count; out.append(BankSection(label: k, tasks: [t])) }
            }
            return out
        }
    }
}

/// The task bank takes a planned card back: it loses the day of these days it was on.
private struct BankDrop: ViewModifier {
    @Environment(NexusStore.self) private var store
    let w: WeekPlan.Week
    @Binding var hot: String?

    func body(content: Content) -> some View {
        content
            .background(hot == "bank" ? Theme.accent.opacity(0.10) : Color.clear)
            .contentShape(Rectangle())
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("bank")
            .dropDestination(for: String.self) { ids, _ in take(ids) } isTargeted: { on in
                if on { hot = "bank" } else if hot == "bank" { hot = nil }
            }
    }

    private func take(_ ids: [String]) -> Bool {
        hot = nil
        var done = false
        for id in ids {
            guard let t = store.task(id), store.canEdit(t), let day = w.days.map(\.date).first(where: { t.plannedDays.contains($0) }) else { continue }
            withAnimation(Kit.spring) { store.unplan(t, from: day) }
            done = true
        }
        return done
    }
}

/// A drop target for a day of the week, lit while a card is over it.
struct DayDrop: ViewModifier {
    var enabled: Bool
    var day: String
    @Binding var hot: String?
    var drop: ([String]) -> Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.dropDestination(for: String.self) { ids, _ in drop(ids) } isTargeted: { on in
                if on { hot = day } else if hot == day { hot = nil }
            }
        } else {
            content
        }
    }
}

/// A day's head: its number and weekday, "6h 15m of 5h 45m" and its bar on the scale all the days share, amber past the free time; a day
/// that is over has Even out at its end. `line`: the name and the words on one line, no bar (the iPhone's strip has it).
private struct DayHead: View {
    enum Evens { case none, icon, words }
    let day: WeekPlan.Day
    let today: String
    let scale: Int
    var line = false
    var evens = Evens.none

    var body: some View {
        Group {
            if line {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    DayName(day: day.date, today: today)
                    Spacer(minLength: 0)
                    (Text(day.loadWords).fontWeight(.medium).foregroundColor(day.over ? Theme.soon : Kit.ink) + Text(" of \(TimeWords.about(day.free))"))
                        .font(.nx(size: 13)).foregroundStyle(day.over ? Theme.soon : Kit.muted).lineLimit(1)
                        .accessibilityLabel(day.spoken)
                }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    DayName(day: day.date, today: today)
                    DayLoad(day: day, size: 12.5, scale: scale)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("day-head")
        .overlay(alignment: .topTrailing) {
            if evens != .none && day.over && !day.past { EvenOutButton(days: [day.date], head: evens == .words ? .words : .icon) }
        }
    }
}

/// A task on a day of the week: tick, title, then its time, estimate and deadline, tinted in its subject's colour. Drag it to another
/// day or back to the bank.
private struct PlanCard: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    let task: NexusTask
    let day: String
    let today: String
    /// The Month's card: the tick and the title on one line, no meta line.
    var small = false
    /// The start of a repeat's line across the days: up to two lines of words.
    var leads = false
    /// The card's width in a day of the week (nil: a whole row to itself).
    var width: CGFloat? = nil

    /// the one task row at lane size (TaskRow): its time, length and deadline as chips that each change themselves, on its subject's edge
    var body: some View {
        let color = store.color(task)
        // a task that comes back is one quiet line with no card (seven white cards of the same words were the loudest thing in a week)
        let quiet = task.isRepeat
        let tight: CGFloat? = width.flatMap { $0 < 150 ? $0 - 11 : nil }
        TaskRow(task: task, day: day, size: .lane, small: small, quiet: quiet, leads: leads, column: tight, swipes: .none)
            .padding(.leading, small ? (quiet ? 6 : 2) : tight == nil ? 10 : 8).padding(.trailing, small ? 2 : tight == nil ? 8 : 3)
            .padding(.vertical, small ? (quiet ? 2 : 4) : space.row / 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(quiet || small ? Color.clear : color.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("plan-card")
    }
}

/// A task in the bank: tick, title, its subject, estimate, deadline and "slipped".
private struct BankCard: View {
    @Environment(\.space) private var space
    let task: NexusTask
    let today: String
    let slipped: Bool

    /// the one task row (TaskRow), "slipped" as its own chip
    var body: some View {
        TaskRow(task: task, compact: true, note: slipped ? .init(text: "slipped", tone: Theme.late) : nil, swipes: .none)
            .padding(.horizontal, 12).padding(.vertical, space.row / 6)
            .frame(maxWidth: .infinity, minHeight: space.row2, alignment: .topLeading)
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("bank-card")
    }
}

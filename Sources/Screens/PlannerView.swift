import SwiftUI
import NexusCore

/// The Planner, as the new laptop app has it (nexus `desktop/src/screens/Planner.tsx`): 2 days, 3 days, a Week or a Month (five weeks),
/// rolling from today; ‹ › step a whole view (the Month a week). The week's shape leads (Dec 23 2026): every day's load bar is on one
/// scale (NexusCore DayShape), then one band of what is fixed on each day (at most five lines, PlannerParts.swift), then a lane per
/// subject, where a repeat is one line of ticks across the days. Working on takes a line only when there is some. The Month is a grid
/// of days with their cards. Show (a button; its row stays while something is hidden) hides planned work, deadlines, events, what he
/// is working on, a subject or a calendar (each device keeps its own, as the laptop does). The task bank is full width below, shown or hidden
/// with its button. The week's goals (WeekGoalsRow.swift) stand over the days, and Even out by the sum when a day is over. Drag a card to another day, a bank card onto a day to plan it, a card back to the bank to take its day off. The
/// sums are NexusCore WeekPlan's and the Show row NexusCore PlannerShow, the same as the laptop's. Narrow (the iPhone) the days stack
/// under a strip of them (tap a day to go to it), and the Month is a small grid: tap a day for its cards under it.
struct PlannerView: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var eventSheet: EventSheet?
    @AppStorage("plannerBankOpen") private var bankOpen = true
    @AppStorage("plannerBankFilter") private var filter = Filter.all.rawValue
    @AppStorage("plannerBankGroup") private var group = BankGroup.soonest.rawValue
    /// How many days: 2, 3, 7 or 35 (the Month); 0 is All, every open task under a week of days (PlannerAll.swift).
    @AppStorage("plannerSpan") private var span = 7
    /// What the Show row hides (PlannerShow.text).
    @AppStorage("plannerShow") private var showText = ""
    /// The Show row is open (it also stands while something is hidden).
    @State private var showing = false
    /// The week's goals; with none they take no line until the flag is pressed (the work starts high).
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

    enum Filter: String, CaseIterable { case all = "All", soon = "Due soon", key = "Key dates", slipped = "Slipped", noDate = "No date" }
    enum BankGroup: String, CaseIterable { case soonest = "Soonest", workstream = "Workstream", deadline = "Deadline" }
    static let spans: [(Int, String)] = [(2, "2 days"), (3, "3 days"), (7, "Week"), (35, "Month"), (0, "All")]

    private var stacked: Bool { sizeClass == .compact }
    private var all: Bool { span == 0 }
    private var days: Int { !all && Self.spans.contains { $0.0 == span } ? span : 7 }
    private var show: PlannerShow { PlannerShow(text: showText) }

    var body: some View {
        let first = start ?? store.today
        let evs = PlanNumbers.events(cal, from: first, through: Days.add(first, days - 1))
        let w = PlanNumbers.week(store, start: first, days: days, events: evs)
        let shown = show.apply(w)
        let monday: String? = all ? nil : WeekGoals.monday(of: w.days.map(\.date))
        GeometryReader { geo in
            ScrollViewReader { page in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header(shown)
                    if let monday, !goals.isEmpty || goalsOpen { WeekGoalsRow(monday: monday, stacked: stacked, goals: $goals, open: $goalsOpen) }
                    if all {
                        PlannerAll(week: w, hot: $hot)
                    } else if showing || show.any {
                        showRow(w, evs)
                    }
                    if all {
                        // every task is in the list already: no days and no bank under it
                        EmptyView()
                    } else if days == 35 {
                        month(shown, evs, width: geo.size.width - (stacked ? 32 : 48))
                    } else if stacked {
                        stackedDays(shown, evs, width: geo.size.width - 56) { day in
                            withAnimation(Kit.spring) { page.scrollTo(Self.dayId(day), anchor: .top) }
                        }
                    } else {
                        grid(shown, evs, width: geo.size.width - 48)
                    }
                    if bankOpen && !all { bank(w, width: geo.size.width - (stacked ? 32 : 48)) }
                }
                .padding(.horizontal, stacked ? 16 : 24)
                .padding(.top, 8).padding(.bottom, 80)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("planner")
            }
            .coordinateSpace(.named(PageOfHeads.space))
            .refreshable { store.reload() }
            }
        }
        .background(Kit.page)
        .task(id: "\(monday ?? "")|\(store.snapshot.loadedAt.timeIntervalSince1970)") { goals = monday.map { WeekGoalsRow.read(store, $0) } ?? [] }
        .navigationTitle("Planner")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { finding = true } label: { Label("Find time", systemImage: "magnifyingglass") }
                        .accessibilityIdentifier("find-time")
                    Button { reviewing = true } label: { Label("Weekly review", systemImage: "calendar.badge.checkmark") }
                        .accessibilityIdentifier("weekly-review")
                    StretchAddItem(board: stretches, today: store.today)
                    if store.snapshot.isDataFolder {
                        Button { WeekFilmPage.open(store) } label: { Label("Your week as a film", systemImage: "film") }
                            .accessibilityIdentifier("week-film")
                    }
                } label: { Label("Plan tools", systemImage: "wand.and.stars") }
                .accessibilityIdentifier("plan-tools")
            }
            // on the iPhone it takes the title's place (the tab says Planner's name would be cut to "Pla…" beside it)
            PlanSwitchBar(on: .lanes)
        }
        .sheet(isPresented: $finding) { FindTimeSheet { day in start = day } }
        .sheet(isPresented: $reviewing) { WeeklyReviewSheet() }
        .stretchHost(stretches, from: first, to: Days.add(first, days - 1))
        .eventSheet($eventSheet, store: cal)
    }

    /// A day's events as the Show row leaves them.
    private func shownEvents(_ evs: [String: [CalEvent]], _ day: String) -> [CalEvent] {
        let s = show
        guard s.shows(.ev) else { return [] }
        return (evs[day] ?? []).filter { !s.calendars.contains($0.calendarName) }
    }

    // MARK: the header

    private func header(_ w: WeekPlan.Week) -> some View {
        let first = w.days.first?.date ?? w.today, last = w.days.last?.date ?? w.today
        let over = w.overDays
        let spanWord = days == 7 ? "this week" : days == 35 ? "in these five weeks" : "in these \(days) days"
        return VStack(alignment: .leading, spacing: 4) {
            if stacked {
                HStack(spacing: 10) { title(first, last); steps; Spacer(minLength: 4); if !all { bankButton(w, words: false) } }
                spanSwitch.padding(.vertical, 2)
            } else {
                // one row where it fits, the two buttons without their words next, the switch on a row of its own last
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { title(first, last); steps; Spacer(minLength: 8); spanSwitch; headButtons(w, words: true) }
                    HStack(spacing: 8) { title(first, last); steps; Spacer(minLength: 4); spanSwitch; headButtons(w, words: false) }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) { title(first, last); steps; Spacer(minLength: 4); headButtons(w, words: true) }
                        spanSwitch
                    }
                }
            }
            if !all {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    sum(w, over, spanWord)
                    if !stacked { EvenOutButton(days: over.map(\.date)) }
                    Spacer(minLength: 0)
                    if stacked {
                        if over.isEmpty { goalsButton(words: false); showButton(words: false) }
                    } else if show.shows(.st) { workingOn(w.today) }
                }
                if stacked && !over.isEmpty {
                    HStack(spacing: 8) { EvenOutButton(days: over.map(\.date)); goalsButton(words: true); Spacer(minLength: 0); showButton(words: false) }
                }
            }
        }
    }

    private func title(_ first: String, _ last: String) -> some View {
        Text(all ? "All tasks" : Self.range(first, last)).font(.nx(size: stacked ? 26 : 30, .bold, display: true)).foregroundStyle(Kit.ink)
            .lineLimit(1).minimumScaleFactor(0.8)
            .accessibilityIdentifier("week-range")
    }

    private var steps: some View {
        HStack(spacing: 2) {
            Button { withAnimation(Kit.spring) { step(-1) } } label: { Image(systemName: "chevron.left").frame(width: 30, height: 30).contentShape(Rectangle().inset(by: -7)) }
                .accessibilityLabel("Earlier")
                .accessibilityIdentifier("week-prev")
            Button("Today") { withAnimation(Kit.spring) { start = nil } }
                .font(.nx(.subheadline, .medium)).lineLimit(1).fixedSize().padding(.horizontal, 6)
                .accessibilityIdentifier("week-today")
            Button { withAnimation(Kit.spring) { step(1) } } label: { Image(systemName: "chevron.right").frame(width: 30, height: 30).contentShape(Rectangle().inset(by: -7)) }
                .accessibilityLabel("Later")
                .accessibilityIdentifier("week-next")
        }
        .buttonStyle(.plain).foregroundStyle(Kit.muted)
    }

    @ViewBuilder
    private func headButtons(_ w: WeekPlan.Week, words: Bool) -> some View {
        if !all {
            HStack(spacing: 6) { goalsButton(words: words); showButton(words: words); bankButton(w, words: words) }
        }
    }

    /// A week without goals: opens the box to type one.
    @ViewBuilder
    private func goalsButton(words: Bool) -> some View {
        if goals.isEmpty && !goalsOpen && store.snapshot.readOnlyReason == nil {
            Button { withAnimation(Kit.snap) { goalsOpen = true } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "flag")
                    if words { Text("Goals") }
                }
                .lineLimit(1).fixedSize()
            }
            .buttonStyle(KitButtonStyle(kind: .plain, small: true))
            .accessibilityLabel("Goals for the week")
            .accessibilityIdentifier("week-goals-button")
        }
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
        Button { withAnimation(Kit.spring) { bankOpen.toggle() } } label: {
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
        .accessibilityIdentifier("bank-toggle")
    }

    /// A small button instead of a row that stands empty (on the iPhone it is in Plan tools).
    private func workingOn(_ today: String) -> some View {
        Button { stretches.start(from: today) } label: { Label("Working on", systemImage: "plus").labelStyle(.titleAndIcon).lineLimit(1).fixedSize() }
            .buttonStyle(KitButtonStyle(kind: .plain, small: true))
            .accessibilityLabel("Work on something over some days")
            .accessibilityIdentifier("stretch-add")
    }

    /// "36h planned this week. Wednesday and Friday are over the free time."
    private func sum(_ w: WeekPlan.Week, _ over: [WeekPlan.Day], _ spanWord: String) -> some View {
        let names: String = Self.join(over.map { TodayView.weekday($0.date) })
        let rest: Text = over.isEmpty ? Text("Every day fits its free time.")
            : Text(names + (over.count == 1 ? " is" : " are") + " over the free time.").foregroundColor(Theme.soon).fontWeight(.medium)
        return (Text("\(TimeWords.about(w.load)) planned \(spanWord). ") + rest)
            .font(.nx(.callout)).foregroundStyle(Kit.muted)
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

    private func grid(_ w: WeekPlan.Week, _ evs: [String: [CalEvent]], width: CGFloat) -> some View {
        let n = CGFloat(max(1, w.days.count))
        let inner = width - 16
        let col = max(118, inner / n)
        let s = show
        let dates: [String] = w.days.map(\.date)
        let scale: Int = w.scale
        // the days' heads stay in sight while the lanes go by (a card three subjects down had lost its day)
        let content = HeadInSight(back: AnyView(Kit.rests), reach: 6) {
            row(w, col) { d in DayHead(day: d, today: w.today, scale: scale) }
                .overlay(alignment: .bottom) { Rectangle().fill(Kit.ink.opacity(0.08)).frame(height: 1) }
        } rest: {
            if stretches.shown(dates, s) {
                StretchStrip(board: stretches, days: dates, today: w.today, show: s).frame(width: col * n)
            }
            bands(w, evs, col)
            ForEach(Array(w.lanes.enumerated()), id: \.offset) { _, l in lane(l, w, col) }
            laneLabel(s.shows(.plan) ? "Drop a task on any day to plan it" : "Planned work is hidden (Show) · drop a task on a day to plan it")
            row(w, col, drop: true) { _ in Color.clear.frame(height: 34) }
        }
        .padding(8)
        .frame(width: col * n + 16, alignment: .leading)
        .kitSurface(Kit.rests, radius: 18)
        return Group {
            if col * n > inner + 1 {
                ScrollView(.horizontal, showsIndicators: true) { content }.scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            } else {
                content
            }
        }
    }

    /// What is fixed on each day (a deadline whose task is planned that same day is left out: its card in the lane says "due" already).
    @ViewBuilder
    private func bands(_ w: WeekPlan.Week, _ evs: [String: [CalEvent]], _ col: CGFloat) -> some View {
        let items: [String: [BandItem]] = Dictionary(uniqueKeysWithValues: w.days.map { ($0.date, BandItem.of($0, shownEvents(evs, $0.date))) })
        if items.values.contains(where: { !$0.isEmpty }) {
            row(w, col, drop: true) { d in band(items[d.date] ?? [], d.date, key: "all", width: col - 10) }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("plan-band")
        }
    }

    private func band(_ items: [BandItem], _ day: String, key: String, width: CGFloat) -> some View {
        DayBandView(items: items, day: day, width: width, open: bandsOpen.contains(key)) {
            if bandsOpen.contains(key) { bandsOpen.remove(key) } else { bandsOpen.insert(key) }
        } openEvent: { e in eventSheet = e.sheet }
    }

    /// A subject's days: its cards, then a line of ticks for each task that comes back.
    private func lane(_ l: WeekPlan.Lane, _ w: WeekPlan.Week, _ col: CGFloat) -> some View {
        let cards: [[NexusTask]] = l.days.map { $0.filter { !$0.isRepeat } }
        let repeats: [RepeatDays] = RepeatDays.of(l.days, days: w.days.map(\.date))
        return VStack(alignment: .leading, spacing: 0) {
            laneHead(l)
            if cards.contains(where: { !$0.isEmpty }) || repeats.isEmpty {
                row(w, col, drop: true) { d in
                    let i: Int = w.days.firstIndex { $0.date == d.date } ?? 0
                    VStack(spacing: 6) { ForEach(cards[i]) { t in PlanCard(task: t, day: d.date, today: w.today, width: col - 10) } }
                }
            }
            ForEach(repeats) { r in
                row(w, col, drop: true) { d in repeatCell(r, w.days.firstIndex { $0.date == d.date } ?? 0, d.date, today: w.today) }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("plan-repeat")
            }
        }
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
                if r.line.runs(after: i) { RepeatRule() }
            }
            .padding(.leading, r.line.days[i] ? 6 : 0).padding(.vertical, 2)
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .topLeading)
            // the ring stays its own size to VoiceOver: alone in a cell a task can be dropped on, it was read as wide as the day
            .accessibilityElement(children: .contain)
        }
    }

    /// One row of the days: a cell per day, today's on the accent wash; `drop`: a task dropped on a cell is planned that day.
    private func row<C: View>(_ w: WeekPlan.Week, _ col: CGFloat, drop: Bool = false, @ViewBuilder _ cell: @escaping (WeekPlan.Day) -> C) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(w.days, id: \.date) { d in
                cell(d)
                    .padding(.horizontal, 5).padding(.vertical, 4)
                    .frame(width: col, alignment: .topLeading)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(hot == d.date && drop ? Theme.accent.opacity(0.12) : d.date == w.today ? Kit.accentWash.opacity(0.7) : Color.clear)
                    .overlay(alignment: .leading) { if d.date != w.days.first?.date { Rectangle().fill(Kit.ink.opacity(0.05)).frame(width: 1) } }
                    .modifier(DayDrop(enabled: drop, day: d.date, hot: $hot) { ids in self.drop(ids, on: d.date, w) })
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func laneLabel(_ title: String) -> some View {
        Text(title).font(.nx(size: 12.5)).foregroundStyle(Kit.faint)
            .padding(.horizontal, 8).padding(.top, 12).padding(.bottom, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func laneHead(_ l: WeekPlan.Lane) -> some View {
        let color = store.color(workstream: l.workstream)
        let name = store.workstream(l.workstream)?.name ?? "Inbox"
        return HStack(spacing: 7) {
            SubjectDot(color: color)
            Text(name).font(.nx(size: 12.5, .semibold)).foregroundStyle(Kit.ink)
            Text("\(l.count) \(l.count == 1 ? "task" : "tasks")" + (l.minutes > 0 ? " · " + TimeWords.dur(l.minutes) : "")).font(.nx(size: 12.5)).foregroundStyle(Kit.faint)
        }
        .padding(.horizontal, 10).padding(.top, 7).padding(.bottom, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Rectangle().fill(Kit.ink.opacity(0.08)).frame(height: 1) }
        .padding(.top, 5)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("lane-head")
    }

    /// "9 ", "10:30 ": an event's start as the week says it.
    static func eventClock(_ e: CalEvent, _ day: String) -> String {
        guard let m = DayLayout.clip(start: e.start, end: e.end, day: day)?.start else { return "" }
        return TimeWords.clock(m).replacingOccurrences(of: ":00", with: "") + " "
    }

    // MARK: the days stacked (the iPhone)

    private func stackedDays(_ w: WeekPlan.Week, _ evs: [String: [CalEvent]], width: CGFloat, jump: @escaping (String) -> Void) -> some View {
        VStack(spacing: 10) {
            PlannerStrip(week: w, show: show, stretches: stretches, hot: $hot, jump: jump) { ids, day in drop(ids, on: day, w) }
            ForEach(w.days, id: \.date) { d in stackedDay(d, w, evs, width: width).id(Self.dayId(d.date)) }
        }
    }

    /// Where the strip's day goes to.
    static func dayId(_ day: String) -> String { "plan-day-" + day }

    /// A day of the iPhone. `repeats`: what comes back as rows of its own (the Month's picked day, which has no strip above it).
    private func stackedDay(_ d: WeekPlan.Day, _ w: WeekPlan.Week, _ evs: [String: [CalEvent]], width: CGFloat, repeats: Bool = false) -> some View {
        let wash: Color = hot == d.date ? Theme.accent.opacity(0.12) : d.date == w.today ? Kit.accentWash.opacity(0.7) : Kit.rests
        // a Rectangle, not `.overlay(wash)`: iOS rounds a plain colour laid over inside a rounded card, and the page showed at the corners
        return HeadInSight(spacing: 8, back: AnyView(ZStack { Kit.page; Rectangle().fill(wash) }), reach: 8) {
            DayHead(day: d, today: w.today, scale: w.scale, line: true).frame(maxWidth: .infinity, alignment: .leading)
        } rest: {
            let items: [BandItem] = BandItem.of(d, shownEvents(evs, d.date))
            let cards: [NexusTask] = d.planned.filter { repeats || !$0.isRepeat }
            if !items.isEmpty { band(items, d.date, key: d.date, width: width) }
            ForEach(cards) { t in PlanCard(task: t, day: d.date, today: w.today, small: t.isRepeat) }
            if cards.isEmpty && !d.past {
                Text(!show.shows(.plan) ? "Planned work is hidden" : d.planned.isEmpty ? "Nothing planned" : "Only what comes back")
                    .font(.nx(.caption)).foregroundStyle(Kit.faint)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(wash, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .modifier(DayDrop(enabled: true, day: d.date, hot: $hot) { ids in self.drop(ids, on: d.date, w) })
    }

    // MARK: the Month

    /// Five weeks of days from the first shown, seven across, each with its load bar, its deadlines and its planned cards (every
    /// subject together), up to four and "+n more"; drop a card on a day to plan it there. On the iPhone a day shows its number, its
    /// load bar and a dot per card; tap it for its cards under the grid.
    private func month(_ w: WeekPlan.Week, _ evs: [String: [CalEvent]], width: CGFloat) -> some View {
        let scale: Int = w.scale
        let spacing: CGFloat = stacked ? 3 : 6
        let col = max(30, (width - 6 * spacing) / 7)
        let rows = stride(from: 0, to: w.days.count, by: 7).map { Array(w.days[$0..<min($0 + 7, w.days.count)]) }
        let sel = picked.flatMap { p in w.days.first { $0.date == p } }
        return VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: spacing) {
                HStack(spacing: spacing) {
                    ForEach(w.days.prefix(7), id: \.date) { d in
                        Text(TodayView.weekday(d.date, short: true)).font(.nx(size: 12, .semibold)).foregroundStyle(Kit.faint)
                            .frame(width: col)
                    }
                }
                ForEach(rows.indices, id: \.self) { r in
                    HStack(alignment: .top, spacing: spacing) {
                        ForEach(rows[r], id: \.date) { d in
                            monthDay(d, w, evs, col: col, scale: scale, first: d.date == w.days.first?.date, week: rows[r].map(\.date))
                        }
                    }
                    .modifier(StretchWeek(board: stretches, week: rows[r].map(\.date), today: w.today, show: show, look: stacked ? .thin : .month, gap: spacing))
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("month")
            if stacked, let sel { stackedDay(sel, w, evs, width: width - 24, repeats: true).accessibilityIdentifier("month-picked") }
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
        .frame(minHeight: stacked ? 58 : 118, alignment: .topLeading)
        .background { StretchMark(board: stretches, day: d.date).clipShape(RoundedRectangle(cornerRadius: stacked ? 9 : 12, style: .continuous)) }
        .background(hot == d.date ? Theme.accent.opacity(0.14) : selected ? Theme.accent.opacity(0.10) : isToday ? Kit.accentWash.opacity(0.8) : Kit.rests,
                    in: RoundedRectangle(cornerRadius: stacked ? 9 : 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: stacked ? 9 : 12, style: .continuous).strokeBorder(selected ? Theme.accent.opacity(0.6) : .clear, lineWidth: 1.5))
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

    /// Its cards are plain rows, more of them as the page is scrolled down to them. Not a LazyVGrid: under the Month it measured its cards,
    /// let them go and measured them again without end, and the app hung (Dec 23 2026, docs/ci-lessons.md "PR 168 run 7").
    private func bank(_ w: WeekPlan.Week, width: CGFloat) -> some View {
        let f = Filter(rawValue: filter) ?? .all
        let g = BankGroup(rawValue: group) ?? .soonest
        let q = find.trimmingCharacters(in: .whitespaces).lowercased()
        let match = { (t: NexusTask, f: Filter) -> Bool in
            switch f {
            case .all: return true
            case .soon: return t.due.map { Days.between(w.today, $0) <= 3 } ?? false
            case .key: return t.key
            case .slipped: return w.slipped.contains(t.id)
            case .noDate: return t.due == nil
            }
        }
        let rows = w.bank.filter { t in
            (q.isEmpty || (t.text + " " + store.workstreamName(t)).lowercased().contains(q)) && match(t, f)
        }
        return VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 14) { bankTitle(w); filters(w, f, match); Spacer(minLength: 8); tools(g) }
                VStack(alignment: .leading, spacing: 10) { bankTitle(w); ScrollView(.horizontal, showsIndicators: false) { filters(w, f, match) }; tools(g) }
            }
            let least: CGFloat = stacked ? 260 : 220
            let across = max(1, Int((width - 32 + 10) / (least + 10)))
            ForEach(BankSection.first(bankShown, of: groups(rows, g, w.today))) { grp in
                VStack(alignment: .leading, spacing: 8) {
                    if !grp.label.isEmpty {
                        HStack(spacing: 6) {
                            if let ws = grp.workstream { SubjectDot(color: store.color(workstream: ws)) }
                            Text(grp.label).font(.nx(size: 12.5, .semibold)).foregroundStyle(Kit.ink)
                            Text("\(grp.total ?? grp.tasks.count)").font(.nx(size: 12.5)).foregroundStyle(Kit.faint)
                        }
                        .padding(.top, 4)
                    }
                    ForEach(Array(stride(from: 0, to: grp.tasks.count, by: across)), id: \.self) { i in
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(grp.tasks[i..<min(i + across, grp.tasks.count)]) { t in
                                BankCard(task: t, today: w.today, slipped: w.slipped.contains(t.id))
                            }
                            // the last row's cards are as wide as the others
                            ForEach(0..<max(0, i + across - grp.tasks.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                        }
                        .padding(.top, i == 0 ? 0 : 2)
                    }
                }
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
                Text(w.bank.isEmpty ? "Everything open is planned." : "Nothing matches.").font(.nx(.callout)).foregroundStyle(Kit.faint).padding(.vertical, 6)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(hot == "bank" ? Theme.accent.opacity(0.10) : Kit.rests, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bank")
        // a planned card dropped on the bank loses the day of this week it was on
        .dropDestination(for: String.self) { ids, _ in
            hot = nil
            var done = false
            for id in ids {
                guard let t = store.task(id), store.canEdit(t), let day = w.days.map(\.date).first(where: { t.plannedDays.contains($0) }) else { continue }
                withAnimation(Kit.spring) { store.unplan(t, from: day) }
                done = true
            }
            return done
        } isTargeted: { on in if on { hot = "bank" } else if hot == "bank" { hot = nil } }
    }

    private func bankTitle(_ w: WeekPlan.Week) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Task bank").font(.nx(size: 17, .semibold, display: true)).foregroundStyle(Kit.ink)
            Text("\(w.bank.count) not planned · drag onto a day").font(.nx(.footnote)).foregroundStyle(Kit.faint).lineLimit(1)
        }
        .fixedSize()
    }

    private func filters(_ w: WeekPlan.Week, _ on: Filter, _ match: @escaping (NexusTask, Filter) -> Bool) -> some View {
        HStack(spacing: 14) {
            ForEach(Filter.allCases, id: \.self) { f in
                let n = w.bank.filter { match($0, f) }.count
                Button { withAnimation(Kit.snap) { filter = f.rawValue } } label: {
                    HStack(spacing: 4) {
                        Text(f.rawValue).foregroundStyle(f == on ? Kit.ink : Kit.muted)
                        Text("\(n)").foregroundStyle(Kit.faint)
                    }
                    .font(.nx(.subheadline, f == on ? .medium : .regular))
                    .padding(.vertical, 4)
                    .overlay(alignment: .bottom) { if f == on { Rectangle().fill(Theme.accent).frame(height: 2).offset(y: 3) } }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(f == on ? .isSelected : [])
                .accessibilityIdentifier("bank-filter-\(f.rawValue)")
            }
        }
        .fixedSize()
    }

    private func tools(_ g: BankGroup) -> some View {
        // on the iPhone the find box has a line of its own, or the switch leaves it no room
        let row = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return row {
            Picker("Group", selection: $group) {
                ForEach(BankGroup.allCases, id: \.self) { Text($0.rawValue).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: stacked ? .infinity : 270)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(Kit.faint)
                TextField("Find", text: $find).font(.nx(.subheadline)).accessibilityIdentifier("bank-find")
            }
            .padding(.horizontal, 10).frame(width: stacked ? nil : 170, height: 32)
            .background(Kit.page, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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

/// A day's head: its number and weekday, "6h 15m of 5h 45m" and its bar on the scale all the days share, amber past the free time.
/// `line`: the name and the words on one line, no bar (the iPhone's strip has it).
private struct DayHead: View {
    let day: WeekPlan.Day
    let today: String
    let scale: Int
    var line = false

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
                    DayLoad(day: day, scale: scale)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("day-head")
    }
}

/// A task on a day of the week: tick, title, then its time, estimate and deadline, on its subject's edge. Drag it to another day or
/// back to the bank.
private struct PlanCard: View {
    @Environment(NexusStore.self) private var store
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
            .padding(.leading, small ? 6 : tight == nil ? 9 : 8).padding(.trailing, small ? 4 : tight == nil ? 6 : 3).padding(.vertical, small ? (quiet ? 2 : 4) : 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(quiet ? Color.clear : Kit.page)
            .overlay(alignment: .leading) { if !quiet { Rectangle().fill(color).frame(width: 3) } }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .shadow(color: .black.opacity(quiet ? 0 : 0.06), radius: 2, y: 1)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("plan-card")
    }
}

/// A task in the bank: tick, title, its subject, estimate, deadline and "slipped".
private struct BankCard: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask
    let today: String
    let slipped: Bool

    /// the one task row (TaskRow), "slipped" as its own chip
    var body: some View {
        TaskRow(task: task, compact: true, note: slipped ? .init(text: "slipped", tone: Theme.late) : nil, swipes: .none)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
            .background(Kit.page, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("bank-card")
    }
}

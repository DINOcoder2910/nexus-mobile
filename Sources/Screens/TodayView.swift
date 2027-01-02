import SwiftUI
import NexusCore

/// Today, drawn with Panes (Dec 28 2026, the laptop's Today.tsx): the bar with the date and its key dates; now and next as one band
/// (NowBandView), the only large thing; To do today, Slipped and Also today (TodayAlso.swift) under it, then what is done, tomorrow and
/// the finals. The day (TodayDay.swift) stands beside them, and a task he opens takes its place there; where there is no room it comes
/// up from "The day" in the bar. The list reads by time, then in his own order (NexusCore DayOrder, synced in `nexus-day-order.yaml`):
/// drag a row onto another to put it there, onto the day to give it a time, and a timed one back onto the list to take the time off.
/// The sums are NexusCore TodayPlan's, the same as the laptop's. The iPhone has a page of its own over the same parts (`phonePage`,
/// TodayPhone.swift): the date in the bar, one line of key dates, one card for the class, and sections that fold.
struct TodayView: View {
    var go: (Screen) -> Void = { _ in }
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var size
    @ScaledMetric(relativeTo: .footnote) private var unit: CGFloat = 1
    @State private var me = UUID()
    @State private var panes = PanesState()
    @State private var barWidth: CGFloat = 0
    @State private var listWidth: CGFloat = 0
    @State private var eventSheet: EventSheet?
    @State private var showEvents = true
    @State private var adding = ""
    @FocusState private var addFocused: Bool
    /// the iPhone's other Today: the day as an arc, then what's next and the list, the dates after them (DayArc.swift; off until he picks it)
    @AppStorage("todayArc") private var arc = false
    /// every subject's practice due, the laptop's one list (`practiceDue`); nil until read
    @State private var practice: [String: PracticeDue]?
    /// what he is working on over some days (Sources/Calendar/Stretches.swift)
    @State private var stretches = StretchBoard()

    /// Close the day, from the iPhone's ⋯
    @State private var closing = false

    /// the iPhone's own page
    private var phone: Bool { Device.isPhone && size == .compact }
    private var slim: Bool { Device.isPhone || size == .compact }
    private var wide: Bool { !slim && listWidth >= TaskRow.Calm.columns }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { tl in
            let v = day(at: tl.date)
            VStack(spacing: 0) {
                if !showsArc && !phone { bar(v) }
                Panes(picked: picked, state: $panes) {
                    page(v)
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { listWidth = $0 }
                } side: { id in
                    TaskDetailView(taskId: id, onClose: { store.openTaskId = nil }, place: .side)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("task-side")
                } rest: {
                    TodayDayColumn(v: v, eventSheet: $eventSheet, showEvents: $showEvents, sheet: panes.restHidden)
                }
            }
            .task(id: store.today) { await DayLibrary.shared.load(store) }
            // today's habits: read again when the folder changes (a tick on the iPhone, a timer, a new day)
            .task(id: "habits-\(store.today)-\(store.snapshot.loadedAt.timeIntervalSince1970)") { await TodayHabitsLibrary.shared.load(store) }
            // Also up next: once a day (and on pull to refresh), never on every folder change: the whole-day
            // `today` read held the core while a write waited on it (YourDayTests.testPaperDay, train 8 run 2)
            .task(id: "alsonext-\(store.today)") { await AlsoUpNextLibrary.shared.load(store); await QuickWinsLibrary.shared.load(store) }
            // Since yesterday: once a day too (Home reads it again as the folder changes; both show the one answer)
            .task(id: "since-\(store.today)") { await WhatChangedModel.shared.load(store) }
            // the class card's minute (ClassCard.swift): Next class turns into In class now by itself
            .task(id: Int(tl.date.timeIntervalSince1970 / 60)) { await DayLibrary.shared.refreshSchool(store) }
            // the pass to have at hand comes and goes with the time too
            .task(id: "pass-\(Int(tl.date.timeIntervalSince1970 / 60))") { await WalletModel.shared.refresh() }
        }
        .background(Kit.page)
        .modifier(TakesTaskColumn(me: me))
        .navigationTitle("Today")
        .titleOnPage()
        .navigationBarTitleDisplayMode(.inline)
        .modifier(PhoneHeadWhere(on: phone, title: "\(Self.weekday(store.today, short: true)) \(Self.dayMonth(store.today, short: true))", wordsId: "today-date"))
        .sheet(isPresented: $closing) { EveningShutdownSheet() }
        .eventSheet($eventSheet, store: cal)
        .stretchHost(stretches, from: Days.add(store.today, -3), to: store.today)
        .task { await StudyLibrary.shared.refreshSoon(store) }
        // read again whenever the folder or the bank's marks change (off the main thread: the backend can be busy)
        .task(id: "\(store.snapshot.loadedAt.timeIntervalSince1970)-\(BankLibrary.shared.version)") {
            if store.snapshot.isDataFolder, let p = await PracticeDue.load(folder: store.folder) { practice = p }
        }
        .toolbar {
            if Device.isPhone && store.snapshot.isDataFolder {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { PlanWithClaude.shared.start(store, calendar: cal) } label: { Label("Plan with Claude", systemImage: "sparkles") }
                            .disabled(PlanWithClaude.shared.running)
                        Button { ClaudeChatSession.open(looking: "Today") } label: { Label("Ask Claude about today", systemImage: "bubble.left.and.text.bubble.right") }
                    } label: {
                        Label("Claude", systemImage: "sparkles")
                    }
                    .accessibilityIdentifier("today-claude")
                }
            }
            if phone {
                // (the arc has the day's hours on its page)
                if !showsArc {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { panes.showRest = true } label: { Label("The day", systemImage: "calendar.day.timeline.left") }
                            .accessibilityHint("The day's hours")
                            .accessibilityIdentifier("today-day")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        moreChoices
                        Button { closing = true } label: { Label("Close the day", systemImage: "moon") }
                            .accessibilityIdentifier("today-close")
                    } label: {
                        Label("More", systemImage: "ellipsis")
                    }
                    .accessibilityIdentifier("today-more")
                }
            }
        }
    }

    /// the task open in this screen's own column
    private var picked: Binding<String?> {
        Binding(get: { store.taskInColumn(me) }, set: { if store.taskInColumn(me) != nil { store.openTaskId = $0 } })
    }

    /// The day's sums at `date`: the device's calendars give the events (when Today shows them).
    private func day(at date: Date) -> TodayPlan.Day {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let now = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let spans = { (d: String) in TodayEvents.spans(cal, d).map { TodayPlan.Span($0.start, $0.end) } }
        return TodayPlan.day(store.planning, now: now, events: spans)
    }

    private func page(_ v: TodayPlan.Day) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: phone && !showsArc ? 0 : space.partGap + 4) {
                if showsArc { arcPage(v) } else if phone { phonePage(v) } else { parts(v) }
            }
            .padding(.top, phone ? 0 : space.colPad - 4)
            .padding(.bottom, max(90, PhonePlus.room))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("today-page")
        .refreshable {
            store.reload()
            await AlsoUpNextLibrary.shared.load(store)
            await QuickWinsLibrary.shared.load(store)
            await WhatChangedModel.shared.load(store)
        }
    }

    @ViewBuilder
    private func parts(_ v: TodayPlan.Day) -> some View {
        // what waits on him, then the band: a file that can't be read, an install that stops in 2 days or less, Claude planning the day,
        // the morning plan and the evening shutdown (Sources/Screens/YourDay.swift)
        VStack(alignment: .leading, spacing: 12) {
            problems
            InstallExpiryCard()
            if PlanWithClaude.shared.run != nil { PlanWithClaudeButton(buttonShown: false) }
            MorningPlanCard(quiet: true)
            ShutdownStrip()
            NowBandView(v: v, width: listWidth - 2 * space.colPad)
            WalletTodayLine(go: go)
            TripTodayLine(go: go)
        }
        .padding(.horizontal, space.colPad)
        list(v)
        SlippedCard(v: v, calm: calm, width: listWidth)
        TodayAlsoPart(v: v, study: studyItems(), stretches: stretches, go: go)
        if !v.done.isEmpty { done(v) }
        Group {
            TomorrowCard(v: v)
            if !DayLibrary.shared.finals.isEmpty || !DayLibrary.shared.asks.isEmpty { FinalsStrip(go: go) }
        }
        .padding(.horizontal, space.colPad)
    }

    // MARK: the iPhone's page

    @ViewBuilder
    private func phonePage(_ v: TodayPlan.Day) -> some View {
        TodayKeyLine(keys: v.keyDates, today: v.today, go: go)
        VStack(alignment: .leading, spacing: 8) {
            TodayProblemsLine()
            InstallExpiryCard()
            if PlanWithClaude.shared.run != nil { PlanWithClaudeButton(buttonShown: false) }
            MorningPlanCard(quiet: true, slim: true)
            ShutdownStrip()
            ClassCard(calm: true)
            WalletTodayLine(go: go)
            TripTodayLine(go: go)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8).padding(.bottom, 2)
        VStack(alignment: .leading, spacing: space.partGap / 2) {
            phoneList(v)
            SlippedCard(v: v, calm: calm, width: listWidth, folds: true)
            TodayAlsoPart(v: v, study: studyItems(), stretches: stretches, go: go, folds: true)
            if !v.done.isEmpty { phoneDone(v) }
            Group {
                TomorrowCard(v: v, folds: true)
                if !DayLibrary.shared.finals.isEmpty || !DayLibrary.shared.asks.isEmpty { FinalsStrip(go: go, folds: true) }
            }
            .padding(.horizontal, space.colPad)
        }
    }

    /// a row under a fold's heading, which has the column's sides already
    private func phoneCalm(_ t: NexusTask) -> TaskRow.Calm {
        var c = calm(t)
        c.inset = 0
        c.short = true
        return c
    }

    /// To do: what is next first, with Start; Accept on a time Claude suggests; Add a task last
    private func phoneList(_ v: TodayPlan.Day) -> some View {
        let sugg = Dictionary(v.suggestions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let rows = PhoneToday.rows(v.byTime, next: v.next)
        let said = sum(v)
        return VStack(alignment: .leading, spacing: 0) {
            PhoneFold("To do", page: "today", id: "todo", count: said.isEmpty ? nil : said) {
                if rows.isEmpty { clear(anyDone: !v.done.isEmpty, side: 0) }
                ForEach(rows) { t in
                    TodayRow(task: t, v: v, suggestion: sugg[t.id], calm: phoneCalm(t), starts: t.id == v.next?.id)
                        .dropDestination(for: String.self) { ids, _ in drop(ids, before: t, v) }
                }
                addRow(v, side: 0)
            }
        }
        .padding(.horizontal, space.colPad)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-list")
    }

    private func phoneDone(_ v: TodayPlan.Day) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PhoneFold("Done", page: "today", id: "done", count: doneWords(v), startsOpen: false) {
                ForEach(v.done) { t in TodayRow(task: t, v: v, suggestion: nil, calm: phoneCalm(t)) }
            }
        }
        .padding(.horizontal, space.colPad)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-done")
    }

    private func doneWords(_ v: TodayPlan.Day) -> String {
        let est = v.done.reduce(0) { $0 + TodayPlan.minutes($1) }
        return "\(v.done.count) of \(v.done.count + v.list.count)" + (est > 0 ? " · \(TimeWords.dur(est))\(phone ? "" : " of planned work")" : "")
    }

    // MARK: the bar

    /// The date, its key dates, The day where that has no column, Plan with Claude, Add (not on the iPhone, whose floating + does it) and ⋯. On the iPhone and in a slim window the
    /// key dates are a line of their own under it.
    private func bar(_ v: TodayPlan.Day) -> some View {
        let named = barWidth >= 760
        return VStack(spacing: 0) {
            HStack(spacing: slim ? 4 : 10) {
                Text(slim ? "\(Self.weekday(v.today, short: true)) \(Self.dayMonth(v.today, short: true))" : "\(Self.weekday(v.today)) \(Self.dayMonth(v.today))")
                    .font(.nx(size: slim ? 26 : 20, .bold, display: true)).foregroundStyle(Kit.ink)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .layoutPriority(1)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("today-date")
                if slim { Spacer(minLength: 8) } else { KeyDatesBar(keys: v.keyDates, today: v.today, go: go).padding(.leading, 10) }
                if panes.restHidden {
                    Button { panes.showRest = true } label: { Label("The day", systemImage: "clock").lineLimit(1).fixedSize().frame(minHeight: space.tap) }
                        .buttonStyle(KitButtonStyle(kind: .plain))
                        .accessibilityHint("The day's hours")
                        .accessibilityIdentifier("today-day")
                }
                if !Device.isPhone && store.snapshot.isDataFolder {
                    Button { PlanWithClaude.shared.start(store, calendar: cal) } label: {
                        let words = PlanWithClaude.shared.running ? "Planning…" : "Plan with Claude"
                        if named { Label(words, systemImage: "sparkles") } else { Image(systemName: "sparkles").accessibilityLabel(words) }
                    }
                    .buttonStyle(.kitClaude).fixedSize()
                    .disabled(PlanWithClaude.shared.running || store.snapshot.readOnlyReason != nil)
                    .accessibilityIdentifier("plan-with-claude")
                }
                // (the iPhone's floating + does the same: a task for today)
                if !Device.isPhone && store.snapshot.isDataFolder {
                    Button { store.capture = .init(workstream: nil, parent: nil, plan: store.today) } label: {
                        if named { Label("Add", systemImage: "plus") } else { Image(systemName: "plus").accessibilityLabel("Add") }
                    }
                    .buttonStyle(.kitPrimary).fixedSize()
                    .frame(minHeight: space.tap)
                    .accessibilityIdentifier("today-add")
                }
                moreMenu
            }
            .padding(.leading, space.colPad).padding(.trailing, slim ? space.colPad - 8 : space.colPad - 4)
            .frame(minHeight: slim ? 48 : 54)
            if slim { KeyDatesBar(keys: v.keyDates, today: v.today, go: go).padding(.horizontal, space.colPad) }
            Kit.line.frame(height: 1)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { barWidth = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-bar")
    }

    @ViewBuilder
    private var moreChoices: some View {
        if store.snapshot.isDataFolder {
            Button { PagePushes.ask(.dayPage(store.today)) } label: { Label("Today’s page", systemImage: "square.and.pencil") }
                .accessibilityIdentifier("today-day-page")
        }
        Button { withAnimation(Kit.snap) { showEvents.toggle() } } label: {
            Label(showEvents ? "Hide events on the day" : "Show events on the day", systemImage: "calendar")
        }
        .accessibilityIdentifier("today-events")
        Button { ClaudeChatSession.open(looking: "Today") } label: { Label("Ask Claude about today", systemImage: "bubble.left.and.text.bubble.right") }
            .accessibilityIdentifier("today-ask")
    }

    private var moreMenu: some View {
        Menu { moreChoices } label: {
            Image(systemName: "ellipsis").font(.system(size: 15, weight: .medium)).foregroundStyle(Kit.ink)
                .frame(width: max(36, space.tap), height: max(36, space.tap)).contentShape(Rectangle())
        }
        .accessibilityLabel("More")
        .accessibilityIdentifier("today-more")
    }

    // MARK: the day as an arc (the iPhone's other Today)

    private var showsArc: Bool { arc && Device.isPhone }

    @ViewBuilder
    private func arcPage(_ v: TodayPlan.Day) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // (the iPhone's bar names the day)
            if !phone {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Self.weekday(v.today)).font(.nx(size: 30, .bold, display: true)).foregroundStyle(Kit.ink)
                    Text(Self.dayMonth(v.today)).font(.nx(size: 30, .bold, display: true)).foregroundStyle(Kit.faint)
                }
                .lineLimit(1).minimumScaleFactor(0.7)
            }
            DayArc(v: v)
            if PlanWithClaude.shared.run != nil { PlanWithClaudeButton(buttonShown: false) }
            InstallExpiryCard()
            MorningPlanCard()
            ShutdownStrip()
            ClassCard()
            WalletTodayLine(go: go)
            TripTodayLine(go: go)
            if let n = v.next { NextUpCard(task: n, v: v) }
        }
        .padding(.horizontal, space.colPad)
        list(v)
        if !v.done.isEmpty { done(v) }
        TodayAlsoPart(v: v, study: studyItems(), stretches: stretches, go: go)
        VStack(alignment: .leading, spacing: 30) {
            if !DayLibrary.shared.finals.isEmpty || !DayLibrary.shared.asks.isEmpty { FinalsStrip(go: go) }
            KeyDatesLine(keys: v.keyDates, today: v.today, go: go)
            DayCard(v: v, eventSheet: $eventSheet)
        }
        .padding(.horizontal, space.colPad)
        SlippedCard(v: v, calm: calm, width: listWidth)
        VStack(alignment: .leading, spacing: 30) { TomorrowCard(v: v); problems }.padding(.horizontal, space.colPad)
    }

    // MARK: what Study has due (Also today)

    private func studyItems() -> [StudyDue] {
        let lib = StudyLibrary.shared
        let now = StudyLibrary.now
        var seen = Set<String>()
        var out: [StudyDue] = []
        for s in lib.studies where !s.workstream.parked {
            seen.insert(s.workstream.id)
            var n = 0
            var decks: [String] = []
            for f in s.decks {
                let d = lib.counts(s, f, now: now)?.due ?? 0
                if d > 0 { n += d; decks.append(f.deck?.title ?? f.fileId) }
            }
            if let practice {
                guard let p = practice[s.workstream.id] else { continue }
                out.append(StudyDue(workstream: s.workstream, count: p.cards, decks: decks, practice: p.lines))
            } else if n > 0 {
                out.append(StudyDue(workstream: s.workstream, count: n, decks: decks))
            }
        }
        // a subject with practice due but no decks (only a bank or a practice page)
        for (id, p) in practice ?? [:] where !seen.contains(id) {
            if let w = store.snapshot.workstreams[id], !w.parked {
                out.append(StudyDue(workstream: w, count: p.cards, decks: [], practice: p.lines))
            }
        }
        return out + oralItems()
    }

    /// Spanish oral practice in each subject that has it (study/spanish/oral), with the days since the last oral (orals/ files are
    /// named from their day), as the laptop's From Study.
    private func oralItems() -> [StudyDue] {
        let fm = FileManager.default
        return store.snapshot.workstreams.values.sorted { $0.name < $1.name }.compactMap { w in
            guard !w.parked else { return nil }
            let oral = store.folder.appendingPathComponent(w.folder).appendingPathComponent("study/spanish/oral", isDirectory: true)
            var dir: ObjCBool = false
            guard fm.fileExists(atPath: oral.path, isDirectory: &dir), dir.boolValue else { return nil }
            let names = (try? fm.contentsOfDirectory(atPath: oral.appendingPathComponent("orals").path)) ?? []
            let last = names.filter { $0.count >= 10 && Days.isIso(String($0.prefix(10))) }.map { String($0.prefix(10)) }.max()
            return StudyDue(workstream: w, count: 0, decks: [], oral: true, lastDays: last.map { max(0, Days.between($0, store.today)) })
        }
    }

    // MARK: the list

    /// `picked` says a row can be the one open beside it: the row asks which
    private var calm: TaskRow.Calm {
        .init(byDay: true, wide: wide, timed: true, picked: store.taskInColumn(me) != nil, opening: { if store.taskColumns.contains(me) { store.takeTaskColumn(me) } })
    }
    private func calm(_ t: NexusTask) -> TaskRow.Calm {
        var c = calm
        c.picked = store.taskInColumn(me) == t.id
        return c
    }

    private func list(_ v: TodayPlan.Day) -> some View {
        let sugg = Dictionary(v.suggestions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let rows = v.byTime
        // a repeat is on the list on its days (NexusCore Planning.dayPlan)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                SectionHead(title: "To do today")
                Text(sum(v)).font(.nx(.subheadline)).foregroundStyle(Kit.faint).lineLimit(1).accessibilityIdentifier("today-sum")
            }
            .padding(.horizontal, space.colPad)
            .padding(.bottom, 4)
            if rows.isEmpty { clear(anyDone: !v.done.isEmpty, side: space.colPad) }
            ForEach(rows) { t in
                if t.id != rows.first?.id { CalmHairline(timed: wide) }
                TodayRow(task: t, v: v, suggestion: sugg[t.id], calm: calm(t))
                    .dropDestination(for: String.self) { ids, _ in drop(ids, before: t, v) }
            }
            addRow(v, side: space.colPad)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-list")
    }

    /// "8, about 6h 55m", and the time tracked today on every device (TimeTracker) once there is a minute of it
    private func sum(_ v: TodayPlan.Day) -> String {
        let left = v.list.count, tracked = TimeLog.daySeconds(TimeTracker.shared.entries, store.today)
        let said = left > 0 ? "\(left)" + (v.estLeft > 0 ? ", about \(TimeWords.dur(v.estLeft))" : "") : v.done.isEmpty ? "" : "all done"
        return [said, tracked >= 60 ? "\(TimeLog.spent(tracked)) tracked" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func done(_ v: TodayPlan.Day) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHead(title: "Done today", note: doneWords(v))
                .padding(.horizontal, space.colPad).padding(.bottom, 4)
            ForEach(v.done) { t in
                if t.id != v.done.first?.id { CalmHairline(timed: wide) }
                TodayRow(task: t, v: v, suggestion: nil, calm: calm(t))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-done")
    }

    /// Nothing left on the list: said where the rows would be.
    private func clear(anyDone: Bool, side: CGFloat) -> some View {
        HStack(spacing: 12) {
            Image(systemName: anyDone ? "checkmark" : "sun.max").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.accent)
                .frame(width: 38, height: 38)
                .background(Kit.accentWash, in: Circle())
            Text(anyDone ? "Everything on today's list is done." : "Nothing planned for today. Plan something from the Planner, or add a task.")
                .font(.nx(.callout)).foregroundStyle(Kit.muted)
        }
        .padding(.horizontal, side).padding(.vertical, 12)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("today-clear")
    }

    private func addRow(_ v: TodayPlan.Day, side: CGFloat) -> some View {
        HStack(spacing: FramedLine.gap) {
            Image(systemName: "plus").foregroundStyle(Kit.muted).frame(width: FramedLine.mark)
            TextField("Add a task", text: $adding)
                .font(.nx(size: 15.5))
                .focused($addFocused)
                .submitLabel(.done)
                .onSubmit(add)
                .accessibilityIdentifier("today-add-task")
            if !adding.isEmpty { Text("Return to add").font(.nx(.footnote)).foregroundStyle(Kit.faint) }
        }
        .padding(.leading, side + (wide ? TaskRow.Calm.times * unit : 0)).padding(.trailing, side)
        .frame(minHeight: space.row)
        .contentShape(Rectangle())
        .onTapGesture { addFocused = true }
        // a task dropped here goes to the end of your list
        .dropDestination(for: String.self) { ids, _ in drop(ids, before: nil, v) }
    }

    private func add() {
        let t = adding.trimmingCharacters(in: .whitespaces)
        adding = ""
        guard !t.isEmpty else { return }
        store.add(title: t, workstream: QuickAdd.home(t, store: store), plan: [PlanEntry(day: store.today)])
    }

    /// A task dropped on the list: before `target` (nil: the end) in your order. A timed one loses its time; one from another day
    /// (Slipped, Tomorrow) is planned today.
    private func drop(_ ids: [String], before target: NexusTask?, _ v: TodayPlan.Day) -> Bool {
        guard let id = ids.first, let t = store.task(id), store.canEdit(t), id != target?.id else { return false }
        let today = v.today
        if !t.plannedDays.contains(today) {
            let from = t.plannedDays.filter { $0 < today }.max() ?? (t.plannedDays.contains(Days.add(today, 1)) ? Days.add(today, 1) : nil)
            store.move(t, from: from, to: today)
        } else if t.time(on: today) != nil {
            store.setTime(t, on: today, nil)
        }
        var keys = v.order(without: id)
        // (on one with a time: before all that have none)
        let at = target.map { tg in keys.firstIndex(of: tg.id) ?? 0 } ?? keys.count
        keys.insert(id, at: at)
        withAnimation(Kit.spring) { store.setDayOrder(today, keys) }
        return true
    }

    @ViewBuilder
    private var problems: some View {
        if store.snapshot.problems.count > 0 {
            Card(title: "Things to check", count: store.snapshot.problems.count, icon: "exclamationmark.triangle") {
                ForEach(store.snapshot.problems) { pr in
                    Text("\(pr.file): \(pr.message)").font(.nx(.caption)).foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: words

    static func weekday(_ iso: String, short: Bool = false) -> String {
        guard let d = Days.date(iso) else { return iso }
        let f = DateFormatter(); f.dateFormat = short ? "EEE" : "EEEE"
        return f.string(from: d)
    }

    static func dayMonth(_ iso: String, short: Bool = false) -> String {
        guard let d = Days.date(iso) else { return iso }
        let f = DateFormatter(); f.dateFormat = short ? "d MMM" : "d MMMM"
        return f.string(from: d)
    }
}

/// The device's calendar events Today and its day card draw (when Today shows events and Nexus may read the calendars).
/// The same event in two calendars (a school account added twice) is drawn once.
enum TodayEvents {
    /// `past`: minutes after midnight the day runs on (Today's hours go to the app's 4 am end of day), so the next morning's early
    /// events show below 12 am, as minutes past 24:00.
    static func spans(_ cal: CalendarStore, _ day: String, past: Int = 0) -> [(start: Int, end: Int, event: CalEvent)] {
        guard cal.eventsOnPlan else { return [] }
        var seen = Set<String>()
        var ids = Set<String>()
        let next = Days.add(day, 1)
        let all = (cal.events(on: day) + (past > 0 ? cal.events(on: next) : [])).filter { !$0.allDay && ids.insert($0.id).inserted }
        return all.compactMap { e -> (start: Int, end: Int, event: CalEvent)? in
            if past > 0, let d0 = Days.date(day) {
                let a = Int((e.start.timeIntervalSince(d0) / 60).rounded(.down)), b = Int((e.end.timeIntervalSince(d0) / 60).rounded(.up))
                let s = max(a, 0), t = min(b, 24 * 60 + past)
                guard s < t || (a == b && a >= 0 && a < 24 * 60 + past) else { return nil }
                return (s, max(t, s + 15), e)
            }
            return DayLayout.clip(start: e.start, end: e.end, day: day).map { ($0.start, max($0.end, $0.start + 15), e) }
        }
        .filter { seen.insert("\($0.0) \($0.1) \($0.2.title)").inserted }
    }

    static func allDay(_ cal: CalendarStore, _ day: String) -> [CalEvent] {
        guard cal.eventsOnPlan else { return [] }
        return cal.events(on: day).filter(\.allDay)
    }
}

private struct BareCardKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// a Card opened under a row that already says its name (Home's Needs you): its content alone, with no head and no surface
    var bareCard: Bool {
        get { self[BareCardKey.self] }
        set { self[BareCardKey.self] = newValue }
    }
}

/// A rounded group of rows with a small header: the iPad's version of the laptop's panels.
struct Card<Content: View>: View {
    var title: String
    var count: Int?
    var icon: String?
    @ViewBuilder var content: Content
    @Environment(\.bareCard) private var bare

    var body: some View {
        if bare {
            VStack(alignment: .leading, spacing: 6) { content }.frame(maxWidth: .infinity, alignment: .leading)
        } else {
            whole
        }
    }

    private var whole: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).foregroundStyle(.secondary) }
                Text(title).font(.nx(.headline))
                if let count, count > 0 { Text("\(count)").font(.nx(.subheadline)).foregroundStyle(.secondary) }
                Spacer()
            }
            .padding(.bottom, 4)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 16))
    }
}

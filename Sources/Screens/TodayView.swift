import SwiftUI
import NexusCore

/// Today, as the new laptop app has it (switch-over step 4, Nov 20 2026; nexus `desktop/src/screens/Today.tsx`): Key dates and From
/// Study at the top, Next up, your list beside the day's hours, then Slipped and a look at tomorrow. The list is in the one day order
/// (NexusCore DayOrder, synced in `nexus-day-order.yaml`): drag a row onto another to put it there, onto the day to give it a time,
/// and a timed block back onto the list to take the time off. The sums are NexusCore TodayPlan's, the same as the laptop's.
/// Wide (the iPad) the parts sit side by side; narrow (the iPhone, the iPad in a third) they stack.
struct TodayView: View {
    var go: (Screen) -> Void = { _ in }
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @State private var eventSheet: EventSheet?
    @State private var adding = ""
    /// Today's This week fold, closed until opened
    @State private var sometimeOpen = false
    @FocusState private var addFocused: Bool
    /// the iPhone's other Today: the day as an arc, then what's next and the list, the dates after them (DayArc.swift; off until he picks it)
    @AppStorage("todayArc") private var arc = false
    /// every subject's practice due, the laptop's one list (`practiceDue`); nil until read
    @State private var practice: [String: PracticeDue]?
    /// what he is working on over some days (Sources/Calendar/Stretches.swift)
    @State private var stretches = StretchBoard()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { tl in
            GeometryReader { geo in
                let wide = geo.size.width > 820
                let v = day(at: tl.date)
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        if arc && Device.isPhone {
                            arcPage(v)
                        } else {
                            // (a Group: the stack is at ten parts)
                            Group {
                                header(v, wide: wide)
                                workingOn
                                // this install stops in 2 days or less: reinstall it from the G14 (Sources/Common/ThisInstall.swift)
                                InstallExpiryCard()
                            }
                            // your day (Sources/Screens/YourDay.swift): the morning plan, the evening shutdown, the finals' countdown
                            MorningPlanCard()
                            // the evening strip, and today's habits as small rings with their names (Sources/Habits/TodayHabits.swift)
                            Group {
                                ShutdownStrip()
                                TodayHabitsStrip(go: go)
                            }
                            if !DayLibrary.shared.finals.isEmpty || !DayLibrary.shared.asks.isEmpty { FinalsStrip(go: go) }
                            top(v, wide: wide)
                            ClassCard()
                            Group {
                                if let n = v.next { NextUpCard(task: n, v: v) }
                                // what Learn, WhatsApp and Mail want today (AlsoUpNext.swift)
                                if !AlsoUpNextLibrary.shared.rows.isEmpty { AlsoUpNextCard() }
                            }
                            middle(v, wide: wide)
                            bottom(v, wide: wide)
                        }
                        problems
                    }
                    .padding(.horizontal, wide ? 32 : 16)
                    .padding(.top, 8)
                    .padding(.bottom, 90)
                    .frame(maxWidth: 1240)
                    .frame(maxWidth: .infinity)
                }
                .refreshable { store.reload(); await AlsoUpNextLibrary.shared.load(store) }
                .task(id: store.today) { await DayLibrary.shared.load(store) }
                // today's habits: read again when the folder changes (a tick on the iPhone, a timer, a new day)
                .task(id: "habits-\(store.today)-\(store.snapshot.loadedAt.timeIntervalSince1970)") { await TodayHabitsLibrary.shared.load(store) }
                // Also up next: once a day (and on pull to refresh), never on every folder change: the whole-day
                // `today` read held the core while a write waited on it (YourDayTests.testPaperDay, train 8 run 2)
                .task(id: "alsonext-\(store.today)") { await AlsoUpNextLibrary.shared.load(store) }
                // the class card's minute (ClassCard.swift): Next class turns into In class now by itself
                .task(id: Int(tl.date.timeIntervalSince1970 / 60)) { await DayLibrary.shared.refreshSchool(store) }
            }
        }
        .background(Kit.page)
        .navigationTitle("Today")
        .navigationBarTitleDisplayMode(.inline)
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
        }
    }

    /// The day's sums at `date`: the device's calendars give the events (when Today shows them).
    private func day(at date: Date) -> TodayPlan.Day {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let now = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let spans = { (d: String) in TodayEvents.spans(cal, d).map { TodayPlan.Span($0.start, $0.end) } }
        return TodayPlan.day(store.planning, now: now, events: spans)
    }

    // MARK: the day as an arc (the iPhone's other Today)

    @ViewBuilder
    private func arcPage(_ v: TodayPlan.Day) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Self.weekday(v.today)).font(.nx(size: 30, .bold, display: true)).foregroundStyle(Kit.ink)
                Text(Self.dayMonth(v.today)).font(.nx(size: 30, .bold, display: true)).foregroundStyle(Kit.faint)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            DayArc(v: v)
            if PlanWithClaude.shared.run != nil { PlanWithClaudeButton(buttonShown: false) }
        }
        Group {
            workingOn
            InstallExpiryCard()
            MorningPlanCard()
            ShutdownStrip()
            ClassCard()
            if let n = v.next { NextUpCard(task: n, v: v) }
            list(v)
            TodayHabitsStrip(go: go)
        }
        Group {
            if !DayLibrary.shared.finals.isEmpty || !DayLibrary.shared.asks.isEmpty { FinalsStrip(go: go) }
            top(v, wide: false)
            if !AlsoUpNextLibrary.shared.rows.isEmpty { AlsoUpNextCard() }
            DayCard(v: v, eventSheet: $eventSheet)
            bottom(v, wide: false)
        }
    }

    // MARK: the header

    /// What is on over these days, and what ended in the last three and isn't marked done; nothing when there is none.
    @ViewBuilder
    private var workingOn: some View {
        let rows: [Stretch] = Stretches.onToday(stretches.base, today: store.today)
        if !rows.isEmpty { StretchLines(board: stretches, rows: rows, today: store.today) }
    }

    @ViewBuilder
    private func header(_ v: TodayPlan.Day, wide: Bool) -> some View {
        let timedEvents = TodayEvents.spans(cal, v.today).count
        VStack(alignment: .leading, spacing: 6) {
            Text(Self.weekday(v.today))
                .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
            HStack(alignment: .firstTextBaseline) {
                Text(Self.dayMonth(v.today)).font(.nx(size: wide ? 40 : 32, .bold, display: true)).foregroundStyle(Kit.ink)
                Spacer()
                if !Device.isPhone && store.snapshot.isDataFolder {
                    HStack(spacing: 8) {
                        Button { PlanWithClaude.shared.start(store, calendar: cal) } label: {
                            Label(PlanWithClaude.shared.running ? "Planning…" : "Plan my day", systemImage: "sparkles")
                        }
                        .buttonStyle(.kitClaude)
                        .disabled(PlanWithClaude.shared.running || store.snapshot.readOnlyReason != nil)
                        .accessibilityIdentifier("plan-with-claude")
                        Button { store.capture = .init(workstream: nil, parent: nil, plan: store.today) } label: { Label("Add", systemImage: "plus") }
                            .buttonStyle(.kitPrimary)
                            .accessibilityIdentifier("today-add")
                    }
                }
            }
            summary(v, events: timedEvents)
                .font(.nx(.body)).foregroundStyle(Kit.ink)
                .accessibilityIdentifier("today-sum")
            if PlanWithClaude.shared.run != nil { PlanWithClaudeButton(buttonShown: false).padding(.top, 6) }
        }
    }

    private func summary(_ v: TodayPlan.Day, events: Int) -> Text {
        let left = v.list.count
        let first = left > 0 ? Text("\(left) to do").bold() + Text(v.estLeft > 0 ? ", about \(TimeWords.about(v.estLeft)). " : ". ")
                             : Text("Nothing left for today. ").bold()
        // time tracked today on every device (TimeTracker), once there is a minute of it
        let tracked = TimeLog.daySeconds(TimeTracker.shared.entries, store.today)
        return first + Text(v.freeLeft > 0 ? "You have about \(TimeWords.about(v.freeLeft)) free\(events > 0 ? " between classes" : "")."
                                           : "No free time left today.")
            + Text(tracked >= 60 ? " \(TimeLog.spent(tracked)) tracked." : "").foregroundColor(Kit.muted)
    }

    // MARK: Key dates and From Study

    @ViewBuilder
    private func top(_ v: TodayPlan.Day, wide: Bool) -> some View {
        let keys = VStack(alignment: .leading, spacing: 10) {
            SectionHead(title: "Key dates", note: "starred, soonest first")
            if v.keyDates.isEmpty {
                QuietCard(text: "No starred deadlines. Star a task with a deadline to count down to it here.")
            } else {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(v.keyDates.prefix(2), id: \.task.id) { k in KeyDateCard(k: k) }
                }
                // as tall as their words: stretched to the column beside them they stood half empty
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        let items = studyItems()
        let study = VStack(alignment: .leading, spacing: 10) {
            SectionHead(title: "From Study")
            if items.isEmpty {
                QuietCard(text: "Nothing due from Study today.")
            } else {
                // up to two subjects' cards, and every oral reminder
                ForEach(Array(items.filter { !$0.oral }.prefix(2)) + items.filter(\.oral)) { s in StudyDueCard(item: s) { go(s.oral ? .oralPage(s.workstream.id) : .studyPage(s.workstream.id)) } }
            }
        }
        if wide {
            HStack(alignment: .top, spacing: 24) {
                keys.frame(maxWidth: .infinity, alignment: .leading)
                study.frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            keys
            study
        }
    }

    /// Each subject's practice due, as the laptop's From Study: the one list (`practiceDue`: its mistakes to redo, questions to
    /// review later, cards due) once read, with the decks named here; until then, the cards due counted here.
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

    // MARK: your list and the day

    @ViewBuilder
    private func middle(_ v: TodayPlan.Day, wide: Bool) -> some View {
        if wide {
            HStack(alignment: .top, spacing: 24) {
                list(v).frame(maxWidth: .infinity, alignment: .leading)
                DayCard(v: v, eventSheet: $eventSheet).frame(width: 380)
            }
        } else {
            list(v)
            DayCard(v: v, eventSheet: $eventSheet)
        }
    }

    private func list(_ v: TodayPlan.Day) -> some View {
        let sugg = Dictionary(v.suggestions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // a repeat is on the list on its days (NexusCore Planning.dayPlan), with its rule as its note
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Today's list").font(.nx(size: 22, .bold, display: true)).foregroundStyle(Kit.ink)
                Text("\(v.list.count) left · your order").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                Spacer(minLength: 0)
                if !Device.isPhone { Text("drag onto the day").font(.nx(.footnote)).foregroundStyle(Kit.faint).lineLimit(1) }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
            ForEach(v.list) { t in
                Rectangle().fill(Kit.line).frame(height: 1)
                TodayRow(task: t, v: v, suggestion: sugg[t.id], repeating: t.every != nil)
                    .dropDestination(for: String.self) { ids, _ in drop(ids, before: t, v) }
            }
            Rectangle().fill(Kit.line).frame(height: 1)
            addRow(v)
            if !v.dueFromOthers.isEmpty { dueFromOthers(v.dueFromOthers) }
            if !v.sometime.isEmpty { thisWeek(v) }
            ForEach(v.done) { t in
                Rectangle().fill(Kit.line).frame(height: 1)
                TodayRow(task: t, v: v, suggestion: nil)
            }
            Rectangle().fill(Kit.line).frame(height: 1)
            if v.list.isEmpty && v.done.isEmpty {
                Text("Nothing planned for today. Plan something from the Planner, or add a task.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted).padding(.horizontal, 44).padding(.vertical, 16)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-list")
    }

    /// Planned for this week or this month, no day yet (TodayPlan.Day.sometime; the laptop's Today.tsx ThisWeek): a quiet fold
    /// under the list, closed until opened, each row with Today and Tomorrow; last week's or month's say so in amber.
    private func thisWeek(_ v: TodayPlan.Day) -> some View {
        let weeks = v.sometime.filter { $0.sometime.flatMap(Sometime.read)?.week == true }.count
        let head = weeks == v.sometime.count ? "This week" : weeks > 0 ? "This week and month" : "This month"
        return VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(Kit.line).frame(height: 1)
            Button {
                withAnimation(.easeOut(duration: 0.15)) { sometimeOpen.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: sometimeOpen ? "chevron.down" : "chevron.right").font(.nx(.caption))
                    Text("\(head): \(v.sometime.count) with no day yet").font(.nx(.footnote))
                }
                .foregroundStyle(Kit.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("sometime-toggle")
            if sometimeOpen {
                ForEach(v.sometime) { t in
                    let st = t.sometime.flatMap { Sometime.info($0, today: v.today) }
                    HStack(spacing: 8) {
                        Button { store.open(t) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.title).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1)
                                spanLine(t, st).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        Button("Today") { store.plan(t, on: v.today) }.buttonStyle(KitButtonStyle(kind: .plain, small: true)).accessibilityIdentifier("sometime-today")
                        if !t.plannedDays.contains(Days.add(v.today, 1)) {
                            Button("Tomorrow") { store.plan(t, on: Days.add(v.today, 1)) }.buttonStyle(KitButtonStyle(kind: .plain, small: true))
                        }
                    }
                    .padding(.leading, 34).padding(.trailing, 12).padding(.vertical, 6)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("sometime-row")
                }
            }
        }
        .padding(.bottom, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sometime")
    }

    /// "Physics · this week", the span in amber once it has passed (kept out of the fold's builder for the type checker)
    private func spanLine(_ t: NexusTask, _ st: Sometime.Info?) -> Text {
        let passed: Bool = st?.state == "passed"
        let span: String = (st?.label ?? "").lowercased()
        let head: Text = Text(store.workstreamName(t) + " · ")
        return head + Text(span).foregroundColor(passed ? Theme.soon : Kit.muted)
    }

    /// Promises due today that someone else owes him (NexusCore Planning.dueFromOthers, the laptop's Today.tsx DueFromOthers):
    /// theirs, so one quiet line under the list, each opening its task, never a row of his own.
    private func dueFromOthers(_ xs: [NexusTask]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Rectangle().fill(Kit.line).frame(height: 1)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "clock").font(.nx(.caption)).foregroundStyle(Kit.faint)
                Text("Due from others today:").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            ForEach(xs) { t in
                Button {
                    store.open(t)
                } label: {
                    Text(TodayPlan.otherWords(t)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                }
                .buttonStyle(.plain)
                .padding(.leading, 34)
                .accessibilityIdentifier("today-due-other")
            }
        }
        .padding(.bottom, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-due-others")
    }

    private func addRow(_ v: TodayPlan.Day) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "plus").foregroundStyle(Kit.muted).frame(width: 22)
            TextField("Add a task", text: $adding)
                .font(.nx(.body))
                .focused($addFocused)
                .submitLabel(.done)
                .onSubmit(add)
                .accessibilityIdentifier("today-add-task")
            if !adding.isEmpty { Text("Return to add").font(.nx(.footnote)).foregroundStyle(Kit.faint) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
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
        var keys = v.list.filter { v.time($0) == nil && $0.id != id }.map(\.id)
        let at = target.flatMap { tg in keys.firstIndex(of: tg.id) } ?? keys.count
        keys.insert(id, at: at)
        withAnimation(Kit.spring) { store.setDayOrder(today, keys) }
        return true
    }

    // MARK: Slipped and tomorrow

    @ViewBuilder
    private func bottom(_ v: TodayPlan.Day, wide: Bool) -> some View {
        if wide {
            HStack(alignment: .top, spacing: 24) {
                SlippedCard(v: v).frame(maxWidth: .infinity, alignment: .leading)
                TomorrowCard(v: v).frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            SlippedCard(v: v)
            TomorrowCard(v: v)
        }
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

    static func dayMonth(_ iso: String) -> String {
        guard let d = Days.date(iso) else { return iso }
        let f = DateFormatter(); f.dateFormat = "d MMMM"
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

/// A rounded group of rows with a small header: the iPad's version of the laptop's panels.
struct Card<Content: View>: View {
    var title: String
    var count: Int?
    var icon: String?
    @ViewBuilder var content: Content

    var body: some View {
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

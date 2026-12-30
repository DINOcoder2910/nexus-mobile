import NexusCore
import SwiftUI

/// The evening shutdown on the iPad and iPhone (Dec 4 2026; a sky since Dec 23, choices since Dec 28; the laptop's Shutdown.tsx). The
/// sky is the head: what was done as stars, Talk it through, Close the day and a box for what is on his mind. Under it what is still
/// open and what is left from earlier days, each with Today, Tomorrow or Pick already set to a good guess, beside tomorrow in its
/// order and what was done; one under the other where it is narrow. Nothing moves until Close the day, which puts each where it stands
/// and closes the day on this device; one Undo takes all of it back. It opens from the evening strip on Today and Home, Today's
/// Tomorrow card and Go anywhere. The parts are EveningParts.swift; the rules NexusCore's EveningPlan.swift, DoneStars.swift and
/// ShutdownCarry.swift.
struct EveningShutdownSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @Environment(\.dismiss) private var dismiss
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var width: CGFloat = 0
    @State private var mind = ""
    @State private var kept: [String] = []
    @State private var reviewing = false
    @State private var opened: TaskOver?
    @State private var talk = 0
    @State private var talked = false

    /// from this width tomorrow stands beside what is open
    private static let twoColumns: CGFloat = 760
    private static let checkIn = "evening-check-in"

    private var evening: EveningChoices { EveningChoices.shared }

    /// The evening line on Today's Tomorrow card shows from 9 pm until the day is closed here.
    @MainActor static func due(today: String, now: Date = Date()) -> Bool {
        Calendar.current.component(.hour, from: now) >= 21 && !DayLibrary.shared.closed(on: today)
    }

    var body: some View {
        let e = Evening(store: store, cal: cal, choices: evening.choices)
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        sky(e)
                        EveningCheckIn(day: e.today, left: e.left.map(\.task.text), begun: talk, onHad: { talked = $0 })
                            .padding(.horizontal, space.colPad)
                            .id(Self.checkIn)
                        columns(e)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                }
                .onChange(of: talk) { withAnimation(still ? nil : Kit.spring) { proxy.scrollTo(Self.checkIn, anchor: .center) } }
            }
            .background(Kit.page)
            // the sky says it in large: the bar keeps the name for VoiceOver and shows only its buttons
            .navigationTitle("Evening shutdown")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { bar(closed: e.closed) }
            .sheet(isPresented: $reviewing) { WeeklyReviewSheet(leaving: { dismiss() }) }
            .sheet(item: $opened) { t in TaskDetailView(taskId: t.id) }
        }
        // (the review and an opened task show their own: the same words stood here again behind them)
        .modifier(SheetUndoBar(covered: opened != nil || reviewing))
        .task { await AlsoUpNextLibrary.shared.load(store) }
        .task(id: e.wantFits) { await evening.findRoom(e.wantFits, store: store) }
        .onAppear { evening.begin(store) }
        .onChange(of: store.today) { evening.begin(store) }
        .skySheet()
    }

    @ToolbarContentBuilder
    private func bar(closed: Bool) -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button(closed ? "Done" : "Not yet") { keep(); dismiss() }.accessibilityIdentifier("shutdown-leave") }
        ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
        ToolbarItem(placement: .primaryAction) {
            Button { reviewing = true } label: { Text("Weekly review") }
                .accessibilityIdentifier("shutdown-review")
        }
    }

    private func open(_ id: String) { if store.task(id) != nil { opened = TaskOver(id: id) } }

    private func sky(_ e: Evening) -> some View {
        EveningSky(e: e, width: width, talked: talked, moved: evening.record.said(today: e.today), talk: { talk += 1 }, close: { close(e) },
                   reopen: reopen, undo: undo) {
            EveningMind(text: $mind, kept: kept, stacked: width < 500, keep: keep)
        }
    }

    // MARK: the columns

    @ViewBuilder
    private func columns(_ e: Evening) -> some View {
        if width >= Self.twoColumns {
            let left: CGFloat = (width * 0.57).rounded()
            HStack(alignment: .top, spacing: 0) {
                openColumn(e, width: left).frame(width: left)
                dayColumn(e).frame(maxWidth: .infinity)
            }
            .overlay(alignment: .topLeading) {
                Rectangle().fill(Kit.line).frame(width: 1).offset(x: left).allowsHitTesting(false).accessibilityHidden(true)
            }
        } else {
            openColumn(e, width: width)
            dayColumn(e)
        }
    }

    private var phone: Bool { Device.isPhone && across == .compact }

    private func openColumn(_ e: Evening, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: phone ? 8 : space.partGap) {
            if !e.closed, let said = evening.record.said(today: e.today) { MovedLine(said: said, ink: Kit.ink, undo: undo) }
            if e.left.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    SectionHead(title: "Still open")
                    Text("Everything you planned for today is done or moved.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                part("Still open", e.left, earlier: false, e, width: width)
            }
            if !e.slipped.isEmpty { part("From earlier days", e.slipped, earlier: true, e, width: width) }
            if !AlsoUpNextLibrary.shared.rows.isEmpty { AlsoUpNextCard(title: "Still waiting from today", leaving: { dismiss() }) }
        }
        .padding(.horizontal, space.colPad).padding(.vertical, phone ? 8 : space.partGap)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shutdown-open-list")
    }

    private func part(_ title: String, _ rows: [EveningPlan.Row], earlier: Bool, _ e: Evening, width: CGFloat) -> some View {
        let bulk: EveningPlan.Bulk? = e.closed || e.readOnly ? nil : EveningPlan.bulk(rows, earlier: earlier, choices: evening.choices, today: e.today)
        let all = Group {
            if let bulk {
                Button { evening.choices.set(bulk.rows, bulk.put) } label: { Text(bulk.words).foregroundStyle(Kit.muted).lineLimit(1).frame(minHeight: space.tap) }
                    .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                    .accessibilityLabel("\(title): \(bulk.words)")
                    .accessibilityIdentifier(earlier ? "shutdown-earlier-all" : "shutdown-today-all")
            }
        }
        return VStack(alignment: .leading, spacing: phone ? 0 : 4) {
            PagePart(title, page: "shutdown", id: earlier ? "earlier" : "today", count: "\(rows.count)", startsOpen: true) {
                HStack(alignment: .center, spacing: 8) {
                    SectionHead(title: title, note: "\(rows.count)")
                    Spacer(minLength: 8)
                    all
                }
                .frame(minHeight: space.tap)
            } content: {
            if phone { all }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                    if i > 0 { Divider().padding(.leading, 34) }
                    EveningRow(row: r, today: e.today, put: e.put(r, evening.choices), beside: width >= 540, readOnly: e.readOnly,
                               onPut: { put(r, $0, e) }, open: open)
                }
            }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(earlier ? "shutdown-earlier" : "shutdown-today")
    }

    private func dayColumn(_ e: Evening) -> some View {
        VStack(alignment: .leading, spacing: phone ? 8 : space.partGap) {
            EveningTomorrow(e: e, open: open)
            VStack(alignment: .leading, spacing: phone ? 0 : 6) {
                PagePart("Done today", page: "shutdown", id: "done", count: "\(e.done.count)", startsOpen: true) {
                    SectionHead(title: "Done today", note: e.done.isEmpty ? nil : "\(e.done.count)").frame(minHeight: space.tap)
                } content: {
                if e.done.isEmpty {
                    Text(DoneStars.nothing(week: e.weekDone)).font(.nx(.callout)).foregroundStyle(Kit.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("shutdown-none")
                } else {
                    DoneNames(items: e.done, ink: Kit.ink, open: open)
                }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("shutdown-done")
            if let w = e.week {
                Text("This week so far: \(w)").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("shutdown-week")
            }
        }
        .padding(.horizontal, space.colPad).padding(.vertical, phone ? 8 : space.partGap)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: closing the day

    /// A choice: kept until the day closes, or once it is closed done at once.
    private func put(_ r: EveningPlan.Row, _ put: DayPut, _ e: Evening) {
        guard e.closed else { evening.choices.set([r], put); return }
        guard let m = EveningPlan.move(r, to: put, today: e.today) else { return }
        withAnimation(Kit.spring) { _ = evening.write([m], store) }
    }

    private func close(_ e: Evening) {
        keep()
        let moves: [EveningPlan.Move] = e.readOnly ? [] : EveningPlan.closing(e.left + e.slipped, choices: evening.choices, today: e.today)
        // a plan that couldn't be written leaves the day open, with everything as it was
        guard moves.isEmpty || evening.write(moves, store) else {
            store.toast = .init(message: "Nexus couldn't move your tasks, so the day is still open")
            return
        }
        withAnimation(still ? nil : .easeInOut(duration: 0.6)) { DayLibrary.shared.closeDay(store) }
        guard let said = EveningPlan.said(moves.map(\.put), today: e.today) else {
            store.toast = .init(message: "Day closed. See you tomorrow.")
            return
        }
        let folder: NexusStore = store
        store.toast = .init(message: "Day closed. \(said).", action: .init(label: "Undo", testId: "shutdown-toast-undo") { EveningChoices.shared.undo(folder) })
    }

    private func reopen() {
        withAnimation(still ? nil : .easeInOut(duration: 0.6)) { DayLibrary.shared.closeDay(store, undo: true) }
    }

    private func undo() { withAnimation(still ? nil : .easeInOut(duration: 0.6)) { evening.undo(store) } }

    // MARK: on your mind

    private func keep() {
        let m = mind.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !m.isEmpty else { return }
        let home: String? = QuickAdd.home(m, store: store)
        guard store.add(title: m, workstream: home) != nil else { return }
        mind = ""
        kept.append("\(m) · \(store.workstream(home)?.name ?? "your Inbox")")
    }
}

/// Tonight's choices and what closing the day moved, kept while he looks elsewhere and comes back (the laptop's `made`), so the Undo
/// under the words at the foot still works once the sheet is gone.
@MainActor @Observable
final class EveningChoices {
    static let shared = EveningChoices()
    var choices = EveningPlan.Choices()
    private(set) var record = EveningPlan.Record()
    @ObservationIgnored private var evening = ""

    /// A new day, or another folder, starts afresh.
    func begin(_ store: NexusStore) {
        let now: String = store.today + " " + store.folder.path
        guard now != evening else { return }
        evening = now
        choices = .init()
        record = .init()
    }

    /// Writes the plans as one step and keeps the way back.
    func write(_ moves: [EveningPlan.Move], _ store: NexusStore) -> Bool {
        let plans: [(task: NexusTask, plan: [PlanEntry])] = moves.compactMap { m in store.task(m.id).map { (task: $0, plan: m.after) } }
        let words: String = EveningPlan.said(moves.map(\.put), today: store.today) ?? ""
        guard !plans.isEmpty, store.setPlans(plans, message: words) else { return false }
        record.add(moves)
        return true
    }

    /// Everything the evening moved goes back to the plan it had, and the day is open again.
    func undo(_ store: NexusStore) {
        let back = record.back { store.task($0)?.plan }
        let plans: [(task: NexusTask, plan: [PlanEntry])] = back.compactMap { b in store.task(b.id).map { (task: $0, plan: b.plan) } }
        guard plans.isEmpty || store.setPlans(plans, message: "Put back") else { return }
        record = .init()
        if DayLibrary.shared.closed(on: store.today) { DayLibrary.shared.closeDay(store, undo: true) }
        store.toast = .init(message: "Everything is back where it was")
    }

    /// A day with room before the deadline for each long task left from an earlier day (the backend's `planFit`, as the Weekly review's
    /// Plan it). It only changes a guess, never a choice he made.
    func findRoom(_ ids: [String], store: NexusStore) async {
        let folder = store.folder
        for id in ids where choices.fits[id] == nil {
            let got = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("planFit", [("id", .string(id))], folder: folder) }.value
            if Task.isCancelled { return }
            if let day = got?["day"]?.string { choices.fits[id] = day }
        }
    }
}

/// The evening worked out from the folder, this device's calendars and tonight's choices, so a tick or a choice here shows at once.
struct Evening {
    let today: String
    let tomorrow: String
    let closed: Bool
    let closedAt: Int?
    let readOnly: Bool
    let done: [DoneStars.Star]
    /// open on today's plan, what is due today first
    let left: [EveningPlan.Row]
    /// open from earlier days
    let slipped: [EveningPlan.Row]
    /// tomorrow in its order, with what tonight sends there, and its colours by line
    let slots: [EveningPlan.Slot]
    let eventColors: [Color]
    /// "starts at 9am, 10h planned of 9h free"
    let head: String
    let starts: String
    let week: String?
    let weekDone: Int

    @MainActor init(store: NexusStore, cal: CalendarStore, choices: EveningPlan.Choices) {
        let p = store.planning, day = store.today
        let after = Days.add(day, 1)
        let plan = TodayPlan.day(p, now: HomeClock.minute(Date()), events: { d in TodayEvents.spans(cal, d).map { TodayPlan.Span($0.start, $0.end) } })
        let open: [NexusTask] = ShutdownCarry.dueFirst(plan.list.filter(\.hasId), today: day) { $0.due }
        let ids = Set(open.map(\.id))
        let mine: [EveningPlan.Row] = open.map { EveningPlan.Row($0, today: day, canEdit: store.canEdit($0)) }
        let old: [EveningPlan.Row] = plan.slipped.filter { $0.task.hasId && !ids.contains($0.task.id) }
            .map { EveningPlan.Row($0.task, today: day, was: $0.was, late: $0.late, canEdit: store.canEdit($0.task)) }
        let all: [NexusTask] = store.snapshot.order.compactMap { store.snapshot.tasks[$0] }
        let shut: Bool = DayLibrary.shared.closed(on: day)
        let locked: Bool = store.snapshot.readOnlyReason != nil
        let evs = TodayEvents.spans(cal, after)
        let events: [EveningPlan.Event] = evs.map { EveningPlan.Event(title: $0.event.title, start: $0.start, end: $0.end) }
        let due: [NexusTask] = p.due(on: after)
        let coming: [EveningPlan.Row] = shut || locked ? []
            : EveningPlan.coming(mine + old, choices: choices, there: plan.tomorrow.list, due: due, today: day)
        let lines = EveningPlan.slots(date: after, lessons: Self.lessons(), events: events, list: plan.tomorrow.list, due: due, coming: coming)
        let timed: EveningPlan.Slot? = lines.first { $0.start != nil }
        let wk = DayLibrary.shared.shutdown?["week"]
        today = day
        tomorrow = after
        closed = shut
        closedAt = DayLibrary.shared.closedAt
        readOnly = locked
        done = DoneStars.done(plan: plan.done, all: all, day: day)
        left = mine
        slipped = old
        slots = lines
        eventColors = evs.map(\.event.color)
        head = EveningPlan.head(lines, planned: plan.tomorrow.planned, coming: coming, free: plan.tomorrow.free)
        starts = DoneStars.starts(event: timed?.title, at: timed?.start.map { TimeWords.clockAp($0) }, first: lines.first?.title)
        week = wk == nil ? nil : Self.words(wk)
        weekDone = wk?["done"]?.int ?? 0
    }

    /// the long tasks from earlier days that ask for a day with room
    var wantFits: [String] { closed || readOnly ? [] : slipped.filter(\.wantsFit).map(\.id) }

    /// Where a row stands: tonight's choice, or once the day is closed where the task is.
    func put(_ r: EveningPlan.Row, _ choices: EveningPlan.Choices) -> DayPut {
        if closed { return r.was == nil ? .day(today) : .stay }
        return choices.put(r, today: today)
    }

    /// Tomorrow's classes, each with what is due by then (backend `schoolDay`, DayLibrary.schoolTomorrow).
    @MainActor private static func lessons() -> [EveningPlan.Lesson] {
        let rows: [JSONValue] = DayLibrary.shared.schoolTomorrow?["lessons"]?.array ?? []
        return rows.compactMap { l in
            guard let ws = l["ws"]?["id"]?.string, let at = TodayPlan.clock(String((l["start"]?.string ?? "").prefix(5))) else { return nil }
            let hw: [String] = (l["homework"]?.array ?? []).compactMap { $0["title"]?.string }
            return EveningPlan.Lesson(workstream: ws, name: l["ws"]?["name"]?.string ?? "", start: at, homework: hw)
        }
    }

    /// "14 tasks done · 4h 15m tracked · 13 deadlines in the next 7 days (1 ★)."
    static func words(_ w: JSONValue?) -> String {
        let mins = Int((w?["trackedMs"]?.number ?? 0) / 60000)
        let due = w?["due"]?.int ?? 0, key = w?["key"]?.int ?? 0
        var s: String = DayWords.plural(w?["done"]?.int ?? 0, "task") + " done"
        if mins > 0 { s += " · \(TimeWords.dur(mins)) tracked" }
        if due == 0 { return s + " · no deadlines in the next 7 days." }
        s += " · " + DayWords.plural(due, "deadline") + " in the next 7 days"
        return s + (key > 0 ? " (\(key) ★)." : ".")
    }
}

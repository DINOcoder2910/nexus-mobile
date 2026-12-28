import NexusCore
import SwiftUI

/// The evening shutdown on the iPad and iPhone (Dec 4 2026; a sky since Dec 23, the laptop's Shutdown.tsx): the day is Home's sky with
/// the sun low and each thing done a star on its path, their names under it. Shut down turns it to night, closes the day on this
/// device and, unless he unticks it, moves what is still open to tomorrow (never what is due today). Under it: what is on his mind,
/// the check-in (EveningCheckIn.swift), what is still open, tomorrow, and a line on the week. It opens from the evening strip on Today
/// and Home, Today's Tomorrow card and Go anywhere. The rules are NexusCore's DoneStars.swift and ShutdownCarry.swift.
struct EveningShutdownSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var width: CGFloat = 0
    /// Shut down moves what's still open to tomorrow in the same press (on by default), as the laptop's
    @State private var carry = true
    @State private var mind = ""
    @State private var kept: [String] = []
    @State private var moved: [Moved] = []
    @State private var reviewing = false
    @State private var opened: TaskOver?

    /// A task moved to tomorrow from here, and the day it left (nil: none), for Undo.
    struct Moved { let id: String; let from: String? }

    /// The evening line on Today's Tomorrow card shows from 9 pm until the day is closed here.
    @MainActor static func due(today: String, now: Date = Date()) -> Bool {
        Calendar.current.component(.hour, from: now) >= 21 && !DayLibrary.shared.closed(on: today)
    }

    var body: some View {
        let e = Evening(store: store, cal: cal)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    EveningSky(e: e, width: width, carry: $carry, moved: moved.count, shut: { shutDown(e) }, reopen: reopen, undo: undo, open: open)
                    onYourMind
                    EveningCheckIn(day: e.today, left: e.left.map(\.text))
                    stillOpen(e)
                    if !AlsoUpNextLibrary.shared.rows.isEmpty { AlsoUpNextCard(title: "Still waiting from today", leaving: { dismiss() }) }
                    EveningTomorrow(e: e, open: open)
                    if let w = e.week {
                        Text("This week so far: \(w)").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                            .accessibilityIdentifier("shutdown-week")
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .padding(Device.isPhone ? 16 : 24)
            }
            .background(Kit.page)
            // the sky says it in large: the bar keeps the name for VoiceOver and shows only its buttons
            .navigationTitle("Evening shutdown")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { bar(closed: e.closed) }
            .sheet(isPresented: $reviewing) { WeeklyReviewSheet(leaving: { dismiss() }) }
            .sheet(item: $opened) { t in TaskDetailView(taskId: t.id) }
        }
        .task { await AlsoUpNextLibrary.shared.load(store) }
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

    // MARK: closing the day

    private func shutDown(_ e: Evening) {
        keep()
        let carrying: Bool = carry && store.snapshot.readOnlyReason == nil
        if carrying { move(e) }
        let gone: Int = carrying ? e.movable.count : 0
        withAnimation(still ? nil : .easeInOut(duration: 0.6)) { DayLibrary.shared.closeDay(store) }
        store.toast = .init(message: ShutdownCarry.closedMessage(moved: gone, kept: carrying ? e.dueToday : 0))
    }

    private func reopen() {
        withAnimation(still ? nil : .easeInOut(duration: 0.6)) { DayLibrary.shared.closeDay(store, undo: true) }
    }

    private func move(_ e: Evening) {
        let rows: [Moved] = e.movable
        withAnimation(Kit.spring) {
            for m in rows { if let t = store.task(m.id) { store.move(t, from: m.from, to: e.tomorrow) } }
        }
        moved += rows
    }

    /// What was moved from here goes back to its day, and a day closed is open again.
    private func undo() {
        let back = moved, tomorrow = Days.add(store.today, 1)
        moved = []
        withAnimation(Kit.spring) {
            for m in back {
                guard let t = store.task(m.id), t.plannedDays.contains(tomorrow) else { continue }
                if let day = m.from { store.move(t, from: tomorrow, to: day) } else { store.unplan(t, from: tomorrow) }
            }
        }
        if DayLibrary.shared.closed(on: store.today) { reopen() }
    }

    // MARK: on your mind

    private var onYourMind: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHead(title: "On your mind?")
            HStack(spacing: 8) {
                WrittenField(text: $mind, placeholder: "Email the teacher about the lab, buy graph paper…", size: 16, id: "shutdown-mind", staysOpen: true, onSubmit: keep)
                    .padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 44)
                    .background(Kit.rests, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Button("Keep", action: keep).buttonStyle(KitButtonStyle(kind: .tone))
                    .disabled(mind.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("shutdown-keep")
            }
            ForEach(Array(kept.enumerated()), id: \.offset) { _, k in
                Label(k, systemImage: "tray").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
    }

    private func keep() {
        let m = mind.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !m.isEmpty else { return }
        let home: String? = QuickAdd.home(m, store: store)
        guard store.add(title: m, workstream: home) != nil else { return }
        mind = ""
        kept.append("\(m) · \(store.workstream(home)?.name ?? "your Inbox")")
    }

    // MARK: still open

    private func stillOpen(_ e: Evening) -> some View {
        let count: Int = e.left.count + e.slipped.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionHead(title: "Still open", note: count == 0 ? nil : "\(count)")
                Spacer(minLength: 8)
                if e.movable.count > 1, store.snapshot.readOnlyReason == nil {
                    Button("Move the rest to tomorrow") { move(e) }
                        .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                        .accessibilityIdentifier("shutdown-all-tomorrow")
                }
            }
            if !moved.isEmpty && !e.closed { MovedLine(count: moved.count, undo: undo) }
            if count == 0 {
                Text("Everything you planned for today is done or moved.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            } else {
                rows(e)
                    .padding(.horizontal, 14).padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .kitSurface(Kit.rests, radius: 16)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shutdown-open-list")
    }

    private func rows(_ e: Evening) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(e.left.enumerated()), id: \.element.id) { i, t in
                if i > 0 { Divider().padding(.leading, 34) }
                SlipLine(task: t, today: e.today, acts: [.tomorrow, .letGo], id: { "shutdown-\($0)-\(t.id)" }, open: open)
                if i == e.dueToday - 1, let note = ShutdownCarry.stayNote(e.dueToday) {
                    Text(note).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        .padding(.leading, 34).padding(.bottom, 9)
                        .accessibilityIdentifier("shutdown-stays")
                }
            }
            if !e.slipped.isEmpty {
                Text("From earlier days").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                    .padding(.top, 12).padding(.bottom, 2)
                    .accessibilityIdentifier("shutdown-slipped-head")
            }
            ForEach(Array(e.slipped.enumerated()), id: \.element.task.id) { i, s in
                if i > 0 { Divider().padding(.leading, 34) }
                SlipLine(task: s.task, today: e.today, was: s.was, late: s.late, acts: [.tomorrow, .letGo], id: { "shutdown-\($0)-\(s.task.id)" }, open: open)
            }
        }
    }
}

/// "3 tasks moved to tomorrow", with its Undo.
struct MovedLine: View {
    let count: Int
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(count == 1 ? "1 task moved to tomorrow." : "\(count) tasks moved to tomorrow.").font(.nx(.footnote)).foregroundStyle(Kit.ink)
            Button("Undo", action: undo).font(.nx(.footnote, .semibold)).buttonStyle(.borderless)
                .accessibilityIdentifier("shutdown-undo")
        }
    }
}

/// The evening worked out from the folder and this device's calendars, so a tick or a move here shows at once.
struct Evening {
    let today: String
    let tomorrow: String
    let closed: Bool
    let closedAt: Int?
    let done: [DoneStars.Star]
    /// open on today's plan, what is due today first
    let left: [NexusTask]
    let dueToday: Int
    /// open from earlier days
    let slipped: [TodayPlan.Slip]
    /// what a move to tomorrow takes: not what is due today, nor a repeat
    let movable: [EveningShutdownSheet.Moved]
    let next: TodayPlan.Tomorrow
    let events: [(start: Int, title: String)]
    let starts: String
    let week: String?
    let weekDone: Int

    @MainActor init(store: NexusStore, cal: CalendarStore) {
        let p = store.planning, day = store.today
        let after = Days.add(day, 1)
        let plan = TodayPlan.day(p, now: HomeClock.minute(Date()), events: { d in TodayEvents.spans(cal, d).map { TodayPlan.Span($0.start, $0.end) } })
        let open: [NexusTask] = ShutdownCarry.dueFirst(plan.list.filter(\.hasId), today: day) { $0.due }
        let ids = Set(open.map(\.id))
        let old: [TodayPlan.Slip] = plan.slipped.filter { $0.task.hasId && !ids.contains($0.task.id) }
        // a row already on tomorrow as well stays as it is
        func goes(_ t: NexusTask) -> Bool { store.canEdit(t) && !t.plannedDays.contains(after) }
        let fromToday: [EveningShutdownSheet.Moved] = ShutdownCarry.carried(open, today: day).filter { goes($0) }
            .map { .init(id: $0.id, from: $0.plannedDays.contains(day) ? day : nil) }
        let fromOld: [EveningShutdownSheet.Moved] = old.filter { goes($0.task) }.map { .init(id: $0.task.id, from: $0.late ? nil : $0.was) }
        let all: [NexusTask] = store.snapshot.order.compactMap { store.snapshot.tasks[$0] }
        let evs: [(start: Int, title: String)] = TodayEvents.spans(cal, after).map { (start: $0.start, title: $0.event.title) }.sorted { $0.start < $1.start }
        let wk = DayLibrary.shared.shutdown?["week"]
        today = day
        tomorrow = after
        closed = DayLibrary.shared.closed(on: day)
        closedAt = DayLibrary.shared.closedAt
        done = DoneStars.done(plan: plan.done, all: all, day: day)
        left = open
        dueToday = open.filter { $0.due == day }.count
        slipped = old
        movable = fromToday + fromOld
        next = plan.tomorrow
        events = evs
        starts = DoneStars.starts(event: evs.first?.title, at: evs.first.map { TimeWords.clockAp($0.start) }, first: plan.tomorrow.list.first?.text)
        week = wk == nil ? nil : Self.words(wk)
        weekDone = wk?["done"]?.int ?? 0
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

// MARK: the sky

/// The day's end as Home's sky: dusk until he shuts it down, then night with Home's moon where the sun stood.
struct EveningSky: View {
    let e: Evening
    let width: CGFloat
    @Binding var carry: Bool
    let moved: Int
    let shut: () -> Void
    let reopen: () -> Void
    let undo: () -> Void
    let open: (String) -> Void
    @Environment(\.colorScheme) private var scheme

    private var phone: Bool { width < 500 }
    private var inset: CGFloat { phone ? 18 : 28 }

    var body: some View {
        let colours = SkyColours.at(e.closed ? .night : .dusk, dark: scheme == .dark)
        VStack(alignment: .leading, spacing: 0) {
            up(colours)
            names(colours)
                .padding(.horizontal, inset).padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                .background(alignment: .top) { SkyGround(colours: colours) }
                .overlay(alignment: .top) { Rectangle().fill(colours.words.opacity(0.22)).frame(height: 1).allowsHitTesting(false) }
        }
        .coordinateSpace(.named(SkyAir.card))
        .background(colours.air[2])
        .clipShape(RoundedRectangle(cornerRadius: phone ? 20 : 24, style: .continuous))
        // both skies are dark: what stands on them takes the dark theme's colours, whichever theme Nexus is in
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shutdown-sky")
    }

    private func up(_ colours: SkyColours) -> some View {
        VStack(alignment: .leading, spacing: phone ? 20 : 22) {
            top(colours)
            ZStack {
                // a new sky, so the moon comes up where the sun went down
                SkyAir(at: DoneStars.sun, night: e.closed, colours: colours, reach: phone ? 230 : 380).id(e.closed)
                SkyDoneStars(stars: e.done, to: DoneStars.eveningTo, night: e.closed)
            }
            .frame(height: phone ? 70 : 86)
        }
        .padding(.horizontal, inset)
        .padding(.top, phone ? 16 : 20)
        .background { SkyBack(colours: colours, stars: e.closed) }
    }

    @ViewBuilder
    private func top(_ colours: SkyColours) -> some View {
        if width >= 620 {
            HStack(alignment: .top, spacing: 28) {
                words(colours).frame(maxWidth: .infinity, alignment: .leading)
                acts(colours).frame(width: 250, alignment: .leading)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                words(colours)
                acts(colours)
            }
        }
    }

    private func words(_ colours: SkyColours) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // the day beside the title, or under it where the two don't fit
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 10) { title(colours).fixedSize(); weekday(colours) }
                VStack(alignment: .leading, spacing: 2) { title(colours).fixedSize(horizontal: false, vertical: true); weekday(colours) }
            }
            sentence(colours)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("shutdown-intro")
        }
    }

    private func title(_ colours: SkyColours) -> some View {
        Text(e.closed ? "The day is closed" : "Evening shutdown")
            .font(.nx(size: phone ? 28 : 32, .bold, display: true, relativeTo: .largeTitle))
            .foregroundStyle(colours.words)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("shutdown-title")
    }

    private func weekday(_ colours: SkyColours) -> some View {
        Text(TodayView.weekday(e.today)).font(.nx(.subheadline, .medium)).foregroundStyle(colours.words.opacity(0.78)).fixedSize()
    }

    private func sentence(_ colours: SkyColours) -> Text {
        var out = Text("")
        for b in DoneStars.sentence(done: e.done.count, open: e.left.count, closed: e.closed, tomorrow: e.starts) {
            let bit: Text = Text(b.text).font(.nx(phone ? .subheadline : .body, b.bold ? .semibold : .regular))
                .foregroundColor(colours.words.opacity(b.bold ? 1 : 0.86))
            out = out + bit
        }
        return out
    }

    @ViewBuilder
    private func acts(_ colours: SkyColours) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if e.closed { night(colours) } else { dusk(colours) }
        }
    }

    @ViewBuilder
    private func dusk(_ colours: SkyColours) -> some View {
        Button(action: shut) { Label("Shut down", systemImage: "moon").frame(maxWidth: phone ? .infinity : nil).frame(minHeight: 44) }
            .buttonStyle(KitButtonStyle(kind: .primary))
            .accessibilityIdentifier("shutdown-close")
        if !e.movable.isEmpty {
            let said = ShutdownCarry.toggleWords(e.movable.count, kept: e.dueToday)
            Button { carry.toggle() } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: carry ? "checkmark.square.fill" : "square").foregroundStyle(carry ? Theme.accent : colours.words.opacity(0.8))
                    Text(said).font(.nx(.footnote)).foregroundStyle(colours.words.opacity(0.9)).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(said)
            .accessibilityValue(carry ? "On" : "Off")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { carry.toggle() }
            .accessibilityIdentifier("shutdown-carry")
        }
    }

    @ViewBuilder
    private func night(_ colours: SkyColours) -> some View {
        let at: String = e.closedAt.map { " at " + TimeWords.clockAp($0) } ?? ""
        Button("Open it again", action: reopen)
            .buttonStyle(KitButtonStyle(kind: .tone))
            .accessibilityIdentifier("shutdown-reopen")
        Text("Closed\(at). No more nudges tonight.").font(.nx(.footnote)).foregroundStyle(colours.words.opacity(0.9))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("shutdown-closed")
        if moved > 0 { MovedLine(count: moved, undo: undo) }
    }

    @ViewBuilder
    private func names(_ colours: SkyColours) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if e.done.isEmpty {
                Text(DoneStars.nothing(week: e.weekDone)).font(.nx(.callout)).foregroundStyle(colours.words.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("shutdown-none")
            } else {
                DoneNames(items: e.done, ink: colours.words, open: open)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shutdown-done")
    }
}

// MARK: tomorrow

/// Tomorrow at a glance: its events, how full it is, what is due, the classes with their homework and the first six on the plan.
struct EveningTomorrow: View {
    let e: Evening
    let open: (String) -> Void
    @Environment(NexusStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHead(title: "Tomorrow", note: "\(TodayView.weekday(e.tomorrow)) · \(DayWords.plural(e.next.list.count, "task")) planned")
            VStack(alignment: .leading, spacing: 9) {
                facts
                TomorrowClasses()
                plan
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .kitSurface(Kit.rests, radius: 16)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shutdown-tomorrow")
    }

    @ViewBuilder
    private var facts: some View {
        let first: String = e.events.first.map { ", first at " + TimeWords.clockAp($0.start) } ?? ""
        let due: [NexusTask] = store.planning.due(on: e.tomorrow)
        fact("calendar", e.events.isEmpty ? "No events" : DayWords.plural(e.events.count, "event") + first, Kit.ink)
        fact("clock", (e.next.planned > 0 ? "about \(TimeWords.about(e.next.planned)) planned" : "Nothing estimated") + " · \(TimeWords.about(e.next.free)) free", Kit.ink)
        if !due.isEmpty { fact("flag", "Due: " + DayWords.names(due.map { ($0.key ? "★ " : "") + $0.text }, max: 4), Theme.soon) }
    }

    private func fact(_ icon: String, _ words: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon).font(.system(size: 12)).foregroundStyle(color == Kit.ink ? Kit.muted : color).frame(width: 18)
            Text(words).font(.nx(.subheadline)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var plan: some View {
        let rows: [NexusTask] = Array(e.next.list.prefix(6))
        let more: Int = e.next.list.count - rows.count
        Divider()
        if rows.isEmpty { Text("Nothing planned yet. The morning plan can draft it.").font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
        ForEach(rows, id: \.id) { t in
            Button { open(t.id) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    SubjectDot(color: store.color(t))
                    if let m = TodayPlan.clock(t.time(on: e.tomorrow)) {
                        Text(TimeWords.clockAp(m)).font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit()
                    }
                    Text(t.text).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        if more > 0 { Text("and \(more) more").font(.nx(.footnote)).foregroundStyle(Kit.faint) }
    }
}

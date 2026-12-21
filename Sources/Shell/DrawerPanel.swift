import SwiftUI
import NexusCore

// The iPad's drawer (Dec 15 2026; the laptop's edge drawer, nexus desktop/src/island/Drawer.tsx): a thin line in the middle third
// of the screen's left edge. A tap on it, a swipe in from it or ⌘\ slides out Now (the running timer, Stop), Today's tasks (tick,
// with Undo right there; start a task's timer) and Up next (the calendar's classes and calls, today's timed tasks). Over every screen
// of Nexus; while a board is open the line goes (a stroke near the edge could start on it) and ⌘\ still opens it. iPad only: the
// iPhone has its Live Activity. Dec 19 2026 (his "just a list with some checkboxes... I can't press in any of them"): the rows are
// the app's own TaskRow, and a tap opens the task's full panel (TaskDetailView) right in the drawer, which widens for it.

/// Whether the drawer is out, and its tab.
@MainActor
@Observable
final class DrawerState {
    static let shared = DrawerState()
    var open = false
    var tab: DrawerTab = .today
    /// the task open in the drawer (its panel in place of the list)
    var task: String?

    func toggle() {
        if !open { tab = TimeTracker.shared.current != nil ? .now : .today }
        open.toggle()
        if !open { task = nil }
    }

    /// back to the line (a task open in it closes too)
    func close() {
        open = false
        task = nil
    }
}

enum DrawerTab: String, Hashable {
    case now, today, next
}

/// The line and the drawer, over the iPad's window (App.swift).
struct DrawerEdge: ViewModifier {
    let board: Bool

    func body(content: Content) -> some View {
        content.overlay(alignment: .leading) {
            if !Device.isPhone { DrawerLayer(board: board) }
        }
    }
}

private struct DrawerLayer: View {
    let board: Bool

    var body: some View {
        let d = DrawerState.shared
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                if d.open {
                    Color.black.opacity(0.12)
                        .ignoresSafeArea()
                        .onTapGesture { d.close() }
                        .accessibilityHidden(true)
                        .transition(.opacity)
                    DrawerPanel()
                        .frame(width: d.task == nil ? 340 : 440)
                        .frame(maxHeight: .infinity)
                        .glassLayer(Rectangle(), solid: Kit.page)
                        .overlay(alignment: .trailing) { Rectangle().fill(Kit.line).frame(width: 1) }
                        .transition(.move(edge: .leading))
                } else if !board {
                    DrawerLine(height: geo.size.height / 3)
                        .frame(maxHeight: .infinity)
                }
            }
            .animation(.snappy(duration: 0.25), value: d.open)
            .animation(.snappy(duration: 0.2), value: d.task)
        }
    }
}

/// The line on the edge: green while a timer runs, else faint.
private struct DrawerLine: View {
    let height: CGFloat

    var body: some View {
        let running = TimeTracker.shared.current != nil
        Capsule()
            .fill(running ? Theme.accent : Kit.faint.opacity(0.7))
            .frame(width: 4, height: height)
            .padding(.trailing, 10)
            .contentShape(Rectangle())
            .onTapGesture { DrawerState.shared.toggle() }
            .gesture(DragGesture(minimumDistance: 12).onEnded { v in
                if v.translation.width > 30 { DrawerState.shared.toggle() }
            })
            .accessibilityElement()
            .accessibilityLabel("Drawer")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { DrawerState.shared.toggle() }
            .accessibilityIdentifier("drawer-line")
    }
}

private struct DrawerPanel: View {
    var body: some View {
        let d = DrawerState.shared
        if let id = d.task {
            TaskDetailView(taskId: id, onClose: { d.task = nil })
                .id(id)
        } else {
            list(d)
        }
    }

    private func list(_ state: DrawerState) -> some View {
        @Bindable var d = state
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Drawer").font(.nx(.headline))
                Spacer()
                Button { d.close() } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Kit.muted)
                .accessibilityLabel("Close the drawer")
                .accessibilityIdentifier("drawer-close")
            }
            Picker("Drawer", selection: $d.tab) {
                Text("Now").tag(DrawerTab.now)
                Text("Today").tag(DrawerTab.today)
                Text("Up next").tag(DrawerTab.next)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("drawer-tabs")
            ScrollView {
                switch d.tab {
                case .now: DrawerNow()
                case .today: DrawerToday(few: nil)
                case .next: DrawerNext(limit: 8)
                }
            }
            Text("⌘\\ opens and closes it.").font(.nx(.caption)).foregroundStyle(Kit.faint)
        }
        .padding(16)
    }
}

/// The running timer, big, with Stop; then the next two things and the first three tasks.
private struct DrawerNow: View {
    @Environment(NexusStore.self) private var store

    var body: some View {
        let tracker = TimeTracker.shared
        VStack(alignment: .leading, spacing: 14) {
            if let e = tracker.current, let since = e.startDate {
                VStack(spacing: 6) {
                    Text(timerInterval: NexusLive.clockRange(since), countsDown: false)
                        .font(.system(size: 44, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .accessibilityIdentifier("drawer-clock")
                    Text(tracker.title(e, in: store.snapshot))
                        .font(.nx(.headline))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                    Button("Stop", role: .destructive) { tracker.stop(store: store) }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("drawer-stop")
                }
                .frame(maxWidth: .infinity)
                .padding(16)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius))
            } else {
                Text("No timer running. Start one from Today.").foregroundStyle(Kit.muted)
            }
            DrawerNext(limit: 2)
            DrawerToday(few: 3)
        }
    }
}

/// Today's tasks still to do. A ticked one stays where it was, struck through, with Undo beside it.
private struct DrawerToday: View {
    let few: Int?
    @Environment(NexusStore.self) private var store
    @State private var ticks: [DrawerTick] = []

    init(few: Int?) { self.few = few }

    var body: some View {
        let left = DrawerDay.day(store).list
        let shown = rows(left)
        VStack(alignment: .leading, spacing: 4) {
            Text("Today · \(left.count) left").font(.nx(.caption)).foregroundStyle(Kit.muted)
            if shown.isEmpty { Text("Nothing left today.").foregroundStyle(Kit.muted) }
            ForEach(shown, id: \.id) { t in row(t, shown: shown) }
        }
    }

    private func rows(_ left: [NexusTask]) -> [NexusTask] {
        let gone = Set(ticks.map { $0.task.id })
        var out = left.filter { !gone.contains($0.id) }
        for k in ticks.sorted(by: { $0.at < $1.at }) { out.insert(k.task, at: min(k.at, out.count)) }
        if let few { return Array(out.prefix(few)) }
        return out
    }

    private func row(_ t: NexusTask, shown: [NexusTask]) -> some View {
        let done = ticks.contains { $0.task.id == t.id }
        // the app's own row (ring, title, chips, its menu); a ticked one shows as it is now (done), kept in its place
        let now = done ? (store.snapshot.tasks[t.id] ?? t) : t
        return HStack(spacing: 6) {
            TaskRow(task: now, day: store.today, showWorkstream: false, showCrumb: false, compact: true,
                    onTap: { DrawerState.shared.task = t.id },
                    onTick: { if done { undo(t) } else { tick(t, at: shown.firstIndex { $0.id == t.id } ?? 0) } }, tickId: "drawer-tick")
            if done {
                Button("Undo") { undo(t) }
                    .accessibilityIdentifier("drawer-undo")
            } else {
                Button {
                    TimeTracker.shared.start(t, store: store)
                    DrawerState.shared.tab = .now
                } label: {
                    Image(systemName: "play.fill").font(.system(size: 12)).frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Kit.muted)
                .accessibilityLabel("Start the timer on \(t.text)")
                .accessibilityIdentifier("drawer-start")
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .contain)
    }

    private func tick(_ t: NexusTask, at: Int) {
        store.toggleDone(t)
        ticks.append(DrawerTick(task: t, at: at))
    }

    private func undo(_ t: NexusTask) {
        if let now = store.snapshot.tasks[t.id] { store.toggleDone(now) }
        ticks.removeAll { $0.task.id == t.id }
    }
}

private struct DrawerTick {
    let task: NexusTask
    let at: Int
}

/// What comes next today: the calendar's classes and calls that haven't ended, and today's timed tasks still to start.
private struct DrawerNext: View {
    let limit: Int
    @Environment(NexusStore.self) private var store

    var body: some View {
        let now = Date()
        let rows = DrawerDay.upNext(store, now: now, limit: limit)
        VStack(alignment: .leading, spacing: 4) {
            Text("Up next").font(.nx(.caption)).foregroundStyle(Kit.muted)
            if rows.isEmpty { Text("Nothing else timed today.").foregroundStyle(Kit.muted) }
            ForEach(rows) { r in
                HStack(spacing: 10) {
                    Circle().fill(r.color).frame(width: 8, height: 8)
                    Text(r.title).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(r.when(now))
                        .foregroundStyle(r.soon(now) ? Theme.accent : Kit.muted)
                        .monospacedDigit()
                }
                .padding(.vertical, 5)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drawer-next")
    }
}

struct DrawerUpRow: Identifiable {
    let id: String
    let title: String
    let at: Date
    let color: Color

    func soon(_ now: Date) -> Bool { at.timeIntervalSince(now) <= 10 * 60 }

    func when(_ now: Date) -> String {
        let mins = Int((at.timeIntervalSince(now) / 60).rounded(.up))
        if mins <= 0 { return "now" }
        if mins < 60 { return "in \(mins) min" }
        return at.formatted(date: .omitted, time: .shortened)
    }
}

@MainActor
enum DrawerDay {
    static func day(_ store: NexusStore, now: Date = Date()) -> TodayPlan.Day {
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        let mins = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let cal = AppServices.calendar
        return TodayPlan.day(store.planning, now: mins, events: { d in TodayEvents.spans(cal, d).map { TodayPlan.Span($0.start, $0.end) } })
    }

    static func upNext(_ store: NexusStore, now: Date, limit: Int) -> [DrawerUpRow] {
        let v = day(store, now: now)
        var out: [DrawerUpRow] = []
        var seen = Set<String>()
        let cal = AppServices.calendar
        if cal.eventsOnPlan {
            for e in cal.events(on: v.today) where !e.allDay && e.end > now {
                let id = "e|\(e.title)|\(e.start.timeIntervalSince1970)"
                if seen.insert(id).inserted { out.append(DrawerUpRow(id: id, title: e.title, at: e.start, color: e.color)) }
            }
        }
        if let d0 = Days.date(v.today) {
            for t in v.list {
                guard let m = TodayPlan.clock(v.time(t)) else { continue }
                let at = d0.addingTimeInterval(Double(m) * 60)
                guard at > now, seen.insert("t|" + t.id).inserted else { continue }
                let w = store.workstream(t.workstream)
                out.append(DrawerUpRow(id: "t|" + t.id, title: t.text, at: at, color: w.map { Theme.workstream($0.color, key: $0.id) } ?? Kit.faint))
            }
        }
        out.sort { $0.at < $1.at }
        return Array(out.prefix(limit))
    }
}

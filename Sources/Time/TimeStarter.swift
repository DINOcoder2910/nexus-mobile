import SwiftUI
import NexusCore

// The Time screen's stage (Dec 22 2026, redrawn Dec 28 as the laptop's desktop/src/time/Starter.tsx and Stage.tsx): one place that sets
// a timer going and then is that timer. The dial beside what it is on, on a wide page; the dial above it, on a narrow one.
// Everything it starts and stops goes through TimeTracker, so every device sees the same timer.

/// The stage's shape: the dial and the words beside it or under it, on a light in the colour of what you are working on.
struct TimeStage<Dial: View, What: View>: View {
    let color: Color
    let layout: TimeLayout
    var live = false
    @ViewBuilder let dial: () -> Dial
    @ViewBuilder let what: () -> What
    @Environment(\.space) private var space

    var body: some View {
        let shape = layout.beside ? AnyLayout(HStackLayout(alignment: .center, spacing: layout.dial > 220 ? 32 : 22)) : AnyLayout(VStackLayout(alignment: .center, spacing: space.partGap))
        shape {
            VStack(spacing: 14) { dial() }
            VStack(alignment: .leading, spacing: 12) { what() }
                .frame(maxWidth: 460, alignment: .leading)
        }
        .padding(.vertical, space.colPad)
        .padding(.horizontal, layout.dial > 220 ? space.colPad + 8 : space.colPad)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { StageLight(color: color, beside: layout.beside, live: live) }
    }
}

/// The colour a session wears.
@MainActor
enum TimeLook {
    /// the class or project a session counts toward (its task's, or the one its study time is on)
    static func place(_ e: TimeLog.Entry, _ store: NexusStore) -> String? {
        if let t = store.task(e.task) { return t.workstream }
        guard e.task.hasPrefix(TimeTracker.study) else { return nil }
        let id = String(e.task.dropFirst(TimeTracker.study.count))
        return id.isEmpty ? nil : id
    }

    static func color(_ place: String?, _ store: NexusStore) -> Color {
        guard let place, store.workstream(place) != nil else { return Theme.accent }
        return store.color(workstream: place)
    }
}

private struct StageLight: View {
    let color: Color
    let beside: Bool
    let live: Bool

    var body: some View {
        let strong: Double = live ? 0.34 : 0.24
        let lights: [Color] = [color.opacity(strong), color.opacity(strong * 0.6), color.opacity(0)]
        ZStack {
            Kit.page
            color.opacity(0.09)
            GeometryReader { g in
                RadialGradient(colors: lights, center: beside ? UnitPoint(x: 0.27, y: 0.5) : UnitPoint(x: 0.5, y: 0.24), startRadius: 0,
                               endRadius: max(320, g.size.width * 0.75))
            }
        }
        .accessibilityHidden(true)
    }
}

/// No timer on: how long, what on, Start.
struct TimeStarter: View {
    @Environment(NexusStore.self) private var store
    let layout: TimeLayout
    /// today's open tasks, the subjects a timer can count toward, and what was timed last (read once by the page, not on every step)
    let tasks: [NexusTask]
    let subjects: [Workstream]
    let last: TimeLog.Entry?
    /// nil: nothing to study here
    let study: (() -> Void)?

    @Environment(\.space) private var space
    @AppStorage("time-dial-min") private var kept = 25
    @State private var words = ""
    @State private var subject: String?
    @State private var picked: String?
    @State private var asked = false
    @FocusState private var typing: Bool
    private var tracker: TimeTracker { .shared }

    private var minutes: Int { TimeDial.kept(kept) }
    private var said: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// your own words or a subject take over from the picked task, and letting them go gives it back
    private var own: Bool { subject != nil || !said.isEmpty }
    private var task: NexusTask? {
        if own { return nil }
        return tasks.first { $0.id == picked } ?? tasks.first
    }

    private var color: Color {
        let place: String? = own ? subject : task?.workstream
        return TimeLook.color(place, store)
    }

    var body: some View {
        TimeStage(color: color, layout: layout) {
            dial
            if startsFirst && !layout.beside { startRow }
        } what: {
            if startsFirst && layout.beside { startRow }
            field
            list
            if !startsFirst { startRow }
        }
    }

    /// Start right under the dial, or first beside it, where the list would push it off an iPhone's screen.
    private var startsFirst: Bool { Device.isPhone || !layout.beside }

    // MARK: how long

    private var dial: some View {
        let side: CGFloat = layout.dial
        return SetDial(minutes: Binding(get: { minutes }, set: { kept = $0 }), color: color, side: side) {
            Text(minutes > 0 ? "\(minutes)" : "∞")
                .font(.nx(size: side * 0.2, .bold, display: true, relativeTo: .largeTitle))
                .foregroundStyle(Kit.ink).lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityIdentifier("time-dial-minutes")
            // the end moves with the clock, a minute at a time
            TimelineView(.everyMinute) { _ in
                Text(TimeDial.under(minutes, now: Date())).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityIdentifier("time-dial-until")
            }
        }
    }

    private var startRow: some View {
        FlowRow(spacing: 10) {
            Button { go() } label: { Label("Start", systemImage: "play.fill") }
                .mainButton()
                .disabled(store.snapshot.readOnlyReason != nil)
                .accessibilityIdentifier("time-dial-start")
            HStack(spacing: 2) {
                ForEach(TimeDial.lengths, id: \.self) { m in lengthButton(m) }
            }
            .padding(2)
            .background(Kit.page.opacity(0.5), in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        }
    }

    private func lengthButton(_ m: Int) -> some View {
        let on: Bool = m == minutes
        return Button { kept = m } label: {
            Text(m > 0 ? "\(m)" : "No end").font(.nx(.subheadline, on ? .semibold : .regular))
                .foregroundStyle(on ? Kit.ink : Kit.muted)
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 11).frame(minWidth: space.tap, minHeight: max(36, space.tap - 4))
                .background(on ? Kit.ink.opacity(0.16) : Color.clear, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(TimeDial.spoken(m))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("time-dial-\(m)")
    }

    // MARK: what on

    private var field: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                TextField("What are you working on?", text: $words)
                    .font(.nx(.body))
                    .submitLabel(.go)
                    .focused($typing)
                    .onSubmit { go() }
                    .onChange(of: words) { _, _ in asked = false }
                    .accessibilityIdentifier("time-study-words")
                if !subjects.isEmpty { classes }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: max(44, space.row - 4))
            .background(Kit.page.opacity(0.6), in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            if asked {
                Text("Pick a task or a class, or say what you are doing").font(.nx(.footnote)).foregroundStyle(Theme.soon)
                    .accessibilityIdentifier("time-dial-ask")
            }
        }
    }

    /// The class or project your own words count toward.
    private var classes: some View {
        Menu {
            Button { subject = nil } label: { if subject == nil { Label("No class", systemImage: "checkmark") } else { Text("No class") } }
            ForEach(subjects, id: \.id) { w in
                Button { subject = w.id; asked = false } label: { if subject == w.id { Label(w.name, systemImage: "checkmark") } else { Text(w.name) } }
                    .accessibilityIdentifier("time-study-chip-\(w.id)")
            }
        } label: {
            HStack(spacing: 6) {
                if let subject { Circle().fill(store.color(workstream: subject)).frame(width: 7, height: 7) }
                Text(subject.flatMap { store.workstream($0)?.name } ?? "Class").font(.nx(.subheadline, subject == nil ? .regular : .semibold))
                    .foregroundStyle(subject == nil ? Kit.muted : Kit.ink).lineLimit(1)
                Image(systemName: "chevron.down").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted)
            }
            .frame(maxWidth: 150, minHeight: 44, alignment: .trailing)
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(subject.flatMap { store.workstream($0)?.name } ?? "Class")
        .accessibilityIdentifier("time-study-class")
    }

    // the one list to start from: the last thing again, today's tasks, what is due

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let last {
                Button { tracker.resume(last, store: store) } label: { line("arrow.clockwise", "Continue \(tracker.title(last, in: store.snapshot))") }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("time-continue")
            }
            ForEach(tasks) { t in row(t) }
            if let study {
                HStack(spacing: 8) {
                    Button(action: study) { line("graduationcap", "Study what is due") }
                        .buttonStyle(.plain)
                        .accessibilityHint("A focus filled with what is due. Nexus picks the subject.")
                        .accessibilityIdentifier("time-start-studying")
                    StudyBlockLengthMenu().tint(Kit.muted).padding(.trailing, 12)
                }
            }
        }
        .padding(.horizontal, -2)
    }

    private var rowHeight: CGFloat { max(space.tap, space.compact ? 36 : 40) }

    private func line(_ icon: String, _ words: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(width: 14)
            Text(words).font(.nx(.callout)).foregroundStyle(Kit.muted).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).frame(minHeight: rowHeight)
        .contentShape(Rectangle())
    }

    /// A tap picks it for the dial; held, it starts at once, as the laptop's two buttons on a row do.
    private func row(_ t: NexusTask) -> some View {
        let on: Bool = task?.id == t.id
        let hours: Double = store.planning.estimate(t) ?? 0
        return Button { picked = t.id; subject = nil; words = ""; asked = false; typing = false } label: {
            HStack(spacing: 10) {
                Circle().fill(store.color(t)).frame(width: 8, height: 8).frame(width: 14)
                Text(t.title).font(.nx(.callout, on ? .semibold : .regular)).foregroundStyle(Kit.ink).lineLimit(1)
                Spacer(minLength: 8)
                if hours > 0 { Text(TimeLog.spent(hours * 3600)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).fixedSize() }
            }
            .padding(.horizontal, 12).frame(minHeight: rowHeight)
            .background(on ? Kit.ink.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { tracker.start(t, store: store) } label: { Label("Start with no end", systemImage: "play") }
            Button { tracker.start(t, goal: 25, store: store) } label: { Label("Focus 25m", systemImage: "timer") }
        }
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("time-task")
    }

    private func go() {
        guard store.snapshot.readOnlyReason == nil else { store.problem = store.snapshot.readOnlyReason; return }
        let goal: Int? = minutes > 0 ? minutes : nil
        if let task { tracker.start(task, goal: goal, store: store); return }
        guard own else { asked = true; typing = true; return }
        let name: String = subject.flatMap { store.workstream($0)?.name } ?? ""
        tracker.start(title: said.isEmpty ? name : said, goal: goal, subject: subject, store: store)
        words = ""
        subject = nil
    }
}

/// The timer that runs: its clock in the dial, what it is on beside it.
struct TimeRunning: View {
    @Environment(NexusStore.self) private var store
    let entry: TimeLog.Entry
    let layout: TimeLayout
    /// back to the study block this timer is
    let block: (() -> Void)?
    private var tracker: TimeTracker { .shared }

    var body: some View {
        let color: Color = TimeLook.color(TimeLook.place(entry, store), store)
        TimeStage(color: color, layout: layout, live: true) {
            dial(color)
        } what: {
            head(color)
            choices
            if entry.goal == nil { lengths }
        }
    }

    private func dial(_ color: Color) -> some View {
        let side: CGFloat = layout.dial
        let e = entry
        return RunDial(color: color, side: side, ring: { TimeDial.ring(e, now: $0) }) {
            TimelineView(.periodic(from: .now, by: 1)) { t in
                VStack(spacing: 5) {
                    Text(TimeDial.clock(e, now: t.date))
                        .font(.nx(size: side * 0.17, .bold, display: true, relativeTo: .largeTitle)).monospacedDigit()
                        .foregroundStyle(Kit.ink).lineLimit(1).minimumScaleFactor(0.6)
                        .accessibilityIdentifier("time-dial-clock")
                    Text(TimeDial.underRunning(e, now: t.date)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).minimumScaleFactor(0.7)
                        .accessibilityIdentifier("time-dial-under")
                }
            }
        }
    }

    private func head(_ color: Color) -> some View {
        let since: String = entry.goal == nil ? "" : entry.startDate.map { ", since \(TimeDial.clockAp($0))" } ?? ""
        let elsewhere: String = entry.device == TimeTracker.device ? "" : ", started on \(TimeLog.deviceWords(entry.device))"
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(TimeView.placeWords(entry, store) + since + elsewhere).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(2)
            }
            Button { if store.task(entry.task) != nil { store.openTaskId = entry.task } } label: {
                Text(tracker.title(entry, in: store.snapshot)).font(.nx(.title2, .bold)).foregroundStyle(Kit.ink)
                    .lineLimit(3).multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("time-running-title")
        }
    }

    private var choices: some View {
        FlowRow(spacing: 8) {
            Button { tracker.stop(store: store) } label: { Label("Stop", systemImage: "stop.fill") }
                .mainButton()
                .accessibilityIdentifier("time-stop")
            Group {
                Button { tracker.takeBreak(store: store) } label: { Label("Break", systemImage: "pause.fill") }
                    .accessibilityIdentifier("time-break")
                if entry.goal != nil {
                    Button("10 more min") { tracker.setFocus(TimeDial.tenMore(entry, now: Date()), store: store) }
                        .accessibilityIdentifier("focus-more")
                }
                if let t = store.task(entry.task), !t.isDone(on: store.today), store.snapshot.readOnlyReason == nil {
                    Button { tracker.done(t, store: store) } label: { Label("Done, tick the task", systemImage: "checkmark") }
                        .accessibilityIdentifier("time-done")
                }
                if let block {
                    Button(action: block) { Label("Back to your block", systemImage: "graduationcap") }
                        .accessibilityIdentifier("time-start-studying")
                }
            }
            .softButton()
            .tint(Kit.ink)
        }
    }

    /// A plain timer made a focus.
    private var lengths: some View {
        FlowRow(spacing: 8) {
            Text("Focus for").font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(.vertical, 8)
            ForEach([25, 50, 90], id: \.self) { m in
                Button("\(m) min") { tracker.setFocus(m, store: store) }.softButton().tint(Kit.ink).accessibilityIdentifier("focus-\(m)")
            }
        }
    }
}

/// On a break: how long it has been, and back to the same thing.
struct TimeOnBreak: View {
    @Environment(NexusStore.self) private var store
    let rest: TimeTracker.Break
    let layout: TimeLayout
    private var tracker: TimeTracker { .shared }

    var body: some View {
        let color: Color = TimeLook.color(TimeLook.place(rest.entry, store), store)
        TimeStage(color: color, layout: layout) {
            dial(color)
        } what: {
            Text("On a break · since \(TimeDial.clockAp(rest.since))").font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("time-on-break")
            Text("After \(TimeDial.mins(rest.studied)) on \(tracker.title(rest.entry, in: store.snapshot))").font(.nx(.title2, .bold)).foregroundStyle(Kit.ink)
            FlowRow(spacing: 8) {
                Button { tracker.backFromBreak(store: store) } label: { Label("Back to it", systemImage: "play.fill") }
                    .mainButton()
                    .accessibilityIdentifier("time-break-back")
                Button("End the break") { tracker.endBreak() }
                    .softButton().tint(Kit.ink)
                    .accessibilityIdentifier("time-break-end")
            }
        }
    }

    private func dial(_ color: Color) -> some View {
        let side: CGFloat = layout.dial
        let since: Date = rest.since
        return RunDial(color: color, side: side, ring: { (max(0, $0.timeIntervalSince(since)) / 60).truncatingRemainder(dividingBy: 60) }) {
            TimelineView(.periodic(from: since, by: 30)) { t in
                Text(TimeDial.mins(t.date.timeIntervalSince(since)))
                    .font(.nx(size: side * 0.15, .bold, display: true, relativeTo: .largeTitle))
                    .foregroundStyle(Kit.ink).lineLimit(1).minimumScaleFactor(0.6)
            }
            Text("on a break").font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
    }
}

/// A focus just ended: what was done, kept on its line.
struct TimeFocusDone: View {
    @Environment(NexusStore.self) private var store
    let entry: TimeLog.Entry
    let layout: TimeLayout
    let skip: () -> Void
    @State private var note = ""

    private var empty: Bool { note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        let color: Color = TimeLook.color(TimeLook.place(entry, store), store)
        let side: CGFloat = layout.dial
        let done: Int = Int((entry.seconds() / 60).rounded())
        TimeStage(color: color, layout: layout) {
            ZStack {
                DialRing(minutes: min(Double(TimeDial.most), Double(done)), color: color).accessibilityHidden(true)
                VStack(spacing: 4) {
                    Text("\(done)").font(.nx(size: side * 0.2, .bold, display: true, relativeTo: .largeTitle)).foregroundStyle(Kit.ink)
                    Text(done == 1 ? "minute done" : "minutes done").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
            .frame(width: side, height: side)
        } what: {
            HStack(spacing: 8) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(TimeTracker.shared.title(entry, in: store.snapshot)).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
            }
            Text("What did you get done?").font(.nx(.title2, .bold)).foregroundStyle(Kit.ink)
                .accessibilityIdentifier("focus-ask")
            WrittenField(text: $note, placeholder: "Q1–5, notes on R3.2, a past paper…", boxed: true, id: "session-note-words", hint: "done", onSubmit: keep)
            FlowRow(spacing: 8) {
                Button("Keep it", action: keep).mainButton().disabled(empty).accessibilityIdentifier("session-note-keep")
                Button("Skip", action: skip).softButton().tint(Kit.ink).accessibilityIdentifier("focus-skip")
            }
        }
    }

    private func keep() {
        guard !empty else { return }
        TimeTracker.shared.setNote(entry, note, store: store)
    }
}

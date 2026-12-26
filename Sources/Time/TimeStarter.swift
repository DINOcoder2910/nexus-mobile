import SwiftUI
import NexusCore

// The Time screen's stage (Dec 22 2026, the laptop's desktop/src/time/Starter.tsx and the hero in screens/Time.tsx): one card that
// sets a timer going and then is that timer. The dial beside what it is on, on a wide page; the dial above it, on a narrow one.
// Everything it starts and stops goes through TimeTracker, so every device sees the same timer.

/// The stage's shape: the dial and the words beside it or under it, on a light in the colour of what you are working on.
struct TimeStage<Dial: View, What: View>: View {
    let color: Color
    let wide: Bool
    var live = false
    @ViewBuilder let dial: () -> Dial
    @ViewBuilder let what: () -> What

    var body: some View {
        let shape = wide ? AnyLayout(HStackLayout(alignment: .center, spacing: 32)) : AnyLayout(VStackLayout(alignment: .center, spacing: 20))
        shape {
            VStack(spacing: 12) { dial() }
            VStack(alignment: .leading, spacing: 12) { what() }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, wide ? 24 : 18)
        .padding(.horizontal, wide ? 26 : 16)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(StageLight(color: color, wide: wide, live: live))
    }
}

/// The dial's width, and the colour a session wears.
private enum StageLook {
    /// (an iPhone is wide only on its side, where the page is about 300 points tall)
    static func side(_ wide: Bool) -> CGFloat { wide ? (Device.isPhone ? 210 : 300) : 240 }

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
    let wide: Bool
    let live: Bool

    var body: some View {
        let strong: Double = live ? 0.34 : 0.22
        let lights: [Color] = [color.opacity(strong), color.opacity(strong * 0.34), color.opacity(0)]
        let middle: UnitPoint = wide ? UnitPoint(x: 0.24, y: 0.5) : UnitPoint(x: 0.5, y: 0.24)
        ZStack {
            Kit.rests
            RadialGradient(colors: lights, center: middle, startRadius: 0, endRadius: wide ? 480 : 340)
        }
    }
}

/// No timer on: how long, what on, Start.
struct TimeStarter: View {
    @Environment(NexusStore.self) private var store
    let wide: Bool
    /// today's open tasks, the subjects a timer can count toward, and what was timed last (read once by the page, not on every step)
    let tasks: [NexusTask]
    let subjects: [Workstream]
    let last: TimeLog.Entry?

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
        return StageLook.color(place, store)
    }

    var body: some View {
        TimeStage(color: color, wide: wide) {
            dial
            lengths
        } what: {
            field
            if !subjects.isEmpty { chips }
            if !tasks.isEmpty { plan }
            if let last { again(last) }
        }
    }

    // MARK: how long

    private var dial: some View {
        let side: CGFloat = StageLook.side(wide)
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
            Button { go() } label: { Label("Start", systemImage: "play.fill") }
                .mainButton()
                .disabled(store.snapshot.readOnlyReason != nil)
                .padding(.top, 6)
                .accessibilityIdentifier("time-dial-start")
        }
    }

    private var lengths: some View {
        HStack(spacing: 4) {
            ForEach(TimeDial.lengths, id: \.self) { m in lengthButton(m) }
        }
    }

    private func lengthButton(_ m: Int) -> some View {
        let on: Bool = m == minutes
        return Button { kept = m } label: {
            Text(TimeDial.length(m)).font(.nx(.footnote, on ? .semibold : .regular))
                .foregroundStyle(on ? Kit.ink : Kit.muted)
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 10).frame(minHeight: 34)
                .background(on ? color.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("time-dial-\(m)")
    }

    // MARK: what on

    private var field: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("No timer running").font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted)
            TextField("What are you working on?", text: $words)
                .font(.nx(.title2, .semibold))
                .submitLabel(.go)
                .focused($typing)
                .onSubmit { go() }
                .onChange(of: words) { _, _ in asked = false }
                .accessibilityIdentifier("time-study-words")
            if asked {
                Text("Pick a task or a subject, or say what you are doing").font(.nx(.footnote)).foregroundStyle(Theme.soon)
                    .accessibilityIdentifier("time-dial-ask")
            }
        }
    }

    private var chips: some View {
        FlowRow(spacing: 6) {
            ForEach(subjects, id: \.id) { w in chip(w) }
        }
    }

    private func chip(_ w: Workstream) -> some View {
        let on: Bool = subject == w.id
        let hue: Color = store.color(workstream: w.id)
        let shape = RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous)
        return Button { subject = on ? nil : w.id; asked = false } label: {
            HStack(spacing: 6) {
                Circle().fill(hue).frame(width: 7, height: 7)
                Text(w.name).lineLimit(1)
            }
            .font(.nx(.footnote, on ? .semibold : .regular))
            .foregroundStyle(Kit.ink)
            .padding(.horizontal, 10).frame(minHeight: 32)
            .background(on ? hue.opacity(0.24) : Kit.page.opacity(0.62), in: shape)
            .overlay { if on { shape.strokeBorder(hue, lineWidth: 1.5) } }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("time-study-chip-\(w.id)")
    }

    private var plan: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("On today's plan").font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.bottom, 2)
            ForEach(tasks) { t in row(t) }
        }
    }

    /// A tap picks it for the dial; held, it starts at once, as the laptop's two buttons on a row do.
    private func row(_ t: NexusTask) -> some View {
        let on: Bool = task?.id == t.id
        let hours: Double = store.planning.estimate(t) ?? 0
        return Button { picked = t.id; subject = nil; words = ""; asked = false; typing = false } label: {
            HStack(spacing: 10) {
                Circle().fill(store.color(t)).frame(width: 8, height: 8)
                Text(t.title).font(.nx(.callout, on ? .semibold : .regular)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if hours > 0 { Text(TimeLog.spent(hours * 3600)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).fixedSize() }
            }
            .padding(.horizontal, 10).padding(.vertical, 6).frame(minHeight: 40)
            .background(on ? Kit.page.opacity(0.82) : Color.clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { tracker.start(t, store: store) } label: { Label("Start with no end", systemImage: "play") }
            Button { tracker.start(t, goal: 25, store: store) } label: { Label("Focus 25m", systemImage: "timer") }
        }
        .padding(.horizontal, -10)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("time-task")
    }

    private func again(_ e: TimeLog.Entry) -> some View {
        Button { tracker.resume(e, store: store) } label: {
            Label("Continue \(tracker.title(e, in: store.snapshot))", systemImage: "arrow.clockwise").lineLimit(1)
        }
        .softButton().controlSize(.small)
        .accessibilityIdentifier("time-continue")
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
    @Environment(\.pushPage) private var pushPage
    let entry: TimeLog.Entry
    let wide: Bool
    private var tracker: TimeTracker { .shared }

    /// the class or project it counts toward
    private var place: String? { StageLook.place(entry, store) }

    var body: some View {
        let color: Color = StageLook.color(place, store)
        TimeStage(color: color, wide: wide, live: true) {
            dial(color)
        } what: {
            head
            name
            choices
            // the timer turned the Study focus mode on (its only effect on notices): say so, and turn it off or on for this timer
            TimerStudyRow(key: entry.start)
        }
    }

    private func dial(_ color: Color) -> some View {
        let side: CGFloat = StageLook.side(wide)
        let e = entry
        return RunDial(color: color, side: side, ring: { TimeDial.ring(e, now: $0) }) {
            TimelineView(.periodic(from: .now, by: 1)) { t in
                Text(TimeDial.clock(e, now: t.date))
                    .font(.nx(size: side * 0.155, .bold, display: true, relativeTo: .largeTitle)).monospacedDigit()
                    .foregroundStyle(Kit.ink).lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityIdentifier("time-dial-clock")
            }
            Button { tracker.stop(store: store) } label: { Label("Stop", systemImage: "stop.fill") }
                .mainButton()
                .padding(.top, 6)
                .accessibilityIdentifier("time-stop")
        }
    }

    private var head: some View {
        HStack(spacing: 6) {
            Text(entry.goal.map { "Focus · \($0) min" } ?? "Running").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.ink)
            if let s = entry.startDate { Text("since \(TimeDial.clockAp(s))").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .lineLimit(1)
    }

    private var name: some View {
        let elsewhere: String = entry.device == TimeTracker.device ? "" : " · started on \(TimeLog.deviceWords(entry.device))"
        return VStack(alignment: .leading, spacing: 4) {
            Button { if store.task(entry.task) != nil { store.openTaskId = entry.task } } label: {
                Text(tracker.title(entry, in: store.snapshot)).font(.nx(.title2, .bold)).foregroundStyle(Kit.ink)
                    .lineLimit(3).multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            Text(TimeView.placeWords(entry, store) + elsewhere).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
        }
    }

    private var choices: some View {
        FlowRow(spacing: 8) {
            Button { tracker.takeBreak(store: store) } label: { Label("Break", systemImage: "pause.fill") }
                .softButton()
                .accessibilityIdentifier("time-break")
            if entry.goal != nil {
                Button("Plain timer") { tracker.setFocus(0, store: store) }.softButton().accessibilityIdentifier("focus-off")
                if let id = place, let pushPage, StudyLibrary.shared.study(id) != nil {
                    Button { pushPage(.studyPage(id)) } label: { Label("Practise now", systemImage: "rectangle.on.rectangle") }
                        .softButton()
                        .accessibilityIdentifier("time-practise")
                }
            } else {
                Text("Focus for").font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(.vertical, 8)
                ForEach([25, 50, 90], id: \.self) { m in
                    Button("\(m)m") { tracker.setFocus(m, store: store) }.softButton().accessibilityIdentifier("focus-\(m)")
                }
            }
        }
    }
}

/// On a break: how long it has been, and back to the same thing.
struct TimeOnBreak: View {
    @Environment(NexusStore.self) private var store
    let rest: TimeTracker.Break
    let wide: Bool
    private var tracker: TimeTracker { .shared }

    var body: some View {
        let color: Color = StageLook.color(StageLook.place(rest.entry, store), store)
        TimeStage(color: color, wide: wide) {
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
                    .softButton()
                    .accessibilityIdentifier("time-break-end")
            }
        }
    }

    private func dial(_ color: Color) -> some View {
        let side: CGFloat = StageLook.side(wide)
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
    let wide: Bool
    let note: () -> Void
    let skip: () -> Void

    var body: some View {
        let color: Color = StageLook.color(StageLook.place(entry, store), store)
        let side: CGFloat = StageLook.side(wide)
        let done: Double = (entry.seconds() / 60).rounded()
        TimeStage(color: color, wide: wide) {
            ZStack {
                DialRing(minutes: min(Double(TimeDial.most), done), color: color).accessibilityHidden(true)
                VStack(spacing: 4) {
                    Text("\(Int(done))").font(.nx(size: side * 0.2, .bold, display: true, relativeTo: .largeTitle)).foregroundStyle(Kit.ink)
                    Text("min done").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
            .frame(width: side, height: side)
        } what: {
            Text("Focus done · \(TimeLog.spentOrZero(entry.seconds()))").font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted)
            Text(TimeTracker.shared.title(entry, in: store.snapshot)).font(.nx(.title2, .bold)).foregroundStyle(Kit.ink)
            FlowRow(spacing: 8) {
                Button("What did you get done?", action: note).mainButton().accessibilityIdentifier("focus-ask")
                Button("Skip", action: skip).softButton().accessibilityIdentifier("focus-skip")
            }
        }
    }
}

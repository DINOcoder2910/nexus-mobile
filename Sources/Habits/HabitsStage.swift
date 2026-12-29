import NexusCore
import SwiftUI

/// Today: every habit a large ring under its part of the day, on one dark ground across the page (dark in light mode too) that warms
/// as the day fills. A press on a ring logs it, one on a name opens the habit, and its ⋯ (or a hold) has the rest. Parts stand side by
/// side where they fit, a hairline between; on an iPhone they stand under one another, three rings across.
struct HabitsStage: View {
    let board: HabitBoard.Board
    let width: CGFloat
    /// the open habit
    let picked: String?
    let acts: HabitActs
    @Environment(\.space) private var space
    /// words that grow want wider columns, so fewer rings stand side by side
    @ScaledMetric(relativeTo: .callout) private var type: CGFloat = 1

    /// the laptop's 760: smaller rings, so a day of habits still stands in a row
    private var narrow: Bool { width < 760 }
    private var ring: CGFloat { narrow ? 72 : space.compact ? 80 : 92 }
    private static let gap: CGFloat = 20

    var body: some View {
        let parts: [HabitBoard.Part] = HabitBoard.groups(board)
        let cell: CGFloat = (narrow ? 98 : 124) * max(1, type)
        let rows = HabitStage.rows(parts.map(\.habits.count), width: Double(width - 2 * space.colPad), cell: Double(cell), gap: Double(Self.gap))
        VStack(alignment: .leading, spacing: space.partGap + 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                HStack(alignment: .top, spacing: Self.gap) {
                    ForEach(row, id: \.part) { b in
                        part(parts[b.part], b)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .overlay(alignment: .leading) {
                                if b.part != row.first?.part { line.frame(width: 1).offset(x: -Self.gap / 2) }
                            }
                    }
                }
                // (each part as tall as the tallest, or its hairline stops at its own rings)
                .fixedSize(horizontal: false, vertical: true)
                .overlay(alignment: .top) {
                    if i > 0 { line.frame(height: 1).offset(y: -(space.partGap + 8) / 2) }
                }
            }
        }
        .padding(.horizontal, space.colPad)
        .padding(.vertical, space.partGap)
        .frame(width: width)
        .background { HabitWarmth(full: HabitBoard.full(board)) }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("habits-today")
    }

    private var line: some View { Kit.ink.opacity(0.1).accessibilityHidden(true) }

    private func part(_ p: HabitBoard.Part, _ b: HabitStage.Block) -> some View {
        let one: CGFloat = min(190, CGFloat(b.width) / CGFloat(b.columns))
        return VStack(spacing: 14) {
            Text(p.label).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: space.partGap) {
                ForEach(HabitStage.lines(p.habits.count, columns: b.columns), id: \.lowerBound) { line in
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(p.habits[line]) { h in
                            HabitToday(h: h, ring: ring, picked: h.id == picked, acts: acts).frame(width: one)
                        }
                    }
                }
            }
        }
        .frame(width: CGFloat(b.width))
    }
}

/// The ground under the rings, from edge to edge: green light from above, stronger the more of the day is kept. Its page sets it dark.
struct HabitWarmth: View {
    let full: Double
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            Kit.page
            Theme.accent.opacity(0.09)
            EllipticalGradient(colors: [Theme.accent.opacity(0.3), Theme.accent.opacity(0)], center: .top, startRadiusFraction: 0, endRadiusFraction: 0.95)
                .opacity(0.35 + 0.65 * full)
                .animation(still ? nil : Kit.spring, value: full)
        }
        .accessibilityHidden(true)
    }
}

/// One habit today: its ring, its name and where it stands.
struct HabitToday: View {
    let h: HabitBoard.Habit
    let ring: CGFloat
    var picked = false
    let acts: HabitActs

    private var off: Bool { !h.due || h.skipped }
    private var slipped: Bool { h.avoid && h.value > 0 && !off }

    var body: some View {
        VStack(spacing: 1) {
            press.opacity(off ? 0.5 : 1)
            name.padding(.top, 4)
            Text(HabitBoard.now(h)).font(.nx(.subheadline)).foregroundStyle(slipped ? Theme.late : Kit.muted).monospacedDigit()
                .accessibilityIdentifier("habit-sub-\(h.id)")
            if !HabitBoard.more(h).isEmpty {
                Text(HabitBoard.more(h)).font(.nx(.caption)).foregroundStyle(Kit.faint)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) { more.offset(x: ring / 2 + 2, y: -10) }
        .contextMenu { HabitMenu(h: h, acts: acts) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("habit-one-\(h.id)")
    }

    private var name: some View {
        Button { acts.change(h) } label: {
            Text(h.name).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink).opacity(off ? 0.5 : 1)
                .padding(.horizontal, 6).padding(.vertical, 5)
                .background(Kit.ink.opacity(picked ? 0.1 : 0), in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityHint("Its goal, its week and how it has gone")
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier("habit-name-\(h.id)")
    }

    private var more: some View {
        Menu { HabitMenu(h: h, acts: acts) } label: {
            Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold)).foregroundStyle(Kit.muted)
                .frame(width: 34, height: 34).contentShape(Rectangle().inset(by: -5))
        }
        .accessibilityLabel("More for \(h.name)")
        .accessibilityIdentifier("habit-more-\(h.id)")
    }

    /// The ring itself: minutes ask how many from it, everything else answers the press.
    @ViewBuilder
    private var press: some View {
        let ask: Bool = HabitBoard.press(h) == .minutes
        Group {
            if ask {
                Menu { HabitMinutes(h: h, acts: acts) } label: { art }
            } else {
                Button(action: pressed) { art }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(h.name): \(HabitBoard.now(h))")
        .accessibilityHint(hint)
        .accessibilityIdentifier("habit-press-\(h.id)")
        .sensoryFeedback(.success, trigger: h.kept) { was, now in !was && now }
    }

    private var art: some View { HabitRingArt(h: h, size: ring).contentShape(Circle()) }

    private func pressed() {
        switch HabitBoard.press(h) {
        case .setTo(let v): acts.log(h, v, 0)
        case .add(let v): acts.log(h, nil, v)
        case .sleep: acts.sleep()
        case .timers: acts.timers()
        case .minutes: break
        }
    }

    private var hint: String {
        if h.avoid { return h.value > 0 ? "Press if you kept it after all" : "Press if you slipped today" }
        switch h.kind {
        case "study": return "From your timers: opens Time"
        case "sleep": return "From last night: press to type it in"
        case "minutes": return "Say how long"
        case "count": return "One more"
        default: return h.met ? "Not done after all" : "Done"
        }
    }
}

/// How long, for a habit counted in minutes.
struct HabitMinutes: View {
    let h: HabitBoard.Habit
    let acts: HabitActs

    var body: some View {
        let c = HabitBoard.minuteChoices(h)
        ForEach(c.add, id: \.self) { m in
            Button { acts.log(h, nil, Double(m)) } label: { Label("Add \(m) min", systemImage: "plus") }
                .accessibilityIdentifier("habit-add-\(m)")
        }
        if let all = c.all {
            Button { acts.log(h, all, 0) } label: { Label("All \(HabitBoard.dur(all))", systemImage: "checkmark") }
        }
        if h.value > 0 {
            Button { acts.log(h, 0, 0) } label: { Label("Clear", systemImage: "xmark") }
        }
    }
}

/// Everything else a habit can do, behind its ⋯ and a hold.
struct HabitMenu: View {
    let h: HabitBoard.Habit
    let acts: HabitActs

    var body: some View {
        if HabitBoard.press(h) == .minutes {
            Section { HabitMinutes(h: h, acts: acts) }
        }
        if h.kind == "count" && !h.avoid && h.value > 0 {
            Button { acts.log(h, nil, -1) } label: { Label("One less", systemImage: "minus") }
                .accessibilityIdentifier("habit-less-\(h.id)")
        }
        if h.due {
            Button { acts.rest(h) } label: { Label(h.skipped ? "Not a rest day" : "Rest day today", systemImage: "moon") }
                .accessibilityIdentifier("habit-skip-\(h.id)")
        }
        Button { acts.change(h) } label: { Label("Change…", systemImage: "pencil") }
            .accessibilityIdentifier("habit-change-\(h.id)")
        Button { acts.putAway(h) } label: { Label("Put away", systemImage: "archivebox") }
            .accessibilityIdentifier("habit-away-\(h.id)")
    }
}

/// A habit's ring: it fills toward the day's goal and is full green once kept; one to avoid holds a whole ring while nothing is
/// logged, not filled in, since the day isn't over.
struct HabitRingArt: View {
    let h: HabitBoard.Habit
    let size: CGFloat

    var body: some View {
        let slipped: Bool = h.avoid && h.value > 0
        let done: Bool = h.kept && !h.avoid
        ZStack {
            HabitRingShape(part: HabitBoard.fraction(h), size: size, done: done, wash: h.avoid && !slipped, colour: slipped ? Theme.late : Theme.accent)
            middle(slipped: slipped)
                .foregroundStyle(done ? Kit.onAccent : slipped ? Theme.late : h.avoid ? Theme.accent : Kit.ink)
                .frame(width: size * 0.74)
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder
    private func middle(slipped: Bool) -> some View {
        if h.avoid {
            sign(slipped ? "xmark" : "checkmark", 0.28)
        } else if h.kind == "count" {
            figure("\(Int(h.value.rounded()))", 0.31)
        } else if h.kind == "minutes" || h.auto {
            figure(h.value > 0 ? HabitBoard.dur(h.value) : "0m", 0.21)
        } else {
            sign("checkmark", 0.32).opacity(h.met ? 1 : 0.22)
        }
    }

    private func sign(_ name: String, _ part: CGFloat) -> some View {
        Image(systemName: name).font(.system(size: size * part, weight: .medium))
    }

    private func figure(_ words: String, _ part: CGFloat) -> some View {
        Text(words).font(.nx(size: size * part, .semibold, display: true)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
    }
}

/// The ring's drawing, also the starters'.
struct HabitRingShape: View {
    let part: Double
    let size: CGFloat
    let done: Bool
    var wash = false
    var colour: Color = Theme.accent
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let line: CGFloat = size * 0.08
        ZStack {
            if wash { Circle().fill(Kit.accentWash) }
            Circle().strokeBorder(colour.opacity(0.2), lineWidth: line)
            Circle().inset(by: line / 2).trim(from: 0, to: CGFloat(part))
                .stroke(colour, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(part > 0 ? 1 : 0)
            Circle().fill(colour).opacity(done ? 1 : 0)
        }
        .frame(width: size, height: size)
        .animation(still ? nil : Kit.spring, value: part)
        .animation(still ? nil : Kit.snap, value: done)
    }
}

// MARK: the first start

/// The habits to start from, the laptop's (HabitForm.tsx STARTERS): what each is, and why.
struct HabitStarter: Identifiable {
    let name: String
    let why: String
    let habit: [(String, JSONValue)]
    var id: String { name }

    private init(_ name: String, _ kind: String, _ goal: Double, unit: String = "", when: String = "", avoid: Bool = false, _ why: String) {
        self.name = name
        self.why = why
        var h: [(String, JSONValue)] = [("name", .string(name)), ("kind", .string(kind)), ("goal", .number(goal))]
        if !unit.isEmpty { h.append(("unit", .string(unit))) }
        if !when.isEmpty { h.append(("when", .string(when))) }
        if avoid { h.append(("avoid", .bool(true))) }
        habit = h
    }

    static let all: [HabitStarter] = [
        HabitStarter("Sleep 8 hours", "sleep", 480, when: "morning", "the night you type in, beside the hours you studied"),
        HabitStarter("Drink water", "count", 8, unit: "glasses", "a press a glass"),
        HabitStarter("Move", "minutes", 30, "a walk, a run, a sport: 30 minutes"),
        HabitStarter("Fruit and veg", "count", 5, unit: "portions", "five a day"),
        HabitStarter("Outside", "minutes", 20, "daylight, 20 minutes"),
        HabitStarter("Screens off by 11", "check", 1, when: "evening", "the hour before sleep"),
        HabitStarter("Study 3 hours", "study", 180, "counted from your timers"),
        HabitStarter("Stretch", "check", 1, when: "morning", "five minutes after you wake"),
        HabitStarter("Phone in bed", "check", 1, when: "evening", avoid: true, "one to NOT do: press only if you slipped"),
    ]
}

/// The first start: the same surface, the habits to choose from as rings, four of them chosen.
struct HabitStarters: View {
    let width: CGFloat
    let onAdd: ([[(String, JSONValue)]]) -> Void
    @State private var picked: Set<Int> = [0, 1, 2, 6]
    @Environment(\.space) private var space
    @ScaledMetric(relativeTo: .callout) private var type: CGFloat = 1

    private var narrow: Bool { width < 560 }

    var body: some View {
        let all: [HabitStarter] = HabitStarter.all
        let room: CGFloat = width - 2 * space.colPad
        let cell: CGFloat = (narrow ? 98 : 150) * max(1, type)
        let columns: Int = min(5, HabitStage.columns(all.count, width: Double(room), cell: Double(cell)))
        VStack(spacing: space.partGap) {
            head
            VStack(spacing: space.partGap) {
                ForEach(HabitStage.lines(all.count, columns: columns), id: \.lowerBound) { line in
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(line, id: \.self) { i in pick(all[i], i).frame(width: room / CGFloat(columns)) }
                    }
                }
            }
        }
        .padding(.horizontal, space.colPad)
        .padding(.vertical, space.partGap)
        .frame(width: width)
        .background { HabitWarmth(full: Double(picked.count) / Double(all.count)) }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("habit-starters")
    }

    private var head: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Start with a few").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                Text("Three to five is plenty. Add more once these stick.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button("Add \(picked.count)") { onAdd(picked.sorted().map { HabitStarter.all[$0].habit }) }
                .mainButton()
                .disabled(picked.isEmpty)
                .accessibilityIdentifier("habit-starters-add")
        }
    }

    private func pick(_ s: HabitStarter, _ i: Int) -> some View {
        let on: Bool = picked.contains(i)
        let size: CGFloat = narrow ? 76 : 96
        return Button {
            if on { picked.remove(i) } else { picked.insert(i) }
        } label: {
            VStack(spacing: 2) {
                ZStack {
                    HabitRingShape(part: on ? 1 : 0, size: size, done: on)
                    Image(systemName: on ? "checkmark" : "plus").font(.system(size: size * (on ? 0.32 : 0.24), weight: .medium))
                        .foregroundStyle(on ? Kit.onAccent : Kit.faint)
                }
                Text(s.name).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink).padding(.top, 8)
                Text(s.why).font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(s.name), \(s.why)")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("habit-starter-\(i)")
    }
}

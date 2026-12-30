import NexusCore
import SwiftUI

/// Sleep and study (the laptop's SleepStudy.tsx): the last two weeks' nights as bars down a clock, from going to bed to waking, with
/// the usual bedtime and waking dashed across, and that day's study under each on a scale of its own. The exact times stand on last
/// night's bar, or on the day tapped. A night is typed in here, or read from Apple Health on the iPhone.
struct HabitsClock: View {
    let board: HabitBoard.Board
    let width: CGFloat
    let model: HabitsModel
    let onLog: () -> Void
    @Environment(NexusStore.self) private var store
    /// the day whose times stand on its bar; nil is today's
    @State private var picked: String?

    private static let axis: CGFloat = 44
    private var tall: CGFloat { width < 560 ? 200 : 220 }
    private static let gap: CGFloat = 32
    private static let studyTall: CGFloat = 58
    @Environment(\.horizontalSizeClass) private var across

    var body: some View {
        let p = HabitClock.picture(board.nights)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if !(Device.isPhone && across == .compact && !board.habits.isEmpty) { Text("Sleep and study").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader) }
                Spacer(minLength: 0)
                Button(HabitClock.logWords(board.nights), action: onLog)
                    .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                    .accessibilityIdentifier("habit-sleep-log")
            }
            sentence
            if p.any {
                chart(p)
                    // the times stand on narrow bars: they grow with the text only so far
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .padding(.top, 14)
            }
            health
        }
        .frame(width: width, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("habit-sleepstudy")
    }

    private var sentence: some View {
        var words = Text("")
        for p in HabitClock.sentence(board) {
            words = words + (p.strong ? Text(p.text).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink) : Text(p.text))
        }
        return words.font(.nx(.callout)).foregroundStyle(Kit.muted).monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("habit-ss-sum")
    }

    // MARK: the clock

    private func chart(_ p: HabitClock.Picture) -> some View {
        let days: CGFloat = width - Self.axis
        let one: CGFloat = days / CGFloat(max(1, p.columns.count))
        return HStack(alignment: .top, spacing: 0) {
            hours(p)
            ZStack(alignment: .topLeading) {
                HabitClockLines(hours: p.hours.map(\.at), usual: p.usual).frame(width: days, height: tall)
                HStack(alignment: .top, spacing: 0) {
                    ForEach(p.columns) { c in column(c, one) }
                }
            }
        }
        .frame(width: width, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sleep and study, the last two weeks")
        .accessibilityIdentifier("habit-bars")
    }

    private func hours(_ p: HabitClock.Picture) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear.frame(width: Self.axis, height: tall + Self.gap + Self.studyTall)
            ForEach(p.hours) { h in
                Text(h.words).frame(height: 14).offset(y: CGFloat(h.at) * tall - 7)
            }
            Text("Study").frame(height: 14).offset(y: tall + Self.gap + Self.studyTall - 14)
        }
        .font(.nx(.caption2)).foregroundStyle(Kit.faint).lineLimit(1)
        .accessibilityHidden(true)
    }

    private func column(_ c: HabitClock.Column, _ one: CGFloat) -> some View {
        let on: Bool = (picked ?? board.today) == c.date
        let bar: CGFloat = min(22, one * 0.56)
        return VStack(spacing: 0) {
            night(c, on, bar, one).frame(width: one, height: tall, alignment: .top)
            study(c, on, bar).frame(width: one, height: Self.gap + Self.studyTall, alignment: .bottom)
            Rectangle().fill(Kit.line).frame(height: 1)
            Text(one < 21 ? String(c.day.prefix(1)) : c.day)
                .font(.nx(.caption, c.date == board.today ? .semibold : .regular)).foregroundStyle(on ? Kit.ink : Kit.faint)
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: one)
                .padding(.top, 7)
        }
        .contentShape(Rectangle())
        .onTapGesture { picked = picked == c.date ? nil : c.date }
        // the times are wider than a day: over the bars beside them
        .zIndex(on ? 1 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(c.words)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("habit-day-\(c.date)")
    }

    @ViewBuilder
    private func night(_ c: HabitClock.Column, _ on: Bool, _ bar: CGFloat, _ one: CGFloat) -> some View {
        if let top = c.top, let foot = c.foot {
            let y: CGFloat = CGFloat(top) * tall
            let long: CGFloat = max(6, CGFloat(foot - top) * tall)
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: min(bar, long) / 2).fill(Theme.sent.opacity(on ? 1 : 0.62))
                    .background(Kit.page, in: RoundedRectangle(cornerRadius: min(bar, long) / 2))
                    .frame(width: bar, height: long)
                    .offset(y: y)
                if on {
                    time(c.bed).offset(y: y - 18)
                    time(c.wake).offset(y: y + long + 3)
                }
            }
        } else if !c.only.isEmpty {
            Text(c.only).font(.nx(.caption2)).foregroundStyle(Theme.sent).multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.6)
                .frame(width: one - 2, height: tall)
        } else {
            // (a frame round no view at all takes no room: the day's study bar and name went up into the nights)
            Color.clear
        }
    }

    private func time(_ words: String) -> some View {
        Text(words).font(.nx(.caption2, .medium)).monospacedDigit().foregroundStyle(Kit.ink)
            .padding(.horizontal, 3)
            .background(Kit.page, in: RoundedRectangle(cornerRadius: 4))
            .fixedSize()
    }

    @ViewBuilder
    private func study(_ c: HabitClock.Column, _ on: Bool, _ bar: CGFloat) -> some View {
        if c.study > 0 {
            VStack(spacing: 2) {
                if on { time(c.studied) }
                UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5)
                    .fill(Theme.accent.opacity(on ? 1 : 0.62))
                    .frame(width: bar, height: max(3, CGFloat(c.study) * Self.studyTall))
            }
        } else {
            Color.clear
        }
    }

    // MARK: Apple Health

    @ViewBuilder
    private var health: some View {
        if HealthSleep.available {
            Button { Task { await model.readHealth(quiet: false, store) } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "heart.text.square")
                    Text("Read Apple Health")
                    if model.reading { ProgressView().controlSize(.small) }
                }
            }
            .buttonStyle(KitButtonStyle(kind: .tone, small: true))
            .disabled(model.reading)
            .accessibilityIdentifier("habit-health")
        }
        if let words = model.healthWords {
            Text(words).font(.nx(.caption)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("habit-health-words")
        }
    }
}

/// The clock's lines: every other hour, and the usual bedtime and waking dashed.
struct HabitClockLines: View {
    let hours: [Double]
    let usual: [Double]

    var body: some View {
        Canvas { ctx, size in
            func line(_ at: Double) -> Path {
                let y: CGFloat = min(size.height - 0.75, max(0.75, CGFloat(at) * size.height))
                return Path { p in
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: size.width, y: y))
                }
            }
            for h in hours { ctx.stroke(line(h), with: .color(Kit.line), lineWidth: 1) }
            for u in usual { ctx.stroke(line(u), with: .color(Theme.sent.opacity(0.6)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])) }
        }
        .accessibilityHidden(true)
    }
}

/// Last night: when you went to bed and woke up, starting from what is known of it.
struct SleepLogSheet: View {
    let onSave: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var bed: Date
    @State private var wake: Date

    init(bed: String?, wake: String?, onSave: @escaping (String, String) -> Void) {
        self.onSave = onSave
        _bed = State(initialValue: Self.at(bed ?? "23:00"))
        _wake = State(initialValue: Self.at(wake ?? "07:00"))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Went to bed", selection: $bed, displayedComponents: .hourAndMinute).accessibilityIdentifier("habit-sleep-bed")
                    DatePicker("Woke up", selection: $wake, displayedComponents: .hourAndMinute).accessibilityIdentifier("habit-sleep-wake")
                } footer: {
                    Text(asleep)
                }
            }
            .navigationTitle("Last night")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(Self.hhmm(bed), Self.hhmm(wake)); dismiss() }.accessibilityIdentifier("habit-sleep-save")
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var asleep: String {
        let min: Double = HabitBoard.slept(bed: Self.hhmm(bed), wake: Self.hhmm(wake)) ?? 0
        return "The night that ended this morning" + (min > 0 ? ": \(HabitBoard.dur(min))." : ".")
    }

    /// "23:40" as that time today.
    static func at(_ hm: String) -> Date {
        let p = hm.split(separator: ":").compactMap { Int($0) }
        let h: Int = p.first ?? 0
        let m: Int = p.count > 1 ? p[1] : 0
        return Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Date()) ?? Date()
    }

    static func hhmm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}

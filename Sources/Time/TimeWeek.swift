import SwiftUI
import NexusCore

// The Time screen's week and its day in numbers (Dec 22 2026, the laptop's screens/Time.tsx and TimeExtras.tsx DayStats): each day an
// outline of what the Planner has on it, filled by what was tracked. The arithmetic is NexusCore TimeDial.

/// The week as bars; a tap on a day shows its sessions.
struct TimeWeekCard: View {
    let bars: [TimeDial.Bar]
    let shown: String
    let today: String
    let pick: (String) -> Void
    /// weeks to go: -1, 1, or 0 for this week
    let move: (Int) -> Void

    private var thisWeek: Bool { bars.contains { $0.day == today } }
    private var total: TimeInterval { bars.reduce(0) { $0 + $1.spent } }
    private let tall: CGFloat = 96

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            head
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(bars) { b in day(b) }
            }
            if let words = TimeDial.emptyWeek(bars, thisWeek: thisWeek) {
                Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("time-week-none")
            }
        }
        .padding(.vertical, 6)
    }

    private var head: some View {
        HStack(spacing: 8) {
            Text(thisWeek ? "This week" : "Week of \(Days.label(bars.first?.day ?? today).dropFirst(4))").font(.nx(.headline)).foregroundStyle(Kit.ink).lineLimit(1)
            Text(total > 0 ? TimeLog.spentShort(total) : thisWeek ? "nothing yet" : "").font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
            Spacer(minLength: 4)
            arrow("chevron.left", "The week before") { move(-1) }
            if !thisWeek {
                Button("This week") { move(0) }.font(.nx(.footnote)).softButton().controlSize(.small).lineLimit(1).fixedSize()
            }
            arrow("chevron.right", "The week after") { move(1) }
        }
    }

    private func arrow(_ icon: String, _ words: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: icon).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                .frame(width: 36, height: 36).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(words)
    }

    private func day(_ b: TimeDial.Bar) -> some View {
        let isToday: Bool = b.day == today
        let letters: String = String(Days.shortDay(b.day).prefix(3))
        return Button { pick(b.day) } label: {
            VStack(spacing: 5) {
                Text(b.spent > 0 ? TimeLog.spentShort(b.spent) : " ").font(.nx(.caption2)).foregroundStyle(Kit.muted).lineLimit(1).minimumScaleFactor(0.6)
                column(b)
                Text(letters).font(.nx(.caption, isToday ? .bold : .regular)).foregroundStyle(isToday ? Theme.accent : Kit.muted).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(b.day == shown ? Kit.page : Color.clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(words(b))
        .accessibilityAddTraits(b.day == shown ? .isSelected : [])
        .accessibilityIdentifier("time-bar-\(b.day)")
    }

    private func column(_ b: TimeDial.Bar) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 7, bottomLeadingRadius: 3, bottomTrailingRadius: 3, topTrailingRadius: 7, style: .continuous)
        let outline: CGFloat = b.planned > 0 ? max(3, tall * CGFloat(b.outline)) : 0
        let fill: CGFloat = b.spent > 0 ? max(2, tall * CGFloat(b.fill)) : 0
        return ZStack(alignment: .bottom) {
            Color.clear
            if outline > 0 {
                shape.fill(Theme.accent.opacity(0.09))
                    .overlay { shape.strokeBorder(Theme.accent.opacity(0.34), lineWidth: 1.5) }
                    .frame(height: outline)
            }
            if fill > 0 { shape.fill(Theme.accent).frame(height: fill) }
        }
        .frame(height: tall)
        .frame(maxWidth: 32)
    }

    private func words(_ b: TimeDial.Bar) -> String {
        let spent: String = b.spent > 0 ? TimeLog.spent(b.spent) : "nothing"
        let planned: String = b.planned >= 60 ? ", \(TimeLog.spent(b.planned)) planned" : ""
        return "\(Days.label(b.day)): \(spent)\(planned)"
    }
}

/// Today in numbers: the ring toward the Study habit's daily goal (when there is one), and when it started, last, the longest
/// stretch and how many sessions.
struct TimeFigures: View {
    let figures: TimeDial.Figures
    /// seconds a day, nil without a goal
    let goal: TimeInterval?
    let wide: Bool

    var body: some View {
        HStack(spacing: wide ? 28 : 18) {
            ring
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 14) {
                fact(figures.started.map { TimeDial.clockAp($0) } ?? "–", "Started")
                fact(figures.running ? "now" : figures.last.map { TimeDial.clockAp($0) } ?? "–", "Last")
                fact(figures.longest > 0 ? TimeLog.spentShort(figures.longest) : "–", "Longest stretch")
                fact("\(figures.sessions)", "Sessions")
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("time-figures")
    }

    private var ring: some View {
        let part: Double = goal.map { min(1, figures.today / $0) } ?? 0
        let side: CGFloat = wide ? 116 : 104
        return ZStack {
            Circle().stroke(Kit.hover, lineWidth: 9)
            if part > 0 {
                Circle().trim(from: 0, to: CGFloat(part)).stroke(Theme.accent, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            VStack(spacing: 1) {
                Text(TimeLog.spentOrZero(figures.today)).font(.nx(.headline)).foregroundStyle(Kit.ink)
                Text(goal.map { "of \(TimeLog.spent($0)) today" } ?? "today").font(.nx(.caption2)).foregroundStyle(Kit.muted)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, 14)
        }
        .frame(width: side, height: side)
        .accessibilityElement(children: .combine)
    }

    private func fact(_ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.nx(.headline)).foregroundStyle(Kit.ink)
            Text(name).font(.nx(.caption)).foregroundStyle(Kit.muted)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
    }
}

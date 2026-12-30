import SwiftUI
import NexusCore

// The Time screen's week (Dec 22 2026, redrawn Dec 28 as the laptop's time/Overview.tsx Week): each day an
// outline of what the Planner has on it, filled by what was tracked. The arithmetic is NexusCore TimeDial.

/// The week as bars; a tap on a day puts it in the band above.
struct TimeWeekCard: View {
    let bars: [TimeDial.Bar]
    let shown: String
    let today: String
    let pick: (String) -> Void
    /// weeks to go: -1, 1, or 0 for this week
    let move: (Int) -> Void
    /// the week's focus sessions
    let focuses: (count: Int, seconds: TimeInterval)

    @Environment(\.space) private var space
    private var thisWeek: Bool { bars.contains { $0.day == today } }
    private var total: TimeInterval { bars.reduce(0) { $0 + $1.spent } }
    private let tall: CGFloat = 112

    var body: some View {
        TimePart(thisWeek ? "This week" : "Week of \(Days.label(bars.first?.day ?? today).dropFirst(4))", say: total > 0 ? TimeLog.spentShort(total) : thisWeek ? "nothing yet" : "", id: "week") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(bars) { b in day(b) }
                }
                if let words = TimeDial.emptyWeek(bars, thisWeek: thisWeek) {
                    said(words).accessibilityIdentifier("time-week-none")
                } else if focuses.count > 0 {
                    said("\(focuses.count) focus session\(focuses.count == 1 ? "" : "s"), \(TimeLog.spent(focuses.seconds))")
                }
                if !thisWeek {
                    Button("Back to this week") { move(0) }.softButton().controlSize(.small).accessibilityIdentifier("time-week-now")
                }
            }
        } trailing: {
            HStack(spacing: 0) {
                arrow("chevron.left", "The week before", "time-week-back") { move(-1) }
                arrow("chevron.right", "The week after", "time-week-after") { move(1) }
            }
        }
    }

    private func said(_ words: String) -> some View {
        Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
    }

    private func arrow(_ icon: String, _ words: String, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: icon).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                .frame(width: max(36, space.tap), height: space.tap).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(words)
        .accessibilityIdentifier(id)
    }

    private func day(_ b: TimeDial.Bar) -> some View {
        let isToday: Bool = b.day == today
        let letters: String = String(Days.shortDay(b.day).prefix(3))
        return Button { pick(b.day) } label: {
            VStack(spacing: 5) {
                Text(b.spent > 0 ? TimeLog.spentShort(b.spent) : " ").font(.nx(.caption2)).foregroundStyle(Kit.muted).lineLimit(1).minimumScaleFactor(0.6)
                column(b, isToday: isToday)
                Text(isToday ? "Today" : letters).font(.nx(.caption, isToday ? .bold : .regular)).foregroundStyle(isToday ? Theme.accent : Kit.muted).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(b.day == shown ? Kit.hover : Color.clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(words(b))
        .accessibilityAddTraits(b.day == shown ? .isSelected : [])
        .accessibilityIdentifier("time-bar-\(b.day)")
    }

    private func column(_ b: TimeDial.Bar, isToday: Bool) -> some View {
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
            if fill > 0 { shape.fill(Theme.accent.opacity(isToday ? 1 : 0.55)).frame(height: fill) }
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

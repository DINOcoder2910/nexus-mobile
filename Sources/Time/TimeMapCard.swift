import SwiftUI
import NexusCore

// The Time screen's day as a line and the last five weeks as squares (Dec 24 2026, the laptop's TimeExtras.tsx DayStats). The
// arithmetic is NexusCore TimeMap. A square opens its day here: the line, and the sessions under it.

/// The shown day's sessions along its hours, each in its subject's colour, with a mark for now.
struct TimeDayLine: View {
    @Environment(NexusStore.self) private var store
    let day: String
    let today: String
    let line: [TimeMap.Stretch]
    let now: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(day == today ? "Today, hour by hour" : "\(Days.label(day)), hour by hour").font(.nx(.headline)).foregroundStyle(Kit.ink).lineLimit(1)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Kit.hover)
                    ForEach(line) { s in
                        RoundedRectangle(cornerRadius: 3, style: .continuous).fill(color(s.entry))
                            .frame(width: max(3, g.size.width * CGFloat(s.to - s.from)))
                            .offset(x: g.size.width * CGFloat(s.from))
                    }
                    if let now {
                        Rectangle().fill(Kit.ink).frame(width: 1.5).offset(x: g.size.width * CGFloat(now))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .frame(height: 28)
            HStack(spacing: 0) {
                let hours: [String] = TimeMap.hours()
                ForEach(hours.indices, id: \.self) { i in
                    if i > 0 { Spacer(minLength: 0) }
                    Text(hours[i]).font(.nx(.caption2)).foregroundStyle(Kit.muted).monospacedDigit()
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words)
        .accessibilityIdentifier("time-day-line")
    }

    /// study time counts toward the class it names; time on neither is grey
    private func color(_ e: TimeLog.Entry) -> Color {
        let study: String? = e.task.hasPrefix(TimeTracker.study) ? String(e.task.dropFirst(TimeTracker.study.count)) : nil
        return store.color(workstream: study ?? store.task(e.task)?.workstream)
    }

    private var words: String {
        if line.isEmpty { return "Nothing tracked" }
        return line.map { s in
            "\(TimeTracker.shared.title(s.entry, in: store.snapshot)), \(TimeLog.hm(s.entry.start)) to \(s.entry.end.map { TimeLog.hm($0) } ?? "now")"
        }.joined(separator: "; ")
    }
}

/// The last five weeks, a square a day, darker the more was tracked; a tap shows that day.
struct TimeFiveWeeks: View {
    let squares: [TimeMap.Square]
    let shown: String
    let today: String
    let pick: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Last five weeks").font(.nx(.headline)).foregroundStyle(Kit.ink)
                Text(TimeLog.spentOrZero(squares.reduce(0) { $0 + $1.seconds })).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            .lineLimit(1)
            Grid(horizontalSpacing: 5, verticalSpacing: 5) {
                GridRow {
                    ForEach(squares.prefix(7)) { s in
                        Text(String(Days.shortDay(s.day).prefix(1))).font(.nx(.caption2)).foregroundStyle(Kit.muted).accessibilityHidden(true)
                    }
                }
                ForEach(0..<5, id: \.self) { w in
                    GridRow { ForEach(squares.dropFirst(w * 7).prefix(7)) { s in square(s) } }
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("time-five-weeks")
    }

    @ViewBuilder
    private func square(_ s: TimeMap.Square) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        if s.ahead {
            shape.strokeBorder(Kit.line).frame(height: 28).accessibilityHidden(true)
        } else {
            Button { pick(s.day) } label: {
                shape.fill(s.seconds > 0 ? Theme.accent.opacity(0.18 + 0.82 * s.shade) : Kit.hover)
                    .overlay { if s.day == shown { shape.strokeBorder(Kit.ink, lineWidth: 2) } }
                    .frame(height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(s.day == today ? "Today" : Days.label(s.day)): \(s.seconds > 0 ? TimeLog.spent(s.seconds) : "nothing tracked")\(s.met ? ", goal met" : "")")
            .accessibilityAddTraits(s.day == shown ? .isSelected : [])
            .accessibilityIdentifier("time-square-\(s.day)")
        }
    }
}

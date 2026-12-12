import SwiftUI

/// What you started and is still going, as the laptop's Running now row (nexus desktop/src/running.ts): a practice oral, a maths
/// drill round. Their state lives outside the page (OralPracticeRun.kept, MathsDrillRound.kept), so going to another place and back
/// finds them where they were; the sidebar's Running now section shows each with its time and goes back to its place.
@MainActor
@Observable
final class RunningNow {
    static let shared = RunningNow()

    struct Run: Identifiable, Equatable {
        var id: String
        var label: String
        var detail: String
        /// a countdown's end: the row shows the time left
        var until: Date?
        /// a clock's start: the row shows the time so far
        var since: Date?
        /// where it is (the page to go back to)
        var screen: Screen
        /// it ended (papers from photos filed): a tick instead of the dot, shown until tapped (PaperJobsWatch)
        var done: Bool = false
    }

    var runs: [Run] = []

    func put(_ r: Run) {
        if let i = runs.firstIndex(where: { $0.id == r.id }) {
            if runs[i] != r { runs[i] = r }
        } else {
            runs.append(r)
        }
    }

    func clear(_ id: String) {
        runs.removeAll { $0.id == id }
    }
}

/// The sidebar's Running now rows (Sidebar.swift, under the timer): one per run, a tap goes back to its place.
struct RunningNowRows: View {
    @Binding var selection: Screen?
    private var now: RunningNow { .shared }

    var body: some View {
        ForEach(now.runs) { r in
            Button { PaperJobsWatch.opened(r.id); if r.done { now.clear(r.id) }; selection = r.screen } label: {
                HStack(spacing: 10) {
                    if r.done { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent) } else { TimerDot() }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(r.label).lineLimit(1).foregroundStyle(.primary)
                        Text(r.detail).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(Self.clock(r, ctx.date)).font(.nx(.callout)).monospacedDigit().foregroundStyle(Theme.accent)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("running-now")
        }
    }

    /// "2:56" left, "4:05" so far, or "time up"
    static func clock(_ r: RunningNow.Run, _ at: Date) -> String {
        var secs = 0
        if let u = r.until {
            secs = Int(u.timeIntervalSince(at).rounded(.up))
            if secs <= 0 { return "time up" }
        } else if let s = r.since {
            secs = Int(at.timeIntervalSince(s))
        } else {
            return ""
        }
        let m = secs / 60
        let s = secs % 60
        return "\(m):" + (s < 10 ? "0\(s)" : "\(s)")
    }
}

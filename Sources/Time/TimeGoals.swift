import SwiftUI
import NexusCore

/// Time's Goals tab: hours a week for every class and project (workstream.yaml `week_goal`, the same goals on the laptop).
struct TimeGoals: View {
    @Environment(NexusStore.self) private var store

    var body: some View {
        List {
            Section {
                ForEach(open) { w in
                    HStack(spacing: 10) {
                        Circle().fill(store.color(workstream: w.id)).frame(width: 8, height: 8)
                        Text(w.name).lineLimit(1)
                        Spacer(minLength: 8)
                        Menu { GoalChoices(w: w) } label: { Text(said(w)).monospacedDigit() }
                            .accessibilityIdentifier("goal-" + w.id)
                    }
                }
            } footer: {
                Text("By class on the Timer tab shows each bar filling toward its goal. The laptop shows the same goals.")
            }
        }
        .refreshable { store.reload() }
        .accessibilityIdentifier("time-goals")
    }

    private var open: [Workstream] {
        var out: [Workstream] = []
        for w in store.snapshot.workstreams.values where !w.parked && !w.finished && w.kind != "school" { out.append(w) }
        out.sort { $0.name < $1.name }
        return out
    }

    private func said(_ w: Workstream) -> String {
        guard let m = w.weekGoal else { return "No goal" }
        let sec: TimeInterval = TimeInterval(m) * 60
        return TimeLog.spent(sec) + " a week"
    }
}

/// A subject's weekly goal: 1 to 10 hours, or none (workstream.yaml `week_goal`, as the laptop's Time › By subject writes it).
struct GoalChoices: View {
    @Environment(NexusStore.self) private var store
    let w: Workstream

    /// The goals offered, in minutes (the laptop's field takes any; these cover a class to a big project).
    static let minutes: [Int] = [60, 120, 180, 300, 480, 600]

    var body: some View {
        ForEach(Self.minutes, id: \.self) { m in
            let h: Int = m / 60
            Button { store.weekGoal(w, m) } label: {
                if w.weekGoal == m { Label("\(h) h", systemImage: "checkmark") } else { Text("\(h) h") }
            }
        }
        if w.weekGoal != nil {
            Button(role: .destructive) { store.weekGoal(w, nil) } label: { Label("No goal", systemImage: "xmark") }
        }
    }
}

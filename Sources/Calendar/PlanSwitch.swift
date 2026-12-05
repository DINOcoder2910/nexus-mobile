import SwiftUI

/// The laptop's one head for the week (Dec 5): Lanes (the Planner), Time (the Calendar's hours) and Agenda (the Calendar's
/// list), on both the Planner's and the Calendar's bars, so the two read as one place.
struct PlanSwitch: View {
    enum Way: String, CaseIterable, Identifiable {
        case lanes = "Lanes", time = "Time", agenda = "Agenda"
        var id: String { rawValue }
    }

    let on: Way
    @AppStorage("calMode") private var calMode = Device.isPhone ? CalMode.day.rawValue : CalMode.week.rawValue

    var body: some View {
        Picker("Plan view", selection: Binding(get: { on }, set: { go($0) })) {
            ForEach(Way.allCases) { w in Text(w.rawValue).tag(w) }
        }
        .pickerStyle(.segmented)
        .fixedSize()
        .accessibilityIdentifier("plan-switch")
    }

    private func go(_ to: Way) {
        guard to != on else { return }
        switch to {
        case .lanes:
            WindowRouter.shared.link = URL(string: "nexus://planner")
        case .time:
            if calMode == CalMode.list.rawValue { calMode = Device.isPhone ? CalMode.day.rawValue : CalMode.week.rawValue }
            WindowRouter.shared.link = URL(string: "nexus://calendar")
        case .agenda:
            calMode = CalMode.list.rawValue
            WindowRouter.shared.link = URL(string: "nexus://calendar")
        }
    }
}

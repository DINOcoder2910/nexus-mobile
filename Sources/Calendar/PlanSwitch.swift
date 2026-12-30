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

    /// The Planner's lanes (the iPhone's Calendar has them in its view menu).
    static func planner() { WindowRouter.shared.link = URL(string: "nexus://planner") }

    private func go(_ to: Way) {
        guard to != on else { return }
        if to == .lanes { Self.planner() } else { Self.calendar(list: to == .agenda, mode: $calMode) }
    }

    /// The Calendar on its hours, or on its list (the iPhone's Planner has both in its view menu).
    static func calendar(list: Bool, mode: Binding<String>) {
        if list {
            mode.wrappedValue = CalMode.list.rawValue
        } else if mode.wrappedValue == CalMode.list.rawValue {
            mode.wrappedValue = Device.isPhone ? CalMode.day.rawValue : CalMode.week.rawValue
        }
        WindowRouter.shared.link = URL(string: "nexus://calendar")
    }
}

/// The switch in a page's bar: in the title's place on the iPhone; on the iPad in a glass of its own (iOS 26 puts neighbouring
/// buttons on one glass, and the switch, which has its own, was drawn over them).
struct PlanSwitchBar: ToolbarContent {
    let on: PlanSwitch.Way

    var body: some ToolbarContent {
        if #available(iOS 26.0, *), !Device.isPhone { ToolbarSpacer(.fixed, placement: .topBarTrailing) }
        ToolbarItem(placement: Device.isPhone ? .principal : .topBarTrailing) { PlanSwitch(on: on) }
    }
}

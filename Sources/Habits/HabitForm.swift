import NexusCore
import SwiftUI

/// A habit's own card, new or changed (the laptop's HabitForm.tsx): what it is, how it is counted, its goal, how often, when in the
/// day, and whether it is one to NOT do.
struct HabitForm: View {
    let habit: HabitBoard.Habit?
    let onSave: ([(String, JSONValue)]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var kind: String
    /// in the kind's own measure: glasses, minutes; sleep and study in minutes too
    @State private var goal: Double
    @State private var unit: String
    @State private var often: Often
    @State private var days: Set<String>
    @State private var week: Int
    @State private var when: String
    @State private var avoid: Bool

    enum Often: Hashable { case every, days, week }
    private static let weekdays: [(String, String)] = [("mon", "Mon"), ("tue", "Tue"), ("wed", "Wed"), ("thu", "Thu"), ("fri", "Fri"), ("sat", "Sat"), ("sun", "Sun")]

    init(habit: HabitBoard.Habit?, onSave: @escaping ([(String, JSONValue)]) -> Void) {
        self.habit = habit
        self.onSave = onSave
        let on: [String] = (habit?.days ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let perWeek: Bool = habit?.perWeek == true
        _name = State(initialValue: habit?.name ?? "")
        _kind = State(initialValue: habit?.kind ?? "check")
        _goal = State(initialValue: habit?.goal ?? 1)
        _unit = State(initialValue: habit?.unit ?? "")
        _often = State(initialValue: perWeek ? .week : on.isEmpty ? .every : .days)
        _days = State(initialValue: on.isEmpty ? ["mon", "tue", "wed", "thu", "fri"] : Set(on))
        _week = State(initialValue: perWeek ? max(1, habit?.weekPer ?? 3) : 3)
        _when = State(initialValue: habit?.when ?? "anytime")
        _avoid = State(initialValue: habit?.avoid ?? false)
    }

    private var hours: Bool { kind == "sleep" || kind == "study" }
    private var ready: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && !(often == .days && days.isEmpty) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name (Drink water, Stretch…)", text: $name).accessibilityIdentifier("habit-form-name")
                    Picker("Counts", selection: $kind) {
                        Text("Yes or no").tag("check")
                        Text("A number").tag("count")
                        Text("Minutes").tag("minutes")
                        Text("Sleep").tag("sleep")
                        Text("Study time").tag("study")
                    }
                    .accessibilityIdentifier("habit-form-kind")
                    goalRow
                }
                Section {
                    Picker("How often", selection: $often) {
                        Text("Every day").tag(Often.every)
                        Text("Some days").tag(Often.days)
                        Text("Times a week").tag(Often.week)
                    }
                    .accessibilityIdentifier("habit-form-often")
                    if often == .days { dayChips }
                    if often == .week { Stepper("\(week) a week", value: $week, in: 1...7) }
                    Picker("When", selection: $when) {
                        Text("Morning").tag("morning")
                        Text("Any time").tag("anytime")
                        Text("Evening").tag("evening")
                    }
                }
                if kind == "check" {
                    Section { Toggle("A habit to NOT do (a day counts unless you press it)", isOn: $avoid).accessibilityIdentifier("habit-form-avoid") }
                }
            }
            .navigationTitle(habit == nil ? "New habit" : "Change the habit")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: kind) { _, k in goal = Self.usual(k) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(habit == nil ? "Add it" : "Save") { onSave(args); dismiss() }
                        .disabled(!ready)
                        .accessibilityIdentifier("habit-form-save")
                }
            }
        }
    }

    @ViewBuilder
    private var goalRow: some View {
        if hours {
            Stepper("Goal: \(HabitBoard.dur(goal))", value: $goal, in: 15...1440, step: 15)
        } else if kind == "count" || kind == "minutes" {
            HStack {
                Text(kind == "count" ? "Goal a day" : "Minutes a day")
                Spacer()
                TextField("Goal", value: $goal, format: .number)
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 90)
                    .accessibilityIdentifier("habit-form-goal")
            }
            if kind == "count" { TextField("Of what (glasses, pages…)", text: $unit).accessibilityIdentifier("habit-form-unit") }
        }
    }

    private var dayChips: some View {
        FlowRow(spacing: 6) {
            ForEach(Self.weekdays, id: \.0) { id, label in
                let on: Bool = days.contains(id)
                Button(label) { if on { days.remove(id) } else { days.insert(id) } }
                    .buttonStyle(KitButtonStyle(kind: on ? .primary : .tone, small: true))
                    .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    /// what a kind usually asks
    private static func usual(_ kind: String) -> Double {
        switch kind {
        case "count": return 8
        case "minutes": return 20
        case "sleep": return 480
        case "study": return 120
        default: return 1
        }
    }

    private var args: [(String, JSONValue)] {
        let picked: String = Self.weekdays.map(\.0).filter { days.contains($0) }.joined(separator: ",")
        var a: [(String, JSONValue)] = []
        if let habit { a.append(("id", .string(habit.id))) }
        a.append(("name", .string(name.trimmingCharacters(in: .whitespaces))))
        a.append(("kind", .string(kind)))
        a.append(("goal", .number(goal > 0 ? goal : Self.usual(kind))))
        a.append(("unit", .string(kind == "count" ? unit.trimmingCharacters(in: .whitespaces) : "")))
        a.append(("days", .string(often == .days ? picked : "")))
        a.append(("week", .number(often == .week ? Double(week) : 0)))
        a.append(("when", .string(when)))
        a.append(("avoid", .bool(kind == "check" && avoid)))
        return a
    }
}

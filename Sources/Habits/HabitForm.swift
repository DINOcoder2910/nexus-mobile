import NexusCore
import SwiftUI

/// A habit at the side of Habits, or a new one in the same place (the laptop's HabitForm.tsx): how it has gone, then what it is, how
/// it is counted, its goal, how often, when in the day, and whether it is one to NOT do. Its foot saves, makes today a rest day and
/// puts it away. As on the laptop, closing it leaves what wasn't saved. What it sends: NexusCore HabitDraft.
struct HabitForm: View {
    /// as the page has it now, nil for a new one
    let habit: HabitBoard.Habit?
    /// for a new one: the starters not taken yet
    var starters: [HabitStarter] = []
    let acts: HabitActs
    /// false when it didn't work (the bar says why): the words stay
    let onSave: ([(String, JSONValue)]) async -> Bool
    let close: () -> Void
    @State private var draft: HabitDraft
    /// the goal as typed: a field bound to a number only says so once it is left, and Save would stay off till then
    @State private var goal: String
    @State private var saving = false

    // ("Yes/no", which the laptop says as "Yes or no": five choices in a 360-point side cut the longer one short)
    private static let kinds: [(String, String)] = [("check", "Yes/no"), ("count", "Number"), ("minutes", "Minutes"), ("sleep", "Sleep"), ("study", "Study")]
    private static let parts: [(String, String)] = [("morning", "Morning"), ("anytime", "Any time"), ("evening", "Evening")]

    init(habit: HabitBoard.Habit?, starters: [HabitStarter] = [], acts: HabitActs, onSave: @escaping ([(String, JSONValue)]) async -> Bool,
         close: @escaping () -> Void) {
        self.habit = habit
        self.starters = starters
        self.acts = acts
        self.onSave = onSave
        self.close = close
        let d = HabitDraft(habit)
        _draft = State(initialValue: d)
        _goal = State(initialValue: Self.typed(d.goal))
    }

    var body: some View {
        Detail(habit?.name ?? "New habit", id: habit?.id ?? "", onClose: close) {
            if let habit { facts(habit) }
            if !starters.isEmpty { suggestions }
            fields
            // (the iPad's feedback button stands above the foot here: the last field scrolls clear of it)
            if habit != nil && !Device.isPhone { Color.clear.frame(height: 48).accessibilityHidden(true) }
        } head: {
            if let habit {
                Text(HabitBoard.now(habit)).font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit().lineLimit(1)
                    .accessibilityIdentifier("habit-side-now")
            }
        } foot: {
            foot
        }
    }

    // MARK: how it has gone

    private func facts(_ h: HabitBoard.Habit) -> some View {
        DetailFacts([
            DetailFact("In a row", HabitBoard.span(h, h.streak)),
            DetailFact("Best", h.best > 0 ? HabitBoard.span(h, h.best) : nil),
            DetailFact("This week", HabitBoard.weekWords(h)),
            DetailFact("Strength") {
                Text("\(h.strength)%").accessibilityHint("How steady it is lately: a missed day dents it").accessibilityIdentifier("habit-strength")
            },
            DetailFact("Since", h.since.isEmpty ? nil : Days.label(h.since)),
        ])
    }

    private var suggestions: some View {
        DetailPart("Add one of these") {
            FlowRow(spacing: 8) {
                ForEach(starters) { s in
                    Button { Task { if await onSave(s.habit) { close() } } } label: { Label(s.name, systemImage: "plus") }
                        .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                        .accessibilityLabel(s.name)
                        .accessibilityIdentifier("habit-starter")
                }
            }
        }
    }

    // MARK: its fields

    @ViewBuilder private var fields: some View {
        DetailPart(starters.isEmpty ? "Name" : "Or your own") {
            TextField("Drink water", text: $draft.name)
                .textFieldStyle(.kit)
                .submitLabel(.done)
                .onSubmit { if draft.canSave { save() } }
                .accessibilityLabel("Name")
                .accessibilityIdentifier("habit-form-name")
        }
        DetailPart("Counted as") {
            choice("Counted as", Self.kinds, Binding(get: { draft.kind }, set: { k in
                draft.count(as: k)
                goal = Self.typed(draft.goal)
            }), "habit-form-kind")
        }
        if draft.kind != "check" { DetailPart("Goal a day") { goalRow } }
        DetailPart("How often") {
            VStack(alignment: .leading, spacing: 10) {
                Picker("How often", selection: $draft.often) {
                    Text("Every day").tag(HabitDraft.Often.every)
                    Text("Some days").tag(HabitDraft.Often.days)
                    Text("Times a week").tag(HabitDraft.Often.week)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("habit-form-often")
                if draft.often == .days { dayChips }
                if draft.often == .week {
                    Stepper("\(draft.week) a week, any days", value: $draft.week, in: 1...7).accessibilityIdentifier("habit-form-week")
                }
            }
        }
        DetailPart("When") { choice("When", Self.parts, $draft.when, "habit-form-when") }
        if draft.kind == "check" {
            Toggle(isOn: $draft.avoid) {
                Text("A habit to NOT do").font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                Text("A day counts unless you press it").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            .accessibilityIdentifier("habit-form-avoid")
        }
    }

    private func choice(_ name: String, _ all: [(String, String)], _ on: Binding<String>, _ id: String) -> some View {
        Picker(name, selection: on) {
            ForEach(all, id: \.0) { Text($0.1).accessibilityLabel($0.1.replacingOccurrences(of: "/", with: " or ")).tag($0.0) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private var goalRow: some View {
        if draft.kind == "sleep" || draft.kind == "study" {
            VStack(alignment: .leading, spacing: 6) {
                Stepper(HabitBoard.dur(draft.goal), value: $draft.goal, in: 15...1440, step: 15).accessibilityIdentifier("habit-form-hours")
                Text(draft.kind == "study" ? "Counted from the time your timers track, on any device." : "From the night you log, or Apple Health.")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            HStack(spacing: 8) {
                TextField(Self.typed(HabitDraft.usual(draft.kind)), text: $goal)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.kit)
                    .frame(width: 96)
                    .onChange(of: goal) { _, g in draft.goal = Double(g.replacingOccurrences(of: ",", with: ".")) ?? 0 }
                    .accessibilityLabel("Goal a day")
                    .accessibilityIdentifier("habit-form-goal")
                if draft.kind == "count" {
                    TextField("glasses", text: $draft.unit)
                        .textFieldStyle(.kit)
                        .accessibilityLabel("Of what")
                        .accessibilityIdentifier("habit-form-unit")
                } else {
                    Text("minutes").foregroundStyle(Kit.muted)
                }
            }
        }
    }

    private var dayChips: some View {
        FlowRow(spacing: 6) {
            ForEach(HabitDraft.weekdays, id: \.self) { d in
                let on: Bool = draft.days.contains(d)
                Button(d.prefix(1).uppercased() + d.dropFirst()) { if on { draft.days.remove(d) } else { draft.days.insert(d) } }
                    .buttonStyle(KitButtonStyle(kind: on ? .primary : .tone, small: true))
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("habit-form-day-\(d)")
            }
        }
    }

    // MARK: what to do about it

    @ViewBuilder private var foot: some View {
        Button(habit == nil ? "Add it" : "Save", action: save)
            .mainButton()
            .disabled(!draft.canSave || saving)
            .accessibilityIdentifier("habit-form-save")
        if let habit {
            if habit.due {
                Button(habit.skipped ? "Not a rest day" : "Rest day today") { acts.rest(habit) }
                    .softButton()
                    .accessibilityHint("Today doesn't count, and the streak holds")
                    .accessibilityIdentifier("habit-side-skip")
            }
            Button("Put away") { acts.putAway(habit) }
                .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                .accessibilityHint("Its days are kept, and More brings it back")
                .accessibilityIdentifier("habit-side-away")
                .ownFoot() // (three buttons fill the foot of a 360-point side: the feedback button covered this one)
        }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        Task {
            let ok = await onSave(draft.args)
            saving = false
            if ok { close() }
        }
    }

    /// 8 as "8", 2.5 as "2.5"
    private static func typed(_ goal: Double) -> String {
        goal == goal.rounded() && abs(goal) < 1_000_000 ? String(Int(goal)) : String(goal)
    }
}

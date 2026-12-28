import NexusCore
import SwiftUI

/// Pick (Dec 28 2026, the laptop's `pickDay` in SlipRow.tsx): the coming days by name, any other day typed as capture reads it, and
/// under a line what else can be done with the task. The evening's choices and the Weekly review's rows share it.
///
///     DayPickMenu(today: store.today, from: 0, on: nil, id: "review-pick", onDay: { day in … }) words: { Text("Pick") } more: { Button("Let go") { … } }
struct DayPickMenu<Words: View, More: View>: View {
    let today: String
    /// the first day offered, in days from today
    var from = 2
    /// the day it holds now, ticked
    var on: String?
    let id: String
    let onDay: (String) -> Void
    @ViewBuilder let words: () -> Words
    @ViewBuilder let more: () -> More

    @Environment(NexusStore.self) private var store
    @State private var asking = false
    @State private var typed = ""

    var body: some View {
        Menu {
            ForEach(DayPut.days(today: today, from: from), id: \.day) { d in
                Button { onDay(d.day) } label: {
                    if on == d.day { Label(d.words, systemImage: "checkmark") } else { Text(d.words) }
                }
                .accessibilityIdentifier("pick-day-\(d.day)")
            }
            Button { typed = ""; asking = true } label: { Label("Another day…", systemImage: "calendar") }
                .accessibilityIdentifier("pick-type")
            if More.self != EmptyView.self { Divider() }
            more()
        } label: { words() }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .alert("Plan it for", isPresented: $asking) {
            TextField("thu, 12 jan, next mon…", text: $typed)
            Button("Cancel", role: .cancel) {}
            Button("Set", action: set).accessibilityIdentifier("pick-set")
        } message: { Text("As capture reads it.") }
    }

    private func set() {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let p = CaptureParse.parseLine("x on \(text)", in: nil, today: store.today, commands: false)
        guard p.kind == .task, let d = p.facts.plan.first.map({ String($0.prefix(10)) }) else {
            store.toast = .init(message: "Nexus couldn't read “\(text)” as a day")
            return
        }
        if d >= today { onDay(d) } else { store.toast = .init(message: "That day has passed") }
    }
}

extension DayPickMenu where More == EmptyView {
    init(today: String, from: Int = 2, on: String? = nil, id: String, onDay: @escaping (String) -> Void, @ViewBuilder words: @escaping () -> Words) {
        self.init(today: today, from: from, on: on, id: id, onDay: onDay, words: words, more: { EmptyView() })
    }
}

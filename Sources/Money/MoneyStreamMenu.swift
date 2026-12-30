import NexusCore
import SwiftUI

/// What can be done with a stream: its row's menu, and a hold on it in the table look.
struct MoneyStreamMenu: View {
    @Environment(NexusStore.self) private var store
    let model: MoneyModel
    let s: MoneyMap.Stream

    /// nobody has started it
    private var idea: Bool { model.isIdea(s) }

    var body: some View {
        if !s.next.isEmpty {
            Button { Task { await model.done(s, store) } } label: { Label("Done with this step", systemImage: "checkmark") }
            Button { model.talk(s) } label: { Label("Talk it through with Claude", systemImage: "sparkles") }
        }
        if idea { Button { to("moving") } label: { Label("Start it", systemImage: "play") }.accessibilityIdentifier("money-start-it") }
        if s.open { Button { Task { await model.aside(s, store) } } label: { Label("Set aside", systemImage: "tray.and.arrow.down") }.accessibilityIdentifier("money-aside-it") }
        SwiftUI.Section("State") {
            // (one nobody has started isn't moving, whatever it says when nothing is written)
            ForEach(idea ? model.states.filter { $0 != "moving" } : model.states, id: \.self) { st in
                Button { if st != s.state { to(st) } } label: {
                    if st == s.state { Label(MoneyMap.stateWord(st), systemImage: "checkmark") } else { Text(MoneyMap.stateWord(st)) }
                }
            }
        }
    }

    private func to(_ state: String) { Task { await model.set(s.id, [("state", .string(state))], store) } }
}

/// The next step, typed in its place: Return or leaving keeps it, Escape (or clearing it) puts it back.
struct MoneyStepField: View {
    let id: String
    let title: String
    let was: String
    let open: Bool
    let save: (String) -> Void

    @State private var text: String
    @State private var sent: String?
    @FocusState private var typing: Bool

    init(id: String, title: String, was: String, open: Bool, save: @escaping (String) -> Void) {
        self.id = id
        self.title = title
        self.was = was
        self.open = open
        self.save = save
        _text = State(initialValue: was)
    }

    var body: some View {
        TextField(open ? "What is its next step?" : "No next step", text: $text, axis: .vertical)
            .font(.nx(.callout))
            .lineLimit(1...5)
            .padding(.horizontal, 10).padding(.vertical, 9)
            .frame(minHeight: 44)
            .background {
                RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).fill(box)
                    .contentShape(Rectangle()).onTapGesture { typing = true }
            }
            .overlay { RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).strokeBorder(line).allowsHitTesting(false) }
            .focused($typing)
            .submitLabel(.done)
            .onChange(of: text) { old, t in
                // a box that grows takes Return as a new line: here it keeps the step (pasted lines just join up)
                let returns = t.filter { $0 == "\n" }.count
                guard returns > 0 else { return }
                text = t.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
                // the last letters and Return can come in one change when the app is busy
                guard returns == 1 && (t.hasSuffix("\n") || t.count == old.count + 1) else { return }
                keep()
                typing = false
            }
            .onChange(of: typing) { _, now in if now { sent = nil } else { keep() } }
            .onChange(of: was) { _, new in if !typing { text = new } }
            .onDisappear { keep() }
            .onKeyPress(.escape) {
                text = was
                typing = false
                return .handled
            }
            .accessibilityLabel("Next step of \(title)")
            .accessibilityIdentifier("money-next-\(id)")
    }

    private var asks: Bool { open && was.isEmpty }
    private var box: Color { typing || asks ? Kit.page : .clear }
    private var line: Color { typing ? Theme.accent : asks ? Kit.line : .clear }

    private func keep() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { text = was; return }
        guard t != was, t != sent else { return }
        sent = t
        save(t)
    }
}

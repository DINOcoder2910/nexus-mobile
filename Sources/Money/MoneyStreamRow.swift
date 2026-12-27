import NexusCore
import SwiftUI

/// One stream in Money's table: its next step typed where it stands, whose move it is, what it could bring, when it last moved, and its
/// state. Columns with room, lines on the iPhone and in a narrow window. Its name opens its page.
struct MoneyStreamRow: View {
    @Environment(NexusStore.self) private var store
    let model: MoneyModel
    let s: MoneyMap.Stream
    let wide: Bool
    /// opens its page
    let press: () -> Void

    /// the columns' widths, the heading's too
    static let nameWidth: CGFloat = 190
    static let whoWidth: CGFloat = 104
    static let worthWidth: CGFloat = 108

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if wide { columns } else { lines }
        }
        .padding(.vertical, 4)
        .opacity(s.open ? 1 : 0.6)
        .listRowBackground(Kit.rests)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("money-stream-\(s.id)")
    }

    static func heading() -> some View {
        HStack(spacing: 14) {
            Text("Idea").frame(width: nameWidth, alignment: .leading)
            Text("Next step").frame(maxWidth: .infinity, alignment: .leading)
            Text("Whose move").frame(width: whoWidth, alignment: .leading)
            Text("Could bring").frame(width: worthWidth, alignment: .leading)
            Color.clear.frame(width: 44, height: 1)
        }
        .font(.nx(.footnote)).foregroundStyle(Kit.faint).lineLimit(1)
        .accessibilityHidden(true)
    }

    private var columns: some View {
        HStack(alignment: .center, spacing: 14) {
            name.frame(width: Self.nameWidth, alignment: .leading)
            step.frame(maxWidth: .infinity, alignment: .leading)
            who.frame(width: Self.whoWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(amount).font(.nx(.subheadline, hasWorth ? .medium : .regular)).foregroundStyle(hasWorth ? Kit.ink : Kit.faint).monospacedDigit()
                moved
            }
            .frame(width: Self.worthWidth, alignment: .leading)
            menu
        }
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                name
                Spacer(minLength: 0)
                menu
            }
            // under the name, past its dot (the step's own words start 10 in from its box)
            step.padding(.leading, 9)
            FlowRow(spacing: 10) {
                who
                Text(hasWorth ? "\(amount) a month" : amount).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                moved
            }
            .padding(.leading, 19)
        }
    }

    private var hasWorth: Bool { (s.worth ?? 0) > 0 }
    private var amount: String { hasWorth ? MoneyMap.rupees(s.worth ?? 0) : "No amount" }

    private var moved: some View {
        Text(MoneyMap.movedWord(s.quiet)).font(.nx(.footnote)).foregroundStyle(s.late && s.quiet < 999 ? Theme.soon : Kit.muted)
            .accessibilityLabel("Last moved: \(MoneyMap.movedWord(s.quiet))")
    }

    private var name: some View {
        Button(action: press) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                MoneyDot(colour: model.colours[s.id])
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.title).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                    Text(under).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                .multilineTextAlignment(.leading)
            }
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens its page")
        .accessibilityIdentifier("money-open-\(s.id)")
    }

    /// its verdict, its state when it isn't simply moving, the brands it is part of
    private var under: String {
        ([s.verdict.word] + (s.state == "moving" ? [] : [s.stateWord]) + model.brandNames(s.id)).joined(separator: " · ")
    }

    private var step: some View {
        VStack(alignment: .leading, spacing: 4) {
            MoneyStepField(id: s.id, title: s.title, was: s.next, open: s.open) { words in Task { await model.set(s.id, [("next", .string(words))], store) } }
            if s.whose == .other && !s.waits.isEmpty { Text("Waiting for \(s.waits)").font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.leading, 10) }
        }
    }

    private var who: some View {
        HStack(spacing: 5) {
            if s.whose == .claude { Image(systemName: "sparkles") }
            if s.whose == .other { Image(systemName: "clock") }
            Text(MoneyMap.whoWord(s.who))
        }
        .font(.nx(.footnote, .medium))
        .foregroundStyle(s.whose == .claude ? Theme.claude : Kit.muted)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Whose move: \(MoneyMap.whoWord(s.who))")
    }

    private var menu: some View {
        Menu {
            MoneyStreamMenu(model: model, s: s)
        } label: {
            Image(systemName: "ellipsis").font(.nx(.body, .medium)).foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("More for \(s.title)")
        .accessibilityIdentifier("money-menu-\(s.id)")
    }
}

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

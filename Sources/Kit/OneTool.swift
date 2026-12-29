import SwiftUI

// The three states and the one bar every place and tool shares (his ask Dec 22 2026, "everything should feel like one polished tool"):
// the laptop's Loading, Problem and ToolBar (nexus desktop/src/parts/), with the iPad's and iPhone's own controls. The behaviour they
// follow is nexus docs/one-tool.md. Nothing there yet is EmptyNote (Theme.swift).

/// Something is being fetched or made: what is happening, in words (no dots: the ring says it is going on). Nothing shows for the first
/// moment, so what comes at once never flashes. Claude's work is in Claude's colour, says its time once it is long, and can be stopped.
struct LoadingNote: View {
    let what: String
    /// resting shapes for the rows on their way (0: only the line)
    var rows = 0
    var claude = false
    /// when it began: past ten seconds the time shows
    var since: Date?
    var onStop: (() -> Void)?
    /// show at once (he pressed something and waits for it)
    var now = false
    /// in the middle of an empty page, instead of on its line in a list or a card
    var page = false
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            line
            if rows > 0 {
                ForEach(0..<rows, id: \.self) { i in
                    RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).fill(Kit.hover)
                        .frame(height: 40).opacity(i == 0 ? 1 : i == 1 ? 0.7 : 0.4)
                }
                .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: page || rows > 0 ? .infinity : nil, maxHeight: page ? .infinity : nil)
        .opacity(shown || now ? 1 : 0)
        .task {
            try? await Task.sleep(for: .milliseconds(280))
            withAnimation(.easeOut(duration: 0.12)) { shown = true }
        }
    }

    private var line: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small).tint(claude ? Theme.claude : Theme.accent)
            Text(what).font(.nx(.callout)).foregroundStyle(claude ? Theme.claude : Kit.muted)
            if let since { LoadingTime(since: since) }
            if let onStop { Button("Stop", action: onStop).buttonStyle(KitButtonStyle(kind: .plain, small: true)) }
        }
    }
}

private struct LoadingTime: View {
    let since: Date

    var body: some View {
        TimelineView(.periodic(from: since, by: 1)) { t in
            let s = max(0, Int(t.date.timeIntervalSince(since)))
            if s >= 10 {
                Text(s < 60 ? "\(s) s" : "\(s / 60)m \(s % 60)s").font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.faint)
            }
        }
    }
}

/// Something didn't work, said where it happened: what, in plain words, what is still safe, and the one thing to press. The raw words
/// stay under Details. A field typed wrong keeps its own line under the field.
struct ProblemNote: View {
    enum Tone { case warn, bad }
    let what: String
    var safe: String?
    var details: String?
    var tone: Tone = .warn
    var actionLabel = "Try again"
    /// the words' id for UI tests
    var id: String?
    /// the way out: Try again, Sign in again
    var action: (() -> Void)?
    @State private var open = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 14, weight: .medium)).foregroundStyle(colour).padding(.top, 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(what).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(id ?? "problem")
                if let safe { Text(safe).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                if let details {
                    Button(open ? "Hide details" : "Details") { withAnimation(Kit.snap) { open.toggle() } }
                        .buttonStyle(.plain).font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted)
                    if open { Text(details).font(.caption.monospaced()).foregroundStyle(Kit.muted).textSelection(.enabled) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let action {
                Button(actionLabel, action: action).buttonStyle(ProblemButton())
            }
        }
        .padding(12)
        .background(tone == .bad ? Kit.lateWash : Kit.warnWash, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
    }

    private var colour: Color { tone == .bad ? Theme.late : Theme.soon }
}

/// the way out of a problem: on the page's own tone, so it reads as a button on either wash
private struct ProblemButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
            .padding(.horizontal, 12).frame(minHeight: 32)
            .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension View {
    /// A loading line, a problem or an empty place in a list: on the page itself, with no row round it.
    func bareRow() -> some View {
        listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
    }
}

/// One step of undo or redo, for a tool's bar.
struct ToolStep {
    var can: Bool
    var run: () -> Void
}

/// The right of a tool's bar, always in the same order, so a hand finds the same thing in the same spot in every tool: undo and redo,
/// the tool's own quiet buttons, Claude, the one green button, ⋯ for what is used less. `.toolbar { ToolBarItems(undo: …) { … } … }`.
struct ToolBarItems<Own: View, Ask: View, Main: View, More: View>: ToolbarContent {
    var undo: ToolStep?
    var redo: ToolStep?
    /// ⋯ in the page's own ink, where green in the bar means "this one is open" (the book reader)
    var plainMore = false
    @ViewBuilder var own: () -> Own
    @ViewBuilder var claude: () -> Ask
    @ViewBuilder var main: () -> Main
    /// the ⋯ menu's rows (EmptyView: no ⋯)
    @ViewBuilder var more: () -> More

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if let undo { step(undo, "Undo", "arrow.uturn.backward", "z") }
            if let redo { step(redo, "Redo", "arrow.uturn.forward", "z", [.command, .shift]) }
            own()
            claude()
            main()
            if More.self != EmptyView.self {
                Menu { more() } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("More")
                    .accessibilityIdentifier("tool-more")
                    .tint(plainMore ? Kit.ink : Theme.accent)
            }
        }
    }

    private func step(_ s: ToolStep, _ name: String, _ icon: String, _ key: KeyEquivalent, _ with: EventModifiers = .command) -> some View {
        Button(action: s.run) { Label(name, systemImage: icon) }
            .disabled(!s.can)
            .keyboardShortcut(key, modifiers: with)
            .accessibilityIdentifier("tool-\(name.lowercased())")
    }
}

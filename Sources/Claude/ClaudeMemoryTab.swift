import SwiftUI
import NexusCore

/// Claude › Memory (Dec 28 2026, the laptop's desktop/src/claude/MemoryTab.tsx): the topics at the left, their facts (ClaudeMemoryView),
/// and Claude's rules as text at the side. Where there is no room for the two columns, a line over the facts has the topics as a menu
/// and the rules as a sheet.
struct ClaudeMemoryTab: View {
    @Environment(\.space) private var space
    @State private var panes = PanesState()
    @State private var topics: [ClaudeMemory.Topic] = []
    /// the topic shown alone; nil: every one
    @State private var topic: String?

    /// (a topic whose last fact went is no topic any more)
    private var shown: ClaudeMemory.Topic? { topics.first { $0.name == topic } }
    private var facts: Int { topics.reduce(0) { $0 + $1.facts.count } }

    var body: some View {
        Panes(picked: .constant(String?.none), state: $panes) {
            VStack(spacing: 0) {
                if panes.leftFolded || panes.restHidden { ways }
                ClaudeMemoryView(place: true, topic: shown?.name) { topics = $0 }
            }
        } side: { _ in
            EmptyView()
        } rest: {
            ClaudeRulesText()
        } left: {
            column
        }
    }

    private var ways: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { waysIn(spread: true) }
            VStack(alignment: .leading, spacing: 0) { waysIn(spread: false) }
        }
        .font(.nx(.subheadline, .medium))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, space.colPad)
        .padding(.top, 6)
    }

    @ViewBuilder private func waysIn(spread: Bool) -> some View {
        if panes.leftFolded && topics.count > 1 {
            Menu {
                Picker("Topic", selection: $topic) {
                    Text("Every topic").tag(String?.none)
                    ForEach(topics) { t in Text("\(t.title) (\(t.facts.count))").tag(String?.some(t.name)) }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(shown?.title ?? "Every topic").lineLimit(1)
                    Image(systemName: "chevron.down").font(.nx(.caption2, .semibold)).accessibilityHidden(true)
                }
                .foregroundStyle(Kit.ink)
                .frame(minHeight: space.tap)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("mem-topics")
        }
        if spread { Spacer(minLength: 0) }
        if panes.restHidden {
            Button { panes.showRest = true } label: {
                Text("Claude’s rules").foregroundStyle(Theme.claude).frame(minHeight: space.tap).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("claude-rules")
        }
    }

    private var column: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                Text("What Claude remembers").font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .accessibilityAddTraits(.isHeader)
                line("Every topic", facts, nil)
                ForEach(topics) { t in line(t.title, t.facts.count, t.name) }
            }
            .padding(10)
        }
    }

    private func line(_ title: String, _ count: Int, _ name: String?) -> some View {
        let on = shown?.name == name
        return Button { topic = name } label: {
            HStack(spacing: 8) {
                Text(title).font(.nx(.body, on ? .medium : .regular)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text("\(count)").font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: space.row)
            .background(on ? Kit.selected : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mem-pick")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Claude's rules to read, by heading: the first part open, the longer ones (the data format …) folded. Edit opens the file
/// (ClaudeRulesView).
struct ClaudeRulesText: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @State private var parts: [RulesParts.Part] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Claude’s rules").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("claude-rules-title")
                        Text("how you like things done, in \(ClaudeRules.file)").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    }
                    Spacer(minLength: 0)
                    NavigationLink { ClaudeRulesView() } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "pencil").accessibilityHidden(true)
                            Text("Edit")
                        }
                        .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                        .frame(minHeight: space.tap)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("claude-rules-edit")
                }
                let first = parts.firstIndex { !$0.name.isEmpty }
                ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                    if !p.name.isEmpty {
                        RulesPartView(part: p, open: i == first)
                    } else if first == nil {
                        // (a file of his own with no headings)
                        RulesBlocks(blocks: p.blocks)
                    }
                }
            }
            .padding(.horizontal, space.colPad)
            .padding(.top, space.colPad)
            .padding(.bottom, 56)
        }
        .task(id: store.snapshot.loadedAt) { read() }
        // (back from Edit)
        .onAppear { read() }
    }

    private func read() {
        let kept = (try? FolderAccess.read(store.folder.appendingPathComponent(ClaudeRules.file))) ?? ""
        parts = RulesParts.of(kept.isEmpty ? ClaudeRules.defaultText : kept)
    }
}

private struct RulesPartView: View {
    let part: RulesParts.Part
    @State var open: Bool
    @Environment(\.space) private var space

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(Kit.snap) { open.toggle() } } label: {
                HStack(spacing: 8) {
                    Text(part.name).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                        .rotationEffect(.degrees(open ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: space.tap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "Open" : "Closed")
            .accessibilityIdentifier("claude-rules-part")
            if open { RulesBlocks(blocks: part.blocks) }
        }
    }
}

private struct RulesBlocks: View {
    let blocks: [RulesParts.Block]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in block(b) }
        }
        .font(.nx(.subheadline))
        .foregroundStyle(Kit.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    @ViewBuilder private func block(_ b: RulesParts.Block) -> some View {
        if b.kind == .code {
            ScrollView(.horizontal) { Text(b.text).font(.system(.caption, design: .monospaced)).fixedSize() }
        } else if b.kind == .heading {
            Text(b.text).fontWeight(.semibold).foregroundStyle(Kit.ink)
        } else if let n = b.named {
            VStack(alignment: .leading, spacing: 2) {
                Text(ClaudeChatView.markdown(n.name)).fontWeight(.medium).foregroundStyle(Kit.ink)
                Text(ClaudeChatView.markdown(n.words))
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if b.kind == .item { Text("•").accessibilityHidden(true) }
                Text(ClaudeChatView.markdown(b.text)).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

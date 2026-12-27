import NexusCore
import SwiftUI

/// Every way to make money (nexus `desktop/src/income/Money.tsx`, Streams) by where it stands: his move, Claude's, somebody else's, or
/// kept for later. A line each that opens in place to its rows; For later opens to why each one waits. Done and cut ones are folded away
/// at the end. The sections of Money's list; `row` is a stream's row, told whether every row beside it waits on the same side.
struct MoneyWays<Row: View>: View {
    let stands: MoneyMap.Stands
    let gone: [MoneyMap.Stream]
    let wide: Bool
    @ViewBuilder let row: (MoneyMap.Stream, Bool) -> Row

    @Environment(\.accessibilityReduceMotion) private var still
    /// the lines that are open
    @State private var open: Set<String> = []
    @State private var old = false

    private var nothing: Bool { stands.moving == 0 && stands.later.isEmpty }

    var body: some View {
        Section {
            if nothing {
                Text("No ideas yet. The morning run adds them from what you put in Money ideas.").font(.nx(.callout)).foregroundStyle(Kit.muted).frame(minHeight: 32)
            } else {
                moves("you", "Your move", stands.you, tint: Theme.accent, none: "Nothing waits on you.")
            }
        } header: { SectionTitle(title: "Every way to make money") }
        if !nothing {
            Section { moves("claude", "Claude is on it", stands.claude, tint: Theme.claude, none: "Claude has nothing of yours right now.") }
            Section { moves("other", "Waiting on someone", stands.other, tint: Kit.muted, none: "You are not waiting for anybody.") }
            if !stands.later.isEmpty { Section { later } }
        }
        if !gone.isEmpty { Section { past } }
    }

    // MARK: the lines

    @ViewBuilder private func moves(_ id: String, _ name: String, _ list: [MoneyMap.Stream], tint: Color, none: String) -> some View {
        let next = list.first { !$0.next.isEmpty }?.step
        let says = next ?? (list.isEmpty ? none : "No next step yet.")
        head(MoneyStandHead(name: name, count: list.count, missing: list.filter(\.needsStep).count, says: says, quiet: list.isEmpty, tint: tint, ring: false, open: open.contains(id), wide: wide), id)
        if open.contains(id) && !list.isEmpty {
            if wide { MoneyStreamRow.heading(own: true) }
            ForEach(MoneyMap.needFirst(list)) { row($0, true) }
        }
    }

    @ViewBuilder private var later: some View {
        head(MoneyStandHead(name: "For later", count: stands.later.count, missing: 0, says: stands.laterWords, quiet: true, tint: Kit.muted, ring: true, open: open.contains("later"), wide: wide), "later")
        if open.contains("later") {
            part("quiet", "Went quiet", stands.quiet)
            part("ideas", "Ideas to pick up", stands.ideas)
            part("paused", "Paused", stands.paused)
        }
    }

    /// one reason to wait, with its rows
    @ViewBuilder private func part(_ id: String, _ name: String, _ list: [MoneyMap.Stream]) -> some View {
        if !list.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(name).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                Text("\(list.count)").font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit()
            }
            .frame(minHeight: 32, alignment: .bottomLeading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("money-later-\(id)")
            ForEach(MoneyMap.needFirst(list)) { row($0, false) }
        }
    }

    /// a line that opens; with nothing in it, only its words
    @ViewBuilder private func head(_ line: MoneyStandHead, _ id: String) -> some View {
        if line.count == 0 {
            line.accessibilityElement(children: .combine).accessibilityIdentifier("money-stand-\(id)")
        } else {
            Button { flip { if open.remove(id) == nil { open.insert(id) } } } label: { line }
                .buttonStyle(.plain)
                .accessibilityValue(line.open ? "Open" : "Closed")
                .accessibilityIdentifier("money-stand-\(id)")
        }
    }

    // MARK: done and dropped

    @ViewBuilder private var past: some View {
        Button { flip { old.toggle() } } label: {
            HStack(spacing: 10) {
                Text(old ? "Hide done and dropped" : "\(gone.count) done or dropped").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                Spacer(minLength: 8)
                MoneyChevron(open: old)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(old ? "Open" : "Closed")
        .accessibilityIdentifier("money-gone")
        if old { ForEach(gone) { row($0, false) } }
    }

    private func flip(_ change: () -> Void) { withAnimation(still ? nil : Kit.snap, change) }
}

private struct MoneyChevron: View {
    let open: Bool
    var body: some View {
        Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).rotationEffect(.degrees(open ? 90 : 0)).accessibilityHidden(true)
    }
}

/// One line: where its ideas stand, how many there are, the step its first one waits for (away while it is open), and a dot for every
/// one of them. Side by side with room; under each other on the iPhone.
private struct MoneyStandHead: View {
    let name: String
    let count: Int
    /// how many have no next step
    let missing: Int
    let says: String
    /// what it says is no step to take
    let quiet: Bool
    let tint: Color
    /// rings, for the ones kept for later
    let ring: Bool
    let open: Bool
    let wide: Bool

    var body: some View {
        line
            .multilineTextAlignment(.leading)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(Rectangle())
    }

    @ViewBuilder private var line: some View {
        if wide {
            HStack(alignment: .center, spacing: 20) {
                title.frame(width: 220, alignment: .leading)
                step.frame(maxWidth: .infinity, alignment: .leading)
                dots.frame(width: 160, alignment: .leading)
                chevron
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    title
                    Spacer(minLength: 0)
                    chevron
                }
                if count > 0 { dots }
                if !open { step }
            }
        }
    }

    private var chevron: some View { MoneyChevron(open: open).opacity(count > 0 ? 1 : 0) }

    private var title: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                Text("\(count)").font(.nx(.callout)).foregroundStyle(Kit.muted).monospacedDigit()
            }
            if missing > 0 { Text("\(missing) without a next step").font(.nx(.footnote)).foregroundStyle(Theme.soon) }
        }
    }

    private var step: some View {
        Text(open ? "" : says).font(.nx(.callout)).foregroundStyle(quiet ? Kit.muted : Kit.ink).lineLimit(3)
    }

    private var dots: some View {
        FlowRow(spacing: 5) {
            ForEach(0..<count, id: \.self) { _ in dot }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var dot: some View {
        if ring {
            Circle().strokeBorder(tint.opacity(0.6), lineWidth: 1.5).frame(width: 10, height: 10)
        } else {
            Circle().fill(tint).frame(width: 10, height: 10)
        }
    }
}

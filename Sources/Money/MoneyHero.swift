import NexusCore
import SwiftUI

extension MoneyMap.Stream {
    /// the step in words: a parent's is his to ask for
    var step: String { who == "parent" ? "Ask a parent: \(next)" : next }

    /// "20 min · ₹9,000 a month"
    var stepFacts: String {
        var parts: [String] = [title]
        if let mins, mins > 0 { parts.append("\(mins) min") }
        if let worth, worth > 0 { parts.append("\(MoneyMap.rupees(worth)) a month") }
        return parts.joined(separator: " · ")
    }
}

/// a stream's colour, the same dot in the steps and the rows
struct MoneyDot: View {
    let colour: String?
    var body: some View { Circle().fill(Theme.workstream(colour ?? "slate", key: "")).frame(width: 9, height: 9).accessibilityHidden(true) }
}

/// The top of Money (nexus `desktop/src/income/Money.tsx`): the one step to do now with its filled Done, and the two after it
/// (the rest open in place).
struct MoneyHero: View {
    let now: [MoneyMap.Stream]
    let streams: [MoneyMap.Stream]
    let colours: [String: String]
    /// what came in so far, in words; nil while nothing has
    let earned: String?
    let brands: (String) -> [String]
    let done: (String) -> Void
    let talk: (MoneyMap.Stream) -> Void

    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var width: CGFloat = 0
    /// every step after the first is shown, not only two
    @State private var all = false

    private var wide: Bool { width >= 640 && !type.isAccessibilitySize }
    private var edge: CGFloat { wide ? 24 : 16 }

    var body: some View {
        steps.padding(.horizontal, edge).padding(.vertical, wide ? 22 : 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ground)
        .clipShape(RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private var ground: some View {
        LinearGradient(colors: [Theme.accent.opacity(0.03), Theme.accent.opacity(0.14)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .background(Kit.rests)
    }

    @ViewBuilder private var steps: some View {
        if wide && now.count > 1 {
            HStack(alignment: .top, spacing: 32) {
                first.frame(maxWidth: .infinity, alignment: .leading)
                after.frame(maxWidth: 330, alignment: .leading)
            }
        } else {
            VStack(alignment: .leading, spacing: 20) {
                first
                if now.count > 1 { after }
            }
        }
    }

    private var first: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What to do now").font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.accent).accessibilityAddTraits(.isHeader)
            if let x = now.first { one(x) } else { calm }
            if let earned { came(earned) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("money-now")
    }

    private var calm: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Nothing waits on you right now.").font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink)
            Text(streams.contains(where: \.needsStep) ? "Give a stream its next step below. Claude fills the rest in the morning." : "What is moving is with Claude or somebody else.")
                .font(.nx(.callout)).foregroundStyle(Kit.muted)
        }
    }

    private func one(_ x: MoneyMap.Stream) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(x.step).font(.nx(wide ? .title : .title2, .semibold)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
            FlowRow(spacing: 12) {
                HStack(spacing: 8) {
                    MoneyDot(colour: colours[x.id])
                    Text(x.title).foregroundStyle(Kit.ink)
                }
                if let m = x.mins, m > 0 { Text("\(m) min") }
                if let w = x.worth, w > 0 { Text("could bring \(MoneyMap.rupees(w)) a month") }
                ForEach(brands(x.id), id: \.self) { Text($0) }
            }
            .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            FlowRow(spacing: 8) {
                Button { done(x.id) } label: { Label("Done", systemImage: "checkmark").frame(minHeight: 30) }
                    .mainButton().accessibilityIdentifier("money-did-\(x.id)")
                Button { talk(x) } label: { Label("Talk it through", systemImage: "sparkles").frame(minHeight: 30) }
                    .softButton().tint(Theme.claude).accessibilityIdentifier("money-talk")
            }
            .padding(.top, 4)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("money-now-\(x.id)")
    }

    private func came(_ words: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Earned so far").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            Text(words).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).monospacedDigit()
        }
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("money-earned")
    }

    private var after: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Then").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted).accessibilityAddTraits(.isHeader)
            ForEach(Array(now.dropFirst().prefix(all ? now.count : 2).enumerated()), id: \.element.id) { i, x in
                if i > 0 { Rectangle().fill(Kit.ink.opacity(0.09)).frame(height: 1) }
                waiting(x)
            }
            if now.count > 3 {
                Button { withAnimation(still ? nil : Kit.snap) { all.toggle() } } label: {
                    Text(all ? "Show fewer" : "\(now.count - 3) more").font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("money-more-steps")
            }
        }
    }

    private func waiting(_ x: MoneyMap.Stream) -> some View {
        HStack(alignment: .center, spacing: 12) {
            MoneyDot(colour: colours[x.id])
            VStack(alignment: .leading, spacing: 2) {
                Text(x.step).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                Text(([x.stepFacts] + brands(x.id)).joined(separator: " · ")).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button { done(x.id) } label: { Label("Done", systemImage: "checkmark") }
                .softButton().accessibilityLabel("Done: \(x.next)").accessibilityIdentifier("money-did-\(x.id)")
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("money-now-\(x.id)")
    }
}

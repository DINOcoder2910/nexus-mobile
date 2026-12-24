import NexusCore
import SwiftUI

extension MoneyMap.Stream {
    /// its row's name in the list, apart from its mark's
    var rowKey: String { "row-" + id }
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

/// a stream's colour, the same dot in the picture, the steps and the table
struct MoneyDot: View {
    let colour: String?
    var body: some View { Circle().fill(Theme.workstream(colour ?? "slate", key: "")).frame(width: 9, height: 9).accessibilityHidden(true) }
}

/// The top of Money (nexus `desktop/src/income/Money.tsx`): the one step to do now with its filled Done, the two after it, and under
/// them every stream on its verdict, sized by what it could bring a month.
struct MoneyHero: View {
    let now: [MoneyMap.Stream]
    let streams: [MoneyMap.Stream]
    let colours: [String: String]
    /// what came in so far, in words; nil while nothing has
    let earned: String?
    /// the stream whose row is open
    let on: String?
    let brands: (String) -> [String]
    let done: (String) -> Void
    let talk: (MoneyMap.Stream) -> Void
    let pick: (String) -> Void

    @Environment(\.dynamicTypeSize) private var type
    @State private var width: CGFloat = 0

    private var wide: Bool { width >= 640 && !type.isAccessibilitySize }
    private var edge: CGFloat { wide ? 24 : 16 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            steps.padding(.horizontal, edge).padding(.top, wide ? 22 : 18).padding(.bottom, wide ? 10 : 18)
            if streams.contains(where: { $0.open || $0.state == "paused" }) {
                MoneyPicture(streams: streams, colours: colours, on: on, wide: wide, pick: pick)
            }
        }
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
            ForEach(Array(now.dropFirst().prefix(2).enumerated()), id: \.element.id) { i, x in
                if i > 0 { Rectangle().fill(Kit.ink.opacity(0.09)).frame(height: 1) }
                waiting(x)
            }
            if now.count > 3 {
                Button { pick(now[3].id) } label: {
                    Text("\(now.count - 3) more in the table").font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted).frame(minHeight: 44).contentShape(Rectangle())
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

/// Every stream at once. With room, four steps that rise to Go with the streams standing on them, the biggest nearest the ground; on
/// the iPhone the same four verdicts as bands, Go first. A press goes to the stream's row.
struct MoneyPicture: View {
    let streams: [MoneyMap.Stream]
    let colours: [String: String]
    let on: String?
    let wide: Bool
    let pick: (String) -> Void

    @Environment(\.dynamicTypeSize) private var type

    private var most: Int { MoneyMap.most(streams) }
    private static let ground: [MoneyMap.Verdict: Double] = [.watch: 0.06, .bet: 0.10, .check: 0.15, .go: 0.21]
    private static let edge: [MoneyMap.Verdict: Double] = [.watch: 0.3, .bet: 0.42, .check: 0.65, .go: 1]
    private static let rise: [MoneyMap.Verdict: CGFloat] = [.watch: 40, .bet: 56, .check: 72, .go: 88]

    var body: some View {
        let lanes = MoneyMap.lanes(streams)
        VStack(alignment: .leading, spacing: 0) {
            if wide {
                HStack(alignment: .bottom, spacing: 0) { ForEach(lanes, id: \.verdict) { standing($0) } }
            } else {
                ForEach(lanes.reversed(), id: \.verdict) { band($0) }
            }
            Text("Bigger could bring more a month. Hollow has no next step. Faded is paused or quiet for two weeks.")
                .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                .padding(.horizontal, wide ? 24 : 16).padding(.vertical, 12)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("money-map")
    }

    private func name(_ lane: MoneyMap.Lane) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(lane.verdict.word).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
            Spacer(minLength: 4)
            if lane.count > 0 { Text("\(lane.count)").font(.nx(.callout)).foregroundStyle(Kit.muted).monospacedDigit() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("money-lane-\(lane.verdict.rawValue)")
    }

    private func standing(_ lane: MoneyMap.Lane) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !lane.pile.isEmpty { pile(lane.pile).padding(.leading, 8) }
            ForEach(lane.named.reversed()) { mark($0, named: true) }
            name(lane)
                .padding(.horizontal, 12).padding(.top, 10)
                .frame(maxWidth: .infinity, minHeight: Self.rise[lane.verdict] ?? 40, alignment: .top)
                .background(Theme.accent.opacity(Self.ground[lane.verdict] ?? 0.1))
                .overlay(alignment: .top) { Rectangle().fill(Theme.accent.opacity(Self.edge[lane.verdict] ?? 1)).frame(height: 2) }
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func band(_ lane: MoneyMap.Lane) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            name(lane).padding(.horizontal, 16).padding(.top, 10)
            if type.isAccessibilitySize {
                ForEach(lane.named) { mark($0, named: true) }
                if !lane.pile.isEmpty { pile(lane.pile).padding(.horizontal, 8) }
            } else {
                pairs(lane)
            }
        }
        .padding(.bottom, lane.count > 0 ? 8 : 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.accent.opacity(Self.ground[lane.verdict] ?? 0.1))
        .overlay(alignment: .top) { Rectangle().fill(Theme.accent.opacity(Self.edge[lane.verdict] ?? 1)).frame(height: 2) }
    }

    /// two to a line, the rest of a crowded verdict in the fourth place
    private func pairs(_ lane: MoneyMap.Lane) -> some View {
        let n = lane.named.count + (lane.pile.isEmpty ? 0 : 1)
        return ForEach(Array(stride(from: 0, to: n, by: 2)), id: \.self) { i in
            HStack(alignment: .center, spacing: 0) {
                place(lane, i)
                if i + 1 < n { place(lane, i + 1) } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
            }
            .padding(.horizontal, 4)
        }
    }

    @ViewBuilder private func place(_ lane: MoneyMap.Lane, _ i: Int) -> some View {
        if i < lane.named.count {
            mark(lane.named[i], named: true).frame(maxWidth: .infinity, alignment: .leading)
        } else {
            pile(lane.pile).padding(.leading, 6).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func pile(_ list: [MoneyMap.Stream]) -> some View {
        FlowRow(spacing: 0) { ForEach(list) { mark($0, named: false) } }
    }

    private func mark(_ s: MoneyMap.Stream, named: Bool) -> some View {
        Button { pick(s.id) } label: {
            HStack(spacing: s.whose == .you ? 10 : 14) {
                disc(s)
                if named { words(s) }
            }
            .padding(.horizontal, named ? 12 : 4).padding(.vertical, 4)
            .frame(minWidth: 44, minHeight: 44)
            .background(on == s.id ? tint(s).opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(MoneyMap.says(s))
        .accessibilityHint("Goes to its row")
        .accessibilityIdentifier("money-mark-\(s.id)")
    }

    private func tint(_ s: MoneyMap.Stream) -> Color { Theme.workstream(colours[s.id] ?? "slate", key: s.id) }

    private func disc(_ s: MoneyMap.Stream) -> some View {
        let full = CGFloat(MoneyMap.size(s.worth, most: most))
        let d = wide ? full : max(14, (full * 0.8).rounded())
        return Circle()
            .strokeBorder(tint(s), lineWidth: 2)
            .background { if !s.next.isEmpty { Circle().fill(tint(s)) } }
            .opacity(s.faded ? 0.4 : 1)
            .frame(width: d, height: d)
            .overlay(alignment: .topTrailing) { who(s) }
    }

    @ViewBuilder private func who(_ s: MoneyMap.Stream) -> some View {
        if s.whose != .you {
            Image(systemName: s.whose == .claude ? "sparkles" : "clock")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(s.whose == .claude ? Theme.claude : Kit.muted)
                .frame(width: 18, height: 18)
                .background(Kit.page, in: Circle())
                .offset(x: 8, y: -8)
        }
    }

    private func words(_ s: MoneyMap.Stream) -> some View {
        let amount: String = s.worth.map { $0 > 0 ? "\(MoneyMap.rupees($0)) a month" : "No amount yet" } ?? "No amount yet"
        return VStack(alignment: .leading, spacing: 1) {
            Text(s.title).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).lineLimit(3)
            Text(amount).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

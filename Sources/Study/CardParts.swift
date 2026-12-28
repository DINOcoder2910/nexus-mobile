import SwiftUI
import NexusCore

// The small pieces Flashcards and reviewing share (Dec 28 2026, the laptop's study/cardparts.tsx and flashcards.css).

/// How a deck is known, as one bar: known well, learning, not started.
struct KnownBar: View {
    let split: CardStand.Split

    var body: some View {
        GeometryReader { g in
            let parts = parts(g.size.width)
            HStack(spacing: 2) {
                ForEach(parts.indices, id: \.self) { i in
                    Capsule().fill(parts[i].color).frame(width: parts[i].width)
                }
            }
        }
        .frame(height: 5)
        .accessibilityElement()
        .accessibilityLabel("\(split.well) known well, \(split.learning) learning, \(split.fresh) not started")
    }

    private func parts(_ width: CGFloat) -> [(color: Color, width: CGFloat)] {
        let all: [(n: Int, color: Color)] = [(split.well, Theme.accent), (split.learning, Theme.accent.opacity(0.5)), (split.fresh, Kit.hover)]
        let some = all.filter { $0.n > 0 }
        guard !some.isEmpty else { return [(Kit.hover, width)] }
        let room = max(0, width - 2 * CGFloat(some.count - 1))
        let total = CGFloat(split.total)
        return some.map { ($0.color, room * CGFloat($0.n) / total) }
    }
}

/// How well one card is held, in four steps.
struct KnownSteps: View {
    let n: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<4, id: \.self) { i in
                Capsule().fill(i < n ? Theme.accent : Kit.hover).frame(width: 14, height: 5)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(n == 0 ? "not started" : "step \(n) of 4")
    }
}

/// A named part of a side column.
struct CardPart<Content: View>: View {
    let name: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A choice in a side column: its name, the switch under it, and what it means.
struct CardChoice<Content: View>: View {
    let name: String
    var note: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            content
            if let note { Text(note).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

/// The cards coming due on each of the next two weeks' days, today lit.
struct NextDays: View {
    let days: [Int]
    let now: Int64

    var body: some View {
        CardPart(name: "The next two weeks") {
            VStack(spacing: 6) {
                bars.frame(height: 64)
                HStack {
                    Text("today")
                    Spacer()
                    Text(last)
                }
                .font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            .accessibilityElement()
            .accessibilityLabel("\(days.first ?? 0) cards due today, \(days.dropFirst().reduce(0, +)) more by \(last)")
            .accessibilityIdentifier("deck-days")
        }
    }

    private var bars: some View {
        let most = CGFloat(max(1, days.max() ?? 1))
        return HStack(alignment: .bottom, spacing: 4) {
            ForEach(days.indices, id: \.self) { i in
                let tall = max(3, 64 * CGFloat(days[i]) / most)
                RoundedRectangle(cornerRadius: 3).fill(i == 0 ? Theme.accent : Kit.selected)
                    .frame(maxWidth: .infinity)
                    .frame(height: tall)
            }
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private var last: String {
        let ms = FSRS.dueOnDay(now, max(0, days.count - 1))
        return Date(timeIntervalSince1970: Double(ms) / 1000).formatted(.dateTime.day().month(.wide))
    }
}

/// The hairline between two columns, as in Panes.
struct CardColumnLine: View {
    var body: some View {
        Kit.line.frame(width: 1).ignoresSafeArea(edges: .bottom).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// A column that has no room beside the page, as a sheet.
struct FlashSheet<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Kit.page)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents(Device.isPhone ? [.medium, .large] : [.large])
    }
}

/// A round's line: one piece for each card, or one bar when there are too many to tell apart.
struct RoundLine: View {
    let round: CardRound
    let current: String?

    var body: some View {
        line
            .frame(height: 4)
            .accessibilityElement()
            .accessibilityLabel("\(round.met) of \(round.cards.count) answered")
            .accessibilityIdentifier("review-round")
    }

    @ViewBuilder private var line: some View {
        if round.cards.count > CardRound.mostPieces {
            GeometryReader { g in
                let one = g.size.width / CGFloat(max(1, round.cards.count))
                HStack(spacing: 0) {
                    Theme.accent.frame(width: one * CGFloat(round.right))
                    Theme.late.frame(width: one * CGFloat(round.missed))
                    Kit.selected
                }
                .clipShape(Capsule())
            }
        } else {
            let pieces = round.pieces(at: current)
            HStack(spacing: pieces.count > 20 ? 2 : 4) {
                ForEach(pieces.indices, id: \.self) { i in Capsule().fill(color(pieces[i])).frame(maxWidth: .infinity) }
            }
        }
    }

    private func color(_ p: CardRound.Piece) -> Color {
        switch p {
        case .ahead: return Kit.selected
        case .now: return Kit.ink
        case .right: return Theme.accent
        case .wrong: return Theme.late
        }
    }
}

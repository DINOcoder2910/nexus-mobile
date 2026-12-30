import SwiftUI
import NexusCore

/// What a press on a row's icon does: its words for VoiceOver, its id.
struct HomePress {
    let title: String
    let id: String
    let run: () -> Void
}

/// A row of Smart home's columns (the laptop's desktop/src/smarthome/Item.tsx): its icon (a button when a press switches the thing), its
/// name with one fact under it, and one control at the end. A press on the name opens its settings under it.
///
///     HomeItem(icon: "clock", name: "Desk lamp on", words: "every day at 7pm", id: "smarthome-sched-x", open: $open) { Toggle(…) } fold: { … }
struct HomeItem<End: View, Fold: View>: View {
    let icon: String
    var lit = false
    var press: HomePress?
    let name: String
    var words = ""
    /// the fact is something wrong
    var bad = false
    /// the name's accessibility id; when it opens, the name is a button with the fact as its value
    let id: String
    /// the fact's own id, on a row that doesn't open
    var wordsID = ""
    var open: Binding<Bool>?
    @ViewBuilder let end: () -> End
    @ViewBuilder let fold: () -> Fold
    @Environment(\.space) private var space

    /// where the name starts, and what is folded under it
    static var indent: CGFloat { 48 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                sign
                if let open {
                    Button { withAnimation(Kit.snap) { open.wrappedValue.toggle() } } label: {
                        HStack(spacing: 8) {
                            said
                            if End.self == EmptyView.self {
                                Image(systemName: open.wrappedValue ? "chevron.down" : "chevron.right").font(.nx(.caption, .semibold)).foregroundStyle(Kit.faint)
                            }
                        }
                        .frame(minHeight: space.row2).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(name)
                    .accessibilityValue(words)
                    .accessibilityHint(open.wrappedValue ? "Closes its settings" : "Opens its settings")
                    .accessibilityIdentifier(id)
                } else {
                    said
                }
                end()
            }
            .frame(minHeight: space.row2)
            if let open, open.wrappedValue {
                fold()
                    .padding(.leading, Self.indent)
                    .padding(.bottom, space.partGap)
            }
        }
    }

    @ViewBuilder private var sign: some View {
        if let press {
            Button(action: press.run) { disc.frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(press.title)
                .accessibilityAddTraits(lit ? .isSelected : [])
                .accessibilityIdentifier(press.id)
                .padding(.horizontal, -2)
        } else {
            disc.padding(.horizontal, 3).accessibilityHidden(true)
        }
    }

    private var disc: some View {
        Image(systemName: icon).font(.nx(.subheadline)).foregroundStyle(lit ? Theme.accent : Kit.muted)
            .frame(width: 34, height: 34)
            .background(lit ? Theme.accent.opacity(0.14) : Kit.hover, in: Circle())
    }

    private var said: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.nx(.body)).foregroundStyle(Kit.ink)
                // (on an iPhone a name stays on its line beside the button)
                .lineLimit(Device.isPhone ? 1 : 2).minimumScaleFactor(Device.isPhone ? 0.8 : 1).accessibilityIdentifier(id)
            if !words.isEmpty {
                Text(words).font(.nx(.footnote)).foregroundStyle(bad ? Theme.soon : Kit.muted).lineLimit(2).accessibilityIdentifier(wordsID)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension HomeItem where Fold == EmptyView {
    /// a row that only has its control
    init(icon: String, lit: Bool = false, press: HomePress? = nil, name: String, words: String = "", bad: Bool = false, id: String, wordsID: String = "",
         @ViewBuilder end: @escaping () -> End) {
        self.init(icon: icon, lit: lit, press: press, name: name, words: words, bad: bad, id: id, wordsID: wordsID, open: nil, end: end, fold: { EmptyView() })
    }
}

/// Smart home's cards under the room: three columns, two (the first beside the rest stacked), or one under the other. One Layout for
/// all three, so turning the iPad doesn't build the cards again (they would ask the laptop anew).
struct HomeColumns: Layout {
    let columns: Int
    let gap: CGFloat

    private func places(_ width: CGFloat, _ subviews: Subviews) -> (rects: [CGRect], height: CGFloat) {
        let n = max(1, min(columns, subviews.count))
        let w = max(0, (width - gap * CGFloat(n - 1)) / CGFloat(n))
        var foot = [CGFloat](repeating: 0, count: n)
        var rects: [CGRect] = []
        for (i, s) in subviews.enumerated() {
            let c = min(i, n - 1)
            let h = s.sizeThatFits(ProposedViewSize(width: w, height: nil)).height
            let y = foot[c] > 0 ? foot[c] + gap : 0
            rects.append(CGRect(x: CGFloat(c) * (w + gap), y: y, width: w, height: h))
            foot[c] = y + h
        }
        return (rects, foot.max() ?? 0)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 360
        return CGSize(width: width, height: places(width, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, r) in zip(subviews, places(bounds.width, subviews).rects) {
            s.place(at: CGPoint(x: bounds.minX + r.minX, y: bounds.minY + r.minY), proposal: ProposedViewSize(width: r.width, height: r.height))
        }
    }
}

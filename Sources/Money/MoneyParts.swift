import ImageIO
import NexusCore
import SwiftUI

extension MoneyView {
    /// Money's parts, in the order of the bar's switch. A new one: its case and name here, its page in MoneyView's body.
    enum Part: Hashable, CaseIterable {
        case ideas, samples, messages, inOut
        var name: String {
            switch self {
            case .ideas: return "Ideas"
            case .samples: return "Samples"
            case .messages: return "Messages"
            case .inOut: return "In and out"
            }
        }
    }

    /// what In and out holds
    enum Side: Hashable, CaseIterable {
        case earned, invoices, spending, paying, university
        var name: String {
            switch self {
            case .earned: return "Earned"
            case .invoices: return "Invoices"
            case .spending: return "Spending"
            case .paying: return "What I pay for"
            case .university: return "University"
            }
        }
    }
}

/// A switch at the top of a part, tighter where it wouldn't fit. With big letters it slides sideways instead of running off the page.
struct MoneySwitch<T: Hashable>: View {
    let items: [(T, String)]
    @Binding var pick: T
    let id: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            whole(tight: false)
            whole(tight: true)
            ScrollView(.horizontal, showsIndicators: false) { whole(tight: true) }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .modifier(MoneySwitchStart(last: items.last?.0 == pick))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func whole(tight: Bool) -> some View {
        KitSwitch(items: items, selection: $pick, tight: tight)
            .fixedSize()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(id)
    }
}

/// Where the switch doesn't fit, it starts at its end when the last is the open one.
private struct MoneySwitchStart: ViewModifier {
    let last: Bool
    func body(content: Content) -> some View {
        if #available(iOS 18, *) { content.defaultScrollAnchor(last ? .trailing : .leading, for: .initialOffset) } else { content }
    }
}

/// Earned, Invoices, Spending, What I pay for or University, at the top of In and out.
struct MoneySideSwitch: View {
    @Binding var side: MoneyView.Side
    var body: some View { MoneySwitch(items: MoneyView.Side.allCases.map { ($0, $0.name) }, pick: $side, id: "money-side") }
}

/// A picture from the data folder in a frame that has its size before it comes, so nothing jumps; a calm tile with a sign where there is
/// none, or while its file isn't on this device yet.
struct MoneyPicture: View {
    @Environment(NexusStore.self) private var store
    let path: String
    var icon = "photo"
    /// width over height
    var shape: CGFloat = 1.7
    var radius: CGFloat = Kit.surfaceRadius
    @State private var image: UIImage?
    @State private var shown = ""

    var body: some View {
        Kit.hover
            .aspectRatio(shape, contentMode: .fit)
            .overlay {
                if let image, shown == path {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: icon).font(.system(size: 22)).foregroundStyle(Kit.muted)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Kit.line) }
            .contentShape(Rectangle())
            .accessibilityHidden(true)
            // (looked for again when the folder is read again: a file still on its way comes later)
            .task(id: "\(path)|\(store.snapshot.loadedAt)") {
                guard !path.isEmpty, shown != path || image == nil else { return }
                let url = store.folder.appendingPathComponent(path)
                let got = await Task.detached(priority: .userInitiated) { Self.read(url) }.value
                guard !Task.isCancelled, let got else { return }
                image = got
                shown = path
            }
    }

    /// read shrunk, off the main thread: a sample is a screenshot as wide as a laptop
    nonisolated private static func read(_ url: URL) -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: 1400]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// A line that opens to what is under it, with how much that is.
struct MoneyFoldRow: View {
    let title: String
    var says = ""
    /// a line among others, not a heading of its own
    var quiet = false
    let id: String
    @Binding var open: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.space) private var space

    var body: some View {
        Button { withAnimation(still ? nil : Kit.snap) { open.toggle() } } label: {
            HStack(spacing: 10) {
                let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
                layout {
                    Text(title).font(.nx(quiet ? .subheadline : .callout, quiet ? .regular : .semibold)).foregroundStyle(quiet ? Kit.muted : Kit.ink)
                    if !says.isEmpty { Text(says).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).rotationEffect(.degrees(open ? 90 : 0))
            }
            .frame(minHeight: max(44, space.row))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(open ? "Open" : "Closed")
        .accessibilityIdentifier(id)
    }
}

extension MoneyMap.Stream {
    /// the step in words: a parent's is his to ask for
    var step: String { who == "parent" ? "Ask a parent: \(next)" : next }
}

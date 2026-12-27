import ImageIO
import NexusCore
import SwiftUI

extension MoneyView {
    /// Money's parts, in the order of the switch over them. A new one: its case and name here, its page in MoneyView's body.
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
        case earned, paying
        var name: String { self == .earned ? "Earned" : "What I pay for" }
    }
}

/// A switch at the top of a part. With big letters it slides sideways instead of running off the page.
struct MoneySwitch<T: Hashable>: View {
    let items: [(T, String)]
    @Binding var pick: T
    let id: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            KitSwitch(items: items, selection: $pick)
                .fixedSize()
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(id)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MoneyPartSwitch: View {
    @Binding var part: MoneyView.Part
    var body: some View { MoneySwitch(items: MoneyView.Part.allCases.map { ($0, $0.name) }, pick: $part, id: "money-part") }
}

/// The top of In and out: the parts, and its two pages under them.
struct MoneyTop: View {
    @Binding var part: MoneyView.Part
    @Binding var side: MoneyView.Side
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MoneyPartSwitch(part: $part)
            MoneySideSwitch(side: $side)
        }
    }
}

/// Earned or What I pay for, under the parts.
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
    let id: String
    @Binding var open: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Button { withAnimation(still ? nil : Kit.snap) { open.toggle() } } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                    if !says.isEmpty { Text(says).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).rotationEffect(.degrees(open ? 90 : 0))
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(open ? "Open" : "Closed")
        .accessibilityIdentifier(id)
    }
}

/// Find, as a box on the page.
struct MoneyFind: View {
    let prompt: String
    let id: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Kit.muted).accessibilityHidden(true)
            TextField(prompt, text: $text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .accessibilityIdentifier(id)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Kit.faint).frame(width: 32, height: 32).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear")
            }
        }
        .font(.nx(.callout))
        .padding(.leading, 12).padding(.trailing, 6)
        .frame(minHeight: 44)
        .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
    }
}

extension MoneyMap.Stream {
    /// the step in words: a parent's is his to ask for
    var step: String { who == "parent" ? "Ask a parent: \(next)" : next }
}

/// a stream's colour, the same dot in the rows
struct MoneyDot: View {
    let colour: String?
    var body: some View { Circle().fill(Theme.workstream(colour ?? "slate", key: "")).frame(width: 9, height: 9).accessibilityHidden(true) }
}

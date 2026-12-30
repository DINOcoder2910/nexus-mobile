import NexusCore
import PDFKit
import SwiftUI

/// Drop's top (nexus `desktop/src/screens/DropMap.tsx`): his other devices as places with what they sent on its way in, and this device
/// as the place to drop onto, with one Choose. The places are not targets: a file sent goes to all of them. The page round it takes
/// a drop too (DropView's onDrop); `over` is a drag held over it.
struct DropBand<Choices: View>: View {
    /// newest first
    let items: [DropRow]
    let unopened: Set<String>
    let over: Bool
    @ViewBuilder let choices: () -> Choices

    @Environment(\.dynamicTypeSize) private var type
    @State private var width: CGFloat = 0

    /// on an iPhone and in a slim window the places stand over this device
    private var stacked: Bool { width > 0 ? width < (Device.isPhone ? 640 : 440) : Device.isPhone }
    /// beside a picked file: the same line and height, so the rows under it stay where they were, with everything on it smaller
    private var tight: Bool { !stacked && width < 640 }
    private var tall: CGFloat { stacked ? 262 : 200 }
    private var hub: (x: Double, y: Double) { DropMap.hub(stacked: stacked) }
    private var records: [DropItem] { items.compactMap(\.record) }
    private var standing: [DropMap.Standing] { DropMap.standing(records, unopened: unopened, iPhone: Device.isPhone, stacked: stacked) }
    private var sent: Int { records.filter(\.here).count }

    var body: some View {
        Group {
            if type > .xLarge { plain } else { map }
        }
        .frame(maxWidth: .infinity)
        .background(Theme.accent.opacity(over ? 0.2 : 0.1))
        .background(Kit.rests)
        .clipShape(RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous).strokeBorder(Theme.accent, lineWidth: over ? 2 : 0).allowsHitTesting(false)
        }
        .animation(Kit.snap, value: over)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drop-band")
    }

    // MARK: the picture

    private var map: some View {
        let all = standing
        return ZStack(alignment: .topLeading) {
            Color.clear
            if width > 0 {
                ForEach(all) { line($0) }
                here
                ForEach(all) { device($0) }
                ForEach(all) { arriving($0) }
            }
        }
        // (what is taller, the iPhone rising from the foot, runs past the foot and never pushes the rest up past the top)
        .frame(height: tall, alignment: .top)
    }

    private func line(_ s: DropMap.Standing) -> some View {
        let p = s.place, end = hub, on = s.last != nil
        return Path { path in
            path.move(to: CGPoint(x: width * p.x, y: p.y))
            path.addQuadCurve(to: CGPoint(x: width * end.x, y: end.y), control: CGPoint(x: width * p.bendX, y: p.bendY))
        }
        .stroke(on ? Theme.accent : Kit.faint.opacity(0.6), style: StrokeStyle(lineWidth: on ? 1.5 : 1.2, lineCap: .round, dash: on ? [] : [1, 5]))
        .accessibilityHidden(true)
    }

    /// a device's own picture stands on one line with the others', its name and what it sent under it
    private func device(_ s: DropMap.Standing) -> some View {
        let foot: CGFloat = stacked ? 66 : 128
        let across: CGFloat = stacked ? width * 0.31 : tight ? width * 0.165 : 120
        return VStack(spacing: stacked ? 4 : 6) {
            DropDevice(shape: s.place.shape, small: stacked || tight, news: s.news > 0).frame(height: foot, alignment: .bottom)
            VStack(spacing: 1) {
                Text(s.place.name).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                Text(words(s)).font(.nx(.footnote, s.news > 0 ? .semibold : .regular)).foregroundStyle(s.news > 0 ? Theme.accent : Kit.muted)
                    .lineLimit(stacked ? 1 : 2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
            }
        }
        .frame(width: across)
        .offset(x: width * s.place.x - across / 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("drop-place-\(s.place.name)")
    }

    private func words(_ s: DropMap.Standing) -> String {
        if s.news > 0 { return "\(s.news) new" }
        guard let row = row(s) else { return "Nothing here" }
        return stacked ? DropRowView.ago(row.at) : "Sent \(DropRowView.ago(row.at))"
    }

    private func row(_ s: DropMap.Standing) -> DropRow? { s.last.flatMap { l in items.first { $0.rel == l.path } } }

    @ViewBuilder private func arriving(_ s: DropMap.Standing) -> some View {
        if let row = row(s) {
            let at = s.place.file(to: hub)
            DropPic(row: row, size: 34)
                .overlay { RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous).strokeBorder(Kit.page, lineWidth: 2) }
                .overlay(alignment: .topTrailing) { count(s.mine.count) }
                .position(x: width * at.x, y: at.y)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private func count(_ n: Int) -> some View {
        if n > 1 {
            Text("\(n)").font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(Kit.onAccent)
                .frame(minWidth: 18, minHeight: 18).background(Theme.accent, in: Capsule()).offset(x: 7, y: -7)
        }
    }

    /// this device: an iPad on its side with room, else the top of the device rising from the band's foot
    private var here: some View {
        let w: CGFloat = stacked ? min(220, width * 0.56) : tight ? width * 0.29 : 244
        let top: CGFloat = stacked ? 158 : 14
        let h: CGFloat = stacked ? 158 : 122
        return VStack(spacing: 6) {
            VStack(spacing: stacked ? 6 : 9) { screen }
                .frame(width: w - 16, height: stacked ? tall - top - 8 : h - 16)
                .frame(width: w, height: h, alignment: stacked ? .top : .center)
                .padding(.top, stacked ? 8 : 0)
                .background { DropFrame(radius: stacked ? 30 : 16, line: 7, colour: DropDevice.edge) }
            if !stacked {
                VStack(spacing: 1) {
                    Text("This \(Device.name)").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                    Text(DropMap.hubWords(sent: sent)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("drop-here")
            }
        }
        .frame(width: w)
        .offset(x: width * hub.x - w / 2, y: top)
    }

    @ViewBuilder private var screen: some View {
        if stacked {
            VStack(spacing: 1) {
                Text(over ? "Let go to send" : "This \(Device.name)").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                Text(DropMap.hubWords(sent: sent)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("drop-here")
        } else {
            HStack(spacing: 7) {
                Image(systemName: "paperplane.fill").font(.nx(.callout)).foregroundStyle(Theme.accent).accessibilityHidden(true)
                Text(over ? "Let go to send" : "Drop files here").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        choose
    }

    private var choose: some View {
        Menu { choices() } label: {
            Label("Choose", systemImage: "plus")
                .font(.nx(.callout, .semibold)).foregroundStyle(Kit.onAccent)
                .lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, tight ? 10 : 18).frame(minHeight: 44)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Choose what to send")
        .accessibilityIdentifier("drop-choose")
    }

    // MARK: in words, at the larger text sizes (the picture is too low for them)

    private var plain: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(standing) { s in
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.place.name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                    Text(words(s)).font(.nx(.subheadline)).foregroundStyle(s.news > 0 ? Theme.accent : Kit.muted)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("drop-place-\(s.place.name)")
            }
            Text("This \(Device.name): \(DropMap.hubWords(sent: sent))").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            choose
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }
}

/// a device's outline: its screen in the page's tone, its edge in one line
private struct DropFrame: View {
    let radius: CGFloat
    let line: CGFloat
    let colour: Color

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Kit.page)
            .overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(colour, lineWidth: line) }
    }
}

/// A phone, a tablet or a computer, drawn small; in the accent while something from it hasn't been opened.
struct DropDevice: View {
    let shape: DropMap.Shape
    let small: Bool
    let news: Bool

    static let edge = Theme.dynamic(light: "#2B2B2E", dark: "#8B8B90")
    private var colour: Color { news ? Theme.accent : Self.edge }
    private var k: CGFloat { small ? 0.76 : 1 }

    var body: some View {
        Group {
            switch shape {
            case .phone: DropFrame(radius: 9 * k, line: 4 * k, colour: colour).frame(width: 36 * k, height: 70 * k)
            case .pad: DropFrame(radius: 9 * k, line: 4 * k, colour: colour).frame(width: 58 * k, height: 76 * k)
            case .pc: computer
            }
        }
        .accessibilityHidden(true)
    }

    private var computer: some View {
        VStack(spacing: 0) {
            DropFrame(radius: 6 * k, line: 4 * k, colour: colour).frame(width: 84 * k, height: 56 * k)
            UnevenRoundedRectangle(bottomLeadingRadius: 5 * k, bottomTrailingRadius: 5 * k).fill(colour).frame(width: 104 * k, height: 6 * k)
        }
    }
}

/// A file in Drop as a small picture: a photo as itself, a PDF's first page, anything else its symbol.
struct DropPic: View {
    let row: DropRow
    let size: CGFloat
    @State private var thumb: UIImage?

    private var isPdf: Bool { !row.isFolder && row.url.pathExtension.lowercased() == "pdf" }

    var body: some View {
        ZStack {
            Kit.selected
            if let thumb {
                Image(uiImage: thumb).resizable().scaledToFill()
            } else {
                Image(systemName: row.entry.symbol).font(.system(size: size * 0.4)).foregroundStyle(row.entry.tint)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
        .task(id: row.url) {
            guard row.isImage || isPdf else { return }
            let u = row.url, pdf = isPdf
            thumb = await Task.detached { pdf ? DropPic.firstPage(u) : DropRowView.thumbnail(u) }.value
        }
    }

    nonisolated static func firstPage(_ u: URL, side: CGFloat = 220) -> UIImage? {
        PDFDocument(url: u)?.page(at: 0)?.thumbnail(of: CGSize(width: side, height: side), for: .cropBox)
    }
}

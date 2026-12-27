import SwiftUI
import NexusCore

/// How a test's chart is drawn: on the page in the app's colours and text sizes, in the picture he sends dark on white and larger.
struct TestLogLook {
    var ink: Color
    var muted: Color
    var line: Color
    var bar: Color
    /// 1 on the page; the picture's words and marks are drawn this many times larger
    var scale: CGFloat
    /// the picture's sizes don't follow this device's text size
    var fixed: Bool

    static let page = TestLogLook(ink: Kit.ink, muted: Kit.muted, line: Kit.line, bar: Theme.accent, scale: 1, fixed: false)
    static let picture = TestLogLook(ink: light(Tok.ink), muted: light(Tok.muted), line: light(Tok.line), bar: light(Tok.accent), scale: 2.4, fixed: true)

    private static func light(_ pair: (light: String, dark: String)) -> Color { Color(uiColor: Theme.uiColor(pair.light)) }

    func font(_ style: Font.TextStyle, _ weight: Font.Weight = .regular) -> Font {
        if !fixed { return .nx(style, weight) }
        let s = KitFonts.spec(style)
        return .custom(KitFonts.name(display: s.display, weight: weight), fixedSize: s.size * scale)
    }
}

/// The chart of a test's `sums`: bars of the share that worked (or of each outcome), or each try's number as a dot with its place's
/// mean as a line, numeric places on a true scale. Where things stand is worked out in NexusCore (TestLog.bars, TestLog.plot).
struct TestLogChart: View {
    let sums: TestLog.Sums
    var look: TestLogLook = .page

    var body: some View {
        if let p = TestLog.plot(sums) {
            TestLogDots(plot: p, unit: sums.unit, trueScale: sums.by == nil || sums.groups.contains { $0.x?.number != nil }, look: look)
        } else {
            let sets = TestLog.bars(sums)
            VStack(alignment: .leading, spacing: 14 * look.scale) {
                ForEach(sets.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 7 * look.scale) {
                        if let t = sets[i].title {
                            Text(t).font(look.font(.footnote, .semibold)).foregroundStyle(look.ink)
                        }
                        ForEach(sets[i].bars.indices, id: \.self) { j in TestLogBar(bar: sets[i].bars[j], look: look) }
                    }
                }
            }
        }
    }
}

/// One bar: its name, the bar on its track, "18 of 20".
private struct TestLogBar: View {
    let bar: TestLog.Bar
    let look: TestLogLook

    var body: some View {
        HStack(spacing: 10 * look.scale) {
            Text(bar.label).font(look.font(.subheadline)).foregroundStyle(look.ink)
                .lineLimit(2).minimumScaleFactor(0.8)
                .frame(width: 92 * look.scale, alignment: .leading)
            GeometryReader { g in
                let full: CGFloat = g.size.width
                let w: CGFloat = full * CGFloat(min(1, max(0, bar.share)))
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 5 * look.scale, style: .continuous).fill(look.line)
                    if bar.share > 0 {
                        RoundedRectangle(cornerRadius: 5 * look.scale, style: .continuous).fill(look.bar)
                            .frame(width: max(4 * look.scale, w))
                    }
                }
            }
            .frame(height: 22 * look.scale)
            Text(bar.says).font(look.font(.subheadline, .medium)).monospacedDigit().foregroundStyle(look.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: 66 * look.scale, alignment: .trailing)
        }
    }
}

/// A number's chart: the tries as dots, each place's mean as a short line with its number.
private struct TestLogDots: View {
    let plot: TestLog.Plot
    let unit: String
    let trueScale: Bool
    let look: TestLogLook

    private var gutter: CGFloat { 40 * look.scale }

    var body: some View {
        VStack(alignment: .leading, spacing: 4 * look.scale) {
            if !unit.isEmpty { Text(unit).font(look.font(.caption)).foregroundStyle(look.muted) }
            Canvas { ctx, size in draw(&ctx, size) }
                .frame(height: (trueScale ? 212 : 190) * look.scale)
            if !trueScale { names }
        }
    }

    /// the places' names, each under its own column
    private var names: some View {
        let n = plot.xTicks.count
        let every = max(1, (n + 5) / 6)
        return HStack(alignment: .top, spacing: 0) {
            ForEach(plot.xTicks.indices, id: \.self) { i in
                Text(i % every == 0 ? plot.xTicks[i].label : "")
                    .font(look.font(.caption)).foregroundStyle(look.ink)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.leading, gutter)
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let k: CGFloat = look.scale
        let top: CGFloat = 10 * k
        let foot: CGFloat = trueScale ? 26 * k : 6 * k
        let area = CGRect(x: gutter, y: top, width: max(1, size.width - gutter), height: max(1, size.height - top - foot))
        func spot(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: area.minX + area.width * CGFloat(x), y: area.maxY - area.height * CGFloat(y))
        }
        for t in plot.yTicks {
            let p = spot(0, t.at)
            var path = Path()
            path.move(to: p)
            path.addLine(to: CGPoint(x: area.maxX, y: p.y))
            ctx.stroke(path, with: .color(look.line), lineWidth: 1 * k)
            let words = Text(t.label).font(look.font(.caption)).foregroundStyle(look.muted)
            ctx.draw(words, at: CGPoint(x: area.minX - 6 * k, y: p.y), anchor: .trailing)
        }
        if trueScale {
            for t in plot.xTicks {
                let words = Text(t.label).font(look.font(.caption)).foregroundStyle(look.ink)
                ctx.draw(words, at: CGPoint(x: spot(t.at, 0).x, y: area.maxY + 8 * k), anchor: .top)
            }
        }
        let r: CGFloat = 4.5 * k
        for d in plot.dots {
            var p = spot(d.x, d.y)
            p.x = min(area.maxX - r, max(area.minX + r, p.x + CGFloat(d.beside) * 8 * k))
            let box = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
            ctx.fill(Path(ellipseIn: box), with: .color(look.bar.opacity(0.6)))
        }
        for i in plot.means.indices {
            let p = spot(plot.means[i].x, plot.means[i].y)
            let half: CGFloat = 15 * k
            let bar = CGRect(x: p.x - half, y: p.y - 1.5 * k, width: 2 * half, height: 3 * k)
            ctx.fill(Path(roundedRect: bar, cornerRadius: 1.5 * k), with: .color(look.ink))
            let words = Text(plot.meanLabels[i]).font(look.font(.caption, .semibold)).foregroundStyle(look.ink)
            // beside its line, on the left where the right has no room
            let right = p.x + half + 34 * k < area.maxX
            ctx.draw(words, at: CGPoint(x: right ? p.x + half + 4 * k : p.x - half - 4 * k, y: p.y), anchor: right ? .leading : .trailing)
        }
    }
}

/// The picture he sends: the test, the sentence and the chart, dark on white, with nothing of the app on it.
struct TestLogPicture: View {
    let detail: TestLog.Detail
    private let look = TestLogLook.picture

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            Text(detail.title).font(look.font(.title2, .semibold)).foregroundStyle(look.ink)
            if let h = detail.sums.headline { Text(h).font(look.font(.body, .medium)).foregroundStyle(look.ink) }
            Text(TestLog.chartName(detail)).font(look.font(.footnote)).foregroundStyle(look.muted)
            TestLogChart(sums: detail.sums, look: look).padding(.vertical, 8)
            Text(TestLog.countWords(detail)).font(look.font(.footnote)).foregroundStyle(look.muted)
            if let few = TestLog.fewWords(detail) { Text(few).font(look.font(.footnote)).foregroundStyle(look.muted) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(56)
        .frame(width: 1100, alignment: .leading)
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }

    /// 2200 px wide
    @MainActor static func png(_ d: TestLog.Detail) -> Data? {
        let r = ImageRenderer(content: TestLogPicture(detail: d))
        r.scale = 2
        r.isOpaque = true
        return r.uiImage?.pngData()
    }
}

/// The share sheet for a picture with its words, or a file.
struct TestLogShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

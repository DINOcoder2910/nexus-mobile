import SwiftUI
import NexusCore

/// The road at the top of Exams (Dec 28 2026, the laptop's screens/exams/Road.tsx): one evening sky over the ground, the same in light
/// and dark; today at the left, every exam a light at its day in its subject's colour with its name standing over it, and the days to
/// the next one large. Where everything stands is NexusCore's ExamRoadPins. The Tests tab stands its tests on the same road. On an
/// iPhone it is lower and has fewer names. Nothing here loops.
struct ExamRoadView: View {
    struct Light: Identifiable {
        var item: ExamRoadPins.Item
        var color: Color
        /// its name in full with its day, read out
        var full: String
        var id: String { item.id }
    }

    let lights: [Light]
    /// the days large, and the line under them
    let count: String
    let rest: String
    let on: String?
    let pick: (String) -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.accessibilityReduceMotion) private var still
    @ScaledMetric(relativeTo: .footnote) private var letter: CGFloat = 7.4
    @State private var width: CGFloat = 0
    /// where the words at the left end: a name by them may not climb into them
    @State private var words: CGFloat = 0

    private var phone: Bool { width < 560 }
    private var tight: Bool { space.row < 45 }
    /// The iPhone's band: one line of words and close round them, so the list starts higher. (With no light yet its words are a sentence.)
    private var low: Bool { Device.isPhone && phone && !lights.isEmpty }
    private var ground: CGFloat { low ? 38 : phone ? 42 : tight ? 48 : 56 }
    private var sky: CGFloat { low ? 90 * max(1, letter / 7.4) : phone ? 124 : tight ? 130 : 156 }
    private var left: CGFloat { phone ? space.colPad + 4 : 40 }

    private var road: ExamRoadPins.Road {
        let look = ExamRoadPins.Look(width: Double(width), left: Double(left), steps: phone ? 1 : tight ? 3 : 4, under: phone || tight ? 1 : 2,
                                     words: Double(words), letter: Double(min(letter, 9.5)), widest: phone ? 130 : 210)
        return ExamRoadPins.road(today: store.today, lights.map(\.item), look)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if width > 0 {
                let r = road
                ExamSky(sky: sky, glow: CGFloat(r.glow))
                marks(r)
                ForEach(Array(zip(lights, r.pins)), id: \.0.id) { l, p in light(l, p) }
                    .transition(.opacity)
                heading
            }
        }
        .animation(still ? nil : .easeOut(duration: 0.4), value: lights.map(\.item))
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: sky + ground, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("exam-road")
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(count).font(.nx(size: low ? 28 : phone || tight ? 30 : 34, .bold, display: true, relativeTo: .largeTitle)).monospacedDigit().lineLimit(1)
            Text(rest).font(.nx(.subheadline)).lineLimit(phone && !low ? 2 : 1).minimumScaleFactor(low ? 0.8 : 0.9)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { words = left + $0 + 16 }
        }
        .foregroundStyle(.white)
        .shadow(color: ExamSky.high, radius: 7)
        .padding(.leading, left).padding(.trailing, 16)
        .padding(.top, low ? 8 : phone || tight ? 12 : 16)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count + " " + rest)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("road-count")
    }

    // MARK: under the line

    private func marks(_ r: ExamRoadPins.Road) -> some View {
        ZStack(alignment: .topLeading) {
            Circle().fill(.white).frame(width: 12, height: 12).offset(x: left - 6, y: sky - 6)
            mark("Today", left - 6, 0.9)
            ForEach(r.months, id: \.x) { m in mark(m.text, CGFloat(m.x), 0.7) }
            ForEach(r.days, id: \.x) { d in mark(d.text, CGFloat(d.x) - 6, 0.9) }
        }
        .accessibilityHidden(true)
    }

    private func mark(_ words: String, _ x: CGFloat, _ strength: Double) -> some View {
        Text(words).font(.nx(.footnote)).foregroundStyle(.white.opacity(strength)).fixedSize().offset(x: x, y: sky + 12)
    }

    // MARK: the lights

    @ViewBuilder
    private func light(_ l: Light, _ p: ExamRoadPins.Pin) -> some View {
        let x = CGFloat(p.x), lit = on == l.id
        if let level = p.level {
            let up: CGFloat = 20 + CGFloat(level) * 24
            Rectangle().fill(.white.opacity(0.5)).frame(width: 1, height: up - 8).offset(x: x - 0.5, y: sky - up)
                .allowsHitTesting(false)
            Text(l.item.label).font(.nx(.footnote, lit ? .semibold : .regular)).foregroundStyle(.white).lineLimit(1)
                .shadow(color: ExamSky.middle, radius: 3).shadow(color: ExamSky.middle, radius: 1)
                .frame(maxWidth: phone ? 124 : 200, minHeight: 20, alignment: .leading)
                .offset(x: x + 7, y: sky - up - 10)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        // (two lights near each other: neither's press lies over the other)
        let wide: CGFloat = min(space.tap, max(18, CGFloat(min(p.apart, 100))))
        Button { pick(l.id) } label: { lamp(l.color, lit).frame(width: wide, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .hoverEffect()
            .offset(x: x - wide / 2, y: sky - 22)
            .accessibilityLabel(l.full)
            .accessibilityAddTraits(lit ? .isSelected : [])
            .accessibilityIdentifier("road-exam")
    }

    private func lamp(_ color: Color, _ lit: Bool) -> some View {
        Circle().fill(color).frame(width: 12, height: 12)
            .shadow(color: color.opacity(0.8), radius: 6)
            .overlay {
                if lit { Circle().strokeBorder(.white, lineWidth: 2).frame(width: 22, height: 22) }
            }
    }
}

/// The evening behind the road (road.css): the sky, the light where the exams are, a few stars, and the ground.
struct ExamSky: View {
    let sky: CGFloat
    let glow: CGFloat

    static let high = Theme.dynamic(light: "#17173A", dark: "#17173A")
    static let middle = Theme.dynamic(light: "#3B2F5E", dark: "#3B2F5E")
    private static let low = Theme.dynamic(light: "#8A5468", dark: "#8A5468")
    private static let edge = Theme.dynamic(light: "#C98A60", dark: "#C98A60")
    private static let warm = Theme.dynamic(light: "#FFCF8A", dark: "#FFCF8A")
    private static let near = Theme.dynamic(light: "#46303A", dark: "#46303A")
    private static let deep = Theme.dynamic(light: "#1C1519", dark: "#1C1519")
    /// across and down (shares of the sky), and how wide
    private static let stars: [(x: CGFloat, y: CGFloat, r: CGFloat)] = [
        (0.31, 0.30, 1), (0.43, 0.10, 1.4), (0.52, 0.34, 1), (0.63, 0.08, 1), (0.77, 0.20, 1.4), (0.86, 0.09, 1), (0.94, 0.27, 1), (0.05, 0.62, 1),
    ]

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(stops: [.init(color: Self.high, location: 0), .init(color: Self.middle, location: 0.5), .init(color: Self.low, location: 0.84),
                                   .init(color: Self.edge, location: 1)], startPoint: .top, endPoint: .bottom)
                .overlay { night }
                .overlay(alignment: .bottomLeading) { light }
                .frame(height: sky)
                .clipped()
            LinearGradient(colors: [Self.near, Self.deep], startPoint: .top, endPoint: .bottom)
                .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.35)).frame(height: 1) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var night: some View {
        Canvas { c, size in
            for s in Self.stars {
                let at = CGRect(x: size.width * s.x, y: size.height * s.y, width: 2 * s.r, height: 2 * s.r)
                c.fill(Path(ellipseIn: at), with: .color(.white.opacity(0.5)))
            }
        }
    }

    /// half an oval standing on the line, its middle where the exams are
    private var light: some View {
        EllipticalGradient(stops: [.init(color: Self.warm.opacity(0.62), location: 0), .init(color: Self.warm.opacity(0.34), location: 0.3),
                                   .init(color: Self.warm.opacity(0.12), location: 0.62), .init(color: Self.warm.opacity(0), location: 1)],
                           center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
            .frame(width: 560, height: 380)
            .offset(x: glow - 280, y: 190)
    }
}

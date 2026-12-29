import SwiftUI
import NexusCore

/// The room at the top of Smart home (Dec 28 2026; the laptop's desktop/src/smarthome/Room.tsx): each light as a lamp, lit as bright and
/// in the colour the real one is. A press on the lamp switches it, its slider is under it, a press on its name opens its whites and
/// colours. More lights than fit scroll sideways. It is a picture with its own colours, so it stays dark in light mode.
struct SmartHomeRoom<Note: View, Empty: View>: View {
    let lights: [SmartHome.Light]
    let said: String
    let width: CGFloat
    /// one thing now for one light; the page answers at once (SmartHome.lit), so `lights` has it when this returns
    let act: (_ light: String, _ kind: String, _ value: JSONValue) -> Void
    /// what is wrong, under the sentence
    @ViewBuilder let note: () -> Note
    /// what stands in the room while it has no lights
    @ViewBuilder let empty: () -> Empty

    @Environment(\.space) private var space
    @Environment(\.accessibilityReduceMotion) private var still
    /// where a slider is while a finger is on it
    @State private var levels: [String: Double] = [:]
    @State private var open: String?

    /// the first lamp's cord would run through the sentence: a ceiling holds the words, and the lamps hang from that
    private var low: Bool { !lights.isEmpty && cell < 400 }
    private var ceiling: CGFloat { low ? 44 : 0 }
    /// Normal's spacing, not Compact's
    private var airy: Bool { space.row2 > 60 }
    private var floor: CGFloat { airy ? 120 : 112 }
    private var height: CGFloat { floor + (airy ? 210 : 196) }
    private var least: CGFloat { Device.isPhone ? 170 : 190 }
    private var cell: CGFloat { lights.isEmpty ? width : max(least, width / CGFloat(lights.count)) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            wall
            if lights.isEmpty {
                empty().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if width > 0 {
                ScrollView(.horizontal) { lamps }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(said)
                    .font(.nx(.title3, .semibold)).foregroundStyle(RoomTone.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("smarthome-lede")
                note().font(.nx(.footnote)).foregroundStyle(RoomTone.muted)
            }
            .padding(.horizontal, space.colPad)
            .padding(.top, low ? 10 : 16)
            .allowsHitTesting(false)
        }
        .frame(height: height)
        .clipped()
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge) // (the words stand on a floor of a set height)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("smarthome-room")
    }

    private var wall: some View {
        VStack(spacing: 0) {
            if low { RoomTone.ceiling.frame(height: ceiling) }
            LinearGradient(colors: [RoomTone.wallTop, RoomTone.wallFoot], startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [RoomTone.floorTop, RoomTone.floorFoot], startPoint: .top, endPoint: .bottom).frame(height: floor)
        }
        .accessibilityHidden(true)
    }

    /// every glow first, then every lamp: neighbours' light runs into each other instead of ending at a cell's edge
    private var lamps: some View {
        let all = cell * CGFloat(lights.count)
        return ZStack(alignment: .topLeading) {
            wall
            ForEach(lights.indices, id: \.self) { i in
                RoomGlow(look: look(lights[i]), centre: (CGFloat(i) + 0.5) * cell, spread: min(640, max(440, cell * 1.7)),
                         ceiling: ceiling, floorAt: height - floor)
                    .animation(motion(lights[i]), value: look(lights[i]))
            }
            HStack(spacing: 0) {
                ForEach(lights) { l in lamp(l).frame(width: cell, height: height) }
            }
        }
        .frame(width: all, height: height)
    }

    private func look(_ l: SmartHome.Light) -> LampLook {
        LampLook(kind: SmartHome.lampKind(l.name), tint: l.tint ?? SmartHome.warmTint, on: l.lit, level: l.lit ? level(l) / 100 : 0)
    }

    private func level(_ l: SmartHome.Light) -> Double { levels[l.id] ?? Double(l.brightness ?? 100) }

    /// (under a finger the glow keeps up with it, without an animation of its own)
    private func motion(_ l: SmartHome.Light) -> Animation? { still || levels[l.id] != nil ? nil : .easeOut(duration: 0.25) }

    private func lamp(_ l: SmartHome.Light) -> some View {
        let look = look(l)
        let size = look.kind.size(in: cell)
        return ZStack(alignment: .top) {
            Button { act(l.id, l.on ? "off" : "on", .bool(true)) } label: {
                LampPicture(look: look)
                    .frame(width: size.width, height: size.height)
                    .animation(motion(l), value: look)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(LampPress())
            .opacity(l.away ? 0.5 : 1)
            .accessibilityLabel(l.on ? "Turn \(l.name) off" : "Turn \(l.name) on")
            .accessibilityAddTraits(l.lit ? .isSelected : [])
            .accessibilityIdentifier("smarthome-toggle-" + l.id)
            .padding(.top, look.kind == .ceiling ? ceiling : height - floor - size.height)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                under(l)
            }
        }
    }

    private func under(_ l: SmartHome.Light) -> some View {
        VStack(spacing: 0) {
            Button { open = l.id } label: {
                Text(l.name).font(.nx(.body, .semibold)).foregroundStyle(RoomTone.ink).lineLimit(1)
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .background(open == l.id ? Color.white.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Its colour")
            .accessibilityIdentifier("smarthome-name-" + l.id)
            .popover(isPresented: Binding(get: { open == l.id }, set: { if !$0 && open == l.id { open = nil } })) {
                RoomColours(light: l) { act(l.id, "color", .string($0)) }
                    .presentationCompactAdaptation(.popover)
            }
            Text(SmartHome.lightWords(l, level: Int(level(l).rounded())))
                .font(.nx(.footnote)).monospacedDigit().foregroundStyle(RoomTone.muted).lineLimit(1).minimumScaleFactor(0.8)
                .accessibilityIdentifier("smarthome-state-" + l.id)
            Slider(value: Binding(get: { level(l) }, set: { levels[l.id] = $0 }), in: 1...100) { editing in
                guard !editing, let to = levels[l.id] else { return }
                act(l.id, "brightness", .number(to.rounded()))
                levels[l.id] = nil
            }
            .tint(l.lit ? Color(uiColor: Theme.uiColor(l.tint ?? SmartHome.warmTint)) : RoomTone.dim)
            .frame(width: min(160, cell - 32))
            .frame(minHeight: 44)
            .disabled(l.away)
            .accessibilityLabel("\(l.name) brightness")
            .accessibilityValue("\(Int(level(l).rounded()))%")
            .accessibilityIdentifier("smarthome-bright-" + l.id)
        }
        .padding(.horizontal, 8)
        .padding(.bottom, airy ? 8 : 2)
    }
}

/// A light's whites, and its colours when it takes them; the one it shows has a ring.
private struct RoomColours: View {
    let light: SmartHome.Light
    let pick: (String) -> Void

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                ForEach(SmartHome.shades) { s in
                    let now = SmartHome.isShade(s.id, of: light)
                    Button { pick(s.id) } label: {
                        Text(s.label).font(.nx(.subheadline)).foregroundStyle(RoomTone.ink).lineLimit(1).fixedSize()
                            .padding(.horizontal, 12).frame(minHeight: 34)
                            .background(Color.white.opacity(0.1), in: Capsule())
                            .overlay { if now { Capsule().strokeBorder(RoomTone.ink, lineWidth: 1.5) } }
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(now ? .isSelected : [])
                    .accessibilityIdentifier("smarthome-shade-" + s.id)
                }
            }
            if light.hues {
                HStack(spacing: 0) {
                    ForEach(SmartHome.hues) { h in
                        let now = SmartHome.isShade(h.id, of: light)
                        Button { pick(h.id) } label: {
                            Circle().fill(Color(uiColor: Theme.uiColor(h.hex))).frame(width: 24, height: 24)
                                .padding(4)
                                .overlay { if now { Circle().strokeBorder(RoomTone.ink, lineWidth: 2) } }
                                .frame(width: 40, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(h.id)
                        .accessibilityAddTraits(now ? .isSelected : [])
                        .accessibilityIdentifier("smarthome-shade-" + h.id)
                    }
                }
            }
        }
        .padding(10)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .environment(\.colorScheme, .dark)
        .presentationBackground(RoomTone.raised)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("smarthome-colours-" + light.id)
    }
}

// MARK: the picture

/// The room's own colours, the same in light and dark (smarthome.css .smh-room).
private enum RoomTone {
    static func of(_ hex: String) -> Color { Color(uiColor: Theme.uiColor(hex)) }
    static let ceiling = of("#0E1016")
    static let wallTop = of("#14171F")
    static let wallFoot = of("#1B1F29")
    static let floorTop = of("#11131A")
    static let floorFoot = of("#0D0F14")
    static let ink = of("#EDEDEA")
    static let muted = of("#B4B8C6")
    static let dim = of("#6B6B6B")
    static let raised = of("#242424")
}

/// what a lamp looks like now; the glow and the lamp animate when it changes
private struct LampLook: Equatable {
    var kind: SmartHome.Lamp
    var tint: String
    var on: Bool
    /// 0...1
    var level: Double

    /// `share` of the light's colour in another
    func mixed(_ share: Double, into other: String) -> Color {
        let c = WorkstreamColor.rgb(tint) ?? [255, 200, 138]
        let o = WorkstreamColor.rgb(other) ?? [230, 220, 200]
        func part(_ i: Int) -> Double { (c[i] * share + o[i] * (1 - share)) / 255 }
        return Color(.sRGB, red: part(0), green: part(1), blue: part(2))
    }
    var light: Color { mixed(1, into: "#000000") }
}

/// A lamp's light on the wall and its pool on the floor.
private struct RoomGlow: View {
    let look: LampLook
    let centre: CGFloat
    let spread: CGFloat
    let ceiling: CGFloat
    let floorAt: CGFloat

    private var glow: (height: CGFloat, y: CGFloat) {
        switch look.kind {
        case .ceiling: return (460, ceiling + 120)
        case .desk: return (460, floorAt - 100)
        case .strip: return (300, floorAt - 10)
        }
    }

    var body: some View {
        ZStack {
            pool(look.on ? 0.14 + look.level * 0.4 : 0).frame(width: spread, height: glow.height).position(x: centre, y: glow.y)
            pool(look.level * 0.34).frame(width: spread * 0.66, height: 64).position(x: centre, y: floorAt + 20)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func pool(_ strength: Double) -> some View {
        EllipticalGradient(colors: [look.light, look.light.opacity(0)], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
            .opacity(strength)
            .blendMode(.screen)
    }
}

private struct LampPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.brightness(configuration.isPressed ? 0.08 : 0)
    }
}

private extension SmartHome.Lamp {
    /// the drawing's own box (Room.tsx viewBox)
    var box: CGSize {
        switch self {
        case .ceiling: return CGSize(width: 120, height: 120)
        case .desk: return CGSize(width: 180, height: 150)
        case .strip: return CGSize(width: 230, height: 90)
        }
    }

    /// how large it stands in a cell this wide
    func size(in cell: CGFloat) -> CGSize {
        let full: CGFloat = self == .ceiling ? 116 : self == .desk ? 168 : 216
        let w = min(full, cell - 14)
        return CGSize(width: w, height: w * box.height / box.width)
    }
}

/// The lamp itself, the laptop's drawing: a shade hanging from the ceiling, a lamp on a desk, or a bed with the strip under it.
private struct LampPicture: View {
    let look: LampLook

    private var shade: Color { look.on ? look.mixed(0.32, into: "#E6DCC8") : RoomTone.of("#38352F") }
    private var lit: Color { look.on ? look.light : RoomTone.of("#4A463F") }

    var body: some View {
        ZStack {
            switch look.kind {
            case .ceiling:
                part { $0.addRect(CGRect(x: 58.75, y: 0, width: 2.5, height: 52)) }.fill(RoomTone.of("#5C564C"))
                part { p in
                    p.move(to: CGPoint(x: 20, y: 88))
                    p.addQuadCurve(to: CGPoint(x: 60, y: 50), control: CGPoint(x: 24, y: 50))
                    p.addQuadCurve(to: CGPoint(x: 100, y: 88), control: CGPoint(x: 96, y: 50))
                    p.closeSubpath()
                }
                .fill(shade)
                part { $0.addEllipse(in: CGRect(x: 22, y: 83, width: 76, height: 12)) }.fill(lit)
            case .desk:
                part { p in
                    p.addRect(CGRect(x: 10, y: 96, width: 160, height: 6))
                    p.addRect(CGRect(x: 24, y: 102, width: 5, height: 48))
                    p.addRect(CGRect(x: 151, y: 102, width: 5, height: 48))
                }
                .fill(RoomTone.of("#5A4A38"))
                part { p in
                    p.addLines([CGPoint(x: 96, y: 96), CGPoint(x: 82, y: 52), CGPoint(x: 106, y: 26)])
                    p.addLines([CGPoint(x: 84, y: 96), CGPoint(x: 108, y: 96)])
                }
                .stroke(RoomTone.of("#8D867A"), lineWidth: 3.3)
                part { p in
                    p.addLines([CGPoint(x: 92, y: 12), CGPoint(x: 138, y: 27), CGPoint(x: 124, y: 49), CGPoint(x: 81, y: 31)])
                    p.closeSubpath()
                }
                .fill(shade)
                part { p in
                    p.addLines([CGPoint(x: 81, y: 31), CGPoint(x: 124, y: 49), CGPoint(x: 121, y: 53), CGPoint(x: 79, y: 36)])
                    p.closeSubpath()
                }
                .fill(lit)
            case .strip:
                part { $0.addRoundedRect(in: CGRect(x: 8, y: 42, width: 214, height: 36), cornerSize: CGSize(width: 7, height: 7)) }.fill(RoomTone.of("#3A3850"))
                part { $0.addRoundedRect(in: CGRect(x: 0, y: 8, width: 15, height: 82), cornerSize: CGSize(width: 5, height: 5)) }.fill(RoomTone.of("#2E2A38"))
                part { $0.addRoundedRect(in: CGRect(x: 22, y: 24, width: 56, height: 22), cornerSize: CGSize(width: 9, height: 9)) }
                    .fill(look.on ? look.mixed(0.22, into: "#D8D2E6") : RoomTone.of("#8F8AA3"))
                part { $0.addRoundedRect(in: CGRect(x: 10, y: 82, width: 212, height: 4), cornerSize: CGSize(width: 2, height: 2)) }.fill(lit)
            }
        }
    }

    private func part(_ draw: @escaping @Sendable (inout Path) -> Void) -> LampPart { LampPart(box: look.kind.box, draw: draw) }
}

/// One piece of a lamp, written in the drawing's own numbers and scaled to the space it gets.
private struct LampPart: Shape {
    let box: CGSize
    let draw: @Sendable (inout Path) -> Void

    func path(in rect: CGRect) -> Path {
        var p = Path()
        draw(&p)
        return p.applying(CGAffineTransform(scaleX: rect.width / box.width, y: rect.height / box.height))
    }
}

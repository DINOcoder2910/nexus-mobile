import SwiftUI
import UIKit
import NexusCore

// The Time screen's dial (Dec 22 2026, the laptop's desktop/src/time/Dial.tsx; the arithmetic is NexusCore TimeDial): an hour's face
// with a ring you turn by hand. Idle it says how long; running it is the clock. It wears the colour of what you are working on.

/// The face: sixty minute marks, the track, the length on it (past the hour on a thinner ring inside), and the knob while it can be
/// set. Drawn in one go, so turning it redraws this and nothing else.
struct DialRing: View, Animatable {
    var minutes: Double
    let color: Color
    /// the knob is there: the ring can be turned
    var sets = false
    var live = false

    var animatableData: Double {
        get { minutes }
        set { minutes = newValue }
    }

    var body: some View {
        let m: Double = minutes
        let c: Color = color
        let knob: Bool = sets
        let glow: Double = live ? 0.8 : 0.45
        Canvas { ctx, size in
            DialInk.draw(&ctx, size, minutes: m, color: c, knob: knob, glow: glow)
        }
    }
}

/// How the face is drawn, on the laptop's 360 by 360 square.
private enum DialInk {
    static let ring: Double = 142
    static let inner: Double = 122

    static func draw(_ ctx: inout GraphicsContext, _ size: CGSize, minutes: Double, color: Color, knob: Bool, glow: Double) {
        let scale: CGFloat = min(size.width, size.height) / 360
        ctx.translateBy(x: size.width / 2, y: size.height / 2)
        ctx.scaleBy(x: scale, y: scale)
        let laps = TimeDial.laps(minutes)
        marks(&ctx, upTo: min(60, minutes), color: color)
        let track = arc(ring, 1)
        ctx.stroke(track, with: .color(Kit.page), lineWidth: 18)
        ctx.stroke(track, with: .color(color.opacity(0.14)), lineWidth: 18)
        if laps.first > 0 {
            let first = arc(ring, laps.first)
            ctx.drawLayer { soft in
                soft.addFilter(.blur(radius: 13 * scale))
                soft.opacity = glow
                soft.stroke(first, with: .color(color), style: StrokeStyle(lineWidth: 20, lineCap: .round))
            }
            ctx.stroke(first, with: .color(color), style: StrokeStyle(lineWidth: 18, lineCap: .round))
        }
        if laps.second > 0 {
            ctx.stroke(arc(inner, laps.second), with: .color(color), style: StrokeStyle(lineWidth: 8, lineCap: .round))
        }
        if knob { hold(&ctx, minutes: minutes, second: laps.second > 0, color: color) }
    }

    private static func arc(_ radius: Double, _ part: Double) -> Path {
        var p = Path()
        p.addArc(center: .zero, radius: CGFloat(radius), startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * part), clockwise: false)
        return p
    }

    private static func marks(_ ctx: inout GraphicsContext, upTo: Double, color: Color) {
        for i in 0..<60 {
            let big: Bool = i % 5 == 0
            let a = TimeDial.spot(Double(i), radius: 164)
            let b = TimeDial.spot(Double(i), radius: big ? 173 : 168)
            var p = Path()
            p.move(to: CGPoint(x: a.x, y: a.y))
            p.addLine(to: CGPoint(x: b.x, y: b.y))
            let within: Bool = Double(i) < upTo
            let ink: Color = within ? color.opacity(0.85) : Kit.ink.opacity(0.2)
            ctx.stroke(p, with: .color(ink), style: StrokeStyle(lineWidth: big ? 2 : 1.5, lineCap: .round))
        }
    }

    private static func hold(_ ctx: inout GraphicsContext, minutes: Double, second: Bool, color: Color) {
        let at = TimeDial.spot(minutes, radius: second ? inner : ring)
        let dot = Path(ellipseIn: CGRect(x: at.x - 13, y: at.y - 13, width: 26, height: 26))
        ctx.fill(dot, with: .color(.white))
        ctx.stroke(dot, with: .color(color), lineWidth: 3)
    }
}

/// The ring's touch, in UIKit: a press that starts on the ring takes it at once, so the page under it doesn't scroll; one that starts
/// anywhere else (the middle, the corners) isn't this view's at all and scrolls as ever. A light tick for each step.
struct DialTouch: UIViewRepresentable {
    let minutes: Int
    let turn: (Int) -> Void

    final class Face: UIView {
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            guard bounds.width > 0 else { return false }
            let far: CGFloat = hypot(point.x - bounds.midX, point.y - bounds.midY) / bounds.width
            return TimeDial.holds(Double(far))
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var minutes: Int
        var turn: (Int) -> Void
        private var drag: TimeDial.Drag?
        private let tick = UISelectionFeedbackGenerator()

        init(minutes: Int, turn: @escaping (Int) -> Void) {
            self.minutes = minutes
            self.turn = turn
        }

        @objc func turned(_ g: UILongPressGestureRecognizer) {
            guard let v = g.view else { return }
            let p: CGPoint = g.location(in: v)
            let face: Double = TimeDial.face(x: Double(p.x - v.bounds.midX), y: Double(p.y - v.bounds.midY))
            switch g.state {
            case .began:
                tick.prepare()
                let d = TimeDial.Drag(at: face, minutes: minutes)
                drag = d
                say(d.minutes)
            case .changed:
                guard var d = drag else { return }
                d.move(to: face)
                drag = d
                say(d.minutes)
            default:
                drag = nil
            }
        }

        private func say(_ m: Int) {
            guard m != minutes else { return }
            minutes = m
            tick.selectionChanged()
            tick.prepare()
            turn(m)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(minutes: minutes, turn: turn) }

    func makeUIView(context: Context) -> Face {
        let v = Face()
        v.backgroundColor = .clear
        // no waiting: the press is the drag's start, and once it has begun the list's own scroll can't
        let g = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.turned(_:)))
        g.minimumPressDuration = 0
        v.addGestureRecognizer(g)
        return v
    }

    func updateUIView(_ v: Face, context: Context) {
        context.coordinator.minutes = minutes
        context.coordinator.turn = turn
    }
}

/// The dial you set: the ring, its touch, and what stands in the middle.
struct SetDial<Middle: View>: View {
    @Binding var minutes: Int
    let color: Color
    let side: CGFloat
    @ViewBuilder let middle: () -> Middle
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            DialRing(minutes: Double(minutes), color: color, sets: true)
                .animation(still ? nil : Kit.snap, value: minutes)
                .accessibilityElement()
                .accessibilityLabel("How long")
                .accessibilityValue(TimeDial.spoken(minutes))
                .accessibilityAdjustableAction { way in
                    switch way {
                    case .increment: minutes = TimeDial.stepped(minutes, up: true)
                    case .decrement: minutes = TimeDial.stepped(minutes, up: false)
                    @unknown default: break
                    }
                }
                .accessibilityIdentifier("time-dial")
            DialTouch(minutes: minutes) { minutes = $0 }
                .accessibilityHidden(true)
            DialMiddle(side: side, content: middle)
        }
        .frame(width: side, height: side)
    }
}

/// The dial while a timer (or a break) runs: only the ring moves, a little every five seconds.
struct RunDial<Middle: View>: View {
    let color: Color
    let side: CGFloat
    /// the minutes the ring shows at a time
    let ring: (Date) -> Double
    @ViewBuilder let middle: () -> Middle

    var body: some View {
        ZStack {
            TimelineView(.periodic(from: .now, by: 5)) { t in
                DialRing(minutes: ring(t.date), color: color, live: true)
            }
            .accessibilityHidden(true)
            DialMiddle(side: side, content: middle)
        }
        .frame(width: side, height: side)
    }
}

/// What stands inside the ring, kept inside it at large text sizes.
private struct DialMiddle<Content: View>: View {
    let side: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: side > 220 ? 5 : 2) { content() }
            .frame(maxWidth: side * 0.58, maxHeight: side * 0.58)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

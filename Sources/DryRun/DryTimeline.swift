import NexusCore
import SwiftUI

/// The run over time under the drawing: play, the speed, which line is drawn, and the line itself with its limit and where it fell
/// under it. A finger along it goes through the run.
struct DryTimeline: View {
    let model: DryModel
    let result: DryRun.Result
    private var clock: DryClock { model.clock }
    private var start: String? { model.bench?.start }

    var body: some View {
        VStack(spacing: 2) {
            controls
            picture.frame(height: 62)
            HStack {
                Text(DryRun.time(0, start: start))
                Spacer()
                if let t = model.shown, let l = t.limit { Text("\(t.limitName) \(DryRun.figure(l)) \(t.unit)").lineLimit(1) }
                Spacer()
                Text(DryRun.time(result.length, start: start))
            }
            .font(.nx(.caption)).monospacedDigit().foregroundStyle(Kit.muted)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .background(Kit.page)
    }

    private var controls: some View {
        HStack(spacing: 4) {
            Button { model.toggle() } label: {
                Image(systemName: clock.playing ? "pause.fill" : "play.fill").foregroundStyle(Kit.ink).frame(width: 44, height: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(clock.playing ? "Pause" : "Play").accessibilityIdentifier("dry-play")
            Text(DryRun.time(clock.t, start: start, places: 1)).font(.nx(.subheadline, .medium)).monospacedDigit().foregroundStyle(Kit.ink).accessibilityIdentifier("dry-time")
            Menu {
                ForEach([0.25, 0.5, 1, 2, 5, 10, 30, 60, 300, 1800], id: \.self) { (x: Double) in
                    Button { model.speed(x) } label: { if x == clock.speed { Label(Self.times(x), systemImage: "checkmark") } else { Text(Self.times(x)) } }
                }
            } label: { Text(Self.times(clock.speed)).font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
                .accessibilityLabel("Speed").accessibilityValue(Self.times(clock.speed)).accessibilityIdentifier("dry-speed")
            Spacer(minLength: 4)
            if let shown = model.shown {
                Menu {
                    ForEach(result.tracks) { t in
                        Button { model.track = t.id } label: { if t.id == shown.id { Label(t.name, systemImage: "checkmark") } else { Text(t.name) } }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(shown.name).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                        if let v = shown.value(at: clock.t) { Text("\(Self.reading(v)) \(shown.unit)").font(.nx(.subheadline, .medium)).monospacedDigit().foregroundStyle(Theme.planned) }
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("The line shown").accessibilityValue(shown.name).accessibilityIdentifier("dry-track")
            }
        }
    }

    private static func times(_ x: Double) -> String { "\(DryRun.figure(x))x" }
    private static func reading(_ v: Double) -> String { String(format: abs(v) < 10 ? "%.2f" : "%.1f", v) }

    private var picture: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                if let track = model.shown { DryLine(track: track, length: result.length) }
                let x = result.length > 0 ? g.size.width * min(1, clock.t / result.length) : 0
                Rectangle().fill(Kit.ink).frame(width: 2).overlay(alignment: .top) { Circle().fill(Kit.ink).frame(width: 10, height: 10).offset(y: -3) }
                    .offset(x: x - 1)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                guard g.size.width > 0 else { return }
                if clock.playing { model.send("pause") }
                model.seek(result.length * min(1, max(0, d.location.x / g.size.width)))
            })
        }
        .accessibilityElement()
        .accessibilityLabel(model.shown.map { "\($0.name) over time" } ?? "The run over time")
        .accessibilityValue(spoken)
        .accessibilityAdjustableAction { way in
            let step = result.length / 20
            model.seek(min(result.length, max(0, clock.t + (way == .increment ? step : -step))))
        }
        .accessibilityIdentifier("dry-line")
    }

    private var spoken: String {
        let n = model.shown?.dips.count ?? 0
        return DryRun.time(clock.t, start: start, places: 1) + (n > 0 ? ", falls under its limit \(Workshop.plural(n, "time"))" : "")
    }
}

/// The line alone: drawn again only when the run or the line chosen changes, not as the time moves.
private struct DryLine: View {
    let track: DryRun.Track
    let length: Double

    var body: some View {
        Canvas { c, size in
            guard length > 0, !track.v.isEmpty else { return }
            let (low, high) = track.range
            func x(_ t: Double) -> Double { size.width * min(1, t / length) }
            func y(_ v: Double) -> Double { 4 + (size.height - 8) * (1 - (v - low) / (high - low)) }
            if let l = track.limit {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: y(l)))
                p.addLine(to: CGPoint(x: size.width, y: y(l)))
                c.stroke(p, with: .color(Theme.late.opacity(0.5)), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            }
            var p = Path()
            p.move(to: CGPoint(x: x(track.t[0]), y: y(track.v[0])))
            for i in track.v.indices.dropFirst() {
                // a value holds until the next one
                p.addLine(to: CGPoint(x: x(track.t[i]), y: y(track.v[i - 1])))
                p.addLine(to: CGPoint(x: x(track.t[i]), y: y(track.v[i])))
            }
            p.addLine(to: CGPoint(x: size.width, y: y(track.v[track.v.count - 1])))
            c.stroke(p, with: .color(Theme.planned), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
            for d in track.dips.prefix(60) { c.fill(Path(ellipseIn: CGRect(x: x(d.t) - 4, y: y(d.v) - 4, width: 8, height: 8)), with: .color(Theme.late)) }
        }
    }
}

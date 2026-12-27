import SwiftUI
import UIKit
import NexusCore

/// The band at the top of the Brain (Dec 23 2026, nexus desktop/src/brain/Band.tsx): everything he kept as clusters of points, one
/// for each subject, college, project, person and topic, in its own colour and as big as what is there; what he kept in the last
/// two weeks stands out. A press keeps the list under it to that cluster. Drawn once from the laptop's own graph (`linkGraph`),
/// which BrainView asks for after its list stands; nothing moves by itself.
struct BrainBandView: View {
    let kept: Int
    let week: Int
    /// nil until the graph is worked out: the room is held, so the list doesn't jump
    let clusters: [BrainBand.Cluster]?
    /// only its head: while he looks for something, or on Linked (the clusters again, as a list)
    let small: Bool
    @Binding var on: String?
    /// the words on the button that keeps something
    let capture: String
    /// opens the whole map, on the cluster that is pressed
    let openMap: () -> Void
    let keep: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Device.isPhone ? 8 : 10) {
            head
            if !small && kept > 0 && clusters?.isEmpty != true {
                BrainSky(clusters: clusters ?? [], on: $on)
                    .frame(height: skyHeight)
            }
        }
        .padding(.horizontal, Device.isPhone ? 14 : 22)
        .padding(.vertical, Device.isPhone ? 12 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrainWash())
        .clipShape(RoundedRectangle(cornerRadius: Device.isPhone ? 20 : 26, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("brain-band")
    }

    @ScaledMetric(relativeTo: .footnote) private var line: CGFloat = 22
    /// (larger text gets the room its names need: two rows of them)
    private var skyHeight: CGFloat { (Device.isPhone ? 120 : 160) + 2 * max(0, line - 22) }

    private var head: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(kept == 0 ? "Nothing kept yet" : kept == 1 ? "1 thing kept" : "\(kept) things kept")
                    .font(.nx(Device.isPhone ? .title3 : .title2, .bold)).foregroundStyle(Kit.ink)
                Text(week == 0 ? "None this week" : "\(week) this week").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .opacity(kept == 0 ? 0 : 1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain-count")
            Spacer(minLength: 8)
            if kept > 0 {
                Button(action: openMap) {
                    Label("Map", systemImage: "circle.hexagongrid")
                        .labelStyle(BandMapLabel())
                        .font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(Kit.page.opacity(0.75), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Map of everything linked")
                .accessibilityIdentifier("brain-open-map")
            }
            Button(action: keep) {
                // (beside the map there is room for one word on the iPhone)
                Label(Device.isPhone && kept > 0 ? "Capture" : capture, systemImage: "plus")
                    .lineLimit(1)
                    .font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(Kit.page.opacity(0.75), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(capture)
            .accessibilityIdentifier("brain.keep")
        }
    }
}

/// The map's button: its mark and its word on the iPad, the mark alone on the iPhone.
private struct BandMapLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
            if !Device.isPhone { configuration.title }
        }
        .padding(.horizontal, Device.isPhone ? 0 : 14)
    }
}

/// The laptop band's own colours, faint.
struct BrainWash: View {
    var body: some View {
        let a = Theme.workstream("blue", key: "blue").opacity(0.13)
        let b = Theme.workstream("violet", key: "violet").opacity(0.09)
        let c = Theme.workstream("green", key: "green").opacity(0.13)
        ZStack {
            Kit.page
            LinearGradient(stops: [.init(color: a, location: 0), .init(color: b, location: 0.5), .init(color: c, location: 1)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

/// The clusters in the band: one Canvas for the points, a button with the name over each.
private struct BrainSky: View {
    @Environment(NexusStore.self) private var store
    let clusters: [BrainBand.Cluster]
    @Binding var on: String?
    @ScaledMetric(relativeTo: .footnote) private var line: CGFloat = 22

    var body: some View {
        GeometryReader { geo in
            let at: [BrainBand.Placed] = place(geo.size)
            let tints: [String: Color] = tint(at)
            ZStack(alignment: .topLeading) {
                Canvas { g, _ in draw(at, tints, in: g) }
                    .accessibilityHidden(true)
                    .contentShape(Rectangle())
                    .onTapGesture { on = nil }
                ForEach(at, id: \.cluster.key) { p in button(p) }
            }
        }
    }

    private func place(_ size: CGSize) -> [BrainBand.Placed] {
        guard size.width >= 100, size.height >= 60, !clusters.isEmpty else { return [] }
        let base = UIFont.preferredFont(forTextStyle: .footnote)
        let font = UIFont.systemFont(ofSize: base.pointSize, weight: .semibold)
        // (more than these never fit; the list and Linked have them all)
        return BrainBand.pack(Array(clusters.prefix(80)), w: Double(size.width), h: Double(size.height), name: Double(line), top: Device.isPhone ? 28 : 42) { t in
            Double((t as NSString).size(withAttributes: [.font: font]).width) + 14
        }
    }

    private func button(_ p: BrainBand.Placed) -> some View {
        let c = p.cluster
        let picked: Bool = on == c.key
        let w: Double = max(2 * p.r, p.width)
        let h: Double = 2 * p.r + Double(line)
        return Button { on = picked ? nil : c.key } label: {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Text(c.short)
                    .font(.nx(.footnote, .semibold))
                    .foregroundStyle(on == nil || picked ? Kit.ink : Kit.muted)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .frame(height: line)
                    .background(Kit.page.opacity(picked ? 0.9 : 0), in: Capsule())
            }
            .frame(width: w, height: h)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .position(x: p.x, y: p.y + Double(line) / 2)
        .accessibilityLabel("\(c.title), \(c.items.count) kept, \(c.count) linked")
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier("brain-cluster." + c.title)
    }

    // MARK: drawing

    private func tint(_ at: [BrainBand.Placed]) -> [String: Color] {
        var subjects: [String: String] = [:]
        for w in store.snapshot.workstreams.values { subjects[w.name] = w.id }
        var out: [String: Color] = [:]
        for p in at {
            switch p.cluster.hue {
            case .subject(let s): out[p.cluster.key] = subjects[s].map { store.color(workstream: $0) } ?? Self.kind("college")
            case .kind(let k): out[p.cluster.key] = Self.kind(k)
            }
        }
        return out
    }

    /// The laptop's colours for what belongs to no subject (mapdraw.ts KIND_HUE).
    static func kind(_ k: String) -> Color {
        let names: [String: String] = ["person": "violet", "topic": "pink", "project": "teal", "place": "olive"]
        let n: String = names[k] ?? "slate"
        return Theme.workstream(n, key: n)
    }

    private func draw(_ at: [BrainBand.Placed], _ tints: [String: Color], in g: GraphicsContext) {
        links(at, in: g)
        for p in at {
            var c = g
            c.opacity = on == nil || on == p.cluster.key ? 1 : 0.25
            cluster(p, tints[p.cluster.key] ?? Kit.muted, in: c)
        }
    }

    /// What two clusters share, as one thin line between them.
    private func links(_ at: [BrainBand.Placed], in g: GraphicsContext) {
        var spot: [String: CGPoint] = [:]
        for p in at { spot[p.cluster.key] = CGPoint(x: p.x, y: p.y) }
        for p in at {
            for (k, n) in p.cluster.near {
                guard let q = spot[k] else { continue }
                var strength: Double = min(0.3, 0.1 + Double(n) * 0.02)
                if let on { strength *= on == k || on == p.cluster.key ? 1.4 : 0.2 }
                let bend: Double = BrainBand.hash(k) % 2 == 1 ? 26 : -26
                var path = Path()
                path.move(to: CGPoint(x: p.x, y: p.y))
                path.addQuadCurve(to: q, control: CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2 + bend))
                g.stroke(path, with: .color(Kit.muted.opacity(strength)), lineWidth: 1)
            }
        }
    }

    private func cluster(_ p: BrainBand.Placed, _ hue: Color, in g: GraphicsContext) {
        let far: Double = p.r - 3
        let pts: [BrainBand.Point] = Array(p.cluster.points.prefix(220))
        func disc(_ x: Double, _ y: Double, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
        g.fill(disc(p.x, p.y, p.r), with: .color(hue.opacity(on == p.cluster.key ? 0.2 : 0.1)))
        var rays = Path()
        for t in pts.prefix(90) {
            rays.move(to: CGPoint(x: p.x, y: p.y))
            rays.addLine(to: CGPoint(x: p.x + t.x * far, y: p.y + t.y * far))
        }
        g.stroke(rays, with: .color(hue.opacity(0.18)), lineWidth: 1)
        var small = Path(), hubs = Path()
        for t in pts where !t.fresh {
            if t.hub { hubs.addPath(disc(p.x + t.x * far, p.y + t.y * far, 2.6)) } else { small.addPath(disc(p.x + t.x * far, p.y + t.y * far, 1.8)) }
        }
        g.fill(small, with: .color(hue.opacity(0.55)))
        g.fill(hubs, with: .color(hue.opacity(0.85)))
        g.fill(disc(p.x, p.y, min(8, 3.5 + p.r / 14)), with: .color(hue))
        // what he kept lately: a bigger point with a pale heart
        for t in pts where t.fresh {
            let x: Double = p.x + t.x * far, y: Double = p.y + t.y * far
            g.fill(disc(x, y, 4), with: .color(hue))
            g.fill(disc(x, y, 1.7), with: .color(.white))
        }
    }
}

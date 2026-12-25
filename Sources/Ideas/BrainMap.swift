import SwiftUI
import UIKit
import NexusCore

// Brain › Linked › Map: everything Nexus knows and how it is linked (the laptop's desktop/src/brain/BrainMap.tsx; NexusCore
// BrainLinks has the places, the camera, what a touch means and the card). One Canvas draws it all: a path per link type and per
// dot colour, so thousands of dots stay smooth.

/// The whole graph with its places, worked out once off the main thread and kept for the hubs list and the map. Read again when
/// the Brain opens or the folder was read again, never on a timer (but while the backend is still working the links out).
@MainActor @Observable
final class BrainGraphModel {
    static let shared = BrainGraphModel()

    /// Everything the screens draw from, made together so they never disagree.
    struct Made {
        var graph: BrainLinks.Graph
        var placed: [BrainLinks.Placed]
        var groups: [BrainLinks.HubGroup]
        /// the different hues, and which each thing has
        var hues: [String]
        var hueOf: [Int]
        /// the hubs' numbers: drawn over the dots
        var hubs: [Int]

        init(_ g: BrainLinks.Graph) {
            graph = g
            placed = BrainLinks.layout(g)
            groups = BrainLinks.hubGroups(g)
            hues = []
            hueOf = []
            hubs = []
            var at: [String: Int] = [:]
            hueOf.reserveCapacity(placed.count)
            for (i, p) in placed.enumerated() {
                if let k = at[p.hue] { hueOf.append(k) } else {
                    at[p.hue] = hues.count
                    hueOf.append(hues.count)
                    hues.append(p.hue)
                }
                if p.hub { hubs.append(i) }
            }
        }
    }

    private(set) var made: Made?
    private(set) var tidy: BrainLinks.Tidy?
    /// the backend has answered (or failed to) at least once for this folder
    private(set) var asked = false
    private(set) var problem: String?
    private var root: URL?
    private var readAt: Date?

    private struct Got { var made: Made?, same = false, reading = false, tidy: BrainLinks.Tidy?, problem: String? }

    /// `again` reads it even when the folder hasn't been read since (the Brain opening).
    func load(_ store: NexusStore, again: Bool = false) async {
        let folder = store.folder
        let stamp: Date? = store.snapshot.loadedAt
        if root != folder { made = nil; tidy = nil; asked = false; readAt = nil; root = folder }
        if !again, asked, readAt == stamp { return }
        while !Task.isCancelled {
            let old: BrainLinks.Graph? = made?.graph
            let got: Got = await Task.detached(priority: .userInitiated) { Self.read(folder, old: old) }.value
            if Task.isCancelled || root != folder { return }
            problem = got.problem
            tidy = got.tidy
            if let m = got.made { made = m } else if !got.same, !got.reading, got.problem == nil { made = nil }
            if !got.reading { asked = true; readAt = stamp; return }
            try? await Task.sleep(for: .seconds(BrainLinks.readAgain))
        }
    }

    nonisolated private static func read(_ folder: URL, old: BrainLinks.Graph?) -> Got {
        var got = Got()
        if let t = try? FolderAccess.read(folder.appendingPathComponent(BrainLinks.Lint.path)), let v = try? JSONValue.parse(t),
           let l = BrainLinks.Lint.read(v) { got.tidy = BrainLinks.tidy(l) }
        do {
            let v = try SharedBackend.shared.call("linkGraph", [], folder: folder)
            guard let g = BrainLinks.Graph.read(v) else { return got }
            got.reading = g.reading
            if g.nodes.isEmpty { return got }
            if g == old { got.same = true } else { got.made = Made(g) }
        } catch {
            got.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
        }
        return got
    }
}

/// The map as a page: `focus` is a thing's key to open it on, "" for everything.
struct BrainMapPage: View {
    var focus = ""

    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    @Environment(\.colorScheme) private var scheme
    @State private var model = BrainGraphModel.shared
    @State private var camera = BrainLinks.Camera()
    /// the picked thing's key: its number is another thing's once the graph is read again
    @State private var pickedKey: String?
    @State private var hover: Int?
    @State private var off: Set<Int> = []
    @State private var size: CGSize = .zero
    /// moved by hand: a turned screen keeps where it was instead of fitting everything again
    @State private var moved = false
    @State private var started = false
    @State private var query = ""
    @State private var flight: Task<Void, Never>?
    @FocusState private var finding: Bool

    private var picked: Int? { pickedKey.flatMap { model.made?.graph.index(of: $0) } }
    private var shown: Int? { picked ?? hover }

    var body: some View {
        Group {
            if let m = model.made {
                map(m)
            } else if model.asked {
                if let why = model.problem {
                    EmptyNote(title: "The map couldn’t be read", detail: why, icon: "exclamationmark.triangle")
                } else {
                    EmptyNote(title: "Nothing to map yet", detail: "Subjects, tasks, files and recordings appear here as they are linked.", icon: "circle.hexagongrid")
                }
            } else {
                ProgressView("Drawing the map…")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Kit.page)
        .navigationTitle("Map")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.snapshot.loadedAt) { await model.load(store) }
        .onChange(of: model.made?.graph.nodes.count) { _, _ in
            hover = nil // (its number means another thing now)
        }
        .onDisappear { flight?.cancel() }
    }

    private func map(_ m: BrainGraphModel.Made) -> some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    MapCanvas(made: m, camera: camera, shown: shown, off: off, colors: colors(m), dark: scheme == .dark)
                        .accessibilityHidden(true)
                    MapTouches(value: "\(m.graph.nodes.count) things, zoom \(String(format: "%.1f", camera.s))", act: { act($0, m) })
                    card(m, geo.size)
                    findBox(m).padding(12)
                }
                .clipped()
                .onAppear { sized(geo.size, m) }
                .onChange(of: geo.size) { _, s in sized(s, m) }
            }
            Divider()
            foot(m)
        }
    }

    // MARK: colours

    /// A colour for each hue of the graph: a subject's own (as its sidebar row), a kind's, or faint.
    private func colors(_ m: BrainGraphModel.Made) -> [Color] {
        var byName: [String: Workstream] = [:]
        for w in store.snapshot.workstreams.values { byName[w.name] = w }
        let dark: Bool = scheme == .dark
        return m.hues.map { h -> Color in
            var pair: (light: String, dark: String) = Tok.faint
            if h.hasPrefix("ws:") {
                let name = String(h.dropFirst(3))
                if let w = byName[name] { pair = Theme.workstreamHex(w.color, key: w.id) }
            } else if h == "alone" {
                pair = Tok.warn
            } else if let named = Self.kindHue[h], let p = WorkstreamColor.hex[named] {
                pair = p
            }
            return Color(uiColor: Theme.uiColor(dark ? pair.dark : pair.light))
        }
    }
    private static let kindHue: [String: String] = ["person": "violet", "topic": "pink", "project": "teal", "college": "slate", "place": "olive"]

    // MARK: moving about

    private func sized(_ s: CGSize, _ m: BrainGraphModel.Made) {
        guard s.width > 50, s.height > 50 else { return }
        size = s
        if !started {
            started = true
            if !focus.isEmpty, let i = m.graph.index(of: focus) {
                camera = .on(m.placed[i], s: 2.6)
                pickedKey = focus
                moved = true
                return
            }
        }
        if !moved { camera = fitted(m) }
    }

    private func fitted(_ m: BrainGraphModel.Made) -> BrainLinks.Camera {
        BrainLinks.fit(m.placed, width: Double(size.width), height: Double(size.height))
    }

    /// there in a moment, so where it is on the map is seen (at once when Reduce Motion is on)
    private func fly(to end: BrainLinks.Camera) {
        flight?.cancel()
        let start = camera
        guard !UIAccessibility.isReduceMotionEnabled, start.s > 0, end.s > 0 else { camera = end; return }
        flight = Task { @MainActor in
            let steps = 20
            for k in 1...steps {
                try? await Task.sleep(for: .milliseconds(16))
                if Task.isCancelled { return }
                let t: Double = Double(k) / Double(steps)
                let e: Double = 1 - pow(1 - t, 3)
                let s: Double = start.s * pow(end.s / start.s, e)
                camera = BrainLinks.Camera(s: s, x: start.x + (end.x - start.x) * e, y: start.y + (end.y - start.y) * e)
            }
            camera = end
        }
    }

    private func pick(_ i: Int, _ m: BrainGraphModel.Made, zoom: Double = 3) {
        pickedKey = m.graph.nodes[i].k
        moved = true
        fly(to: .on(m.placed[i], s: zoom))
    }

    private func act(_ a: MapTouches.Act, _ m: BrainGraphModel.Made) {
        let w = Double(size.width), h = Double(size.height)
        switch a {
        case .drag(let by):
            flight?.cancel()
            moved = true
            camera = camera.moved(dx: Double(by.x), dy: Double(by.y))
        case .zoom(let f, let at):
            flight?.cancel()
            moved = true
            camera = camera.zoomed(by: Double(f), atX: Double(at.x), atY: Double(at.y), width: w, height: h)
        case .zoomIn(let at):
            moved = true
            fly(to: camera.zoomed(by: 2.2, atX: Double(at.x), atY: Double(at.y), width: w, height: h))
        case .tap(let at):
            finding = false
            let i: Int? = BrainLinks.hitTest(m.placed, x: Double(at.x), y: Double(at.y), camera: camera, width: w, height: h)
            pickedKey = i.map { m.graph.nodes[$0].k }
        case .hover(let at):
            let i: Int? = at.flatMap { BrainLinks.hitTest(m.placed, x: Double($0.x), y: Double($0.y), camera: camera, width: w, height: h, reach: 12, hubLead: 4) }
            if i != hover { hover = i }
        }
    }

    // MARK: find

    private func findBox(_ m: BrainGraphModel.Made) -> some View {
        let found: [Int] = BrainLinks.find(m.graph, query)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Kit.muted)
                    TextField("Find on the map", text: $query)
                        .focused($finding)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit { if let i = found.first { take(i, m) } }
                        .accessibilityIdentifier("brain.map.find")
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Kit.faint).frame(width: 28, height: 28).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear")
                    }
                }
                .font(.nx(.callout))
                .padding(.horizontal, 10)
                .frame(height: 40)
                .frame(maxWidth: 300)
                .background(Kit.paper, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).strokeBorder(Kit.line))
                Button {
                    moved = false
                    fly(to: fitted(m))
                } label: {
                    Label("Fit", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                        .padding(.horizontal, 12).frame(height: 40)
                        .background(Kit.paper, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).strokeBorder(Kit.line))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("brain.map.fit")
            }
            if !query.trimmingCharacters(in: .whitespaces).isEmpty { results(found, m) }
        }
    }

    private func results(_ found: [Int], _ m: BrainGraphModel.Made) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if found.isEmpty {
                Text("Nothing on the map is called that").font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(12)
            }
            ForEach(found, id: \.self) { i in
                Button { take(i, m) } label: { resultRow(m.graph.nodes[i]) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("brain.map.found")
            }
        }
        .frame(width: 300, alignment: .leading)
        .background(Kit.paper, in: RoundedRectangle(cornerRadius: Kit.menuRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Kit.menuRadius, style: .continuous).strokeBorder(Kit.line))
    }

    private func resultRow(_ n: BrainLinks.GNode) -> some View {
        let kind: String = BrainLinks.kindWord(n.kind)
        let under: String = n.kind != "subject" && !(n.s ?? "").isEmpty ? "\(kind) · \(n.s ?? "")" : kind
        return HStack(spacing: 10) {
            Image(systemName: LinkLook.icon(n.kind)).foregroundStyle(Kit.muted).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(n.t).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1)
                Text(under).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private func take(_ i: Int, _ m: BrainGraphModel.Made) {
        query = ""
        finding = false
        pick(i, m)
    }

    // MARK: the card of the picked thing

    @ViewBuilder
    private func card(_ m: BrainGraphModel.Made, _ room: CGSize) -> some View {
        if let i = picked, m.placed.indices.contains(i), let c = BrainLinks.card(m.graph, i) {
            let narrow: Bool = room.width < 560
            let wide: CGFloat = narrow ? room.width - 24 : 300
            let one = MapCard(card: c, node: m.graph.nodes[i].node, near: { pick($0, m, zoom: max(3, camera.s)) },
                              open: { open(m.graph.nodes[i].node) }, goIn: { pick(i, m, zoom: min(14, max(4.5, camera.s * 1.8))) })
                .frame(width: wide)
            if narrow {
                one.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 12)
            } else {
                CardPlace(at: spot(m.placed[i], room)) { one }
            }
        }
    }

    private func spot(_ p: BrainLinks.Placed, _ room: CGSize) -> CGPoint {
        let at = camera.toScreen(p, width: Double(room.width), height: Double(room.height))
        return CGPoint(x: at.x, y: at.y)
    }

    private func open(_ n: BrainLinks.Node) { LinkOpen.open(n, store: store, push: pushPage) }

    // MARK: the foot: what the colours mean, how much there is

    private func foot(_ m: BrainGraphModel.Made) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(m.graph.types.enumerated()), id: \.offset) { k, t in typeButton(k, t) }
                }
            }
            Text(counts(m.graph.count)).font(.nx(.caption)).foregroundStyle(Kit.muted).accessibilityIdentifier("brain.map.counts")
            Text("Pinch to zoom · drag to move · tap a dot to see it").font(.nx(.caption)).foregroundStyle(Kit.faint)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        // clear of the feedback button at the iPad's corner
        .padding(.trailing, Device.isPhone ? 0 : 64)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func typeButton(_ k: Int, _ t: String) -> some View {
        let on: Bool = !off.contains(k)
        return Button { if on { off.insert(k) } else { off.remove(k) } } label: {
            HStack(spacing: 6) {
                Circle().fill(LinkLook.typeColor(t)).frame(width: 8, height: 8)
                Text(t).font(.nx(.footnote)).foregroundStyle(Kit.ink).strikethrough(!on)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 34)
            .background(on ? Kit.rests : Color.clear, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
            .opacity(on ? 1 : 0.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(on ? "shown" : "hidden")
        .accessibilityIdentifier("brain.map.type." + t)
    }

    private func counts(_ c: BrainLinks.Graph.Count) -> String {
        var parts: [String] = ["\(BrainLinks.thousands(c.hubs)) hubs", "\(BrainLinks.thousands(c.things)) things", "\(BrainLinks.thousands(c.links)) links"]
        if c.alone > 0 { parts.append("\(BrainLinks.thousands(c.alone)) linked to nothing yet") }
        return parts.joined(separator: " · ")
    }
}

/// The picked thing's card: what it is, what it is linked to, Open, and Go in for a hub.
private struct MapCard: View {
    let card: BrainLinks.Card
    let node: BrainLinks.Node
    let near: (Int) -> Void
    let open: () -> Void
    let goIn: () -> Void

    private var eyebrow: String {
        guard let s = card.subject, !s.isEmpty else { return card.kind }
        return "\(card.kind) · \(s)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(eyebrow).font(.nx(.caption, .medium)).foregroundStyle(Kit.muted).lineLimit(1)
                Text(card.title).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).lineLimit(2)
                    .accessibilityIdentifier("brain.map.card.title")
                Text(card.links).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(3)
            }
            if !card.with.isEmpty { neighbours }
            HStack(spacing: 8) {
                if node.open != nil {
                    Button { open() } label: { Label("Open", systemImage: "arrow.up.forward.square") }
                        .mainButton().accessibilityIdentifier("brain.map.open")
                }
                if node.hub {
                    Button { goIn() } label: { Label("Go in", systemImage: "plus.magnifyingglass") }
                        .softButton().accessibilityIdentifier("brain.map.in")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.paper, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous).strokeBorder(Kit.line))
        .shadow(color: .black.opacity(0.14), radius: 14, y: 5)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("brain.map.card")
    }

    private var neighbours: some View {
        FlowRow(spacing: 6) {
            ForEach(card.with) { w in
                Button { near(w.index) } label: {
                    Text(w.title).font(.nx(.footnote)).foregroundStyle(Kit.ink).lineLimit(1)
                        .padding(.horizontal, 10).frame(minHeight: 32)
                        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("brain.map.near")
            }
            if card.more > 0 { Text("+\(card.more)").font(.nx(.footnote)).foregroundStyle(Kit.faint).frame(minHeight: 32) }
        }
    }
}

/// Puts a card beside a point, on its other side where there is no room, and always whole inside.
private struct CardPlace: Layout {
    var at: CGPoint

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let v = subviews.first else { return }
        let s: CGSize = v.sizeThatFits(.unspecified)
        var x: CGFloat = at.x + 22
        if x + s.width > bounds.width - 12 { x = at.x - 22 - s.width }
        x = max(12, min(x, bounds.width - 12 - s.width))
        // (under the find box)
        let y: CGFloat = max(64, min(at.y - 40, bounds.height - 12 - s.height))
        v.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), proposal: ProposedViewSize(s))
    }
}

/// The drawing: links under dots under hubs under names, as the laptop's.
private struct MapCanvas: View {
    let made: BrainGraphModel.Made
    let camera: BrainLinks.Camera
    let shown: Int?
    let off: Set<Int>
    let colors: [Color]
    let dark: Bool

    var body: some View {
        Canvas { ctx, size in draw(ctx, size) }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let w = Double(size.width), h = Double(size.height)
        let at: [CGPoint] = made.placed.map { p in
            let s = camera.toScreen(p, width: w, height: h)
            return CGPoint(x: s.x, y: s.y)
        }
        var lit: Set<Int>?
        if let i = shown, at.indices.contains(i) { lit = Set(made.graph.near(i)).union([i]) }
        links(ctx, at, size, lit: lit)
        dots(ctx, at, size, lit: lit)
        hubs(ctx, at, size, lit: lit)
        names(ctx, at, size, lit: lit)
    }

    private func links(_ ctx: GraphicsContext, _ at: [CGPoint], _ size: CGSize, lit: Set<Int>?) {
        let g = made.graph
        var paths = [Path](repeating: Path(), count: g.types.count)
        var hot = paths
        let pick: Int = lit == nil ? -1 : (shown ?? -1)
        for e in g.edges where !off.contains(e.type) {
            let a = at[e.from], b = at[e.to]
            if a.x < 0 && b.x < 0 || a.y < 0 && b.y < 0 { continue }
            if a.x > size.width && b.x > size.width || a.y > size.height && b.y > size.height { continue }
            if e.from == pick || e.to == pick {
                hot[e.type].move(to: a)
                hot[e.type].addLine(to: b)
            } else {
                paths[e.type].move(to: a)
                paths[e.type].addLine(to: b)
            }
        }
        for (k, t) in g.types.enumerated() {
            let c: Color = LinkLook.typeColor(t)
            let rest: Double = lit != nil ? 0.05 : (t == "part of" ? 0.16 : 0.32)
            ctx.stroke(paths[k], with: .color(c.opacity(rest)), lineWidth: 0.7)
            if lit != nil { ctx.stroke(hot[k], with: .color(c.opacity(0.9)), lineWidth: 1.5) }
        }
    }

    private func seen(_ p: CGPoint, _ size: CGSize, _ edge: CGFloat) -> Bool {
        p.x > -edge && p.y > -edge && p.x < size.width + edge && p.y < size.height + edge
    }

    private static func disc(_ p: CGPoint, _ r: Double) -> CGRect {
        CGRect(x: Double(p.x) - r, y: Double(p.y) - r, width: r * 2, height: r * 2)
    }

    /// the small dots, a path for each colour and strength (the more linked, the stronger)
    private func dots(_ ctx: GraphicsContext, _ at: [CGPoint], _ size: CGSize, lit: Set<Int>?) {
        let steps = 5
        let grow: Double = min(2.2, max(1, camera.s.squareRoot()))
        var paths = [Path](repeating: Path(), count: colors.count * steps)
        var alone = Path()
        for (i, p) in made.placed.enumerated() where !p.hub {
            guard seen(at[i], size, 30) else { continue }
            let d: Int = made.graph.nodes[i].d
            // the last step is what is dimmed by a picked thing
            var step: Int = min(steps - 2, d / 3)
            if let lit, !lit.contains(i) { step = steps - 1 }
            paths[made.hueOf[i] * steps + step].addEllipse(in: Self.disc(at[i], p.r * grow))
            if d == 0 { alone.addEllipse(in: Self.disc(at[i], p.r * grow + 3.5)) }
        }
        for (k, path) in paths.enumerated() where !path.isEmpty {
            let step: Int = k % steps
            let alpha: Double = step == steps - 1 ? 0.12 : 0.58 + 0.12 * Double(step)
            ctx.fill(path, with: .color(colors[k / steps].opacity(alpha)))
        }
        if !alone.isEmpty { ctx.stroke(alone, with: .color(Theme.dynamic(Tok.warn).opacity(lit == nil ? 0.6 : 0.12)), lineWidth: 1) }
        if let i = shown, at.indices.contains(i), !made.placed[i].hub { ring(ctx, at[i], made.placed[i].r * grow + 3) }
    }

    private func ring(_ ctx: GraphicsContext, _ p: CGPoint, _ r: Double) {
        ctx.stroke(Path(ellipseIn: Self.disc(p, r)), with: .color(Kit.ink), lineWidth: 1.5)
    }

    /// the hubs, with a soft glow behind them in the dark (on white it reads as a smudge)
    private func hubs(_ ctx: GraphicsContext, _ at: [CGPoint], _ size: CGSize, lit: Set<Int>?) {
        let grow: Double = min(1.6, max(0.8, camera.s))
        for i in made.hubs where seen(at[i], size, 30) {
            let r: Double = made.placed[i].r * grow
            let c: Color = colors[made.hueOf[i]]
            let dim: Bool = lit.map { !$0.contains(i) } ?? false
            if dark && !dim {
                let glow = Gradient(colors: [c.opacity(0.33), c.opacity(0)])
                ctx.fill(Path(ellipseIn: Self.disc(at[i], r * 3.4)), with: .radialGradient(glow, center: at[i], startRadius: 0, endRadius: CGFloat(r * 3.4)))
            }
            ctx.fill(Path(ellipseIn: Self.disc(at[i], r)), with: .color(c.opacity(dim ? 0.12 : 1)))
            if i == shown { ring(ctx, at[i], r + 3) }
        }
    }

    /// names come in as you zoom: subjects always, then hubs, then everything near the middle; none over another
    private func names(_ ctx: GraphicsContext, _ at: [CGPoint], _ size: CGSize, lit: Set<Int>?) {
        var taken: [CGRect] = []
        if let i = shown, at.indices.contains(i) { name(ctx, i, at[i], strong: true, dim: false, &taken) }
        for i in made.graph.ranked {
            if taken.count >= 70 { break }
            if i == shown || !seen(at[i], size, 0) { continue }
            let n = made.graph.nodes[i]
            let isLit: Bool = lit?.contains(i) ?? true
            if n.kind == "subject" {
                name(ctx, i, at[i], strong: true, dim: !isLit, &taken)
            } else if lit != nil {
                if isLit && (n.hub || camera.s > 2.2) { name(ctx, i, at[i], strong: false, dim: false, &taken) }
            } else if n.hub ? (camera.s >= 1.5 || n.d > 60) : camera.s >= 4 {
                name(ctx, i, at[i], strong: false, dim: false, &taken)
            }
        }
    }

    private func name(_ ctx: GraphicsContext, _ i: Int, _ p: CGPoint, strong: Bool, dim: Bool, _ taken: inout [CGRect]) {
        let x: Double = Double(p.x) + made.placed[i].r * max(1, min(1.6, camera.s)) + 6
        // where even a few letters would lie on another name, no text is made at all
        let start = CGRect(x: x, y: Double(p.y) - 8, width: 24, height: 16)
        if taken.contains(where: { $0.intersects(start) }) { return }
        let font: Font = strong ? .nx(size: 13, .semibold) : .nx(size: 12)
        let ink: Color = (strong ? Kit.ink : Kit.muted).opacity(dim ? 0.25 : 1)
        let text = ctx.resolve(Text(BrainLinks.short(made.graph.nodes[i].t, 34)).font(font).foregroundStyle(ink))
        let s: CGSize = text.measure(in: CGSize(width: 400, height: 40))
        let box = CGRect(x: x, y: Double(p.y) - 8, width: Double(s.width), height: 16)
        if taken.contains(where: { $0.intersects(box) }) { return }
        taken.append(box)
        ctx.draw(text, at: CGPoint(x: x, y: Double(p.y)), anchor: .leading)
    }
}

/// The fingers on the map, through UIKit: SwiftUI's drag and magnify together jump when the second finger lands, and don't say
/// where the fingers are. One finger drags (not from the left edge, which is Back's), two pinch around where they are, a tap
/// picks, two taps go in; a trackpad scrolls and pinches, a pointer lights what it is over. It is what a test and VoiceOver hold.
private struct MapTouches: UIViewRepresentable {
    enum Act {
        case drag(CGPoint), zoom(CGFloat, at: CGPoint), zoomIn(at: CGPoint), tap(CGPoint), hover(CGPoint?)
    }
    let value: String
    let act: (Act) -> Void

    func makeCoordinator() -> Hand { Hand() }

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .clear
        v.isMultipleTouchEnabled = true
        v.isAccessibilityElement = true
        v.accessibilityIdentifier = "brain.map"
        v.accessibilityLabel = "Map of everything linked. Find a thing by name in the box above it."
        let hand = context.coordinator
        let pan = UIPanGestureRecognizer(target: hand, action: #selector(Hand.pan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.allowedScrollTypesMask = .all
        let pinch = UIPinchGestureRecognizer(target: hand, action: #selector(Hand.pinch(_:)))
        let twice = UITapGestureRecognizer(target: hand, action: #selector(Hand.twice(_:)))
        twice.numberOfTapsRequired = 2
        let tap = UITapGestureRecognizer(target: hand, action: #selector(Hand.tap(_:)))
        tap.require(toFail: twice)
        let hover = UIHoverGestureRecognizer(target: hand, action: #selector(Hand.hover(_:)))
        for g in [pan, pinch, twice, tap, hover] as [UIGestureRecognizer] {
            g.delegate = hand
            v.addGestureRecognizer(g)
        }
        hand.mine = [pan, pinch]
        hand.dragging = pan
        return v
    }

    func updateUIView(_ v: UIView, context: Context) {
        context.coordinator.act = act
        if v.accessibilityValue != value { v.accessibilityValue = value }
    }

    @MainActor
    final class Hand: NSObject, UIGestureRecognizerDelegate {
        var act: (Act) -> Void = { _ in }
        var mine: [UIGestureRecognizer] = []
        weak var dragging: UIPanGestureRecognizer?
        private var last: CGPoint = .zero
        private var fingers = 0

        @objc func pan(_ g: UIPanGestureRecognizer) {
            guard g.state == .began || g.state == .changed else { return }
            let t = g.translation(in: g.view)
            g.setTranslation(.zero, in: g.view)
            act(.drag(t))
        }

        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            let at = g.location(in: g.view)
            switch g.state {
            case .began:
                last = at
                fingers = g.numberOfTouches
                act(.zoom(g.scale, at: at))
            case .changed:
                // (a finger lifted moves the middle of the pinch, not the map)
                if g.numberOfTouches != fingers { fingers = g.numberOfTouches; last = at }
                if at != last { act(.drag(CGPoint(x: at.x - last.x, y: at.y - last.y))) }
                last = at
                act(.zoom(g.scale, at: at))
            default: return
            }
            g.scale = 1
        }

        @objc func tap(_ g: UITapGestureRecognizer) { act(.tap(g.location(in: g.view))) }
        @objc func twice(_ g: UITapGestureRecognizer) { act(.zoomIn(at: g.location(in: g.view))) }
        @objc func hover(_ g: UIHoverGestureRecognizer) {
            switch g.state {
            case .began, .changed: act(.hover(g.location(in: g.view)))
            default: act(.hover(nil))
            }
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            // the left edge is the way back
            guard g === dragging, g.numberOfTouches > 0 else { return true }
            return g.location(in: g.view).x > 24
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            mine.contains { $0 === g } && mine.contains { $0 === other }
        }

        /// a drag on the map is the map's: the screens' own swipes (back from anywhere, the sidebar's) wait for it to fail
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard g === dragging, other is UIPanGestureRecognizer, !(other is UIScreenEdgePanGestureRecognizer) else { return false }
            return !mine.contains { $0 === other }
        }
    }
}

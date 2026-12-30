import SwiftUI
import UIKit
import NexusCore

// The Brain's map: everything Nexus knows and how it is linked (the laptop's desktop/src/brain/BrainMap.tsx; NexusCore
// BrainLinks has the places, the camera, what a touch means and the card). One Canvas draws it all: far
// out only each cluster's light, the lines to the hubs and the strongest curves, in short paths, so thousands of dots stay smooth.

/// The whole graph with its places, worked out once off the main thread and kept for the hubs list and the map. Read again when
/// the Brain opens or the folder was read again, never on a timer (but while the backend is still working the links out).
@MainActor @Observable
final class BrainGraphModel {
    static let shared = BrainGraphModel()

    /// A line of the map between two things, by their numbers.
    struct Line: Sendable { var a: Int, b: Int }

    /// Everything the screens draw from, made together so they never disagree. `graph` has one cluster a name (`BrainLinks.joined`).
    struct Made: Sendable {
        let id = UUID()
        var graph: BrainLinks.Graph
        /// as the backend gave it
        var read: BrainLinks.Graph
        var stands: [String: String]
        var place: BrainLinks.Placement
        var placed: [BrainLinks.Placed] { place.pos }
        var reach: [Double] { place.reach }
        var tray: BrainLinks.Tray? { place.tray }
        /// which cluster each thing is in, the clusters, and the strongest of what they share
        var root: [Int]
        var clusters: [Int]
        var curves: [BrainLinks.Shared]
        /// each thing's line to its home, by the home's colour
        var spokes: [[Line]]
        /// the number of the link type "part of"
        var part: Int?
        var groups: [BrainLinks.HubGroup]
        /// the different hues, and which each thing has
        var hues: [String]
        var hueOf: [Int]
        /// the hubs' numbers: drawn over the dots
        var hubs: [Int]

        init(_ g: BrainLinks.Graph) {
            read = g
            (graph, stands) = BrainLinks.joined(g)
            // (full screen keeps the shape it has in the half, so nothing jumps)
            place = BrainLinks.layout(graph, pane: true)
            root = BrainLinks.rootsOf(graph)
            clusters = root.indices.filter { [root] in root[$0] == $0 }
            curves = BrainLinks.curves(graph, root)
            part = graph.types.firstIndex(of: "part of")
            groups = BrainLinks.hubGroups(g)
            hues = []
            hueOf = []
            hubs = []
            spokes = []
            var at: [String: Int] = [:]
            hueOf.reserveCapacity(place.pos.count)
            for (i, p) in place.pos.enumerated() {
                if let k = at[p.hue] { hueOf.append(k) } else {
                    at[p.hue] = hues.count
                    hueOf.append(hues.count)
                    hues.append(p.hue)
                }
                if p.hub { hubs.append(i) }
            }
            spokes = [[Line]](repeating: [], count: hues.count)
            for (i, n) in graph.nodes.enumerated() where n.d > 0 && n.h != i && graph.nodes.indices.contains(n.h) {
                spokes[hueOf[n.h]].append(Line(a: i, b: n.h))
            }
        }

        /// Where the map stands for that; nil for everything, and for something nothing links to (it has no place to go to).
        func index(of at: BrainAt) -> Int? {
            var i: Int?
            switch at {
            case .all: return nil
            case .key(let k): i = graph.index(of: stands[k] ?? k)
            case .name(let name): i = named(name)
            }
            return i.flatMap { graph.nodes[$0].d > 0 ? $0 : nil }
        }
        private func named(_ name: String) -> Int? {
            let low = name.lowercased()
            return hubs.first { graph.nodes[$0].kind != "unit" && graph.nodes[$0].kind != "exam" && graph.nodes[$0].t.lowercased() == low }
        }

        func family(_ i: Int?) -> Set<Int>? { i.map { BrainLinks.family(graph, $0) } }
        func numbers(_ keys: Set<String>) -> [Int] { keys.compactMap { graph.index(of: $0) }.sorted() }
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
            let old: BrainLinks.Graph? = made?.read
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

/// The map as a page of its own (full screen on the iPad): `focus` is a thing's key to open it on, "" for everything.
struct BrainMapPage: View {
    var focus = ""

    var body: some View {
        BrainMapView(at: focus.isEmpty ? .all : .key(focus), full: true) { EmptyView() }
            .navigationTitle("Map")
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// What the map stands on: everything, or one thing by its key or its name.
enum BrainAt: Equatable { case all, key(String), name(String) }

/// The live map (the laptop's BrainMap): in the Brain's right half, and full on a page of its own with its find and what its colours
/// mean. In the half a hub he presses is told to `pick` (its page opens beside the map); anything else, and everything on the full
/// page, gets a card. Always dark, in the dark set's colours, whatever the page is in.
struct BrainMapView<Corner: View>: View {
    var at: BrainAt = .all
    var full = false
    /// the keys of what he kept lately
    var fresh: Set<String> = []
    var pick: ((BrainLinks.Node) -> Void)?
    /// opens the full page on a thing's key ("" for everything)
    var fullScreen: ((String) -> Void)?
    /// stands first among the half's buttons (Map or List)
    @ViewBuilder var corner: () -> Corner

    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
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

    private var picked: Int? { pickedKey.flatMap { model.made?.index(of: .key($0)) } }
    private var shown: Int? { picked ?? hover }

    var body: some View {
        Group {
            if let m = model.made {
                map(m)
            } else {
                Group {
                    if model.asked {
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
                .overlay(alignment: .topTrailing) { corner().padding(12) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BrainNight())
        .environment(\.colorScheme, .dark)
        // (in the half BrainView reads it, once its list stands)
        .task(id: store.snapshot.loadedAt) { if full { await model.load(store) } }
        .onDisappear { flight?.cancel() }
    }

    private func map(_ m: BrainGraphModel.Made) -> some View {
        let here: Int? = m.index(of: at)
        return VStack(spacing: 0) {
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    MapCanvas(made: m, camera: camera, shown: shown, at: here, family: full ? nil : m.family(here), fresh: m.numbers(fresh), off: off,
                              colors: colors(m), foot: full ? 2 : 12, corner: full ? 0 : 290)
                        .equatable()
                        .accessibilityHidden(true)
                    MapTouches(value: said(m, here), backEdge: full, act: { act($0, m) })
                    card(m, geo.size)
                    if full { findBox(m).padding(12) } else { tools(m, here).padding(12).frame(maxWidth: .infinity, alignment: .trailing) }
                }
                .clipped()
                .onAppear { sized(geo.size, m) }
                .onChange(of: geo.size) { _, s in sized(s, m) }
                .onChange(of: at) { _, _ in stand(m, slow: true) }
                .onChange(of: m.id) { _, _ in
                    hover = nil // (its number means another thing now)
                    if !moved { stand(m, slow: false) }
                }
            }
            if full {
                Kit.line.frame(height: 1)
                foot(m)
            }
        }
    }

    /// what a test and VoiceOver hear: how much there is, how near, and what the map stands on
    private func said(_ m: BrainGraphModel.Made, _ here: Int?) -> String {
        let words = "\(m.graph.nodes.count) things, zoom \(String(format: "%.1f", camera.s))"
        return here.map { words + ", at " + m.graph.nodes[$0].t } ?? words
    }

    /// the half's buttons: Map or List, everything in sight, full screen
    private func tools(_ m: BrainGraphModel.Made, _ here: Int?) -> some View {
        HStack(spacing: 8) {
            corner()
            tool("viewfinder", "Everything in sight", "brain.map.fit") { fitAll(m) }
            if let fullScreen {
                tool("arrow.up.left.and.arrow.down.right", "Full screen", "brain.map.full") { fullScreen(here.map { m.graph.nodes[$0].k } ?? "") }
            }
        }
    }

    private func tool(_ icon: String, _ name: String, _ id: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: icon).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                .frame(width: 44, height: 44)
                .background(Kit.paper.opacity(0.82), in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityIdentifier(id)
    }

    // MARK: colours

    /// A colour for each hue of the graph: a subject's own (as its sidebar row), a kind's, or faint; the dark set's always.
    private func colors(_ m: BrainGraphModel.Made) -> [Color] {
        var byName: [String: Workstream] = [:]
        for w in store.snapshot.workstreams.values { byName[w.name] = w }
        return m.hues.map { h in Color(uiColor: Theme.uiColor(BrainHue.pair(h, byName).dark)) }
    }

    // MARK: moving about

    private func sized(_ s: CGSize, _ m: BrainGraphModel.Made) {
        guard s.width > 50, s.height > 50, s != size else { return }
        size = s
        if !started {
            started = true
            if full, case .key(let k) = at, let i = m.index(of: at) {
                camera = .on(m.placed[i], s: 2.6)
                pickedKey = k
                moved = true
                return
            }
            stand(m, slow: false)
        } else if !moved { stand(m, slow: false) }
    }

    /// where the map stands by itself: on the page that is open with all that is around it, else everything
    private func stand(_ m: BrainGraphModel.Made, slow: Bool) {
        guard size.width > 50 else { return }
        moved = false
        pickedKey = nil
        var end: BrainLinks.Camera = fitted(m)
        if !full, let i = m.index(of: at) { end = BrainLinks.onto(m.place, i, width: Double(size.width), height: Double(size.height)) }
        if slow { fly(to: end) } else { flight?.cancel(); camera = end }
    }

    private func fitAll(_ m: BrainGraphModel.Made) {
        moved = false
        fly(to: fitted(m))
    }

    private func fitted(_ m: BrainGraphModel.Made) -> BrainLinks.Camera {
        BrainLinks.whole(m.place, m.graph, m.root, width: Double(size.width), height: Double(size.height), top: 64, foot: 34)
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
        fly(to: BrainLinks.onto(m.place, i, width: Double(size.width), height: Double(size.height), least: zoom))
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
            if let i, let pick, m.placed[i].hub { pick(m.graph.nodes[i].node); return }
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
                    fitAll(m)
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

/// The drawing, as the laptop's `paint`: each cluster's own light, one curve for what two clusters share, each thing's line to its home,
/// dots, hubs and names. The links themselves come once he has gone in, and for the thing he points at. It is drawn again only when
/// something it shows changed (`Equatable`), so a still map costs nothing while he types beside it.
private struct MapCanvas: View, Equatable {
    let made: BrainGraphModel.Made
    let camera: BrainLinks.Camera
    /// the thing pointed at or picked, and the one whose page is open with what belongs to it
    let shown: Int?
    let at: Int?
    let family: Set<Int>?
    let fresh: [Int]
    let off: Set<Int>
    let colors: [Color]
    /// how much of the foot and the top right corner lies under buttons: no name goes there
    let foot: CGFloat
    let corner: CGFloat

    /// from this zoom on he is inside: the links show in their type's colour
    static let inside = 1.7
    /// a path of thousands of crossing lines takes far longer to draw than the same lines in short ones
    private static let batch = 60

    nonisolated static func == (a: MapCanvas, b: MapCanvas) -> Bool {
        a.made.id == b.made.id && a.camera == b.camera && a.shown == b.shown && a.at == b.at && a.fresh == b.fresh && a.off == b.off
            && a.colors == b.colors && a.foot == b.foot && a.corner == b.corner
    }

    var body: some View {
        Canvas { ctx, size in
            var one = Drawing(map: self, ctx: ctx, size: size)
            one.draw()
        }
    }

    private struct Drawing {
        let map: MapCanvas
        let ctx: GraphicsContext
        let size: CGSize
        let points: [CGPoint]
        let lit: Set<Int>?
        let s: Double
        /// where a dot already is, in squares of 6 points: no name is written over one
        var dotted: [Bool]
        let across: Int, down: Int
        var taken: [CGRect] = []

        init(map: MapCanvas, ctx: GraphicsContext, size: CGSize) {
            self.map = map
            self.ctx = ctx
            self.size = size
            let w = Double(size.width), h = Double(size.height), camera = map.camera
            points = map.made.placed.map { p in
                let at = camera.toScreen(p, width: w, height: h)
                return CGPoint(x: at.x, y: at.y)
            }
            lit = map.shown.map { Set(map.made.graph.near($0)).union([$0]) }
            s = camera.s
            across = max(1, Int(w / 6) + 1)
            down = max(1, Int(h / 6) + 1)
            dotted = [Bool](repeating: false, count: across * down)
        }

        private var graph: BrainLinks.Graph { map.made.graph }
        private var inside: Bool { s >= MapCanvas.inside }

        mutating func draw() {
            tray()
            glows()
            if !inside { curves() }
            spokes()
            if inside || lit != nil { links() }
            dots()
            hubs()
            names()
        }

        // MARK: how much of a thing shows

        /// the one pointed at and what it links to, else what belongs to the open page
        private func strength(_ i: Int) -> Double {
            if let lit { return lit.contains(i) ? 1 : 0.16 }
            if let family = map.family { return family.contains(i) ? 1 : 0.3 }
            return 1
        }
        private func color(_ i: Int) -> Color { map.colors[map.made.hueOf[i]] }
        private func seen(_ p: CGPoint, _ edge: CGFloat) -> Bool {
            p.x > -edge && p.y > -edge && p.x < size.width + edge && p.y < size.height + edge
        }
        private func away(_ a: CGPoint, _ b: CGPoint) -> Bool {
            if a.x < 0 && b.x < 0 || a.y < 0 && b.y < 0 { return true }
            return a.x > size.width && b.x > size.width || a.y > size.height && b.y > size.height
        }
        private func disc(_ p: CGPoint, _ r: Double) -> CGRect { CGRect(x: Double(p.x) - r, y: Double(p.y) - r, width: r * 2, height: r * 2) }
        private func radius(_ i: Int) -> Double {
            let p = map.made.placed[i]
            return p.r * (p.hub ? min(1.6, max(0.8, s)) : min(2.2, max(1, s.squareRoot())))
        }
        private func glow(_ p: CGPoint, _ r: Double, _ c: Color, _ strong: Double) {
            let g = Gradient(colors: [c.opacity(strong), c.opacity(0)])
            ctx.fill(Path(ellipseIn: disc(p, r)), with: .radialGradient(g, center: p, startRadius: 0, endRadius: CGFloat(r)))
        }

        // MARK: under everything

        private func tray() {
            guard let t = map.made.tray else { return }
            let at = map.camera.toScreen(.init(x: t.x, y: t.y, r: 0, hue: ""), width: Double(size.width), height: Double(size.height))
            guard at.y < Double(size.height), at.y + t.h * s > 0 else { return }
            let quiet: Double = lit != nil || map.family != nil ? 0.4 : 1
            let box = CGRect(x: at.x, y: at.y, width: t.w * s, height: t.h * s)
            ctx.fill(Path(roundedRect: box, cornerRadius: 10), with: .color(Kit.rests.opacity(quiet)))
            let words = Text("Not linked yet · \(t.n)").font(.nx(size: 12)).foregroundStyle(Kit.muted.opacity(quiet))
            ctx.draw(words, at: CGPoint(x: at.x + 2, y: at.y - 6), anchor: .bottomLeading)
        }

        private func glows() {
            for i in map.made.clusters {
                let r: Double = map.made.reach[i] * s * 1.15
                if seen(points[i], CGFloat(r)) { glow(points[i], r, color(i), 0.18 * strength(i)) }
            }
        }

        private func curves() {
            for c in map.made.curves {
                let a = points[c.a], b = points[c.b]
                if away(a, b) { continue }
                let mine: Bool = map.at != nil && (c.a == map.at || c.b == map.at)
                let quiet: Bool = lit != nil || (map.family != nil && !mine)
                let bend: CGFloat = c.bendsUp ? 0.14 : -0.14
                let dx: CGFloat = b.x - a.x, dy: CGFloat = b.y - a.y
                var path = Path()
                path.move(to: a)
                path.addQuadCurve(to: b, control: CGPoint(x: (a.x + b.x) / 2 - dy * bend, y: (a.y + b.y) / 2 + dx * bend))
                let strong: Double = min(0.42, 0.14 + Double(c.n) * 0.02) * (quiet ? 0.35 : 1)
                ctx.stroke(path, with: .color(Kit.muted.opacity(strong)), lineWidth: 1)
            }
        }

        private func lines(_ list: [BrainGraphModel.Line], _ c: Color, _ width: CGFloat, where take: (BrainGraphModel.Line) -> Bool = { _ in true }) {
            var path = Path(), n = 0
            for l in list where take(l) {
                let a = points[l.a], b = points[l.b]
                if away(a, b) { continue }
                path.move(to: a)
                path.addLine(to: b)
                n += 1
                if n == MapCanvas.batch {
                    ctx.stroke(path, with: .color(c), lineWidth: width)
                    path = Path()
                    n = 0
                }
            }
            if n > 0 { ctx.stroke(path, with: .color(c), lineWidth: width) }
        }

        /// each thing's line to its home
        private func spokes() {
            if let part = map.made.part, map.off.contains(part) { return }
            for (hue, list) in map.made.spokes.enumerated() where !list.isEmpty {
                let c: Color = map.colors[hue]
                if lit == nil && map.family == nil {
                    lines(list, c.opacity(0.34), 0.6)
                } else {
                    lines(list, c.opacity(0.08), 0.6) { strength($0.a) < 1 }
                    lines(list, c.opacity(0.4), 0.6) { strength($0.a) == 1 }
                }
            }
        }

        private func links() {
            let types = graph.types.count
            var cold = [[BrainGraphModel.Line]](repeating: [], count: types), hot = cold
            for e in graph.edges where !map.off.contains(e.type) {
                if lit != nil && (e.from == map.shown || e.to == map.shown) {
                    hot[e.type].append(.init(a: e.from, b: e.to))
                } else if inside && e.type != map.made.part && (seen(points[e.from], 0) || seen(points[e.to], 0)) {
                    cold[e.type].append(.init(a: e.from, b: e.to))
                }
            }
            let rest: Double = lit != nil ? 0.05 : map.family != nil ? 0.14 : 0.24
            for k in 0..<types {
                let c: Color = LinkLook.typeColor(graph.types[k])
                lines(cold[k], c.opacity(rest), 0.7)
                lines(hot[k], c.opacity(0.9), 1.5)
            }
        }

        // MARK: dots

        private mutating func mark(_ p: CGPoint, _ r: Double) {
            let x = Double(p.x), y = Double(p.y)
            let x0 = max(0, Int((x - r) / 6)), x1 = min(across - 1, Int((x + r) / 6))
            let y0 = max(0, Int((y - r) / 6)), y1 = min(down - 1, Int((y + r) / 6))
            guard x0 <= x1, y0 <= y1 else { return }
            for b in y0...y1 { for a in x0...x1 { dotted[b * across + a] = true } }
        }

        /// the small dots, a path for each colour and strength (the more linked, the stronger)
        private mutating func dots() {
            let steps = 5
            var paths = [Path](repeating: Path(), count: map.colors.count * steps)
            for (i, p) in map.made.placed.enumerated() where !p.hub && seen(points[i], 30) {
                let r = radius(i)
                // (the last step is what is dimmed)
                let step: Int = strength(i) < 1 ? steps - 1 : min(steps - 2, graph.nodes[i].d / 3)
                paths[map.made.hueOf[i] * steps + step].addEllipse(in: disc(points[i], r))
                mark(points[i], r)
            }
            let dim: Double = lit != nil ? 0.12 : 0.22
            for (k, path) in paths.enumerated() where !path.isEmpty {
                let step: Int = k % steps
                ctx.fill(path, with: .color(map.colors[k / steps].opacity(step == steps - 1 ? dim : 0.62 + 0.11 * Double(step))))
            }
            // what he kept lately stands out: a lit point with a pale heart
            for i in map.fresh where seen(points[i], 11) && strength(i) == 1 {
                glow(points[i], 11, color(i), 0.6)
                ctx.fill(Path(ellipseIn: disc(points[i], radius(i) + 1.6)), with: .color(color(i)))
                ctx.fill(Path(ellipseIn: disc(points[i], 1.5)), with: .color(.white))
            }
            if let i = map.shown, !map.made.placed[i].hub { ring(i) }
        }

        private mutating func hubs() {
            for i in map.made.hubs where seen(points[i], 30) {
                let r = radius(i), strong = strength(i)
                ctx.fill(Path(ellipseIn: disc(points[i], r)), with: .color(color(i).opacity(strong)))
                mark(points[i], r)
                if i == map.shown { ring(i) }
            }
        }

        private func ring(_ i: Int) {
            ctx.stroke(Path(ellipseIn: disc(points[i], radius(i) + 3)), with: .color(Kit.ink), lineWidth: 1.5)
        }

        // MARK: names come in as he goes in: clusters always, then units and exams, then everything; none over another or over dots

        private mutating func names() {
            if let i = map.at { name(i, strong: true) }
            if let i = map.shown, i != map.at { name(i, strong: true) }
            for i in graph.ranked where graph.nodes[i].kind == "subject" && i != map.shown && i != map.at { name(i, strong: true) }
            for i in graph.ranked where i != map.shown && i != map.at {
                if taken.count >= 90 { break }
                let n = graph.nodes[i]
                if n.kind == "subject" { continue }
                if let lit {
                    if lit.contains(i) && (n.hub || s > 2.2) { name(i, strong: false) }
                } else if map.made.root[i] == i || standsAlone(i, n) { name(i, strong: false) }
            }
        }

        private func standsAlone(_ i: Int, _ n: BrainLinks.GNode) -> Bool {
            guard n.hub && n.d > 0 else { return s >= 4 }
            return s >= 1.5 || (map.family?.contains(i) == true && map.made.reach[i] * s > 30)
        }

        private func free(_ r: CGRect, overDots: Bool) -> Bool {
            if r.minX < 2 || r.maxX > size.width - 2 || r.minY < 2 || r.maxY > size.height - map.foot { return false }
            if r.minY < 58 && r.maxX > size.width - map.corner { return false }
            if taken.contains(where: { $0.intersects(r) }) { return false }
            return overDots || !onDots(r)
        }

        private func onDots(_ r: CGRect) -> Bool {
            let x0 = max(0, Int(r.minX / 6)), x1 = min(across - 1, Int(r.maxX / 6))
            let y0 = max(0, Int(r.minY / 6)), y1 = min(down - 1, Int(r.maxY / 6))
            guard x0 <= x1, y0 <= y1 else { return false }
            for b in y0...y1 { for a in x0...x1 where dotted[b * across + a] { return true } }
            return false
        }

        private mutating func name(_ i: Int, strong: Bool) {
            let n = graph.nodes[i], p = points[i], own: Bool = map.made.root[i] == i
            guard p.x >= 0, p.y >= 0, p.x <= size.width, p.y <= size.height else { return }
            let quiet: Double = lit?.contains(i) == false ? 0.25 : map.family?.contains(i) == false ? 0.55 : 1
            let font: Font = strong ? .nx(size: 14, .semibold) : .nx(size: 12.5)
            let ink: Color = (strong ? Kit.ink : Kit.muted).opacity(quiet)
            let text = ctx.resolve(Text(BrainLinks.short(n.t, 34)).font(font).foregroundStyle(ink))
            let w: CGFloat = text.measure(in: CGSize(width: 400, height: 40)).width
            let r: CGFloat = CGFloat(radius(i)) + 6
            let far: CGFloat = n.hub ? CGFloat(map.made.reach[i] * s) + 12 : r + 14
            // a cluster's name stands under it, as near as there is room; a thing's beside its dot
            let below: CGFloat = p.y + min(far, size.height - map.foot - 12 - p.y)
            let under: [CGPoint] = [CGPoint(x: p.x - w / 2, y: below), CGPoint(x: p.x - w / 2, y: p.y - far), CGPoint(x: p.x + far, y: p.y), CGPoint(x: p.x - far - w, y: p.y)]
            let beside: [CGPoint] = [CGPoint(x: p.x + r, y: p.y), CGPoint(x: p.x - r - w, y: p.y), CGPoint(x: p.x - w / 2, y: p.y - r - 8), CGPoint(x: p.x - w / 2, y: p.y + r + 8)]
            // (gone in, a cluster is bigger than the window: its name goes to its middle)
            let stands: Bool = far < 260 && (own || (n.hub && !inside))
            let spots: [CGPoint] = stands ? under + beside : n.hub ? beside + under : beside
            func box(_ at: CGPoint) -> CGRect { CGRect(x: at.x - 2, y: at.y - 9, width: w + 4, height: 18) }
            var spot: CGPoint? = spots.first { free(box($0), overDots: false) }
            if spot == nil && (strong || own || stands) { spot = spots.first { free(box($0), overDots: true) } }
            if spot == nil && (i == map.shown || i == map.at) { spot = spots.first }
            guard let spot else { return }
            let place = box(spot)
            taken.append(place.insetBy(dx: -2, dy: 0))
            // over dots and lines a little of the map's own dark behind it keeps it readable
            if onDots(place) { ctx.fill(Path(roundedRect: place, cornerRadius: 5), with: .color(BrainNight.deep.opacity(0.6))) }
            ctx.draw(text, at: spot, anchor: .leading)
        }
    }
}

/// What lies behind the map: the same night in light mode too, as on the laptop (brain.css `.brside.map`).
struct BrainNight: View {
    static let deep = Color(uiColor: Theme.uiColor("#0c1220"))
    private static let mid = Color(uiColor: Theme.uiColor("#101a2e")), light = Color(uiColor: Theme.uiColor("#12294a"))

    var body: some View {
        GeometryReader { g in
            RadialGradient(stops: [.init(color: Self.light, location: 0), .init(color: Self.mid, location: 0.46), .init(color: Self.deep, location: 1)],
                           center: UnitPoint(x: 0.62, y: 0.34), startRadius: 0, endRadius: max(g.size.width * 0.9, g.size.height * 0.7))
        }
        .ignoresSafeArea(edges: .bottom)
        .accessibilityHidden(true)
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
    /// the page's left edge is the way back (not in the half, whose left edge is the middle of the screen)
    let backEdge: Bool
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
        context.coordinator.backEdge = backEdge
        if v.accessibilityValue != value { v.accessibilityValue = value }
    }

    @MainActor
    final class Hand: NSObject, UIGestureRecognizerDelegate {
        var act: (Act) -> Void = { _ in }
        var backEdge = true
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
            guard backEdge, g === dragging, g.numberOfTouches > 0 else { return true }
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

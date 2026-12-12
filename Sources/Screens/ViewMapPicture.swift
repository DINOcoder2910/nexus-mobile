import SwiftUI

/// How Nexus works › View map › Picture (Dec 11 2026, his "a more visual view of it please, in addition to this"; the laptop's
/// nexus desktop/src/screens/ViewMapPicture.tsx): the same map drawn as a tree. The sidebar (or the tab bar) on the left, each
/// press one column to the right, a line from each screen to the screens it opens; a box's colour is how deep it is (one press
/// in the accent, three or more orange), a gear marks Settings. Tap a box: its way in lights up from the left, and dashed lines
/// go to where its buttons lead. The list (ViewMapView) stays as it was.
struct PicNode: Identifiable {
    let key: String
    let label: String
    let depth: Int
    let parent: String?
    var screens: [ViewMapView.MapScreen]
    var kids: [String]
    var x: CGFloat
    var y: CGFloat
    var id: String { key }
}

/// the tree: one box per step of a screen's way in (a step no screen sits at, such as "More", is a plain label), its column the
/// presses to it, the boxes stacked in the order the map lists them, each parent level with its first child
struct PicLayout {
    static let boxW: CGFloat = 168
    static let boxH: CGFloat = 26
    static let col: CGFloat = 206
    static let row: CGFloat = 32
    static let rootGap: CGFloat = 18
    static let pad: CGFloat = 10

    var nodes: [String: PicNode] = [:]
    var order: [String] = []
    var keyOf: [String: String] = [:]
    var loose: [ViewMapView.MapScreen] = []
    var width: CGFloat = 0
    var height: CGFloat = 0

    init(_ list: [ViewMapView.MapScreen]) {
        for s in list {
            if s.how.isEmpty { loose.append(s); continue }
            let key: String = ensure(s.how)
            nodes[key]?.screens.append(s)
            keyOf[s.id] = key
        }
        var y: CGFloat = 0
        var deepest: Int = 0
        for key in order where nodes[key]?.parent == nil {
            place(key, &y, &deepest)
            y += Self.rootGap
        }
        width = Self.pad * 2 + CGFloat(deepest) * Self.col + Self.boxW
        height = max(y, Self.row) + Self.pad
    }

    private mutating func ensure(_ how: [String]) -> String {
        let key: String = how.joined(separator: " › ")
        if nodes[key] != nil { return key }
        var parent: String? = nil
        if how.count > 1 { parent = ensure(Array(how.dropLast())) }
        let label: String = how.last ?? key
        nodes[key] = PicNode(key: key, label: label, depth: how.count - 1, parent: parent, screens: [], kids: [], x: 0, y: 0)
        order.append(key)
        if let p = parent { nodes[p]?.kids.append(key) }
        return key
    }

    private mutating func place(_ key: String, _ y: inout CGFloat, _ deepest: inout Int) {
        guard let n = nodes[key] else { return }
        deepest = max(deepest, n.depth)
        let x: CGFloat = Self.pad + CGFloat(n.depth) * Self.col
        nodes[key]?.x = x
        if n.kids.isEmpty {
            nodes[key]?.y = y
            y += Self.row
            return
        }
        for k in n.kids { place(k, &y, &deepest) }
        let firstKey: String = n.kids[0]
        // read first, then write: one statement reading and writing `nodes` is an overlapping access (train 12 run 7)
        let firstY: CGFloat = nodes[firstKey]?.y ?? y
        nodes[key]?.y = firstY
    }

    /// the boxes of a screen's way in, from the left
    func wayIn(_ key: String) -> [String] {
        var out: [String] = []
        var k: String? = key
        while let at = k {
            out.insert(at, at: 0)
            k = nodes[at]?.parent
        }
        return out
    }
}

struct ViewMapPicture: View {
    let list: [ViewMapView.MapScreen]
    let device: String
    let match: (ViewMapView.MapScreen) -> Bool
    let toList: (String) -> Void

    @State private var lit: String?
    @State private var zoom: CGFloat = 1

    private var lay: PicLayout { PicLayout(list) }

    var body: some View {
        let layout: PicLayout = lay
        VStack(alignment: .leading, spacing: 8) {
            keyRow
            if let id = lit, let s = list.first(where: { $0.id == id }) { card(s, layout) }
            ScrollViewReader { proxy in
                ScrollView([.horizontal, .vertical]) {
                    canvas(layout)
                        .frame(width: layout.width * zoom, height: layout.height * zoom, alignment: .topLeading)
                }
                .accessibilityIdentifier("vm-pic-scroll")
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.07)))
                .onChange(of: lit) { _, id in
                    guard let id = id, let key = layout.keyOf[id] else { return }
                    withAnimation { proxy.scrollTo(key, anchor: .center) }
                }
            }
            if !layout.loose.isEmpty { looseRow(layout) }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private var keyRow: some View {
        HStack(spacing: 12) {
            swatch(Color.accentColor.opacity(0.16), "1 press")
            swatch(Color.secondary.opacity(0.12), "2")
            swatch(Color.orange.opacity(0.2), "3 or more")
            Label("Settings", systemImage: "gearshape").font(.nx(.caption)).foregroundStyle(.secondary)
            Text("- - a button that leads there").font(.nx(.caption)).foregroundStyle(Color.accentColor)
            Spacer(minLength: 4)
            Button { zoom = max(0.5, zoom - 0.1) } label: { Image(systemName: "minus.magnifyingglass") }
                .accessibilityIdentifier("vm-pic-out")
            Button { zoom = min(1.4, zoom + 0.1) } label: { Image(systemName: "plus.magnifyingglass") }
                .accessibilityIdentifier("vm-pic-in")
        }
        .buttonStyle(.borderless)
    }

    private func swatch(_ fill: Color, _ words: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3).fill(fill).frame(width: 14, height: 10)
            Text(words).font(.nx(.caption)).foregroundStyle(.secondary)
        }
    }

    private func leads(_ s: ViewMapView.MapScreen, _ layout: PicLayout) -> [(label: String, key: String)] {
        var out: [(label: String, key: String)] = []
        let own: String? = layout.keyOf[s.id]
        for l in s.links {
            guard let key = layout.keyOf[l.to], key != own else { continue }
            if out.contains(where: { $0.key == key }) && l.label.isEmpty { continue }
            out.append((label: l.label, key: key))
        }
        return out
    }

    private func pressWords(_ n: Int?) -> String {
        guard let n = n else { return "no button" }
        return n == 1 ? "1 press" : "\(n) presses"
    }

    @ViewBuilder private func card(_ s: ViewMapView.MapScreen, _ layout: PicLayout) -> some View {
        let ways: [(label: String, key: String)] = leads(s, layout)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(s.label).font(.nx(.body, .semibold))
                Spacer(minLength: 4)
                Button("In the list") { toList(s.id) }.accessibilityIdentifier("vm-pic-tolist")
                Button { lit = nil } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
            }
            Text("\(s.how.joined(separator: " › ")) · \(pressWords(s.presses))").font(.nx(.caption)).foregroundStyle(.secondary)
            if !ways.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text("Its buttons lead to").font(.nx(.caption, .semibold))
                        ForEach(Array(ways.enumerated()), id: \.offset) { _, w in
                            Button { lit = layout.nodes[w.key]?.screens.first?.id } label: {
                                Text(w.label.isEmpty ? (layout.nodes[w.key]?.label ?? "") : "\(w.label) › \(layout.nodes[w.key]?.label ?? "")")
                                    .font(.nx(.caption))
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Capsule().fill(Color.secondary.opacity(0.12)))
                            }
                            .accessibilityIdentifier("vm-pic-lead")
                        }
                    }
                }
            }
        }
        .buttonStyle(.borderless)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
        .accessibilityElement(children: .contain)
    }

    private func hit(_ n: PicNode, _ layout: PicLayout) -> Bool {
        if n.screens.isEmpty {
            for k in n.kids { if let c = layout.nodes[k], hit(c, layout) { return true } }
            return false
        }
        return n.screens.contains(where: match)
    }

    private func fill(_ n: PicNode, on: Bool) -> Color {
        if on { return Color.accentColor }
        guard let s = n.screens.first else { return Color.clear }
        let p: Int = s.presses ?? n.depth
        if p >= 3 { return Color.orange.opacity(0.2) }
        if p <= 1 { return Color.accentColor.opacity(0.16) }
        return Color(.systemBackground)
    }

    private func curve(_ a: PicNode, _ b: PicNode) -> Path {
        let x1: CGFloat = a.x + PicLayout.boxW
        let y1: CGFloat = a.y + PicLayout.boxH / 2
        let x2: CGFloat = b.x
        let y2: CGFloat = b.y + PicLayout.boxH / 2
        let m: CGFloat = (x1 + x2) / 2
        var p = Path()
        p.move(to: CGPoint(x: x1, y: y1))
        p.addCurve(to: CGPoint(x: x2, y: y2), control1: CGPoint(x: m, y: y1), control2: CGPoint(x: m, y: y2))
        return p
    }

    /// a button's line: out of the box's right side, into the target's left (or its right when the target is further left)
    private func leap(_ a: PicNode, _ b: PicNode) -> Path {
        let x1: CGFloat = a.x + PicLayout.boxW
        let y1: CGFloat = a.y + PicLayout.boxH / 2
        let back: Bool = b.x <= a.x
        let x2: CGFloat = back ? b.x + PicLayout.boxW : b.x
        let y2: CGFloat = b.y + PicLayout.boxH / 2
        let bend: CGFloat = back ? max(60, (a.x - b.x) / 3 + 60) : (x2 - x1) / 2
        let c2x: CGFloat = back ? x2 + bend : x2 - bend
        var p = Path()
        p.move(to: CGPoint(x: x1, y: y1))
        p.addCurve(to: CGPoint(x: x2, y: y2), control1: CGPoint(x: x1 + bend, y: y1), control2: CGPoint(x: c2x, y: y2))
        return p
    }

    @ViewBuilder private func canvas(_ layout: PicLayout) -> some View {
        let litKey: String? = lit.flatMap { layout.keyOf[$0] }
        let lane: Set<String> = Set(litKey.map { layout.wayIn($0) } ?? [])
        let picked: ViewMapView.MapScreen? = lit.flatMap { id in list.first(where: { $0.id == id }) }
        let ways: [(label: String, key: String)] = picked.map { leads($0, layout) } ?? []
        let led: Set<String> = Set(ways.map { $0.key })
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                for key in layout.order {
                    guard let n = layout.nodes[key], let pk = n.parent, let p = layout.nodes[pk] else { continue }
                    let on: Bool = lane.contains(key) && lane.contains(pk)
                    let dim: Bool = !hit(n, layout)
                    let tone: Color = on ? Color.accentColor : Color.secondary.opacity(dim ? 0.12 : 0.35)
                    ctx.stroke(curve(p, n), with: .color(tone), lineWidth: on ? 2.2 : 1.1)
                }
                if let k = litKey, let a = layout.nodes[k] {
                    for w in ways {
                        guard let b = layout.nodes[w.key] else { continue }
                        ctx.stroke(leap(a, b), with: .color(Color.accentColor.opacity(0.85)), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    }
                }
            }
            .frame(width: layout.width, height: layout.height)
            ForEach(layout.order, id: \.self) { key in
                if let n = layout.nodes[key] { box(n, layout, on: key == litKey, lane: lane.contains(key), led: led.contains(key)) }
            }
        }
        .frame(width: layout.width, height: layout.height, alignment: .topLeading)
        .scaleEffect(zoom, anchor: .topLeading)
    }

    @ViewBuilder private func box(_ n: PicNode, _ layout: PicLayout, on: Bool, lane: Bool, led: Bool) -> some View {
        let s: ViewMapView.MapScreen? = n.screens.first
        let dim: Bool = !hit(n, layout)
        let ring: Color = (lane || led) ? Color.accentColor : Color.secondary.opacity(s == nil ? 0 : 0.3)
        let ink: Color = on ? Color.white : (s == nil ? Color.secondary : Color.primary)
        let weight: Font.Weight = s == nil ? .semibold : .regular
        let ringWidth: CGFloat = (lane || led) ? 1.5 : 1
        Button { if let s = s { lit = (lit == s.id) ? nil : s.id } } label: {
            HStack(spacing: 4) {
                if s?.group == "Settings" { Image(systemName: "gearshape").font(.caption2) }
                Text(n.label).font(.nx(.caption, weight)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                if n.screens.count > 1 { Text("\(n.screens.count)").font(.nx(.caption2)).foregroundStyle(.tertiary) }
            }
            .padding(.horizontal, 8)
            .frame(width: PicLayout.boxW, height: PicLayout.boxH)
            .foregroundStyle(ink)
            .background(RoundedRectangle(cornerRadius: 7).fill(fill(n, on: on)))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(ring, lineWidth: ringWidth))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(s == nil)
        .opacity(dim ? 0.3 : 1)
        .alignmentGuide(.leading) { _ in -n.x }
        .alignmentGuide(.top) { _ in -n.y }
        .id(n.key)
        .accessibilityIdentifier("vm-box-\(s?.id ?? n.key)")
    }

    private func looseRow(_ layout: PicLayout) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("No button to it: \(device == "laptop" ? "Ctrl K" : "Go anywhere") or a link inside a page only").font(.nx(.caption, .semibold)).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(layout.loose) { s in
                        Button(s.label) { toList(s.id) }
                            .font(.nx(.caption))
                            .opacity(match(s) ? 1 : 0.35)
                    }
                }
            }
        }
        .buttonStyle(.borderless)
    }
}

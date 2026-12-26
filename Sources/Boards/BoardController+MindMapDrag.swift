import UIKit
import NexusCore

/// A branch in the hand: a copy of it follows the finger, and a line shows where it would go.
@MainActor
final class MindMapDrag {
    let item: String
    let node: String
    /// the branch's nodes (empty: the root, which takes the whole map with it)
    let ids: Set<String>
    let start: BoardItem
    let grab: CGPoint
    let before: ([BoardItem], [String: String])
    var ghost: UIView?
    let mark = UIView()
    var drop: (item: String, to: MindMap.Drop)?
    let tick = UISelectionFeedbackGenerator()

    init(_ it: BoardItem, node: String, ids: Set<String>, grab: CGPoint, before: ([BoardItem], [String: String])) {
        item = it.id
        start = it
        self.node = node
        self.ids = ids
        self.grab = grab
        self.before = before
        mark.backgroundColor = Kit.ui.accent
        mark.isHidden = true
        mark.accessibilityIdentifier = "map-landing"
    }
}

extension BoardController {
    /// A finger that starts on a node of the selected map drags it; one that would draw, or lies beside the nodes, never does.
    func mapPanShouldBegin(at start: CGPoint) -> Bool {
        guard !readOnly, !palmQuiet, let it = selectedMap else { return false }
        if canvas.drawingGestureRecognizer.isEnabled, canvas.drawingPolicy == .anyInput { return false }
        return mapSpot(it, at: start, reach: 10) != nil
    }

    func mapPanned(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began:
            let z: CGFloat = canvas.zoomScale, t: CGPoint = g.translation(in: canvas), now: CGPoint = boardPoint(g)
            beginMapDrag(at: CGPoint(x: now.x - t.x / z, y: now.y - t.y / z))
            moveMapDrag(to: now)
        case .changed: moveMapDrag(to: boardPoint(g))
        case .ended: endMapDrag(at: boardPoint(g), keep: true)
        default: endMapDrag(at: boardPoint(g), keep: false)
        }
    }

    private func beginMapDrag(at p: CGPoint) {
        endMapTyping()
        guard let it = selectedMap, let root = MindMap.root(it), let hit = mapSpot(it, at: p, reach: 10), let v = mapView(it.id) else { return }
        let node: String = hit.spot.id
        let ids: Set<String> = node == root.id ? [] : MindMap.find(root, node).map { MindMap.ids($0.node) } ?? []
        pick(node, in: it.id)
        let d = MindMapDrag(it, node: node, ids: ids, grab: p, before: (content.items, content.texts))
        maps.drag = d
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if !ids.isEmpty {
            let ghost: UIView = v.ghost(ids, from: node)
            d.ghost = ghost
            overWorld.addSubview(d.mark)
            overWorld.addSubview(ghost)
            d.tick.prepare()
            refreshMap(it.id)
        } else {
            beginLineUp([it.id], from: box(of: it))
        }
        placeMapTools()
    }

    private func moveMapDrag(to p: CGPoint) {
        guard let d = maps.drag else { return }
        let dx: CGFloat = p.x - d.grab.x, dy: CGFloat = p.y - d.grab.y
        guard let ghost = d.ghost else {
            // the root: the whole map goes with it
            guard let i = content.items.firstIndex(where: { $0.id == d.item }) else { return }
            let to = linedUp(Double(dx), Double(dy))
            content.items[i] = d.start.with("x", .number(d.start.x + to.dx)).with("y", .number(d.start.y + to.dy))
            mapView(d.item)?.frame.origin = CGPoint(x: CGFloat(content.items[i].x) + offset.x, y: CGFloat(content.items[i].y) + offset.y)
            paintLinks()
            arrowsMoved([d.item])
            farTitlesMoved([d.item])
            return
        }
        ghost.transform = CGAffineTransform(translationX: dx, y: dy)
        var best: (item: String, to: MindMap.Drop)?
        let reach: Double = max(64, Double(44 / max(canvas.zoomScale, 0.1)))
        for it in content.items where MindMap.isMap(it) {
            guard let laid = mapView(it.id)?.laid,
                  let to = MindMap.dropAt(laid, x: Double(p.x) - it.x, y: Double(p.y) - it.y, skip: it.id == d.item ? d.ids : [], reach: reach)
            else { continue }
            if to.far < (best?.to.far ?? .infinity) { best = (it.id, to) }
        }
        let was = d.drop
        d.drop = best
        if was?.item != best?.item || was?.to.parent != best?.to.parent || was?.to.before != best?.to.before {
            if best != nil { d.tick.selectionChanged() }
            refreshMap(was?.item)
            refreshMap(best?.item)
        }
        guard let to = best?.to, let it = mapItem(best?.item) else { d.mark.isHidden = true; return }
        d.mark.isHidden = false
        // (never thinner on screen than 4 points)
        let thick: CGFloat = max(4, 4 / max(canvas.zoomScale, 0.1))
        let wide: Bool = to.w > to.h
        d.mark.bounds.size = wide ? CGSize(width: CGFloat(to.w), height: thick) : CGSize(width: thick, height: CGFloat(to.h))
        d.mark.layer.cornerRadius = thick / 2
        d.mark.center = CGPoint(x: CGFloat(it.x + to.x + to.w / 2) + offset.x, y: CGFloat(it.y + to.y + to.h / 2) + offset.y)
    }

    /// Let go (`keep`), or called off.
    func endMapDrag(at p: CGPoint, keep: Bool) {
        guard let d = maps.drag else { return }
        maps.drag = nil
        d.ghost?.removeFromSuperview()
        d.mark.removeFromSuperview()
        defer { endLineUp() }
        guard let i = content.items.firstIndex(where: { $0.id == d.item }) else { placeMapTools(); return }
        let it: BoardItem = content.items[i]
        if d.ghost == nil {
            let to: BoardItem = keep ? it.with("x", .number(BoardCards.landed(it.x, linedUp: lineUp.restsX))).with("y", .number(BoardCards.landed(it.y, linedUp: lineUp.restsY))) : d.start
            content.items[i] = to
            if to.x != d.start.x || to.y != d.start.y { landMaps("Move", d.before) } else { rebuildItems() }
            return
        }
        guard keep, let root = MindMap.root(it), let branch = MindMap.find(root, d.node)?.node else { refreshMaps(); return }
        guard let drop = d.drop else {
            // out on the board: a map of its own, where it was let go
            if let s = mapView(it.id)?.laid.spot(d.node) {
                pullOut(at: CGPoint(x: it.x + s.x + Double(p.x - d.grab.x), y: it.y + s.y + Double(p.y - d.grab.y)))
            }
            return
        }
        if drop.item == it.id {
            if let r = MindMap.move(root, d.node, under: drop.to.parent, before: drop.to.before) { saveMap(it, r, "Move") }
            pick(d.node, in: it.id)
            refreshMaps()
            return
        }
        guard let other = mapItem(drop.item), let there = MindMap.root(other) else { refreshMaps(); return }
        let joined: MapNode = MindMap.renamed(branch, taken: MindMap.ids(there), fresh: freshNode)
        let size: MindMap.Size = mapSize(it)
        let after: BoardItem = MindMap.saved(other, root: MindMap.insert(there, joined, under: drop.to.parent, before: drop.to.before), size: size)
        let rest: BoardItem = MindMap.saved(it, root: MindMap.remove(root, d.node), size: size)
        editMaps("Move") { c in
            for (n, x) in c.items.enumerated() {
                if x.id == it.id { c.items[n] = rest } else if x.id == other.id { c.items[n] = after }
            }
        }
        pick(joined.id, in: other.id)
    }
    private func refreshMaps() {
        for it in content.items where MindMap.isMap(it) { drawMap(it) }
        placeMapTools()
    }
}

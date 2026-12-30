import UIKit
import NexusCore

/// What a board knows of its mind maps: the node picked in the selected one, the one typed in, the branch in the hand.
@MainActor
final class MindMapsOnBoard {
    /// the node picked in the selected map (nil: all of it)
    var picked: String?
    var typing: MindMapTyping?
    var drag: MindMapDrag?
    /// a Brain card's title by its id, once it is read
    var titles: [String: String] = [:]
    var asked = Set<String>()
    /// what the maps were last told is picked
    var followed = ""
    var last: (node: String, at: CFTimeInterval)?
    let tools = MindMapTools()
    var spoken: [String: MindMapSpoken] = [:]
}

/// Mind maps on the board (nexus desktop/src/board/mapview.ts; the rules: NexusCore's MindMap). Tap a node to pick it, twice to type in
/// it, drag it to another place, drag the root to move the map. Every change is one step of Undo and writes the map's `box` with it.
/// Typing: BoardController+MindMapTyping.swift; dragging: +MindMapDrag.swift; the buttons, keys and VoiceOver: MindMapTools.swift.
extension BoardController {
    func mapItem(_ id: String?) -> BoardItem? {
        guard let id, let it = content.items.first(where: { $0.id == id }), MindMap.isMap(it) else { return nil }
        return it
    }
    func mapView(_ id: String) -> MindMapView? { itemViews[id] as? MindMapView }
    var selectedMap: BoardItem? { mapItem(selected) }

    /// The selected map with its picked node, or its root.
    var pickedNode: (it: BoardItem, root: MapNode, node: MapNode)? {
        guard let it = selectedMap, let root = MindMap.root(it) else { return nil }
        return (it, root, maps.picked.flatMap { MindMap.find(root, $0)?.node } ?? root)
    }

    // MARK: drawing

    /// The tree as it is on screen: with the node being made in it.
    private func mapShown(_ it: BoardItem) -> MindMapView.Shown {
        var root: MapNode = MindMap.root(it) ?? MapNode(id: "root", text: "")
        var s = MindMapView.Shown(root: root, way: MindMap.way(it), dark: paperView.dark)
        if let t = maps.typing, t.item == it.id {
            if let a = t.add {
                root = MindMap.settled(root, MindMap.insert(root, MapNode(id: t.node, text: ""), under: a.parent, before: a.before))
                s.root = root
            }
            s.typing = t.node
            s.typed = t.text
        }
        if selected == it.id { s.picked = maps.typing?.node ?? maps.picked ?? root.id }
        if let d = maps.drag {
            if d.item == it.id { s.held = d.ids }
            if d.drop?.item == it.id { s.landing = d.drop?.to.parent }
        }
        MindMap.walk(s.root) { n, _ in if let c = n.card, let t = maps.titles[c] { s.titles[c] = t } }
        return s
    }

    func drawMap(_ it: BoardItem) {
        let v: MindMapView = mapView(it.id) ?? MindMapView(frame: .zero)
        if v.superview == nil { textLayer.addSubview(v); itemViews[it.id] = v }
        v.setRenderScale(canvas.zoomScale)
        let new: Bool = v.show(mapShown(it))
        v.frame = CGRect(x: CGFloat(it.x) + offset.x, y: CGFloat(it.y) + offset.y, width: 1, height: 1)
        if new { askForTitles(it) }
    }

    /// Only what is picked, typed or held changed.
    func refreshMap(_ id: String?) { if let it = mapItem(id) { drawMap(it) } }

    /// All of a map as it is drawn here; nil before it is.
    func mapBox(_ it: BoardItem) -> CGRect? {
        guard let v = mapView(it.id), v.shown != nil else { return nil }
        let b: MindMap.Box = v.laid.box
        return CGRect(x: it.x + b.left, y: it.y + b.top, width: b.right - b.left, height: b.bottom - b.top)
    }

    func sharpenMaps() { for v in itemViews.values { (v as? MindMapView)?.setRenderScale(canvas.zoomScale) } }

    /// A formula's picture came in: nodes are measured and drawn again.
    func mapsMathDrawn() {
        MindMapLook.forgetSizes()
        for v in itemViews.values { if let m = v as? MindMapView, let s = m.shown { m.show(s, again: true) } }
    }

    /// The maps in their light look, with nothing picked, while the board is drawn into a picture.
    func mapsForPicture(_ draw: () -> Void) {
        let all: [BoardItem] = content.items.filter(MindMap.isMap)
        for it in all {
            guard let v = mapView(it.id), var s = v.shown else { continue }
            s.dark = false
            s.picked = nil
            v.show(s)
            v.settle()
        }
        draw()
        for it in all { drawMap(it) }
    }

    /// The titles of the Brain cards in a map's nodes, asked for once.
    private func askForTitles(_ it: BoardItem) {
        guard let root = MindMap.root(it) else { return }
        var ids: [String] = []
        MindMap.walk(root) { n, _ in if let c = n.card, !maps.asked.contains(c) { ids.append(c) } }
        guard !ids.isEmpty else { return }
        maps.asked.formUnion(ids)
        let asks: [BoardItem] = ids.map { BoardItem(id: $0, type: BoardCards.type, x: 0, y: 0, fields: [("card", .string($0))]) }
        let board = path, folder = self.root
        Task { [weak self] in
            let notes: [CardNote] = await Task.detached(priority: .utility) {
                (try? SharedBackend.shared.cardNotes(asks, board: board, folder: folder)) ?? []
            }.value
            guard let self, notes.count == ids.count else { return }
            for (id, n) in zip(ids, notes) where !n.missing && !n.title.isEmpty { self.maps.titles[id] = n.title }
            self.rebuildItems()
        }
    }

    // MARK: touching

    /// The node under a board point, its fold's count with it (a finger is wider than a line of words).
    func mapSpot(_ it: BoardItem, at p: CGPoint, reach: CGFloat = 6) -> (spot: MindMap.Spot, onFold: Bool)? {
        guard let v = mapView(it.id) else { return nil }
        let x = Double(p.x) - it.x, y = Double(p.y) - it.y
        let near = Double(reach / max(canvas.zoomScale, 0.1))
        var best: (spot: MindMap.Spot, far: Double)?
        for s in v.laid.spots {
            let right: Double = s.x + s.w + (s.hides > 0 ? MindMap.dot : 0)
            let far: Double = hypot(max(s.x - x, 0, x - right), max(s.y - y, 0, y - s.y - s.h))
            if far <= near, far < (best?.far ?? .infinity) { best = (s, far) }
        }
        return best.map { ($0.spot, $0.spot.hides > 0 && x > $0.spot.x + $0.spot.w) }
    }

    func pick(_ node: String, in item: String) {
        maps.picked = node
        if selected == item { showSelection() } else { selected = item; maps.picked = node }
        refreshMap(item)
        placeMapTools()
        showNode(item, node)
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }

    func tapMap(_ it: BoardItem, at p: CGPoint) {
        guard let hit = mapSpot(it, at: p) else { selected = it.id; return }
        let node: String = hit.spot.id, now = CACurrentMediaTime()
        let twice: Bool = maps.last.map { $0.node == node && now - $0.at < 0.45 } == true
        maps.last = twice ? nil : (node, now)
        pick(node, in: it.id)
        if hit.onFold { foldNode(); return }
        if twice || BoardTools.shared.tool == .text { typeInMap() }
    }

    /// The selection changed: what was picked in another map isn't any more.
    func mapsFollowSelection() {
        if let t = maps.typing, t.item != selected, !t.ending { endMapTyping() }
        if let it = selectedMap {
            if let n = maps.picked, let r = MindMap.root(it), MindMap.find(r, n) == nil, maps.typing == nil { maps.picked = nil }
        } else {
            maps.picked = nil
        }
        // (asked on every step of a zoom: only a change of what is picked draws anything)
        let now: String = selectedMap.map { $0.id + " " + (maps.typing?.node ?? maps.picked ?? "") } ?? ""
        if now != maps.followed {
            let was: String? = maps.followed.split(separator: " ").first.map(String.init)
            maps.followed = now
            for id in Set([was, selectedMap?.id].compactMap { $0 }) {
                if let it = mapItem(id), let v = mapView(id) { v.show(mapShown(it)) }
            }
        }
        placeMapTools()
    }

    /// Brings a node into view, over the keyboard.
    func showNode(_ item: String, _ node: String) {
        guard maps.drag == nil, let it = mapItem(item), let s = mapView(item)?.laid.spot(node), view.window != nil else { return }
        let z: CGFloat = canvas.zoomScale
        let at: CGPoint = viewPoint(board: CGPoint(x: it.x + s.x, y: it.y + s.y))
        let r = CGRect(x: at.x, y: at.y, width: CGFloat(s.w) * z, height: CGFloat(s.h) * z).insetBy(dx: -28, dy: -40)
        let foot: CGFloat = min(view.bounds.height - view.safeAreaInsets.bottom, maps.typing == nil ? .infinity : view.keyboardLayoutGuide.layoutFrame.minY)
        var dx: CGFloat = 0, dy: CGFloat = 0
        if r.maxX > view.bounds.width { dx = r.maxX - view.bounds.width }
        if r.minX - dx < 0 { dx = r.minX }
        if r.maxY > foot { dy = r.maxY - foot }
        if r.minY - dy < topInset { dy = r.minY - topInset }
        guard dx != 0 || dy != 0 else { return }
        let o: CGPoint = canvas.contentOffset
        canvas.setContentOffset(CGPoint(x: max(0, o.x + dx), y: max(-canvas.adjustedContentInset.top, o.y + dy)), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    // MARK: changing

    func freshNode() -> String { "n" + String((0..<7).map { _ in "0123456789abcdefghijklmnopqrstuvwxyz".randomElement() ?? "0" }) }

    /// Changes to the board's items as one step of Undo, the board growing first when a map reaches its edge.
    func editMaps(_ name: String, _ body: (inout BoardContent) -> Void) {
        let before: ([BoardItem], [String: String]) = (content.items, content.texts)
        body(&content)
        landMaps(name, before)
    }
    func landMaps(_ name: String, _ before: ([BoardItem], [String: String])) {
        rebuildItems()
        growThenUndo { [weak self] in self?.registerItemsUndo(before, name) }
        changed()
    }

    /// How big a map's nodes are here (its `box` is written from it).
    func mapSize(_ it: BoardItem?) -> MindMap.Size {
        var s = MindMapView.Shown(root: MapNode(id: "", text: ""), way: .right, dark: paperView.dark)
        s.titles = maps.titles
        return MindMapView.size(s)
    }
    func saveMap(_ it: BoardItem, _ root: MapNode, way: MindMap.Way? = nil, _ name: String) {
        let now: BoardItem = MindMap.saved(it, root: root, way: way, size: mapSize(it))
        editMaps(name) { c in if let i = c.items.firstIndex(where: { $0.id == it.id }) { c.items[i] = now } }
    }
    /// The picked node's change; it stays picked.
    func turnMap(_ name: String, _ f: (_ root: MapNode, _ id: String) -> MapNode?) {
        guard !readOnly, let p = pickedNode, let r = f(p.root, p.node.id) else { return }
        saveMap(p.it, r, name)
        pick(p.node.id, in: p.it.id)
    }

    func foldNode() {
        turnMap("Fold") { r, id in
            guard let n = MindMap.find(r, id)?.node, !n.kids.isEmpty else { return nil }
            return MindMap.patch(r, id, "fold", n.isFolded ? nil : .bool(true))
        }
    }
    func colourNode(_ c: CardColor?) { turnMap("Colour") { r, id in MindMap.patch(r, id, "color", c.map { .string($0.rawValue) }) } }
    func outdentNode() { turnMap("Move", MindMap.outdent) }
    func shiftNode(_ by: Int) { turnMap("Move") { r, id in MindMap.shift(r, id, by: by) } }
    func turnWay(_ w: MindMap.Way) {
        guard !readOnly, let p = pickedNode, w != MindMap.way(p.it) else { return }
        saveMap(p.it, p.root, way: w, "Way")
        pick(p.node.id, in: p.it.id)
    }

    /// The picked branch taken out; false when it is the root, and all of the map is to go.
    func cutNode() -> Bool {
        guard let p = pickedNode, let f = MindMap.find(p.root, p.node.id), let up = f.up else { return false }
        guard !readOnly else { return true }
        let kids: [MapNode] = up.kids
        let next: MapNode = kids.indices.contains(f.at + 1) ? kids[f.at + 1] : f.at > 0 ? kids[f.at - 1] : up
        saveMap(p.it, MindMap.remove(p.root, p.node.id), "Delete")
        pick(next.id, in: p.it.id)
        return true
    }

    func copyNodeList() {
        guard let p = pickedNode else { return }
        let titles: [String: String] = maps.titles
        UIPasteboard.general.string = MindMap.asList(p.node) { MindMapView.name($0, titles) }
        toast("Copied as a list")
    }
    static func copiedWords() -> String? { SourceTest.copied ?? (WalletClipboard.holds ? nil : UIPasteboard.general.string) }
    /// What was copied, as branches of the picked node.
    func pasteBranches(_ words: String? = BoardController.copiedWords()) {
        guard !readOnly, let p = pickedNode else { return }
        let list: [MapNode] = MindMap.parseList(words ?? "", fresh: freshNode)
        guard !list.isEmpty else { toast("Copy a list first, then paste it here", hold: 2.5); return }
        addBranches(list, to: p.it, under: p.node.id, before: nil)
    }
    func addBranches(_ list: [MapNode], to it: BoardItem, under parent: String, before: String?) {
        guard let root = MindMap.root(it), let first = list.first else { return }
        saveMap(it, list.reduce(root) { MindMap.insert($0, $1, under: parent, before: before) }, "Paste")
        pick(first.id, in: it.id)
    }

    /// The picked branch out of its map, a map of its own below it (or where it was let go).
    func pullOut(at: CGPoint? = nil) {
        guard !readOnly, let p = pickedNode, p.node.id != p.root.id, let s = mapView(p.it.id)?.laid.spot(p.node.id) else { return }
        let branch: MapNode = p.node
        let way: MindMap.Way = MindMap.way(p.it)
        let below: Double = (mapBox(p.it).map { Double($0.maxY) } ?? p.it.y) + 60
        let id: String = BoardFormat.newId(taken: allIds)
        let size: MindMap.Size = mapSize(p.it)
        var alone: BoardItem = MindMap.item(id: id, root: branch, way: way, x: at.map { Double($0.x) } ?? p.it.x + s.x, y: at.map { Double($0.y) } ?? below, size: size)
        if at == nil { // all of it under the old map
            let b = MindMap.bounds(alone)
            alone = alone.with("y", .number((alone.y + below - b.y).rounded()))
        }
        let rest: BoardItem = MindMap.saved(p.it, root: MindMap.remove(p.root, branch.id), size: size)
        editMaps("Pull out") { c in
            if let i = c.items.firstIndex(where: { $0.id == p.it.id }) { c.items[i] = rest }
            c.items.append(alone)
        }
        pick(branch.id, in: id)
    }
}

import UIKit
import NexusCore

/// What floats by the picked node: + for a branch under it, + for one beside it, and a small bar. Hidden while typing or dragging.
@MainActor
final class MindMapTools {
    let child = MindMapTools.plus("Add a branch under it", "map-add-child")
    let sibling = MindMapTools.plus("Add one beside it", "map-add-sibling")
    let bar = UIView()
    let row = UIStackView()
    /// what the bar was made for
    var made = ""

    init() {
        bar.backgroundColor = Kit.ui.page
        bar.layer.cornerRadius = 14
        bar.layer.shadowColor = UIColor.black.cgColor
        bar.layer.shadowOpacity = 0.14
        bar.layer.shadowRadius = 10
        bar.layer.shadowOffset = CGSize(width: 0, height: 3)
        bar.accessibilityIdentifier = "map-bar"
        row.frame = CGRect(x: 4, y: 0, width: 264, height: 44)
        bar.addSubview(row)
        for v in [bar, child, sibling] { v.isHidden = true }
    }

    static func plus(_ title: String, _ id: String) -> UIButton {
        let b = UIButton(type: .custom)
        b.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        b.accessibilityLabel = title
        b.accessibilityIdentifier = id
        b.isPointerInteractionEnabled = true
        let disc = UIImageView(image: UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)))
        disc.frame = CGRect(x: 10, y: 10, width: 24, height: 24)
        disc.contentMode = .center
        disc.tintColor = .white
        disc.backgroundColor = Kit.ui.accent
        disc.layer.cornerRadius = 12
        b.addSubview(disc)
        return b
    }

    static func icon(_ title: String, _ symbol: String, _ id: String) -> UIButton {
        var c = UIButton.Configuration.plain()
        c.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .regular))
        c.contentInsets = .zero
        let b = UIButton(configuration: c)
        b.tintColor = Kit.ui.ink
        b.accessibilityLabel = title
        b.accessibilityIdentifier = id
        b.widthAnchor.constraint(equalToConstant: 44).isActive = true
        b.heightAnchor.constraint(equalToConstant: 44).isActive = true
        return b
    }
}

extension BoardController {
    // MARK: by the picked node

    /// On every scroll and zoom too: nothing is made here unless what is picked changed.
    func placeMapTools() {
        placeMapText()
        let t: MindMapTools = maps.tools
        guard !readOnly, maps.typing == nil, maps.drag == nil, let p = pickedNode, let v = mapView(p.it.id), let s = v.laid.spot(p.node.id) else {
            for x in [t.bar, t.child, t.sibling] where !x.isHidden { x.isHidden = true }
            return
        }
        if t.bar.superview == nil {
            for x in [t.child, t.sibling, t.bar] { view.insertSubview(x, aboveSubview: overWorld) }
            t.child.addAction(UIAction { [weak self] _ in self?.addChild() }, for: .touchUpInside)
            t.sibling.addAction(UIAction { [weak self] _ in self?.addSibling() }, for: .touchUpInside)
        }
        fillMapBar(p.it, p.node, p.root)
        let z: CGFloat = canvas.zoomScale
        let at: CGPoint = viewPoint(board: CGPoint(x: p.it.x + s.x, y: p.it.y + s.y))
        let box = CGRect(x: at.x, y: at.y, width: CGFloat(s.w) * z, height: CGFloat(s.h) * z)
        let right = CGPoint(x: box.maxX + (s.hides > 0 ? CGFloat(MindMap.dot) * z : 0) + 17, y: box.midY)
        let under = CGPoint(x: box.midX, y: box.maxY + 17)
        // (way down, a main branch's list is under it and the next one beside it)
        let row: Bool = MindMap.way(p.it) == .down && s.level < 2
        t.child.center = row ? under : right
        t.sibling.center = row ? right : under
        let small: Bool = z < 0.4 // the nodes are too close to have buttons between them
        t.child.isHidden = small
        t.sibling.isHidden = small || s.level == 0
        // the bar over the node, or under it where there is no room; on screen as long as the node is
        let size = CGSize(width: t.row.frame.width + 8, height: 44)
        let foot: CGFloat = view.bounds.height - view.safeAreaInsets.bottom - size.height - 8
        var y: CGFloat = box.minY - size.height - 12
        if y < topInset + 6 { y = box.maxY + 42 }
        t.bar.isHidden = !view.bounds.intersects(box)
        t.bar.frame = CGRect(x: min(max(8, box.midX - size.width / 2), max(8, view.bounds.width - cardsListWidth - size.width - 8)),
                             y: min(max(topInset + 6, y), foot), width: size.width, height: size.height)
    }

    private func fillMapBar(_ it: BoardItem, _ node: MapNode, _ root: MapNode) {
        let t: MindMapTools = maps.tools
        let isRoot: Bool = node.id == root.id, down: Bool = MindMap.way(it) == .down, folds: Bool = !node.kids.isEmpty
        let key = "\(it.id) \(node.id) \(node.color ?? "") \(node.isFolded) \(folds) \(down) \(node.card ?? "")"
        guard key != t.made else { return }
        t.made = key
        for v in t.row.arrangedSubviews { v.removeFromSuperview() }
        func add(_ title: String, _ symbol: String, _ id: String, on: Bool = true, _ run: @escaping (BoardController) -> Void) {
            let b: UIButton = MindMapTools.icon(title, symbol, id)
            b.isEnabled = on
            b.addAction(UIAction { [weak self] _ in if let self { run(self) } }, for: .touchUpInside)
            t.row.addArrangedSubview(b)
        }
        func menu(_ title: String, _ symbol: String, _ id: String, _ rows: [UIMenuElement]) {
            let b: UIButton = MindMapTools.icon(title, symbol, id)
            b.menu = UIMenu(children: rows)
            b.showsMenuAsPrimaryAction = true
            t.row.addArrangedSubview(b)
        }
        add("Edit", "pencil", "map-edit", on: node.card == nil) { $0.typeInMap() }
        menu("Colour", "paintpalette", "map-colour", mapColours(node))
        add(node.isFolded ? "Show what is under it" : "Fold", node.isFolded ? "chevron.right.circle" : "chevron.down.circle", "map-fold", on: folds) { $0.foldNode() }
        add(down ? "Lay it out to the right" : "Lay it out down", down ? "arrow.right.square" : "arrow.down.square", "map-way") { $0.turnWay(down ? .right : .down) }
        menu("More", "ellipsis", "map-more", mapMore(isRoot: isRoot))
        add("Delete", "trash", "map-delete") { $0.deleteSelected() }
    }

    private func mapColours(_ node: MapNode) -> [UIMenuElement] {
        func row(_ c: CardColor?, _ title: String) -> UIAction {
            let dot: UIImage? = c.flatMap { UIImage(systemName: "circle.fill")?.withTintColor(MindMapLook.hue($0.rawValue), renderingMode: .alwaysOriginal) }
            let a = UIAction(title: title, image: dot ?? UIImage(systemName: "circle.slash"), state: node.color == c?.rawValue ? .on : .off) { [weak self] _ in self?.colourNode(c) }
            a.accessibilityIdentifier = "map-colour-" + (c?.rawValue ?? "none")
            return a
        }
        return CardColor.allCases.map { row($0, $0.title) } + [row(nil, "None")]
    }

    private func mapMore(isRoot: Bool) -> [UIMenuElement] {
        func row(_ title: String, _ symbol: String, _ id: String, off: Bool = false, _ run: @escaping (BoardController) -> Void) -> UIAction {
            let a = UIAction(title: title, image: UIImage(systemName: symbol), attributes: off ? .disabled : []) { [weak self] _ in if let self { run(self) } }
            a.accessibilityIdentifier = id
            return a
        }
        return [
            row("Copy as a list", "list.bullet.indent", "map-copy") { $0.copyNodeList() },
            row("Paste a list as branches", "doc.on.clipboard", "map-paste") { $0.pasteBranches() },
            row("Pull out to its own map", "arrow.up.right.square", "map-pull", off: isRoot) { $0.pullOut() },
            row("Up a level", "decrease.indent", "map-out", off: isRoot) { $0.outdentNode() },
        ]
    }

    /// Touch and hold on a node: the bar's things, in words.
    func mapHoldMenu(_ it: BoardItem) -> [UIMenuElement] {
        guard !readOnly, let p = pickedNode, p.it.id == it.id else { return mapMore(isRoot: true).prefix(1).map { $0 } }
        let isRoot: Bool = p.node.id == p.root.id
        let edit = UIAction(title: "Edit", image: UIImage(systemName: "pencil")) { [weak self] _ in self?.typeInMap() }
        let colour = UIMenu(title: "Colour", image: UIImage(systemName: "paintpalette"), children: mapColours(p.node))
        let copy = UIAction(title: "Duplicate the map", image: UIImage(systemName: "plus.square.on.square")) { [weak self] _ in self?.duplicateItem(it.id) }
        let gone = UIAction(title: isRoot ? "Delete the map" : "Delete", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in self?.deleteSelected() }
        return [edit, colour] + mapMore(isRoot: isRoot) + [copy, UIMenu(title: "", options: .displayInline, children: [gone])]
    }

    // MARK: keys

    /// The map's own keys, before the board's: they mean something else while a node is picked.
    func mapKeyCommands(_ run: Selector) -> [UIKeyCommand] {
        guard writing == nil, maps.typing == nil, selectedMap != nil else { return [] }
        func key(_ title: String, _ input: String, _ flags: UIKeyModifierFlags, _ id: String) -> UIKeyCommand {
            let c = UIKeyCommand(title: title, action: run, input: input, modifierFlags: flags, propertyList: id)
            c.wantsPriorityOverSystemBehavior = true
            return c
        }
        let arrows: [(String, String)] = [(UIKeyCommand.inputLeftArrow, "left"), (UIKeyCommand.inputRightArrow, "right"),
                                          (UIKeyCommand.inputUpArrow, "up"), (UIKeyCommand.inputDownArrow, "down")]
        var out: [UIKeyCommand] = arrows.map { key("Go \($0.1)", $0.0, [], $0.1) }
        out.append(key("Let go", UIKeyCommand.inputEscape, [], "escape"))
        out.append(key("Copy as a list", "c", .command, "copy"))
        if readOnly { return out }
        out += arrows.flatMap { a in [UIKeyModifierFlags.control, .command].map { key("Move \(a.1)", a.0, $0, "move-" + a.1) } }
        out += [
            key("Add a branch", "\t", [], "child"), key("Up a level", "\t", .shift, "out"),
            key("Add one beside it", "\r", [], "sibling"), key("Add one above it", "\r", .shift, "above"),
            key("Edit", UIKeyCommand.f2, [], "edit"),
            key("Delete", UIKeyCommand.inputDelete, [], "delete"), key("Delete", "\u{8}", [], "delete"),
        ]
        return out
    }

    func runMapKey(_ id: String) {
        guard let p = pickedNode else { return }
        if id == "escape" { selected = nil; return }
        if id == "copy" { copyNodeList(); return }
        let ways: [String: MindMap.Arrow] = ["left": .left, "right": .right, "up": .up, "down": .down]
        if let a = ways[id] {
            guard let l = mapView(p.it.id)?.laid else { return }
            // (on towards what a fold hides: it opens)
            if let to = MindMap.step(l, p.node.id, a) { pick(to, in: p.it.id) } else if a == .right, p.node.isFolded { foldNode() }
            return
        }
        switch id {
        case "child": addChild()
        case "sibling": addSibling()
        case "above": addSibling(above: true)
        case "out": outdentNode()
        case "edit": typeInMap()
        case "delete": deleteSelected()
        default:
            // among its siblings: along the row for a main branch of a map laid down, else up and down
            let row: Bool = MindMap.way(p.it) == .down && MindMap.find(p.root, p.node.id)?.level == 1
            if id == (row ? "move-left" : "move-up") { shiftNode(-1) } else if id == (row ? "move-right" : "move-down") { shiftNode(1) }
        }
    }

    /// A letter typed with a node picked: its words anew. True when it was the map's.
    func mapTakesPress(_ presses: Set<UIPress>) -> Bool {
        guard !readOnly, writing == nil, maps.typing == nil, presentedViewController == nil, let p = pickedNode, p.node.card == nil,
              let k = presses.first?.key, k.modifierFlags.subtracting([.shift, .alphaShift]).isEmpty,
              k.characters.count == 1, let c = k.characters.unicodeScalars.first, c.value > 32, c.value != 127, c.value < 0xF700 else { return false }
        typeInMap(k.characters)
        return true
    }

    // MARK: VoiceOver and the UI tests

    func mapSpoken(in box: UIView) -> [Any] {
        var out: [MindMapSpoken] = [], now: [String: MindMapSpoken] = [:]
        let seen: CGRect = visibleBoard
        for it in content.items where MindMap.isMap(it) {
            guard let v = mapView(it.id), let b = mapBox(it), b.intersects(seen) else { continue }
            for s in v.laid.spots {
                let k: String = it.id + " " + s.id
                let e: MindMapSpoken = maps.spoken[k] ?? MindMapSpoken(accessibilityContainer: box)
                e.board = self
                e.item = it.id
                e.spot = s
                e.words = MindMap.plain(MindMapView.name(s.node, maps.titles))
                now[k] = e
                out.append(e)
            }
        }
        maps.spoken = now
        return out
    }
}

/// A node as VoiceOver finds it.
final class MindMapSpoken: UIAccessibilityElement {
    weak var board: BoardController?
    var item = ""
    var spot: MindMap.Spot?
    var words = ""

    override var accessibilityIdentifier: String? { get { "map-node" } set {} }
    override var accessibilityLabel: String? { get { words.isEmpty ? "Empty" : words } set {} }
    override var accessibilityValue: String? {
        get {
            guard let s = spot else { return nil }
            let place: String = s.level == 0 ? "Mind map" : "Level \(s.level)"
            return s.hides > 0 ? place + ", folded, \(s.hides) under it" : place
        }
        set {}
    }
    override var accessibilityTraits: UIAccessibilityTraits {
        get {
            let on: Bool = board?.selected == item && board?.maps.picked == spot?.id
            return on ? [.button, .selected] : .button
        }
        set {}
    }
    override var accessibilityFrame: CGRect {
        get {
            guard let board, let s = spot, let it = board.mapItem(item) else { return .zero }
            let z: CGFloat = board.canvas.zoomScale
            let o: CGPoint = board.viewPoint(board: CGPoint(x: it.x + s.x, y: it.y + s.y))
            return UIAccessibility.convertToScreenCoordinates(CGRect(x: o.x, y: o.y, width: CGFloat(s.w) * z, height: CGFloat(s.h) * z), in: board.view)
        }
        set {}
    }
    override func accessibilityActivate() -> Bool {
        guard let board, let s = spot else { return false }
        if board.selected == item, board.maps.picked == s.id { board.typeInMap() } else { board.pick(s.id, in: item) }
        return true
    }
}

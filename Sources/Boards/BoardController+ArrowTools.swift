import UIKit
import NexusCore

/// What can be done with an arrow: picked by its line or its words, its small bar (words, line, ends, colour, turned round, gone), and
/// the same on touch and hold. Each change is one step of Undo.
extension BoardController {
    /// the last arrow's colour and line on this device: the next one's
    private static let colorKey = "board.arrow.color", lineKey = "board.arrow.line"
    var newArrowColor: CardColor? { CardColor(rawValue: UserDefaults.standard.string(forKey: BoardController.colorKey) ?? "") }
    var newArrowLine: BoardArrows.Line { BoardArrows.Line(rawValue: UserDefaults.standard.string(forKey: BoardController.lineKey) ?? "") ?? .curve }

    // MARK: picked

    /// The arrow a finger is on: by its words, or its line where no thing lies on it.
    func arrowAt(_ p: CGPoint) -> String? {
        guard !arrows.all.isEmpty, !fingerDraws || BoardTools.shared.tool == .lasso else { return nil }
        let pt: CGFloat = 1 / max(canvas.zoomScale, 0.01)
        for id in arrows.order.reversed() {
            guard let a = arrows.all[id], a.drawn != nil, let v = a.label, !v.isHidden else { continue }
            let r: CGRect = labelRect(a)
            if r.insetBy(dx: -max(4 * pt, (44 * pt - r.width) / 2), dy: -max(4 * pt, (36 * pt - r.height) / 2)).contains(p) { return id }
        }
        if hitItem(p, pdf: false) != nil { return nil }
        let page: Bool = pdfPage(at: p) != nil
        let reach = Double(14 * pt), x = Double(p.x), y = Double(p.y)
        var best: (id: String, far: Double)?
        for (id, a) in arrows.all {
            guard let d = a.drawn, !page || a.a?.onto == true || a.b?.onto == true,
                  x > d.box.x0 - reach, x < d.box.x1 + reach, y > d.box.y0 - reach, y < d.box.y1 + reach else { continue }
            let far: Double = BoardArrows.away(d.pts, x, y)
            if far <= min(reach, best?.far ?? .infinity) { best = (id: id, far: far) }
        }
        return best?.id
    }

    /// Its words' place on the board; without words, the middle of its line.
    private func labelRect(_ a: ArrowOnBoard) -> CGRect {
        let k = CGFloat(arrows.k), s: CGSize = a.label?.bounds.size ?? .zero
        return CGRect(x: CGFloat(a.mid.x) - s.width * k / 2, y: CGFloat(a.mid.y) - s.height * k / 2, width: s.width * k, height: s.height * k)
    }

    /// A tap on one picks it; a second tap in a moment types its words.
    func arrowTapped(_ p: CGPoint) -> Bool {
        guard let id = arrowAt(p) else { return false }
        let now: TimeInterval = CACurrentMediaTime()
        let again: Bool = arrows.lastTap.map { $0.id == id && now - $0.at < 0.45 } ?? false
        arrows.lastTap = (id: id, at: now)
        if selected != id { selected = id }
        if again { renameArrow(id) }
        return true
    }

    /// The pick went from or to an arrow: its wide line says so.
    private func markPickedArrow() {
        let now: String? = selected.flatMap { arrows.all[$0] == nil ? nil : $0 }
        guard now != arrows.picked else { return }
        let was: String? = arrows.picked
        arrows.picked = now
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for id in [was, now] {
            guard let id, let a = arrows.all[id] else { continue }
            a.dress(dark: paperView.dark, picked: id == now, accent: Kit.ui.accent.resolvedColor(with: traitCollection), labels: arrows.over)
        }
        CATransaction.commit()
    }

    // MARK: beside it

    /// How far outside a thing its dots are; a mind map has buttons of its own beside its nodes.
    func dotsOut(_ it: BoardItem) -> CGFloat { MindMap.isMap(it) ? 54 : 28 }

    /// The thing that has dots at its sides now.
    var dottedItem: BoardItem? {
        guard arrows.going == nil, arrows.drawer == nil, dotsOk, let it = selectedItem, !["pdf", "mark", "link"].contains(it.type),
              !sections.away.contains(it.id) else { return nil }
        return it
    }
    private var dotsOk: Bool {
        !readOnly && !fingerDraws && !links.mode && writing == nil && maps.typing == nil && maps.drag == nil && drag == nil && moverDrag == nil
            && cards.move == nil && cards.panel == nil && sections.naming == nil && sections.grab == nil && arrows.naming == nil
            && canvas.zoomScale > 0.2 && BoardTools.shared.tool != .space
    }

    /// A thing's box in the board's view (a folded section: its title).
    func dottedBox(_ it: BoardItem) -> CGRect { screenRect(sections.shut.contains(it.id) ? tabRect(it) : box(of: it)) }

    /// The dots, the small bar and the field of the words being typed, where they go now (each frame of a scroll or a drag).
    func placeArrowTools() {
        markPickedArrow()
        let s = arrows
        if let n = s.naming { placeArrowField(n.id, n.field) }
        let one: ArrowOnBoard? = s.picked.flatMap { s.all[$0] }
        if let a = one, let e = a.ends, dotsOk, s.going == nil, s.drawer == nil {
            s.dots.show([viewPoint(board: CGPoint(x: e.p.x, y: e.p.y)), viewPoint(board: CGPoint(x: e.q.x, y: e.q.y))])
        } else if let it = dottedItem {
            let r: CGRect = dottedBox(it)
            // (too small on the screen: they would hide it)
            let big: Bool = max(r.width, r.height) >= 28 && r.intersects(view.bounds.insetBy(dx: -60, dy: -60))
            s.dots.show(big ? BoardArrows.dots(BoardController.sectionBox(r), out: Double(dotsOut(it))).map { CGPoint(x: $0.at.x, y: $0.at.y) } : [])
        } else if !s.dots.isHidden {
            s.dots.show([])
        }
        guard let a = one, a.drawn != nil, !readOnly, s.naming == nil, s.going == nil else {
            if !s.bar.isHidden { s.bar.hide() }
            return
        }
        let it: BoardItem = a.item
        let key: [String] = [it.id, it.string("color") ?? "", BoardArrows.line(it).rawValue, BoardArrows.heads(it).rawValue]
        s.bar.fill(key) { self.arrowBarItems(it) }
        let foot: CGFloat = view.safeAreaInsets.bottom + (Device.isPhone ? 76 : 8)
        let room = CGRect(x: 0, y: topInset, width: view.bounds.width, height: view.bounds.height - topInset - foot)
        var at: CGRect = screenRect(labelRect(a)).insetBy(dx: 0, dy: -4)
        // (its middle over the arrow's, not its left edge)
        at = CGRect(x: at.midX - s.bar.bounds.width / 2, y: at.minY, width: max(1, s.bar.bounds.width), height: max(1, at.height))
        s.bar.place(beside: at, in: room)
    }

    private func arrowBarItems(_ it: BoardItem) -> [BesideBar.Item] {
        typealias Item = BesideBar.Item
        let id: String = it.id
        return [
            Item(id: "arrow-label-btn", title: "Label", image: Item.symbol("character.cursor.ibeam")) { [weak self] in self?.renameArrow(id) },
            Item(id: "arrow-line", title: "Line: " + ArrowPic.name(BoardArrows.line(it)), image: ArrowPic.of(BoardArrows.line(it)), menu: arrowLineMenu(it)),
            Item(id: "arrow-heads", title: "Ends: " + ArrowPic.name(BoardArrows.heads(it)), image: ArrowPic.of(BoardArrows.heads(it)), menu: arrowHeadsMenu(it)),
            Item(id: "arrow-colour", title: "Colour", image: ArrowPic.dot(it), menu: arrowColorMenu(it)),
            Item(id: "arrow-turn", title: "Turn round", image: Item.symbol("arrow.left.arrow.right")) { [weak self] in self?.turnArrow(id) },
            Item(id: "arrow-delete", title: "Delete", image: Item.symbol("trash"), red: true) { [weak self] in self?.deleteArrow(id) },
        ]
    }

    private func arrowLineMenu(_ it: BoardItem) -> UIMenu {
        let id: String = it.id, now: BoardArrows.Line = BoardArrows.line(it)
        return UIMenu(title: "Line", image: ArrowPic.of(now), children: BoardArrows.Line.allCases.map { l in
            let a = UIAction(title: ArrowPic.name(l), image: ArrowPic.of(l), state: l == now ? .on : .off) { [weak self] _ in self?.setArrowLine(id, l) }
            a.accessibilityIdentifier = "arrow-line-" + l.rawValue
            return a
        })
    }
    private func arrowHeadsMenu(_ it: BoardItem) -> UIMenu {
        let id: String = it.id, now: BoardArrows.Heads = BoardArrows.heads(it)
        return UIMenu(title: "Ends", image: ArrowPic.of(now), children: BoardArrows.Heads.allCases.map { h in
            let a = UIAction(title: ArrowPic.name(h), image: ArrowPic.of(h), state: h == now ? .on : .off) { [weak self] _ in
                self?.changeArrow(id, "Arrow ends") { $0.with("heads", h == .end ? nil : .string(h.rawValue)) }
            }
            a.accessibilityIdentifier = "arrow-heads-" + h.rawValue
            return a
        })
    }
    private func arrowColorMenu(_ it: BoardItem) -> UIMenu {
        let id: String = it.id, now: CardColor? = BoardArrows.color(it), own: Bool = BoardArrows.ownHex(it) != nil
        let all: [CardColor?] = [nil] + CardColor.allCases.map { Optional($0) }
        return UIMenu(title: "Colour", image: UIImage(systemName: "paintpalette"), children: all.map { c in
            let a = UIAction(title: c?.title ?? "No colour", image: SectionLook.dot(c), state: c == now && !own ? .on : .off) { [weak self] _ in self?.colorArrow(id, c) }
            a.accessibilityIdentifier = "arrow-colour-" + (c?.rawValue ?? "none")
            return a
        })
    }

    /// Touch and hold on its line or its words.
    func arrowMenu(_ id: String) -> [UIMenuElement] {
        guard !readOnly, let it = arrowItem(id) else { return [] }
        return [
            UIAction(title: "Label", image: UIImage(systemName: "character.cursor.ibeam")) { [weak self] _ in self?.renameArrow(id) },
            arrowLineMenu(it), arrowHeadsMenu(it), arrowColorMenu(it),
            UIAction(title: "Turn round", image: UIImage(systemName: "arrow.left.arrow.right")) { [weak self] _ in self?.turnArrow(id) },
            UIAction(title: "Delete", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in self?.deleteArrow(id) },
        ]
    }

    // MARK: changed

    func changeArrow(_ id: String, _ name: String, _ f: (BoardItem) -> BoardItem) {
        guard !readOnly, let it = content.items.first(where: { $0.id == id }) else { return }
        let next: BoardItem = f(it)
        guard next.json != it.json else { return }
        changeItems(name) { c in if let i = c.items.firstIndex(where: { $0.id == id }) { c.items[i] = next } }
    }
    private func setArrowLine(_ id: String, _ l: BoardArrows.Line) {
        UserDefaults.standard.set(l.rawValue, forKey: BoardController.lineKey)
        changeArrow(id, "Arrow line") { $0.with("line", l == .curve ? nil : .string(l.rawValue)) }
    }
    private func colorArrow(_ id: String, _ c: CardColor?) {
        UserDefaults.standard.set(c?.rawValue ?? "", forKey: BoardController.colorKey)
        changeArrow(id, "Colour") { $0.with("color", c.map { .string($0.hex) }) }
    }
    /// The other way round: what it came from is where it goes.
    private func turnArrow(_ id: String) {
        changeArrow(id, "Turn round") { it in
            guard let a = it.json["a"], let b = it.json["b"] else { return it }
            return it.with("a", b).with("b", a)
        }
    }
    private func deleteArrow(_ id: String) {
        if selected != id { selected = id }
        deleteSelected()
    }

    // MARK: its words

    /// Typed on the line: Done or a tap elsewhere keeps them, none takes the label away.
    func renameArrow(_ id: String) {
        guard !readOnly, let a = arrows.all[id], a.drawn != nil, arrows.naming?.id != id else { return }
        endArrowNaming(keep: true)
        if selected != id { selected = id }
        let dark: Bool = paperView.dark, ink: UIColor = BoardPalette.ink(ArrowOnBoard.hue(a.item), dark: dark)
        let f = UITextField(frame: .zero)
        f.text = BoardArrows.label(a.item)
        f.font = UIFont.nx(15, .medium)
        f.textAlignment = .center
        f.textColor = ink
        f.tintColor = Kit.ui.accent
        f.backgroundColor = dark ? BoardPalette.night : .white
        f.attributedPlaceholder = NSAttributedString(string: "What joins them", attributes: [.foregroundColor: ink.withAlphaComponent(0.65)])
        f.layer.cornerRadius = 9
        f.layer.borderWidth = 1.5
        f.layer.borderColor = Kit.ui.accent.resolvedColor(with: traitCollection).cgColor
        f.returnKeyType = .done
        f.accessibilityIdentifier = "arrow-label-input"
        f.accessibilityLabel = "Arrow label"
        f.addAction(UIAction { [weak self] _ in self?.endArrowNaming(keep: true) }, for: .editingDidEndOnExit)
        f.addAction(UIAction { [weak self] _ in self?.endArrowNaming(keep: true) }, for: .editingDidEnd)
        view.insertSubview(f, aboveSubview: arrows.bar)
        arrows.naming = (id: id, field: f)
        a.label?.isHidden = true
        placeArrowTools()
        f.becomeFirstResponder()
        f.selectAll(nil)
    }

    func endArrowNaming(keep: Bool) {
        guard let n = arrows.naming else { return }
        arrows.naming = nil
        let words = String((n.field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        n.field.resignFirstResponder()
        n.field.removeFromSuperview()
        if keep { changeArrow(n.id, "Label") { words == BoardArrows.label($0) ? $0 : $0.with("label", words.isEmpty ? nil : .string(words)) } }
        arrowsAgain()
        placeArrowTools()
    }

    private func placeArrowField(_ id: String, _ f: UITextField) {
        guard let a = arrows.all[id] else { return }
        let p: CGPoint = viewPoint(board: CGPoint(x: a.mid.x, y: a.mid.y))
        let w: CGFloat = min(240, view.bounds.width - 24)
        f.frame = CGRect(x: min(max(p.x - w / 2, 12), view.bounds.width - 12 - w), y: max(topInset + 6, p.y - 19), width: w, height: 38)
    }

    /// The keyboard would cover the words being typed: the board comes up under them.
    @objc func arrowKeyboard(_ n: Notification) {
        guard let f = arrows.naming?.field, let r = n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect, let w = view.window else { return }
        let top: CGFloat = view.convert(w.convert(r, from: w.screen.coordinateSpace), from: w).minY
        let under: CGFloat = f.frame.maxY + 16 - top
        guard under > 0 else { return }
        canvas.setContentOffset(CGPoint(x: canvas.contentOffset.x, y: canvas.contentOffset.y + under), animated: true)
    }

    // MARK: read out

    /// The arrows for VoiceOver (and the UI tests), after the cards, sections and maps.
    func arrowSpoken(in container: UIView) -> [ArrowSpoken] {
        var now: [String: ArrowSpoken] = [:]
        var out: [ArrowSpoken] = []
        for id in arrows.order where arrows.all[id]?.drawn != nil && arrows.naming?.id != id {
            let e: ArrowSpoken = arrows.spoken[id] ?? ArrowSpoken(accessibilityContainer: container)
            e.board = self
            e.id = id
            now[id] = e
            out.append(e)
        }
        arrows.spoken = now
        return out
    }

    /// An end's words: a card's title, a section's name, else as the Links list says it.
    func arrowEndWords(_ e: JSONValue?) -> String {
        if let id = e?["on"]?.string {
            if let s = cards.views[id]?.shown { return BoardCardView.title(s) }
            if let s = sectionItem(id) { return SectionTabView.words(BoardSections.title(s)) }
        }
        return endText(e)
    }

    /// Where a finger finds it: its words, or a small place on the middle of its line.
    func arrowFrame(_ id: String) -> CGRect? {
        guard let a = arrows.all[id], a.drawn != nil else { return nil }
        let r: CGRect = screenRect(labelRect(a))
        return r.insetBy(dx: min(0, (r.width - 28) / 2), dy: min(0, (r.height - 28) / 2))
    }
}

final class ArrowSpoken: UIAccessibilityElement {
    weak var board: BoardController?
    var id = ""

    override var accessibilityIdentifier: String? { get { "board-arrow" } set {} }
    override var accessibilityLabel: String? {
        get {
            guard let board, let it = board.arrowItem(id) else { return nil }
            let words: String = BoardArrows.label(it)
            return "Arrow from \(board.arrowEndWords(it.json["a"])) to \(board.arrowEndWords(it.json["b"]))" + (words.isEmpty ? "" : ": " + words)
        }
        set {}
    }
    override var accessibilityValue: String? {
        get {
            guard let it = board?.arrowItem(id) else { return nil }
            return [ArrowPic.name(BoardArrows.line(it)), ArrowPic.name(BoardArrows.heads(it)), BoardArrows.color(it)?.title].compactMap { $0 }.joined(separator: ", ")
        }
        set {}
    }
    override var accessibilityTraits: UIAccessibilityTraits {
        get { board?.selected == id ? [.button, .selected] : [.button] }
        set {}
    }
    override var accessibilityFrame: CGRect {
        get {
            guard let board, let r = board.arrowFrame(id) else { return .zero }
            return UIAccessibility.convertToScreenCoordinates(r, in: board.view)
        }
        set {}
    }
    override func accessibilityActivate() -> Bool {
        guard let board, board.arrowItem(id) != nil else { return false }
        board.selected = id
        return true
    }
}

/// The bar's small pictures of an arrow's line and ends (the laptop's arrowbar.tsx), and their names.
@MainActor
enum ArrowPic {
    static func name(_ l: BoardArrows.Line) -> String {
        switch l {
        case .curve: return "Curved"
        case .elbow: return "With corners"
        case .straight: return "Straight"
        }
    }
    static func name(_ h: BoardArrows.Heads) -> String {
        switch h {
        case .end: return "A head at the end"
        case .both: return "A head at both ends"
        case .none: return "No heads"
        }
    }

    private static func draw(_ f: (UIBezierPath) -> Void) -> UIImage {
        let p = UIBezierPath()
        f(p)
        return UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).image { _ in
            UIColor.black.setStroke()
            p.lineWidth = 1.9
            p.lineCapStyle = .round
            p.lineJoinStyle = .round
            p.stroke()
        }.withRenderingMode(.alwaysTemplate)
    }

    static func of(_ l: BoardArrows.Line) -> UIImage {
        draw { p in
            switch l {
            case .curve:
                p.move(to: CGPoint(x: 3, y: 17))
                p.addCurve(to: CGPoint(x: 21, y: 7), controlPoint1: CGPoint(x: 12, y: 17), controlPoint2: CGPoint(x: 12, y: 7))
            case .elbow:
                p.move(to: CGPoint(x: 3, y: 17))
                p.addLine(to: CGPoint(x: 9, y: 17))
                p.addQuadCurve(to: CGPoint(x: 12, y: 14), controlPoint: CGPoint(x: 12, y: 17))
                p.addLine(to: CGPoint(x: 12, y: 10))
                p.addQuadCurve(to: CGPoint(x: 15, y: 7), controlPoint: CGPoint(x: 12, y: 7))
                p.addLine(to: CGPoint(x: 21, y: 7))
            case .straight:
                p.move(to: CGPoint(x: 4, y: 17))
                p.addLine(to: CGPoint(x: 20, y: 7))
            }
        }
    }

    static func of(_ h: BoardArrows.Heads) -> UIImage {
        draw { p in
            p.move(to: CGPoint(x: 4, y: 12))
            p.addLine(to: CGPoint(x: 20, y: 12))
            if h != .none {
                p.move(to: CGPoint(x: 15, y: 7))
                p.addLine(to: CGPoint(x: 20, y: 12))
                p.addLine(to: CGPoint(x: 15, y: 17))
            }
            if h == .both {
                p.move(to: CGPoint(x: 9, y: 7))
                p.addLine(to: CGPoint(x: 4, y: 12))
                p.addLine(to: CGPoint(x: 9, y: 17))
            }
        }
    }

    static func dot(_ it: BoardItem) -> UIImage {
        guard BoardArrows.ownHex(it) != nil else { return SectionLook.dot(BoardArrows.color(it), size: 22) }
        return UIGraphicsImageRenderer(size: CGSize(width: 22, height: 22)).image { _ in
            ArrowOnBoard.hue(it).setFill()
            UIBezierPath(ovalIn: CGRect(x: 1.5, y: 1.5, width: 19, height: 19)).fill()
        }.withRenderingMode(.alwaysOriginal)
    }
}

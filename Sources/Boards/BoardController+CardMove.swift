import UIKit
import UIKit.UIGestureRecognizerSubclass
import PencilKit
import NexusCore

/// Picks a card up without a tap first: a finger that rests on it a moment and then moves (the rule is NexusCore's CardLift). It fails
/// as soon as the touch turns out to be a scroll, a second finger or a palm, so the board's own scrolling never waits for it.
final class CardLiftGesture: UIGestureRecognizer {
    private var rule: CardLift?
    private weak var finger: UITouch?
    /// where the finger first lay, in the canvas's own coordinates
    private(set) var first = CGPoint.zero

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard finger == nil, touches.count == 1, let t = touches.first else {
            // a second finger: a pinch while it waits, nothing once the card is up
            if state == .possible { state = .failed } else { for t in touches { ignore(t, for: event) } }
            return
        }
        finger = t
        first = t.location(in: view)
        let p: CGPoint = t.location(in: nil)
        rule = CardLift(x: Double(p.x), y: Double(p.y), at: t.timestamp)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let t = finger, touches.contains(t) else { return }
        if state == .began || state == .changed { state = .changed; return }
        guard state == .possible, var r = rule else { return }
        // (a palm's touch grows after it lands)
        if t.majorRadius > BoardController.palmRadius { state = .failed; return }
        let p: CGPoint = t.location(in: nil)
        let next: CardLift.Next = r.moved(x: Double(p.x), y: Double(p.y), at: t.timestamp)
        rule = r
        switch next {
        case .waits: break
        case .lifts: state = .began
        case .scrolls: state = .failed
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let t = finger, touches.contains(t) else { return }
        state = state == .began || state == .changed ? .ended : .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = state == .began || state == .changed ? .cancelled : .failed
    }

    override func reset() {
        super.reset()
        finger = nil
        rule = nil
    }
}

/// A card in the hand: a little bigger, over the others, easing onto what it lines up with, the board scrolling under it at its edges.
@MainActor
final class CardMove: NSObject {
    let id: String
    let start: BoardItem
    /// where on the board it is held
    let grab: CGPoint
    let before: ([BoardItem], [String: String])
    /// the finger, in the board's view: where it was first, and is
    let first: CGPoint
    var finger: CGPoint
    /// what it can line up with (found again after the board scrolls)
    var others: [BoardCards.Box]?
    var guides: [BoardCards.Guide] = []
    let lines = CAShapeLayer()
    private let tick = UISelectionFeedbackGenerator()
    private weak var board: BoardController?
    private let view: UIView
    private var link: CADisplayLink?
    private let shadow: (opacity: Float, radius: CGFloat, offset: CGSize)
    private static let grown = CGAffineTransform(scaleX: 1.025, y: 1.025)

    init(_ it: BoardItem, view: UIView, grab: CGPoint, finger: CGPoint, board: BoardController) {
        id = it.id
        start = it
        self.view = view
        self.grab = grab
        first = finger
        self.finger = finger
        self.board = board
        before = (board.content.items, board.content.texts)
        shadow = (opacity: view.layer.shadowOpacity, radius: view.layer.shadowRadius, offset: view.layer.shadowOffset)
        super.init()
        lines.fillColor = UIColor.clear.cgColor
        lines.zPosition = 20
        board.overWorld.layer.addSublayer(lines)
        view.layer.zPosition = 10
        CardMove.animate(0.16) { self.raised() }
        tick.prepare()
        let l = CADisplayLink(target: self, selector: #selector(frame(_:)))
        l.add(to: .main, forMode: .common)
        link = l
    }

    static func animate(_ seconds: Double, _ change: @escaping () -> Void, done: (() -> Void)? = nil) {
        if UIAccessibility.isReduceMotionEnabled { change(); done?(); return }
        UIView.animate(withDuration: seconds, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut], animations: change) { _ in done?() }
    }

    func raised() {
        view.transform = CardMove.grown
        view.layer.shadowOpacity = min(0.5, shadow.opacity + 0.2)
        view.layer.shadowRadius = 18
        view.layer.shadowOffset = CGSize(width: 0, height: 12)
    }

    /// At its own size, as it is laid out.
    func flat() { view.transform = .identity }

    func place(at p: CGPoint) {
        let s: CGSize = view.bounds.size
        view.center = CGPoint(x: p.x + s.width / 2, y: p.y + s.height / 2)
    }

    func felt() {
        tick.selectionChanged()
        tick.prepare()
    }

    @objc private func frame(_ l: CADisplayLink) {
        guard let board else { l.invalidate(); return }
        board.scrollUnderCard(sixtieths: (l.targetTimestamp - l.timestamp) * 60)
    }

    /// Let go: down onto the board again. The card is laid out where it stays before this.
    func end() {
        link?.invalidate()
        link = nil
        let v: UIView = view, was = shadow, lines = lines
        // (at its own size already, so nothing that lays it out from here on meets the bigger one)
        if !UIAccessibility.isReduceMotionEnabled { v.transform = CardMove.grown }
        CardMove.animate(0.18, {
            v.transform = .identity
            v.layer.shadowOpacity = was.opacity
            v.layer.shadowRadius = was.radius
            v.layer.shadowOffset = was.offset
        }, done: { v.layer.zPosition = 0 })
        if TestHooks.keepsCardLines {
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { lines.removeFromSuperlayer() }
        } else {
            lines.removeFromSuperlayer()
        }
    }
}

extension BoardController {
    // MARK: a card in the hand

    /// Whether a finger landing here may pick a card up: one that would draw, scroll or join a link never does.
    func cardLifts(_ touch: UITouch) -> Bool {
        guard !readOnly, !palmQuiet, writing == nil, !links.mode, cards.move == nil, moverDrag == nil,
              touch.majorRadius <= BoardController.palmRadius, BoardTools.shared.tool != .space else { return false }
        if canvas.drawingGestureRecognizer.isEnabled, canvas.drawingPolicy == .anyInput { return false }
        return liftedCard(at: touch.location(in: canvas)) != nil
    }

    /// The card at a point of the canvas, when nothing lies over it.
    private func liftedCard(at p: CGPoint) -> BoardItem? {
        let z: CGFloat = canvas.zoomScale
        let q = CGPoint(x: p.x / z - offset.x, y: p.y / z - offset.y)
        guard !overSectionTitle(q), !onArrowDot(q), let it = hitItem(q, pdf: false), BoardCards.isCard(it) || BoardOnBoard.isBoard(it) else { return nil }
        return it
    }

    @objc func cardLifted(_ g: CardLiftGesture) {
        switch g.state {
        case .began:
            guard let it = liftedCard(at: g.first) else { return }
            let z: CGFloat = canvas.zoomScale
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            beginCardMove(it, grab: CGPoint(x: g.first.x / z - offset.x, y: g.first.y / z - offset.y), finger: g.location(in: view))
        case .changed: moveCard(to: g.location(in: view))
        case .ended: endCardMove(keep: true)
        default: endCardMove(keep: false)
        }
    }

    /// `grab`: board units; `finger`: in the board's view.
    func beginCardMove(_ it: BoardItem, grab: CGPoint, finger: CGPoint) {
        guard !readOnly, cards.move == nil, let v = itemViews[it.id] else { return }
        if selected != it.id { selected = it.id }
        cards.move = CardMove(it, view: v, grab: grab, finger: finger, board: self)
        beginLanding(landingThings(items: [it.id]), moving: [it.id])
        moveCard(to: finger)
    }

    func moveCard(to finger: CGPoint) {
        guard let m = cards.move, let i = content.items.firstIndex(where: { $0.id == m.id }) else { return }
        m.finger = finger
        let z: CGFloat = max(canvas.zoomScale, 0.1)
        let c: CGPoint = canvas.convert(finger, from: view)
        let size: CGSize = box(of: m.start).size
        var x: Double = m.start.x + Double(c.x / z - offset.x - m.grab.x)
        var y: Double = m.start.y + Double(c.y / z - offset.y - m.grab.y)
        let others: [BoardCards.Box] = m.others ?? cardNeighbours(of: m.id)
        m.others = others
        let mine = BoardCards.Box(x: x, y: y, w: Double(size.width), h: Double(size.height))
        let s = BoardCards.snap(mine, to: others, reach: Double(7 / z))
        x += s.dx
        y += s.dy
        content.items[i] = content.items[i].with("x", .number(x)).with("y", .number(y))
        let at = CGPoint(x: CGFloat(x) + offset.x, y: CGFloat(y) + offset.y)
        let was: [BoardCards.Guide] = m.guides
        m.guides = s.guides
        // onto a line, or off one: a short ease instead of a jump
        if BoardCards.linesUp(s.guides, since: was) || BoardCards.linesUp(was, since: s.guides) {
            CardMove.animate(0.08, { m.place(at: at) })
        } else {
            m.place(at: at)
        }
        if BoardCards.linesUp(s.guides, since: was) { m.felt() }
        moveLanding(dx: x - m.start.x, dy: y - m.start.y)
        drawCardLines(m)
        arrowsMoved([m.id])
        showSelection()
        paintLinks()
    }

    /// The cards, blocks and pictures near the view: what a card can line up with.
    private func cardNeighbours(of id: String) -> [BoardCards.Box] {
        let v: CGRect = visibleBoard
        let near: CGRect = v.insetBy(dx: -v.width * 0.15, dy: -v.height * 0.15)
        var out: [BoardCards.Box] = []
        for it in content.items where it.id != id && BoardController.setsOut(it) {
            let b: CGRect = box(of: it)
            guard b.width > 0, b.height > 0, near.intersects(b) else { continue }
            out.append(BoardController.cardBox(b))
        }
        return out
    }

    /// Cards, blocks and pictures: what lines up, and what can be set out.
    private static func setsOut(_ it: BoardItem) -> Bool { BoardCards.isCard(it) || it.type == "text" || it.type == "image" || MindMap.isMap(it) || BoardOnBoard.isBoard(it) }
    private static func cardBox(_ r: CGRect) -> BoardCards.Box {
        BoardCards.Box(x: Double(r.minX), y: Double(r.minY), w: Double(r.width), h: Double(r.height))
    }

    private func drawCardLines(_ m: CardMove) {
        let z: CGFloat = max(canvas.zoomScale, 0.1)
        let over: CGFloat = 8 / z
        let path = UIBezierPath()
        for g in m.guides {
            let at = CGFloat(g.at), from = CGFloat(g.from) - over, to = CGFloat(g.to) + over
            if g.vertical {
                path.move(to: CGPoint(x: at + offset.x, y: from + offset.y))
                path.addLine(to: CGPoint(x: at + offset.x, y: to + offset.y))
            } else {
                path.move(to: CGPoint(x: from + offset.x, y: at + offset.y))
                path.addLine(to: CGPoint(x: to + offset.x, y: at + offset.y))
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        m.lines.strokeColor = Kit.ui.accent.resolvedColor(with: traitCollection).cgColor
        m.lines.lineWidth = 1 / z
        m.lines.path = path.cgPath
        CATransaction.commit()
    }

    /// The finger is near an edge of the view: the board scrolls that way, the card staying under the finger. Only towards an edge it has
    /// been moved to, so a card picked up beside one doesn't run off.
    func scrollUnderCard(sixtieths: Double) {
        guard let m = cards.move, m.first != m.finger else { return }
        let foot: CGFloat = view.bounds.height - view.safeAreaInsets.bottom
        var px: Double = BoardCards.edgePush(Double(m.finger.x), from: 0, to: Double(view.bounds.width - cardsListWidth))
        var py: Double = BoardCards.edgePush(Double(m.finger.y), from: Double(topInset), to: Double(foot))
        if px * Double(m.finger.x - m.first.x) <= 0 || abs(m.finger.x - m.first.x) < 12 { px = 0 }
        if py * Double(m.finger.y - m.first.y) <= 0 || abs(m.finger.y - m.first.y) < 12 { py = 0 }
        guard px != 0 || py != 0 else { return }
        let steps: Double = min(4, max(0, sixtieths))
        let now: CGPoint = canvas.contentOffset
        let room: UIEdgeInsets = canvas.adjustedContentInset
        let mostX: CGFloat = max(-room.left, canvas.contentSize.width - canvas.bounds.width + room.right)
        let mostY: CGFloat = max(-room.top, canvas.contentSize.height - canvas.bounds.height + room.bottom)
        let to = CGPoint(x: min(mostX, max(-room.left, now.x + CGFloat(px * steps))), y: min(mostY, max(-room.top, now.y + CGFloat(py * steps))))
        guard to != now else { return }
        canvas.contentOffset = to
        m.others = nil
        moveCard(to: m.finger)
    }

    /// Let go (`keep`), or called off: the card goes back then.
    func endCardMove(keep: Bool) {
        guard let m = cards.move else { return }
        cards.move = nil
        m.flat()
        defer { endLanding(keep: false) } // (called off, or where it was)
        guard let i = content.items.firstIndex(where: { $0.id == m.id }) else { m.end(); return }
        var it: BoardItem = content.items[i]
        if keep {
            let x: Double = BoardCards.landed(it.x, linedUp: m.guides.contains { $0.vertical })
            let y: Double = BoardCards.landed(it.y, linedUp: m.guides.contains { !$0.vertical })
            it = it.with("x", .number(x)).with("y", .number(y))
        } else {
            it = it.with("x", .number(m.start.x)).with("y", .number(m.start.y))
        }
        content.items[i] = it
        rebuildItems()
        m.end()
        guard it.x != m.start.x || it.y != m.start.y else { return }
        growThenUndo { [weak self] in self?.registerItemsUndo(m.before, "Move") }
        changed()
        endLanding(keep: keep)
    }

    /// The board grows if something is near its top or left edge now, then `register` puts the change's Undo step in. Growing drops every
    /// step and puts the ink's back on the next turn of the run loop: the change's own goes in after those, on top.
    func growThenUndo(_ register: @escaping () -> Void) {
        guard growIfNeeded() else { register(); return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let um = self.canvas.undoManager, um.groupingLevel == 0 else { return }
            um.groupsByEvent = false
            um.beginUndoGrouping()
            register()
            um.endUndoGrouping()
            um.groupsByEvent = true
        }
    }

    // MARK: several set out

    /// The cards, blocks and pictures the lasso holds.
    var lassoedToSetOut: [BoardItem] {
        guard !readOnly, let p = currentLassoPick(), p.ours, p.items.count > 1 else { return [] }
        let held = Set(p.items)
        return content.items.filter { held.contains($0.id) && BoardController.setsOut($0) }
    }

    /// The pick in a column, a row or a grid from its own top left; ink attached to a block's words goes with it. The pick stays.
    func setOutLassoed(_ how: BoardCards.Layout) {
        guard moverDrag == nil, let pick = currentLassoPick() else { return }
        if writing != nil { endWriting() }
        let mine: [BoardItem] = lassoedToSetOut
        guard mine.count > 1 else { return }
        let picked: Set<String> = lassoedStrokeIds()
        syncStrokes()
        let strokes: [BoardStroke] = content.strokes
        let items: ([BoardItem], [String: String]) = (content.items, content.texts)
        var boxes: [(id: String, box: BoardCards.Box)] = []
        for it in mine { boxes.append((id: it.id, box: BoardController.cardBox(box(of: it)))) }
        let places: [String: (x: Double, y: Double)] = BoardCards.arrange(boxes, how)
        var went: [String: CGPoint] = [:]
        for b in boxes {
            guard let to = places[b.id], let i = content.items.firstIndex(where: { $0.id == b.id }) else { continue }
            let it: BoardItem = content.items[i]
            let x: Double = BoardCards.landed(it.x + to.x - b.box.x, linedUp: true)
            let y: Double = BoardCards.landed(it.y + to.y - b.box.y, linedUp: true)
            guard x != it.x || y != it.y else { continue }
            content.items[i] = it.with("x", .number(x)).with("y", .number(y))
            went[b.id] = CGPoint(x: it.x - x, y: it.y - y)
        }
        guard !went.isEmpty else { return }
        rebuildItems()
        followInkMarks()
        growThenUndo { [weak self] in self?.registerBoardUndo(strokes: strokes, items: items, "Set out") }
        // the same strokes stay picked (the drawing may have been made again from the files)
        syncStrokes()
        let ids: [String] = ledger.lastIds
        let now: [PKStroke] = canvas.drawing.strokes
        var indices: [Int] = []
        for (i, id) in ids.enumerated() where picked.contains(id) && now.indices.contains(i) { indices.append(i) }
        lassoPick = LassoPick(indices: indices, count: now.count, ours: true, boxes: indices.map { now[$0].renderBounds }, items: pick.items)
        keptBox = nil
        updateContentSize()
        changed()
        showPickBox()
        placeLassoGrips()
        bar.refresh()
        let views: [(view: UIView, by: CGPoint)] = went.compactMap { id, by in itemViews[id].map { (view: $0, by: by) } }
        if !UIAccessibility.isReduceMotionEnabled {
            for v in views { v.view.transform = CGAffineTransform(translationX: v.by.x, y: v.by.y) }
            CardMove.animate(0.2, { for v in views { v.view.transform = .identity } })
        }
        undoToast.show(PenExtras.lassoText("Set out", strokes: 0, items: mine.count), in: view) { [weak self] in
            self?.undo()
            self?.clearLassoPick()
            self?.bar.refresh()
        }
    }
}

extension BoardBar {
    /// Beside the Select row's Delete, for a pick of two or more cards, blocks or pictures.
    func setOutButton(_ b: BoardController) -> UIButton {
        let button: UIButton = textButton("Set out", "square.grid.2x2") {}
        button.menu = UIMenu(title: "", children: BoardCards.Layout.allCases.map { how in
            let a = UIAction(title: how.title, image: UIImage(systemName: how.icon)) { [weak b] _ in b?.setOutLassoed(how) }
            a.accessibilityIdentifier = "set-out-" + how.rawValue
            return a
        })
        button.showsMenuAsPrimaryAction = true
        button.accessibilityIdentifier = "lasso-set-out"
        return button
    }
}

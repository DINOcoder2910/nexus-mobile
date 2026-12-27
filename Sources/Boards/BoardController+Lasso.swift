import UIKit
import PencilKit
import NexusCore

/// The lasso takes typed blocks and what the tutor writes, not only ink (Dec 13, his ask from Dec 2 that slipped: the laptop's Select
/// has taken them since then, desktop/src/board/canvas.ts lassoDrag). PencilKit's own lasso only holds ink, so when a loop holds a
/// block, the tutor's text, a picture or a card the board keeps the pick itself: a dashed box round all of it that a finger or the
/// Pencil drags (blocks, pictures and ink move together, ink attached to a block's words with it), one step of Undo, and Delete in the
/// Select tool's row. Turn and size stay ink-only, as on the laptop. A printout (its pages are written on) and comments stay put.
final class LassoMover: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isHidden = true
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityIdentifier = "lasso-move"
        accessibilityLabel = "Drag to move what is picked"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

extension BoardController {
    /// The items a lasso along `poly` (drawing units) holds, by the middle of their drawn box as on the laptop: typed blocks and the
    /// tutor's (whose box is its words'), pictures, shapes, tool cards, tape. Not a printout, a link or a comment.
    func lassoedItems(_ poly: [SIMD2<Double>]) -> [String] {
        content.items.filter { it in
            guard it.type != "pdf", it.type != "mark", !BoardLinks.isLink(it), !sections.away.contains(it.id) else { return false }
            // (a section by its title's corner: a loop inside it takes what is there, not the section)
            if BoardSections.isSection(it) { return PenExtras.lassoed([SIMD2<Double>(it.x + Double(offset.x), it.y + Double(offset.y))], by: poly) }
            let b = box(of: it).offsetBy(dx: offset.x, dy: offset.y)
            guard !b.isNull, b.width.isFinite, b.height.isFinite else { return false }
            return PenExtras.lassoed(box: (x: Double(b.minX), y: Double(b.minY), w: Double(b.width), h: Double(b.height)), by: poly)
        }.map(\.id)
    }

    /// How many blocks, pictures and cards the pick holds (the Select row's note and its Delete).
    var lassoedItemCount: Int { currentLassoPick()?.items.count ?? 0 }

    /// What the pick holds, ink and items, in drawing units.
    func pickBox(_ p: LassoPick) -> CGRect {
        let s = canvas.drawing.strokes
        var box = CGRect.null
        for i in p.indices where s.indices.contains(i) { box = box.union(s[i].renderBounds) }
        for id in p.items {
            guard let it = content.items.first(where: { $0.id == id }) else { continue }
            box = box.union(self.box(of: it).offsetBy(dx: offset.x, dy: offset.y))
        }
        return box
    }

    /// The selection's box: as last placed while the board scrolls, else worked out now (a full board's strokes are a long list).
    func scrollBox(_ now: () -> CGRect) -> CGRect {
        if scrolling, let keptBox { return keptBox }
        let box = now()
        keptBox = box
        return box
    }

    /// PencilKit's own lasso let go (setting the drawing again does it, as after a restyle): the board's box takes over.
    func dropCanvasLasso() {
        guard canvasHasSelection else { return }
        shifting = true
        canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes)
        shifting = false
    }

    /// The box that drags the board's own pick: over it while the pick stands, gone with it.
    func placeLassoMover() {
        guard !readOnly, let p = currentLassoPick(), p.ours, !p.items.isEmpty || !p.indices.isEmpty else {
            lassoMover.isHidden = true
            return
        }
        let box = scrollBox { pickBox(p) }
        guard !box.isNull, box.width.isFinite, box.height.isFinite else {
            lassoMover.isHidden = true
            return
        }
        let z = canvas.zoomScale
        let r = canvas.convert(CGRect(x: box.minX * z, y: box.minY * z, width: box.width * z, height: box.height * z), to: view)
            .insetBy(dx: -8, dy: -8)
        if lassoMover.superview !== view {
            lassoMover.removeFromSuperview()
            view.addSubview(lassoMover)
            if lassoMover.gestureRecognizers?.isEmpty ?? true {
                let pan = UIPanGestureRecognizer(target: self, action: #selector(moverDragged(_:)))
                pan.maximumNumberOfTouches = 1
                pan.allowedTouchTypes = BoardController.anyTouch
                lassoMover.addGestureRecognizer(pan)
            }
        }
        ensureLassoTap()
        lassoMover.frame = r
        // over the board, under its bar and panels (the grips go over it)
        if lassoMover.superview === view, overWorld.superview === view { view.insertSubview(lassoMover, aboveSubview: overWorld) }
        lassoMover.isHidden = false
    }

    @objc func moverDragged(_ g: UIPanGestureRecognizer) {
        let z = max(canvas.zoomScale, 0.1)
        let t = g.translation(in: view)
        if g.state == .began { beginMove() }
        let to = linedUp(Double(t.x / z), Double(t.y / z))
        let dx = CGFloat(to.dx), dy = CGFloat(to.dy)
        switch g.state {
        case .began:
            break
        case .changed:
            guard moverDrag != nil else { return }
            shiftGroup(dx, dy)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            pickRing.setAffineTransform(CGAffineTransform(translationX: dx, y: dy))
            CATransaction.commit()
            lassoMover.transform = CGAffineTransform(translationX: dx * z, y: dy * z)
        case .ended:
            endMove(dx: Double(dx), dy: Double(dy), keep: true)
        default:
            endMove(dx: 0, dy: 0, keep: false)
        }
    }

    /// The pick lifts (BoardController+GroupMove.swift): a section in it with what it holds.
    func beginMove() {
        guard !readOnly, moverDrag == nil, let p = currentLassoPick(), p.ours else { return }
        if writing != nil { endWriting() }
        syncStrokes()
        let ids: [String] = ledger.lastIds
        let picked = Set(p.indices.compactMap { ids.indices.contains($0) ? ids[$0] : nil })
        let held = sectionHolds(p.items)
        turnGrip.isHidden = true
        sizeGrip.isHidden = true
        let landers: [BoardSections.Thing] = landingThings(items: p.items, strokes: picked)
        liftGroup(items: p.items + held.items.subtracting(p.items).sorted(), strokes: picked.union(held.strokes))
        beginLanding(landers, moving: moverDrag?.ids ?? [])
        beginLineUp(moverDrag?.ids ?? [], from: pickBox(p).offsetBy(dx: -offset.x, dy: -offset.y))
    }

    /// The finger lifted (keep) or the drag was called off: ink and items move together as one step of Undo, or all goes back.
    func endMove(dx: Double, dy: Double, keep: Bool) {
        defer { endLineUp() }
        guard moverDrag != nil else { return }
        let p: LassoPick? = lassoPick
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pickRing.setAffineTransform(.identity)
        CATransaction.commit()
        lassoMover.transform = .identity
        // the same strokes stay picked where they are now (the drawing is made again from the files)
        let ids: [String] = ledger.lastIds
        let picked = Set((p?.indices ?? []).compactMap { ids.indices.contains($0) ? ids[$0] : nil })
        guard let d = dropGroup(dx, dy, keep: keep) else {
            endLanding(keep: false)
            showPickBox()
            placeLassoGrips()
            return
        }
        endLanding(keep: true)
        pickGroup(items: p?.items ?? [], strokes: picked)
        undoToast.show(PenExtras.lassoText("Moved", strokes: d.indices.count, items: d.items.count), in: view) { [weak self] in
            self?.undo()
            self?.clearLassoPick()
            self?.bar.refresh()
        }
    }

    /// Delete in the Select tool's row: the picked ink and items go, their links with them, one step of Undo. (PencilKit's own menu,
    /// with its Delete, is gone once the board holds the pick.)
    func deleteLassoed() {
        guard !readOnly, let p = currentLassoPick() else { return }
        if writing != nil { endWriting() }
        syncStrokes()
        let ids = ledger.lastIds
        let gone = Set(p.indices.compactMap { ids.indices.contains($0) ? ids[$0] : nil })
        removeGroup(items: Set(p.items), strokes: gone)
    }
}

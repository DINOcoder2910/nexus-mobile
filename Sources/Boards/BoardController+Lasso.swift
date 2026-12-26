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

/// A move of the board's own pick under way: the drawing before it, the strokes and items moving, and the picture of the ink.
struct MoverDrag {
    var before: PKDrawing
    var indices: [Int]
    var items: [String]
    /// The ink marks on the moving blocks: their x, y follow (BoardMarks.follow's rule), so the attached ink isn't moved twice.
    var marks: [String]
    var preview: UIImageView?
    var frame: CGRect
}

extension BoardController {
    /// The items a lasso along `poly` (drawing units) holds, by the middle of their drawn box as on the laptop: typed blocks and the
    /// tutor's (whose box is its words'), pictures, shapes, tool cards, tape. Not a printout, a link or a comment.
    func lassoedItems(_ poly: [SIMD2<Double>]) -> [String] {
        content.items.filter { it in
            guard it.type != "pdf", it.type != "mark", !BoardLinks.isLink(it) else { return false }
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
        let dx = t.x / z, dy = t.y / z
        switch g.state {
        case .began:
            beginMove()
        case .changed:
            guard let d = moverDrag else { return }
            let move = CGAffineTransform(translationX: dx, y: dy)
            d.preview?.transform = move
            for id in d.items + d.marks { itemViews[id]?.transform = move }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            pickRing.setAffineTransform(move)
            CATransaction.commit()
            lassoMover.frame = d.frame.offsetBy(dx: t.x, dy: t.y)
        case .ended:
            endMove(dx: Double(dx), dy: Double(dy), keep: true)
        default:
            endMove(dx: 0, dy: 0, keep: false)
        }
    }

    func beginMove() {
        guard !readOnly, moverDrag == nil, let p = currentLassoPick(), p.ours else { return }
        if writing != nil { endWriting() }
        // nothing is saved mid-move (the picked ink is drawn clear while its picture moves): the move saves when it lands
        saveWork?.cancel()
        let before = canvas.drawing
        let items = p.items.filter { id in content.items.contains { $0.id == id } }
        // ink attached to a moving block's words goes with it
        let blocks = Set(items)
        let marks = content.items.filter { BoardMarks.isMark($0) && BoardMarks.kind($0) == "ink" && BoardMarks.on($0).map { blocks.contains($0) } == true }.map(\.id)
        var indices = Set(p.indices)
        if !marks.isEmpty {
            syncStrokes()
            let ids = ledger.lastIds, held = Set(marks)
            for (i, id) in ids.enumerated() where inkMark(ofStroke: id).map { held.contains($0) } == true { indices.insert(i) }
        }
        let picked = indices.sorted().filter { before.strokes.indices.contains($0) }
        var preview: UIImageView?
        if !picked.isEmpty {
            let box = pickedBox(picked, in: before.strokes)
            var hidden = before.strokes
            var ink: [PKStroke] = []
            for i in picked {
                let k = hidden[i]
                ink.append(k)
                hidden[i] = PKStroke(ink: PKInk(k.ink.inkType, color: .clear), path: k.path, transform: k.transform, mask: k.mask)
            }
            if !box.isNull {
                let scale = (traitCollection.displayScale > 0 ? traitCollection.displayScale : 2) * canvas.zoomScale
                var picture = UIImage()
                canvas.traitCollection.performAsCurrent { picture = PKDrawing(strokes: ink).image(from: box, scale: min(scale, 3)) }
                let v = UIImageView(image: picture)
                v.frame = box
                overWorld.addSubview(v)
                preview = v
                shifting = true
                canvas.drawing = PKDrawing(strokes: hidden)
                shifting = false
            }
        }
        turnGrip.isHidden = true
        sizeGrip.isHidden = true
        moverDrag = MoverDrag(before: before, indices: picked, items: items, marks: marks, preview: preview, frame: lassoMover.frame)
    }

    /// The finger lifted (keep) or the drag was called off: ink and items move together as one step of Undo, or all goes back.
    func endMove(dx: Double, dy: Double, keep: Bool) {
        guard let d = moverDrag else { return }
        moverDrag = nil
        d.preview?.removeFromSuperview()
        for id in d.items + d.marks { itemViews[id]?.transform = .identity }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pickRing.setAffineTransform(.identity)
        CATransaction.commit()
        // the ink as it was (its ids are the ledger's), then moved in the files' form so ids and attachments stay
        shifting = true
        canvas.drawing = d.before
        shifting = false
        let mx = dx.rounded(), my = dy.rounded()
        guard keep, mx != 0 || my != 0 else {
            if dirty { changed() }
            showPickBox()
            placeLassoGrips()
            return
        }
        syncStrokes()
        let ids = ledger.lastIds
        let movedIds = Set(d.indices.compactMap { ids.indices.contains($0) ? ids[$0] : nil })
        let beforeStrokes = content.strokes, beforeItems = (content.items, content.texts)
        content.strokes = content.strokes.map { s in
            guard movedIds.contains(s.id) else { return s }
            var s = s
            s.points = s.points.map { p in
                var q = p
                if q.count >= 2 { q[0] = ((q[0] + mx) * 100).rounded() / 100; q[1] = ((q[1] + my) * 100).rounded() / 100 }
                return q
            }
            return s
        }
        let moving = Set(d.items + d.marks)
        content.items = content.items.map { it in
            moving.contains(it.id) ? it.with("x", .number(it.x + mx)).with("y", .number(it.y + my)) : it
        }
        redrawStrokes()
        rebuildItems()
        // moved near the board's top or left edge, the board grows first: growIfNeeded drops every Undo step and puts the ink's
        // back on the next turn of the run loop, so the move's own step goes in after those, on top (else Undo lost the move)
        let was = offset
        growIfNeeded()
        if offset == was {
            registerBoardUndo(strokes: beforeStrokes, items: beforeItems, "Move")
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self, let um = self.canvas.undoManager, um.groupingLevel == 0 else { return }
                um.groupsByEvent = false
                um.beginUndoGrouping()
                self.registerBoardUndo(strokes: beforeStrokes, items: beforeItems, "Move")
                um.endUndoGrouping()
                um.groupsByEvent = true
            }
        }
        // the same strokes stay picked where they are now (the drawing was made again from the files)
        syncStrokes()
        let now = ledger.lastIds, strokes = canvas.drawing.strokes
        let indices = now.indices.filter { movedIds.contains(now[$0]) && strokes.indices.contains($0) }
        lassoPick = LassoPick(indices: indices, count: strokes.count, ours: true, boxes: indices.map { strokes[$0].renderBounds }, items: d.items)
        updateContentSize()
        changed()
        showPickBox()
        placeLassoGrips()
        bar.refresh()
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
        let items = Set(p.items)
        guard !gone.isEmpty || !items.isEmpty else { return }
        let beforeStrokes = content.strokes, beforeItems = (content.items, content.texts)
        content.strokes.removeAll { gone.contains($0.id) }
        content.items.removeAll { it in items.contains(it.id) || items.contains { BoardLinks.side(it, on: $0) != nil } }
        for id in items { content.texts[id] = nil }
        if let s = selected, items.contains(s) { selected = nil }
        redrawStrokes()
        registerBoardUndo(strokes: beforeStrokes, items: beforeItems, "Delete")
        clearLassoPick()
        rebuildItems()
        changed()
        bar.refresh()
        undoToast.show(PenExtras.lassoText("Deleted", strokes: p.indices.count, items: p.items.count), in: view) { [weak self] in
            self?.undo()
            self?.bar.refresh()
        }
    }
}

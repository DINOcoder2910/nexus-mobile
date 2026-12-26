import UIKit
import PencilKit
import NexusCore

/// A group of things on the move, live: blocks, cards, pictures, printouts, whole sections and ink follow the finger as one, and land as
/// one step of Undo. The lasso's box moves with this (BoardController+Lasso.swift) and so does a section (BoardController+Sections.swift).
struct MoverDrag {
    /// the drawing before it
    var before: PKDrawing
    /// the strokes on the canvas that move, by place, and every one that moves, by id (a fold's hidden ink too)
    var indices: [Int]
    var strokes: Set<String>
    var items: [String]
    /// The ink marks on the moving blocks: their x, y follow (BoardMarks.follow's rule), so the attached ink isn't moved twice.
    var marks: [String]
    /// what is drawn of them, and how each stood
    var views: [(view: UIView, was: CGAffineTransform)]
    var ids: Set<String>
    /// how far they are, in board units
    var by = CGPoint.zero
    var preview: UIImageView?
}

extension BoardController {
    /// The strokes attached to the words of these blocks, and the marks that hold them.
    func inkAttached(to blocks: Set<String>) -> (marks: [String], strokes: Set<String>) {
        var marks: [String] = []
        for m in content.items where BoardMarks.isMark(m) && BoardMarks.kind(m) == "ink" {
            if let on = BoardMarks.on(m), blocks.contains(on) { marks.append(m.id) }
        }
        guard !marks.isEmpty else { return ([], []) }
        let held = Set(marks)
        return (marks, Set(content.strokes.filter { s in BoardMarks.strokeMark(s).map { held.contains($0) } == true }.map(\.id)))
    }

    /// Everything that is drawn of an item, for moving it without laying anything out.
    func viewsOf(_ id: String) -> [UIView] {
        if let p = pdfs[id] { return p.pieces }
        if let v = sections.views[id] { return [v.box, v.tab] }
        return itemViews[id].map { [$0] } ?? []
    }

    /// Picks the group up. `strokes`: ids (after `syncStrokes()`); what is attached to a block among `items` comes along by itself.
    func liftGroup(items wanted: [String], strokes: Set<String>) {
        guard !readOnly, moverDrag == nil else { return }
        // nothing is saved mid-move (the picked ink is drawn clear while its picture moves): the move saves when it lands
        saveWork?.cancel()
        let before = canvas.drawing
        let here = Set(content.items.map(\.id))
        var items: [String] = wanted.filter { here.contains($0) }
        // the blocks written on a printout's pages go where it goes
        let sheets = Set(items.filter { pdfs[$0] != nil })
        if !sheets.isEmpty {
            let had = Set(items)
            items += content.items.filter { it in it.type == "text" && !had.contains(it.id) && it.string("on").map { sheets.contains($0) } == true }.map(\.id)
        }
        let blocks = Set(items)
        let along = inkAttached(to: blocks)
        let all: Set<String> = strokes.union(along.strokes)
        var picked: [Int] = []
        if !all.isEmpty { for (i, id) in ledger.lastIds.enumerated() where all.contains(id) && before.strokes.indices.contains(i) { picked.append(i) } }
        let preview: UIImageView? = picked.isEmpty ? nil : liftInk(picked, of: before)
        var views: [(view: UIView, was: CGAffineTransform)] = []
        for id in items { for v in viewsOf(id) { views.append((view: v, was: v.transform)) } }
        // (a comment's bubble stands by its block's words)
        for m in content.items where BoardMarks.isMark(m) {
            guard let on = BoardMarks.on(m), blocks.contains(on), let v = itemViews[m.id] else { continue }
            views.append((view: v, was: v.transform))
        }
        moverDrag = MoverDrag(before: before, indices: picked, strokes: all, items: items, marks: along.marks, views: views,
                              ids: blocks.union(along.marks), preview: preview)
        if preview != nil { focused.ink.isHidden = true } // (its picture has them where they were)
    }

    /// The picked ink's picture over the board, the strokes themselves drawn clear.
    private func liftInk(_ picked: [Int], of before: PKDrawing) -> UIImageView? {
        let box: CGRect = pickedBox(picked, in: before.strokes)
        guard !box.isNull, box.width.isFinite, box.height.isFinite else { return nil }
        var hidden: [PKStroke] = before.strokes
        var ink: [PKStroke] = []
        for i in picked {
            let k = hidden[i]
            ink.append(k)
            hidden[i] = PKStroke(ink: PKInk(k.ink.inkType, color: .clear), path: k.path, transform: k.transform, mask: k.mask)
        }
        let screen: CGFloat = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2
        // (a whole section's ink can be a big picture: never over 4096 a side)
        let scale: CGFloat = min(screen * canvas.zoomScale, 3, 4096 / max(box.width, box.height, 1))
        var picture = UIImage()
        canvas.traitCollection.performAsCurrent { picture = PKDrawing(strokes: ink).image(from: box, scale: scale) }
        let v = UIImageView(image: picture)
        v.frame = box
        overWorld.addSubview(v)
        shifting = true
        canvas.drawing = PKDrawing(strokes: hidden)
        shifting = false
        return v
    }

    /// The group follows the finger; dx, dy in board units.
    func shiftGroup(_ dx: CGFloat, _ dy: CGFloat) {
        guard var d = moverDrag else { return }
        d.by = CGPoint(x: dx, y: dy)
        moverDrag = d
        let move = CGAffineTransform(translationX: dx, y: dy)
        d.preview?.transform = move
        for v in d.views { v.view.transform = v.was.concatenating(move) }
        moveLanding(dx: Double(dx), dy: Double(dy))
        if content.items.contains(where: BoardLinks.isLink) { paintLinks() }
        arrowsMoved(d.ids, ink: d.strokes)
        farTitlesMoved(d.ids)
    }

    /// Let go (`keep`), or called off. What moved, when it did: one step of Undo is in by then.
    @discardableResult
    func dropGroup(_ dx: Double, _ dy: Double, keep: Bool) -> MoverDrag? {
        guard let d = moverDrag else { return nil }
        moverDrag = nil
        defer { focusStale() }
        d.preview?.removeFromSuperview()
        for v in d.views { v.view.transform = v.was }
        // the ink as it was (its ids are the ledger's), then moved in the files' form so ids and attachments stay
        shifting = true
        canvas.drawing = d.before
        shifting = false
        let mx: Double = BoardCards.landed(dx, linedUp: lineUp.going && lineUp.restsX), my: Double = BoardCards.landed(dy, linedUp: lineUp.going && lineUp.restsY)
        guard keep, mx != 0 || my != 0 else {
            if dirty { changed() }
            paintLinks()
            arrowsMoved(d.ids, ink: d.strokes)
            farTitlesMoved(d.ids)
            return nil
        }
        syncStrokes()
        let beforeStrokes = content.strokes, beforeItems = (content.items, content.texts)
        if !d.strokes.isEmpty {
            content.strokes = content.strokes.map { d.strokes.contains($0.id) ? BoardController.moved($0, mx, my) : $0 }
        }
        content.items = content.items.map { it in
            d.ids.contains(it.id) ? it.with("x", .number(it.x + mx)).with("y", .number(it.y + my)) : it
        }
        redrawStrokes()
        rebuildItems()
        growThenUndo { [weak self] in self?.registerBoardUndo(strokes: beforeStrokes, items: beforeItems, "Move") }
        syncStrokes()
        updateContentSize()
        changed()
        return d
    }

    static func moved(_ s: BoardStroke, _ dx: Double, _ dy: Double) -> BoardStroke {
        var s = s
        s.points = s.points.map { p in
            var q = p
            if q.count >= 2 { q[0] = ((q[0] + dx) * 100).rounded() / 100; q[1] = ((q[1] + dy) * 100).rounded() / 100 }
            return q
        }
        return s
    }

    /// The board keeps these picked itself, in the Select tool's box (strokes by id, after `syncStrokes()`).
    func pickGroup(items: [String], strokes: Set<String>) {
        let ids: [String] = ledger.lastIds, now: [PKStroke] = canvas.drawing.strokes
        let indices: [Int] = now.indices.filter { ids.indices.contains($0) && strokes.contains(ids[$0]) }
        lassoPick = LassoPick(indices: indices, count: now.count, ours: true, boxes: indices.map { now[$0].renderBounds }, items: items)
        keptBox = nil
        showPickBox()
        placeLassoGrips()
        bar.refresh()
    }

    /// These go, their links with them: one step of Undo, and a way back in the toast.
    func removeGroup(items: Set<String>, strokes: Set<String>) {
        guard !readOnly, !items.isEmpty || !strokes.isEmpty else { return }
        let beforeStrokes = content.strokes, beforeItems = (content.items, content.texts)
        content.strokes.removeAll { strokes.contains($0.id) }
        content.items.removeAll { it in items.contains(it.id) || items.contains { BoardLinks.side(it, on: $0) != nil } }
        for id in items { content.texts[id] = nil }
        if let s = selected, items.contains(s) { selected = nil }
        redrawStrokes()
        registerBoardUndo(strokes: beforeStrokes, items: beforeItems, "Delete")
        clearLassoPick()
        rebuildItems()
        changed()
        bar.refresh()
        undoToast.show(PenExtras.lassoText("Deleted", strokes: strokes.count, items: items.count), in: view) { [weak self] in
            self?.undo()
            self?.bar.refresh()
        }
    }

    /// Things put somewhere else ease there from where they were (`from`: how far away that is, by item id).
    func glide(_ from: [String: CGPoint]) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        var views: [(view: UIView, was: CGAffineTransform)] = []
        for (id, by) in from {
            for v in viewsOf(id) {
                views.append((view: v, was: v.transform))
                v.transform = v.transform.concatenating(CGAffineTransform(translationX: by.x, y: by.y))
            }
        }
        glideArrows(from, 0.2)
        CardMove.animate(0.2, { for v in views { v.view.transform = v.was } })
    }
}

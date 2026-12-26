import UIKit
import PencilKit
import NexusCore

/// Focus (nexus desktop/src/board/focusview.ts): what is picked and what it is joined to stays clear, the rest fades.
@MainActor
final class FocusOnBoard {
    static let faded: CGFloat = 0.18

    fileprivate(set) var on = false
    fileprivate var picked = Set<String>()
    /// everything that stays clear: things, links and strokes by id
    fileprivate var lit = Set<String>()
    /// the strokes there were when that was worked out: one written since stays clear
    fileprivate var known = Set<String>()
    fileprivate var follows = false
    /// The Pencil is at work: all ink is clear until it rests, so what is being written can be seen.
    fileprivate var writing = false
    /// the ink that stays, drawn clear over the faded canvas, and what of the board that picture is good for
    let ink = UIImageView()
    fileprivate var inkFor: (near: CGRect, whole: CGRect, scale: CGFloat, offset: CGPoint)?
    fileprivate var soon: DispatchWorkItem?

    func has(_ id: String) -> Bool { !on || lit.contains(id) }
}

/// Only how things are shown changes: the canvas as a whole is drawn thinner and the ink that stays is a picture over it, so the
/// strokes, what is saved and Undo know nothing of it. A scroll or a zoom moves that picture with the board and does no more.
extension BoardController {
    func focusAlpha(_ id: String) -> CGFloat { focused.has(id) ? 1 : FocusOnBoard.faded }

    func focusAction() -> UIAction {
        let a = UIAction(title: "Focus", image: UIImage(systemName: "eye"), state: focused.on ? .on : .off) { [weak self] _ in self?.toggleFocus() }
        a.accessibilityIdentifier = "focus-btn"
        return a
    }

    func toggleFocus() {
        if focused.on { endFocus(); return }
        let p: Set<String> = focusPick()
        guard !p.isEmpty else { toast("Select something first, then Focus fades the rest.", hold: 2.4); return }
        focused.on = true
        aimFocus(p)
        bar.refresh()
        refreshExtraButtons()
    }

    func endFocus() {
        guard focused.on else { return }
        let f = focused
        f.on = false
        f.soon?.cancel()
        f.picked = []
        f.lit = []
        f.writing = false
        f.inkFor = nil
        f.ink.isHidden = true
        f.ink.image = nil
        showFocus(soft: true)
        fadeCanvas(1)
        paintLinks()
        bar.refresh()
        refreshExtraButtons()
    }

    /// What is picked now: a thing, or what the lasso holds.
    private func focusPick() -> Set<String> {
        if let id = selected { return [id] }
        guard let p = currentLassoPick() else { return [] }
        syncStrokes()
        return lassoedStrokeIds().union(p.items)
    }

    /// Another thing was picked: the focus goes there. Nothing picked leaves it where it is.
    func focusFollows() {
        guard focused.on, !focused.follows else { return }
        focused.follows = true
        // (after whatever is picking it is done with the board)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.focused.follows = false
            guard self.focused.on, self.focusCanRead else { return }
            let p: Set<String> = self.focusPick()
            if !p.isEmpty, p != self.focused.picked { self.aimFocus(p) }
        }
    }

    /// The canvas holds the board's own ink, whole: not while a group is lifted off it or a stroke is under way.
    private var focusCanRead: Bool { moverDrag == nil && gripDrag == nil && pointDrag == nil && !shifting && !penDown && !zoomingNow }

    private func aimFocus(_ picked: Set<String>) {
        syncStrokes()
        let joins: [(id: String, ends: [String])] = content.items.filter(BoardLinks.isLink).map { l in
            (id: l.id, ends: ["a", "b"].compactMap { l.json[$0]?["on"]?.string })
        }
        var held: [String: Set<String>] = [:]
        var lit: Set<String> = BoardContents.focus(picked, joins: joins, holds: { id in
            if let h = held[id] { return h }
            let h = self.sectionHolds([id])
            held[id] = h.items.union(h.strokes)
            return h.items.union(h.strokes)
        }).all
        lit.formUnion(inkAttached(to: lit).strokes)
        focused.picked = picked
        focused.lit = lit
        focused.known = Set(ledger.lastIds)
        showFocus(soft: true)
        drawFocusInk()
        paintLinks()
    }

    // MARK: things

    /// Everything as faded or clear as it should be; only what differs is touched.
    func showFocus(soft: Bool = false) {
        var change: [(view: UIView, to: CGFloat)] = []
        let open: String? = writing?.id
        if focused.on, let open { focused.lit.insert(open) }
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.14)
        if !soft { CATransaction.setDisableActions(true) }
        for it in content.items where it.id != open { // (the open block's own view is hidden while its editor stands there)
            let to: CGFloat = focusAlpha(BoardMarks.isMark(it) ? BoardMarks.on(it) ?? it.id : it.id)
            if BoardLinks.isLink(it) {
                guard let a = arrows.all[it.id] else { continue }
                if a.layer.opacity != Float(to) { a.layer.opacity = Float(to) }
                if let v = a.label, abs(v.alpha - to) > 0.01 { change.append((view: v, to: to)) }
                continue
            }
            if sections.naming?.id == it.id { continue }
            for v in viewsOf(it.id) where abs(v.alpha - to) > 0.01 { change.append((view: v, to: to)) }
        }
        CATransaction.commit()
        farTitlesFade()
        guard !change.isEmpty else { return }
        let set: () -> Void = { for c in change { c.view.alpha = c.to } }
        if soft, change.count <= 160 { CardMove.animate(0.14, set) } else { set() }
    }

    /// The board was laid out again (rebuildItems): new views fade as the old ones did.
    func focusAgain() {
        guard focused.on else { return }
        showFocus()
        focusStale()
    }

    /// A picture of the board (Share, its thumb) shows everything clear.
    func clearForPicture(_ draw: () -> Void) {
        guard focused.on else { draw(); return }
        focused.on = false
        showFocus()
        draw()
        focused.on = true
        showFocus()
    }

    // MARK: ink

    private func fadeCanvas(_ to: CGFloat) {
        guard abs(canvas.alpha - to) > 0.01 else { return }
        CardMove.animate(0.14, { self.canvas.alpha = to })
    }

    /// The Pencil went down, or up: all ink is clear while he writes, and fades again once he rests.
    func focusPen(down: Bool) {
        guard focused.on else { return }
        if down {
            focused.soon?.cancel()
            focused.writing = true
            focused.ink.isHidden = true
            fadeCanvas(1)
        } else {
            focusSoon(1.2)
        }
    }

    /// The ink may be another by now: its picture is made again once it is quiet.
    func focusStale() {
        if focused.on, !focused.writing { focusSoon(0.3) }
    }

    private func focusSoon(_ after: Double) {
        focused.soon?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.readFocusInk() }
        focused.soon = w
        DispatchQueue.main.asyncAfter(deadline: .now() + after, execute: w)
    }

    private func readFocusInk() {
        guard focused.on else { return }
        guard focusCanRead else { focusSoon(0.3); return }
        syncStrokes()
        let now = Set(ledger.lastIds)
        focused.lit.formUnion(now.subtracting(focused.known))
        focused.known = now
        focused.writing = false
        drawFocusInk()
    }

    private func drawFocusInk() {
        let f = focused
        guard f.on, !f.writing else { return }
        fadeCanvas(FocusOnBoard.faded)
        let ids: [String] = ledger.lastIds, strokes: [PKStroke] = canvas.drawing.strokes
        let mine: [Int] = strokes.indices.filter { ids.indices.contains($0) && f.lit.contains(ids[$0]) }
        let whole: CGRect = pickedBox(mine, in: strokes)
        guard !mine.isEmpty, !whole.isNull, whole.width.isFinite, whole.height.isFinite else {
            f.ink.isHidden = true
            f.inkFor = nil
            return
        }
        // no more of it than round the view, as sharp as the screen shows it
        let v: CGRect = visibleBoard.offsetBy(dx: offset.x, dy: offset.y)
        let near: CGRect = v.insetBy(dx: -v.width / 2, dy: -v.height / 2), r: CGRect = whole.intersection(near)
        let want: CGFloat = focusInkScale
        f.inkFor = (near: near, whole: whole, scale: want, offset: offset)
        guard !r.isNull, r.width > 0, r.height > 0 else { f.ink.isHidden = true; return }
        let scale: CGFloat = min(want, 4096 / max(r.width, r.height, 1))
        var picture = UIImage()
        canvas.traitCollection.performAsCurrent { picture = PKDrawing(strokes: mine.map { strokes[$0] }).image(from: r, scale: scale) }
        f.ink.image = picture
        f.ink.frame = r
        if f.ink.superview == nil { overWorld.insertSubview(f.ink, at: 0) }
        f.ink.isHidden = false
    }

    private var focusInkScale: CGFloat { min((traitCollection.displayScale > 0 ? traitCollection.displayScale : 2) * canvas.zoomScale, 3) }

    /// Each frame of a scroll or a zoom: the picture goes with the board by itself; past its edge, or much closer, it is made again
    /// once the view rests.
    func focusFollowView() {
        guard focused.on, !focused.writing, let p = focused.inkFor else { return }
        if p.offset != offset {
            // (the board grew to the left or the top)
            let by = CGPoint(x: offset.x - p.offset.x, y: offset.y - p.offset.y)
            focused.ink.frame = focused.ink.frame.offsetBy(dx: by.x, dy: by.y)
            focused.inkFor = (near: p.near.offsetBy(dx: by.x, dy: by.y), whole: p.whole.offsetBy(dx: by.x, dy: by.y), scale: p.scale, offset: offset)
            return
        }
        let seen: CGRect = visibleBoard.offsetBy(dx: offset.x, dy: offset.y).intersection(p.whole), want: CGFloat = focusInkScale
        if (!seen.isNull && !p.near.contains(seen)) || want > p.scale * 1.2 || want < p.scale * 0.4 { focusSoon(0.15) }
    }
}

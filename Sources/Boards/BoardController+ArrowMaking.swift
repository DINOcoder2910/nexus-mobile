import UIKit
import NexusCore

/// An arrow being drawn, or a picked one's end being moved to something else.
@MainActor
final class ArrowGoing {
    let from: ArrowHit
    var to: CGPoint
    var over: ArrowHit?
    /// the end being moved, "a" or "b" (the other one stays: `from`)
    let end: (id: String, which: String)?
    /// the board's ink with its boxes, read once: looking for some under the finger costs nothing per stroke that isn't near
    let ink: [ArrowInk]
    let tick = UISelectionFeedbackGenerator()

    init(from: ArrowHit, to: CGPoint, end: (id: String, which: String)? = nil, ink: [ArrowInk]) {
        self.from = from
        self.to = to
        self.end = end
        self.ink = ink
    }
}

struct ArrowInk {
    var id: String
    var box: CGRect
    var points: [[Double]]
}

/// Something an arrow can start or end at.
struct ArrowHit {
    var end: JSONValue
    var box: BoardArrows.Box
}

/// Making an arrow (the laptop's board/arrowtool.ts): Insert › Arrow and a drag from one thing to another (or a tap on each), or a drag
/// from one of the four dots at the sides of the picked thing. Let go on empty board it makes a new block there. A picked arrow's two
/// ends drag to something else the same way.
extension BoardController {
    // MARK: what is under a finger

    private func inkForArrows() -> [ArrowInk] {
        syncStrokes()
        return content.strokes.compactMap { s in
            guard !sections.heldInk.contains(s.id), let b = BoardController.inkBox(s) else { return nil }
            return ArrowInk(id: s.id, box: b, points: s.points)
        }
    }

    /// What an arrow can start or end at: a thing, a section by its title or its edge (its inside is empty board), a spot on a page, ink.
    private func arrowHit(_ p: CGPoint, ink: [ArrowInk]) -> ArrowHit? {
        func whole(_ it: BoardItem, _ r: CGRect) -> ArrowHit { ArrowHit(end: .object([("on", .string(it.id))]), box: BoardController.sectionBox(r)) }
        if let t = sectionTab(at: p) { return whole(t.item, sections.shut.contains(t.item.id) ? tabRect(t.item) : box(of: t.item)) }
        if let it = hitItem(p, pdf: false), it.type != "mark" { return whole(it, box(of: it)) }
        for (id, pdf) in pdfs where !sections.away.contains(id) {
            guard let s = pdf.segments.first(where: { PdfPrintout.rect($0).contains(p) }) else { continue }
            let e: JSONValue = BoardArrows.pageEnd(id, s, x: Double(p.x), y: Double(p.y))
            let x = Double(p.x), y = Double(p.y)
            return ArrowHit(end: e, box: BoardArrows.Box(x - 4, y - 4, x + 4, y + 4))
        }
        let reach: CGFloat = 12 / max(canvas.zoomScale, 0.01)
        for id in sections.order.reversed() where !sections.away.contains(id) && !sections.shut.contains(id) {
            guard let it = sectionItem(id) else { continue }
            let r: CGRect = box(of: it)
            if r.insetBy(dx: -reach, dy: -reach).contains(p), !r.insetBy(dx: reach, dy: reach).contains(p) { return whole(it, r) }
        }
        var best: (id: String, box: CGRect, far: CGFloat)?
        for s in ink where s.box.insetBy(dx: -reach, dy: -reach).contains(p) {
            for q in s.points where q.count >= 2 {
                let far: CGFloat = hypot(CGFloat(q[0]) - p.x, CGFloat(q[1]) - p.y)
                if far < min(reach, best?.far ?? .infinity) { best = (id: s.id, box: s.box, far: far) }
            }
        }
        return best.map { ArrowHit(end: .object([("on", .string($0.id))]), box: BoardController.sectionBox($0.box)) }
    }

    // MARK: Insert › Arrow

    /// The next drag joins two things. Pressed again, or another tool taken, it is called off.
    func insertArrow() {
        guard !readOnly else { toast("This board is read-only"); return }
        if cancelArrowDrawer() { return }
        cancelSectionDrawer()
        view.window?.endEditing(true)
        selected = nil
        clearLassoPick()
        let d = ArrowDrawer(frame: view.bounds)
        d.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        d.onTouch = { [weak self] phase, p in self?.arrowDrawn(phase, p) }
        view.insertSubview(d, aboveSubview: arrows.bar)
        arrows.drawer = d
        toast("Drag from one thing to another, or tap each", hold: 2.5)
    }

    @discardableResult
    func cancelArrowDrawer() -> Bool {
        guard let d = arrows.drawer else { return false }
        d.removeFromSuperview()
        arrows.drawer = nil
        arrows.going = nil
        sketchArrow()
        placeArrowTools()
        return true
    }

    private func arrowDrawn(_ phase: ArrowDrawer.Phase, _ at: CGPoint) {
        guard let d = arrows.drawer else { return }
        let z: CGFloat = max(canvas.zoomScale, 0.01)
        let c: CGPoint = view.convert(at, to: canvas)
        let p = CGPoint(x: c.x / z - offset.x, y: c.y / z - offset.y)
        switch phase {
        case .down:
            d.start = at
            if arrows.going != nil { d.second = true; followArrow(to: p); return }
            d.second = false
            let ink = inkForArrows()
            guard let from = arrowHit(p, ink: ink) else {
                d.start = nil
                toast("Start on something: words, ink, a picture, a section's edge or a spot on a PDF page.", hold: 2.5)
                return
            }
            arrows.going = ArrowGoing(from: from, to: p, ink: ink)
            sketchArrow()
        case .moved:
            followArrow(to: p)
        case .up:
            guard let s = d.start, let g = arrows.going else { return }
            // (a tap on its start: the next one is its end)
            if hypot(at.x - s.x, at.y - s.y) < 10, !d.second {
                g.over = nil
                g.to = p
                toast("Now tap what it goes to", hold: 2)
                return
            }
            followArrow(to: p)
            let over: ArrowHit? = g.over
            let home: Bool = arrowHit(p, ink: g.ink).map { BoardArrows.same($0.end, g.from.end) } ?? false
            cancelArrowDrawer()
            if !home { joinArrow(g.from, over, at: p) }
        case .off:
            cancelArrowDrawer()
        }
    }

    // MARK: from a dot

    /// Whether a drag that started at `p` draws an arrow from a dot or moves a picked arrow's end; nil: it has nothing to do with one.
    func arrowPanShouldBegin(_ p: CGPoint) -> Bool? {
        // (nothing of an arrow moves but its ends: a drag elsewhere scrolls the board)
        let link: Bool = selectedItem.map(BoardLinks.isLink) ?? false
        guard !readOnly, !fingerDraws, !palmQuiet else { return link ? false : nil }
        let at: CGPoint = viewPoint(board: p)
        if let a = arrows.picked.flatMap({ arrows.all[$0] }), let e = a.ends, let sa = a.a, let sb = a.b {
            guard !arrows.dots.isHidden, let ea = a.item.json["a"], let eb = a.item.json["b"] else { return false }
            let p0: CGPoint = viewPoint(board: CGPoint(x: e.p.x, y: e.p.y)), q0: CGPoint = viewPoint(board: CGPoint(x: e.q.x, y: e.q.y))
            let first: CGFloat = hypot(p0.x - at.x, p0.y - at.y), last: CGFloat = hypot(q0.x - at.x, q0.y - at.y)
            guard min(first, last) <= BoxHandles.reach + 2 else { return false }
            let which: String = first < last ? "a" : "b"
            let stays: ArrowHit = first < last ? ArrowHit(end: eb, box: sb.end.box) : ArrowHit(end: ea, box: sa.end.box)
            arrows.going = ArrowGoing(from: stays, to: p, end: (id: a.item.id, which: which), ink: inkForArrows())
            return true
        }
        guard !link, onArrowDot(p), let it = dottedItem else { return link ? false : nil }
        let b: CGRect = sections.shut.contains(it.id) ? tabRect(it) : box(of: it)
        let hit = ArrowHit(end: .object([("on", .string(it.id))]), box: BoardController.sectionBox(b))
        arrows.going = ArrowGoing(from: hit, to: p, ink: inkForArrows())
        return true
    }

    /// Whether a finger is on one of the four dots of the picked thing.
    func onArrowDot(_ p: CGPoint) -> Bool {
        guard !arrows.dots.isHidden, let it = dottedItem else { return false }
        let r: CGRect = dottedBox(it), at: CGPoint = viewPoint(board: p)
        // (the corner that sizes a block, a picture or a card; a section's handles are on its edge, which is never a dot's)
        let corner: BoardArrows.Pt? = BoardSections.isSection(it) || MindMap.isMap(it) ? nil : BoardArrows.Pt(Double(r.maxX + 4), Double(r.maxY + 4))
        return BoardArrows.dot(at: .init(Double(at.x), Double(at.y)), BoardController.sectionBox(r), out: Double(dotsOut(it)),
                               reach: Double(BoxHandles.reach + 2), handle: corner) != nil
    }

    /// The drag of a dot; false when it is something else's.
    func arrowPanned(_ g: UIPanGestureRecognizer) -> Bool {
        guard let going = arrows.going, arrows.drawer == nil else { return false }
        let p: CGPoint = boardPoint(g)
        switch g.state {
        case .began:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            placeArrowTools()
            followArrow(to: p)
        case .changed:
            followArrow(to: p)
        case .ended:
            followArrow(to: p)
            let over: ArrowHit? = going.over
            let home: Bool = arrowHit(p, ink: going.ink).map { BoardArrows.same($0.end, going.from.end) } ?? false
            endGoing()
            if let e = going.end {
                if let over { changeArrow(e.id, "Move arrow") { $0.with(e.which, over.end) } }
            } else if !home {
                joinArrow(going.from, over, at: p)
            }
        default:
            endGoing()
        }
        return true
    }

    private func endGoing() {
        arrows.going = nil
        sketchArrow()
        placeArrowTools()
    }

    private func followArrow(to p: CGPoint) {
        guard let g = arrows.going else { return }
        g.to = p
        let was: JSONValue? = g.over?.end["on"]
        g.over = arrowHit(p, ink: g.ink).flatMap { BoardArrows.same($0.end, g.from.end) ? nil : $0 }
        if let now = g.over?.end["on"], now != was { g.tick.selectionChanged() }
        sketchArrow()
    }

    /// The arrow being drawn, and what it is on, lit.
    private func sketchArrow() {
        let s: ArrowSketch = arrows.sketch
        guard let g = arrows.going else { s.isHidden = true; return }
        s.isHidden = false
        if s.frame.origin != offset { s.frame.origin = offset }
        overWorld.bringSubviewToFront(s)
        let zoom: CGFloat = max(canvas.zoomScale, 0.01), x = Double(g.to.x), y = Double(g.to.y), gap: Double = BoardArrows.gap
        var lit: [CGRect] = [BoardController.rect(g.from.box)]
        if let o = g.over { lit.append(BoardController.rect(o.box)) }
        if g.over == nil, g.from.box.holds(x, y) { s.show(lit, nil, zoom: zoom); return }
        let far = BoardArrows.End(key: "to", box: g.over?.box ?? .init(x - gap, y - gap, x + gap, y + gap))
        let near = BoardArrows.End(key: "from", box: g.from.box)
        let back: Bool = g.end?.which == "a"
        let ends = BoardArrows.ends([(id: "n", a: back ? far : near, b: back ? near : far)])
        s.show(lit, ends["n"].map { BoardArrows.drawn($0, .curve, .end, k: Double(max(1, 1 / zoom))) }, zoom: zoom)
    }

    // MARK: joined

    /// Two things joined, or (`b` nil) one and a new block at `p`, open to type in: both are one step of Undo.
    private func joinArrow(_ a: ArrowHit, _ b: ArrowHit?, at p: CGPoint) {
        guard !readOnly else { return }
        var taken: Set<String> = allIds
        let id: String = BoardFormat.newId(taken: taken)
        taken.insert(id)
        func arrow(_ end: JSONValue) -> BoardItem {
            BoardArrows.item(id: id, a: a.end, b: end, from: a.box, color: newArrowColor, line: newArrowLine, by: deviceName)
        }
        if let b {
            changeItems("Arrow") { $0.items.append(arrow(b.end)) }
            selected = id
            return
        }
        openFold(at: p) // (a step of its own, before the block's)
        let text: String = BoardFormat.newId(taken: taken)
        let at: BoardArrows.Pt = BoardArrows.newAt(a.box, Double(p.x), Double(p.y), w: 240, h: 32)
        let block = BoardItem(id: text, type: "text", x: at.x, y: at.y, fields: [("w", .number(240))])
        let before = (content.items, content.texts)
        content.items += [block, arrow(.object([("on", .string(text))]))]
        content.texts[text] = ""
        rebuildItems()
        growIfNeeded()
        changed()
        edit(block)
        // (left empty, both go again with nothing to undo; typed in, they and the words are one step)
        if let w = writing, w.id == text { w.before = before }
    }
}

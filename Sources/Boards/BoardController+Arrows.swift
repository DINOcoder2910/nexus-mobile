import UIKit
import PencilKit
import NexusCore

/// The board's arrows drawn: a link with `show: arrow` joins two things and follows both. Picking, changing and making one are
/// BoardController+ArrowTools.swift and +ArrowMaking.swift; the look is BoardArrowViews.swift.
extension BoardController {
    func setUpArrows() {
        for v in [arrows.under, arrows.over] {
            v.isUserInteractionEnabled = false
            v.frame = CGRect(origin: offset, size: CGSize(width: 1, height: 1))
        }
        world.insertSubview(arrows.under, aboveSubview: sections.layer)
        world.insertSubview(arrows.over, belowSubview: sections.tabs)
        overWorld.addSubview(arrows.sketch)
        view.insertSubview(arrows.dots, aboveSubview: sections.handles)
        view.insertSubview(arrows.bar, aboveSubview: arrows.dots)
        NotificationCenter.default.addObserver(self, selector: #selector(arrowKeyboard(_:)), name: UIResponder.keyboardWillShowNotification, object: nil)
    }

    func arrowItem(_ id: String?) -> BoardItem? { id.flatMap { arrows.all[$0]?.item } }

    static func rect(_ b: BoardArrows.Box) -> CGRect { CGRect(x: b.x0, y: b.y0, width: b.w, height: b.h) }

    // MARK: where their ends are

    /// Where an end is: its thing, the spot on the page, the ink; for what a folded section hides, the section's title.
    func arrowSpot(_ e: JSONValue, _ find: (String) -> BoardItem?) -> ArrowSpot? {
        guard let on = e["on"]?.string else { return nil }
        let it: BoardItem? = find(on)
        let at: CGRect
        var key: String = on
        if let it {
            if BoardLinks.isLink(it) { return nil }
            if BoardSections.isSection(it) {
                let shut: Bool = sections.shut.contains(on)
                if !sections.away.contains(on) {
                    let r: CGRect = shut ? tabRect(it) : box(of: it)
                    return ArrowSpot(end: .init(key: on, box: BoardController.sectionBox(r)), owner: on, tab: shut)
                }
                at = box(of: it)
            } else if it.type == "pdf", e["page"] != nil {
                guard let p = pdfs[on], let s = BoardArrows.pageSpot(e, p.segments) else { return nil }
                key = s.key
                let r: CGRect = BoardController.rect(s.box)
                if let d = moverDrag, d.ids.contains(on) { at = r.offsetBy(dx: d.by.x, dy: d.by.y) } else { at = r }
            } else {
                at = box(of: it)
            }
        } else {
            guard let r = arrows.ink[on] else { return nil }
            if let d = moverDrag, d.strokes.contains(on) { at = r.offsetBy(dx: d.by.x, dy: d.by.y) } else { at = r }
        }
        guard !at.isNull, at.width.isFinite, at.height.isFinite else { return nil }
        let b: BoardSections.Box = BoardController.sectionBox(at)
        if sections.away.contains(on) || sections.heldInk.contains(on) {
            guard let id = foldOver(on, b, ink: it == nil), let sec = find(id) else { return nil }
            return ArrowSpot(end: .init(key: id, box: BoardController.sectionBox(tabRect(sec))), owner: id, tab: true)
        }
        return ArrowSpot(end: .init(key: key, box: b), owner: on, onto: key != on)
    }

    /// The outermost folded section a thing (or ink) is in: the one whose title shows.
    private func foldOver(_ id: String, _ b: BoardSections.Box, ink: Bool) -> String? {
        let homes = sectionHomes
        var h: String? = ink ? BoardSections.home(of: b, in: sectionThings) : homes[id]
        var out: String?
        while let s = h {
            if sections.shut.contains(s) { out = s }
            h = homes[s]
        }
        return out
    }

    /// The boxes of the ink that arrows end at, from the strokes as last read.
    private func findArrowInk(_ list: [BoardItem], items: [String: BoardItem]) {
        var want = Set<String>()
        for it in list {
            for s in ["a", "b"] { if let on = it.json[s]?["on"]?.string, items[on] == nil { want.insert(on) } }
        }
        arrows.ink = [:]
        guard !want.isEmpty else { return }
        for s in content.strokes where want.contains(s.id) { arrows.ink[s.id] = BoardController.inkBox(s) }
    }

    static func inkBox(_ s: BoardStroke) -> CGRect? {
        var r = CGRect.null
        for p in s.points where p.count >= 2 {
            let w: Double = p.count > 6 ? p[6] : 2
            r = r.union(CGRect(x: p[0] - w / 2, y: p[1] - w / 2, width: w, height: w))
        }
        return r.isNull ? nil : r.insetBy(dx: -3, dy: -3)
    }

    // MARK: drawn

    /// The arrows brought in line with the board (rebuildItems, so on every frame of a plain drag: then only what is dragged is measured).
    func drawArrows() {
        let list: [BoardItem] = content.items.filter(BoardArrows.isArrow)
        guard !list.isEmpty || !arrows.all.isEmpty else { return }
        for v in [arrows.under, arrows.over] where v.frame.origin != offset { v.frame.origin = offset }
        let order: [String] = list.map(\.id)
        let known: Bool = order == arrows.order
        if !known {
            let ids = Set(order)
            for (id, a) in arrows.all where !ids.contains(id) {
                if arrows.naming?.id == id { endArrowNaming(keep: false) }
                a.layer.removeFromSuperlayer()
                a.label?.removeFromSuperview()
                arrows.all[id] = nil
            }
            arrows.order = order
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for it in list {
            let a: ArrowOnBoard = arrows.all[it.id] ?? ArrowOnBoard(it)
            if a.item != it { a.a = nil; a.b = nil }
            a.item = it
            arrows.all[it.id] = a
            if a.layer.superlayer == nil { arrows.under.layer.addSublayer(a.layer) }
            dressArrow(a)
        }
        if known, let d = drag, d.start.type != "pdf" { arrowsMoved([d.id]); return }
        let items: [String: BoardItem] = Dictionary(content.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        if moverDrag == nil { findArrowInk(list, items: items) }
        for a in arrows.all.values { measureArrow(a) { items[$0] } }
        placeArrows()
    }

    private func dressArrow(_ a: ArrowOnBoard) {
        let accent: UIColor = Kit.ui.accent.resolvedColor(with: traitCollection)
        a.dress(dark: paperView.dark, picked: arrows.picked == a.item.id, accent: accent, labels: arrows.over)
    }

    private func measureArrow(_ a: ArrowOnBoard, only: ((String) -> Bool)? = nil, _ find: (String) -> BoardItem?) {
        if let e = a.item.json["a"], a.a.map({ only?($0.owner) ?? true }) ?? true { a.a = arrowSpot(e, find) }
        if let e = a.item.json["b"], a.b.map({ only?($0.owner) ?? true }) ?? true { a.b = arrowSpot(e, find) }
    }

    /// These things are somewhere else, or another size: their arrows follow. `ink`: strokes that move with them.
    func arrowsMoved(_ ids: Set<String>, ink: Set<String> = []) {
        defer { placeArrowTools() }
        guard !arrows.all.isEmpty else { return }
        let find: (String) -> BoardItem? = { id in self.content.items.first { $0.id == id } }
        for a in arrows.all.values { measureArrow(a, only: { ids.contains($0) || ink.contains($0) }, find) }
        placeArrows(live: drag != nil || moverDrag != nil || cards.move != nil || maps.drag != nil)
    }

    /// Everything measured again: things came to another size without the board being laid out again.
    func arrowsAgain() {
        guard !arrows.all.isEmpty else { return }
        let items: [String: BoardItem] = Dictionary(content.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for a in arrows.all.values { measureArrow(a) { items[$0] } }
        placeArrows()
    }

    /// The ends of every arrow that shows, `shifted` by how far its things are from their places.
    private func arrowEnds(shifted: [String: CGPoint] = [:]) -> [String: BoardArrows.Ends] {
        func end(_ s: ArrowSpot) -> BoardArrows.End {
            guard let d = shifted[s.owner] else { return s.end }
            return .init(key: s.end.key, box: s.end.box.moved(Double(d.x), Double(d.y)))
        }
        var shown: [(id: String, a: BoardArrows.End, b: BoardArrows.End)] = []
        for (id, a) in arrows.all {
            if let p = a.a, let q = a.b, p.end.key != q.end.key { shown.append((id: id, a: end(p), b: end(q))) }
        }
        return BoardArrows.ends(shown)
    }

    /// The lines that changed drawn again. `live`: something is dragged, so the other arrows' labels stay where they are.
    func placeArrows(live: Bool = false) {
        guard !arrows.all.isEmpty else { return }
        let ends = arrowEnds()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for (id, a) in arrows.all {
            guard a.run(ends[id], k: arrows.k) else { continue }
            let up: Bool = a.a?.onto == true || a.b?.onto == true
            let home: CALayer = up ? arrows.over.layer : arrows.under.layer
            if a.layer.superlayer !== home {
                a.layer.removeFromSuperlayer()
                if up { home.insertSublayer(a.layer, at: 0) } else { home.addSublayer(a.layer) }
            }
            if live, a.drawn != nil { a.label?.put(at: a.mid, k: arrows.k) }
        }
        if !live { placeArrowLabels() }
    }

    /// The labels off each other.
    private func placeArrowLabels() {
        var all: [BoardArrows.Label] = []
        for id in arrows.order {
            guard let a = arrows.all[id], let v = a.label else { continue }
            guard let d = a.drawn else { v.isHidden = true; continue }
            all.append(.init(id: id, pts: d.pts, mid: d.mid, w: Double(v.bounds.width), h: Double(v.bounds.height)))
        }
        let spots: [String: BoardArrows.Pt] = BoardArrows.labelSpots(all, k: arrows.k)
        for l in all {
            guard let a = arrows.all[l.id], let v = a.label else { continue }
            a.mid = spots[l.id] ?? l.mid
            v.put(at: a.mid, k: arrows.k)
            v.isHidden = arrows.far || spots[l.id] == nil || arrows.naming?.id == l.id
        }
    }

    /// Things ease to new places (glide): their arrows with them. `from`: how far away each was.
    func glideArrows(_ from: [String: CGPoint], _ seconds: Double) {
        guard !arrows.all.isEmpty else { return }
        for (id, e) in arrowEnds(shifted: from) {
            if let a = arrows.all[id], a.ends != e { a.ease(from: e, seconds) }
        }
    }

    /// Scrolled or zoomed: the heads and the words keep a size that can be read.
    func arrowsFollowView() {
        defer { placeArrowTools() }
        guard !arrows.all.isEmpty else { return }
        let z = Double(canvas.zoomScale)
        let k: Double = BoardArrows.keepK(z), far: Bool = z < BoardArrows.labelsFrom
        if abs(sections.k - arrows.tabK) > 0.0005 {
            arrows.tabK = sections.k
            let tabs = Set(arrows.all.values.flatMap { [$0.a, $0.b] }.compactMap { $0?.tab == true ? $0?.owner : nil })
            if !tabs.isEmpty { arrowsMoved(tabs) }
        }
        guard k != arrows.k || far != arrows.far else { return }
        arrows.k = k
        arrows.far = far
        placeArrows()
        placeArrowLabels()
    }

    func sharpenArrows() {
        let screen: CGFloat = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2
        for a in arrows.all.values { a.label?.setRenderScale(screen * max(1, canvas.zoomScale) * CGFloat(arrows.k)) }
    }

    /// Ink was drawn, rubbed out or moved: in a moment, where the ink with arrows on it is now.
    func arrowInkChanged() {
        guard !arrows.ink.isEmpty else { return }
        arrows.inkWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.moverDrag == nil, self.gripDrag == nil else { return }
            self.syncStrokes()
            self.drawArrows()
        }
        arrows.inkWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    /// What goes from the board with a block that was left empty: the arrows to it.
    func goesWith(_ id: String, _ it: BoardItem) -> Bool {
        it.id == id || (BoardArrows.isArrow(it) && BoardLinks.side(it, on: id) != nil)
    }

    // MARK: in a picture

    /// The lines in a picture of the part `rect` of the board (BoardExport), at the board's own size; the rest come with the things.
    func drawArrowLines(_ rect: CGRect, in cg: CGContext, k: CGFloat) {
        guard !arrows.all.isEmpty else { return }
        arrows.k = 1
        arrows.far = false
        arrowsAgain()
        placeArrowLabels()
        for a in arrows.all.values { a.label?.setRenderScale(3) }
        cg.saveGState()
        cg.scaleBy(x: k, y: k)
        cg.translateBy(x: -rect.minX, y: -rect.minY)
        arrows.under.layer.render(in: cg)
        cg.restoreGState()
    }

    func showArrowLines(_ on: Bool) { arrows.under.isHidden = !on }
}

import UIKit
import PencilKit
import NexusCore

/// The sections of one board as drawn (the laptop's board/sectionlayer.ts): tinted boxes under everything but the paper, their titles over
/// the things. What is in each comes from where things lie (NexusCore BoardSections); a folded one hides what is in it, ink too.
@MainActor
final class SectionsOnBoard {
    let layer = UIView(), tabs = UIView()
    var views: [String: (box: SectionBoxView, tab: SectionTabView)] = [:]
    /// the big ones first, as they were last laid over each other
    var order: [String] = []
    /// board units a screen point is worth (1 zoomed in)
    var k: CGFloat = 1
    /// the folded ones, and all that folds hide
    var shut = Set<String>()
    var away = Set<String>()
    /// opened on a board that can't be changed, just to look
    var peeked = Set<String>()
    /// everything shown open (History's film of the board)
    var allOpen = false
    /// lit while something dragged would land in it
    var lit = Set<String>()
    var landing: (things: [BoardSections.Thing], sections: [BoardSections.Thing], was: [String: String], moving: Set<String>)?
    /// each thing's section, until something moves
    var homes: [String: String]?
    /// ink that folds hide: whose, how much in each, and what that was worked out for
    var heldInk = Set<String>()
    var inkCount: [String: Int] = [:]
    var inkKey: String?
    /// only the first look's ink is on the canvas yet (BoardController+Open.swift)
    var inkWaits = false
    /// a finger moving one, or sizing it
    var grab: Grab?
    enum Grab {
        case move
        case size(BoardSections.Edge, from: BoardItem, before: ([BoardItem], [String: String]))
    }
    var lastTap: (id: String, at: TimeInterval)?
    let handles = BoxHandles(frame: .zero)
    let bar = BesideBar(frame: .zero)
    weak var drawer: SectionDrawer?
    /// a title being typed
    var naming: (id: String, field: UITextField)?
    var spoken: [String: SectionSpoken] = [:]
}

extension BoardController {
    func setUpSections() {
        for l in [sections.layer, sections.tabs] { l.isUserInteractionEnabled = false }
        world.insertSubview(sections.layer, at: 0)
        world.insertSubview(sections.tabs, belowSubview: selection)
        view.insertSubview(sections.handles, aboveSubview: overWorld)
        view.insertSubview(sections.bar, aboveSubview: sections.handles)
        NotificationCenter.default.addObserver(self, selector: #selector(sectionKeyboard(_:)), name: UIResponder.keyboardWillShowNotification, object: nil)
    }

    func sectionItem(_ id: String?) -> BoardItem? { id.flatMap { id in content.items.first { $0.id == id && BoardSections.isSection($0) } } }

    static func sectionBox(_ r: CGRect) -> BoardSections.Box { BoardSections.Box(Double(r.minX), Double(r.minY), Double(r.maxX), Double(r.maxY)) }

    /// An item as the rules take it: a printout is the line along its top. Links and comments are nowhere.
    private func sectionThing(_ it: BoardItem) -> BoardSections.Thing? {
        if BoardLinks.isLink(it) || BoardMarks.isMark(it) { return nil }
        if BoardSections.isSection(it) { return BoardSections.Thing(id: it.id, box: BoardSections.box(it), section: true) }
        let b: CGRect = box(of: it)
        guard !b.isNull, b.width.isFinite, b.height.isFinite else { return nil }
        var s: BoardSections.Box = BoardController.sectionBox(b)
        if it.type == "pdf" { s.y1 = s.y0 }
        return BoardSections.Thing(id: it.id, box: s)
    }

    var sectionThings: [BoardSections.Thing] {
        content.items.compactMap { BoardSections.isSection($0) ? sectionThing($0) : nil }
    }

    /// Each thing's section.
    var sectionHomes: [String: String] {
        if let h = sections.homes { return h }
        let h: [String: String] = sections.views.isEmpty ? [:] : BoardSections.homes(content.items.compactMap(sectionThing))
        sections.homes = h
        return h
    }

    /// What the sections among `ids` hold, however deep: things, and ink by id (after `syncStrokes()`).
    func sectionHolds(_ ids: [String]) -> (items: Set<String>, strokes: Set<String>) {
        let mine = Set(ids.filter { sections.views[$0] != nil })
        guard !mine.isEmpty else { return ([], []) }
        let homes = sectionHomes, secs = sectionThings
        var ink = Set<String>()
        for s in content.strokes {
            guard let b = strokeBox(s) else { continue }
            let home: String? = BoardSections.home(of: BoardSections.Box(b.minX, b.minY, b.maxX, b.maxY), in: secs)
            if BoardSections.within(home, mine, homes: homes) { ink.insert(s.id) }
        }
        return (BoardSections.inside(mine, homes: homes), ink)
    }

    // MARK: drawn

    /// The sections brought in line with the board (rebuildItems, so on every frame of a drag: what didn't change is left alone).
    func drawSections() {
        sections.homes = nil
        let list: [BoardItem] = content.items.filter(BoardSections.isSection)
        guard !list.isEmpty || !sections.views.isEmpty else { return }
        let ids = Set(list.map(\.id))
        for (id, v) in sections.views where !ids.contains(id) {
            if sections.naming?.id == id { endNaming(keep: false) }
            v.box.removeFromSuperview()
            v.tab.removeFromSuperview()
            sections.views[id] = nil
        }
        for it in list where sections.views[it.id] == nil {
            let v = (box: SectionBoxView(frame: .zero), tab: SectionTabView(frame: .zero))
            sections.layer.addSubview(v.box)
            sections.tabs.addSubview(v.tab)
            sections.views[it.id] = v
            sections.order = []
        }
        // the smaller over the bigger, as what is in them goes by the smaller
        let order: [String] = list.sorted { (BoardSections.box($0).area, $1.id) > (BoardSections.box($1).area, $0.id) }.map(\.id)
        if order != sections.order {
            sections.order = order
            for id in order {
                guard let v = sections.views[id] else { continue }
                sections.layer.bringSubviewToFront(v.box)
                sections.tabs.bringSubviewToFront(v.tab)
            }
        }
        hideFolded(list)
        for it in list { drawSection(it) }
    }

    func drawSection(_ it: BoardItem) {
        guard let v = sections.views[it.id] else { return }
        let fold: Bool = sections.shut.contains(it.id)
        var count = ""
        if fold {
            let homes = sectionHomes
            count = BoardSections.countWords(things: BoardSections.inside([it.id], homes: homes).count, ink: sections.inkCount[it.id] ?? 0)
        }
        let s = SectionShown(title: BoardSections.title(it), color: BoardSections.color(it), fold: fold, count: count,
                             dark: paperView.dark, picked: selected == it.id, lit: sections.lit.contains(it.id))
        let b: CGRect = box(of: it).offsetBy(dx: offset.x, dy: offset.y)
        if v.box.frame != b { v.box.frame = b }
        v.box.update(s, k: sections.k)
        v.tab.update(s)
        v.tab.place(at: b.origin, width: b.width / sections.k, k: sections.k)
        let hidden: Bool = sections.away.contains(it.id)
        if v.box.isHidden != hidden { v.box.isHidden = hidden; v.tab.isHidden = hidden }
    }

    /// Zoomed: the titles and the lines keep their size on the screen.
    func sectionsFollowView() {
        guard !sections.views.isEmpty else { return }
        let k: CGFloat = max(1, 1 / max(canvas.zoomScale, 0.01))
        if abs(k - sections.k) > 0.0005 {
            sections.k = k
            if moverDrag == nil { for it in content.items where BoardSections.isSection(it) { drawSection(it) } }
        }
        placeSectionTools()
    }

    /// The pick went from or to a section: its line and title say so.
    func sectionPicked(_ was: String?) {
        guard was != selected, !sections.views.isEmpty else { return }
        for id in [was, selected] { if let it = sectionItem(id) { drawSection(it) } }
    }

    /// The boxes in a picture of the part `rect` of the board (BoardExport): at the board's own size, whatever the zoom.
    func drawSectionBoxes(_ rect: CGRect, in cg: CGContext, k: CGFloat) {
        guard !sections.views.isEmpty else { return }
        sections.k = 1
        for it in content.items where BoardSections.isSection(it) { drawSection(it) }
        for v in sections.views.values { v.tab.setRenderScale(3) }
        cg.saveGState()
        cg.scaleBy(x: k, y: k)
        cg.translateBy(x: -(rect.minX + offset.x), y: -(rect.minY + offset.y))
        sections.layer.layer.render(in: cg)
        cg.restoreGState()
    }

    func showSectionBoxes(_ on: Bool) { sections.layer.isHidden = !on }
    func isFoldedAway(_ id: String) -> Bool { sections.away.contains(id) }

    func sharpenSections() {
        let screen: CGFloat = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2
        let s: CGFloat = screen * max(1, canvas.zoomScale)
        for v in sections.views.values { v.tab.setRenderScale(s) }
    }

    // MARK: folded

    private func hideFolded(_ list: [BoardItem]) {
        let shut: Set<String> = sections.allOpen ? [] : Set(list.filter(BoardSections.isFolded).map(\.id)).subtracting(sections.peeked)
        sections.shut = shut
        let was: Set<String> = sections.away
        sections.away = shut.isEmpty ? [] : BoardSections.inside(shut, homes: sectionHomes)
        if !was.isEmpty || !sections.away.isEmpty { setAway(sections.away, was: was) }
        hideFoldedInk(list)
    }

    private func setAway(_ away: Set<String>, was: Set<String>) {
        for id in was.subtracting(away) {
            itemViews[id]?.isHidden = false
            for v in pdfs[id]?.pieces ?? [] { v.isHidden = false }
        }
        for id in away {
            itemViews[id]?.isHidden = true
            for v in pdfs[id]?.pieces ?? [] { v.isHidden = true }
        }
        for m in content.items where BoardMarks.isMark(m) {
            guard let on = BoardMarks.on(m), let v = itemViews[m.id] else { continue }
            if away.contains(on) { v.isHidden = true } else if was.contains(on) { v.isHidden = !marksShown }
        }
        if let id = selected, away.contains(id) { selected = nil }
    }

    /// The ink in folded sections comes off the canvas; the ledger keeps it, so every save still writes it (InkConvert.swift heldBack).
    /// Worked out again only when a section changed or the board's ink was put on the canvas anew.
    private func hideFoldedInk(_ list: [BoardItem]) {
        guard !sections.inkWaits, moverDrag == nil, gripDrag == nil else { return }
        if sections.shut.isEmpty, sections.heldInk.isEmpty { sections.inkCount = [:]; sections.inkKey = nil; return }
        var key = sections.shut.sorted().joined(separator: " ")
        for it in list { key += "|\(it.id) \(it.x) \(it.y) \(it.w ?? 0) \(it.h ?? 0)" }
        guard key != sections.inkKey else { return }
        syncStrokes()
        let homes = sectionHomes, secs = sectionThings
        var held = Set<String>()
        var count: [String: Int] = [:]
        if !sections.shut.isEmpty {
            for s in content.strokes {
                guard let b = strokeBox(s) else { continue }
                var h: String? = BoardSections.home(of: BoardSections.Box(b.minX, b.minY, b.maxX, b.maxY), in: secs)
                while let at = h {
                    if sections.shut.contains(at) { held.insert(s.id); count[at, default: 0] += 1 }
                    h = homes[at]
                }
            }
        }
        sections.inkCount = count
        if held != sections.heldInk {
            sections.heldInk = held
            ledger.heldBack = held
            redrawStrokes()
            // (what the ink was before lacks what was hidden then: putting that back once the fold is open would erase it)
            inkTrail = []
        }
        sections.inkKey = key
    }

    /// The board was read again, its ink with it: what folds hide is worked out anew.
    func sectionsRead(firstLook: Bool) {
        sections.heldInk = []
        sections.inkKey = nil
        sections.inkWaits = firstLook
    }

    /// The folded section over a place opens: what was just put there would be hidden with the rest.
    func openFold(at p: CGPoint) {
        guard !readOnly, !sections.shut.isEmpty,
              let id = BoardSections.folded(atX: Double(p.x), y: Double(p.y), sections: sectionThings, homes: sectionHomes, shut: sections.shut) else { return }
        foldSection(id, false)
    }

    /// Things new on the board that landed in a fold (a block, a picture, a card): it opens. One folded section put with them stays.
    func openFolds(over new: Set<String>) {
        for id in new where sections.away.contains(id) {
            guard let it = content.items.first(where: { $0.id == id }) else { continue }
            let b: CGRect = box(of: it)
            openFold(at: CGPoint(x: b.midX, y: it.type == "pdf" ? b.minY : b.midY))
        }
    }

    // MARK: lit while something is over them

    func landingThings(items: [String], strokes: Set<String> = []) -> [BoardSections.Thing] {
        guard !sections.views.isEmpty else { return [] }
        let mine = Set(items)
        let held: Set<String> = BoardSections.inside(mine.filter { sections.views[$0] != nil }, homes: sectionHomes)
        var out: [BoardSections.Thing] = content.items.filter { mine.contains($0.id) && !held.contains($0.id) }.compactMap(sectionThing)
        for s in content.strokes where strokes.contains(s.id) {
            if let b = strokeBox(s) { out.append(BoardSections.Thing(id: s.id, box: BoardSections.Box(b.minX, b.minY, b.maxX, b.maxY))) }
        }
        return out
    }

    /// These are being dragged, from where they are now; `moving`: everything that goes along.
    func beginLanding(_ things: [BoardSections.Thing], moving: Set<String>) {
        guard !sections.views.isEmpty, !things.isEmpty else { return }
        let secs = sectionThings
        var was: [String: String] = sectionHomes
        for t in things where was[t.id] == nil { was[t.id] = BoardSections.home(of: t.box, section: t.section, in: secs) }
        sections.landing = (things: things, sections: secs, was: was, moving: moving)
    }

    func moveLanding(dx: Double, dy: Double) {
        guard let l = sections.landing else { return }
        light(BoardSections.landing(l.things, dx: dx, dy: dy, sections: l.sections, was: l.was, moving: l.moving))
    }

    /// Let go: a folded one it landed in opens, so it is seen.
    func endLanding(keep: Bool) {
        guard sections.landing != nil else { return }
        let into: Set<String> = sections.lit.intersection(sections.shut)
        sections.landing = nil
        light([])
        if keep { for id in into.sorted() { foldSection(id, false) } }
    }

    private func light(_ ids: Set<String>) {
        let was: Set<String> = sections.lit
        guard ids != was else { return }
        sections.lit = ids
        for id in ids.symmetricDifference(was) { if let it = sectionItem(id) { drawSection(it) } }
    }

    // MARK: with the hand

    /// The finger draws here: it never takes a section.
    var fingerDraws: Bool { canvas.drawingGestureRecognizer.isEnabled && canvas.drawingPolicy == .anyInput }

    /// A title's place on the board; a finger's reach round it is added by `sectionTab(at:)`.
    func tabRect(_ it: BoardItem) -> CGRect {
        guard let v = sections.views[it.id] else { return .null }
        let k: CGFloat = sections.k
        let p: CGPoint = box(of: it).origin
        return CGRect(x: p.x, y: p.y - v.tab.bounds.height * k, width: v.tab.bounds.width * k, height: v.tab.bounds.height * k)
    }

    /// The title a finger is on, and whether it is on its arrow.
    func sectionTab(at p: CGPoint) -> (item: BoardItem, arrow: Bool)? {
        guard !sections.views.isEmpty else { return nil }
        let pt: CGFloat = 1 / max(canvas.zoomScale, 0.01)
        for id in sections.order.reversed() where !sections.away.contains(id) {
            guard let it = sectionItem(id) else { continue }
            let r: CGRect = tabRect(it)
            let reach = CGRect(x: r.minX - 6 * pt, y: r.minY - 12 * pt, width: r.width + 12 * pt, height: r.height + 19 * pt)
            if reach.contains(p) { return (item: it, arrow: p.x < r.minX + 28 * sections.k) }
        }
        return nil
    }

    func overSectionTitle(_ p: CGPoint) -> Bool { !fingerDraws && sectionTab(at: p) != nil }

    /// A tap on a title: its arrow folds it, a second tap in a moment renames it, else it is picked.
    func sectionTapped(_ p: CGPoint) -> Bool {
        guard !fingerDraws || BoardTools.shared.tool == .lasso, let t = sectionTab(at: p) else { return false }
        let id: String = t.item.id
        let now: TimeInterval = CACurrentMediaTime()
        let again: Bool = sections.lastTap.map { $0.id == id && now - $0.at < 0.45 } ?? false
        sections.lastTap = t.arrow ? nil : (id: id, at: now)
        if t.arrow {
            foldSection(id, !sections.shut.contains(id))
        } else {
            if selected != id { selected = id }
            if again { renameSection(id) }
        }
        return true
    }

    /// Whether a drag that started at `p` moves or sizes a section; nil: it has nothing to do with one.
    func sectionPanShouldBegin(_ p: CGPoint) -> Bool? {
        guard !readOnly, !fingerDraws, moverDrag == nil else { return sectionItem(selected) == nil ? nil : false }
        if let it = sectionItem(selected), let e = sections.handles.edge(at: viewPoint(board: p)) {
            sections.grab = .size(e, from: it, before: (content.items, content.texts))
            return true
        }
        if let t = sectionTab(at: p) {
            if selected != t.item.id { selected = t.item.id }
            sections.grab = .move
            return true
        }
        // (its empty inside is the board: it scrolls)
        return sectionItem(selected) == nil ? nil : false
    }

    /// The drag of a title or a handle; false when it is something else's.
    func sectionPanned(_ g: UIPanGestureRecognizer) -> Bool {
        guard let grab = sections.grab else { return false }
        guard let it = sectionItem(selected) else { sections.grab = nil; dropGroup(0, 0, keep: false); return true }
        let z: CGFloat = max(canvas.zoomScale, 0.1)
        let t: CGPoint = g.translation(in: view)
        let dx: CGFloat = t.x / z, dy: CGFloat = t.y / z
        let over: Bool = g.state == .ended || g.state == .cancelled || g.state == .failed
        if over { sections.grab = nil }
        switch grab {
        case .move:
            if g.state == .began {
                liftSection(it)
                beginLineUp(moverDrag?.ids ?? [it.id], from: box(of: it))
            }
            let to = linedUp(Double(dx), Double(dy))
            if !over { shiftGroup(CGFloat(to.dx), CGFloat(to.dy)); placeSectionTools(); return true }
            let moved: MoverDrag? = dropGroup(to.dx, to.dy, keep: g.state == .ended)
            endLineUp()
            endLanding(keep: moved != nil)
            placeSectionTools()
        case .size(let edge, let from, let before):
            guard let i = content.items.firstIndex(where: { $0.id == it.id }) else { endLineUp(); return true }
            if g.state == .began { beginLineUp(sectionHolds([it.id]).items.union([it.id]), from: box(of: from)) }
            let to = linedUp(Double(dx), Double(dy), can: BoardController.sides(edge))
            if over { endLineUp() }
            let b = g.state == .cancelled || g.state == .failed ? BoardSections.box(from) : BoardSections.resized(BoardSections.box(from), edge, to.dx, to.dy)
            content.items[i] = it.with("x", .number(b.x0)).with("y", .number(b.y0)).with("w", .number(b.w)).with("h", .number(b.h))
            if !over { drawSection(content.items[i]); placeSectionTools(); arrowsMoved([it.id]); return true }
            rebuildItems()
            guard b != BoardSections.box(from) else { return true }
            growThenUndo { [weak self] in self?.registerItemsUndo(before, "Resize") }
            changed()
        }
        return true
    }

    private func liftSection(_ it: BoardItem) {
        if writing != nil { endWriting() }
        syncStrokes()
        let held = sectionHolds([it.id])
        let me: [BoardSections.Thing] = landingThings(items: [it.id])
        liftGroup(items: [it.id] + held.items.sorted(), strokes: held.strokes)
        beginLanding(me, moving: moverDrag?.ids ?? [])
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

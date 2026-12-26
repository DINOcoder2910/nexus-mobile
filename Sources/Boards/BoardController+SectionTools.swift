import UIKit
import PencilKit
import NexusCore

/// What can be done with a section: made (dragged out, or put round what the lasso holds), named, coloured, folded, tidied, taken away.
/// Each is one step of Undo. The bar beside the picked one and its touch and hold menu say the same.
extension BoardController {
    /// the colour a new one takes: the last one picked, blue at first ("none" for no colour)
    private static let colorKey = "board.sectionColor"
    private var newSectionColor: CardColor? {
        let kept: String = UserDefaults.standard.string(forKey: BoardController.colorKey) ?? "blue"
        return CardColor(rawValue: kept)
    }

    /// A change to the items as one step of Undo that also holds when the board has to grow for it.
    private func changeSections(_ name: String, _ body: (inout BoardContent) -> Void) {
        let before = (content.items, content.texts)
        body(&content)
        rebuildItems()
        growThenUndo { [weak self] in self?.registerItemsUndo(before, name) }
        changed()
    }

    private func changeSection(_ id: String, _ name: String, _ f: (BoardItem) -> BoardItem) {
        guard !readOnly, let it = sectionItem(id) else { return }
        let next: BoardItem = f(it)
        guard next.json != it.json else { return }
        changeSections(name) { c in if let i = c.items.firstIndex(where: { $0.id == id }) { c.items[i] = next } }
    }

    // MARK: made

    /// Insert › Section: the next drag is its box. Pressed again, or another tool taken, it is called off.
    func insertSection() {
        guard !readOnly else { toast("This board is read-only"); return }
        if cancelSectionDrawer() { return }
        cancelArrowDrawer()
        view.window?.endEditing(true)
        selected = nil
        clearLassoPick()
        let d = SectionDrawer(frame: view.bounds, color: newSectionColor, dark: boardIsDark)
        d.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        d.onDone = { [weak self, weak d] r in
            d?.removeFromSuperview()
            guard let self, let r else { return }
            let a: CGPoint = self.view.convert(r.origin, to: self.canvas)
            let z: CGFloat = max(self.canvas.zoomScale, 0.01)
            let x = Double(a.x / z - self.offset.x), y = Double(a.y / z - self.offset.y)
            // (a tap: the usual size, no wider than what shows of the board)
            let tapped: Bool = r.width == 0
            let w: Double = tapped ? min(BoardSections.usual.w, Double((self.view.bounds.width - r.minX - 16) / z)) : Double(r.width / z)
            let h: Double = tapped ? BoardSections.usual.h : Double(r.height / z)
            self.addSection(BoardSections.drawn(BoardSections.Box(x, y, x + w, y + h)))
        }
        view.insertSubview(d, aboveSubview: sections.bar)
        sections.drawer = d
        toast("Drag out the section, or tap where it goes")
    }

    @discardableResult
    func cancelSectionDrawer() -> Bool {
        guard let d = sections.drawer else { return false }
        d.removeFromSuperview()
        sections.drawer = nil
        return true
    }

    /// The new one is picked and ready to be named.
    func addSection(_ b: BoardSections.Box) {
        guard !readOnly else { return }
        let it: BoardItem = BoardSections.item(id: BoardFormat.newId(taken: allIds), box: b, color: newSectionColor)
        changeSections("Section") { $0.items.append(it) }
        selected = it.id
        renameSection(it.id)
    }

    /// A section round what the lasso holds.
    func sectionRoundPick() {
        guard !readOnly, moverDrag == nil, let p = currentLassoPick() else { return }
        let r: CGRect = pickBox(p).offsetBy(dx: -offset.x, dy: -offset.y)
        guard !r.isNull, r.width.isFinite, r.height.isFinite else { return }
        let onSections: Bool = p.items.contains { sections.views[$0] != nil }
        dropCanvasLasso()
        clearLassoPick()
        bar.refresh()
        addSection(BoardSections.around(BoardController.sectionBox(r), onSections: onSections))
    }

    // MARK: changed

    func colorSection(_ id: String, _ c: CardColor?) {
        UserDefaults.standard.set(c?.rawValue ?? "none", forKey: BoardController.colorKey)
        changeSection(id, "Colour") { $0.with("color", c.map { .string($0.rawValue) }) }
    }

    func foldSection(_ id: String, _ on: Bool) {
        if readOnly {
            // only to look: nothing is written
            if on { sections.peeked.remove(id) } else { sections.peeked.insert(id) }
            drawSections()
            drawArrows()
            return
        }
        changeSection(id, on ? "Fold" : "Open") { $0.with("fold", on ? .bool(true) : nil) }
    }

    /// What is in it picked by the Select tool, without the section.
    func selectInside(_ id: String) {
        syncStrokes()
        let held = sectionHolds([id])
        guard !held.items.isEmpty || !held.strokes.isEmpty else { toast("There is nothing in this section."); return }
        selected = nil
        if BoardTools.shared.tool != .lasso { selectTool(.lasso) }
        dropCanvasLasso()
        pickGroup(items: content.items.map(\.id).filter(held.items.contains), strokes: held.strokes)
    }

    /// The section goes; its things stay, or go with it.
    func deleteSection(_ id: String, things: Bool) {
        guard !readOnly, sectionItem(id) != nil else { return }
        syncStrokes()
        var items: Set<String> = [id], strokes = Set<String>()
        if things {
            let held = sectionHolds([id])
            items.formUnion(held.items)
            strokes = held.strokes.union(inkAttached(to: held.items).strokes)
            for m in content.items where BoardMarks.isMark(m) { if let on = BoardMarks.on(m), held.items.contains(on) { items.insert(m.id) } }
        }
        removeGroup(items: items, strokes: strokes)
    }

    /// Tidy up: what is in a section laid out in a neat grid, ink with what it lies on, and the section made to fit.
    func tidySection(_ id: String) {
        guard !readOnly, moverDrag == nil, let sec = sectionItem(id) else { return }
        if writing != nil { endWriting() }
        syncStrokes()
        let held = sectionHolds([id]), homes = sectionHomes
        let direct: [BoardItem] = content.items.filter { homes[$0.id] == id }
        var things: [BoardSections.Thing] = []
        for it in direct {
            let r: CGRect = box(of: it)
            guard !r.isNull, r.width.isFinite, r.height.isFinite else { continue }
            var b: BoardSections.Box = BoardController.sectionBox(r)
            // (a section's title stands above it)
            if BoardSections.isSection(it) { b.y0 -= 28 }
            things.append(BoardSections.Thing(id: it.id, box: b))
        }
        // ink on a thing goes with it; the rest is one more thing
        let ink: [BoardStroke] = content.strokes.filter { held.strokes.contains($0.id) }
        var inkOf: [String: String] = [:]
        var loose: [BoardSections.Box] = []
        for s in ink {
            guard let q = strokeBox(s) else { continue }
            let b = BoardSections.Box(q.minX, q.minY, q.maxX, q.maxY), m = b.middle
            let on = things.first { BoardSections.Box($0.box.x0 - 14, $0.box.y0 - 14, $0.box.x1 + 14, $0.box.y1 + 14).holds(m.x, m.y) }
            if let on { inkOf[s.id] = on.id } else { loose.append(b) }
        }
        if let rest = BoardSections.Box.round(loose) { things.append(BoardSections.Thing(id: "ink", box: rest)) }
        guard !things.isEmpty else { toast("There is nothing in this section to tidy."); return }
        let pad: Double = 24
        let grid = BoardSections.tidied(things, x: sec.x + pad, y: sec.y + pad, width: (sec.w ?? 0) - 2 * pad)
        var by: [String: (dx: Double, dy: Double)] = grid.moves
        for it in direct where BoardSections.isSection(it) {
            for i in BoardSections.inside([it.id], homes: homes) { by[i] = grid.moves[it.id] }
        }
        func gone(_ key: String?) -> (dx: Double, dy: Double)? {
            guard let key, let d = by[key], d.dx != 0 || d.dy != 0 else { return nil }
            return d
        }
        let w: Double = max(BoardSections.minW, grid.endX + pad - sec.x, direct.isEmpty ? sec.w ?? 0 : 0)
        let h: Double = max(BoardSections.minH, grid.endY + pad - sec.y)
        let beforeStrokes = content.strokes, beforeItems = (content.items, content.texts)
        var from: [String: CGPoint] = [:]
        var any = w != sec.w || h != sec.h
        // (ink attached to a block's words goes with the block, and its mark is told where the words are now)
        var attached: [String: String] = [:]
        for it in direct { for s in inkAttached(to: [it.id]).strokes { attached[s] = it.id } }
        content.items = content.items.map { it in
            if it.id == id { return it.with("w", .number(w)).with("h", .number(h)) }
            let mark: Bool = BoardMarks.isMark(it)
            if mark, BoardMarks.kind(it) != "ink" { return it }
            guard let d = gone(mark ? BoardMarks.on(it) : it.id) else { return it }
            any = true
            if !mark { from[it.id] = CGPoint(x: -d.dx, y: -d.dy) }
            return it.with("x", .number(((it.x + d.dx) * 100).rounded() / 100)).with("y", .number(((it.y + d.dy) * 100).rounded() / 100))
        }
        let mine = held.strokes
        content.strokes = content.strokes.map { s in
            guard mine.contains(s.id) || attached[s.id] != nil, let d = gone(attached[s.id] ?? inkOf[s.id] ?? "ink") else { return s }
            any = true
            return BoardController.moved(s, d.dx, d.dy)
        }
        guard any else { toast("This section is tidy already."); return }
        redrawStrokes()
        rebuildItems()
        growThenUndo { [weak self] in self?.registerBoardUndo(strokes: beforeStrokes, items: beforeItems, "Tidy up") }
        updateContentSize()
        changed()
        glide(from)
    }

    // MARK: its name

    /// Its title typed in place: Done or a tap elsewhere keeps it.
    func renameSection(_ id: String) {
        guard !readOnly, let it = sectionItem(id), let v = sections.views[id], sections.naming?.id != id else { return }
        endNaming(keep: true)
        let f = UITextField(frame: .zero)
        let c: CardColor? = BoardSections.color(it), dark: Bool = paperView.dark
        f.text = it.string("title") ?? ""
        f.font = UIFont.nx(15, .semibold)
        f.textColor = SectionLook.ink(c, dark: dark)
        f.tintColor = Kit.ui.accent
        f.backgroundColor = SectionLook.solid(c, dark: dark)
        f.attributedPlaceholder = NSAttributedString(string: "Name this section", attributes: [.foregroundColor: SectionLook.ink(c, dark: dark).withAlphaComponent(0.65)])
        f.layer.cornerRadius = 8
        f.layer.borderWidth = 1.5
        f.layer.borderColor = Kit.ui.accent.resolvedColor(with: traitCollection).cgColor
        f.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 1))
        f.leftViewMode = .always
        f.clearButtonMode = .whileEditing
        f.returnKeyType = .done
        f.autocapitalizationType = .sentences
        f.accessibilityIdentifier = "section-name"
        f.accessibilityLabel = "Section title"
        f.addAction(UIAction { [weak self] _ in self?.endNaming(keep: true) }, for: .editingDidEndOnExit)
        f.addAction(UIAction { [weak self] _ in self?.endNaming(keep: true) }, for: .editingDidEnd)
        view.insertSubview(f, aboveSubview: sections.bar)
        sections.naming = (id: id, field: f)
        v.tab.naming = true
        placeSectionTools()
        f.becomeFirstResponder()
        f.selectAll(nil)
    }

    func endNaming(keep: Bool) {
        guard let n = sections.naming else { return }
        sections.naming = nil
        let title: String = String((n.field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        n.field.resignFirstResponder()
        n.field.removeFromSuperview()
        sections.views[n.id]?.tab.naming = false
        if keep { changeSection(n.id, "Rename") { title == ($0.string("title") ?? "") ? $0 : $0.with("title", .string(title)) } }
        placeSectionTools()
    }

    /// The keyboard would cover the title being typed: the board comes up under it.
    @objc func sectionKeyboard(_ n: Notification) {
        guard let f = sections.naming?.field, let r = n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect, let w = view.window else { return }
        let top: CGFloat = view.convert(w.convert(r, from: w.screen.coordinateSpace), from: w).minY
        let under: CGFloat = f.frame.maxY + 16 - top
        guard under > 0 else { return }
        canvas.setContentOffset(CGPoint(x: canvas.contentOffset.x, y: canvas.contentOffset.y + under), animated: true)
    }

    // MARK: beside it

    /// The handles, the small bar and the title's field where the picked section is now (each frame of a scroll).
    func placeSectionTools() {
        let s = sections
        guard let it = sectionItem(selected), !readOnly, !s.away.contains(it.id) else {
            if !s.handles.isHidden { s.handles.show(nil) }
            if !s.bar.isHidden { s.bar.hide() }
            if let n = s.naming { placeNameField(n.id, n.field) }
            return
        }
        if let n = s.naming {
            s.handles.show(nil)
            s.bar.hide()
            placeNameField(n.id, n.field)
            return
        }
        let tab: CGRect = screenRect(tabRect(it))
        let fold: Bool = s.shut.contains(it.id)
        let r: CGRect = fold ? tab : screenRect(box(of: it))
        s.handles.show(fold || moverDrag != nil ? nil : r, keepOff: tab)
        guard s.grab == nil, moverDrag == nil else { s.bar.isHidden = true; return }
        let c: CardColor? = BoardSections.color(it)
        s.bar.fill([it.id, c?.rawValue ?? "", fold ? "fold" : ""] as [String]) { self.sectionBarItems(it.id, color: c, fold: fold) }
        let foot: CGFloat = view.safeAreaInsets.bottom + (Device.isPhone ? 76 : 8)
        let room = CGRect(x: 0, y: topInset, width: view.bounds.width, height: view.bounds.height - topInset - foot)
        s.bar.place(beside: r.union(tab), in: room)
    }

    private func placeNameField(_ id: String, _ f: UITextField) {
        guard let it = sectionItem(id) else { return }
        let p: CGPoint = viewPoint(board: box(of: it).origin)
        let w: CGFloat = min(280, view.bounds.width - 24)
        let x: CGFloat = min(max(p.x, 12), view.bounds.width - 12 - w)
        f.frame = CGRect(x: x, y: max(topInset + 6, p.y - 36), width: w, height: 36)
    }

    private func colorMenu(_ id: String, _ now: CardColor?) -> UIMenu {
        let all: [CardColor?] = [nil] + CardColor.allCases.map { Optional($0) }
        return UIMenu(title: "Colour", image: UIImage(systemName: "paintpalette"), children: all.map { c in
            let a = UIAction(title: c?.title ?? "No colour", image: SectionLook.dot(c), state: c == now ? .on : .off) { [weak self] _ in self?.colorSection(id, c) }
            a.accessibilityIdentifier = "section-colour-" + (c?.rawValue ?? "none")
            return a
        })
    }

    private func deleteRows(_ id: String) -> [UIAction] {
        let keep = UIAction(title: "Delete, keep its things", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in self?.deleteSection(id, things: false) }
        keep.accessibilityIdentifier = "section-delete-keep"
        let all = UIAction(title: "Delete with its things", image: UIImage(systemName: "trash.fill"), attributes: .destructive) { [weak self] _ in self?.deleteSection(id, things: true) }
        all.accessibilityIdentifier = "section-delete-all"
        return [keep, all]
    }

    private func sectionBarItems(_ id: String, color: CardColor?, fold: Bool) -> [BesideBar.Item] {
        typealias Item = BesideBar.Item
        var out: [Item] = [
            Item(id: "section-rename", title: "Rename", image: Item.symbol("pencil")) { [weak self] in self?.renameSection(id) },
            Item(id: "section-colour", title: "Colour", image: SectionLook.dot(color, size: 22), menu: colorMenu(id, color)),
            Item(id: "section-fold", title: fold ? "Open" : "Fold", image: Item.symbol(fold ? "chevron.right" : "chevron.down")) { [weak self] in self?.foldSection(id, !fold) },
        ]
        if !fold {
            out.append(Item(id: "section-tidy", title: "Tidy up", image: Item.symbol("square.grid.2x2")) { [weak self] in self?.tidySection(id) })
            out.append(Item(id: "section-inside", title: "Select its things", image: Item.symbol("lasso")) { [weak self] in self?.selectInside(id) })
        }
        out.append(Item(id: "section-delete", title: "Delete", image: Item.symbol("trash"), red: true, menu: UIMenu(children: deleteRows(id))))
        return out
    }

    /// Touch and hold on its title.
    func sectionMenu(_ it: BoardItem) -> [UIMenuElement] {
        let id: String = it.id, fold: Bool = sections.shut.contains(id)
        func row(_ title: String, _ symbol: String, _ run: @escaping (BoardController) -> Void) -> UIAction {
            UIAction(title: title, image: UIImage(systemName: symbol)) { [weak self] _ in if let self { run(self) } }
        }
        let folding: UIAction = row(fold ? "Open" : "Fold", fold ? "chevron.right" : "chevron.down") { $0.foldSection(id, !fold) }
        if readOnly { return [folding] }
        var out: [UIMenuElement] = [row("Rename", "pencil") { $0.renameSection(id) }, colorMenu(id, BoardSections.color(it)), folding]
        if !fold {
            out.append(row("Tidy up", "square.grid.2x2") { $0.tidySection(id) })
            out.append(row("Select its things", "lasso") { $0.selectInside(id) })
        }
        return out + deleteRows(id)
    }

    // MARK: read out

    /// The titles for VoiceOver (and the UI tests), beside the cards' (BoardController+Cards.swift CardsSpoken).
    func sectionSpoken(in container: UIView) -> [SectionSpoken] {
        var now: [String: SectionSpoken] = [:]
        var out: [SectionSpoken] = []
        for id in sections.order where !sections.away.contains(id) && sections.naming?.id != id {
            let e: SectionSpoken = sections.spoken[id] ?? SectionSpoken(accessibilityContainer: container)
            e.board = self
            e.id = id
            now[id] = e
            out.append(e)
        }
        sections.spoken = now
        return out
    }
}

final class SectionSpoken: UIAccessibilityElement {
    weak var board: BoardController?
    var id = ""

    private var shown: SectionShown? { board?.sections.views[id]?.tab.shown }

    override var accessibilityIdentifier: String? { get { "board-section" } set {} }
    override var accessibilityLabel: String? {
        get { shown.map { SectionTabView.words($0.title) } }
        set {}
    }
    override var accessibilityValue: String? {
        get {
            guard let s = shown else { return nil }
            var bits: [String] = ["Section"]
            if let c = s.color { bits.append(c.title) }
            if s.fold { bits += ["Folded", s.count] }
            return bits.joined(separator: ", ")
        }
        set {}
    }
    override var accessibilityTraits: UIAccessibilityTraits {
        get { board?.selected == id ? [.button, .selected] : [.button] }
        set {}
    }
    override var accessibilityFrame: CGRect {
        get {
            guard let board, let it = board.sectionItem(id) else { return .zero }
            return UIAccessibility.convertToScreenCoordinates(board.screenRect(board.tabRect(it)), in: board.view)
        }
        set {}
    }
    override func accessibilityActivate() -> Bool {
        guard let board, board.sectionItem(id) != nil else { return false }
        board.selected = id
        return true
    }
}

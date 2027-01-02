import UIKit
import SwiftUI
import PencilKit
import PhotosUI
import UniformTypeIdentifiers
import NexusCore

/// Fingers on the board (with the Pencil drawing): tap an item to pick it (a tap on empty board does nothing but put the pick down),
/// tap a picked text block to edit it, tap a checkbox to tick it, drag a picked item to move it, drag its corner to resize it, touch
/// and hold anything (a PDF printout or ink too) for its menu. The + menu puts
/// typed text, images, PDF printouts and shapes on the board. Item changes join the Pencil's undo.
extension BoardController: PHPickerViewControllerDelegate, UIDocumentPickerDelegate {
    struct Drag {
        var id: String
        var resize: Bool
        var start: BoardItem
        var startSize: CGSize
        var before: ([BoardItem], [String: String])
    }

    static let direct = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
    /// A touch wider than this (points, UITouch.majorRadius) is a palm, not a fingertip (about 8 to 20)
    static let palmRadius: CGFloat = 38

    func setUpGestures() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.name = "tap"
        tap.allowedTouchTypes = BoardController.direct
        tap.delegate = self
        canvas.addGestureRecognizer(tap)

        let long = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
        long.allowedTouchTypes = BoardController.direct
        long.minimumPressDuration = 0.45
        long.delegate = self
        canvas.addGestureRecognizer(long)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.name = "itemPan"
        pan.allowedTouchTypes = BoardController.direct
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        canvas.addGestureRecognizer(pan)
        canvas.panGestureRecognizer.require(toFail: pan)

        // a card that isn't picked, after a moment's rest (BoardController+CardMove.swift); it fails at once for any other touch
        let lift = CardLiftGesture(target: self, action: #selector(cardLifted(_:)))
        lift.name = "cardLift"
        lift.allowedTouchTypes = BoardController.direct
        lift.delegate = self
        canvas.addGestureRecognizer(lift)
        canvas.panGestureRecognizer.require(toFail: lift)

        hold.delegate = self
        canvas.addGestureRecognizer(hold)

        // takes an empty tap with the Select tool from PencilKit's callout (BoardHoldMenu.swift); does nothing itself
        let quiet = UITapGestureRecognizer()
        quiet.name = "quietTap"
        quiet.allowedTouchTypes = BoardController.anyTouch
        quiet.cancelsTouchesInView = false
        quiet.delegate = self
        canvas.addGestureRecognizer(quiet)
        quietCanvasMenus()
    }

    func boardPoint(_ g: UIGestureRecognizer) -> CGPoint { boardPoint(g.location(in: canvas)) }

    private func boardPoint(_ p: CGPoint) -> CGPoint {
        let z = canvas.zoomScale
        return CGPoint(x: p.x / z - offset.x, y: p.y / z - offset.y)
    }

    /// Where a drag began: where the finger came down. A pan's own translation leaves out the way it went before it was told from a tap,
    /// so a thing moved by it trails the finger, or stays put in a quick drag.
    func panStart(_ g: UIPanGestureRecognizer) -> CGPoint {
        if let panDown { return panDown }
        let t = g.translation(in: canvas), z = canvas.zoomScale, now = boardPoint(g)
        return CGPoint(x: now.x - t.x / z, y: now.y - t.y / z)
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        if g === hold || other === hold { return true }
        // the lasso's tracer only watches
        if g.name == "lassoTrace" || other.name == "lassoTrace" { return true }
        if g.name == "lassoTap" || other.name == "lassoTap" { return true }
        // the quiet tap goes along with the board's own gestures (it only keeps PencilKit's taps from showing their callout)
        if g.name == "quietTap" { return !isCanvasMenuGesture(other) }
        if other.name == "quietTap" { return !isCanvasMenuGesture(g) }
        return false
    }

    /// PencilKit's own taps wait for the Text tool's tap, and for the quiet tap with the Select tool, so its "Select All / Insert
    /// Space" callout never takes those taps.
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        let t = BoardTools.shared.tool
        switch g.name {
        case "textTap": return t == .text && isCanvasMenuGesture(other)
        case "quietTap": return t == .lasso && other is UITapGestureRecognizer && isCanvasMenuGesture(other)
        default: return false
        }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // PencilKit adds some of its taps lazily: turn any new one off before it can see a Text-tool tap
        if g.name == "textTap", BoardTools.shared.tool == .text { quietCanvasMenus() }
        // a resting palm is a big touch: never a tap on the board
        if g.name == "tap", touch.type == .direct, touch.majorRadius > BoardController.palmRadius { return false }
        if g.name == "cardLift" { return cardLifts(touch) }
        if g.name == "itemPan", g.numberOfTouches == 0 { panDown = boardPoint(touch.location(in: canvas)) }
        return true
    }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        if let tool = toolGestureShouldBegin(g) { return tool }
        if g.name == "cardLift" { return !readOnly && !palmQuiet && writing == nil && cards.move == nil }
        guard g.name == "itemPan", let pan = g as? UIPanGestureRecognizer else { return true }
        if links.mode { return linkPanShouldBegin(pan) }
        let z = canvas.zoomScale
        let start = panStart(pan)
        if let arrow = arrowPanShouldBegin(start) { return arrow } // BoardController+ArrowMaking.swift
        if let section = sectionPanShouldBegin(start) { return section } // BoardController+Sections.swift
        guard !readOnly, let id = selected, let it = content.items.first(where: { $0.id == id }) else { return false }
        if MindMap.isMap(it) { return mapPanShouldBegin(at: start) }
        let b = box(of: it)
        if it.type != "pdf", hypot(start.x - (b.maxX + 4 / z), start.y - (b.maxY + 4 / z)) < 24 / z { return true }
        return b.insetBy(dx: -8 / z, dy: -8 / z).contains(start)
    }

    /// The item under a board point, top layer first (typed text, shapes, images, then PDF printouts if asked).
    func hitItem(_ p: CGPoint, pdf: Bool) -> BoardItem? {
        let z = canvas.zoomScale
        let order = ["text": 0, "card": 0, "mindmap": 0, "board": 0, "shape": 1, "image": 2, "tool": 2, "pdf": 3]
        let items = content.items.filter { !BoardLinks.isLink($0) && !BoardSections.isSection($0) && !sections.away.contains($0.id) && (pdf || $0.type != "pdf") }.sorted { (order[$0.type] ?? 9, $1.id) < (order[$1.type] ?? 9, $0.id) }
        // (a mind map is there only where its nodes are: what lies between them stays in reach)
        return items.first { MindMap.isMap($0) ? mapSpot($0, at: p) != nil : box(of: $0).insetBy(dx: -6 / z, dy: -6 / z).contains(p) }
    }

    @objc func tapped(_ g: UITapGestureRecognizer) {
        // a palm landing while the Pencil writes (or as it lifts) ticks, opens and picks nothing
        if palmQuiet { return }
        quietCanvasMenus()
        // a tap away from the block being typed in closes it
        if writing != nil { endWriting(); return }
        let p = boardPoint(g)
        if maps.typing != nil { // away from the node typed in: done, and on to another node when it is on one
            endMapTyping()
            guard let it = hitItem(p, pdf: false), MindMap.isMap(it) else { return }
        }
        if recordingTap(p) { return }
        if redPenTapped(p) { return }
        if links.mode { linkTapped(p); return }
        if sectionTapped(p) { return }
        if arrowTapped(p) { return }
        if cardFootTapped(p) { return }
        guard let it = hitItem(p, pdf: false) else { selected = nil; return }
        tapItem(it, at: p)
    }

    /// A tap on an item (a finger's, or the Text tool's on anything but a block): open a comment, peek under tape, tick a checkbox,
    /// type in a picked block, use a picked tool card, or else pick it.
    func tapItem(_ it: BoardItem, at p: CGPoint) {
        if it.type == "mark" { selected = nil; openMark(it.id); return }
        if it.type == "tape", selected != it.id { togglePeek(it.id); return }
        if let hit = cardChip(at: p, on: it) { CardOpen.open(hit.ref, store: store); return }
        if BoardCards.isCard(it) { tapCard(it, at: p); return }
        if MindMap.isMap(it) { tapMap(it, at: p); return }
        if BoardOnBoard.isBoard(it) { tapBoard(it, at: p); return }
        if it.type == "text", !readOnly {
            if let v = itemViews[it.id] as? TextBlockView,
               let line = v.taskLine(at: CGPoint(x: p.x - it.x, y: p.y - it.y)),
               let md = TextLook.toggleTask(content.texts[shownKey(it.id)] ?? "", line: line) {
                if blockLocked(it.id) { tellLocked(it.id); return }
                let key = shownKey(it.id)
                changeItems("Tick") { $0.texts[key] = md }
                return
            }
            if selected == it.id { beginWriting(it, at: p); return }
        }
        // a picked tool card, tapped again: use it in the Tools panel
        if it.type == "tool", selected == it.id { useToolCard(it.id); return }
        selected = it.id
    }

    /// The card's chip under a point of the board, in a block's or a card's words, and its box on the board.
    func cardChip(at p: CGPoint, on it: BoardItem) -> (ref: String, box: CGRect)? {
        let q = CGPoint(x: p.x - it.x, y: p.y - it.y)
        let hit = (itemViews[it.id] as? TextBlockView)?.card(at: q) ?? cards.views[it.id]?.card(at: q)
        return hit.map { ($0.ref, $0.box.offsetBy(dx: it.x, dy: it.y)) }
    }

    @objc func longPressed(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, writing == nil, !links.mode else { return }
        let p = boardPoint(g)
        if let it = hitItem(p, pdf: false), let hit = cardChip(at: p, on: it) {
            let z = canvas.zoomScale
            CardOpen.look(hit.ref, from: canvas, box: hit.box.offsetBy(dx: offset.x, dy: offset.y).applying(CGAffineTransform(scaleX: z, y: z)), store: store)
            return
        }
        showHoldMenu(g) // BoardHoldMenu.swift
    }

    @objc func panned(_ g: UIPanGestureRecognizer) {
        if links.mode || links.band != nil { linkPanned(g); return }
        if arrowPanned(g) { return }
        if sectionPanned(g) { return }
        if maps.drag != nil || (g.state == .began && selectedMap != nil) { mapPanned(g); return }
        let z = canvas.zoomScale
        switch g.state {
        case .began:
            guard let id = selected, let it = content.items.first(where: { $0.id == id }) else { return }
            let start = panStart(g)
            let b = box(of: it)
            let resize = it.type != "pdf" && hypot(start.x - (b.maxX + 4 / z), start.y - (b.maxY + 4 / z)) < 24 / z
            if !resize, BoardCards.isCard(it) || BoardOnBoard.isBoard(it) { beginCardMove(it, grab: start, finger: g.location(in: view)); return }
            drag = Drag(id: id, resize: resize, start: it, startSize: textSizes[id] ?? b.size, before: (content.items, content.texts))
            if !resize { beginLanding(landingThings(items: [id]), moving: [id]) }
            if !resize || !BoardController.sizedSides(it).isEmpty { beginLineUp(goingWith(it), from: b) }
        case .changed:
            if cards.move != nil { moveCard(to: g.location(in: view)); return }
            guard let d = drag, let i = content.items.firstIndex(where: { $0.id == d.id }) else { return }
            let now = boardPoint(g), from = panStart(g)
            let (dx, dy) = linedUp(Double(now.x - from.x), Double(now.y - from.y), can: d.resize ? BoardController.sizedSides(d.start) : .all)
            content.items[i] = d.resize ? resized(d, dx, dy) : d.start.with("x", .number(d.start.x + dx)).with("y", .number(d.start.y + dy))
            if !d.resize { moveLanding(dx: dx, dy: dy) }
            if !d.resize, d.start.type == "pdf" { movePageBlocks(of: d.id, from: d.before.0, dx: dx, dy: dy) }
            rebuildItems()
        case .ended, .cancelled, .failed:
            if cards.move != nil { endCardMove(keep: g.state == .ended); return }
            guard let d = drag else { return }
            drag = nil
            if let i = content.items.firstIndex(where: { $0.id == d.id }) {
                // the laptop keeps places to 2 decimals; whole units read better
                let it = content.items[i]
                let x: Double = BoardCards.landed(it.x, linedUp: !d.resize && lineUp.restsX), y: Double = BoardCards.landed(it.y, linedUp: !d.resize && lineUp.restsY)
                content.items[i] = it.with("x", .number(x)).with("y", .number(y))
            }
            endLineUp()
            registerItemsUndo(d.before, d.resize ? "Resize" : "Move")
            rebuildItems()
            followInkMarks() // ink attached to the block's words moves with it
            growIfNeeded()
            changed()
            endLanding(keep: g.state == .ended)
        default:
            break
        }
    }

    /// A thing and the blocks written on its pages, which move as it does.
    private func goingWith(_ it: BoardItem) -> Set<String> {
        guard it.type == "pdf" else { return [it.id] }
        return Set(content.items.filter { $0.type == "text" && $0.string("on") == it.id }.map(\.id)).union([it.id])
    }

    func resized(_ d: Drag, _ dx: Double, _ dy: Double) -> BoardItem {
        let it = d.start
        switch it.type {
        case "image":
            let w0 = it.w ?? Double(d.startSize.width), h0 = it.h ?? Double(d.startSize.height)
            let w = max(20, (w0 + dx).rounded())
            return it.with("w", .number(w)).with("h", .number((w * h0 / max(w0, 1)).rounded()))
        case "shape":
            let w0 = it.w ?? 100, h0 = it.h ?? 60
            if it.shape == "line" || it.shape == "arrow" {
                return it.with("w", .number((w0 + dx).rounded())).with("h", .number((h0 + dy).rounded()))
            }
            return it.with("w", .number(max(4, (w0 + dx).rounded()))).with("h", .number(max(4, (h0 + dy).rounded())))
        case "text":
            let w0 = it.w ?? Double(d.startSize.width)
            return it.with("w", .number(max(60, (w0 + dx).rounded())))
        case BoardCards.type:
            return resizedCard(d, dx, dy)
        case BoardOnBoard.type:
            return BoardOnBoard.resized(it, from: (w: Double(d.startSize.width), h: Double(d.startSize.height)), by: dx, dy)
        case "tool":
            let w0 = Double(d.startSize.width), h0 = Double(d.startSize.height)
            return it.with("w", .number(max(ToolCatalog.minW, (w0 + dx).rounded()))).with("h", .number(max(ToolCatalog.minH, (h0 + dy).rounded())))
        default:
            return it
        }
    }

    // MARK: item changes, with undo

    func changeItems(_ name: String, _ body: (inout BoardContent) -> Void) {
        let before = (content.items, content.texts)
        body(&content)
        registerItemsUndo(before, name)
        rebuildItems()
        growIfNeeded()
        changed()
        if !sections.away.isEmpty { openFolds(over: Set(content.items.map(\.id)).subtracting(before.0.map(\.id))) }
    }

    func registerItemsUndo(_ snap: ([BoardItem], [String: String]), _ name: String) {
        guard let um = canvas.undoManager else { return }
        um.registerUndo(withTarget: self) { me in
            let now = (me.content.items, me.content.texts)
            me.content.items = snap.0
            me.content.texts = snap.1
            if let id = me.selected, !snap.0.contains(where: { $0.id == id }) { me.selected = nil }
            me.registerItemsUndo(now, name)
            me.rebuildItems()
            me.changed()
        }
        um.setActionName(name)
    }

    @objc func deleteSelected() {
        guard let id = selected else { return }
        if cards.views[id] != nil { removeCard(id); return }
        if selectedMap != nil { // a node picked in a map: its branch
            endMapTyping()
            if cutNode() || selected != id { return }
        }
        selected = nil
        changeItems("Delete") { c in
            c.items.removeAll { $0.id == id || BoardLinks.side($0, on: id) != nil } // its links go with it
            c.texts[id] = nil
        }
    }

    /// Duplicate (as the laptop's Ctrl+D): a copy of a text box, picture or shape just below and to the right, its words with it,
    /// one Undo step; the copy is selected. A picture's copy shows the same file (Delete never removes a file).
    func duplicateItem(_ id: String) {
        guard !readOnly, let it = content.items.first(where: { $0.id == id }), ["text", "image", "shape", "mindmap"].contains(it.type) else { return }
        let newId: String = BoardFormat.newId(taken: allIds)
        let x: Double = it.x + 24
        let y: Double = it.y + 24
        guard let copy = BoardItem(it.json.setting("id", .string(newId)).setting("x", .number(x)).setting("y", .number(y))) else { return }
        changeItems("Duplicate") { c in
            c.items.append(copy)
            if let words = c.texts[id] { c.texts[newId] = words }
        }
        selected = newId
        if it.isBlank { refreshExtraButtons() }
    }

    @objc func editSelected() {
        if let id = selected, let it = content.items.first(where: { $0.id == id }) { edit(it) }
    }

    /// Typing in a block, in place (BoardController+Writing.swift).
    func edit(_ it: BoardItem) {
        if BoardCards.isCard(it) { openCardEditor(it.id); return }
        if MindMap.isMap(it) { selected = it.id; typeInMap(); return }
        beginWriting(it)
    }

    /// A new block left empty goes away again (as on the laptop).
    func dropIfEmpty(_ id: String) {
        guard let md = content.texts[id], md.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              content.items.contains(where: { $0.id == id }) else { return }
        if selected == id { selected = nil }
        content.items.removeAll { goesWith(id, $0) }
        content.texts[id] = nil
        rebuildItems()
        changed()
    }

    // MARK: inserting

    /// What can be put on the board, in the Insert menu's order; `shape` marks the Shape submenu's rows, `last` what comes after
    /// it (New page). The iPad's menus and the iPhone's Insert sheet (PhoneToolPill) are both made from it.
    struct InsertChoice {
        let title: String
        let symbol: String
        var shape = false
        var last = false
        let run: () -> Void
    }

    func insertChoices() -> [InsertChoice] {
        var out: [InsertChoice] = [
            InsertChoice(title: "Text", symbol: "textformat") { [weak self] in self?.insertText() },
            InsertChoice(title: "Card", symbol: "note.text") { [weak self] in self?.pickCard() },
            InsertChoice(title: "Section", symbol: "square.dashed") { [weak self] in self?.insertSection() },
            InsertChoice(title: "Arrow", symbol: "arrow.triangle.branch") { [weak self] in self?.insertArrow() },
            InsertChoice(title: "Mind map", symbol: "point.3.connected.trianglepath.dotted") { [weak self] in self?.insertMindMap() },
            InsertChoice(title: "Board", symbol: "rectangle.on.rectangle") { [weak self] in self?.insertBoard() },
            InsertChoice(title: "Paste a link", symbol: "link") { [weak self] in self?.pasteLink() },
            InsertChoice(title: "Image…", symbol: "photo") { [weak self] in self?.pickImage() },
            InsertChoice(title: "PDF printout…", symbol: "doc.richtext") { [weak self] in self?.pickPdf() },
        ]
        if ScanCamera.isSupported { // HandoutScan.swift
            out.append(InsertChoice(title: "Scan a handout…", symbol: "doc.viewfinder") { [weak self] in self?.scanHandout() })
        }
        // the question bank (BoardController+Question.swift): the next drag boxes a question into the subject's bank
        out.append(InsertChoice(title: "Mark as question", symbol: "questionmark.circle") { [weak self] in self?.markQuestion() })
        // picture cards (BoardController+PictureCards.swift): the next drag boxes what the cards are about
        out.append(InsertChoice(title: "Picture cards", symbol: "rectangle.on.rectangle.angled") { [weak self] in self?.pictureCards() })
        // blank out (BoardController+Blank.swift): the next drag whites out part of a sheet, to write over
        out.append(InsertChoice(title: "Blank out", symbol: "eraser") { [weak self] in self?.blankOut() })
        for (title, symbol, kind) in [("Rectangle", "rectangle", "rect"), ("Ellipse", "circle", "ellipse"),
                                      ("Line", "line.diagonal", "line"), ("Arrow", "arrow.up.right", "arrow")] {
            out.append(InsertChoice(title: title, symbol: symbol, shape: true) { [weak self] in self?.insertShape(kind) })
        }
        out.append(InsertChoice(title: "New page", symbol: "doc.badge.plus", last: true) { [weak self] in self?.newPage() })
        return out
    }

    func insertMenu() -> UIMenu {
        let all = insertChoices()
        func action(_ c: InsertChoice) -> UIAction { UIAction(title: c.title, image: UIImage(systemName: c.symbol)) { _ in c.run() } }
        let shapes = UIMenu(title: "Shape", image: UIImage(systemName: "square.on.circle"), children: all.filter(\.shape).map(action))
        return UIMenu(children: all.filter { !$0.shape && !$0.last }.map(action) + [shapes] + all.filter(\.last).map(action))
    }

    /// Insert › New page: an empty board beside this one, in the same notebook folder, opened in its place (as on the laptop).
    func newPage() {
        guard !replay else { return }
        saveNow()
        let dir = (path as NSString).deletingLastPathComponent
        let folder = dir.isEmpty ? root : root.appendingPathComponent(dir, isDirectory: true)
        // named by the day ("Sat 5 Dec", "Sat 5 Dec 2"), as the laptop names a new page
        let name = BoardFormat.freeName(Days.pageName(Days.today()), taken: NotebookActions.names(in: folder), suffix: ".board")
        do {
            try FolderAccess.write(folder.appendingPathComponent(name, isDirectory: true).appendingPathComponent("board.json"), BoardFormat.boardJSON())
        } catch {
            toast("No new page: \(error.localizedDescription)")
            return
        }
        let rel = (dir.isEmpty ? "" : dir + "/") + name
        store?.boardsChanged(listChanged: true)
        // the main board changes in place; a board pushed from a link or in the side pane opens over it, with a way back
        let pushed = navigationController.map { $0.viewControllers.first !== self } ?? false
        if (isSidePane || pushed), navigationController != nil {
            openBoard(rel, end: nil)
        } else if let store {
            store.openBoard = .init(path: rel, focus: nil)
        }
    }

    var allIds: Set<String> { Set(content.items.map(\.id)).union(content.strokes.map(\.id)) }

    /// A little above and left of the middle of the screen.
    var insertPoint: CGPoint {
        let v = visibleBoard
        return CGPoint(x: (v.minX + v.width * 0.3).rounded(), y: (v.minY + v.height * 0.3).rounded())
    }

    func insertText() {
        let id = BoardFormat.newId(taken: allIds)
        let p = insertPoint
        let it = BoardItem(id: id, type: "text", x: Double(p.x), y: Double(p.y))
        changeItems("Add text") { c in c.items.append(it); c.texts[id] = "" }
        selected = id
        edit(it)
    }

    /// The pen's colour as saved (light), for a shape added from the menu.
    var currentColor: String {
        let t = BoardTools.shared.tool
        return BoardTools.shared.color(t.inks && t != .highlighter ? t : .pen) + "FF"
    }

    func insertShape(_ kind: String) {
        let id = BoardFormat.newId(taken: allIds)
        let p = insertPoint
        let size: (Double, Double) = kind == "rect" ? (200, 120) : kind == "ellipse" ? (160, 160) : (200, 0)
        let it = BoardItem(id: id, type: "shape", x: Double(p.x), y: Double(p.y), fields: [
            ("shape", .string(kind)), ("w", .number(size.0)), ("h", .number(size.1)), ("color", .string(currentColor)), ("width", .number(3)),
        ])
        changeItems("Add shape") { c in c.items.append(it) }
        selected = id
    }

    func pickImage() {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        present(picker, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider else { return }
        HangWatch.note("board: image picked")
        let done: (BoardImage.Prepared?) -> Void = { [weak self] p in
            DispatchQueue.main.async {
                guard let self else { return }
                guard let p else { self.tell("That image couldn't be read."); return }
                self.insertImage(p)
            }
        }
        // the photo's file, shrunk and encoded away from the main thread (a camera photo is 12 MP or more: decoding and encoding it
        // on the main thread froze the board for a second or more)
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                done(data.flatMap(BoardImage.prepare(data:)))
            }
        } else if provider.canLoadObject(ofClass: UIImage.self) {
            provider.loadObject(ofClass: UIImage.self) { obj, _ in
                done((obj as? UIImage).flatMap(BoardImage.prepare(image:)))
            }
        }
    }

    /// An image (already shrunk and encoded, BoardImage.prepare) saved in the board's files and put on the board.
    func insertImage(_ img: BoardImage.Prepared) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HHmm"
        let filesDir = boardURL.appendingPathComponent("files", isDirectory: true)
        let taken = Set((try? FileManager.default.contentsOfDirectory(atPath: filesDir.path)) ?? [])
        let name = BoardFormat.freeName("image " + f.string(from: Date()), taken: taken, suffix: img.ext)
        do { try FolderAccess.writeData(filesDir.appendingPathComponent(name), img.data) } catch { tell("Couldn't add the image: \(error.localizedDescription)"); return }
        let id = BoardFormat.newId(taken: allIds)
        let p = insertPoint
        let w = min(600, Double(img.size.width)), h = (w * Double(img.size.height) / max(Double(img.size.width), 1)).rounded()
        let it = BoardItem(id: id, type: "image", x: Double(p.x), y: Double(p.y), fields: [
            ("src", .string("files/" + name)), ("w", .number(w.rounded())), ("h", .number(h)),
        ])
        changeItems("Add image") { c in c.items.append(it) }
        selected = id
    }

    func pickPdf() {
        HangWatch.note("board: PDF printout picker asked")
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pdf], asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        present(picker, animated: true)
    }

    /// A PDF printout goes beside the board (as on the laptop), and its pages down the board from the insert point.
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        HangWatch.note("board: PDF picked")
        guard let url = urls.first else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { tell("Couldn't read that PDF."); return }
        addPdfPrintout(data: data, named: url.deletingPathExtension().lastPathComponent, label: "Add PDF")
    }

    /// A PDF (picked, or a scanned handout) saved beside the board under a free name, its pages down the board from the insert point.
    func addPdfPrintout(data: Data, named want: String, label: String) {
        HangWatch.note("board: adding a PDF printout, \(data.count / 1024) KB")
        let dir = boardURL.deletingLastPathComponent()
        let taken = Set((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
        let name = BoardFormat.freeName(want, taken: taken, suffix: ".pdf")
        do { try FolderAccess.writeData(dir.appendingPathComponent(name), data) } catch { tell("Couldn't bring the PDF in: \(error.localizedDescription)"); return }
        let id = BoardFormat.newId(taken: allIds)
        let p = insertPoint
        let it = BoardItem(id: id, type: "pdf", x: Double(p.x), y: Double(p.y), fields: [
            ("src", .string("../" + name)), ("w", .number(BoardFormat.pdfWidth)), ("gap", .number(BoardFormat.pdfGap)),
        ])
        changeItems(label) { c in c.items.append(it) }
    }
}

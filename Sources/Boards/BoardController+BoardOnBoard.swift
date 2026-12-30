import SwiftUI
import UIKit
import NexusCore

/// The boards on this board: their pictures as they are asked for, the bar beside the picked one and the way back.
@MainActor
final class BoardsOnBoard {
    let bar = BesideBar()
    var back: UIButton?
    var observers: [NSObjectProtocol] = []
    var soon: DispatchWorkItem?
    var asks = 0
    var spoken: [String: BoardSpoken] = [:]
    /// which board each was opened from, since the app was started
    static var trail = BoardOnBoard.Trail()

    deinit { for o in observers { NotificationCenter.default.removeObserver(o) } }
}

/// A board on a board (nexus desktop/src/board/boardcard.ts, boardcardbar.tsx; the rules: NexusCore's BoardOnBoard): a tap picks it,
/// the next opens it, and the button with this board's name brings him back. Its picture follows that board as it changes.
extension BoardController {
    func boardItem(_ id: String?) -> BoardItem? {
        guard let id, let it = content.items.first(where: { $0.id == id }), BoardOnBoard.isBoard(it) else { return nil }
        return it
    }
    private func boardView(_ id: String) -> BoardOnBoardView? { itemViews[id] as? BoardOnBoardView }

    // MARK: drawn

    func setUpBoards() {
        guard !replay else { return }
        let nc = NotificationCenter.default
        for name in [NexusStore.wrote, NexusStore.readAgain, BoardController.savedNote, UIApplication.didBecomeActiveNotification] {
            boards.observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let touched: [String]? = n.userInfo?["touched"] as? [String]
                MainActor.assumeIsolated { self?.boardFilesChanged(touched) }
            })
        }
    }

    /// Something was written or came in: the pictures are asked for again, once it is quiet.
    private func boardFilesChanged(_ touched: [String]?) {
        guard isViewLoaded, itemViews.values.contains(where: { $0 is BoardOnBoardView }) else { return }
        if let touched, !touched.isEmpty {
            let mine: [String] = content.items.filter(BoardOnBoard.isBoard).compactMap { BoardOnBoard.target($0, on: path) }
            guard mine.contains(where: { m in touched.contains { $0 == m || $0.hasPrefix(m + "/") || m.hasPrefix($0 + "/") } }) else { return }
        }
        boards.soon?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.lookAtBoards(again: true) }
        boards.soon = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
    }

    func drawBoard(_ it: BoardItem) {
        let v: BoardOnBoardView = boardView(it.id) ?? BoardOnBoardView(frame: .zero)
        if v.superview == nil {
            itemViews[it.id]?.removeFromSuperview()
            textLayer.addSubview(v)
            itemViews[it.id] = v
            v.setRenderScale(canvas.zoomScale)
        }
        let size: CGSize = boardBox(it).size
        v.show(.init(name: BoardOnBoard.name(it.src), color: BoardOnBoard.color(it), dark: paperView.dark, size: size, readOnly: readOnly),
               at: CGPoint(x: it.x + offset.x, y: it.y + offset.y))
    }

    /// The pictures of the boards near the view: read the first time, made again when what they need is another (`again`: also when
    /// their files may have changed).
    func lookAtBoards(again: Bool = false) {
        guard !replay, drag == nil, cards.move == nil, moverDrag == nil else { return }
        let vis: CGRect = visibleBoard
        guard vis.width > 0 else { return }
        let near: CGRect = vis.insetBy(dx: -vis.width / 2, dy: -vis.height / 2)
        let screen: CGFloat = max(1, traitCollection.displayScale)
        for it in content.items where BoardOnBoard.isBoard(it) {
            guard let v = boardView(it.id), let s = v.shown, near.intersects(box(of: it)) else { continue }
            guard let to = BoardOnBoard.target(it, on: path) else { v.take(.gone, nil); continue }
            let size: CGSize = v.pictureSize
            // (sharp for the zoom, in steps, and never more than a screen's worth)
            let step: CGFloat = canvas.zoomScale <= 0.5 ? 0.5 : canvas.zoomScale <= 1.1 ? 1 : 2
            let scale: CGFloat = min(step * screen, 2400 / max(size.width, size.height, 1))
            let key = "\(to)|\(size)|\(scale)|\(s.dark)"
            if !again, v.asked?.key == key { continue }
            boards.asks += 1
            let n: Int = boards.asks, folder: URL = root, dark: Bool = s.dark, had: String? = v.pictureKey
            v.asked = (key, n)
            Task { [weak v] in
                let r = await BoardLooks.shared.look(root: folder, board: to, size: size, scale: scale, dark: dark, had: had)
                guard let v, v.asked?.n == n else { return }
                v.pictureKey = r.key
                switch r.answer {
                case .same: break
                case .gone: v.take(.gone, nil)
                case .bare: v.take(.bare, nil)
                case .picture(let p): v.take(.ready, p)
                }
            }
        }
    }

    func sharpenBoards() {
        for v in itemViews.values { (v as? BoardOnBoardView)?.setRenderScale(canvas.zoomScale) }
        lookAtBoards()
    }

    /// A picture of this board is being drawn (Share, its thumb): light, and never empty.
    func boardsForPicture(_ draw: () -> Void) {
        let all: [BoardItem] = content.items.filter(BoardOnBoard.isBoard)
        for it in all {
            boardView(it.id)?.forPicture(thumb: resolve(it.src).flatMap { UIImage(contentsOfFile: $0.appendingPathComponent(BoardThumb.file).path) })
        }
        draw()
        guard !replay, paperView.dark else { return }
        for it in all { boardView(it.id)?.pictureKey = nil; boardView(it.id)?.asked = nil; drawBoard(it) }
        lookAtBoards()
    }

    // MARK: tapped and opened

    func tapBoard(_ it: BoardItem, at p: CGPoint) {
        if !readOnly, let f = boardView(it.id)?.findBox, f.insetBy(dx: -6, dy: -6).contains(CGPoint(x: p.x - it.x, y: p.y - it.y)) {
            selected = it.id
            findBoard(it.id)
            return
        }
        if selected == it.id { openBoardItem(it.id) } else { selected = it.id }
    }

    /// Into it, with the way back by this board's name. In the side pane, or over a link, the bar has its own way back.
    func openBoardItem(_ id: String) {
        guard let it = boardItem(id) else { return }
        guard let to = BoardOnBoard.target(it, on: path), boardView(id)?.state != .gone else {
            toast(BoardOnBoard.goneWords(BoardOnBoard.name(it.src)), hold: 3)
            return
        }
        guard to != path else { toast("That is this board."); return }
        BoardsOnBoard.trail.opened(to, from: path)
        goToBoard(to)
    }

    /// The board this one was opened from, when it was opened in its place.
    var boardBack: String? {
        guard !replay, !isSidePane, !solving, navigationController?.viewControllers.first === self, let from = BoardsOnBoard.trail.from[path] else { return nil }
        return from
    }

    private func placeBoardBack() {
        guard let from = boardBack else { boards.back?.isHidden = true; return }
        let b: UIButton
        if let had = boards.back { b = had } else {
            var c = UIButton.Configuration.plain()
            c.image = UIImage(systemName: "arrow.uturn.backward", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
            c.imagePadding = 6
            c.title = BoardOnBoard.name(from)
            c.titleLineBreakMode = .byTruncatingTail
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in
                var a = a
                a.font = UIFont.nx(14, .medium)
                return a
            }
            c.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 14)
            c.background.visualEffect = UIBlurEffect(style: .systemThickMaterial)
            c.background.cornerRadius = 22
            c.baseForegroundColor = .label
            b = UIButton(configuration: c, primaryAction: UIAction { [weak self] _ in if let self, let to = self.boardBack { self.goToBoard(to) } })
            b.accessibilityIdentifier = "board-back"
            b.accessibilityLabel = "Back to " + BoardOnBoard.name(from)
            // the swipe from the left edge goes there too, before it closes the board (SwipeBack.swift)
            let mark = SwipeBackMark()
            mark.go = { [weak self] in if let self, let to = self.boardBack { self.goToBoard(to) } }
            b.addSubview(mark)
            view.insertSubview(b, belowSubview: bar)
            boards.back = b
        }
        b.isHidden = false
        let w: CGFloat = min(240, max(44, b.intrinsicContentSize.width))
        let f = CGRect(x: view.safeAreaInsets.left + 10, y: view.bounds.height - bottomInset - 14 - 44, width: w, height: 44)
        if b.frame != f { b.frame = f }
    }

    // MARK: beside it

    /// The small bar and the way back where they are now (each frame of a scroll).
    func placeBoardTools() {
        placeBoardBack()
        let bar: BesideBar = boards.bar
        guard let it = boardItem(selected), drag == nil, cards.move == nil, moverDrag == nil, !sections.away.contains(it.id) else {
            if !bar.isHidden { bar.hide() }
            return
        }
        if bar.superview == nil { view.insertSubview(bar, aboveSubview: overWorld) }
        let id: String = it.id, c: CardColor? = BoardOnBoard.color(it), gone: Bool = boardView(id)?.state == .gone
        bar.fill([id, c?.rawValue ?? "", gone ? "gone" : "", readOnly ? "read" : ""] as [String]) { self.boardBarItems(id, color: c, gone: gone) }
        let b: CGRect = box(of: it), z: CGFloat = canvas.zoomScale, at: CGPoint = viewPoint(board: b.origin)
        let foot: CGFloat = view.safeAreaInsets.bottom + (Device.isPhone ? 76 : 8)
        let room = CGRect(x: 0, y: topInset, width: view.bounds.width, height: view.bounds.height - topInset - foot)
        bar.place(beside: CGRect(x: at.x, y: at.y, width: b.width * z, height: b.height * z), in: room)
    }

    private func boardBarItems(_ id: String, color: CardColor?, gone: Bool) -> [BesideBar.Item] {
        typealias Item = BesideBar.Item
        var out: [Item] = [
            gone ? Item(id: "board-card-find", title: "Find it", image: Item.symbol("magnifyingglass")) { [weak self] in self?.findBoard(id) }
                 : Item(id: "board-card-open", title: "Open", image: Item.symbol("arrow.up.right")) { [weak self] in self?.openBoardItem(id) },
        ]
        if readOnly { return gone ? [] : out }
        out.append(Item(id: "board-card-colour", title: "Colour", image: SectionLook.dot(color, size: 22), menu: boardColours(id, color)))
        out.append(Item(id: "board-card-off", title: "Take it off this board. The board itself stays", image: Item.symbol("trash"), red: true) { [weak self] in
            self?.selected = id
            self?.deleteSelected()
        })
        return out
    }

    private func boardColours(_ id: String, _ now: CardColor?) -> UIMenu {
        let all: [CardColor?] = [nil] + CardColor.allCases.map { Optional($0) }
        return UIMenu(title: "Colour", image: UIImage(systemName: "paintpalette"), children: all.map { c in
            let a = UIAction(title: c?.title ?? "No colour", image: SectionLook.dot(c), state: c == now ? .on : .off) { [weak self] _ in
                self?.changeBoard(id, "Colour") { $0.with("color", c.map { .string($0.rawValue) }) }
            }
            a.accessibilityIdentifier = "board-colour-" + (c?.rawValue ?? "none")
            return a
        })
    }

    private func changeBoard(_ id: String, _ name: String, _ f: (BoardItem) -> BoardItem) {
        guard !readOnly else { return }
        changeItems(name) { c in
            if let i = c.items.firstIndex(where: { $0.id == id }) { c.items[i] = f(c.items[i]) }
        }
    }

    func boardHoldMenu(_ it: BoardItem) -> [UIMenuElement] {
        let id: String = it.id
        var out: [UIMenuElement] = []
        if boardView(id)?.state != .gone {
            out.append(UIAction(title: "Open", image: UIImage(systemName: "arrow.up.right")) { [weak self] _ in self?.openBoardItem(id) })
        }
        guard !readOnly else { return out }
        if boardView(id)?.state == .gone {
            out.append(UIAction(title: "Find it", image: UIImage(systemName: "magnifyingglass")) { [weak self] _ in self?.findBoard(id) })
        }
        out.append(boardColours(id, BoardOnBoard.color(it)))
        let off = UIAction(title: "Take it off this board", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
            self?.selected = id
            self?.deleteSelected()
        }
        out.append(UIMenu(title: "", options: .displayInline, children: [off]))
        return out
    }

    // MARK: made, put on, found again

    /// Insert › Board: a new one in this notebook, or one he has.
    func insertBoard() {
        guard !readOnly else { toast("This board is read-only"); return }
        view.window?.endEditing(true)
        askForBoard(title: "Put a board on this one", find: nil, new: { [weak self] name in self?.newBoardHere(name) }) { [weak self] to in self?.putBoard(to) }
    }

    func findBoard(_ id: String) {
        guard !readOnly, let it = boardItem(id) else { return }
        askForBoard(title: "Where is “\(BoardOnBoard.name(it.src))” now?", find: BoardOnBoard.name(it.src), new: nil) { [weak self] to in
            guard let self else { return }
            self.changeBoard(id, "Find the board") { $0.with("src", .string(BoardLinks.rel(from: self.path, to: to))) }
            self.lookAtBoards(again: true)
        }
    }

    private func askForBoard(title: String, find: String?, new: ((String) -> Void)?, pick: @escaping (String) -> Void) {
        let here: String = (path as NSString).deletingLastPathComponent, mine: String = path, folder: URL = root
        let sheet = BoardPickSheet(title: title, find: find, here: here, read: {
            Notebook.list(folder).flatMap { nb in nb.allBoards.map(\.board) }.filter { $0.path != mine }
        }, onNew: new.map { f in { [weak self] name in self?.dismiss(animated: true) { f(name) } } },
           onPick: { [weak self] to in self?.dismiss(animated: true) { pick(to) } },
           onCancel: { [weak self] in self?.dismiss(animated: true) })
        let host = UIHostingController(rootView: sheet.tint(Theme.accent))
        host.modalPresentationStyle = .formSheet
        present(host, animated: true)
    }

    private func putBoard(_ to: String) {
        let id: String = BoardFormat.newId(taken: allIds)
        let v: CGRect = visibleBoard, z: CGFloat = canvas.zoomScale
        // (no wider than what shows of the board, and clear of the bar at the top)
        let w: Double = min(BoardOnBoard.usual.w, max(BoardOnBoard.minW, Double(v.width) - 48 / Double(z)))
        let top: CGFloat = v.minY + topInset / z
        let x: CGFloat = min(v.minX + v.width * 0.3, v.maxX - CGFloat(w) - 24 / z), y: CGFloat = top + max(16 / z, (v.maxY - top) * 0.2)
        changeItems("Add board") { $0.items.append(BoardOnBoard.item(id: id, to: to, on: self.path, x: Double(x), y: Double(y), w: w)) }
        selected = id
        lookAtBoards()
    }

    private func newBoardHere(_ typed: String) {
        let dir: String = (path as NSString).deletingLastPathComponent
        let folder: URL = dir.isEmpty ? root : root.appendingPathComponent(dir, isDirectory: true)
        let bare: String = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let name: String = BoardFormat.freeName(bare.isEmpty ? Days.pageName(Days.today()) : BoardOnBoard.fileName(bare), taken: NotebookActions.names(in: folder), suffix: ".board")
        do {
            try FolderAccess.write(folder.appendingPathComponent(name, isDirectory: true).appendingPathComponent("board.json"), BoardFormat.boardJSON())
        } catch {
            toast("No new board: \(error.localizedDescription)", hold: 3)
            return
        }
        store?.boardsChanged(listChanged: true)
        putBoard((dir.isEmpty ? "" : dir + "/") + name)
    }

    // MARK: read out

    func boardSpoken(in container: UIView) -> [BoardSpoken] {
        var now: [String: BoardSpoken] = [:], out: [BoardSpoken] = []
        for it in content.items where BoardOnBoard.isBoard(it) && !sections.away.contains(it.id) {
            let e: BoardSpoken = boards.spoken[it.id] ?? BoardSpoken(accessibilityContainer: container)
            e.board = self
            e.id = it.id
            now[it.id] = e
            out.append(e)
        }
        boards.spoken = now
        return out
    }

    fileprivate func boardSays(_ id: String) -> String? {
        switch boardView(id)?.state {
        case .gone?: return "It isn’t there any more"
        case .bare?: return "Nothing on it yet"
        case .ready?: return "Board"
        default: return nil
        }
    }
}

/// A board on a board for VoiceOver and the UI tests.
final class BoardSpoken: UIAccessibilityElement {
    weak var board: BoardController?
    var id = ""

    override var accessibilityIdentifier: String? { get { "board-on-board" } set {} }
    override var accessibilityLabel: String? { get { board?.boardItem(id).map { BoardOnBoard.name($0.src) } } set {} }
    override var accessibilityValue: String? { get { board?.boardSays(id) } set {} }
    override var accessibilityHint: String? { get { board?.selected == id ? "Opens it" : "Picks it" } set {} }
    override var accessibilityTraits: UIAccessibilityTraits { get { board?.selected == id ? [.button, .selected] : [.button] } set {} }
    override var accessibilityFrame: CGRect {
        get {
            guard let board, let it = board.boardItem(id) else { return .zero }
            let z: CGFloat = board.canvas.zoomScale, b: CGRect = board.box(of: it), o: CGPoint = board.viewPoint(board: b.origin)
            return UIAccessibility.convertToScreenCoordinates(CGRect(x: o.x, y: o.y, width: b.width * z, height: b.height * z), in: board.view)
        }
        set {}
    }
    override func accessibilityActivate() -> Bool {
        guard let board, let it = board.boardItem(id) else { return false }
        board.tapBoard(it, at: CGPoint(x: it.x + 1, y: it.y + 1))
        return true
    }
}

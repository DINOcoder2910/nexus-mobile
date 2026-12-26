import UIKit
import ImageIO
import SafariServices
import SwiftUI
import NexusCore

/// The cards of one board: the notes they point at, by item id, and their views. A card's words are its note's, never the board's.
@MainActor
final class CardsOnBoard {
    /// the note behind each card, as last read
    var notes: [String: CardNote] = [:]
    /// what each card pointed at when its note was asked for
    var asked: [String: String] = [:]
    var views: [String: BoardCardView] = [:]
    /// the own size of each picture shown (by its path in the data folder)
    var pictures: [String: CGSize] = [:]
    /// each read's number: an older one that comes in late is dropped
    var reading = 0
    /// the board has other cards since its boards were last counted (they are counted from the files: after its next save)
    var countAgain = false
    var measuring = false
    var count = 0
    /// changes to notes, one after another: each is made against what the last one left
    var saving: Task<Void, Never> = Task {}
    var made: [MadeCard] = []
    var panel: CardPanel?
    let spoken = CardsSpoken(frame: .zero)
    var toast: UIView?
    /// a card in the hand (BoardController+CardMove.swift)
    var move: CardMove?
    /// the Cards panel, while it is open (CardsPanel.swift)
    var list: CardsList?
    var drop: CardDrop?
    nonisolated(unsafe) var observers: [NSObjectProtocol] = []
    deinit { for o in observers { NotificationCenter.default.removeObserver(o) } }
}

/// What the notes of a board's cards say, read together.
private struct CardsRead {
    var notes: [CardNote]
    var pictures: [String: CGSize]

    /// Runs on any thread. Nil when the core can't say (one older than the cards): they then show their files' names.
    static func read(_ items: [BoardItem], board: String, folder: URL) -> CardsRead? {
        guard let notes = try? SharedBackend.shared.cardNotes(items, board: board, folder: folder), notes.count == items.count else { return nil }
        var sizes: [String: CGSize] = [:]
        for p in Set(notes.compactMap(\.pic)) { sizes[p] = pictureSize(folder.appendingPathComponent(p)) }
        return CardsRead(notes: notes, pictures: sizes)
    }

    static func pictureSize(_ url: URL) -> CGSize? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue, w > 0, h > 0 else { return nil }
        let turned: Bool = ((props[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1) >= 5
        return turned ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
    }
}

extension BoardController {
    func setUpCards() {
        cards.spoken.board = self
        cards.spoken.frame = view.bounds
        cards.spoken.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.insertSubview(cards.spoken, aboveSubview: overWorld)
        guard !replay else { return }
        let drop = CardDrop(board: self)
        cards.drop = drop
        view.addInteraction(UIDropInteraction(delegate: drop))
        let nc = NotificationCenter.default
        for name in [NexusStore.wrote, NexusStore.readAgain] {
            cards.observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let touched: [String]? = n.userInfo?["touched"] as? [String]
                MainActor.assumeIsolated { self?.cardFilesChanged(touched) }
            })
        }
        cards.observers.append(nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.cardFilesChanged(nil) }
        })
        // the boards a card is on are counted from the boards' files: after a save that changed which cards are here
        cards.observers.append(nc.addObserver(forName: BoardController.savedNote, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.cards.countAgain else { return }
                self.cards.countAgain = false
                self.countCards()
                self.cards.list?.read.turn += 1
            }
        })
    }

    var cardItems: [BoardItem] { content.items.filter { BoardCards.isCard($0) } }

    // MARK: the notes

    private func cardKey(_ it: BoardItem) -> String { (it.src ?? "") + "\n" + (it.string("card") ?? "") }

    /// Before the items are drawn: a card whose note was never asked for has them read.
    func askForCards() {
        let mine: [BoardItem] = cardItems
        if mine.isEmpty && cards.views.isEmpty { return }
        guard mine.contains(where: { cards.asked[$0.id] != cardKey($0) }) else { return }
        if replay {
            // a picture of the board, or its history: drawn once, so read here and now
            for it in mine { cards.asked[it.id] = cardKey(it) }
            if let r = CardsRead.read(mine, board: path, folder: root) { take(r, for: mine) }
            return
        }
        readCards()
    }

    /// Reads the cards' notes away from the screen, then on how many boards each is (drawing never waits for that).
    func readCards() {
        let mine: [BoardItem] = cardItems
        guard !mine.isEmpty else { return }
        for it in mine { cards.asked[it.id] = cardKey(it) }
        cards.reading += 1
        let n = cards.reading, board = path, folder = root
        let before: Task<Void, Never> = cards.saving
        Task { [weak self] in
            await before.value // (what is being saved is in the file by then)
            let r: CardsRead? = await Task.detached(priority: .userInitiated) { CardsRead.read(mine, board: board, folder: folder) }.value
            guard let self, self.cards.reading == n, let r else { return }
            if self.take(r, for: mine) { self.rebuildItems() }
            self.countCards()
        }
    }

    func countCards() {
        let mine: [BoardItem] = cardItems
        guard !mine.isEmpty else { return }
        let board = path, folder = root
        Task { [weak self] in
            let counted: [CardNote] = await Task.detached(priority: .utility) {
                (try? SharedBackend.shared.cardNotes(mine, board: board, count: true, folder: folder)) ?? []
            }.value
            guard let self, counted.count == mine.count else { return }
            var other = false
            for (it, c) in zip(mine, counted) where c.boards != nil && self.cards.notes[it.id]?.boards != c.boards {
                self.cards.notes[it.id]?.boards = c.boards
                other = true
            }
            if other { self.rebuildItems() }
        }
    }

    /// True when a card reads differently now.
    @discardableResult
    private func take(_ r: CardsRead, for items: [BoardItem]) -> Bool {
        var other: Bool = r.pictures != cards.pictures
        cards.pictures = r.pictures
        for (it, note) in zip(items, r.notes) {
            var n: CardNote = note
            n.boards = cards.notes[it.id]?.boards
            if cards.notes[it.id] != n { cards.notes[it.id] = n; other = true }
        }
        return other
    }

    /// A note saved from here: every card of it on this board shows it.
    func cardSaved(_ n: CardNote, was path: String) {
        cards.reading += 1 // (a read begun before this save would bring the old words back; didWrite below asks for a new one)
        for (id, old) in cards.notes where old.path == path || (!n.id.isEmpty && old.id == n.id) {
            var now: CardNote = n
            now.boards = old.boards
            now.other = nil
            cards.notes[id] = now
        }
        rebuildItems()
        store?.didWrite(touched: Array(Set([path, n.path])))
    }

    /// Files of the folder changed (sync, another screen, this one): the Brain's or a card's own are read again.
    func cardFilesChanged(_ touched: [String]?) {
        guard isViewLoaded, !cards.asked.isEmpty else { return }
        if let touched {
            let mine = Set(cards.notes.values.map(\.path))
            guard touched.contains(where: { $0.hasPrefix("brain/") || $0 == "brain" || mine.contains($0) }) else { return }
        }
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(cardFilesAgain), object: nil)
        perform(#selector(cardFilesAgain), with: nil, afterDelay: 0.2)
    }
    @objc private func cardFilesAgain() { readCards() }

    // MARK: drawing

    func cardShown(_ it: BoardItem) -> BoardCardView.Shown {
        var note: CardNote? = cards.notes[it.id]
        let boards: Int = replay ? 0 : note?.boards ?? 0
        note?.boards = nil
        let picture: CGSize? = note?.pic.flatMap { cards.pictures[$0] }
        let w: Double = max(BoardCards.minWidth, it.w ?? BoardCards.width)
        return BoardCardView.Shown(w: CGFloat(w), h: it.h.map { CGFloat($0) }, fold: BoardCards.isFolded(it), color: it.string("color"),
                                   note: note, name: note?.missing == false ? "" : BoardCards.fileTitle(it.src), picture: picture, boards: boards, dark: paperView.dark)
    }

    /// One card brought in line with its item and note, and put in its place.
    func drawCard(_ it: BoardItem) {
        let v: BoardCardView = cards.views[it.id] ?? BoardCardView(frame: .zero)
        if v.superview == nil { textLayer.addSubview(v); itemViews[it.id] = v; cards.views[it.id] = v }
        v.pictureURL = cards.notes[it.id]?.pic.map { root.appendingPathComponent($0) }
        v.update(cardShown(it))
        v.setRenderScale(canvas.zoomScale)
        let at = CGPoint(x: it.x + offset.x, y: it.y + offset.y)
        if v.frame.origin != at { v.frame.origin = at }
        if replay { v.setNear(true) }
        textSizes[it.id] = v.frame.size
    }

    /// A block made a card, or a card made a block, keeps its id: the view of what it was goes.
    func dropTurnedViews() {
        for it in content.items {
            guard let v = itemViews[it.id], (v is BoardCardView) != BoardCards.isCard(it), v is BoardCardView || BoardCards.isCard(it) else { continue }
            v.removeFromSuperview()
            itemViews[it.id] = nil
            textSizes[it.id] = nil
            cards.views[it.id] = nil
            cards.asked[it.id] = nil
        }
    }

    /// After the items are drawn: the cards that are gone are let go, the rest laid out little by little.
    func cardsDrawn() {
        guard !cards.views.isEmpty else { return }
        for (id, v) in cards.views where itemViews[id] !== v {
            v.removeFromSuperview()
            cards.views[id] = nil
            cards.asked[id] = nil // (back by Undo, its note is read again: it may say something else by then)
        }
        if cards.count != cards.views.count { cards.count = cards.views.count; cards.countAgain = true }
        cardsFollowView()
        measureCards()
    }

    /// The board scrolled or zoomed: the cards near what is on screen are drawn, the others are only their paper.
    func cardsFollowView() {
        guard !cards.views.isEmpty, !replay else { return }
        let v: CGRect = visibleBoard
        guard v.width > 0, v.height > 0 else { return }
        let reach: CGRect = v.insetBy(dx: -v.width / 2, dy: -v.height / 2).offsetBy(dx: offset.x, dy: offset.y)
        var moved = false
        for (id, card) in cards.views {
            if card.setNear(reach.intersects(card.frame)) { textSizes[id] = card.frame.size; moved = true }
        }
        if moved { showSelection() }
    }

    /// The heights of the cards away from the view, a few at a time so the board never waits for them.
    private func measureCards() {
        guard !cards.measuring, !replay, cards.views.values.contains(where: { !$0.parts.measured }) else { return }
        cards.measuring = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.cards.measuring = false
            let end = CFAbsoluteTimeGetCurrent() + 0.005
            var moved = false
            for (id, v) in self.cards.views where !v.parts.measured {
                if v.measure() { self.textSizes[id] = v.frame.size; moved = true }
                if CFAbsoluteTimeGetCurrent() > end { break }
            }
            if moved { self.showSelection(); self.paintLinks() }
            if self.cards.views.values.contains(where: { !$0.parts.measured }) { self.measureCards() } else { self.updateContentSize() }
        }
    }

    /// Formulas' pictures came in: the words that may hold one are laid out again.
    func cardsMathDrawn() {
        guard !cards.views.isEmpty else { return }
        cards.move?.flat()
        defer { cards.move?.raised() }
        CardLook.forgetLayouts()
        for (id, v) in cards.views { if let s = v.shown { v.update(s, again: true); textSizes[id] = v.frame.size } }
    }

    func sharpenCards() {
        for v in cards.views.values { v.setRenderScale(canvas.zoomScale) }
    }

    /// Lends every card in `rect` (board units plus `offset`) its light look while the board is drawn into a picture.
    func cardsForPicture(_ rect: CGRect, _ draw: () -> Void) {
        let lent: [BoardCardView] = cards.views.values.filter { $0.frame.intersects(rect) }
        for v in lent { v.forPicture() }
        draw()
        for it in cardItems { if let v = cards.views[it.id], lent.contains(where: { $0 === v }) { v.backOnBoard(cardShown(it)) } }
        cardsFollowView()
    }

    /// A card's corner dragged (BoardCards.resized): its words' height at each width is laid out as it goes.
    func resizedCard(_ d: Drag, _ dx: Double, _ dy: Double) -> BoardItem {
        let shown: BoardCardView.Shown = cardShown(d.start)
        return BoardCards.resized(d.start, from: (w: Double(d.startSize.width), h: Double(d.startSize.height)), by: dx, dy) { w in
            Double(BoardCardView.natural(shown, width: CGFloat(w)))
        }
    }

    // MARK: touch

    /// "On 2 boards" under a card is tapped: its boards. It is outside the card's own box, so it is asked before the items.
    func cardFootTapped(_ p: CGPoint) -> Bool {
        let reach: CGFloat = 22 / canvas.zoomScale
        for (id, v) in cards.views where v.near {
            guard let on = v.onBox, let it = content.items.first(where: { $0.id == id }) else { continue }
            let box = CGRect(x: it.x + on.minX, y: it.y + on.minY, width: on.width, height: on.height)
            let tall: CGFloat = max(0, reach - box.height / 2)
            // (a finger's height below it; above it is the card itself)
            let hit = CGRect(x: box.minX - 8, y: box.minY - 5, width: box.width + 16, height: box.height + 5 + tall)
            if hit.contains(p) { showCardBoards(id, at: CGPoint(x: box.midX, y: box.maxY)); return true }
        }
        return false
    }

    /// A tap on a card: its checkbox, where it was read, or else it is picked; picked, it opens for typing.
    func tapCard(_ it: BoardItem, at p: CGPoint) {
        guard let v = cards.views[it.id], let n = cards.notes[it.id] else { selected = it.id; return }
        let q = CGPoint(x: p.x - it.x, y: p.y - it.y)
        if !readOnly, let line = v.taskLine(at: q), BoardCards.ticked(n, line: line) != nil { tickCard(it.id, line: line); return }
        let reach: CGFloat = max(0, 22 / canvas.zoomScale - 9)
        if let s = v.parts.source, s.insetBy(dx: -8, dy: -min(reach, 14)).contains(q) { openCardSource(n); return }
        if selected == it.id, !readOnly, !n.missing { openCardEditor(it.id); return }
        selected = it.id
    }

    /// Ticks a checkbox of the note, at once here and then in its file; Undo clears it again.
    func tickCard(_ id: String, line: Int) {
        guard let n = cards.notes[id], let text = BoardCards.ticked(n, line: line) else { return }
        let said: String? = noteLine(n, line)
        cards.reading += 1 // (a read under way has the box as it was; the save's didWrite asks for a new one)
        var now: CardNote = n
        now.text = text
        for (k, old) in cards.notes where old.path == n.path { now.boards = old.boards; cards.notes[k] = now }
        rebuildItems()
        saveCardNote(n, text: text)
        guard let um = canvas.undoManager else { return }
        um.registerUndo(withTarget: self) { me in MainActor.assumeIsolated { me.untickCard(id, line: line, said: said) } }
        um.setActionName("Tick")
    }

    /// Undo of a tick. The note's words have no place among the board's Undo steps: written over since, another line stands there now,
    /// and it is left alone.
    private func untickCard(_ id: String, line: Int, said: String?) {
        guard let n = cards.notes[id], let said, noteLine(n, line) == said else { toast("The card's words changed since: nothing undone"); return }
        tickCard(id, line: line)
    }

    /// A drawn line of the note without its checkbox.
    private func noteLine(_ n: CardNote, _ line: Int) -> String? {
        let all: [String] = n.text.components(separatedBy: "\n")
        let i: Int = line + n.shownFrom
        guard all.indices.contains(i) else { return nil }
        return all[i].replacingOccurrences(of: #"\[[ xX]\]"#, with: "[]", options: .regularExpression)
    }

    /// Saves a note's words, after what is already being saved.
    private func saveCardNote(_ n: CardNote, text: String) {
        let before: Task<Void, Never> = cards.saving, folder = root
        let hold = BackgroundHold()
        cards.saving = Task { [weak self] in
            await before.value
            let r: Result<CardNote, Error> = await Task.detached(priority: .userInitiated) {
                Result { try SharedBackend.shared.saveCard(n, text: text, was: n.text, folder: folder) }
            }.value
            hold.end()
            guard let self else { return }
            switch r {
            case .success(let saved):
                // (ticked again meanwhile: that save is next, and says the rest)
                if self.cards.notes.values.contains(where: { $0.path == n.path && $0.text == text }) { self.cardSaved(saved, was: n.path) }
                else { self.store?.didWrite(touched: [saved.path]) }
                self.tellCardOther(saved)
            case .failure(let e):
                self.toast(BoardController.cardProblem(e), hold: 3)
                self.cardFilesChanged(nil)
            }
        }
    }

    static func cardProblem(_ e: Error) -> String { (e as? SharedBackend.Failure)?.description ?? e.localizedDescription }

    func tellCardOther(_ n: CardNote) {
        if let o = n.other { toast("This card was changed elsewhere too: that is kept as “\(o)”", hold: 4) }
    }

    // MARK: where a card leads

    /// Where it was read: a PDF at its page beside the board (over it without the room), a web page in a tab, anything else in Files.
    func openCardSource(_ n: CardNote) {
        if Device.isPhone, let store, store.openBoard?.path == path, let f = n.sourceFile, FileManager.default.fileExists(atPath: root.appendingPathComponent(f).path) {
            // (Nexus PDF, at the words; the board comes back when it closes)
            saveNow()
            if PdfCards.openSource(of: n, store: store) { return }
        }
        if let u = n.sourceURL {
            if !Device.isPhone, let h = NavTabs.front?.hands { saveNow(); _ = h.open(u) } else { present(SFSafariViewController(url: u), animated: true) }
            return
        }
        guard let rel = n.sourceFile else { return }
        let url: URL = root.appendingPathComponent(rel)
        guard FileManager.default.fileExists(atPath: url.path) else { toast("That file isn't in your folder any more"); return }
        if url.pathExtension.lowercased() == "pdf" {
            let title: String = url.deletingPathExtension().lastPathComponent
            let at: (page: Int, y: Double)? = n.page.map { (page: max(0, $0 - 1), y: 0) }
            if let split, !Device.isPhone { split.showPDF(url, title: title, at: at, card: n); return }
            let nav: UINavigationController? = navigationController
            let vc = PdfPaneController(url: url, title: title, at: at, card: n, onClose: { [weak nav] in
                nav?.setNavigationBarHidden(true, animated: true)
                nav?.popViewController(animated: true)
            })
            nav?.setNavigationBarHidden(false, animated: true)
            nav?.pushViewController(vc, animated: true)
            return
        }
        var c = URLComponents()
        c.scheme = "nexus"
        c.host = "file"
        c.path = "/" + rel
        saveNow()
        if let u = c.url { UIApplication.shared.open(u) }
    }

    /// The card's boards, each opening at the card (top first when it is there twice). `at`: board units.
    func showCardBoards(_ id: String, at p: CGPoint) {
        guard let n = cards.notes[id], !n.missing else { return }
        let folder = root
        Task { [weak self] in
            let on: [SharedBackend.OnBoard] = await Task.detached(priority: .userInitiated) {
                (try? SharedBackend.shared.boards(of: n, folder: folder)) ?? []
            }.value
            guard let self else { return }
            var rows: [UIMenuElement] = []
            for b in on {
                for (k, s) in b.spots.enumerated() {
                    let name: String = b.name + (b.spots.count > 1 ? " (\(k + 1))" : "")
                    let here: Bool = b.path == self.path && s.id == id
                    let row = UIAction(title: name, image: UIImage(systemName: "rectangle.on.rectangle"), state: here ? .on : .off) { [weak self] _ in
                        self?.goToCard(b.path, s.id)
                    }
                    row.accessibilityIdentifier = "card-board"
                    rows.append(row)
                }
            }
            guard rows.count > 1 else { self.toast("Only on this board"); return }
            let head: String = on.count > 1 ? "On \(on.count) boards" : "Only on this board"
            self.showMenu([UIMenu(title: head, options: .displayInline, children: rows)], at: p)
        }
    }

    func goToCard(_ board: String, _ item: String) {
        let end: JSONValue = .object([("on", .string(item))])
        if board == path {
            show(end: end, link: nil)
            selected = item
        } else {
            openBoard(board, end: end)
        }
    }

    /// The board's toast with an Undo in it.
    func cardToast(_ message: String, undo: @escaping () -> Void) {
        cards.toast?.removeFromSuperview()
        var c = UIButton.Configuration.filled()
        c.baseBackgroundColor = UIColor(white: 0.12, alpha: 0.92)
        c.baseForegroundColor = .white
        c.cornerStyle = .capsule
        c.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 18, bottom: 12, trailing: 18)
        var words = AttributedString(message + "   ")
        words.font = UIFont.nx(14)
        var act = AttributedString("Undo")
        act.font = UIFont.nx(14, .semibold)
        words.append(act)
        c.attributedTitle = words
        let b = UIButton(configuration: c)
        b.addAction(UIAction { [weak b] _ in b?.removeFromSuperview(); undo() }, for: .touchUpInside)
        b.accessibilityLabel = message + ". Undo"
        b.accessibilityIdentifier = "card-undo"
        let wide: CGFloat = max(200, view.bounds.width - 32)
        var size: CGSize = b.sizeThatFits(CGSize(width: wide, height: 200))
        size.width = min(size.width, wide)
        b.frame = CGRect(x: (view.bounds.width - size.width) / 2, y: topInset + 12, width: size.width, height: max(44, size.height))
        view.addSubview(b)
        cards.toast = b
        DispatchQueue.main.asyncAfter(deadline: .now() + 5 * TestSpeed.toastHold) { [weak b] in
            guard let b else { return }
            UIView.animate(withDuration: 0.3, delay: 0, options: [.allowUserInteraction]) { b.alpha = 0.02 } completion: { _ in b.removeFromSuperview() }
        }
    }
}

/// Keeps the app running long enough for a save begun as it went to the background.
@MainActor
final class BackgroundHold {
    private var id = UIBackgroundTaskIdentifier.invalid
    init() {
        id = UIApplication.shared.beginBackgroundTask(withName: "Saving a card") { [weak self] in MainActor.assumeIsolated { self?.end() } }
    }
    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// The cards near the view for VoiceOver (and the UI tests): the board itself is drawn under the ink, where nothing is read out. One
/// element a card: its title and words; a double tap opens it.
final class CardsSpoken: UIView {
    weak var board: BoardController?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private var kept: [String: Spoken] = [:]

    override var accessibilityElements: [Any]? {
        get {
            guard let board, board.cards.panel == nil else { return [] }
            var out: [Spoken] = []
            var now: [String: Spoken] = [:]
            for it in board.cardItems.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
                guard let v = board.cards.views[it.id], v.near else { continue }
                let e: Spoken = kept[it.id] ?? Spoken(accessibilityContainer: self)
                e.board = board
                e.id = it.id
                now[it.id] = e
                out.append(e)
            }
            kept = now
            return out
        }
        set {}
    }

    final class Spoken: UIAccessibilityElement {
        weak var board: BoardController?
        var id = ""

        private var shown: BoardCardView.Shown? { board?.cards.views[id]?.shown }

        override var accessibilityIdentifier: String? { get { "board-card" } set {} }
        override var accessibilityLabel: String? {
            get {
                guard let s = shown else { return nil }
                let words: String = s.fold ? "" : BoardCards.plain(BoardCardView.words(s))
                return words.isEmpty ? BoardCardView.title(s) : BoardCardView.title(s) + ". " + words
            }
            set {}
        }
        override var accessibilityValue: String? {
            get {
                guard let s = shown else { return nil }
                var bits: [String] = []
                if s.fold { bits.append("Folded") }
                if !s.fold, let n = s.note, let t = BoardCards.ticks(n.text) { bits.append("\(t.done) of \(t.all) done") }
                if s.boards > 1 { bits.append(BoardCardView.onWords(s)) }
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
                guard let board, let it = board.content.items.first(where: { $0.id == id }) else { return .zero }
                let z: CGFloat = board.canvas.zoomScale
                let b: CGRect = board.box(of: it)
                let o: CGPoint = board.viewPoint(board: b.origin)
                let r = CGRect(x: o.x, y: o.y, width: b.width * z, height: b.height * z)
                return UIAccessibility.convertToScreenCoordinates(r, in: board.view)
            }
            set {}
        }
        override func accessibilityActivate() -> Bool {
            guard let board, let it = board.content.items.first(where: { $0.id == id }) else { return false }
            if board.readOnly { board.selected = id } else { board.selected = id; board.tapCard(it, at: CGPoint(x: it.x + 1, y: it.y + 1)) }
            return true
        }
    }
}

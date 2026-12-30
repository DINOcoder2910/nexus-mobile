import SwiftUI
import UIKit
import NexusCore

/// What a board keeps for its cards of something to watch, hear or read.
@MainActor
final class SourcesOnBoard {
    /// the player over the card that plays
    var live: SourceLive?
    fileprivate var spoken: [String: SourceSpoken] = [:]
    /// takes a web address dropped on the board
    fileprivate var drop: SourceDrop?
}

/// Such cards on a board: their tops are pressed, the player follows its card, and a web address pasted or dropped becomes one (the
/// laptop's sources/mount.tsx, make.ts and board/cardsui.tsx).
extension BoardController {
    // MARK: a touch

    /// A tap on a card: a moment in its words, or something in its top. False: it is for the card itself.
    func sourceTap(_ it: BoardItem, _ n: CardNote, _ v: BoardCardView, at q: CGPoint) -> Bool {
        guard !BoardCards.isFolded(it) else { return false }
        let m = v.moments.filter { $0.box.insetBy(dx: -10, dy: -8).contains(q) }.min { abs($0.box.midY - q.y) < abs($1.box.midY - q.y) }
        if let m { playSource(it.id, at: m.moment.at); return true }
        guard let (box, l) = v.sourceSlot else { return false }
        let p = CGPoint(x: q.x - box.minX, y: q.y - box.minY)
        guard let s = l.hit(p) else { return false }
        pressSource(it.id, s, across: l.line.width > 0 ? Double(max(0, min(1, (p.x - l.line.minX) / l.line.width))) : 0)
        return true
    }

    /// `across`: how far along an episode's line, 0 to 1.
    func pressSource(_ id: String, _ s: SourceLayout.Spot, across: Double = 0) {
        guard let n = cards.notes[id] else { return }
        switch s {
        case .read, .outside, .open: openCardSource(n)
        case .episodes: pickEpisode(id)
        case .play: playSource(id)
        case .scrub: if let len = n.length { liveSource(id)?.seek(len * across) }
        case .back: if let l = liveSource(id) { l.seek(l.state.t - 15) }
        case .on: if let l = liveSource(id) { l.seek(l.state.t + 30) }
        case .speed: liveSource(id)?.nextSpeed()
        }
    }

    func playSource(_ id: String, at t: Double? = nil) {
        // (a video starts by itself where it is made)
        let fresh: Bool = cards.sources.live?.item != id
        guard let l = liveSource(id, at: t) else { return }
        if fresh, SourceCard.what(l.note) == .video { return }
        l.play(at: t)
    }

    /// The card's player, put over it if it isn't there yet; any other in the app stops.
    @discardableResult
    private func liveSource(_ id: String, at t: Double? = nil) -> SourceLive? {
        if let l = cards.sources.live, l.item == id { return l }
        guard let n = cards.notes[id], let v = cards.views[id], let it = content.items.first(where: { $0.id == id }), v.sourceSlot != nil else { return nil }
        let picture: UIImage? = v.pictureURL.flatMap { CardLook.keptPicture($0) }
        guard let l = SourceLive(item: id, note: n, dark: paperView.dark, paper: CardLook.back(it.string("color"), dark: paperView.dark), picture: picture, canWrite: !readOnly, at: t) else { return nil }
        l.onNote = { [weak self] t in self?.noteAt(id, t) }
        l.onOutside = { [weak self] t in
            guard let self, var n = self.cards.notes[id] else { return }
            // (a video at this second; an episode's page has none)
            if SourceCard.what(n) == .video { n.at = t }
            self.openCardSource(n)
        }
        l.onLength = { [weak self] s in self?.setSource(n, [("length", .number(s))]) }
        l.onGone = { [weak self, weak l] in
            guard let self else { return }
            if self.cards.sources.live === l { self.cards.sources.live = nil }
            self.cards.views[id]?.redrawSource()
        }
        cards.sources.live = l
        view.insertSubview(l, aboveSubview: cards.spoken)
        sourceFollow()
        return l
    }

    /// The board scrolled, zoomed or changed: the player stays on its card, and goes when the card does.
    func sourceFollow() {
        guard let l = cards.sources.live else { return }
        guard let it = content.items.first(where: { $0.id == l.item }), let v = cards.views[l.item], let slot = v.sourceSlot,
              SourceCard.what(cards.notes[l.item]) != nil, l.dark == paperView.dark else { l.end(); return }
        l.backgroundColor = CardLook.back(it.string("color"), dark: l.dark)
        let z: CGFloat = canvas.zoomScale
        let o: CGPoint = viewPoint(board: CGPoint(x: it.x + slot.box.minX, y: it.y + slot.box.minY))
        l.place(CGRect(x: o.x, y: o.y, width: slot.box.width * z, height: slot.box.height * z), zoom: z)
    }

    /// The board is left: nothing plays on where nothing shows what it is.
    func sourceStop() { cards.sources.live?.end() }
    /// He writes on: a paused player makes room for the pen.
    func sourceRest() { if let l = cards.sources.live, !l.state.playing { l.end() } }

    // MARK: "Note at 1:14"

    /// A line with the moment at the end of the card's words, open for writing after it.
    private func noteAt(_ id: String, _ t: Double) {
        guard !readOnly, cards.notes[id]?.missing == false else { return }
        openCardEditor(id)
        guard let p = cards.panel, p.id == id else { return }
        p.card.text = SourceCard.withLine(p.card.text, SourceCard.timeLink(t)) + " "
        p.card.inWords = true
        p.card.typed()
    }

    // MARK: a web address becomes a card

    /// ⌘V, once the canvas has nothing of its own to paste (ink it copied).
    var canPasteLink: Bool { !readOnly && (UIPasteboard.general.hasURLs || UIPasteboard.general.hasStrings) }
    func pasteFromKeys() { if !readOnly, let u = Self.copiedLink() { addLink(u) } }
    private static func copiedLink() -> String? {
        if let t = SourceTest.copied { return SourceCard.linkOnly(t) }
        if WalletClipboard.holds { return nil }
        let b = UIPasteboard.general
        return (b.string ?? b.url?.absoluteString).flatMap { SourceCard.linkOnly($0) }
    }

    /// Insert › Paste a link.
    func pasteLink() {
        guard !readOnly else { return }
        if WalletClipboard.holds { toast(WalletClipboard.refusal, hold: 2.5); return }
        guard let u = Self.copiedLink() else { toast("Copy a web address first, then paste it here", hold: 2.5); return }
        addLink(u)
    }

    func setUpSourceDrop() {
        let d = SourceDrop(self)
        cards.sources.drop = d
        view.addInteraction(UIDropInteraction(delegate: d))
    }

    /// A card for a web address, at once with what the address says; its title, picture and the rest as its site answers. One already in
    /// the Brain is that card, never a second one. One Undo takes it off again.
    func addLink(_ url: String, at: CGPoint? = nil) {
        guard !readOnly else { return }
        let folder = root, guess: String = SourceCard.guess(url), from: String = Device.isPhone ? "iphone" : "ipad"
        Task { [weak self] in
            let r: (note: CardNote, fresh: Bool)? = await Task.detached(priority: .userInitiated) { () -> (note: CardNote, fresh: Bool)? in
                let core = SharedBackend.shared
                // (a core from before doesn't look by address and answers any item: only this address's own counts)
                let had: CardNote? = (try? core.call("brainList", [("url", .string(url)), ("limit", .number(1))], folder: folder))
                    .flatMap { ($0["items"]?.array ?? []).compactMap { CardNote($0) }.first { $0.url == url && !$0.path.isEmpty } }
                if let had { return (had, false) }
                let made = try? core.call("brainCapture", [("url", .string(url)), ("title", .string(guess)), ("sorted", .bool(true)), ("from", .string(from))], folder: folder)
                return made.flatMap { CardNote($0) }.flatMap { $0.path.isEmpty ? nil : ($0, true) }
            }.value
            guard let self else { return }
            guard let r else { self.linkAsText(url, at: at); return }
            if r.fresh { self.store?.didWrite(touched: [r.note.path]) }
            let made: MadeCard? = r.fresh ? MadeCard(r.note) : nil
            self.placeCard(r.note, at: at, made: made)
            if r.fresh || (r.note.pic == nil && r.note.by == nil) { self.fillLink(r.note, url, guess: guess, made: made) }
        }
    }

    /// No card can be made of it here: the address as words, so nothing pasted is lost.
    private func linkAsText(_ url: String, at: CGPoint?) {
        let id: String = BoardFormat.newId(taken: allIds), p: CGPoint = at ?? insertPoint
        let it = BoardItem(id: id, type: "text", x: Double(p.x.rounded()), y: Double(p.y.rounded()), fields: [("w", .number(360))])
        changeItems("Add link") { c in c.items.append(it); c.texts[id] = url }
        selected = id
    }

    private func fillLink(_ n: CardNote, _ url: String, guess: String, made: MadeCard?) {
        let folder = root
        Task { [weak self] in
            let v: SourceCard.Look? = (try? await SourceReader.look(url, folder: folder)) ?? nil
            guard let v else {
                self?.toast("The link is kept. Its title and picture can’t be read here just now.", hold: 3)
                return
            }
            let now: CardNote? = await Task.detached(priority: .utility) { Self.sourceNow(n.id, folder) }.value
            guard let self, let now else { return }
            self.setSource(now, SourceCard.filling(now, v, guess: guess)) { made?.note = $0 }
        }
    }

    private nonisolated static func sourceNow(_ id: String, _ folder: URL) -> CardNote? {
        (try? SharedBackend.shared.call("brainItem", [("id", .string(id))], folder: folder)).flatMap { CardNote($0) }
    }

    /// Lines of a card's note that say what it is of; its card is drawn again when they are in.
    private func setSource(_ n: CardNote, _ fields: [(String, JSONValue)], then: (@MainActor (CardNote) -> Void)? = nil) {
        guard !fields.isEmpty, !n.id.isEmpty else { return }
        let before: Task<Void, Never> = cards.saving, folder = root
        cards.saving = Task { [weak self] in
            await before.value
            let r: Result<CardNote?, Error> = await Task.detached(priority: .utility) {
                Result {
                    try SharedBackend.shared.call("brainSet", [("id", .string(n.id))] + fields + [("sorted", .bool(true))], folder: folder)
                    return Self.sourceNow(n.id, folder)
                }
            }.value
            guard let self, case .success(let now) = r else { return }
            if let now { then?(now) }
            self.store?.didWrite(touched: Array(Set([n.path, now?.path ?? n.path])))
            self.readCards()
        }
    }

    /// A podcast's card becomes one of its episodes.
    private func pickEpisode(_ id: String) {
        guard !readOnly, let n = cards.notes[id], let url = n.url, let v = cards.views[id], let slot = v.sourceSlot,
              let it = content.items.first(where: { $0.id == id }) else { return }
        let folder = root
        let foot = CGPoint(x: it.x + slot.box.midX, y: it.y + slot.box.maxY)
        toast("Reading its episodes…")
        Task { [weak self] in
            let l: SourceCard.Look? = (try? await SourceReader.look(url, folder: folder)) ?? nil
            guard let self else { return }
            guard let l, !l.episodes.isEmpty else { self.toast("Its episodes can’t be read just now", hold: 2.5); return }
            let rows: [UIMenuElement] = l.episodes.map { e in
                UIAction(title: e.title, subtitle: e.length.map { SourceCard.clock($0) }) { [weak self] _ in self?.setSource(n, SourceCard.picking(e)) }
            }
            self.showMenu([UIMenu(title: "Which episode?", options: .displayInline, children: rows)], at: foot)
        }
    }

    // MARK: a book

    /// A book in the reader, at a highlight when the card is of one.
    func openBook(_ path: String, mark: String?) {
        saveNow()
        // (the iPhone's pages are under the board, so there the book stands on it, as a PDF does. In a stack of its own: the board's
        // bar shows none of the reader's buttons, only a Back.)
        if Device.isPhone, let store, let nav = navigationController {
            let page = NavigationStack { BookView(path: path, mark: mark, close: { [weak nav] in _ = nav?.popViewController(animated: true) }) }
            let host = UIHostingController(rootView: page.environment(store).tint(Theme.accent))
            nav.pushViewController(host, animated: true)
            return
        }
        // the iPad's is a page like any other, with Claude beside it (a stack inside the split view's column has no bar at all); its Back
        // is this board
        BookFrom.shared = BookFrom(book: path, board: self.path)
        DispatchQueue.main.async { PagePushes.ask(.book(path, mark, nil)) }
    }

    /// The covers' authors and places, once a card of a book is near the view.
    func readSourceBooks() {
        guard !replay, cards.notes.values.contains(where: { SourceCard.what($0) == .book }) else { return }
        SourceBooks.load(root) { [weak self] in
            guard let self else { return }
            for (id, v) in self.cards.views where SourceCard.what(self.cards.notes[id]) == .book { v.redrawSource() }
        }
    }

    // MARK: spoken

    /// What can be pressed on the cards near the view, for VoiceOver and the UI tests: they are drawn, not views.
    func sourceSpoken(in box: UIView) -> [Any] {
        var out: [SourceSpoken] = [], now: [String: SourceSpoken] = [:]
        func add(_ it: BoardItem, _ key: String, _ id: String, _ label: String, _ r: CGRect, _ act: @escaping @MainActor (BoardController) -> Void) {
            let k: String = it.id + " " + key
            let e: SourceSpoken = cards.sources.spoken[k] ?? SourceSpoken(accessibilityContainer: box)
            e.board = self
            e.item = it.id
            e.box = r
            e.act = act
            e.accessibilityIdentifier = id
            e.accessibilityLabel = label
            e.accessibilityTraits = .button
            now[k] = e
            out.append(e)
        }
        for it in cardItems {
            guard let v = cards.views[it.id], v.near, let n = cards.notes[it.id] else { continue }
            let title: String = n.title
            if let (box, l) = v.sourceSlot, cards.sources.live?.item != it.id {
                for (s, r) in l.spots {
                    let name: String
                    switch s {
                    case .play: name = "Play " + title
                    case .read: name = "Read " + title
                    case .open: name = "Open " + (SourceBooks.book(n.source)?.title ?? SourceCard.fileName(n.source ?? ""))
                    case .episodes: name = "Pick an episode"
                    case .outside: name = "Open its page"
                    case .back: name = "Back 15 seconds"
                    case .on: name = "On 30 seconds"
                    case .speed: name = "Speed " + SourceCard.speedWords(SourceHeard.speed)
                    case .scrub: continue // (the player's own line, once it is there, is one VoiceOver can move)
                    }
                    let id = it.id
                    add(it, s.rawValue, s == .open ? "src-paper" : "src-" + s.rawValue, name, r.offsetBy(dx: box.minX, dy: box.minY)) { $0.pressSource(id, s) }
                }
            }
            for (i, m) in v.moments.enumerated() {
                let id = it.id, t: Double = m.moment.at
                add(it, "time\(i)", "src-time", "Play at " + m.moment.words, m.box) { $0.playSource(id, at: t) }
            }
        }
        cards.sources.spoken = now
        return out
    }
}

/// One thing to press on a drawn card.
private final class SourceSpoken: UIAccessibilityElement {
    weak var board: BoardController?
    var item = ""
    /// on the card, in its own points
    var box = CGRect.zero
    var act: (@MainActor (BoardController) -> Void)?

    override var accessibilityFrame: CGRect {
        get {
            guard let board, let it = board.content.items.first(where: { $0.id == item }) else { return .zero }
            let z: CGFloat = board.canvas.zoomScale
            let o: CGPoint = board.viewPoint(board: CGPoint(x: it.x + box.minX, y: it.y + box.minY))
            return UIAccessibility.convertToScreenCoordinates(CGRect(x: o.x, y: o.y, width: box.width * z, height: box.height * z), in: board.view)
        }
        set {}
    }
    override func accessibilityActivate() -> Bool {
        guard let board, let act else { return false }
        act(board)
        return true
    }
}

/// A web address dragged onto the board from another app (or Nexus's own browser) becomes its card where it is let go.
private final class SourceDrop: NSObject, UIDropInteractionDelegate {
    private weak var board: BoardController?
    init(_ b: BoardController) { board = b }

    func dropInteraction(_ i: UIDropInteraction, canHandle s: UIDropSession) -> Bool {
        guard let board, !board.readOnly, s.items.count == 1 else { return false }
        // a file or a picture is not an address, though it may carry one
        return s.canLoadObjects(ofClass: NSURL.self) && !s.hasItemsConforming(toTypeIdentifiers: ["public.file-url", "public.image", "com.adobe.pdf"])
    }
    func dropInteraction(_ i: UIDropInteraction, sessionDidUpdate s: UIDropSession) -> UIDropProposal { UIDropProposal(operation: .copy) }
    func dropInteraction(_ i: UIDropInteraction, performDrop s: UIDropSession) {
        guard let board else { return }
        let p: CGPoint = s.location(in: board.view), z: CGFloat = board.canvas.zoomScale, o: CGPoint = board.canvas.contentOffset
        let at = CGPoint(x: (p.x + o.x) / z - board.offset.x, y: (p.y + o.y) / z - board.offset.y)
        _ = s.loadObjects(ofClass: NSURL.self) { [weak board] got in
            guard let u = (got.first as? NSURL)?.absoluteString, let link = SourceCard.linkOnly(u) else { return }
            MainActor.assumeIsolated { board?.addLink(link, at: at) }
        }
    }
}

import UIKit
import SwiftUI
import NexusCore

/// A card made here, so that undoing it takes its note out of the Brain again (and Redo puts it back).
final class MadeCard {
    var note: CardNote
    var gone: (path: String, text: String)?
    init(_ note: CardNote) { self.note = note }
}

/// What a card's hold menu does, and cards coming onto the board: from Insert, from a text block.
extension BoardController {
    func cardMenu(_ it: BoardItem) -> [UIMenuElement] {
        let id: String = it.id
        let n: CardNote? = cards.notes[id]
        let gone: Bool = n?.missing != false
        func row(_ title: String, _ symbol: String, _ key: String, off: Bool = false, _ run: @escaping (BoardController) -> Void) -> UIAction {
            let a = UIAction(title: title, image: UIImage(systemName: symbol), attributes: off ? .disabled : []) { [weak self] _ in
                if let self { run(self) }
            }
            a.accessibilityIdentifier = key
            return a
        }
        var first: [UIMenuElement] = []
        if !readOnly {
            // (the menu shows its first three beside each other, the rest behind its arrow)
            first.append(row("Edit", "pencil", "card-edit-it", off: gone) { $0.openCardEditor(id) })
            let now: String? = it.string("color")
            var colours: [UIMenuElement] = []
            let white = UIAction(title: "White", image: BoardController.cardDot(nil), state: now == nil ? .on : .off) { [weak self] _ in self?.colourCard(id, nil) }
            white.accessibilityIdentifier = "card-color-none"
            colours.append(white)
            for c in CardColor.allCases {
                let a = UIAction(title: c.title, image: BoardController.cardDot(c), state: now == c.rawValue ? .on : .off) { [weak self] _ in self?.colourCard(id, c) }
                a.accessibilityIdentifier = "card-color-" + c.rawValue
                colours.append(a)
            }
            let folded: Bool = BoardCards.isFolded(it)
            first.append(UIMenu(title: "Colour…", image: UIImage(systemName: "paintpalette"), children: colours))
            first.append(row(folded ? "Unfold" : "Fold to its title", folded ? "chevron.down" : "chevron.up", "card-fold") { $0.foldCard(id) })
        }
        let inBrain: Bool = n.map { $0.path.hasPrefix("brain/") && !$0.id.isEmpty } ?? false
        first.append(row(inBrain ? "Open the card" : "Open the note", inBrain ? "note.text" : "doc.text", "card-open", off: gone) { $0.openCardNote(id) })
        first.append(row("On these boards…", "rectangle.on.rectangle", "card-boards", off: gone) { b in
            // (the menu that is closing goes first)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { b.showCardBoards(id, at: b.cardFoot(id)) }
        })
        if !readOnly {
            first.append(row("Put on another board…", "rectangle.badge.plus", "card-put", off: gone || n?.id.isEmpty != false) { $0.putCardElsewhere(id) })
            first.append(row("Link to…", "link", "card-link") { $0.startLink(from: .object([("on", .string(id))])) })
        }
        var out: [UIMenuElement] = [UIMenu(title: "", options: .displayInline, children: first)]
        guard !readOnly else { return out }

        let remove = UIAction(title: "Remove from the board", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in self?.removeCard(id) }
        remove.accessibilityIdentifier = "card-remove"
        out.append(UIMenu(title: "", options: .displayInline, children: [
            row("Make it a plain text block", "textformat", "card-to-text", off: gone) { $0.cardToText(id) },
            remove,
        ]))
        return out
    }

    /// A colour's dot, ringed so the pale ones show on a menu.
    static func cardDot(_ c: CardColor?) -> UIImage {
        let img: UIImage = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { _ in
            let p = UIBezierPath(ovalIn: CGRect(x: 1, y: 1, width: 18, height: 18))
            BlockLook.rgb(c?.light ?? CardColor.plainLight).setFill()
            p.fill()
            UIColor(white: 0.45, alpha: 0.6).setStroke()
            p.stroke()
        }
        return img.withRenderingMode(.alwaysOriginal)
    }

    private func cardFoot(_ id: String) -> CGPoint {
        guard let it = content.items.first(where: { $0.id == id }) else { return CGPoint(x: visibleBoard.midX, y: visibleBoard.midY) }
        let b: CGRect = box(of: it)
        return CGPoint(x: b.midX, y: b.maxY)
    }

    private func changeCard(_ id: String, _ name: String, _ f: (BoardItem) -> BoardItem) {
        guard !readOnly else { return }
        changeItems(name) { c in
            if let i = c.items.firstIndex(where: { $0.id == id }) { c.items[i] = f(c.items[i]) }
        }
    }

    func colourCard(_ id: String, _ c: CardColor?) {
        guard content.items.first(where: { $0.id == id })?.string("color") != c?.rawValue else { return }
        changeCard(id, "Colour") { $0.with("color", c.map { .string($0.rawValue) }) }
    }

    func foldCard(_ id: String) {
        changeCard(id, "Fold") { $0.with("fold", BoardCards.isFolded($0) ? nil : .bool(true)) }
    }

    func removeCard(_ id: String) {
        guard !readOnly else { return }
        if selected == id { selected = nil }
        changeItems("Remove") { c in c.items.removeAll { $0.id == id || BoardLinks.side($0, on: id) != nil } }
        sayWithUndo("Off this board; the card stays in your Brain") { [weak self] in self?.undo() }
    }

    func cardToText(_ id: String) {
        guard let n = cards.notes[id], !n.missing else { return }
        changeItems("Text block") { c in
            guard let i = c.items.firstIndex(where: { $0.id == id }) else { return }
            let it: BoardItem = c.items[i]
            c.items[i] = BoardItem(id: id, type: "text", x: it.x, y: it.y, fields: [("w", .number(it.w ?? BoardCards.width))])
            c.texts[id] = BoardCards.blockWords(n)
        }
        toast("A text block of this board now; the card itself stays in your Brain", hold: 3)
    }

    /// The card's own page over the board (Sources/Cards/CardPage.swift): what is typed there shows here as the sheet goes. A note from
    /// outside the Brain is only read.
    func openCardNote(_ id: String) {
        guard let n = cards.notes[id], let store else { return }
        if n.path.hasPrefix("brain/"), !n.id.isEmpty { openCardPage(n, store); return }
        guard let text = try? FolderAccess.read(root.appendingPathComponent(n.path)) else { toast(CardLook.gone); return }
        let page = NavigationStack {
            BrainItemPage(item: Brain.parseItem(path: n.path, text: text), pages: [], items: [])
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { [weak self] in self?.dismiss(animated: true) } } }
        }
        let host = UIHostingController(rootView: page.environment(store).tint(Theme.accent))
        host.modalPresentationStyle = Device.isPhone ? .pageSheet : .formSheet
        present(host, animated: true)
    }

    private func openCardPage(_ n: CardNote, _ store: NexusStore) {
        saveNow()
        let before: Task<Void, Never> = cards.saving
        Task { [weak self] in
            await before.value // (what the board's own editor is saving is in the file by then)
            guard let self else { return }
            let page = NavigationStack {
                CardPage(id: n.id, over: { [weak self] then in
                    guard let self, self.presentedViewController != nil else { then(); return }
                    self.dismiss(animated: true, completion: then)
                }, go: { PagePushes.ask($0) })
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { [weak self] in self?.dismiss(animated: true) }.accessibilityIdentifier("card-page-done") } }
                    .onDisappear { [weak self] in self?.readCards() }
            }
            let host = UIHostingController(rootView: page.environment(store).tint(Theme.accent))
            host.modalPresentationStyle = .pageSheet
            self.present(host, animated: true)
        }
    }

    // MARK: on another board

    func putCardElsewhere(_ id: String) {
        guard let n = cards.notes[id] else { return }
        let boards: [CardBoardPicker.Row] = Notebook.list(root).flatMap { nb in
            nb.allBoards.map { CardBoardPicker.Row(id: $0.board.path, name: $0.board.name, place: $0.place) }
        }.filter { $0.id != path }
        let picker = CardBoardPicker(boards: boards, onPick: { [weak self] b in
            self?.dismiss(animated: true)
            self?.put(n, on: b)
        }, onCancel: { [weak self] in self?.dismiss(animated: true) })
        let host = UIHostingController(rootView: picker.tint(Theme.accent))
        host.modalPresentationStyle = .formSheet
        present(host, animated: true)
    }

    private func put(_ n: CardNote, on b: CardBoardPicker.Row) {
        let folder = root
        Task { [weak self] in
            let r: Result<[String], Error> = await Task.detached(priority: .userInitiated) {
                Result { try SharedBackend.shared.putCards([n.id], on: b.id, folder: folder) }
            }.value
            guard let self else { return }
            switch r {
            case .success(let items):
                self.store?.didWrite(touched: [b.id])
                self.countCards()
                self.sayWithUndo("On “\(b.name)” too") { [weak self] in self?.take(items, off: b.id) }
            case .failure(let e):
                self.toast(BoardController.cardProblem(e), hold: 3)
            }
        }
    }

    private func take(_ items: [String], off board: String) {
        let folder = root
        Task { [weak self] in
            let ok: Bool = await Task.detached(priority: .userInitiated) {
                (try? SharedBackend.shared.takeCards(items, off: board, folder: folder)) != nil
            }.value
            guard let self else { return }
            if ok { self.store?.didWrite(touched: [board]) } else { self.toast("That couldn't be undone") }
            self.countCards()
        }
    }

    // MARK: a card comes onto the board

    /// Puts a note on the board as a card, near the middle of the view (or its middle at `at`), picked; its item's id.
    @discardableResult
    func placeCard(_ n: CardNote, at: CGPoint? = nil, made: MadeCard? = nil) -> String {
        let v: CGRect = visibleBoard
        // (the middle of what the Cards panel leaves)
        let mid: CGPoint = at ?? CGPoint(x: v.midX - cardsListWidth / 2 / canvas.zoomScale, y: v.midY - 40)
        let p = BoardCards.free(Double(mid.x) - BoardCards.width / 2, Double(mid.y) - 30, among: content.items)
        let id: String = BoardFormat.newId(taken: allIds)
        let it: BoardItem = BoardCards.item(id: id, note: n, board: path, x: p.x, y: p.y)
        // (a list's words are only their start: the note itself is read as the card is drawn)
        if made != nil { cards.notes[id] = n }
        let before: ([BoardItem], [String: String]) = (content.items, content.texts)
        content.items.append(it)
        rebuildItems()
        growThenUndo { [weak self] in
            self?.registerItemsUndo(before, "Add card")
            if let made { self?.registerMade(made) }
        }
        changed()
        selected = id
        return id
    }

    /// A new note in the Brain and its card here, open for typing: its title when it has none yet, else its words.
    func makeCard(_ title: String, at: CGPoint? = nil) {
        guard !readOnly else { return }
        let t: String = title.trimmingCharacters(in: .whitespacesAndNewlines), folder = root
        Task { [weak self] in
            let r: Result<CardNote, Error> = await Task.detached(priority: .userInitiated) {
                Result { try SharedBackend.shared.newCard(title: t.isEmpty ? "New card" : t, folder: folder) }
            }.value
            guard let self else { return }
            switch r {
            case .success(let n):
                self.store?.didWrite(touched: [n.path])
                let id: String = self.placeCard(n, at: at, made: MadeCard(n))
                self.openCardEditor(id, title: t.isEmpty)
            case .failure(let e):
                self.toast(BoardController.cardProblem(e), hold: 3)
            }
        }
    }

    /// A text block becomes a card where it is, with the same id, so links to the block go on pointing at it.
    func blockToCard(_ id: String) {
        guard !readOnly else { return }
        if writing != nil { endWriting() }
        let md: String = content.texts[id] ?? ""
        let words = BoardCards.splitTitle(md)
        guard !words.title.isEmpty || !words.text.isEmpty else { toast("Write something in it first."); return }
        let folder = root
        Task { [weak self] in
            let r: Result<CardNote, Error> = await Task.detached(priority: .userInitiated) {
                Result { try SharedBackend.shared.newCard(title: words.title, text: words.text, folder: folder) }
            }.value
            guard let self else { return }
            switch r {
            case .success(let n):
                self.store?.didWrite(touched: [n.path])
                // (typed in, or gone, while the note was made: it stays a block)
                guard let it = self.content.items.first(where: { $0.id == id }), it.type == "text", self.content.texts[id] ?? "" == md, self.writing?.id != id else { return }
                var card: BoardItem = BoardCards.item(id: id, note: n, board: self.path, x: it.x, y: it.y)
                card = card.with("w", .number(max(200, it.w ?? BoardCards.width)))
                self.cards.notes[id] = n
                self.changeItems("Make it a card") { c in
                    if let i = c.items.firstIndex(where: { $0.id == id }) { c.items[i] = card }
                    c.texts[id] = nil
                }
                self.registerMade(MadeCard(n))
            case .failure(let e):
                self.toast(BoardController.cardProblem(e), hold: 3)
            }
        }
    }

    // MARK: undoing a new card

    /// Goes in the same Undo step as the item it was made with.
    private func registerMade(_ m: MadeCard) {
        guard let um = canvas.undoManager else { return }
        um.registerUndo(withTarget: self) { me in MainActor.assumeIsolated { me.unmakeCard(m) } }
    }

    /// The note goes with its card, unless something was done with it since: other words, or another board.
    private func unmakeCard(_ m: MadeCard) {
        canvas.undoManager?.registerUndo(withTarget: self) { me in MainActor.assumeIsolated { me.remakeCard(m) } }
        let before: Task<Void, Never> = cards.saving, folder = root, board = path
        let probe: BoardItem = BoardCards.item(id: "probe", note: m.note, board: board, x: 0, y: 0)
        cards.saving = Task { [weak self] in
            await before.value
            guard let self, !self.content.items.contains(where: { $0.string("card") == m.note.id }) else { return }
            let gone: (path: String, text: String)? = await Task.detached(priority: .utility) { () -> (path: String, text: String)? in
                let core = SharedBackend.shared
                guard !m.note.id.isEmpty, let now = try? core.cardNotes([probe], board: board, folder: folder).first, !now.missing,
                      now.title == m.note.title, now.text == m.note.text, now.topics == m.note.topics,
                      let on = try? core.boards(of: now, folder: folder), !on.contains(where: { $0.path != board }),
                      let v = try? core.call("brainRemove", [("id", .string(m.note.id))], folder: folder),
                      let p = v["path"]?.string, let t = v["text"]?.string else { return nil }
                return (path: p, text: t)
            }.value
            guard let gone else { return }
            m.gone = gone
            self.store?.didWrite(touched: [gone.path])
        }
    }

    private func remakeCard(_ m: MadeCard) {
        registerMade(m)
        let before: Task<Void, Never> = cards.saving, folder = root
        cards.saving = Task { [weak self] in
            await before.value
            guard let gone = m.gone else { return }
            m.gone = nil
            _ = await Task.detached(priority: .userInitiated) {
                try? SharedBackend.shared.call("brainRestore", [("path", .string(gone.path)), ("text", .string(gone.text))], folder: folder)
            }.value
            self?.store?.didWrite(touched: [gone.path])
            self?.cardFilesChanged(nil)
        }
    }
}

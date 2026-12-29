import NexusCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Words in a PDF a card can be made from: a highlight (Nexus's own, or one the PDF came with), or words picked.
struct PdfLight: Equatable {
    var words: PdfHighlight
    /// its lines, in the page's space
    var boxes: [CGRect]
    var page: Int { words.page }

    var bounds: CGRect { boxes.dropFirst().reduce(boxes.first ?? .zero) { $0.union($1) } }
}

/// Reading highlights out of a PDF's pages: the words under one, its colour, and which lines are one highlight.
@MainActor
enum PdfLights {
    static let kinds: Set<String> = ["Highlight", "Underline", "StrikeOut", "Squiggly"]
    /// the words under a plain highlight, kept while it exists: Comments asks for them each time it is drawn
    private static let read = NSMapTable<PDFAnnotation, NSString>.weakToStrongObjects()

    static func of(_ m: PdfMark) -> PdfLight? {
        guard let q = m.quote, !q.isEmpty else { return nil }
        let boxes = lines(m.quads ?? [])
        let top = boxes.map { Double($0.maxY) }.max() ?? 0
        return PdfLight(words: PdfHighlight(mark: m.id, page: m.page, top: top, quote: q, note: m.text, color: m.color), boxes: boxes)
    }

    /// `parts`: the lines of one highlight (`joined`)
    static func of(_ parts: [PDFAnnotation], page p: PDFPage, index: Int) -> PdfLight? {
        guard let first = parts.first, kinds.contains(first.type ?? "") else { return nil }
        let boxes: [CGRect] = parts.flatMap { lines($0) }
        var quote = ""
        if let kept = read.object(forKey: first), parts.count == 1 { quote = kept as String } else {
            quote = under(boxes, on: p)
            if parts.count == 1 { read.setObject(quote as NSString, forKey: first) }
        }
        guard !quote.isEmpty else { return nil }
        let note = (first.contents ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let top = boxes.map { Double($0.maxY) }.max() ?? 0
        return PdfLight(words: PdfHighlight(page: index, top: top, quote: quote, note: note, color: StrokeExport.hex(first.color.withAlphaComponent(1))), boxes: boxes)
    }

    /// words picked: over a page's end, the ones on the page they begin on
    static func of(_ sel: PDFSelection, in d: PDFDocument?) -> PdfLight? {
        guard let d, let p = sel.pages.first else { return nil }
        let on = sel.selectionsByLine().filter { $0.pages.contains(p) }
        let boxes: [CGRect] = on.map { $0.bounds(for: p) }.filter { $0.width > 0.5 && $0.height > 0.5 }
        let quote = squeezed(on.compactMap(\.string))
        guard !quote.isEmpty, !boxes.isEmpty else { return nil }
        let top = boxes.map { Double($0.maxY) }.max() ?? 0
        return PdfLight(words: PdfHighlight(page: d.index(for: p), top: top, quote: quote), boxes: boxes)
    }

    /// Everything on a page a card can be made from.
    static func on(_ p: PDFPage, index: Int) -> [PdfLight] {
        var out: [PdfLight] = p.annotations.compactMap { a in (a as? PdfMarkAnnotation).flatMap { of($0.mark) } }
        out += joined(p.annotations).compactMap { of($0, page: p, index: index) }
        return out
    }

    /// The plain highlights of a page, each as its lines. Nexus on the iPad marks each line of picked words with a highlight of its
    /// own (PdfTab.mark), all with the same second on them: those, one under the other, are one highlight.
    static func joined(_ all: [PDFAnnotation]) -> [[PDFAnnotation]] {
        var out: [[PDFAnnotation]] = []
        for a in all where !(a is PdfMarkAnnotation) && kinds.contains(a.type ?? "") {
            if let last = out.last?.last, goesOn(last, a) { out[out.count - 1].append(a) } else { out.append([a]) }
        }
        return out
    }

    private static func goesOn(_ a: PDFAnnotation, _ b: PDFAnnotation) -> Bool {
        guard a.type == "Highlight", b.type == "Highlight", let x = a.modificationDate, let y = b.modificationDate,
              Int(x.timeIntervalSince1970) == Int(y.timeIntervalSince1970), a.userName == b.userName,
              (a.contents ?? "").isEmpty, (b.contents ?? "").isEmpty else { return false }
        guard StrokeExport.hex(a.color) == StrokeExport.hex(b.color) else { return false }
        let h = max(a.bounds.height, b.bounds.height), gap = a.bounds.minY - b.bounds.maxY
        return b.bounds.midY < a.bounds.midY && gap > -h * 0.6 && gap < h * 1.5
    }

    /// a plain highlight's lines: its quads (PDFKit keeps them from the annotation's corner), or its own box
    static func lines(_ a: PDFAnnotation) -> [CGRect] {
        let pts: [CGPoint] = (a.quadrilateralPoints ?? []).map { $0.cgPointValue }
        let o = a.bounds.origin, room = a.bounds.insetBy(dx: -6, dy: -6)
        var out: [CGRect] = []
        var i = 0
        while i + 3 < pts.count {
            let four = pts[i..<(i + 4)]
            let xs = four.map(\.x), ys = four.map(\.y)
            let r = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
            let moved = r.offsetBy(dx: o.x, dy: o.y)
            if room.contains(moved) { out.append(moved) } else if room.contains(r) { out.append(r) } else { return [a.bounds] }
            i += 4
        }
        return out.isEmpty ? [a.bounds] : out
    }

    /// a Nexus mark's quads (eight numbers a line, in the page's space)
    static func lines(_ q: [Double]) -> [CGRect] {
        var out: [CGRect] = []
        var i = 0
        while i + 7 < q.count {
            let xs = [q[i], q[i + 2], q[i + 4], q[i + 6]], ys = [q[i + 1], q[i + 3], q[i + 5], q[i + 7]]
            out.append(CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!))
            i += 8
        }
        return out
    }

    /// the words under some lines (a thinner strip of each: the lines above and below reach into a highlight's box)
    private static func under(_ boxes: [CGRect], on p: PDFPage) -> String {
        let got: [String] = boxes.compactMap { b in p.selection(for: b.insetBy(dx: 0, dy: b.height * 0.3))?.string }
        return squeezed(got)
    }
    private static func squeezed(_ s: [String]) -> String { s.joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}

/// The cards of one open PDF (the laptop's pdf/cards.tsx): which highlight has one, making them, putting them on a board, and
/// showing where a card was read. A card is a note in the Brain that remembers its page. No Claude: its title is its first phrase.
@MainActor @Observable
final class PdfCards {
    /// what is asked or shown over the PDF
    enum Sheet: Identifiable {
        case board([PdfLight])
        case card(CardNote)
        case on(CardNote, [SharedBackend.OnBoard])
        var id: String {
            switch self {
            case .board: return "board"
            case .card(let c): return "card " + c.path
            case .on(let c, _): return "on " + c.path
            }
        }
    }

    private(set) var cards: [CardNote] = []
    /// this device's core knows cards, and the folder can be written: without, nothing of them is shown
    private(set) var on = false
    var sheet: Sheet?
    /// the plain highlight pressed on the page: its bar shows
    var picked: PdfLight?
    /// a card's words are lit on the page
    private(set) var flashing = false
    /// goes up when a card's place is shown: the iPhone's side gets out of its way
    private(set) var shown = 0

    @ObservationIgnored private weak var tab: PdfTab?
    @ObservationIgnored private weak var store: NexusStore?
    /// a PDF from outside the folder: its cards can't name it, so they are known only while it is open
    @ObservationIgnored private var loose: [CardNote] = []
    /// one after another: two quick presses are one card
    @ObservationIgnored private var line: Task<Void, Never>?
    @ObservationIgnored private var reload: Task<Void, Never>?
    @ObservationIgnored private var flash: Task<Void, Never>?

    init(_ t: PdfTab) { tab = t }

    // MARK: reading

    func start(_ s: NexusStore) {
        store = s
        reload?.cancel()
        reload = Task { await load() }
    }

    /// Something in the folder changed (a card, a board): read again, once it is quiet.
    func changed() {
        guard store != nil else { return }
        reload?.cancel()
        reload = Task {
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { await load() }
        }
    }

    @discardableResult
    private func load() async -> [CardNote] {
        guard let store, store.snapshot.isDataFolder, store.snapshot.readOnlyReason == nil else { on = false; return [] }
        let folder = store.folder
        guard let rel = tab?.dataPath else {
            on = await Task.detached(priority: .userInitiated) { SharedBackend.shared.knows("cardsFrom", folder: folder) }.value
            cards = loose
            return loose
        }
        do {
            let got: [CardNote] = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.cards(from: rel, folder: folder) }.value
            cards = got
            on = true
            return got
        } catch {
            if "\(error)".hasPrefix("unknown command") { on = false }
            return cards
        }
    }

    func of(_ l: PdfLight) -> CardNote? { l.words.card(in: cards) }

    /// every highlight of the PDF, in order
    func all() -> [PdfLight] {
        guard let d = tab?.doc else { return [] }
        var out: [PdfLight] = []
        for i in 0..<d.pageCount {
            guard let p = d.page(at: i) else { continue }
            out += PdfLights.on(p, index: i).sorted { $0.words.top > $1.words.top }
        }
        return out
    }

    /// a press on the page: the plain highlight under it
    func press(_ at: CGPoint, on p: PDFPage, index: Int) {
        guard on else { return }
        let lights = PdfLights.joined(p.annotations).compactMap { PdfLights.of($0, page: p, index: index) }
        let hit = lights.last { l in l.boxes.contains { $0.insetBy(dx: -2, dy: -2).contains(at) } }
        if picked != hit { picked = hit }
    }

    // MARK: making

    private func made(_ l: PdfLight) -> CardDrag.Make { l.words.make(source: tab?.dataPath, name: tab?.name ?? "") }
    /// (the laptop says the same in more words than this device's bar holds)
    private var place: String { tab?.dataPath == nil ? ", with this PDF’s name and page in words" : ", in your Brain" }

    private func say(_ words: String, undo: (@MainActor () -> Void)? = nil, also: NexusStore.ToastAction? = nil) {
        guard let store else { return }
        var bar = NexusStore.Toast(message: words)
        if let undo { bar.action = NexusStore.ToastAction(label: "Undo", testId: "toast-undo-action", run: undo) }
        bar.also = also
        store.toast = bar
    }

    private func next(_ f: @escaping @MainActor (NexusStore) async throws -> Void) {
        let before = line
        line = Task { [weak self] in
            await before?.value
            guard let self, let store = self.store else { return }
            do { try await f(store) } catch { self.say("\(error)") }
        }
    }

    private func create(_ l: PdfLight, _ store: NexusStore) async throws -> CardNote {
        let folder = store.folder, m = made(l)
        var n: CardNote = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.newCard(m, folder: folder) }.value
        store.didWrite(touched: [n.path])
        n.page = l.page + 1
        if n.text.isEmpty { n.text = m.text }
        if tab?.dataPath == nil { loose.append(n) }
        return n
    }

    private func drop(_ gone: [CardNote], _ store: NexusStore) async {
        let folder = store.folder, ids = gone.map(\.id)
        await Task.detached(priority: .userInitiated) { for id in ids { try? SharedBackend.shared.dropCard(id, folder: folder) } }.value
        loose.removeAll { ids.contains($0.id) }
        store.didWrite(touched: gone.map(\.path))
        await load()
    }

    func make(_ l: PdfLight) {
        picked = nil
        next { [weak self] store in
            guard let self else { return }
            if let had = l.words.card(in: await self.load()) {
                self.say("It has a card already: “\(had.title)”", also: .init(label: "Open", testId: "pdf-card-toast-open", run: { [weak self] in self?.sheet = .card(had) }))
                return
            }
            let n = try await self.create(l, store)
            await self.load()
            self.say("Card made" + self.place, undo: { [weak self] in self?.next { [weak self] s in await self?.drop([n], s) } },
                     also: .init(label: Device.isPhone ? "To a board…" : "Put on a board…", testId: "pdf-card-toast-board", run: { [weak self] in self?.sheet = .board([l]) }))
        }
    }

    /// the cards of these highlights in order, the missing ones made
    private func every(_ ls: [PdfLight], _ store: NexusStore) async throws -> (all: [CardNote], made: [CardNote]) {
        var seen = await load()
        var out: [CardNote] = [], new: [CardNote] = []
        let ordered = ls.sorted { $0.page != $1.page ? $0.page < $1.page : $0.words.top > $1.words.top }
        for l in ordered {
            var c: CardNote
            if let had = l.words.card(in: seen) { c = had } else {
                c = try await create(l, store)
                new.append(c)
                seen.append(c)
            }
            if !out.contains(where: { $0.id == c.id }) { out.append(c) }
        }
        return (out, new)
    }

    func makeAll() {
        let ls = all()
        next { [weak self] store in
            guard let self else { return }
            let new = try await self.every(ls, store).made
            await self.load()
            guard !new.isEmpty else { self.say("Every highlight has its card already"); return }
            self.say("\(new.count) card\(new.count > 1 ? "s" : "") made" + self.place, undo: { [weak self] in self?.next { [weak self] s in await self?.drop(new, s) } },
                     also: .init(label: Device.isPhone ? "To a board…" : "Put them on a board…", testId: "pdf-card-toast-board", run: { [weak self] in self?.sheet = .board(ls) }))
        }
    }

    // MARK: boards

    func askBoard(_ ls: [PdfLight]) {
        picked = nil
        sheet = .board(ls)
    }

    func put(_ ls: [PdfLight], on board: String) {
        sheet = nil
        next { [weak self] store in
            guard let self else { return }
            let folder = store.folder
            let (cards, new) = try await self.every(ls, store)
            let ids = cards.map(\.id)
            let items: [String] = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.putCards(ids, on: board, folder: folder) }.value
            store.boardsChanged(touched: [board])
            await self.load()
            let name = ((board as NSString).lastPathComponent as NSString).deletingPathExtension
            self.say((ids.count > 1 ? "\(ids.count) cards" : "Card") + " on " + name, undo: { [weak self] in
                self?.next { [weak self] s in
                    try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.takeCards(items, off: board, folder: folder) }.value
                    s.boardsChanged(touched: [board])
                    await self?.drop(new, s)
                }
            }, also: .init(label: "Open", testId: "pdf-card-toast-open", run: { [weak self] in
                guard let first = cards.first, let item = items.first else { return }
                self?.openBoard(board, of: first, item: item)
            }))
        }
    }

    /// The board, at the card just put there.
    private func openBoard(_ path: String, of c: CardNote, item: String) {
        next { store in
            let folder = store.folder
            let found: [SharedBackend.OnBoard] = await Task.detached(priority: .userInitiated) { (try? SharedBackend.shared.boards(of: c, folder: folder)) ?? [] }.value
            let spots = found.first { $0.path == path }?.spots ?? []
            Self.go(path, spots.first { $0.id == item } ?? spots.first, store)
        }
    }

    /// Its card mark pressed: the one board it is on, else the ones to choose from.
    func boards(_ c: CardNote) {
        next { [weak self] store in
            let folder = store.folder
            let found: [SharedBackend.OnBoard] = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.boards(of: c, folder: folder) }.value
            if found.count == 1, let b = found.first, b.spots.count == 1 { Self.go(b.path, b.spots[0], store) } else { self?.sheet = .on(c, found) }
        }
    }

    /// Nexus PDF goes away (its tabs stay) and the board opens at the card.
    static func go(_ board: String, _ at: SharedBackend.OnBoard.Spot?, _ store: NexusStore) {
        NexusPdf.shared.afterClose = nil
        NexusPdf.shared.shown = false
        let focus = at.map { CGRect(x: $0.x - 240, y: $0.y - 200, width: 800, height: 600) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { store.openBoard = .init(path: board, focus: focus) }
    }

    // MARK: dragging

    /// A highlight's row, dragged: its card, or what to make one from, for a board of Nexus's; its words for any other app.
    func provider(_ l: PdfLight) -> NSItemProvider {
        let drag = of(l).map { CardDrag($0) } ?? CardDrag(make: made(l))
        let data = drag.data, words = l.words.quote
        let p = NSItemProvider()
        p.registerDataRepresentation(forTypeIdentifier: CardDrag.type, visibility: .ownProcess) { done in done(data, nil); return nil }
        p.registerDataRepresentation(forTypeIdentifier: UTType.utf8PlainText.identifier, visibility: .all) { done in done(Data(words.utf8), nil); return nil }
        p.suggestedName = drag.make?.title ?? of(l)?.title
        return p
    }

    // MARK: back to its place

    /// The page a card was read on, its words lit for a moment.
    func show(_ c: CardNote) {
        guard let t = tab, let d = t.doc, let page = c.page, let p = d.page(at: page - 1) else { return }
        shown += 1
        guard let sel = Self.place(of: c, on: p, tab: t) else { t.go(page: page - 1); return }
        sel.color = Kit.ui.accent.withAlphaComponent(0.4)
        t.view?.go(to: sel)
        t.view?.highlightedSelections = [sel]
        flashing = true
        flash?.cancel()
        let secs: Double = ProcessInfo.processInfo.arguments.contains("-NexusTestSlowToast") ? 10 : 2.2
        flash = Task { [weak self] in
            try? await Task.sleep(for: .seconds(secs))
            guard !Task.isCancelled, let self, let t = self.tab else { return }
            // (what Find lights, as it was)
            t.view?.highlightedSelections = t.found.isEmpty ? nil : t.found
            self.flashing = false
        }
    }

    /// by its words, else by the mark it was made from (words changed since, a scan)
    private static func place(of c: CardNote, on p: PDFPage, tab t: PdfTab) -> PDFSelection? {
        if let text = p.string, let r = PdfHighlight.range(of: BoardCards.quoteOf(c.text), in: text), let sel = p.selection(for: r) { return sel }
        guard let id = c.mark, let m = t.annotation(id)?.mark, let box = PdfLights.of(m)?.bounds, !box.isEmpty else { return nil }
        return p.selection(for: box)
    }

    /// Opens the PDF a card came from, at its page with its words lit, from anywhere in the app. False when the card doesn't come from
    /// a PDF of the data folder (a web page, a recording): nothing happens then.
    @discardableResult
    static func openSource(of card: CardNote, store: NexusStore) -> Bool {
        guard let file = card.sourceFile, file.lowercased().hasSuffix(".pdf") else { return false }
        let pdf = NexusPdf.shared, root = store.folder
        // on the iPhone a board covers the app, and Nexus PDF can't come over it: the board goes away first and comes back after
        if Device.isPhone, !pdf.shown, let board = store.openBoard {
            store.openBoard = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                pdf.open(path: file, root: root, card: card)
                pdf.afterClose = { store.openBoard = .init(path: board.path, focus: board.focus) }
            }
        } else {
            pdf.open(path: file, root: root, card: card)
        }
        return true
    }
}

extension NexusPdf {
    /// A PDF of the data folder at the place a card was read.
    func open(path: String, root: URL, card: CardNote) {
        let url = root.appendingPathComponent(path)
        open(url, root: root, page: card.page.map { $0 - 1 })
        guard let t = active else { return }
        // (one already on the screen shows it now; else its page does once it is there, PdfCanvasView.show)
        if t.view?.window != nil { t.cards.show(card) } else { t.startCard = card }
    }
}

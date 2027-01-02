import UIKit
import PencilKit
import NexusCore

/// What reading a board makes: its content, and its ink as PencilKit's with the ledger that ties each canvas stroke to its id.
/// Made by `BoardController.read`, which touches nothing of a controller's, so a big board's is made away from the main thread.
struct BoardRead: @unchecked Sendable {
    var content: BoardContent
    var problem: String?
    var stamps: [String: String]
    var offset: CGPoint
    var ledger: InkLedger
    var drawing: PKDrawing
    /// seconds it took
    var took: Double
    /// Only the ink near where the board is first looked at is in `drawing` (and the ledger); the rest follows (`openInBackground`).
    var firstLook = false
}

/// Opening a big board without freezing the app. Reading a board's tiles and turning every stroke into PencilKit's ran on the main
/// thread, so a long lesson's board (thousands of strokes) held the whole app for seconds as it opened, and again each time the
/// laptop changed it (the Nov 16 lag fix's open follow-up). A board whose tiles come to `backgroundBytes` or more is now read on
/// another thread behind an "Opening…" cover; a smaller one is read at once, as before, so it never flashes.
extension BoardController {
    /// The size of a board's tiles from which it is read in the background (about 400 handwritten lines).
    static let backgroundBytes = 1_000_000

    /// The board's tiles' size on disk (a listing, no reading).
    nonisolated static func tileBytes(_ board: URL) -> Int {
        let dir = board.appendingPathComponent("tiles")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    /// Reads a board's files and makes its ink. Runs on any thread.
    nonisolated static func read(_ url: URL, pad: CGFloat, markSize: CGFloat) -> BoardRead {
        withInk(readFiles(url, pad: pad, markSize: markSize))
    }

    /// A board's files read, without its ink made yet (`withInk`). Runs on any thread.
    nonisolated static func readFiles(_ url: URL, pad: CGFloat, markSize: CGFloat) -> BoardRead {
        let t0 = CFAbsoluteTimeGetCurrent()
        var content = BoardContent()
        var problem: String?
        do { content = try BoardFiles.load(url) } catch { problem = "\(error)" }
        let stamps = fileStamps(of: url)
        // the ink is placed so nothing on the board sits left of or above the canvas's start (as contentBounds(includeInk: false))
        var r = CGRect.null
        for s in content.strokes { for p in s.points { r = r.union(CGRect(x: p[0], y: p[1], width: 0.1, height: 0.1)) } }
        for it in content.items where !BoardLinks.isLink(it) {
            r = r.union(it.type == "mark" ? CGRect(x: it.x, y: it.y, width: markSize, height: markSize) : boardBox(it))
        }
        let b: CGRect? = r.isNull ? nil : r
        let offset = CGPoint(x: max(pad, pad - (b?.minX ?? 0)), y: max(pad, pad - (b?.minY ?? 0)))
        return BoardRead(content: content, problem: problem, stamps: stamps, offset: offset, ledger: InkLedger(), drawing: PKDrawing(),
                         took: CFAbsoluteTimeGetCurrent() - t0)
    }

    /// The read with its ink made: every stroke, or (`near`, board units) only those with a point in that box, when they are
    /// fewer than `firstLookShare` of the board's; nil then (no point in coming in twice). Runs on any thread.
    nonisolated static func withInk(_ files: BoardRead, near: CGRect?) -> BoardRead? {
        let t0 = CFAbsoluteTimeGetCurrent()
        var r = files
        var strokes = files.content.strokes
        if let near {
            var close: [BoardStroke] = []
            for s in files.content.strokes {
                var i: Int = 0
                while i < s.points.count {
                    let p: [Double] = s.points[i]
                    if p.count >= 2, near.contains(CGPoint(x: p[0], y: p[1])) { close.append(s); break }
                    i += 4 // every fourth point is plenty to tell where a stroke is
                }
            }
            strokes = close
            let most = Double(files.content.strokes.count) * firstLookShare
            guard Double(strokes.count) < most else { return nil }
        }
        r.ledger = InkLedger()
        r.drawing = r.ledger.drawing(strokes, offset: files.offset)
        r.firstLook = near != nil
        r.took = files.took + CFAbsoluteTimeGetCurrent() - t0
        return r
    }

    /// Where a board never opened here is first looked at (board units, with room round it): its start, the top left of what is
    /// on it (a printout's top when it has one), about two screens' worth at actual size.
    nonisolated static func startBox(_ c: BoardContent, size: CGSize) -> CGRect? {
        var minX = Double.infinity, minY = Double.infinity
        if let pdf = c.items.first(where: { $0.type == "pdf" }) {
            minX = pdf.x; minY = pdf.y
        } else {
            for s in c.strokes {
                guard let p = s.points.first, p.count >= 2 else { continue }
                minX = min(minX, p[0]); minY = min(minY, p[1])
            }
            for it in c.items where !BoardLinks.isLink(it) { minX = min(minX, it.x); minY = min(minY, it.y) }
        }
        guard minX.isFinite, minY.isFinite else { return nil }
        return CGRect(x: CGFloat(minX) - 120, y: CGFloat(minY) - 120, width: size.width * 2 + 240, height: size.height * 2 + 240)
    }

    /// The whole board's ink made in one go, as `read`.
    nonisolated static func withInk(_ files: BoardRead) -> BoardRead { withInk(files, near: nil) ?? files }

    /// A board with this many strokes or more first shows the ink where it is looked at, then the rest (`openInBackground`).
    nonisolated static let firstLookStrokes = 1500
    /// ... when that ink is less than this share of the board's.
    nonisolated static let firstLookShare = 0.6

    /// Where this board will first be looked at (board units, with room round it), from where it was left: nil when it was
    /// never opened here, or it opens on a question (then the whole board comes in at once).
    func firstLookBox() -> CGRect? {
        guard focus == nil, let a = UserDefaults.standard.array(forKey: "board.place." + path) as? [Double], a.count == 3, a[2] > 0
        else { return nil }
        let z = CGFloat(a[2])
        let size = view.bounds.width > 0 ? view.bounds.size : CGSize(width: 1000, height: 1300)
        let w = size.width / z, h = size.height / z
        return CGRect(x: CGFloat(a[0]) - w * 0.25, y: CGFloat(a[1]) - h * 0.25, width: w * 1.5, height: h * 1.5)
    }

    // MARK: opening

    /// A big board starts reading on another thread (true); a small one, a replay or a copy for a picture is read at once (false).
    /// A very big one (`firstLookStrokes`) opened here before comes in twice (Dec 4 2026): first the ink near where it was left,
    /// so it is on screen as soon as its files are read, then the rest, a moment later. Between the two it can be looked at and
    /// scrolled but not changed (`inkComing` makes it read-only), since a save then would write the board without the rest.
    func openInBackground() -> Bool {
        guard !replay, Self.tileBytes(boardURL) >= Self.backgroundBytes else { return false }
        opening = true
        HangWatch.note("board: reading \(path) in the background")
        let url = boardURL, pad = pad, mark = MarkView.size, left = firstLookBox()
        // never opened here (a board written on the laptop): the first look is its start, where it opens (an iPad, not on a question)
        let size = view.bounds.width > 0 ? view.bounds.size : CGSize(width: 1000, height: 1300)
        let startsAtTop = focus == nil && size.width >= BoardBar.compactWidth
        DispatchQueue.global(qos: .userInitiated).async {
            let files = BoardController.readFiles(url, pad: pad, markSize: mark)
            let look = left ?? (startsAtTop ? BoardController.startBox(files.content, size: size) : nil)
            if let look, files.content.strokes.count >= BoardController.firstLookStrokes,
               let first = BoardController.withInk(files, near: look) {
                Task { @MainActor [weak self] in self?.finishOpening(first) }
                let all = BoardController.withInk(files)
                Task { @MainActor [weak self] in self?.restArrived(all) }
            } else {
                let r = BoardController.withInk(files)
                Task { @MainActor [weak self] in self?.finishOpening(r) }
            }
        }
        return true
    }

    /// The board is read (or its first look is): it comes in, the bar and the tools catch up, the view goes where it would have
    /// gone, the cover fades.
    func finishOpening(_ r: BoardRead) {
        guard opening else { return }
        opening = false
        readTook = r.took
        HangWatch.note("board: read \(path) in \(Int(r.took * 1000)) ms (\(r.content.strokes.count) strokes\(r.firstLook ? ", \(r.drawing.strokes.count) near where it was left first" : ""))")
        apply(r)
        if r.firstLook {
            inkComing = true
            firstLookCount = canvas.drawing.strokes.count
            firstLookTook = r.took
        }
        focusLinkEnd()
        applyTool()
        updateBar()
        view.setNeedsLayout()
        view.layoutIfNeeded() // viewDidLayoutSubviews: back where it was left, or the start
        hideOpeningCover()
        if hasAppeared, !inkComing { arrived() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.redPenLoad() }
    }

    /// The rest of a very big board's ink, after its first look: the whole ink goes on the canvas (in the files' order, so the
    /// next save writes the tiles as they were) and the board can be changed.
    func restArrived(_ r: BoardRead) {
        guard inkComing else { return } // closed, or read again meanwhile
        inkComing = false
        // the canvas still holds the first look's ink (nothing put the whole board on it meanwhile)
        if canvas.drawing.strokes.count == firstLookCount {
            ledger = r.ledger
            shifting = true
            canvas.drawing = r.drawing
            strokeCount = canvas.drawing.strokes.count
            shifting = false
            canvas.undoManager?.removeAllActions()
            inkTrail = []
            noteInk()
            sectionsRead(firstLook: false)
            drawSections()
            drawArrows()
        }
        readTook = r.took
        HangWatch.note("board: the rest of \(path)'s ink in, \(Int(r.took * 1000)) ms after opening began")
        applyTool()
        updateBar()
        if hasAppeared { arrived() }
    }

    /// Over the whole board while it is read: the paper, "Opening <name>…" and a way back. It shows its words only after a
    /// moment, so a board read quickly just appears.
    func showOpeningCover() {
        let cover = UIView(frame: view.bounds)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.backgroundColor = view.backgroundColor
        cover.accessibilityIdentifier = "board-opening-cover"

        let spin = UIActivityIndicatorView(style: .medium)
        spin.startAnimating()
        let label = UILabel()
        label.text = "Opening \(boardName)…"
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.textColor = .secondaryLabel
        label.accessibilityIdentifier = "board-opening"
        let stack = UIStackView(arrangedSubviews: [spin, label])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.alpha = 0
        cover.addSubview(stack)

        var c = UIButton.Configuration.plain()
        c.image = UIImage(systemName: isSidePane ? "xmark" : "chevron.backward")
        c.baseForegroundColor = .label
        let back = UIButton(configuration: c, primaryAction: UIAction { [weak self] _ in self?.close() })
        back.accessibilityLabel = isSidePane ? "Close this pane" : "Close the board"
        back.translatesAutoresizingMaskIntoConstraints = false
        cover.addSubview(back)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: cover.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: cover.centerYAnchor),
            back.leadingAnchor.constraint(equalTo: cover.safeAreaLayoutGuide.leadingAnchor, constant: 6),
            back.topAnchor.constraint(equalTo: cover.safeAreaLayoutGuide.topAnchor, constant: 4),
            back.widthAnchor.constraint(equalToConstant: 44),
            back.heightAnchor.constraint(equalToConstant: 44),
        ])
        view.addSubview(cover)
        openingCover = cover
        UIView.animate(withDuration: 0.2, delay: 0.3, options: [.allowUserInteraction]) { stack.alpha = 1 }
    }

    func hideOpeningCover() {
        guard let cover = openingCover else { return }
        openingCover = nil
        cover.isUserInteractionEnabled = false
        UIView.animate(withDuration: 0.15, animations: { cover.alpha = 0 }, completion: { _ in cover.removeFromSuperview() })
    }

    // MARK: reading it again

    /// Another device changed a big board: it is read again in the background (true). Taken in only if nothing happened here
    /// meanwhile (a stroke, a save, a block opened, Insert space); otherwise the next look (2 s) reads it again.
    func rereadInBackground() -> Bool {
        guard Self.tileBytes(boardURL) >= Self.backgroundBytes else { return false }
        guard !rereading else { return true }
        rereading = true
        let url = boardURL, pad = pad, mark = MarkView.size, before = stamps
        DispatchQueue.global(qos: .userInitiated).async {
            let r = BoardController.read(url, pad: pad, markSize: mark)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.rereading = false
                guard self.stamps == before, !self.dirty, self.saveJob == nil, !self.penDown, !self.covered, self.spaceLive == nil,
                      self.writing == nil else { return }
                HangWatch.note("board: read \(self.path) again in \(Int(r.took * 1000)) ms")
                self.applyKeepingView(r)
            }
        }
        return true
    }
}

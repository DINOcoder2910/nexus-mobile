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
        let ledger = InkLedger()
        let drawing = ledger.drawing(content.strokes, offset: offset)
        return BoardRead(content: content, problem: problem, stamps: stamps, offset: offset, ledger: ledger, drawing: drawing,
                         took: CFAbsoluteTimeGetCurrent() - t0)
    }

    // MARK: opening

    /// A big board starts reading on another thread (true); a small one, a replay or a copy for a picture is read at once (false).
    func openInBackground() -> Bool {
        guard !replay, Self.tileBytes(boardURL) >= Self.backgroundBytes else { return false }
        opening = true
        HangWatch.note("board: reading \(path) in the background")
        let url = boardURL, pad = pad, mark = MarkView.size
        DispatchQueue.global(qos: .userInitiated).async {
            let r = BoardController.read(url, pad: pad, markSize: mark)
            Task { @MainActor [weak self] in self?.finishOpening(r) }
        }
        return true
    }

    /// The board is read: it comes in, the bar and the tools catch up, the view goes where it would have gone, the cover fades.
    func finishOpening(_ r: BoardRead) {
        guard opening else { return }
        opening = false
        readTook = r.took
        HangWatch.note("board: read \(path) in \(Int(r.took * 1000)) ms (\(r.content.strokes.count) strokes)")
        apply(r)
        focusLinkEnd()
        applyTool()
        updateBar()
        view.setNeedsLayout()
        view.layoutIfNeeded() // viewDidLayoutSubviews: back where it was left, or the start
        hideOpeningCover()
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
                guard self.stamps == before, !self.dirty, !self.penDown, self.presentedViewController == nil, self.spaceLive == nil,
                      self.writing == nil else { return }
                HangWatch.note("board: read \(self.path) again in \(Int(r.took * 1000)) ms")
                self.applyKeepingView(r)
            }
        }
        return true
    }
}

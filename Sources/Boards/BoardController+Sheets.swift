import UIKit
import NexusCore

/// A paper's board, as on the laptop (nexus desktop/src/board/Board.tsx): a Markscheme button in the top row puts the paper's
/// markscheme (paired by name, NexusCore WriteOnIt) in the second pane, and a file icon beside page 1 of each printout shows the
/// clean PDF there, with no ink on it.
extension BoardController {
    /// This board's paper: its first printout's PDF, as a data-folder path.
    var paperOfBoard: String? {
        content.items.filter { $0.type == "pdf" }.sorted { ($0.y, $0.x) < ($1.y, $1.x) }.lazy
            .compactMap { BoardLinks.resolve(self.path, $0.src ?? "") }.first
    }

    /// The markscheme beside a PDF (looked up once per board).
    func markschemeOf(_ pdf: String) -> String? {
        if let hit = msLookup[pdf] { return hit }
        let dir = (pdf as NSString).deletingLastPathComponent
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(dir).path)) ?? []
        let ms = WriteOnIt.markschemePath(for: pdf, names: names)
        msLookup[pdf] = .some(ms)
        return ms
    }

    /// The Markscheme button, when this board's paper has one (shut while Sit it's clock runs), and Sit it (BoardController+Sitting).
    func sheetBarButtons() -> [UIButton] {
        guard !isSidePane, let pdf = paperOfBoard else { return [] }
        let sitB = sitBarButton(pdf)
        guard let ms = markschemeOf(pdf) else { return sitB.map { [$0] } ?? [] }
        let on = showingInSide(ms)
        let b = extraButton("rectangle.split.2x1", on ? "Hide the markscheme" : "Markscheme", tinted: on) { [weak self] in self?.toggleMarkscheme(ms) }
        b.accessibilityIdentifier = "board-ms"
        b.toolTip = "The markscheme beside it"
        if sittingLocksMarkscheme {
            b.isEnabled = false
            b.accessibilityLabel = "The markscheme waits until you finish (Sit it)"
            b.toolTip = b.accessibilityLabel
        }
        return (sitB.map { [$0] } ?? []) + [b]
    }

    private func showingInSide(_ rel: String) -> Bool {
        guard let nav = split?.side as? UINavigationController, let p = nav.viewControllers.first as? PdfPaneController else { return false }
        // the markscheme the laptop's backend paired (or the answers at the end of the paper itself) counts as this one
        return p.url.standardizedFileURL == root.appendingPathComponent(rel).standardizedFileURL || p.title?.hasPrefix("Markscheme at ") == true
    }

    /// The markscheme beside the board, at the answer to the question in view (the laptop's backend finds the paper's questions
    /// and their answers, `sheetMap`); at its start when that isn't found. Pressed again, it closes.
    func toggleMarkscheme(_ ms: String) {
        if sittingLocksMarkscheme { toast("The markscheme waits until you finish", hold: 2); return }
        if showingInSide(ms) { split?.closeSide(); refreshExtraButtons(); return }
        guard let pdf = paperOfBoard, let id = pdfs.first(where: { BoardLinks.resolve(path, $0.value.item.src ?? "") == pdf })?.key,
              let at = MarkschemeAt.spot(pdfs[id]?.segments ?? [], visible: visibleBoard) else {
            showClean(ms, title: "Markscheme"); refreshExtraButtons(); return
        }
        // the markscheme at once (finding the answer reads both PDFs, which can take a moment), then at the answer once it is found
        showClean(ms, title: "Markscheme")
        refreshExtraButtons()
        Task { [weak self] in
            guard let self, let map = await self.sheetMap(pdf), let a = MarkschemeAt.answer(map, page: at.page, y: at.y) else { return }
            self.moveMarkscheme(to: a)
        }
    }

    /// The paper's sheet map (the laptop's backend reads both PDFs, which can take a moment), kept for the board.
    func sheetMap(_ pdf: String) async -> JSONValue? {
        if let m = sheetMaps[pdf] { return m }
        let folder = root
        let map = await Task.detached(priority: .userInitiated) { try? SharedBackend.shared.call("sheetMap", [("path", .string(pdf))], folder: folder) }.value
        if let map { sheetMaps[pdf] = map }
        return map
    }

    /// The markscheme beside the board, at an answer: the pane moves there (or shows the file the answers are in).
    func moveMarkscheme(to a: MarkschemeAt.Answer) {
        let pane = (split?.side as? UINavigationController)?.viewControllers.first as? PdfPaneController
            ?? ((presentedViewController as? UINavigationController)?.viewControllers.first as? PdfPaneController)
        if let pane, pane.url.standardizedFileURL == root.appendingPathComponent(a.path).standardizedFileURL {
            pane.title = "Markscheme at \(BankRow.qName(a.q))"
            pane.go(page: a.page, y: a.y)
        } else if pane != nil, split != nil {
            // the answers are in another file (the end of the paper itself): that one, at the answer
            showClean(a.path, title: "Markscheme at \(BankRow.qName(a.q))", page: a.page, y: a.y)
        }
        markschemeQ = a.q
        refreshExtraButtons()
    }

    /// The board scrolled to another question while its markscheme is open beside it: the markscheme follows, to that answer
    /// (the laptop's "This question", without the press).
    func markschemeFollow() {
        guard !sittingLocksMarkscheme, let pdf = paperOfBoard, let ms = markschemeOf(pdf), showingInSide(ms),
              let id = pdfs.first(where: { BoardLinks.resolve(path, $0.value.item.src ?? "") == pdf })?.key,
              let at = MarkschemeAt.spot(pdfs[id]?.segments ?? [], visible: visibleBoard) else { return }
        Task { [weak self] in
            guard let self, let map = await self.sheetMap(pdf), let a = MarkschemeAt.answer(map, page: at.page, y: at.y), a.q != self.markschemeQ else { return }
            self.moveMarkscheme(to: a)
        }
    }

    /// A PDF on its own, in the second pane (or over the board where there is none), from a page and how far down it.
    func showClean(_ rel: String, title: String, page: Int? = nil, y: Double = 0) {
        let url = root.appendingPathComponent(rel)
        guard FileManager.default.fileExists(atPath: url.path) else { toast("\((rel as NSString).lastPathComponent) isn't in the folder"); return }
        let start = page.map { (page: $0, y: y) }
        if let split {
            split.showPDF(url, title: title, at: start)
        } else {
            let pane = PdfPaneController(url: url, title: title, at: start, onClose: { [weak self] in self?.dismiss(animated: true) })
            let nav = UINavigationController(rootViewController: pane)
            nav.modalPresentationStyle = .pageSheet
            present(nav, animated: true)
        }
    }

    /// The file icon beside page 1 of each printout (drawn with the links, in screen points).
    func paintPrintoutIcons(_ o: LinkOverlay, visible vis: CGRect) {
        for (id, p) in pdfs {
            guard let first = p.frames.first else { continue }
            let r = screenRect(first)
            guard r.intersects(vis) else { continue }
            // beside page 1's top corner; when that is off the screen (zoomed in, or a pane beside), inside the page's corner
            let x = r.maxX + 8 + 32 <= vis.maxX ? r.maxX + 8 : max(r.minX + 8, vis.maxX - 44)
            let at = CGRect(x: x, y: r.minY, width: 32, height: 32)
            let b = o.button("clean:" + id) {
                var c = UIButton.Configuration.filled()
                c.cornerStyle = .capsule
                c.image = UIImage(systemName: "doc.text", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .medium))
                c.baseBackgroundColor = .secondarySystemBackground
                c.baseForegroundColor = .secondaryLabel
                let b = UIButton(configuration: c, primaryAction: UIAction { [weak self] _ in self?.openCleanPrintout(id) })
                b.accessibilityLabel = "The PDF on its own"
                b.accessibilityIdentifier = "printout-clean"
                b.toolTip = "The PDF on its own, with no ink"
                b.layer.shadowColor = UIColor.black.cgColor
                b.layer.shadowOpacity = 0.12
                b.layer.shadowRadius = 2
                b.layer.shadowOffset = CGSize(width: 0, height: 1)
                return b
            }
            b.frame = at
        }
    }

    func openCleanPrintout(_ id: String) {
        guard let it = pdfs[id]?.item, let rel = BoardLinks.resolve(path, it.src ?? "") else { return }
        showClean(rel, title: ((rel as NSString).lastPathComponent as NSString).deletingPathExtension)
    }
}

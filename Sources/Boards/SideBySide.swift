import UIKit
import PDFKit
import UniformTypeIdentifiers
import NexusCore

/// Side by side: the board on the left and, when asked, a second pane on the right: Today or the Calendar (to plan while you write),
/// another board, the same board again (each pane its own place and zoom; the two save through the same merge as the laptop and the
/// iPad), one of the board's PDFs on its own, or any PDF from the Files app. Drag the divider to share the width; close the second
/// pane from its own bar. On a phone-width screen the panes stack instead: the board on top, the second pane below, the divider
/// dragged up and down.
final class BoardSplitController: UIViewController {
    let main: UINavigationController
    private(set) var side: UIViewController?
    private let divider = UIView()
    private let grip = UIView()
    /// The first pane's share (of the width side by side, of the height stacked) while two are shown.
    private var share: CGFloat = 0.5
    /// A phone-width screen stacks the panes, the board on top (BoardBar.compactWidth's cut-off).
    var stacked: Bool { view.bounds.width < BoardBar.compactWidth }
    let root: URL
    weak var store: NexusStore?
    var onSaved: ((String) -> Void)?
    /// Makes an app screen for the second pane (BoardPanes, which has the app's environment); the closure it is given closes the pane.
    var makeScreen: ((SideScreen, @escaping () -> Void) -> UIViewController)?
    /// Another tab is shown beside this one (NexusTabs' "Show beside this tab"), so the board has only part of the window.
    var besideTab = false
    /// The board shares the window's width: its Writing view stays in its pane, so what is beside it stays in sight.
    var sharesWidth: Bool { !stacked && (side != nil || besideTab) }
    /// The Writing views open over a pane, each kept to that pane's frame (drag the divider and it follows).
    private var covers: [(view: WritingViewController, pane: UIViewController)] = []
    /// Keeps the Files picker's delegate while it is open.
    private var filesPick: PdfFilesPick?

    init(board: BoardController, root: URL) {
        main = BoardNavigationController(rootViewController: board)
        self.root = root
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        addChild(main)
        view.addSubview(main.view)
        main.didMove(toParent: self)
        divider.backgroundColor = UIColor.separator
        grip.backgroundColor = UIColor.secondaryLabel
        grip.layer.cornerRadius = 2
        divider.addSubview(grip)
        divider.isHidden = true
        divider.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragged(_:))))
        view.addSubview(divider)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        defer { for c in covers { c.view.view.frame = c.pane.view.frame } }
        let b = view.bounds
        guard let side else {
            main.view.frame = b
            divider.isHidden = true
            return
        }
        divider.isHidden = false
        if stacked {
            // a finger needs more than 8 points to catch the divider
            let gap: CGFloat = 14
            let top = (b.height * share).rounded()
            main.view.frame = CGRect(x: 0, y: 0, width: b.width, height: top - gap / 2)
            side.view.frame = CGRect(x: 0, y: top + gap / 2, width: b.width, height: b.height - top - gap / 2)
            divider.frame = CGRect(x: 0, y: top - gap / 2, width: b.width, height: gap)
            grip.frame = CGRect(x: b.width / 2 - 24, y: gap / 2 - 2, width: 48, height: 4)
        } else {
            let gap: CGFloat = 8
            let left = (b.width * share).rounded()
            main.view.frame = CGRect(x: 0, y: 0, width: left - gap / 2, height: b.height)
            side.view.frame = CGRect(x: left + gap / 2, y: 0, width: b.width - left - gap / 2, height: b.height)
            divider.frame = CGRect(x: left - gap / 2, y: 0, width: gap, height: b.height)
            grip.frame = CGRect(x: gap / 2 - 2, y: b.height / 2 - 24, width: 4, height: 48)
        }
    }

    @objc private func dragged(_ g: UIPanGestureRecognizer) {
        let p = g.location(in: view)
        share = stacked
            ? min(0.8, max(0.25, p.y / max(1, view.bounds.height)))
            : min(0.8, max(0.2, p.x / max(1, view.bounds.width)))
        view.setNeedsLayout()
    }

    /// The Writing view over the pane that holds `board`, with the other pane left as it is.
    func cover(_ writing: WritingViewController, over board: BoardController) {
        let pane = side.flatMap { board.isInside($0) ? $0 : nil } ?? main
        covers.append((writing, pane))
        addChild(writing)
        writing.view.frame = pane.view.frame
        writing.view.clipsToBounds = true
        writing.view.alpha = 0
        view.addSubview(writing.view)
        writing.didMove(toParent: self)
        UIView.animate(withDuration: 0.2) { writing.view.alpha = 1 }
    }

    func uncover(_ writing: WritingViewController) {
        covers.removeAll { $0.view === writing }
        writing.willMove(toParent: nil)
        writing.view.removeFromSuperview()
        writing.removeFromParent()
    }

    func show(_ vc: UIViewController) {
        closeSide()
        let nav = vc is UINavigationController ? vc : UINavigationController(rootViewController: vc)
        addChild(nav)
        view.addSubview(nav.view)
        nav.didMove(toParent: self)
        side = nav
        share = stacked ? 0.55 : 0.5 // stacked, the board keeps a little more: its bar takes room
        view.setNeedsLayout()
        UIView.animate(withDuration: 0.25) { self.view.layoutIfNeeded() }
    }

    func closeSide() {
        guard let side else { return }
        covers.filter { $0.pane === side }.forEach { $0.view.close() } // its words go to the board before the board is saved
        (side as? UINavigationController)?.viewControllers.compactMap { $0 as? BoardController }.forEach { $0.saveNow() }
        side.willMove(toParent: nil)
        side.view.removeFromSuperview()
        side.removeFromParent()
        self.side = nil
        view.setNeedsLayout()
    }

    /// A board in the second pane.
    func showBoard(_ path: String, focusEnd: JSONValue? = nil) {
        let b = BoardController(root: root, path: path, focus: nil)
        b.focusEnd = focusEnd
        b.store = store
        b.onSaved = onSaved
        b.onClose = { [weak self] in self?.closeSide() }
        b.isSidePane = true
        show(b)
    }

    /// A PDF in the second pane, from its start or from a page and how far down it (a markscheme at a question's answer).
    func showPDF(_ url: URL, title: String, at: (page: Int, y: Double)? = nil, card: CardNote? = nil) {
        show(PdfPaneController(url: url, title: title, at: at, card: card, onClose: { [weak self] in self?.closeSide() }))
    }

    /// Today or the Calendar in the second pane (the app's own screen, with its own navigation).
    func showScreen(_ screen: SideScreen) {
        guard let vc = makeScreen?(screen, { [weak self] in self?.closeSide() }) else { return }
        let nav = UINavigationController(rootViewController: vc)
        nav.setNavigationBarHidden(true, animated: false) // the screen shows its own bar
        show(nav)
    }

    /// Today's page to write on while the board is in sight; an iPhone has no width for two, so there it is a sheet over the board.
    func showDayPage() {
        guard Device.isPhone else { showScreen(.dayPage); return }
        guard let vc = makeScreen?(.dayPage, { [weak self] in self?.dismiss(animated: true) }) else { return }
        vc.modalPresentationStyle = .pageSheet
        present(vc, animated: true)
    }

    /// A PDF from the Files app, read where it is (nothing is copied into the data folder).
    func pickPDFFromFiles() {
        HangWatch.note("side by side: PDF picker asked")
        let pick = PdfFilesPick { [weak self] url in
            self?.filesPick = nil
            guard let url else { return }
            self?.showPDF(url, title: url.deletingPathExtension().lastPathComponent)
        }
        filesPick = pick
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pdf], asCopy: true)
        picker.delegate = pick
        picker.allowsMultipleSelection = false
        present(picker, animated: true)
    }
}

/// The app screens Side by side can put beside a board.
enum SideScreen: String, CaseIterable {
    case today, calendar, dayPage
    var title: String { self == .today ? "Today" : self == .calendar ? "Calendar" : "Today’s page" }
    var symbol: String { self == .today ? "sun.max" : self == .calendar ? "calendar" : "square.and.pencil" }
}

/// The Files picker's answer for Side by side (a copy in the app's temporary folder, so it stays readable).
final class PdfFilesPick: NSObject, UIDocumentPickerDelegate {
    let done: (URL?) -> Void
    init(done: @escaping (URL?) -> Void) { self.done = done }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { done(urls.first) }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { done(nil) }
}

/// One of a board's PDFs on its own: scroll and zoom it, search it, select its words.
final class PdfPaneController: UIViewController {
    let url: URL
    let onClose: () -> Void
    /// where it opens: a page (from 0) and how far down it (0 to 1); nil for its start
    let start: (page: Int, y: Double)?
    private let pdf = PDFView()
    private var went = false
    /// the card it was opened from: its words are lit for a moment
    private let card: CardNote?

    init(url: URL, title: String, at start: (page: Int, y: Double)? = nil, card: CardNote? = nil, onClose: @escaping () -> Void) {
        self.url = url
        self.onClose = onClose
        self.start = start
        self.card = card
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }

    // once it is laid out (autoScales has its scale), at the start place: the answer's line a little under the top
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !went, let s = start, pdf.bounds.height > 0 else { return }
        went = true
        go(page: s.page, y: s.y)
        if let card { light(card, page: s.page) }
    }

    /// The passage a card was made from, brought into view and lit (as PdfCards.show does in Nexus PDF).
    private func light(_ c: CardNote, page: Int) {
        guard let p = pdf.document?.page(at: page), let text = p.string,
              let r = PdfHighlight.range(of: BoardCards.quoteOf(c.text), in: text), let sel = p.selection(for: r) else { return }
        sel.color = Kit.ui.accent.withAlphaComponent(0.4)
        DispatchQueue.main.async { [pdf] in
            pdf.go(to: sel)
            pdf.highlightedSelections = [sel]
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { pdf.highlightedSelections = nil }
        }
    }

    /// To a page (from 0) and how far down it (0 to 1): the line there a little under the top
    func go(page: Int, y: Double) {
        guard let p = pdf.document?.page(at: page) else { return }
        let box = p.bounds(for: .mediaBox)
        let at = CGPoint(x: box.minX, y: min(box.maxY, box.maxY - CGFloat(y) * box.height + 24))
        DispatchQueue.main.async { [pdf] in pdf.go(to: PDFDestination(page: p, at: at)) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Kit.ui.rests
        pdf.frame = view.bounds
        pdf.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        pdf.autoScales = true
        pdf.displayMode = .singlePageContinuous
        pdf.displayDirection = .vertical
        pdf.document = PDFDocument(url: url)
        view.addSubview(pdf)
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.onClose() })
    }
}

extension BoardController {
    var split: BoardSplitController? {
        var p = parent
        while let v = p { if let s = v as? BoardSplitController { return s }; p = v.parent }
        return nil
    }

    func isInside(_ container: UIViewController) -> Bool {
        var p: UIViewController? = self
        while let v = p { if v === container { return true }; p = v.parent }
        return false
    }

    /// Side by side's choices: Today, the Calendar, this board again, another board, one of this board's PDFs, or a PDF from Files.
    func sideBySideMenu() -> [UIMenuElement] {
        guard let split else { return [] }
        var out: [UIMenuElement] = []
        if split.side != nil {
            out.append(UIAction(title: "Close the second pane", image: UIImage(systemName: "xmark.rectangle")) { [weak split] _ in split?.closeSide() })
        }
        if split.makeScreen != nil {
            out.append(UIMenu(options: .displayInline, children: [SideScreen.today, .calendar].map { s in
                UIAction(title: s.title, image: UIImage(systemName: s.symbol)) { [weak split] _ in split?.showScreen(s) }
            }))
        }
        out.append(UIAction(title: "This board again", subtitle: "Look at two places of it at once", image: UIImage(systemName: "rectangle.split.2x1")) { [weak self, weak split] _ in
            guard let self else { return }
            self.saveNow()
            split?.showBoard(self.path)
        })
        let boards = Notebook.list(root).flatMap { nb in nb.allBoards.map { ($0.place, $0.board) } }
            .filter { $0.1.path != path }
        if !boards.isEmpty {
            out.append(UIMenu(title: "Another board", image: UIImage(systemName: "rectangle.on.rectangle"), children: boards.prefix(60).map { place, b in
                UIAction(title: b.name, subtitle: place) { [weak split] _ in split?.showBoard(b.path) }
            }))
        }
        let pdfItems = content.items.filter { $0.type == "pdf" }
        if !pdfItems.isEmpty {
            out.append(UIMenu(title: "A PDF on its own", image: UIImage(systemName: "doc.richtext"), children: pdfItems.compactMap { it in
                guard let url = resolve(it.src) else { return nil }
                let name = url.deletingPathExtension().lastPathComponent
                return UIAction(title: name) { [weak split] _ in split?.showPDF(url, title: name) }
            }))
        }
        out.append(UIAction(title: "A PDF from Files…", image: UIImage(systemName: "folder")) { [weak split] _ in split?.pickPDFFromFiles() })
        return out
    }
}

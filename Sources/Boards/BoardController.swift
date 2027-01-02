import UIKit
import PencilKit
import PDFKit
import SwiftUI
import NexusCore

/// One board of the data folder, in the laptop's format (NexusCore Board.swift): a PencilKit canvas on top for the ink, and under it
/// the board's items, back to front: PDF printouts, images, shapes, typed text. Both layers follow the canvas's scroll and zoom.
///
/// Canvas units are board units plus `offset`: a scroll view can't go below 0, so the canvas keeps room left of and above the
/// content, and grows that room (moving everything, so nothing moves on screen) when you write near the edge.
/// Saving writes only the tiles that changed, 800 ms after an edit (once the Pencil is up) and on leaving; another device's write is read in when there
/// is nothing unsaved here.
final class BoardController: UIViewController, PKCanvasViewDelegate, UIGestureRecognizerDelegate {
    let root: URL
    let path: String
    var focus: CGRect?
    /// Solve full screen from a question (BankQuestionView): `focus` is the question, shown across the screen's width at the top
    /// with room under it to write; Esc goes back to the question (BoardShortcuts).
    var solving = false
    /// The questions of the bank this board was opened from (BoardController+Run.swift).
    var run: QuestionRun?
    var runPlaces = RunPlaces()
    var runGoing = false
    /// Start recording once the board is on screen (the class card's Record; ClassCard.swift).
    var recordOnOpen = false
    var tutorOnOpen = false
    var onClose: (() -> Void)?
    /// When the Pencil last lifted (CACurrentMediaTime): a finger tap this soon after is a resting palm (palmQuiet)
    var pencilUpAt: CFTimeInterval = 0
    /// The Pencil is writing, or lifted under half a second ago: finger taps (Undo, Redo, ticking a box, picking a block) are a
    /// palm landing, not meant (Dec 5 2026 review: a palm could undo the stroke just written without him seeing it)
    var palmQuiet: Bool {
        let g = canvas.drawingGestureRecognizer.state // (not penDown: a finger on the scroll view is "tracking" too)
        return g == .began || g == .changed || CACurrentMediaTime() - pencilUpAt < 0.45
    }
    /// After a save: the board's path (sync and the handwriting index pick it up).
    var onSaved: ((String) -> Void)?

    var boardURL: URL { root.appendingPathComponent(path, isDirectory: true) }
    var boardName: String { String((path as NSString).lastPathComponent.dropLast(6)) }

    // the board
    /// Reading it never waits. Changing it first lets a save under way finish (settleSave), so that save's result is never lost and
    /// never lands on top of the change. (`_modify`: a loop over the strokes changes them in place, not a copy each time.)
    var content: BoardContent {
        get { contentKept }
        _modify { settleSave(); yield &contentKept }
    }
    /// Made again with each read of the board (BoardController+Open.swift: a big board's is made away from the main thread).
    var ledger: InkLedger {
        get { settleSave(); return ledgerKept }
        set { settleSave(); ledgerKept = newValue }
    }
    /// What `content`, `ledger` and `log` hold. Only the background save (BoardController+Save.swift) uses these by name.
    var contentKept = BoardContent(), ledgerKept = InkLedger()
    let logKept = BoardLog()
    /// The save of ink under way on its own thread, if any (BoardController+Save.swift).
    var saveJob: InkSaveJob?
    var dirty = false
    /// Drawn for paper (Hand in's pages): its light colours, whatever the device's.
    var onWhitePaper = false
    /// A big board is being read away from the main thread (BoardController+Open.swift): nothing can be changed until it is in.
    var opening = false
    /// A very big board's first look is in; the rest of its ink is still being made (BoardController+Open.swift).
    var inkComing = false
    /// How many canvas strokes the first look put on, and how long it took to come (the UI check's bench says).
    var firstLookCount = 0
    var firstLookTook: Double?
    /// Another device's change to a big board is being read in the background (checkOutside).
    var rereading = false
    var openingCover: UIView?
    /// viewDidAppear has run (a big board read in the background then arrives when it is in).
    var hasAppeared = false
    /// How long the background read took (the UI check's bench shows it).
    var readTook: Double?
    var loadProblem: String?
    var stamps: [String: String] = [:]
    /// The version history log and the board's picture (BoardController+History.swift).
    var log: BoardLog { settleSave(); return logKept }
    /// A board shown inside the History view: never saved, nothing drawn on it (BoardController+History.swift).
    var replay = false
    /// The board read beforehand on another thread, for `load` to take in (a copy for a picture: BankClip).
    var readAlready: BoardRead?

    // views
    let canvas = PKCanvasView()
    let world = UIView()
    /// Above the ink: revision tape covers what is drawn too. Moves with `world`.
    let overWorld = UIView()
    let pdfLayer = UIView(), imageLayer = UIView(), shapeLayer = UIView(), textLayer = UIView()
    let selection = SelectionView()
    let toolPicker = PKToolPicker()
    let hold = HoldWatcher(target: nil, action: nil)
    var pdfs: [String: PdfPrintout] = [:]
    var itemViews: [String: UIView] = [:]
    var textSizes: [String: CGSize] = [:]
    var selected: String? { didSet { sectionPicked(oldValue); showSelection(); updateBar(); paintLinks(); focusFollows() } }

    var offset = CGPoint(x: 1200, y: 1200)
    let pad: CGFloat = 1200
    let edge: CGFloat = 300
    var shifting = false
    /// A stroke landed while two fingers were zooming: the board grows and its size is set once the zoom ends (Dec 13: changing the
    /// scroll view's size or offset mid-pinch made ink, pages and text scale out of step while writing and zooming at once).
    var growAfterZoom = false
    /// the page smart reading follows beside the board (BoardController+Reading.swift)
    var readingFollow: ReadingFollow?
    var zoomingNow: Bool { canvas.isZooming || canvas.isZoomBouncing || canvas.pinchGestureRecognizer?.state == .changed || canvas.pinchGestureRecognizer?.state == .began }
    /// Two fingers are zooming (scrollViewWillBeginZooming to scrollViewDidEndZooming): the canvas's size waits for the end.
    var pinching = false
    var didFirstLayout = false
    /// Where showStart put a question asked for (`focus`), at what width: while the view is still as it put it, a new width (the
    /// sidebar going, a turn) fits the question to it again, instead of leaving it where the old width had it.
    var startPlace: (width: CGFloat, zoom: CGFloat, at: CGPoint)?
    var currentPage = ""
    var saveWork: DispatchWorkItem?
    var poll: Timer?
    let live = LiveState()
    /// the cards on it: their notes, their views (BoardController+Cards.swift)
    let cards = CardsOnBoard()
    /// the tinted boxes that group things (BoardController+Sections.swift)
    let sections = SectionsOnBoard()
    /// the links drawn as arrows (BoardController+Arrows.swift)
    let arrows = ArrowsOnBoard()
    /// Claude's marks on his writing (BoardController+RedPen.swift)
    let redPen = RedPenOnBoard()
    /// the mind maps (BoardController+MindMap.swift)
    let maps = MindMapsOnBoard()
    /// the boards on this board (BoardController+BoardOnBoard.swift)
    let boards = BoardsOnBoard()
    /// finding your way (BoardContentsPanel.swift, BoardMinimap.swift)
    var contentsList: BoardContentsList?
    var minimap: BoardMinimap?
    /// all but what is picked faded (BoardController+Focus.swift), titles when zoomed out (BoardFarTitlesView.swift), lining up
    /// (BoardLineUp.swift)
    let focused = FocusOnBoard()
    let farTitles = BoardFarTitlesView(frame: .zero)
    let lineUp = LineUpOnBoard()
    var strokeCount = 0
    /// The stroke you wrote last (board coordinates) and when: the tutor's point and ask (circle something, then ask about "this").
    var lastStroke: (box: CGRect, at: Date, asked: Bool)?
    var drag: Drag?
    /// where the finger that may drag a thing came down, on the board (panStart)
    var panDown: CGPoint?
    // typing (BoardController+Writing.swift)
    var writing: WritingSession?
    var pushedBottom: [String: CGFloat] = [:]
    var pushedBy: [String: CGFloat] = [:]
    /// The draft this iPad shows for a block (each device's own view; nil or missing: the current draft).
    var viewingDraft: [String: String] = [:]
    /// The block open in the Writing view (full screen), if any.
    weak var writingFull: WritingSession?
    /// The Writing view when it is open in this board's own pane (Side by side), not over the whole screen.
    weak var writingPane: WritingViewController?
    /// Something is open over the board: a sheet, or the Writing view in its pane.
    var covered: Bool { presentedViewController != nil || cards.panel != nil || writingPane != nil }
    /// Where each comment's bubble is drawn (board units), for taps and selection.
    var markBoxes: [String: CGRect] = [:]
    /// The user's tasks, for "Add a Nexus task" from typed words.
    weak var store: NexusStore?
    /// Revision tape lifted on this iPad (each device's own; the file doesn't keep it).
    var peeking: Set<String> = []
    /// The Tools panel (BoardController+Tools.swift), while it is shown.
    var toolPanel: ToolPanelController?

    // hold to make a shape (BoardController+Snap.swift)
    let snapOverlay = UIView(), snapLine = CAShapeLayer(), snapHalo = CAShapeLayer()
    var pendingShape: Shapes.Recognized?
    var awaitingSnap: Int?
    let toastLabel = UILabel()

    // links (BoardController+Links.swift)
    let linkOverlay = LinkOverlay()
    var links = LinkState()
    /// An end on this board to show first (a link opened from another board).
    var focusEnd: JSONValue?

    // the bar, the paper, dark boards, Insert space (BoardController+Bar, BoardTheme, BoardController+Space)
    let bar = BoardBar()
    let paperView = PaperView()
    let showBarsButton = UIButton(type: .system)
    /// The quick ring floating at the edge of the board (QuickRing.swift).
    let quickRing = QuickRing()
    var themeWatch: (any UITraitChangeRegistration)?
    var colorEdit: (BoardTool, Int)?
    var spaceStart: CGFloat?
    /// The drag in progress: sideways or down, and the column (or row) it moves when only that moves.
    var spaceSideways = false
    var spaceBandRange: ClosedRange<CGFloat>?
    let spaceGuide = UIView(), spaceBand = CAShapeLayer(), spaceLine = CAShapeLayer(), spaceLabel = UILabel()
    /// The Insert space drag shown live (SpaceLive.swift), while you drag and until the board has drawn the result.
    var spaceLive: SpaceLive?
    var lastZoomLabel = 0
    var lastBarKey = ""
    /// Set when the board sits beside the sidebar: the bar's sidebar button calls it.
    var onSidebar: (() -> Void)?
    /// Shows the app's tab row over the board, or folds it again (the iPad)
    var onTabs: (() -> Void)?
    /// The board in Side by side's second pane (its bar's close button closes the pane).
    var isSidePane = false
    // the pen panel's extras (BoardController+PenExtras.swift): the lasso's path being drawn, the strokes it holds, copying a pen
    var lassoTrace: [CGPoint] = []
    var lassoMoved = false
    var lassoPick: LassoPick? { didSet { placeLassoGrips(); focusFollows() } }
    /// a scroll is placing things, and the selection's box as last worked out (BoardController+Lasso.swift scrollBox)
    var scrolling = false, keptBox: CGRect?
    // turning and sizing the lassoed ink (BoardController+Tidy.swift)
    let turnGrip = LassoGrip(.turn), sizeGrip = LassoGrip(.size)
    var gripDrag: GripDrag?
    // moving lassoed blocks and the tutor's writing with the ink (BoardController+Lasso.swift)
    let lassoMover = LassoMover()
    var moverDrag: MoverDrag?
    // dragging a lassoed shape by its points (BoardController+Points.swift)
    var pointGrips: [PointGrip] = []
    var pointDrag: PointDrag?
    // the covers over blanks while their writing is hidden (BoardController+Blank.swift)
    var blankCovers: [UIView] = []
    var copyBanner: UIView?
    let pickRing = CAShapeLayer()
    let undoToast = UndoToast()
    /// Each printout PDF's markscheme, looked up once (BoardController+Sheets.swift).
    var msLookup: [String: String?] = [:]
    /// Sit it on this paper's board, and its strip at the top (BoardController+Sitting.swift).
    var sit: SitModel?
    var sitHost: UIHostingController<SitStripView>?
    var sitNone: String?
    /// The size each stroke drawn this session was drawn with, by its path's creation date (BoardController+PenExtras.swift).
    var drawnWith: [Date: (step: Int, width: Double)] = [:]

    init(root: URL, path: String, focus: CGRect?) {
        self.root = root
        self.path = path
        self.focus = focus
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    var readOnly: Bool { content.readOnly != nil || loadProblem != nil || replay || opening || inkComing }

    // MARK: setup

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .light
        edgesForExtendedLayout = []
        view.backgroundColor = PaperView.back(false)
        title = boardName
        paperView.frame = view.bounds
        paperView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(paperView)

        world.layer.anchorPoint = .zero
        world.layer.position = .zero
        for l in [pdfLayer, imageLayer, shapeLayer, textLayer] {
            l.isUserInteractionEnabled = false
            world.addSubview(l)
        }
        world.addSubview(selection)
        selection.isHidden = true
        world.isUserInteractionEnabled = false
        view.addSubview(world)

        canvas.frame = view.bounds
        canvas.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = Device.isPhone ? .anyInput : .pencilOnly // an iPhone has no Pencil: the finger draws (two fingers scroll)
        canvas.minimumZoomScale = 0.2
        canvas.maximumZoomScale = 5
        canvas.bouncesZoom = false // a bounce moved the canvas without telling us, so the items and PDF slid off the ink
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.alwaysBounceVertical = true
        canvas.alwaysBounceHorizontal = true
        canvas.overrideUserInterfaceStyle = .light
        view.addSubview(canvas)
        overWorld.layer.anchorPoint = .zero
        overWorld.layer.position = .zero
        overWorld.isUserInteractionEnabled = false
        view.insertSubview(overWorld, aboveSubview: canvas)
        setUpCards()
        setUpSections()
        setUpArrows()
        setUpBoards()
        setUpFarTitles()

        if !openInBackground() { load() }
        canvas.delegate = self
        setUpGestures()
        setUpSnap()
        setUpSpaceGuide()
        BoardTools.shared.refresh(pensRoot) // the pens shared with the laptop, before the bar shows them
        setUpBar()
        applyTool()
        setUpLinks()

        NotificationCenter.default.addObserver(self, selector: #selector(saveNowSelector), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(otherPaneSaved(_:)), name: BoardController.savedNote, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(mathDrawn), name: BlockStyler.mathReady, object: nil)
        // a card's title changed: the chips that say it are drawn again
        NotificationCenter.default.addObserver(self, selector: #selector(mathDrawn), name: CardStore.named, object: nil)
        if TestHooks.extras {
            NotificationCenter.default.addObserver(forName: TestHooks.openGooglePanel, object: nil, queue: .main) { [weak self] n in
                guard let id = n.object as? String else { return }
                MainActor.assumeIsolated { self?.openGooglePanel(id) }
            }
        }
        poll = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.checkOutside() }
        setUpLive()
        if opening { showOpeningCover() }
    }

    deinit { poll?.invalidate() }

    /// The board's own undo steps (ink, items, typing's board steps). Without this the canvas used the window's shared undo manager,
    /// so steps from a board that had been closed stayed on it pointing at a controller that was gone, and Undo (a two-finger tap)
    /// ended the app (the Nov 12 crash in NSUndoManager undoNestedGroup from BoardGestures.tapped). Each board's steps now go with it.
    private let boardUndo = UndoManager()
    override var undoManager: UndoManager? { boardUndo }

    /// What the ink was before each of the last changes, with the offset then. growIfNeeded moves the drawing, which leaves
    /// PencilKit's own Undo steps pointing at the old places, so it drops them and puts these back as Undo steps instead (they
    /// were lost before: drawing near the board's top or left edge emptied Undo).
    var inkTrail: [(drawing: PKDrawing, offset: CGPoint)] = []
    /// the ink as it is now (the next change pushes it onto the trail)
    var inkNow: (drawing: PKDrawing, offset: CGPoint)?
    /// The paper's questions and answers (`sheetMap`), read once per PDF; the question the markscheme beside the board is at
    /// (it follows the board's scrolling to the next question: BoardController+Sheets markschemeFollow).
    var sheetMaps: [String: JSONValue] = [:]
    var markschemeQ: String?

    /// The ink was set by the board itself (opened, restored, shifted): what the trail compares the next change with.
    func noteInk() { inkNow = (canvas.drawing, offset) }

    /// An Undo step that puts `d` (drawn when the offset was `o`) back, and a Redo for what it replaced.
    func registerInkRestore(_ d: PKDrawing, at o: CGPoint, _ um: UndoManager) {
        um.registerUndo(withTarget: self) { me in
            let now = me.canvas.drawing, nowAt = me.offset
            let dx = me.offset.x - o.x, dy = me.offset.y - o.y
            me.canvas.drawing = (dx == 0 && dy == 0) ? d : d.transformed(using: CGAffineTransform(translationX: dx, y: dy))
            me.registerInkRestore(now, at: nowAt, um)
        }
        um.setActionName("Ink")
    }

    /// The trail as Undo steps, one step each (after growIfNeeded dropped PencilKit's), oldest first so the newest is undone first.
    func restoreInkUndo() {
        let trail = inkTrail
        inkTrail = []
        guard !trail.isEmpty else { return }
        // (on the next turn of the run loop, outside the event's own undo group, so each is a step of its own)
        DispatchQueue.main.async { [weak self] in
            guard let self, let um = self.canvas.undoManager, um.groupingLevel == 0 else { return }
            um.groupsByEvent = false
            for t in trail {
                um.beginUndoGrouping()
                self.registerInkRestore(t.drawing, at: t.offset, um)
                um.endUndoGrouping()
            }
            um.groupsByEvent = true
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard view.bounds.width > 0 else { return }
        layOutBar()
        layOutTutorPanel()
        layOutSitStrip()
        cards.panel?.place()
        // the Tools panel follows resizes that aren't turns (the Side by side divider, the sidebar), but not while it slides in or out
        if let p = toolPanel, p.view.transform == .identity, p.view.frame != toolPanelFrame { placeToolPanel() }
        placeCardsList()
        if !didFirstLayout && !opening {
            didFirstLayout = true
            updateContentSize()
            if focus != nil || !restorePlace() { showStart() }
        } else if let s = startPlace, focus != nil, abs(view.bounds.width - s.width) > 1,
                  canvas.zoomScale == s.zoom, canvas.contentOffset == s.at {
            showStart(again: true)
        }
        updateContentSize()
        syncWorld()
        if let c = openingCover { view.bringSubviewToFront(c) }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        RichEditor.prewarm() // the rich-text editor's page loads while the board is looked at, so a block opens at once
        navigationController?.setNavigationBarHidden(true, animated: false)
        watchSystemStyle()
        applyTheme()
        hasAppeared = true
        if !opening, !inkComing { arrived() }
    }

    /// The board is on screen and read: the Pencil's keys, what is wrong with it or the first-time hint, the UI check's bench.
    func arrived() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.bar.settle() }
        if !readOnly { canvas.becomeFirstResponder() }
        if recordOnOpen, !readOnly { recordOnOpen = false; recorder.start() }
        if run != nil { readRun() }
        if tutorOnOpen { tutorOnOpen = false; showTutorPanel() }
        if let p = loadProblem ?? content.readOnly { tell(p) } else { showHintOnce() }
        saveBenchIfAsked()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        HangWatch.note("board: view will appear")
        // back from a board opened on top (a link's far end): look for outside changes again
        if poll?.isValid != true, isViewLoaded {
            poll = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.checkOutside() }
        }
    }

    // ⌘V (BoardController+Sources.swift)
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(UIResponderStandardEditActions.paste(_:)) { return canPasteLink }
        return super.canPerformAction(action, withSender: sender)
    }
    override func paste(_ sender: Any?) { if selectedMap != nil { pasteBranches() } else { pasteFromKeys() } }

    // a letter with a mind map's node picked (MindMapTools.swift)
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if !mapTakesPress(presses) { super.pressesBegan(presses, with: event) }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        HangWatch.note("board: view will disappear")
        sourceStop()
        if presentedViewController == nil {
            endWriting()
            endMapTyping()
            endArrowNaming(keep: true)
            closeCardEditor()
            writingPane?.close()
        }
        cancelSpaceDrag()
        endCardMove(keep: false)
        rememberPlace()
        tutorBoardClosing()
        recordingBoardClosing()
        saveNow()
        BoardTools.shared.saveShared()
        poll?.invalidate()
        boardClosing()
    }

    // MARK: reading

    /// Reads the board here and now (a small board, a replay, a copy for a picture). A big one opens with `openInBackground`.
    func load() {
        apply(readAlready ?? Self.read(boardURL, pad: pad, markSize: MarkView.size))
        readAlready = nil
    }

    /// Takes in what `read` made: the content, its ink on the canvas, the items on the board.
    func apply(_ r: BoardRead) {
        content = r.content
        loadProblem = r.problem
        stamps = r.stamps
        ledger = r.ledger
        sectionsRead(firstLook: r.firstLook)
        offset = r.offset
        shifting = true
        canvas.drawing = r.drawing
        strokeCount = canvas.drawing.strokes.count
        shifting = false
        canvas.undoManager?.removeAllActions()
        inkTrail = []
        noteInk()
        paperView.paper = paper
        rebuildItems()
        dirty = false
        if !replay { log.loaded(content, board: boardURL) }
        // it is in: the "Opening…" sign for it goes (OpeningSign.swift)
        if !replay { BoardOpening.shared.done(BoardOpening.boardKey(path)) }
        // every tile's text made now, away from the Pencil, so the first save after opening a full board is as quick as the rest
        if !replay, loadProblem == nil, content.readOnly == nil {
            let c = content
            DispatchQueue.global(qos: .utility).async { c.tileMemo.prime(c) }
        }
    }

    /// Everything on the board (board units): the ink and the items.
    func contentBounds(includeInk: Bool = true, strokes: [BoardStroke]? = nil) -> CGRect? {
        var r = CGRect.null
        if let strokes {
            for s in strokes { for p in s.points { r = r.union(CGRect(x: p[0], y: p[1], width: 0.1, height: 0.1)) } }
        } else if includeInk, !canvas.drawing.strokes.isEmpty {
            r = canvas.drawing.bounds.offsetBy(dx: -offset.x, dy: -offset.y)
        }
        for it in content.items where !BoardLinks.isLink(it) { r = r.union(box(of: it)) }
        return r.isNull ? nil : r
    }

    func box(of it: BoardItem) -> CGRect {
        let b: CGRect = restingBox(of: it)
        // (on the move with others: where it is now)
        if let d = moverDrag, d.ids.contains(it.id) { return b.offsetBy(dx: d.by.x, dy: d.by.y) }
        return b
    }

    private func restingBox(of it: BoardItem) -> CGRect {
        if it.type == "pdf", let p = pdfs[it.id] { return p.box }
        if MindMap.isMap(it), let b = mapBox(it) { return b }
        if it.type == "mark" { return markBoxes[it.id] ?? CGRect(x: it.x, y: it.y, width: MarkView.size, height: MarkView.size) }
        return boardBox(it, textSize: textSizes[it.id])
    }

    /// Where to look first: the place asked for, the first PDF page, or the top left of what is there.
    func showStart(again: Bool = false) {
        let W = view.bounds.width, top = topInset, H = view.bounds.height - top
        NavTrace.note("board start \(again ? "again " : "")at width \(Int(W))")
        defer {
            if focus != nil { startPlace = (width: W, zoom: canvas.zoomScale, at: canvas.contentOffset) } else { startPlace = nil }
        }
        if solving || run != nil, let f = focus {
            // as the laptop's BoardFull: the question across the width (40 pt either side, 8 on a phone), its top just under the bar
            // (Write on it too, since Dec 24: it opened at about half size, with bare paper on both sides)
            let side = questionSide, z = questionZoom(f)
            canvas.zoomScale = z
            updateContentSize()
            scroll(toBoard: CGPoint(x: f.minX - side / z, y: f.minY - (24 + top) / z))
            // (live in a practice set the question is still there: nothing to go back to)
            if !again, solving, !isSidePane { toast("Esc or ‹ goes back to the question · what you write stays on the board", hold: 3) }
        } else if let f = focus {
            let z = min(2, max(0.5, min(W / max(f.width + 200, 1), H / max(f.height + 200, 1))))
            canvas.zoomScale = z
            updateContentSize()
            scroll(toBoard: CGPoint(x: f.midX - W / 2 / z, y: f.midY - (H / 2 + top) / z))
        } else if let pdf = content.items.first(where: { $0.type == "pdf" }) {
            let w = pdf.w ?? BoardFormat.pdfWidth
            let margin: CGFloat = W < BoardBar.compactWidth ? 16 : 80 // a narrow screen gives the page all its width
            let z = min(1.5, max(0.3, (W - margin) / (w + margin)))
            canvas.zoomScale = z
            updateContentSize()
            scroll(toBoard: CGPoint(x: pdf.x - margin / 2 / z, y: pdf.y - (24 + top) / z))
        } else if let b = contentBounds() {
            // a narrow screen (an iPhone) starts zoomed out to the width of what is there (a board written on the laptop is wide)
            let narrow = W < BoardBar.compactWidth
            let z = narrow ? min(1, max(0.35, (W - 24) / max(b.width + 24, 1))) : 1
            canvas.zoomScale = z
            updateContentSize()
            if narrow { scroll(toBoard: CGPoint(x: b.minX - 12 / z, y: b.minY - (24 + top) / z)) }
            else { scroll(toBoard: CGPoint(x: b.minX - 60, y: b.minY - 60 - top)) }
        } else {
            canvas.zoomScale = 1
            updateContentSize()
            scroll(toBoard: CGPoint(x: -60, y: -60 - top))
        }
    }

    func scroll(toBoard p: CGPoint) {
        let z = canvas.zoomScale
        canvas.setContentOffset(CGPoint(x: max(0, (p.x + offset.x) * z), y: max(0, (p.y + offset.y) * z)), animated: false)
        syncWorld()
    }

    // MARK: items on screen

    func resolve(_ src: String?) -> URL? { src.flatMap { BoardFiles.resolve($0, board: boardURL, root: root) } }

    /// Brings the item views in line with `content.items` (made, moved, removed).
    func rebuildItems() {
        cards.move?.flat() // (a card in the hand is drawn a little bigger: laid out at its own size, then up again)
        askForCards()
        let ids = Set(content.items.map(\.id))
        for (id, v) in itemViews where !ids.contains(id) { v.removeFromSuperview(); itemViews[id] = nil; textSizes[id] = nil }
        dropTurnedViews()
        for (id, p) in pdfs where !ids.contains(id) { p.remove(); pdfs[id] = nil }
        for it in content.items.sorted(by: { $0.id < $1.id }) {
            switch it.type {
            case "link":
                continue // drawn over the board by paintLinks
            case "pdf":
                if let p = pdfs[it.id] {
                    if p.item.src == it.src { p.update(it) } else { p.remove(); pdfs[it.id] = nil }
                }
                if pdfs[it.id] == nil, let url = resolve(it.src), let p = PdfPrintout(item: it, url: url) {
                    p.setDim(paperView.dark && !pdfsInverted)
                    p.setInvert(pdfsInverted)
                    pdfs[it.id] = p
                }
                pdfs[it.id]?.place(in: pdfLayer, offset: offset)
            case "image":
                let v = (itemViews[it.id] as? ImageItemView) ?? ImageItemView(frame: .zero)
                if v.superview == nil { imageLayer.addSubview(v); itemViews[it.id] = v }
                v.update(it, offset: offset, url: resolve(it.src))
            case "shape":
                let v = (itemViews[it.id] as? ShapeItemView) ?? ShapeItemView(frame: .zero)
                v.overrideUserInterfaceStyle = it.isBlank ? .light : .unspecified // a blank is white, as the sheet under it
                if v.superview == nil { shapeLayer.addSubview(v); itemViews[it.id] = v }
                v.update(it, offset: offset)
            case "tool":
                let v = (itemViews[it.id] as? ToolCardView) ?? ToolCardView(frame: .zero)
                if v.superview == nil { imageLayer.addSubview(v); itemViews[it.id] = v }
                v.update(it, offset: offset, pageURL: toolPageURL(it.src),
                         imageURL: resolve(it.string("image")), board: boardURL)
            case "text":
                let v = (itemViews[it.id] as? TextBlockView) ?? TextBlockView()
                if v.superview == nil { textLayer.addSubview(v); itemViews[it.id] = v }
                let md = content.texts[shownKey(it.id)] ?? ""
                v.update(md: md, item: it)
                v.marked = markedRanges(it.id)
                v.spanish = spanishMarks(it, md)
                v.setRenderScale(canvas.zoomScale)
                textSizes[it.id] = v.frame.size
                v.frame.origin = CGPoint(x: it.x + offset.x, y: it.y + offset.y)
            case BoardCards.type:
                drawCard(it)
            case BoardSections.type:
                break // drawn below, once everything that can be in one is laid out
            case MindMap.type:
                drawMap(it)
            case BoardOnBoard.type:
                drawBoard(it)
            case "mark":
                break // placed below, once the blocks they sit on are laid out
            case "tape":
                let v = (itemViews[it.id] as? TapeView) ?? TapeView(frame: .zero)
                if v.superview == nil { overWorld.addSubview(v); itemViews[it.id] = v }
                v.update(it, offset: offset, peeking: peeking.contains(it.id))
            default:
                let v = (itemViews[it.id] as? ForeignItemView) ?? ForeignItemView(frame: .zero)
                if v.superview == nil { shapeLayer.addSubview(v); itemViews[it.id] = v }
                v.update(it, offset: offset)
            }
        }
        for it in content.items where it.type == "mark" { placeMark(it) }
        markTextOnPages()
        placeBlankCovers()
        cardsDrawn()
        drawSections()
        drawArrows()
        lookAtBoards()
        focusAgain()
        farTitlesStale()
        minimap?.changed()
        showSelection()
        updateContentSize()
        syncWorld()
        updateBar()
        cards.move?.raised()
    }

    func showSelection() {
        mapsFollowSelection()
        placeArrowTools()
        defer { placeBoardTools() }
        guard let id = selected, let it = content.items.first(where: { $0.id == id }) else {
            selection.isHidden = true
            placeSectionTools()
            return
        }
        placeSectionTools()
        if BoardSections.isSection(it) || BoardLinks.isLink(it) { selection.isHidden = true; return } // (their own handles)
        selection.isHidden = MindMap.isMap(it) // (its picked node has a ring instead)
        selection.resizable = it.type != "pdf" && !readOnly
        selection.show(box(of: it).offsetBy(dx: offset.x, dy: offset.y), zoom: canvas.zoomScale)
        world.bringSubviewToFront(selection)
    }

    // MARK: scroll, zoom, growing

    func updateContentSize(_ bounds: CGRect? = nil) {
        // Not in the middle of a pinch (each new % on the zoom pill lays the board out, which comes here): below about 75% the least
        // height is more than the zoomed one, and set then it slid the board up from under the fingers, off the screen (Dec 27).
        // The end of the pinch sets it.
        if pinching, zoomingNow { return }
        let z = canvas.zoomScale
        let b = bounds ?? contentBounds() ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let w = max(b.maxX + offset.x + 1400, view.bounds.width / z)
        let h = max(b.maxY + offset.y + 1500, view.bounds.height * 2 / z)
        world.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        overWorld.bounds = world.bounds
        let target = CGSize(width: w * z, height: h * z)
        if abs(canvas.contentSize.width - target.width) > 1 || abs(canvas.contentSize.height - target.height) > 1 {
            canvas.contentSize = target
        }
        if canvas.contentInset != .zero { canvas.contentInset = .zero }
    }

    /// The part of the board on screen (board units).
    var visibleBoard: CGRect {
        let z = canvas.zoomScale
        return CGRect(x: canvas.contentOffset.x / z - offset.x, y: canvas.contentOffset.y / z - offset.y,
                      width: canvas.bounds.width / z, height: canvas.bounds.height / z)
    }

    func syncWorld() {
        let z = canvas.zoomScale, o = canvas.contentOffset
        world.transform = CGAffineTransform(a: z, b: 0, c: 0, d: z, tx: -o.x, ty: -o.y)
        overWorld.transform = world.transform
        let vis = visibleBoard
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2
        var page = ""
        for p in pdfs.values.sorted(by: { $0.item.id < $1.item.id }) {
            let first = p.refresh(visible: vis, zoom: z, screenScale: scale)
            if page.isEmpty, first > 0 { page = (pdfs.count > 1 ? p.name + " · " : "") + "p. \(first) of \(p.doc.pageCount)" }
        }
        paperView.show(visible: vis, zoom: z)
        let zl = Int((z * 100).rounded())
        if page != currentPage || zl != lastZoomLabel {
            currentPage = page
            lastZoomLabel = zl
            title = page.isEmpty ? boardName : boardName + " · " + page
            bar.updatePills()
            bar.fitPills()
        }
        writing?.place()
        cardsFollowView()
        sectionsFollowView()
        arrowsFollowView()
        placeMapTools()
        placeBoardTools()
        minimap?.follow()
        farFollowView()
        focusFollowView()
        paintLinks()
        if spaceLive != nil { placeSpaceInk() }
        placeLassoGrips()
        readingFollowView()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        // what is selected can't change while the board scrolls: its box is kept, not worked out from every stroke for each frame
        scrolling = true
        defer { scrolling = false }
        syncWorld()
    }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) { if !decelerate { markschemeFollow(); runSeen(); contentsLook() } }
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { markschemeFollow(); runSeen(); contentsLook() }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { markschemeFollow() }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { syncWorld(); showSelection() }
    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        pinching = true
        // room past the end while it lasts, so that a small board zoomed far out stays under the fingers (updateContentSize takes it away)
        canvas.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: canvas.bounds.height * 2, right: canvas.bounds.width)
    }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        pinching = false
        if growAfterZoom { growAfterZoom = false; growIfNeeded() }
        updateContentSize()
        syncWorld()
        sharpenText()
        writing?.rescale()
    }

    /// Typed text draws itself: draw it again at the new zoom so it stays sharp.
    func sharpenText() {
        let z = canvas.zoomScale
        for v in itemViews.values { (v as? TextBlockView)?.setRenderScale(z) }
        sharpenCards()
        sharpenSections()
        sharpenArrows()
        sharpenMaps()
        sharpenBoards()
    }

    /// Something near the left or top edge: move everything right or down and scroll by the same amount, so nothing moves on screen.
    /// `bounds`: contentBounds, when it was just worked out. True when the board grew.
    @discardableResult
    func growIfNeeded(_ bounds: CGRect? = nil) -> Bool {
        guard let b = bounds ?? contentBounds() else { return false }
        let dx: CGFloat = b.minX + offset.x < edge ? edge - (b.minX + offset.x) + pad : 0
        let dy: CGFloat = b.minY + offset.y < edge ? edge - (b.minY + offset.y) + pad : 0
        guard dx > 0 || dy > 0 else { return false }
        shifting = true
        let z = canvas.zoomScale, o = canvas.contentOffset
        offset = CGPoint(x: offset.x + dx, y: offset.y + dy)
        canvas.drawing = canvas.drawing.transformed(using: CGAffineTransform(translationX: dx, y: dy))
        canvas.undoManager?.removeAllActions()
        noteInk()
        restoreInkUndo()
        rebuildItems()
        updateContentSize()
        canvas.contentOffset = CGPoint(x: o.x + dx * z, y: o.y + dy * z)
        syncWorld()
        shifting = false
        return true
    }

    // MARK: ink

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        if shifting { return }
        // the trail Undo keeps through growIfNeeded (the last 40 changes)
        if let was = inkNow {
            inkTrail.append(was)
            if inkTrail.count > 40 { inkTrail.removeFirst(inkTrail.count - 40) }
        }
        noteInk()
        arrowInkChanged()
        redPenInkChanged()
        // (each look at `drawing.strokes` makes a list of every stroke on the board: once here, not five times a stroke)
        var strokes = canvas.drawing.strokes
        let landed = strokes.count == strokeCount + 1
        if landed {
            strokeLanded()
            strokes = canvas.drawing.strokes // (a snapped or scratched-out stroke is another one by now)
            if !tutorIsBusy, let k = strokes.last {
                let box = k.renderBounds.offsetBy(dx: -offset.x, dy: -offset.y)
                lastStroke = (box, Date(), false)
                if run != nil { runWritten(at: CGPoint(x: box.midX, y: box.midY)) }
            }
            if TestHooks.isPenProbeRun { penProbe() }
            noteDrawnWith()
        }
        strokeCount = strokes.count
        lassoDrawingChanged()
        recordingDrawingChanged()
        if selected != nil { selected = nil }
        // the eraser under way says so for every stroke it takes, and the board only gets emptier: its size is looked at again at the next stroke
        let erasing = !landed && penDown && BoardTools.shared.tool == .eraser
        if zoomingNow { growAfterZoom = true } else if !erasing {
            let b = contentBounds()
            if !growIfNeeded(b) { updateContentSize(b) }
        }
        changed()
        if landed, !sections.shut.isEmpty, let k = strokes.last {
            // written where a folded section is: it opens, or the new ink would be hidden with the rest
            let b: CGRect = k.renderBounds.offsetBy(dx: -offset.x, dy: -offset.y)
            DispatchQueue.main.async { [weak self] in self?.openFold(at: CGPoint(x: b.midX, y: b.midY)) }
        }
    }

    // MARK: saving

    func changed() {
        focusStale()
        guard !readOnly else { return }
        dirty = true
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            // the Pencil is on the glass (the next stroke has begun): save once it lifts, so a save never lands in the middle of a stroke
            // (or the last save is still being written)
            if self.penDown || self.saveJob != nil { self.changed(); return }
            self.saveInBackground()
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    /// A stroke (or a scroll) is under way.
    var penDown: Bool {
        let g = canvas.drawingGestureRecognizer.state
        return canvas.isTracking || g == .began || g == .changed
    }

    @objc func saveNowSelector() { HangWatch.note("board: app resigning active, saving"); saveOpenCard(); endMapTyping(); saveNow(); BoardTools.shared.saveShared() }

    /// The data folder, for the pens file (NexusCore Pens): only a board of the data folder itself, not a tutor replay's or a copy's.
    var pensRoot: URL? { store?.folder == root ? root : nil }

    /// The save at once, on this thread: leaving the board, or something that reads its files next. After writing, `changed()` saves
    /// ink away from the Pencil instead (saveInBackground).
    func saveNow() {
        saveWork?.cancel()
        let under = saveJob
        settleSave()
        if let under { saveEnded(under) }
        guard dirty, !readOnly else { return }
        let began = CACurrentMediaTime()
        defer {
            // a slow save holds up the Pencil: the freeze recorder's breadcrumbs say how slow
            let ms = Int((CACurrentMediaTime() - began) * 1000)
            if ms >= 120 { HangWatch.note("board: save took \(ms) ms (\(content.strokes.count) strokes)") }
        }
        let taken = Set(content.items.map(\.id))
        content.strokes = ledger.strokes(canvas.drawing, offset: offset, taken: taken)
        recordingSaved()
        do {
            // what the laptop wrote since this board was read is merged in first, never written over (BoardController+Live)
            let merged = try reconcileBeforeSave()
            content = merged.content
            let ch = BoardFiles.changes(content)
            var wrote = Set(ch.tiles.keys.map(BoardFormat.tileFile) + ch.texts.keys.map(BoardFormat.textFile) + ch.removedTexts.map(BoardFormat.textFile))
            if content.meta != content.metaOnDisk { wrote.insert("board.json") }
            let docsBefore = content.docsOnDisk
            content = try BoardFiles.save(content, to: boardURL, write: { url, text in try FolderAccess.write(url, text) },
                                          remove: { url in try FileManager.default.removeItem(at: url) })
            // each block's .jsonl this save wrote or removed (NexusCore RichWords), so the next check doesn't read it back as someone else's
            for id in Set(docsBefore.keys).union(content.docsOnDisk.keys) where docsBefore[id] != content.docsOnDisk[id] { wrote.insert(RichWords.docFile(id)) }
            dirty = false
            stamps = stampsAfterSave(wrote: wrote)
            afterReconcile(merged)
            NotificationCenter.default.post(name: BoardController.savedNote, object: self, userInfo: ["path": path])
            afterSave()
            onSaved?(path)
        } catch {
            tell("Couldn't save the board: \(error.localizedDescription)")
        }
    }

    /// Size and time of each tile and text file, to notice another writer.
    func fileStamps() -> [String: String] { Self.fileStamps(of: boardURL) }

    /// The same for any board, on any thread.
    nonisolated static func fileStamps(of boardURL: URL) -> [String: String] {
        var out: [String: String] = [:]
        let fm = FileManager.default
        for dir in ["tiles", "text"] {
            let url = boardURL.appendingPathComponent(dir)
            let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
            for f in (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: keys)) ?? [] {
                let v = try? f.resourceValues(forKeys: Set(keys))
                out[dir + "/" + f.lastPathComponent] = "\(v?.fileSize ?? 0):\(v?.contentModificationDate?.timeIntervalSince1970 ?? 0)"
            }
        }
        if let v = try? boardURL.appendingPathComponent("board.json").resourceValues(forKeys: [.contentModificationDateKey]) {
            out["board.json"] = "\(v.contentModificationDate?.timeIntervalSince1970 ?? 0)"
        }
        return out
    }

    static let savedNote = Notification.Name("NexusBoardSaved")

    /// The same board open in the other pane was saved: read it in now rather than at the next look.
    @objc func otherPaneSaved(_ n: Notification) {
        guard (n.object as? BoardController) !== self, n.userInfo?["path"] as? String == path else { return }
        checkOutside()
    }

    /// Another device (sync) or app wrote the board: read it again, unless something here isn't saved yet (that wins on the next save).
    func checkOutside() {
        // the pens file changed (the laptop, or another board here): the bar and the tool in hand take it in
        if !covered, !penDown, BoardTools.shared.refresh(pensRoot) { toolChanged() }
        pensProbe()
        guard !opening, !inkComing, !rereading, !dirty, saveJob == nil, !covered, !penDown, spaceLive == nil, cards.move == nil else { return }
        let now = fileStamps()
        guard now != stamps else { return }
        if takeOutsideMatching(now) { return }
        if takeOutsideWords(now) { return } // only words changed (the laptop typing): the ink and its undo stay as they are
        guard writing == nil else { return } // a block is open: the whole board is read again once it closes
        // a big board is read again in the background, as it opens (BoardController+Open.swift)
        if rereadInBackground() { return }
        applyKeepingView(Self.read(boardURL, pad: pad, markSize: MarkView.size))
    }

    /// The board read again, the view kept where it is and what was selected still selected.
    func applyKeepingView(_ r: BoardRead) {
        let z = canvas.zoomScale
        let look = CGPoint(x: visibleBoard.minX, y: visibleBoard.minY)
        let keep = selected
        apply(r)
        updateContentSize()
        canvas.zoomScale = z
        updateContentSize()
        scroll(toBoard: look)
        if let keep, content.items.contains(where: { $0.id == keep }) { selected = keep } else { selected = nil }
    }

    // MARK: bar

    func updateBar() {
        guard isViewLoaded else { return }
        // rebuilt only when something it shows changed (this runs on every item move)
        let key = "\(selected ?? "")|\(pdfs.count)|\(readOnly)|\(paper.kind.rawValue)\(paper.size)|\(canvas.isRulerActive)|\(toolPanel != nil)|\(links.mode)\(links.showAll)\(links.color)"
        guard key != lastBarKey else { return }
        lastBarKey = key
        bar.refresh()
    }

    @objc func close() {
        rememberPlace()
        saveNow()
        onClose?()
    }

    @objc func undo() { canvas.undoManager?.undo() }
    @objc func redo() { canvas.undoManager?.redo() }

    /// A message over the board. With a sheet or popover up, a brief note is dropped and anything else (a failed save) goes on
    /// top of it; while an alert is up or a sheet is leaving, it waits and tries again, so it never passes unseen.
    func tell(_ message: String, brief: Bool = false, tries: Int = 0) {
        if let shown = presentedViewController {
            if brief { return }
            var top = shown
            while let next = top.presentedViewController { top = next }
            if top is UIAlertController || top.isBeingDismissed || top.isBeingPresented {
                guard tries < 120 else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    guard let self, self.view.window != nil else { return }
                    self.tell(message, tries: tries + 1)
                }
                return
            }
            let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "OK", style: .default))
            top.present(a, animated: true)
            return
        }
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        if brief {
            present(a, animated: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { a.dismiss(animated: true) }
        } else {
            a.addAction(UIAlertAction(title: "OK", style: .default))
            present(a, animated: true)
        }
    }

    // MARK: Contents (the PDF's chapters)

    func showContents(from anchor: UIView) {
        // the printout nearest the middle of the screen
        guard let p = nearestPrintout else { return }
        let items = p.outline().map { BoardViewController.OutlineItem(title: $0.title, page: $0.page, depth: $0.depth) }
        let list = ContentsViewController(items: items, pageCount: p.doc.pageCount)
        list.onPick = { [weak self] page in
            self?.dismiss(animated: true)
            self?.goTo(page: page, in: p)
        }
        list.onAskPage = { [weak self] in
            self?.dismiss(animated: true) { self?.askPage(p) }
        }
        let nav = UINavigationController(rootViewController: list)
        nav.modalPresentationStyle = .popover
        // (the page number may be off the bar, by his layout or for want of room: then from the bar's end)
        nav.popoverPresentationController?.sourceView = anchor.window == nil ? view : anchor
        nav.popoverPresentationController?.sourceRect = anchor.window == nil ? barEnd : anchor.bounds
        nav.preferredContentSize = CGSize(width: 380, height: 560)
        present(nav, animated: true)
    }

    func dist(_ r: CGRect, _ p: CGPoint) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX), dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return hypot(dx, dy)
    }

    func askPage(_ p: PdfPrintout) {
        let alert = UIAlertController(title: "Go to page", message: "1 to \(p.doc.pageCount)", preferredStyle: .alert)
        alert.addTextField { $0.keyboardType = .numberPad }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Go", style: .default) { [weak self, weak alert] _ in
            if let n = Int(alert?.textFields?.first?.text ?? "") { self?.goTo(page: n - 1, in: p) }
        })
        present(alert, animated: true)
    }

    func goTo(page i: Int, in p: PdfPrintout) {
        guard !p.frames.isEmpty else { return }
        let f = p.frames[min(max(i, 0), p.frames.count - 1)]
        let z = canvas.zoomScale
        scroll(toBoard: CGPoint(x: f.midX - canvas.bounds.width / 2 / z, y: f.minY - (20 + topInset) / z))
    }
}

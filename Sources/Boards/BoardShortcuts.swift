import UIKit
import PencilKit
import NexusCore

// The iPad's board keys and gestures (Settings › Shortcuts, "On a board"), kept apart from the board itself: the keys are the
// navigation controller's key commands (it is in the responder chain above the canvas), built from the keys in effect each time iPadOS
// asks, so an edit works at once and holding ⌘ lists them; the gestures are recognizers and a Pencil interaction added to the canvas,
// which look up the action bound to the gesture when it happens. Every action runs through BoardController.runShortcut(_:).

/// The board's navigation controller (BoardHost): its key commands and gestures.
final class BoardNavigationController: UINavigationController {
    private(set) var gestures: BoardGestures?

    var board: BoardController? { viewControllers.first as? BoardController }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if gestures == nil, let b = board { gestures = BoardGestures(board: b) }
    }

    override var keyCommands: [UIKeyCommand]? {
        // a sheet over the board (the text editor, a picker) keeps the keyboard to itself
        guard let b = board, presentedViewController == nil, !b.covered else { return [] }
        // a mind map's node picked: its keys, and letters are its words (MindMapTools.swift)
        var out: [UIKeyCommand] = b.mapKeyCommands(#selector(runMapKey(_:)))
        let map: Bool = !out.isEmpty || b.maps.typing != nil
        // the laptop's keys for Focus: F, and Esc ends it
        if !map, b.writing == nil {
            if b.focused.on { out.append(UIKeyCommand(title: "End Focus", action: #selector(endFocus), input: UIKeyCommand.inputEscape)) }
            out.append(UIKeyCommand(title: "Focus", action: #selector(toggleFocus), input: "f"))
        }
        for s in ShortcutCenter.shared.ipad.shortcuts where s.scope == "board" && s.kind == .key && b.canRunShortcut(s.id) {
            for k in s.keys {
                if let c = KeyMap.keyCommand(k, title: s.name, id: s.id, action: #selector(runKey(_:))), !map || !c.modifierFlags.subtracting(.shift).isEmpty { out.append(c) }
            }
        }
        // solving a question full screen: Esc goes back to it, as on the laptop (unless Esc has a selection to let go of)
        if b.solving && b.selected == nil && !map {
            out.append(UIKeyCommand(title: "Back to the question", action: #selector(backToQuestion), input: UIKeyCommand.inputEscape))
        }
        // solving: D puts the data booklet beside the board, or takes it away, as on the laptop
        if b.solving && b.writing == nil && !map {
            out.append(UIKeyCommand(title: "Data booklet", action: #selector(toggleBooklet), input: "d"))
        }
        // from question to question, by the keys the question's own page has
        if b.run != nil && b.writing == nil && !map {
            out.append(UIKeyCommand(title: "Next question", action: #selector(nextQuestion), input: "j"))
            out.append(UIKeyCommand(title: "Previous question", action: #selector(previousQuestion), input: "k"))
            out.append(UIKeyCommand(title: "Mark Done", action: #selector(markDone), input: "1"))
        }
        // the notebook's next and previous board, as the laptop's Ctrl+PageDown / Ctrl+PageUp (BoardController+Pages.swift)
        if !b.solving && b.writing == nil && b.pagesFolder != nil {
            out.append(UIKeyCommand(title: "Next page", action: #selector(nextPage), input: UIKeyCommand.inputPageDown, modifierFlags: .control))
            out.append(UIKeyCommand(title: "Previous page", action: #selector(previousPage), input: UIKeyCommand.inputPageUp, modifierFlags: .control))
        }
        return out
    }

    @objc func runMapKey(_ c: UIKeyCommand) {
        if let id = c.propertyList as? String { board?.runMapKey(id) }
    }
    @objc func toggleFocus() { board?.toggleFocus() }
    @objc func endFocus() { board?.endFocus() }
    @objc func nextPage() { board?.goToSibling(1) }
    @objc func previousPage() { board?.goToSibling(-1) }
    @objc func nextQuestion() { board?.goQuestion(1) }
    @objc func previousQuestion() { board?.goQuestion(-1) }
    @objc func markDone() { board?.markRun("done") }
    @objc func backToQuestion() { board?.close() }
    @objc func toggleBooklet() { board?.toggleBooklet() }

    @objc func runKey(_ c: UIKeyCommand) {
        if let id = c.propertyList as? String { board?.runShortcut(id) }
    }
}

extension BoardController {
    /// Whether a board shortcut can do anything now (a key that can't passes on to iPadOS).
    func canRunShortcut(_ id: String) -> Bool {
        switch id {
        case "board.close", "board.zoomIn", "board.zoomOut", "board.zoomReset": return true
        case "board.contents": return !pdfs.isEmpty
        case "board.edit": return !readOnly && (selectedItem?.type == "text" || selectedItem?.type == BoardCards.type || selectedMap != nil)
        case "board.delete", "board.deselect": return !readOnly && selected != nil
        default: return !readOnly
        }
    }

    /// Runs a board shortcut (a key or a gesture).
    func runShortcut(_ id: String) {
        guard canRunShortcut(id) else { return }
        switch id {
        case "board.close": close()
        case "board.undo", "gesture.undo": undo()
        case "board.redo", "gesture.redo": redo()
        case "board.zoomIn": zoomShortcut(by: 1.25)
        case "board.zoomOut": zoomShortcut(by: 0.8)
        case "board.zoomReset": zoomShortcut(by: nil)
        case "board.contents":
            showContents(from: bar.pagePill)
        case "board.fingers", "gesture.fingers":
            BoardTools.shared.fingersDraw.toggle()
            toolChanged()
            toast(BoardTools.shared.fingersDraw ? "Fingers draw too" : "Pencil only: fingers scroll and pick things")
        case "board.tools", "gesture.tools": toggleTools()
        case "board.pen": tools?.pen()
        case "board.eraser", "gesture.eraser": tools?.eraserAndBack()
        case "board.lasso": selectTool(.lasso)
        case "board.lastTool", "gesture.lastTool": tools?.last()
        case "board.addText": insertText()
        case "board.addCard": pickCard()
        case "board.addMap": insertMindMap()
        case "board.addImage": pickImage()
        case "board.addPdf": pickPdf()
        case "board.addRect": insertShape("rect")
        case "board.addEllipse": insertShape("ellipse")
        case "board.addLine": insertShape("line")
        case "board.addArrow": insertShape("arrow")
        case "board.edit": editSelected()
        case "board.delete": deleteSelected()
        case "board.deselect": selected = nil
        default: break
        }
    }

    var tools: BoardGestures? { (navigationController as? BoardNavigationController)?.gestures }

    /// Shows or hides the board's bars.
    func toggleTools() {
        setBarsHidden(!bar.isHidden)
    }

    /// Zoom about the middle of the screen; nil = actual size.
    func zoomShortcut(by factor: CGFloat?) {
        let mid = CGPoint(x: visibleBoard.midX, y: visibleBoard.midY)
        let z = factor.map { canvas.zoomScale * $0 } ?? 1
        canvas.zoomScale = min(max(z, canvas.minimumZoomScale), canvas.maximumZoomScale)
        updateContentSize()
        let nz = canvas.zoomScale
        scroll(toBoard: CGPoint(x: mid.x - canvas.bounds.width / 2 / nz, y: mid.y - canvas.bounds.height / 2 / nz))
        sharpenText()
        showSelection()
    }
}

/// A board's gestures (two- and three-finger taps, the Pencil's double-tap and squeeze) and its tool switches (eraser and back, the
/// last tool), for the actions Settings › Shortcuts puts on them. A two-finger double tap always shows everything on the board (the
/// zoom pill's "Show everything"); the two-finger tap waits for it to fail. While both Pencil gestures are left to iPadOS, PencilKit
/// does what Settings › Apple Pencil says; once one of them has a Nexus action, this board takes the Pencil's gestures and does
/// iPadOS's choice itself for the other. The board's quietCanvasMenus (BoardHoldMenu.swift) leaves these taps on.
final class BoardGestures: NSObject, UIGestureRecognizerDelegate, UIPencilInteractionDelegate {
    weak var board: BoardController?
    let twoFingers = UITapGestureRecognizer()
    let threeFingers = UITapGestureRecognizer()
    let twoFingersTwice = UITapGestureRecognizer()
    let pencil = UIPencilInteraction()
    private var observer: NSObjectProtocol?
    private var turnedOff: [UIPencilInteraction] = []

    init(board: BoardController) {
        self.board = board
        super.init()
        twoFingersTwice.numberOfTapsRequired = 2
        for (g, n) in [(twoFingers, 2), (threeFingers, 3), (twoFingersTwice, 2)] {
            g.numberOfTouchesRequired = n
            g.allowedTouchTypes = BoardController.direct
            g.cancelsTouchesInView = false
            g.delegate = self
            g.addTarget(self, action: #selector(tapped(_:)))
            board.canvas.addGestureRecognizer(g)
        }
        twoFingers.require(toFail: twoFingersTwice)
        // a quick pinch is never a tap: a pinch read as a two-finger tap ran Undo (the Nov 12 crash came through this way)
        if let pinch = board.canvas.pinchGestureRecognizer {
            for g in [twoFingers, threeFingers, twoFingersTwice] { g.require(toFail: pinch) }
        }
        pencil.delegate = self
        board.canvas.addInteraction(pencil)
        observer = NotificationCenter.default.addObserver(forName: ShortcutCenter.changed, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        refresh()
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    /// a palm (a wide touch) is never two or three fingers tapping
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !(touch.type == .direct && touch.majorRadius > BoardController.palmRadius)
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        guard g.state == .ended else { return }
        // the Pencil writing or just lifted: a hand landing on the glass, not an Undo (Redo, Show everything)
        if board?.palmQuiet == true { return }
        if g === twoFingersTwice {
            if let b = board, !b.covered { b.showEverything() }
            return
        }
        run(g === twoFingers ? ShortcutRegistry.twoFingerTap : ShortcutRegistry.threeFingerTap)
    }

    /// Runs what the gesture is bound to now.
    func run(_ gesture: String) {
        guard let b = board, !b.covered, let id = ShortcutCenter.shared.action(forGesture: gesture) else { return }
        if id == ShortcutRegistry.systemPencil { systemAction(gesture); return }
        b.runShortcut(id)
    }

    // MARK: the Pencil

    /// Takes the Pencil's gestures only when one of them has a Nexus action (or is off); otherwise PencilKit's own handling stays.
    func refresh() {
        // (a squeeze set to iPadOS's tool palette is the board's to show: PencilKit's own palette isn't the board's tools)
        let mine = ShortcutRegistry.pencilGestures.contains { ShortcutCenter.shared.action(forGesture: $0) != ShortcutRegistry.systemPencil }
            || (Self.squeezeShowsPalette && ShortcutCenter.shared.action(forGesture: ShortcutRegistry.pencilSqueeze) == ShortcutRegistry.systemPencil)
        pencil.isEnabled = mine
        if mine {
            guard let canvas = board?.canvas else { return }
            var views: [UIView] = []
            var v: UIView? = canvas
            while let x = v { views.append(x); v = x.superview }
            for view in views {
                for i in view.interactions {
                    if let p = i as? UIPencilInteraction, p !== pencil, p.isEnabled { p.isEnabled = false; turnedOff.append(p) }
                }
            }
        } else {
            for p in turnedOff { p.isEnabled = true }
            turnedOff = []
        }
    }

    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        run(ShortcutRegistry.pencilDoubleTap)
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        run(ShortcutRegistry.pencilDoubleTap)
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        guard squeeze.phase == .ended else { return }
        // where the Pencil is (when it hovers), for the tool palette at its tip
        squeezedAt = squeeze.hoverPose.flatMap { pose in interaction.view.map { v in (v, pose.location) } }
        run(ShortcutRegistry.pencilSqueeze)
    }

    /// The view and place of the last squeeze, when the Pencil was hovering (Apple Pencil Pro).
    private var squeezedAt: (UIView, CGPoint)?

    /// iPadOS's squeeze setting is the tool palette: the board takes the squeeze to show its own (the quick ring's fan at the tip).
    static var squeezeShowsPalette: Bool {
        if #available(iOS 17.5, *) { return UIPencilInteraction.preferredSqueezeAction == .showContextualPalette }
        return false
    }

    /// What Settings › Apple Pencil says for this gesture, done here (only while the board has taken the Pencil's gestures).
    func systemAction(_ gesture: String) {
        var action = UIPencilInteraction.preferredTapAction
        if gesture == ShortcutRegistry.pencilSqueeze {
            if #available(iOS 17.5, *) { action = UIPencilInteraction.preferredSqueezeAction } else { return }
        }
        if gesture == ShortcutRegistry.pencilSqueeze, Self.squeezeShowsPalette, let b = board {
            // the tool palette at the Pencil's tip (the quick ring's fan); without a hover place, by the ring itself
            let at = squeezedAt.map { $0.0.convert($0.1, to: b.quickRing) } ?? CGPoint(x: b.quickRing.bounds.midX, y: b.quickRing.bounds.midY)
            squeezedAt = nil
            b.quickRing.openAt(at)
            return
        }
        switch action {
        case .ignore: break
        case .switchEraser: eraserAndBack()
        case .switchPrevious: last()
        default: board?.toggleTools()
        }
    }

    // MARK: tools (the board's bar keeps the tool, BoardTools)

    func pen() {
        board?.selectTool(.pen)
    }

    func eraserAndBack() {
        let t = BoardTools.shared
        if t.tool == .eraser { board?.selectTool(t.previousTool == .eraser ? .pen : t.previousTool) } else { board?.selectTool(.eraser) }
    }

    func last() {
        let t = BoardTools.shared
        board?.selectTool(t.previousTool == t.tool ? .pen : t.previousTool)
    }
}

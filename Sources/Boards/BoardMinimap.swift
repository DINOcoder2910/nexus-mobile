import UIKit
import NexusCore

/// The minimap (nexus desktop/src/board/minimap.tsx): the whole board small, bottom right, with the view as a frame. A tap or a drag on
/// it goes there. Only the iPad has it: on an iPhone it would cover what it shows the way to. On or off is this device's own.
final class BoardMinimap: UIView {
    static let size = CGSize(width: 184, height: 122)
    private static let key = "board.minimap"
    static var on: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    weak var board: BoardController?
    private let sheet = MinimapPaper()
    private let frameView = UIView()
    private var ink: [CGRect] = []
    private var inkAsk = 0
    private var hold = CGPoint.zero
    private var observer: NSObjectProtocol?

    init(_ b: BoardController) {
        board = b
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        layer.cornerRadius = 10
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.5
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.14
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 2)
        sheet.frame = bounds
        sheet.backgroundColor = .clear
        sheet.isUserInteractionEnabled = false
        sheet.layer.cornerRadius = 10
        sheet.clipsToBounds = true
        addSubview(sheet)
        frameView.isUserInteractionEnabled = false
        frameView.layer.borderWidth = 1.5
        frameView.layer.cornerRadius = 3
        addSubview(frameView)
        isAccessibilityElement = true
        accessibilityIdentifier = "minimap"
        accessibilityLabel = "Minimap"
        accessibilityHint = "The whole board small. Drag on it to go there"
        observer = NotificationCenter.default.addObserver(forName: BoardController.savedNote, object: b, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.readInk() }
        }
        readInk()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    /// Where there is ink, in squares, worked out away from the Pencil.
    private func readInk() {
        guard let strokes = board?.content.strokes else { return }
        inkAsk += 1
        let n: Int = inkAsk
        Task { [weak self] in
            let cells: [CGRect] = await Task.detached(priority: .utility) {
                let side = 160.0
                var seen = Set<[Int]>()
                for s in strokes {
                    for (i, p) in s.points.enumerated() where i % 4 == 0 && p.count >= 2 { seen.insert([Int((p[0] / side).rounded(.down)), Int((p[1] / side).rounded(.down))]) }
                }
                return seen.map { CGRect(x: Double($0[0]) * side, y: Double($0[1]) * side, width: side, height: side) }
            }.value
            guard let self, self.inkAsk == n else { return }
            self.ink = cells
            self.changed()
        }
    }

    /// Something on the board changed or moved.
    func changed() {
        guard let board else { return }
        var all = CGRect.null
        var things: [MinimapPaper.Thing] = []
        for it in board.content.items where !BoardLinks.isLink(it) && !board.sections.away.contains(it.id) {
            let r: CGRect = board.box(of: it), section: Bool = BoardSections.isSection(it)
            guard r.width.isFinite, r.height.isFinite, !r.isNull else { continue }
            all = all.union(r)
            things.append(.init(box: r, section: section, color: it.type == "shape" ? nil : it.string("color").flatMap { CardColor(rawValue: $0) }))
        }
        for r in ink { all = all.union(r) }
        if all.isNull { all = board.visibleBoard }
        let pad: CGFloat = 7
        let s: CGFloat = min((Self.size.width - 2 * pad) / max(1, all.width), (Self.size.height - 2 * pad) / max(1, all.height), 0.12)
        sheet.scale = s
        sheet.origin = CGPoint(x: (Self.size.width - all.width * s) / 2 - all.minX * s, y: (Self.size.height - all.height * s) / 2 - all.minY * s)
        sheet.things = things.filter(\.section).sorted { $0.box.width * $0.box.height > $1.box.width * $1.box.height } + things.filter { !$0.section }
        sheet.ink = ink
        sheet.dark = board.paperView.dark
        backgroundColor = BlockLook.rgb(sheet.dark ? "#2A2A2D" : "#FFFFFF").withAlphaComponent(0.94)
        layer.borderColor = UIColor(white: sheet.dark ? 1 : 0, alpha: 0.16).cgColor
        let accent: UIColor = Kit.ui.accent.resolvedColor(with: traitCollection)
        frameView.layer.borderColor = accent.cgColor
        frameView.backgroundColor = accent.withAlphaComponent(0.08)
        sheet.setNeedsDisplay()
        follow()
    }

    /// The frame where the view is (each frame of a scroll).
    func follow() {
        guard let v = board?.visibleBoard else { return }
        let s: CGFloat = sheet.scale, o: CGPoint = sheet.origin, W: CGFloat = Self.size.width, H: CGFloat = Self.size.height
        let x0: CGFloat = min(W - 8, max(0, v.minX * s + o.x)), y0: CGFloat = min(H - 8, max(0, v.minY * s + o.y))
        let x1: CGFloat = max(x0 + 8, min(W, v.maxX * s + o.x)), y1: CGFloat = max(y0 + 8, min(H, v.maxY * s + o.y))
        frameView.frame = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    private func point(_ t: UITouch) -> CGPoint {
        let p: CGPoint = t.location(in: self)
        return CGPoint(x: (p.x - sheet.origin.x) / max(sheet.scale, 0.0001), y: (p.y - sheet.origin.y) / max(sheet.scale, 0.0001))
    }
    private func go(_ p: CGPoint) {
        guard let board else { return }
        let v: CGRect = board.visibleBoard
        board.scroll(toBoard: CGPoint(x: p.x + hold.x - v.width / 2, y: p.y + hold.y - v.height / 2))
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first, let v = board?.visibleBoard else { return }
        let p: CGPoint = point(t)
        // (taken by the frame, it goes along from where it is held; pressed elsewhere, the view goes there)
        let inside: Bool = v.contains(p)
        hold = inside ? CGPoint(x: v.midX - p.x, y: v.midY - p.y) : .zero
        if !inside { go(p) }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { if let t = touches.first { go(point(t)) } }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { board?.contentsLook() }
}

private final class MinimapPaper: UIView {
    struct Thing { var box: CGRect; var section: Bool; var color: CardColor? }
    var things: [Thing] = []
    var ink: [CGRect] = []
    var scale: CGFloat = 0.1
    var origin = CGPoint.zero
    var dark = false

    override func draw(_ rect: CGRect) {
        let soft: UIColor = BlockLook.rgb(dark ? "#FFFFFF" : "#23231F")
        func shape(_ b: CGRect, _ r: CGFloat) -> UIBezierPath {
            UIBezierPath(roundedRect: CGRect(x: b.minX * scale + origin.x, y: b.minY * scale + origin.y, width: max(1.5, b.width * scale), height: max(1.5, b.height * scale)), cornerRadius: r)
        }
        soft.withAlphaComponent(dark ? 0.12 : 0.08).setFill()
        for b in ink { shape(b, 1).fill() }
        for t in things {
            let hue: UIColor = t.section || t.color != nil ? SectionLook.hue(t.color) : soft
            let p: UIBezierPath = shape(t.box, t.section ? 2.5 : 1)
            hue.withAlphaComponent(t.section ? (dark ? 0.32 : 0.24) : t.color != nil ? 0.42 : dark ? 0.2 : 0.13).setFill()
            p.fill()
            if t.section { hue.withAlphaComponent(0.75).setStroke(); p.lineWidth = 0.75; p.stroke() }
        }
    }
}

extension BoardController {
    func minimapAction() -> UIAction {
        let a = UIAction(title: "Minimap", image: UIImage(systemName: "map"), state: BoardMinimap.on ? .on : .off) { [weak self] _ in self?.flipMinimap() }
        a.accessibilityIdentifier = "minimap-btn"
        return a
    }
    func flipMinimap() {
        BoardMinimap.on.toggle()
        placeMinimap()
        bar.refresh()
    }

    /// Made, put in its corner or taken away; not where the pane is too narrow for it.
    func placeMinimap() {
        let want: Bool = BoardMinimap.on && !Device.isPhone && !replay && !solving && view.bounds.width >= 520
        guard want else { minimap?.removeFromSuperview(); minimap = nil; return }
        let m: BoardMinimap
        if let had = minimap { m = had } else {
            m = BoardMinimap(self)
            minimap = m
            view.insertSubview(m, belowSubview: bar)
            m.changed()
        }
        let covered: CGFloat = contentsList?.panel == nil ? cardsListWidth : BoardContentsPanel.width
        let f = CGRect(x: view.bounds.width - covered - view.safeAreaInsets.right - 14 - BoardMinimap.size.width,
                       y: view.bounds.height - view.safeAreaInsets.bottom - 14 - BoardMinimap.size.height, width: BoardMinimap.size.width, height: BoardMinimap.size.height)
        if m.frame != f { m.frame = f }
    }
}

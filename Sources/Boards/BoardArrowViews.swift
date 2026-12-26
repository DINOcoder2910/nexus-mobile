import UIKit
import NexusCore

/// The arrows of one board as drawn (the laptop's board/arrowlayer.ts): lines over the sections and under the things, their words over
/// the things. The ends' boxes are kept, so while something is dragged only what is on it is measured, and only the lines that changed
/// are drawn again. Where each runs is NexusCore BoardArrows'.
@MainActor
final class ArrowsOnBoard {
    /// Board units, each put where the board's own 0, 0 is. `over`: the arrows to a spot on a page (the page would hide them), and
    /// every arrow's words.
    let under = UIView(), over = UIView()
    var all: [String: ArrowOnBoard] = [:]
    /// as they are in the board: what is drawn over what, and which label keeps the middle of its line
    var order: [String] = []
    /// how much bigger heads, labels and lines are drawn (zoomed out), and that the labels are gone
    var k: Double = 1
    var far = false
    /// a folded section's title keeps its size on the screen: the scale its arrows were last measured at
    var tabK: CGFloat = 1
    /// where the ink that arrows end at is
    var ink: [String: CGRect] = [:]
    var inkWork: DispatchWorkItem?
    var picked: String?
    var lastTap: (id: String, at: TimeInterval)?
    /// the words being typed on one
    var naming: (id: String, field: UITextField)?
    /// one being drawn, or an end being moved
    var going: ArrowGoing?
    weak var drawer: ArrowDrawer?
    let sketch = ArrowSketch(frame: .zero)
    let dots = ArrowDots(frame: .zero)
    let bar = BesideBar(frame: .zero)
    var spoken: [String: ArrowSpoken] = [:]
}

/// An arrow's end on the board: `owner` is the thing whose moving moves it (a folded section, for what is hidden in it).
struct ArrowSpot {
    var end: BoardArrows.End
    var owner: String
    /// a folded section's title
    var tab = false
    /// a spot on a page: the arrow lies over the page
    var onto = false
}

/// One arrow: its line, its heads and the wide line under it while it is picked.
@MainActor
final class ArrowOnBoard {
    var item: BoardItem
    var a: ArrowSpot?, b: ArrowSpot?
    private(set) var ends: BoardArrows.Ends?
    private(set) var drawn: BoardArrows.Drawn?
    /// where its label is
    var mid = BoardArrows.Pt(0, 0)
    let layer = CALayer()
    private let halo = CAShapeLayer(), line = CAShapeLayer(), heads = CAShapeLayer()
    private(set) var label: ArrowLabel?
    private var look: Look?
    private var way: Way?

    private struct Look: Equatable { var color: CardColor?; var hex: String?; var label: String; var dark: Bool; var picked: Bool }
    private struct Way: Equatable { var ends: BoardArrows.Ends; var line: BoardArrows.Line; var heads: BoardArrows.Heads; var k: Double }

    init(_ it: BoardItem) {
        item = it
        for l in [halo, line, heads] {
            l.fillColor = nil
            l.lineCap = .round
            l.lineJoin = .round
            layer.addSublayer(l)
        }
    }

    static func hue(_ it: BoardItem) -> UIColor {
        if let c = BoardArrows.color(it) { return BoardPalette.hue(c) }
        return BoardArrows.ownHex(it).map { BlockLook.rgb($0) } ?? BoardPalette.hue(nil)
    }
    static func ink(_ hue: UIColor, dark: Bool) -> UIColor { dark ? BoardPalette.mix(hue, 0.82, .white) : BoardPalette.mix(hue, 0.92, .black) }

    /// Its colours and words, when they changed.
    func dress(dark: Bool, picked: Bool, accent: UIColor, labels: UIView) {
        let l = Look(color: BoardArrows.color(item), hex: BoardArrows.ownHex(item), label: BoardArrows.label(item), dark: dark, picked: picked)
        guard l != look else { return }
        look = l
        let hue: UIColor = ArrowOnBoard.hue(item)
        let c: CGColor = ArrowOnBoard.ink(hue, dark: dark).cgColor
        line.strokeColor = c
        heads.strokeColor = c
        heads.fillColor = c
        halo.strokeColor = accent.withAlphaComponent(0.26).cgColor
        halo.isHidden = !picked
        if l.label.isEmpty {
            label?.removeFromSuperview()
            label = nil
        } else {
            let v: ArrowLabel = label ?? ArrowLabel(frame: .zero)
            if v.superview == nil { labels.addSubview(v) }
            label = v
            v.show(l.label, hue: hue, dark: dark, picked: picked ? accent : nil)
        }
    }

    /// Where it runs now; nil: it isn't shown (both ends in one folded section, or an end that isn't there). True when it changed.
    @discardableResult
    func run(_ e: BoardArrows.Ends?, k: Double) -> Bool {
        guard let e else {
            guard way != nil || !layer.isHidden else { return false }
            way = nil
            ends = nil
            drawn = nil
            layer.isHidden = true
            label?.isHidden = true
            return true
        }
        let w = Way(ends: e, line: BoardArrows.line(item), heads: BoardArrows.heads(item), k: k)
        guard w != way else { return false }
        way = w
        ends = e
        let d: BoardArrows.Drawn = BoardArrows.drawn(e, w.line, w.heads, k: k)
        drawn = d
        mid = d.mid
        layer.isHidden = false
        let path: CGPath = ArrowOnBoard.path(d.path).cgPath
        line.path = path
        halo.path = path
        let points = UIBezierPath()
        for h in d.heads { points.append(ArrowOnBoard.path(BoardArrows.headPath(h, k: k))) }
        heads.path = points.cgPath
        line.lineWidth = CGFloat(1.75 * k)
        heads.lineWidth = CGFloat(1.2 * k)
        halo.lineWidth = CGFloat(9 * k)
        return true
    }

    /// The things it joins ease to their places: so does it, from how it ran before.
    func ease(from e: BoardArrows.Ends, _ seconds: Double) {
        guard let w = way else { return }
        let was: BoardArrows.Drawn = BoardArrows.drawn(e, w.line, w.heads, k: w.k)
        let points = UIBezierPath()
        for h in was.heads { points.append(ArrowOnBoard.path(BoardArrows.headPath(h, k: w.k))) }
        for (l, p) in [(line, ArrowOnBoard.path(was.path)), (halo, ArrowOnBoard.path(was.path)), (heads, points)] {
            let a = CABasicAnimation(keyPath: "path")
            a.fromValue = p.cgPath
            a.duration = seconds
            a.timingFunction = CAMediaTimingFunction(name: .easeOut)
            l.add(a, forKey: "ease")
        }
        guard let v = label else { return }
        let to: CGPoint = v.center
        v.center = CGPoint(x: was.mid.x, y: was.mid.y)
        CardMove.animate(seconds, { v.center = to })
    }

    static func path(_ steps: [BoardArrows.Step]) -> UIBezierPath {
        func at(_ p: BoardArrows.Pt) -> CGPoint { CGPoint(x: p.x, y: p.y) }
        let p = UIBezierPath()
        for s in steps {
            switch s {
            case .move(let a): p.move(to: at(a))
            case .line(let a): p.addLine(to: at(a))
            case .quad(let c, let a): p.addQuadCurve(to: at(a), controlPoint: at(c))
            case .curve(let c, let d, let a): p.addCurve(to: at(a), controlPoint1: at(c), controlPoint2: at(d))
            case .close: p.close()
            }
        }
        return p
    }
}

/// The words on an arrow: a small pill on the middle of its line.
final class ArrowLabel: UIView {
    static let most: CGFloat = 170
    private let words = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.cornerRadius = 7
        layer.cornerCurve = .continuous
        words.font = UIFont.nx(12, .medium)
        words.numberOfLines = 0
        words.textAlignment = .center
        addSubview(words)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// `picked`: the line round it then.
    func show(_ s: String, hue: UIColor, dark: Bool, picked: UIColor?) {
        backgroundColor = dark ? BoardPalette.night : .white
        layer.borderWidth = picked == nil ? 1 : 1.5
        layer.borderColor = (picked ?? (dark ? BoardPalette.mix(hue, 0.45, BoardPalette.night) : BoardPalette.mix(hue, 0.34, .white))).cgColor
        words.textColor = BoardPalette.ink(hue, dark: dark)
        guard words.text != s else { return }
        words.text = s
        let fit: CGSize = words.sizeThatFits(CGSize(width: ArrowLabel.most - 16, height: .greatestFiniteMagnitude))
        let w: CGFloat = min(ArrowLabel.most - 16, ceil(fit.width)), h: CGFloat = ceil(fit.height)
        bounds = CGRect(x: 0, y: 0, width: w + 16, height: h + 4)
        words.frame = CGRect(x: 8, y: 2, width: w, height: h)
    }

    func put(at p: BoardArrows.Pt, k: Double) {
        let t = CGAffineTransform(scaleX: CGFloat(k), y: CGFloat(k)), c = CGPoint(x: p.x, y: p.y)
        if transform != t { transform = t }
        if center != c { center = c }
    }

    /// Words stay sharp zoomed in.
    func setRenderScale(_ s: CGFloat) {
        if words.contentScaleFactor != s { words.contentScaleFactor = s; words.setNeedsDisplay() }
    }
}

/// The dots at the sides of the picked thing, or on a picked arrow's two ends, in the board's view (screen points). It only draws
/// them; the board's own drag starts from one (BoardController+ArrowMaking.swift), so the Pencil draws straight over them.
final class ArrowDots: UIView {
    private var knobs: [UIView] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
        for _ in 0..<4 {
            let v = UIView(frame: CGRect(x: 0, y: 0, width: 11, height: 11))
            v.layer.cornerRadius = 5.5
            v.layer.borderWidth = 1.5
            addSubview(v)
            knobs.append(v)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ at: [CGPoint]) {
        isHidden = at.isEmpty
        guard !at.isEmpty else { return }
        let edge: CGColor = Kit.ui.accent.resolvedColor(with: traitCollection).cgColor
        for (i, v) in knobs.enumerated() {
            v.isHidden = i >= at.count
            if i < at.count { v.center = at[i] }
            v.layer.borderColor = edge
            v.backgroundColor = .systemBackground
        }
    }
}

/// The arrow being drawn, over the board: its line and head, and what it goes from and to lit (board units).
final class ArrowSketch: UIView {
    private let lit = CAShapeLayer(), line = CAShapeLayer(), head = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for l in [lit, line, head] {
            l.fillColor = nil
            l.lineCap = .round
            l.lineJoin = .round
            layer.addSublayer(l)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ boxes: [CGRect], _ d: BoardArrows.Drawn?, zoom: CGFloat) {
        let accent: UIColor = Kit.ui.accent.resolvedColor(with: traitCollection)
        let pt: CGFloat = 1 / max(zoom, 0.01), k: CGFloat = max(1, pt)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let round = UIBezierPath()
        for b in boxes { round.append(UIBezierPath(roundedRect: b.insetBy(dx: -4 * pt, dy: -4 * pt), cornerRadius: 8 * pt)) }
        lit.path = round.cgPath
        lit.strokeColor = accent.cgColor
        lit.fillColor = accent.withAlphaComponent(0.12).cgColor
        lit.lineWidth = 2 * pt
        line.path = d.map { ArrowOnBoard.path($0.path).cgPath }
        line.strokeColor = accent.cgColor
        line.lineWidth = 2 * pt
        head.path = d?.heads.first.map { ArrowOnBoard.path(BoardArrows.headPath($0, k: Double(k))).cgPath }
        head.fillColor = accent.cgColor
        CATransaction.commit()
    }
}

/// Insert › Arrow: the next drag over the board, a finger's or the Pencil's, draws one; so do a tap on one thing and a tap on another.
/// In the board's view, under its bar.
final class ArrowDrawer: UIView {
    enum Phase { case down, moved, up, off }
    var onTouch: ((Phase, CGPoint) -> Void)?
    private weak var finger: UITouch?
    /// where the finger went down, and that its start was tapped before
    var start: CGPoint?
    var second = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.black.withAlphaComponent(0.03)
        accessibilityIdentifier = "arrow-drawer"
        isAccessibilityElement = true
        accessibilityLabel = "Draw an arrow"
        accessibilityHint = "Drag from one thing to another"
        accessibilityTraits = .allowsDirectInteraction
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard finger == nil, let t = touches.first else { return }
        finger = t
        onTouch?(.down, t.location(in: self))
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = finger, touches.contains(t) else { return }
        onTouch?(.moved, t.location(in: self))
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = finger, touches.contains(t) else { return }
        finger = nil
        onTouch?(.up, t.location(in: self))
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = finger, touches.contains(t) else { return }
        finger = nil
        onTouch?(.off, t.location(in: self))
    }
}

import UIKit
import NexusCore

/// How a mind map looks (the laptop's things.css): sizes by level, and a branch's colours mixed from its hue, light and dark.
@MainActor
enum MindMapLook {
    struct Level {
        var size: CGFloat
        var weight: UIFont.Weight
        var line: CGFloat
        var side: CGFloat
        var top: CGFloat
        var corner: CGFloat
        var font: UIFont { UIFont.nx(size, weight) }
    }
    nonisolated static func level(_ n: Int) -> Level {
        switch n {
        case 0: return Level(size: 19, weight: .semibold, line: 25, side: 19, top: 11, corner: 14)
        case 1: return Level(size: 15.5, weight: .semibold, line: 21, side: 13, top: 7, corner: 9)
        default: return Level(size: 14, weight: .regular, line: 19, side: 8, top: 4, corner: 9)
        }
    }

    // MARK: colours

    private nonisolated static let hues: [String: String] = [
        "yellow": "#E2B007", "green": "#3FA45B", "blue": "#3D7BE0", "pink": "#DE5C9D", "orange": "#E8833A", "purple": "#8A63D2",
        "red": "#D9483B", "grey": "#77776F",
    ]
    nonisolated static func hue(_ name: String?) -> UIColor { BlockLook.rgb(hues[name ?? ""] ?? "#8A8A82") }
    nonisolated static func mix(_ a: UIColor, _ share: CGFloat, _ b: UIColor) -> UIColor {
        var p: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0), q: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        a.getRed(&p.0, green: &p.1, blue: &p.2, alpha: &p.3)
        b.getRed(&q.0, green: &q.1, blue: &q.2, alpha: &q.3)
        let rest: CGFloat = 1 - share
        let r: CGFloat = p.0 * share + q.0 * rest
        let g: CGFloat = p.1 * share + q.1 * rest
        let bl: CGFloat = p.2 * share + q.2 * rest
        return UIColor(red: r, green: g, blue: bl, alpha: 1)
    }
    private nonisolated static let night = BlockLook.rgb("#1C1C1E")
    nonisolated static func solid(_ name: String?, dark: Bool) -> UIColor { dark ? mix(hue(name), 0.28, night) : mix(hue(name), 0.17, .white) }
    nonisolated static func line(_ name: String?, dark: Bool) -> UIColor {
        if name == nil { return BlockLook.rgb(dark ? "#6F6F6A" : "#B5B5AE") }
        return dark ? mix(hue(name), 0.55, night) : mix(hue(name), 0.48, .white)
    }
    nonisolated static func ink(_ name: String?, level: Int, dark: Bool) -> UIColor {
        if level == 0, name == nil { return dark ? night : .white }
        let c: UIColor = dark ? mix(hue(name), 0.42, .white) : mix(hue(name), 0.58, .black)
        return level < 2 ? c : mix(c, 0.45, BlockLook.rgb(dark ? "#E9E9E6" : "#1B1B1B"))
    }
    /// nil: a node of the third level on stands on the paper
    nonisolated static func back(_ name: String?, level: Int, card: Bool, dark: Bool) -> UIColor? {
        if card { return CardLook.back(nil, dark: dark) }
        if level == 0, name == nil { return BlockLook.rgb(dark ? "#EDEDEA" : "#2B2B2E") }
        return level < 2 ? solid(name, dark: dark) : nil
    }

    // MARK: words

    static func words(_ s: String, level n: Int, ink: UIColor) -> NSAttributedString {
        let l: Level = level(n), font: UIFont = l.font
        let p = NSMutableParagraphStyle()
        p.lineSpacing = max(0, l.line - font.lineHeight)
        p.lineBreakMode = .byWordWrapping
        let base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink, .paragraphStyle: p]
        let out = NSMutableAttributedString()
        for piece in MindMap.pieces(s) {
            var a: [NSAttributedString.Key: Any] = base
            switch piece.kind {
            case .plain: break
            case .bold: a[.font] = UIFont.nx(l.size, .bold)
            case .slanted:
                if let d = font.fontDescriptor.withSymbolicTraits(.traitItalic) { a[.font] = UIFont(descriptor: d, size: l.size) }
            case .marked: a[.backgroundColor] = BlockLook.rgb("#F4C542").withAlphaComponent(0.45)
            case .maths:
                // (its TeX until its picture is drawn; the board draws the map again then)
                if let box = BlockStyler.mathBox(piece.text, display: false, size: l.size, color: ink), let img = box.picture() {
                    let t = NSTextAttachment()
                    t.image = img
                    t.bounds = CGRect(x: 0, y: (font.capHeight - box.size.height) / 2, width: box.size.width, height: box.size.height)
                    let m = NSMutableAttributedString(attachment: t)
                    m.addAttributes([.paragraphStyle: p, .font: font], range: NSRange(location: 0, length: m.length))
                    out.append(m)
                    continue
                }
            }
            out.append(NSAttributedString(string: piece.text, attributes: a))
        }
        return out
    }

    private static let sizes: NSCache<NSString, NSValue> = { let c = NSCache<NSString, NSValue>(); c.countLimit = 4000; return c }()
    static func forgetSizes() { sizes.removeAllObjects() }

    /// A node as big as its words need (`raw`: as typed, its marks showing).
    static func size(_ s: String, level n: Int, ink: UIColor, raw: Bool = false) -> (w: Double, h: Double) {
        let key = "\(min(n, 2))\(raw ? "r" : "")|\(s)" as NSString
        if let had = sizes.object(forKey: key)?.cgSizeValue { return (Double(had.width), Double(had.height)) }
        let l: Level = level(n)
        let text: NSAttributedString = raw ? NSAttributedString(string: s, attributes: typed(n, ink: ink, zoom: 1)) : words(s, level: n, ink: ink)
        let room = CGSize(width: CGFloat(MindMap.textMax), height: 10_000)
        let r: CGRect = text.boundingRect(with: room, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        let extra: CGFloat = max(0, l.line - l.font.lineHeight)
        let w: CGFloat = min(room.width, max(12, r.width.rounded(.up))) + 2 * l.side + (raw ? 3 : 0)
        let h: CGFloat = max(l.line, (r.height + extra).rounded(.up)) + 2 * l.top
        sizes.setObject(NSValue(cgSize: CGSize(width: w, height: h)), forKey: key)
        return (Double(w), Double(h))
    }
    /// The words while they are typed.
    static func typed(_ n: Int, ink: UIColor, zoom: CGFloat) -> [NSAttributedString.Key: Any] {
        let l: Level = level(n), font = UIFont.nx(l.size * zoom, l.weight)
        let p = NSMutableParagraphStyle()
        p.lineSpacing = max(0, l.line - l.font.lineHeight) * zoom
        return [.font: font, .foregroundColor: ink, .paragraphStyle: p]
    }
}

/// One node: its words on its colour, the ring when it is picked, and beside it how much its fold hides.
final class MindMapNodeView: UIView {
    struct Shown: Equatable {
        var text: String
        var level: Int
        var color: String?
        var card: Bool
        var hides: Int
        var dark: Bool
        /// 1 picked, 2 a branch would land in it
        var ring: Int
        var typing: Bool
        var fade: Bool
    }
    private(set) var shown: Shown?
    private let ringLayer = CALayer()
    private var count: UILabel?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isUserInteractionEnabled = false
        ringLayer.isHidden = true
        layer.addSublayer(ringLayer)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ s: Shown, size: CGSize, again: Bool) {
        guard again || s != shown || size != bounds.size else { return }
        shown = s
        bounds.size = size
        alpha = s.fade ? 0.28 : 1
        let l: MindMapLook.Level = MindMapLook.level(s.level)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ringLayer.isHidden = s.ring == 0
        ringLayer.frame = bounds.insetBy(dx: -2.5, dy: -2.5)
        ringLayer.cornerRadius = l.corner + 2.5
        ringLayer.borderWidth = 2
        ringLayer.borderColor = Kit.ui.accent.resolvedColor(with: UITraitCollection(userInterfaceStyle: s.dark ? .dark : .light))
            .withAlphaComponent(s.ring == 2 ? 0.5 : 1).cgColor
        layer.shadowOpacity = s.level == 0 ? 0.12 : 0
        if s.level == 0 {
            layer.shadowRadius = 7
            layer.shadowOffset = CGSize(width: 0, height: 3)
            layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: l.corner).cgPath
        }
        CATransaction.commit()
        if s.hides > 0 {
            let c: UILabel = count ?? UILabel()
            if count == nil { count = c; c.textAlignment = .center; c.layer.masksToBounds = true; c.layer.cornerRadius = 9; addSubview(c) }
            c.font = UIFont.nx(11, .semibold)
            c.text = String(s.hides)
            c.textColor = MindMapLook.ink(s.color ?? "grey", level: 1, dark: s.dark)
            c.backgroundColor = MindMapLook.line(s.color, dark: s.dark)
            c.frame = CGRect(x: size.width + 4, y: (size.height - 18) / 2, width: max(18, c.intrinsicContentSize.width + 8), height: 18)
        } else {
            count?.removeFromSuperview()
            count = nil
        }
        setNeedsDisplay()
    }

    func sharpen(_ scale: CGFloat) {
        guard contentScaleFactor != scale else { return }
        contentScaleFactor = scale
        count?.contentScaleFactor = scale
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let s = shown else { return }
        let l: MindMapLook.Level = MindMapLook.level(s.level)
        if let back = MindMapLook.back(s.color, level: s.level, card: s.card, dark: s.dark) {
            back.setFill()
            UIBezierPath(roundedRect: bounds, cornerRadius: l.corner).fill()
        }
        if s.card {
            MindMapLook.line(s.color, dark: s.dark).setStroke()
            UIBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerRadius: l.corner).stroke()
        }
        if s.typing { return } // (its words are in the box over it)
        let ink: UIColor = s.card ? CardLook.ink(s.dark) : MindMapLook.ink(s.color, level: s.level, dark: s.dark)
        let extra: CGFloat = max(0, l.line - l.font.lineHeight)
        let box = CGRect(x: l.side, y: l.top + extra / 2, width: bounds.width - 2 * l.side + 1, height: bounds.height - l.top)
        MindMapLook.words(s.text, level: s.level, ink: ink).draw(with: box, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
    }
}

/// One mind map on the board. It sits on its root's top left corner and draws outwards from there, so a map that is moved is only
/// placed; what changed in it glides to its new place. The board handles touches (BoardController+MindMap.swift).
final class MindMapView: UIView {
    struct Shown: Equatable {
        var root: MapNode
        var way: MindMap.Way
        var dark: Bool
        var picked: String?
        var landing: String?
        /// the node typed in, and its words so far
        var typing: String?
        var typed = ""
        var titles: [String: String] = [:]
        /// the branch in the hand
        var held: Set<String> = []
    }
    private(set) var shown: Shown?
    private(set) var laid = MindMap.Laid.empty
    private var nodes: [String: MindMapNodeView] = [:]
    private var lines: [String: CAShapeLayer] = [:]
    private var scale: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    static func name(_ n: MapNode, _ titles: [String: String]) -> String {
        guard let c = n.card else { return n.text }
        return titles[c] ?? (n.text.isEmpty ? "A card" : n.text)
    }
    /// How big nodes are, as this map shows them now.
    static func size(_ s: Shown) -> MindMap.Size {
        return { n, level in
            let ink: UIColor = MindMapLook.ink(level == 0 ? n.color : "grey", level: level, dark: s.dark)
            if n.id == s.typing {
                let words: String = s.typed.isEmpty ? MindMapView.hint(level) : s.typed
                return MindMapLook.size(words, level: level, ink: ink, raw: true)
            }
            return MindMapLook.size(MindMapView.name(n, s.titles), level: level, ink: ink)
        }
    }
    static func hint(_ level: Int) -> String { level == 0 ? "Main idea" : "Type an idea" }

    /// True when something changed.
    @discardableResult
    func show(_ s: Shown, again: Bool = false) -> Bool {
        guard again || s != shown else { return false }
        let was: Shown? = shown
        shown = s
        let moved: Bool = again || was?.root != s.root || was?.way != s.way || was?.typing != s.typing || was?.typed != s.typed || was?.titles != s.titles
        if moved { laid = MindMap.layout(s.root, s.way, size: MindMapView.size(s)) }
        let glide: Bool = moved && was != nil && window != nil && !UIAccessibility.isReduceMotionEnabled
        drawLines(s, glide: glide)
        var seen = Set<String>()
        var going: [(MindMapNodeView, CGPoint)] = []
        for p in laid.spots where seen.insert(p.id).inserted {
            let isNew: Bool = nodes[p.id] == nil
            let v: MindMapNodeView = nodes[p.id] ?? MindMapNodeView(frame: .zero)
            let look = MindMapNodeView.Shown(text: MindMapView.name(p.node, s.titles), level: min(2, p.level), color: p.color, card: p.node.card != nil,
                                             hides: p.hides, dark: s.dark, ring: s.picked == p.id ? 1 : s.landing == p.id ? 2 : 0,
                                             typing: s.typing == p.id, fade: s.held.contains(p.id))
            v.show(look, size: CGSize(width: p.w, height: p.h), again: again)
            let to = CGPoint(x: p.midX, y: p.midY)
            if isNew {
                nodes[p.id] = v
                v.sharpen(max(1, scale))
                v.center = to
                addSubview(v)
                if glide { v.alpha = 0; UIView.animate(withDuration: 0.15) { v.alpha = look.fade ? 0.28 : 1 } }
            } else if v.center != to { going.append((v, to)) }
        }
        for (id, v) in nodes where !seen.contains(id) { v.removeFromSuperview(); nodes[id] = nil }
        guard !going.isEmpty else { return true }
        if glide {
            UIView.animate(withDuration: 0.15, delay: 0, options: [.beginFromCurrentState, .curveEaseOut, .allowUserInteraction]) {
                for (v, to) in going { v.center = to }
            }
        } else {
            for (v, to) in going { v.center = to }
        }
        return true
    }
    /// Drawn now (a picture is taken of it next).
    func settle() { for v in nodes.values { v.layer.displayIfNeeded() } }

    private func drawLines(_ s: Shown, glide: Bool) {
        var seen = Set<String>()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in laid.lines where seen.insert(l.to).inserted {
            let path: CGPath = MindMapView.path(l)
            let c: CAShapeLayer = lines[l.to] ?? CAShapeLayer()
            if lines[l.to] == nil {
                lines[l.to] = c
                c.fillColor = UIColor.clear.cgColor
                c.lineCap = .round
                layer.insertSublayer(c, at: 0)
            } else if glide, let old = c.presentation()?.path ?? c.path {
                let a = CABasicAnimation(keyPath: "path")
                a.fromValue = old
                a.toValue = path
                a.duration = 0.15
                a.timingFunction = CAMediaTimingFunction(name: .easeOut)
                c.add(a, forKey: "glide")
            }
            c.path = path
            c.lineWidth = CGFloat(l.width)
            c.strokeColor = MindMapLook.line(l.color, dark: s.dark).cgColor
            c.opacity = s.held.contains(l.to) ? 0.28 : 1
        }
        for (id, c) in lines where !seen.contains(id) { c.removeFromSuperlayer(); lines[id] = nil }
        CATransaction.commit()
    }

    nonisolated static func path(_ l: MindMap.Line) -> CGPath {
        let p = CGMutablePath()
        for s in l.strokes {
            switch s {
            case .move(let x, let y): p.move(to: CGPoint(x: x, y: y))
            case .line(let x, let y): p.addLine(to: CGPoint(x: x, y: y))
            case .curve(let a, let b, let c, let d, let x, let y):
                p.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: a, y: b), control2: CGPoint(x: c, y: d))
            }
        }
        return p
    }

    func setRenderScale(_ zoom: CGFloat) {
        let screen: CGFloat = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2
        let k: CGFloat = min(4, max(1, zoom)) * screen
        guard k != scale else { return }
        scale = k
        for v in nodes.values { v.sharpen(k) }
        for l in lines.values { l.contentsScale = k }
    }

    /// The branch as it follows the finger.
    func ghost(_ ids: Set<String>, from: String) -> UIView {
        let g = UIView(frame: frame)
        g.alpha = 0.9
        for l in laid.lines where ids.contains(l.to) && l.to != from {
            let c = CAShapeLayer()
            c.path = MindMapView.path(l)
            c.fillColor = UIColor.clear.cgColor
            c.lineWidth = CGFloat(l.width)
            c.strokeColor = MindMapLook.line(l.color, dark: shown?.dark == true).cgColor
            g.layer.addSublayer(c)
        }
        for p in laid.spots where ids.contains(p.id) {
            guard var look = nodes[p.id]?.shown else { continue }
            look.fade = false
            let v = MindMapNodeView(frame: .zero)
            v.show(look, size: CGSize(width: p.w, height: p.h), again: true)
            v.sharpen(max(1, scale))
            v.center = CGPoint(x: p.midX, y: p.midY)
            g.addSubview(v)
        }
        return g
    }
}

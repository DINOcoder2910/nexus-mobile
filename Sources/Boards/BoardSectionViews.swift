import UIKit
import NexusCore

/// How a section looks (the laptop's board/things.css): its palette colour thin over the paper, a line round it, a tab with its title.
/// The colours are the board's look's, not the window's.
@MainActor
enum SectionLook {
    static let tabHeight: CGFloat = 25
    static let font = UIFont.nx(13, .semibold)
    static let countFont = UIFont.nx(12, .medium)

    static func hue(_ c: CardColor?) -> UIColor {
        let hex: String
        switch c {
        case .yellow: hex = "#E2B007"
        case .green: hex = "#3FA45B"
        case .blue: hex = "#3D7BE0"
        case .pink: hex = "#DE5C9D"
        case .orange: hex = "#E8833A"
        case .purple: hex = "#8A63D2"
        case .red: hex = "#D9483B"
        case .grey: hex = "#77776F"
        case nil: hex = "#8A8A82"
        }
        return BlockLook.rgb(hex)
    }

    private static func mix(_ a: UIColor, _ part: CGFloat, _ hex: String) -> UIColor {
        let b: UIColor = BlockLook.rgb(hex)
        var x: (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) = (0, 0, 0, 0), y: (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) = (0, 0, 0, 0)
        a.getRed(&x.r, green: &x.g, blue: &x.b, alpha: &x.a)
        b.getRed(&y.r, green: &y.g, blue: &y.b, alpha: &y.a)
        let q: CGFloat = 1 - part
        return UIColor(red: x.r * part + y.r * q, green: x.g * part + y.g * q, blue: x.b * part + y.b * q, alpha: 1)
    }

    static func fill(_ c: CardColor?, dark: Bool, lit: Bool) -> UIColor { hue(c).withAlphaComponent(lit ? 0.22 : dark ? 0.14 : 0.09) }
    static func solid(_ c: CardColor?, dark: Bool) -> UIColor { dark ? mix(hue(c), 0.28, "#1C1C1E") : mix(hue(c), 0.17, "#FFFFFF") }
    static func line(_ c: CardColor?, dark: Bool) -> UIColor { dark ? mix(hue(c), 0.55, "#1C1C1E") : mix(hue(c), 0.48, "#FFFFFF") }
    static func ink(_ c: CardColor?, dark: Bool) -> UIColor { dark ? mix(hue(c), 0.42, "#FFFFFF") : mix(hue(c), 0.58, "#000000") }

    /// A colour's dot, for the bar and its menu.
    static func dot(_ c: CardColor?, size: CGFloat = 20) -> UIImage {
        let r = CGRect(x: 1.5, y: 1.5, width: size - 3, height: size - 3)
        return UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { _ in
            let p = UIBezierPath(ovalIn: r)
            if let c {
                hue(c).setFill()
                p.fill()
            } else {
                UIColor(white: 0.55, alpha: 1).setStroke()
                p.lineWidth = 1.5
                p.stroke()
            }
        }.withRenderingMode(.alwaysOriginal)
    }
}

/// What a section shows; nothing is drawn again while this stays the same (a drag calls for every section on every frame).
struct SectionShown: Equatable {
    var title: String
    var color: CardColor?
    var fold: Bool
    var count: String
    var dark: Bool
    var picked: Bool
    var lit: Bool
}

/// The tinted box under everything on the board (board units).
final class SectionBoxView: UIView {
    private let shape = CAShapeLayer()
    private var shown: SectionShown?
    private var size = CGSize.zero
    private var k: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.addSublayer(shape)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// `k`: board units a screen point is worth, so the line keeps its width zoomed out.
    func update(_ s: SectionShown, k: CGFloat) {
        guard s != shown || k != self.k || bounds.size != size else { return }
        shown = s
        self.k = k
        size = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.frame = bounds
        let r: CGFloat = min(10 * min(k, 2), size.width / 2, size.height / 2)
        shape.path = UIBezierPath(roundedRect: bounds, byRoundingCorners: [.topRight, .bottomLeft, .bottomRight], cornerRadii: CGSize(width: r, height: r)).cgPath
        shape.fillColor = s.fold && !s.lit ? UIColor.clear.cgColor : SectionLook.fill(s.color, dark: s.dark, lit: s.lit).cgColor
        let edge: UIColor = s.lit ? SectionLook.hue(s.color) : s.picked && !s.fold ? Kit.ui.accent.resolvedColor(with: traitCollection) : SectionLook.line(s.color, dark: s.dark)
        shape.strokeColor = edge.cgColor
        shape.lineWidth = (s.lit || (s.picked && !s.fold) ? 2 : 1) * k
        shape.lineDashPattern = s.fold ? [NSNumber(value: Double(5 * k)), NSNumber(value: Double(4 * k))] : nil
        shape.opacity = s.fold && !s.lit ? 0.55 : 1
        CATransaction.commit()
    }
}

/// A section's title, standing on its box's top left corner: an arrow that folds it, the words, and how much a folded one holds. It
/// keeps its size on the screen zoomed out.
final class SectionTabView: UIView {
    private let arrow = UIImageView(image: UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold)))
    private let name = UILabel(), count = UILabel()
    private(set) var shown: SectionShown?
    /// how wide its words are, whatever shows of them
    private var natural: CGFloat = 0
    /// being typed over
    var naming = false { didSet { alpha = naming ? 0 : 1 } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.anchorPoint = CGPoint(x: 0, y: 1)
        layer.cornerRadius = 8
        layer.cornerCurve = .continuous
        arrow.contentMode = .center
        name.font = SectionLook.font
        name.lineBreakMode = .byTruncatingTail
        count.font = SectionLook.countFont
        for v in [arrow, name, count] { addSubview(v) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    static func words(_ title: String) -> String { title.isEmpty ? "Section" : title }

    func update(_ s: SectionShown) {
        guard s != shown else { return }
        shown = s
        let ink: UIColor = SectionLook.ink(s.color, dark: s.dark)
        backgroundColor = SectionLook.solid(s.color, dark: s.dark)
        // (open, it stands on its box: only the corner on the box is square)
        layer.maskedCorners = s.fold ? [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            : [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        layer.borderWidth = s.picked || s.lit ? 1.5 : 0
        layer.borderColor = (s.lit ? SectionLook.hue(s.color) : Kit.ui.accent.resolvedColor(with: traitCollection)).cgColor
        arrow.tintColor = ink.withAlphaComponent(0.75)
        arrow.transform = s.fold ? CGAffineTransform(rotationAngle: -.pi / 2) : .identity
        name.text = SectionTabView.words(s.title)
        name.textColor = s.title.isEmpty ? ink.withAlphaComponent(0.75) : ink
        count.text = s.count
        count.textColor = ink.withAlphaComponent(0.8)
        let n: CGFloat = s.count.isEmpty ? 0 : ceil(count.intrinsicContentSize.width) + 6
        natural = 5 + 18 + 5 + ceil(name.intrinsicContentSize.width) + n + 10
        setNeedsLayout()
    }

    /// At its corner; `width`: its section's on the screen, in points.
    func place(at p: CGPoint, width: CGFloat, k: CGFloat) {
        let most: CGFloat = max(shown?.fold == true ? 180 : 64, width)
        let b = CGRect(x: 0, y: 0, width: min(natural, most), height: SectionLook.tabHeight)
        if bounds != b { bounds = b; setNeedsLayout() }
        let t = CGAffineTransform(scaleX: k, y: k)
        if transform != t { transform = t }
        if center != p { center = p }
    }

    /// Words stay sharp zoomed in.
    func setRenderScale(_ s: CGFloat) {
        for v in [name, count, arrow] where v.contentScaleFactor != s { v.contentScaleFactor = s; v.setNeedsDisplay() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h: CGFloat = bounds.height
        arrow.bounds = CGRect(x: 0, y: 0, width: 18, height: 18)
        arrow.center = CGPoint(x: 14, y: h / 2)
        let n: CGFloat = count.text?.isEmpty == false ? ceil(count.intrinsicContentSize.width) : 0
        count.frame = CGRect(x: bounds.width - 10 - n, y: 0, width: n, height: h)
        name.frame = CGRect(x: 28, y: 0, width: max(0, bounds.width - 28 - 10 - (n > 0 ? n + 6 : 0)), height: h)
    }
}

/// The next drag over the board draws a section's box; a tap makes one of the usual size there. In the board's view, under its bar.
final class SectionDrawer: UIView {
    /// the box (this view's points), or a tap's place; nil: called off
    var onDone: ((CGRect?) -> Void)?
    private let shape = CAShapeLayer()
    private var start: CGPoint?

    init(frame: CGRect, color: CardColor?, dark: Bool) {
        super.init(frame: frame)
        backgroundColor = UIColor.black.withAlphaComponent(dark ? 0.16 : 0.05)
        shape.fillColor = SectionLook.fill(color, dark: dark, lit: true).cgColor
        shape.strokeColor = SectionLook.hue(color).cgColor
        shape.lineWidth = 2
        layer.addSublayer(shape)
        accessibilityIdentifier = "section-box"
        isAccessibilityElement = true
        accessibilityLabel = "Drag out a section"
        accessibilityHint = "Double tap to put one in the middle"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func rect(to p: CGPoint) -> CGRect {
        guard let s = start else { return .zero }
        return CGRect(x: min(s.x, p.x), y: min(s.y, p.y), width: abs(p.x - s.x), height: abs(p.y - s.y))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if start == nil { start = touches.first?.location(in: self) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let p = touches.first?.location(in: self) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.path = UIBezierPath(roundedRect: rect(to: p), cornerRadius: 8).cgPath
        CATransaction.commit()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let p = touches.first?.location(in: self), let s = start else { onDone?(nil); return }
        let r: CGRect = rect(to: p)
        onDone?(r.width > 12 && r.height > 12 ? r : CGRect(origin: s, size: .zero))
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { onDone?(nil) }

    override func accessibilityActivate() -> Bool {
        onDone?(CGRect(x: bounds.midX, y: bounds.midY, width: 0, height: 0))
        return true
    }
}

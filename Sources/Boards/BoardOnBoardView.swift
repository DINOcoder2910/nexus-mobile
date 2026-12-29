import UIKit
import NexusCore

/// A board on a board: that board's name over a small picture of what is on it (BoardLookPicture.swift), in one of the palette's
/// colours. The board places it and handles touches; a frame of a drag only moves it.
final class BoardOnBoardView: UIView {
    struct Shown: Equatable {
        var name: String
        var color: CardColor?
        var dark: Bool
        var size: CGSize
        var readOnly: Bool
    }
    enum State: Equatable { case waiting, ready, bare, gone }

    static let head: CGFloat = 38
    private(set) var shown: Shown?
    private(set) var state = State.waiting
    /// the picture shown now (BoardLooks' key), and the ask that is out
    var pictureKey: String?
    var asked: (key: String, n: Int)?
    private let icon = UIImageView(image: UIImage(systemName: "rectangle.on.rectangle"))
    private let name = UILabel()
    private let picture = UIImageView()
    private let words = UILabel()
    private let find = UILabel()
    private let edge = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.1
        layer.shadowRadius = 3
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.addSublayer(edge)
        icon.contentMode = .scaleAspectFit
        name.font = UIFont.nx(15, .semibold)
        name.lineBreakMode = .byTruncatingTail
        picture.layer.cornerRadius = 7
        picture.clipsToBounds = true
        picture.contentMode = .scaleAspectFill
        words.numberOfLines = 0
        words.font = UIFont.nx(13.5, .regular)
        find.text = "Find it"
        find.font = UIFont.nx(14, .semibold)
        find.textAlignment = .center
        find.layer.cornerRadius = 8
        find.clipsToBounds = true
        for v in [icon, name, picture, words, find] { addSubview(v) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// "Find it" on a board that isn't there, in the card's own coordinates.
    var findBox: CGRect? { state == .gone && !find.isHidden ? find.frame : nil }
    /// Where its picture goes.
    var pictureSize: CGSize {
        guard let s = shown?.size else { return .zero }
        return CGSize(width: max(20, s.width - 12), height: max(20, s.height - Self.head - 6))
    }

    func show(_ s: Shown, at p: CGPoint) {
        if s == shown { if frame.origin != p { frame.origin = p }; return }
        shown = s
        frame = CGRect(origin: p, size: s.size)
        dress()
    }

    func take(_ st: State, _ image: UIImage?) {
        let first: Bool = state == .waiting && st == .ready
        state = st
        picture.image = image
        dress()
        if first, !UIAccessibility.isReduceMotionEnabled {
            picture.alpha = 0
            UIView.animate(withDuration: 0.14) { self.picture.alpha = 1 }
        }
    }

    private func dress() {
        guard let s = shown else { return }
        let gone: Bool = state == .gone
        let ink: UIColor = SectionLook.ink(s.color, dark: s.dark)
        let plainBack: UIColor = BlockLook.rgb(s.dark ? "#2A2A2D" : "#F4F3EF"), plainLine: UIColor = BlockLook.rgb(s.dark ? "#434347" : "#DDDBD3")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let r = CGRect(origin: .zero, size: s.size)
        edge.frame = r
        edge.path = UIBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 12).cgPath
        edge.fillColor = (s.color == nil ? plainBack : SectionLook.solid(s.color, dark: s.dark)).cgColor
        edge.strokeColor = (s.color == nil ? plainLine : SectionLook.line(s.color, dark: s.dark)).cgColor
        edge.lineWidth = 1
        edge.lineDashPattern = gone ? [5, 4] : nil
        layer.shadowPath = edge.path
        CATransaction.commit()
        icon.tintColor = ink.withAlphaComponent(0.75)
        icon.frame = CGRect(x: 12, y: 11, width: 17, height: 16)
        name.text = s.name
        name.textColor = ink
        name.frame = CGRect(x: 36, y: 0, width: max(0, s.size.width - 48), height: Self.head)
        picture.frame = CGRect(origin: CGPoint(x: 6, y: Self.head), size: pictureSize)
        picture.isHidden = gone
        picture.backgroundColor = s.dark ? BlockLook.rgb("#1C1C1E") : .white
        words.isHidden = !gone && state != .bare
        words.text = gone ? BoardOnBoard.goneWords(s.name) : "Nothing on it yet"
        words.textAlignment = gone ? .natural : .center
        words.textColor = gone ? ink : BlockLook.rgb("#8A8A82")
        find.isHidden = !gone || s.readOnly
        find.textColor = ink
        find.backgroundColor = ink.withAlphaComponent(0.12)
        let w: CGFloat = max(20, s.size.width - 32)
        if gone {
            let h: CGFloat = min(words.sizeThatFits(CGSize(width: w, height: 400)).height, max(18, s.size.height - Self.head - 60))
            words.frame = CGRect(x: 16, y: Self.head, width: w, height: h)
            find.frame = CGRect(x: 16, y: words.frame.maxY + 10, width: 88, height: 36)
        } else {
            words.frame = picture.frame
        }
    }

    func setRenderScale(_ zoom: CGFloat) {
        let k: CGFloat = max(1, min(4, zoom)) * max(1, traitCollection.displayScale)
        for v in [name, words, find] where abs(v.contentScaleFactor - k) > 0.01 { v.contentScaleFactor = k; v.setNeedsDisplay() }
    }

    /// For a picture of this board: light, with its last thumb when its own picture isn't there yet.
    func forPicture(thumb: @autoclosure () -> UIImage?) {
        guard var s = shown else { return }
        let was: Bool = s.dark
        s.dark = false
        shown = s
        if was || picture.image == nil, state != .gone, let t = thumb() { picture.image = t; state = .ready }
        dress()
    }
}

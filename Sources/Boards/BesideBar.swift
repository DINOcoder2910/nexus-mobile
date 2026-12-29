import UIKit

/// The small bar beside what is picked on a board: a row of round icons for what can be done with it. For anything on the board
/// (a section now; arrows and boards on a board next): say what is in it, then keep it beside the thing as the board moves.
final class BesideBar: UIView {
    struct Item {
        var id: String
        /// VoiceOver's words, and a long press's
        var title: String
        var image: UIImage?
        var red = false
        /// a menu in place of a press
        var menu: UIMenu?
        var run: () -> Void = {}

        static func symbol(_ name: String) -> UIImage? {
            UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .medium))
        }
    }

    static let side: CGFloat = 44
    private let back = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
    private let row = UIStackView()
    /// what it was made for: the same again only moves it
    private var key: AnyHashable?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.16
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 3)
        back.layer.cornerRadius = 14
        back.layer.cornerCurve = .continuous
        back.clipsToBounds = true
        addSubview(back)
        row.axis = .horizontal
        back.contentView.addSubview(row)
        addInteraction(UILargeContentViewerInteraction())
        accessibilityIdentifier = "beside-bar"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func fill(_ key: AnyHashable, _ items: () -> [Item]) {
        guard key != self.key else { return }
        self.key = key
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for it in items() {
            let b = UIButton(type: .system)
            b.setImage(it.image, for: .normal)
            b.tintColor = it.red ? .systemRed : .label
            b.accessibilityLabel = it.title
            b.accessibilityIdentifier = it.id
            b.showsLargeContentViewer = true
            b.largeContentTitle = it.title
            b.largeContentImage = it.image
            b.isPointerInteractionEnabled = true
            if let menu = it.menu {
                b.menu = menu
                b.showsMenuAsPrimaryAction = true
            } else {
                let run = it.run
                b.addAction(UIAction { _ in run() }, for: .touchUpInside)
            }
            b.widthAnchor.constraint(equalToConstant: BesideBar.side).isActive = true
            b.heightAnchor.constraint(equalToConstant: BesideBar.side).isActive = true
            row.addArrangedSubview(b)
        }
        bounds.size = CGSize(width: CGFloat(row.arrangedSubviews.count) * BesideBar.side + 8, height: BesideBar.side)
        back.frame = bounds
        row.frame = bounds.insetBy(dx: 4, dy: 0)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 14).cgPath
    }

    /// Above `thing` when there is room, else under it, else along the foot of what shows (`room`); away when the thing is out of view.
    func place(beside thing: CGRect, in room: CGRect) {
        guard key != nil, thing.intersects(room), room.width >= bounds.width else { isHidden = true; return }
        isHidden = false
        let gap: CGFloat = 12, w: CGFloat = bounds.width, h: CGFloat = bounds.height
        var y: CGFloat = thing.minY - gap - h
        if y < room.minY + 6 { y = thing.maxY + gap }
        if y + h > room.maxY - 6 { y = room.maxY - 6 - h }
        let shown: CGRect = thing.intersection(room)
        let x: CGFloat = min(room.maxX - w - 8, max(room.minX + 8, shown.minX))
        center = CGPoint(x: x + w / 2, y: y + h / 2)
    }

    func hide() {
        isHidden = true
        key = nil
    }
}

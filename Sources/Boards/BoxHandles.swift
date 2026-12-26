import UIKit
import NexusCore

/// The handles round a box on the board: its corners, and its sides where there is room. It only draws them and says which one a
/// finger is on; the board's own drag does the rest (BoardController+Edit.swift panned), so the Pencil draws straight over them.
/// For anything with a box: a section now, a board on a board next.
final class BoxHandles: UIView {
    /// half of what a finger needs
    static let reach: CGFloat = 22
    private var knobs: [BoardSections.Edge: UIView] = [:]
    /// where no handle takes a finger (a section's title), in this view's superview
    private var keepOff = CGRect.null
    private var places: [BoardSections.Edge: CGPoint] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
        for e in BoardSections.Edge.allCases {
            let v = UIView()
            let corner: Bool = e.rawValue.count == 2
            v.bounds = CGRect(x: 0, y: 0, width: corner ? 13 : e == .n || e == .s ? 22 : 7, height: corner ? 13 : e == .n || e == .s ? 7 : 22)
            v.layer.cornerRadius = corner ? 6.5 : 3.5
            v.layer.borderWidth = 1.5
            v.backgroundColor = .white
            addSubview(v)
            knobs[e] = v
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Round `r` (the superview's points); nil: none.
    func show(_ r: CGRect?, keepOff: CGRect = .null) {
        guard let r, r.width.isFinite, r.height.isFinite else {
            isHidden = true
            places = [:]
            return
        }
        isHidden = false
        self.keepOff = keepOff
        frame = .zero
        places = [.nw: CGPoint(x: r.minX, y: r.minY), .ne: CGPoint(x: r.maxX, y: r.minY), .sw: CGPoint(x: r.minX, y: r.maxY), .se: CGPoint(x: r.maxX, y: r.maxY)]
        // (a side's handle only where a finger can tell it from the corners')
        let room: CGFloat = BoxHandles.reach * 5
        if r.width >= room { places[.n] = CGPoint(x: r.midX, y: r.minY); places[.s] = CGPoint(x: r.midX, y: r.maxY) }
        if r.height >= room { places[.w] = CGPoint(x: r.minX, y: r.midY); places[.e] = CGPoint(x: r.maxX, y: r.midY) }
        let edge: CGColor = Kit.ui.accent.resolvedColor(with: traitCollection).cgColor
        for (e, v) in knobs {
            v.isHidden = places[e] == nil
            if let p = places[e] { v.center = p }
            v.layer.borderColor = edge
        }
    }

    /// The handle under a finger (the superview's points).
    func edge(at p: CGPoint) -> BoardSections.Edge? {
        guard !isHidden, !keepOff.contains(p) else { return nil }
        func far(_ q: CGPoint) -> CGFloat { max(abs(q.x - p.x), abs(q.y - p.y)) }
        return places.filter { far($0.value) <= BoxHandles.reach }.min { far($0.value) < far($1.value) }?.key
    }
}

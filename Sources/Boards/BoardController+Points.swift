import PencilKit
import UIKit
import NexusCore

/// A dot on one of a lassoed shape's points (a line's end, a box's corner, an oval's side).
final class PointGrip: UIView {
    let index: Int

    init(index: Int) {
        self.index = index
        super.init(frame: CGRect(x: 0, y: 0, width: 36, height: 36))
        let dot = UIView(frame: CGRect(x: 11, y: 11, width: 14, height: 14))
        dot.backgroundColor = Kit.ui.accent
        dot.layer.cornerRadius = 7
        dot.layer.borderColor = UIColor.white.cgColor
        dot.layer.borderWidth = 2
        dot.layer.shadowColor = UIColor.black.cgColor
        dot.layer.shadowOpacity = 0.25
        dot.layer.shadowRadius = 2
        dot.layer.shadowOffset = CGSize(width: 0, height: 1)
        dot.isUserInteractionEnabled = false
        addSubview(dot)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityIdentifier = "lasso-point"
        accessibilityLabel = "Drag this point"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

/// A shape's point being dragged: the shape as it was, as it is now, and its outline drawn over the board meanwhile.
struct PointDrag {
    var stroke: Int
    var before: PKDrawing
    var handles: ShapeHandles
    var now: ShapeHandles
    var preview: CAShapeLayer
}

/// A line, an arrow, a box or an oval lassoed on its own (Shapes, or a stroke held to snap) can be dragged by its points, as on the
/// laptop (Dec 13 ask; the rules are NexusCore ShapeHandles, the same as nexus desktop/src/board/shapes.ts). Hand ink has none.
extension BoardController {
    /// the one lassoed stroke, when it is such a shape, and its handles
    func pickedShape() -> (index: Int, handles: ShapeHandles)? {
        guard !readOnly, let p = currentLassoPick(), p.indices.count == 1 else { return nil }
        let strokes = canvas.drawing.strokes, i = p.indices[0]
        guard strokes.indices.contains(i), strokes[i].mask == nil else { return nil }
        let k = strokes[i]
        let pts = k.path.map { p -> SIMD2<Double> in
            let q = p.location.applying(k.transform)
            return SIMD2<Double>(Double(q.x), Double(q.y))
        }
        guard let h = ShapeHandles.of(pts) else { return nil }
        return (i, h)
    }

    /// The dots go on a lassoed shape's points, and away otherwise (called with the turn and size grips).
    func placePointGrips() {
        guard isViewLoaded, pointDrag == nil else { return }
        let at = gripDrag == nil ? (pickedShape()?.handles.points ?? []) : []
        while pointGrips.count > at.count { pointGrips.removeLast().removeFromSuperview() }
        while pointGrips.count < at.count {
            let g = PointGrip(index: pointGrips.count)
            let pan = UIPanGestureRecognizer(target: self, action: #selector(pointDragged(_:)))
            pan.maximumNumberOfTouches = 1
            g.addGestureRecognizer(pan)
            view.addSubview(g)
            pointGrips.append(g)
        }
        let z = canvas.zoomScale
        for (i, p) in at.enumerated() {
            let g = pointGrips[i]
            g.center = canvas.convert(CGPoint(x: CGFloat(p.x) * z, y: CGFloat(p.y) * z), to: view)
            g.isHidden = false
            view.bringSubviewToFront(g)
        }
    }

    @objc func pointDragged(_ g: UIPanGestureRecognizer) {
        guard let grip = g.view as? PointGrip else { return }
        switch g.state {
        case .began: beginPointDrag(grip)
        case .changed:
            guard var d = pointDrag else { return }
            d.now = d.handles.moved(grip.index, to: drawingPoint(g))
            d.preview.path = outlinePath(d.now.outline)
            grip.center = g.location(in: view)
            pointDrag = d
        case .ended: endPointDrag(keep: true)
        default: endPointDrag(keep: false)
        }
    }

    func outlinePath(_ pts: [SIMD2<Double>]) -> CGPath {
        let path = CGMutablePath()
        guard let first = pts.first else { return path }
        path.move(to: CGPoint(x: first.x, y: first.y))
        for p in pts.dropFirst() { path.addLine(to: CGPoint(x: p.x, y: p.y)) }
        return path
    }

    func beginPointDrag(_ grip: PointGrip) {
        guard let picked = pickedShape() else { return }
        let i = picked.index, h = picked.handles
        let before = canvas.drawing
        var hidden = before.strokes
        let k = hidden[i]
        // kept in its place (the indices stay right) but drawn clear while its outline is dragged
        hidden[i] = PKStroke(ink: PKInk(k.ink.inkType, color: .clear), path: k.path, transform: k.transform, mask: k.mask)
        let layer = CAShapeLayer()
        layer.fillColor = nil
        layer.strokeColor = k.ink.color.resolvedColor(with: canvas.traitCollection).cgColor
        layer.lineWidth = k.path.first.map { $0.size.width } ?? 3
        layer.lineCap = .round
        layer.lineJoin = .round
        layer.path = outlinePath(h.outline)
        overWorld.layer.addSublayer(layer)
        hidePickBox()
        shifting = true
        canvas.drawing = PKDrawing(strokes: hidden)
        shifting = false
        for g in pointGrips where g !== grip { g.isHidden = true }
        turnGrip.isHidden = true
        sizeGrip.isHidden = true
        pointDrag = PointDrag(stroke: i, before: before, handles: h, now: h, preview: layer)
    }

    /// The finger lifted (keep): the shape is drawn again through its moved point, one step of Undo; or the drag was called off.
    func endPointDrag(keep: Bool) {
        guard let d = pointDrag else { return }
        pointDrag = nil
        d.preview.removeFromSuperlayer()
        guard keep, d.now != d.handles, d.before.strokes.indices.contains(d.stroke), !d.before.strokes[d.stroke].path.isEmpty else {
            shifting = true
            canvas.drawing = d.before
            shifting = false
            if lassoPick != nil { showPickBox() }
            placeLassoGrips()
            return
        }
        var strokes = d.before.strokes
        let k = strokes[d.stroke]
        let mid = k.path[k.path.count / 2]
        let pts = d.now.outline
        let last = k.path.last?.timeOffset ?? 0
        var laid: [PKStrokePoint] = []
        for (n, p) in pts.enumerated() {
            let t = pts.count > 1 ? last * Double(n) / Double(pts.count - 1) : 0
            laid.append(PKStrokePoint(location: CGPoint(x: p.x, y: p.y), timeOffset: t, size: mid.size, opacity: mid.opacity,
                                      force: mid.force, azimuth: mid.azimuth, altitude: mid.altitude))
        }
        strokes[d.stroke] = PKStroke(ink: k.ink, path: PKStrokePath(controlPoints: laid, creationDate: k.path.creationDate),
                                     transform: .identity, mask: nil)
        setDrawingQuietly(PKDrawing(strokes: strokes), undoTo: d.before, name: "Move a point")
        noteInk()
        strokeCount = canvas.drawing.strokes.count
        changed()
        updateContentSize()
        lassoPick = LassoPick(indices: [d.stroke], count: strokes.count, ours: true, boxes: [strokes[d.stroke].renderBounds])
        showPickBox()
        bar.refresh()
        undoToast.show("Moved a point of the shape", in: view) { [weak self] in
            self?.undo()
            self?.clearLassoPick()
            self?.bar.refresh()
        }
    }
}

import UIKit
import PencilKit
import NexusCore

/// Pencil tidying, the laptop's (nexus desktop/src/board/scratch.ts, markline.ts, the lasso's turn and size grips), rules in NexusCore
/// InkTidy:
/// - Scratch out: a quick back-and-forth with the pen or pencil over ink takes that ink away, the scribble with it. Undo brings it back.
///   Eraser row › Scratch out: on/off.
/// - Straight highlighter: a highlight that runs roughly straight is laid on the line between its ends as the Pencil lifts, level when
///   nearly level. Highlighter row › Highlights: Straight lines / As drawn.
/// - Turn and size: with ink lassoed, a knob above it turns it (snapping to 15° steps near them) and a grip at its corner makes it bigger
///   or smaller, one step of Undo. PencilKit's own lasso only moves ink.
enum BoardTidy {
    static var scratchOn: Bool {
        get { UserDefaults.standard.object(forKey: "nexus.board.scratch") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "nexus.board.scratch") }
    }
    static var straightOn: Bool {
        get { UserDefaults.standard.object(forKey: "nexus.board.straightMark") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "nexus.board.straightMark") }
    }

    /// XCUITest drags only in straight lines: with -NexusTestZigzag a pen stroke drawn straight down is read as a zigzag across
    /// where it was (InkTidyTests).
    static var zigzagRun: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestZigzag") }

    static func testZigzag(_ pts: [SIMD2<Double>]) -> [SIMD2<Double>] {
        guard let a = pts.first, let b = pts.last, abs(b.y - a.y) > 3 * abs(b.x - a.x) else { return pts }
        let h = abs(b.y - a.y), cx = (a.x + b.x) / 2, cy = (a.y + b.y) / 2
        let x0 = cx - h * 0.75, x1 = cx + h * 0.75
        var out: [SIMD2<Double>] = []
        for r in 0..<6 {
            for k in 0...8 {
                let f = Double(k) / 8
                let x: Double = r % 2 == 0 ? x0 + (x1 - x0) * f : x1 - (x1 - x0) * f
                let y: Double = cy - h / 4 + Double(r) * h / 12 + f * h / 12
                out.append(SIMD2<Double>(x, y))
            }
        }
        return out
    }
}

/// A round grip beside the lassoed ink: the turn knob above it or the size grip at its corner.
final class LassoGrip: UIView {
    enum Kind { case turn, size }
    let kind: Kind

    init(_ kind: Kind) {
        self.kind = kind
        super.init(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        let dot = UIImageView(image: UIImage(systemName: kind == .turn ? "arrow.clockwise" :"arrow.up.left.and.arrow.down.right",
                                             withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
        dot.tintColor = .white
        dot.contentMode = .center
        dot.backgroundColor = Kit.ui.accent
        dot.frame = CGRect(x: 10, y: 10, width: 24, height: 24)
        dot.layer.cornerRadius = 12
        dot.layer.borderColor = UIColor.white.cgColor
        dot.layer.borderWidth = 1.5
        dot.layer.shadowColor = UIColor.black.cgColor
        dot.layer.shadowOpacity = 0.25
        dot.layer.shadowRadius = 2
        dot.layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(dot)
        isHidden = true
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityIdentifier = kind == .turn ? "lasso-turn" : "lasso-size"
        accessibilityLabel = kind == .turn ? "Turn the picked ink" : "Make the picked ink bigger or smaller"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

/// A turn or a resize under way: the drawing before it, what is picked, and the picture of it that turns while the finger moves.
struct GripDrag {
    var kind: LassoGrip.Kind
    var before: PKDrawing
    var indices: [Int]
    var center: SIMD2<Double>
    var start: SIMD2<Double>
    var angle: Double
    var scale: Double
    var preview: UIImageView
}

extension BoardController {
    // MARK: scratch out and the straight highlighter

    /// The stroke that just landed (not snapped to a shape): a scratch-out takes the ink under it, a straight highlight is laid straight.
    func tidyLastStroke() {
        guard !readOnly, BoardTools.shared.tool != .shapes, let k = canvas.drawing.strokes.last else { return }
        let t = BoardTools.tool(of: k.ink.inkType)
        if t == .highlighter {
            if BoardTidy.straightOn { straightenLast(k) }
        } else if BoardTidy.scratchOn {
            scratchOutWith(k)
        }
    }

    /// The stroke's own points (drawing units), close enough together at this zoom.
    func densePoints(_ k: PKStroke) -> [SIMD2<Double>] {
        let gap = max(0.5, 2 / max(canvas.zoomScale, 0.1))
        var out: [SIMD2<Double>] = []
        for p in k.path.interpolatedPoints(by: .distance(gap)) {
            let q = p.location.applying(k.transform)
            out.append(SIMD2<Double>(Double(q.x), Double(q.y)))
        }
        return out
    }

    func scratchOutWith(_ k: PKStroke) {
        let z = Double(canvas.zoomScale)
        let written = BoardTidy.zigzagRun ? BoardTidy.testZigzag(densePoints(k)) : densePoints(k)
        guard let box = InkTidy.scratchBox(written, z: z) else { return }
        var strokes = canvas.drawing.strokes
        strokes.removeLast()
        // only strokes near the scribble are looked at closely (a big board has thousands)
        let near = CGRect(x: box.x0, y: box.y0, width: box.x1 - box.x0, height: box.y1 - box.y0).insetBy(dx: -40, dy: -40)
        var candidates: [Int] = []
        var points: [[SIMD2<Double>]] = []
        for (i, s) in strokes.enumerated() where near.intersects(s.renderBounds) {
            candidates.append(i)
            points.append(strokePoints(s))
        }
        let hit = InkTidy.scratched(box, points, z: z).map { candidates[$0] }
        guard !hit.isEmpty else { return } // a zigzag over nothing is a zigzag
        let before = PKDrawing(strokes: strokes)
        let gone = Set(hit)
        var kept: [PKStroke] = []
        for (i, s) in strokes.enumerated() where !gone.contains(i) { kept.append(s) }
        setDrawingQuietly(PKDrawing(strokes: kept), undoTo: before, name: "Scratch out")
        noteInk()
        strokeCount = canvas.drawing.strokes.count
        clearLassoPick()
        changed()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        undoToast.show(InkTidy.scratchText(count: hit.count), in: view) { [weak self] in self?.undo() }
    }

    func straightenLast(_ k: PKStroke) {
        let pts = k.path.map { p -> SIMD2<Double> in
            let q = p.location.applying(k.transform)
            return SIMD2<Double>(Double(q.x), Double(q.y))
        }
        guard let line = InkTidy.straightMark(pts, z: Double(canvas.zoomScale)), line.count == k.path.count else { return }
        var laid: [PKStrokePoint] = []
        for (i, p) in k.path.enumerated() {
            laid.append(PKStrokePoint(location: CGPoint(x: line[i].x, y: line[i].y), timeOffset: p.timeOffset, size: p.size,
                                      opacity: p.opacity, force: p.force, azimuth: p.azimuth, altitude: p.altitude))
        }
        var strokes = canvas.drawing.strokes
        let before = canvas.drawing
        strokes[strokes.count - 1] = PKStroke(ink: k.ink, path: PKStrokePath(controlPoints: laid, creationDate: k.path.creationDate),
                                              transform: .identity, mask: nil)
        setDrawingQuietly(PKDrawing(strokes: strokes), undoTo: before, name: "Straight highlight")
        noteInk()
        strokeCount = canvas.drawing.strokes.count
        changed()
    }

    // MARK: turn and size the lassoed ink

    /// The picked ink's box (drawing units).
    func pickedBox(_ indices: [Int], in strokes: [PKStroke]) -> CGRect {
        var box = CGRect.null
        for i in indices where strokes.indices.contains(i) { box = box.union(strokes[i].renderBounds) }
        return box
    }

    /// The grips go round what is lassoed (Select tool), and away when nothing is.
    func placeLassoGrips() {
        defer { placePointGrips() }
        guard isViewLoaded, gripDrag == nil, moverDrag == nil else { return }
        placeLassoMover() // the box that drags blocks and ink together (BoardController+Lasso.swift)
        // (ink only: blocks don't turn, as on the laptop)
        guard !readOnly, let p = currentLassoPick(), p.items.isEmpty, !p.indices.isEmpty else {
            turnGrip.isHidden = true
            sizeGrip.isHidden = true
            return
        }
        let box = scrollBox { pickedBox(p.indices, in: canvas.drawing.strokes) }
        guard !box.isNull, box.width.isFinite else {
            turnGrip.isHidden = true
            sizeGrip.isHidden = true
            return
        }
        let z = canvas.zoomScale
        let r = canvas.convert(CGRect(x: box.minX * z, y: box.minY * z, width: box.width * z, height: box.height * z), to: view)
            .insetBy(dx: -8, dy: -8)
        for g in [turnGrip, sizeGrip] where g.superview !== view {
            g.removeFromSuperview()
            view.addSubview(g)
            if g.gestureRecognizers?.isEmpty ?? true {
                let pan = UIPanGestureRecognizer(target: self, action: #selector(gripDragged(_:)))
                pan.maximumNumberOfTouches = 1
                g.addGestureRecognizer(pan)
            }
        }
        ensureLassoTap()
        turnGrip.center = CGPoint(x: r.midX, y: r.minY - 24)
        // (a shape with dots on its points: the size grip sits further out, clear of its corner dot)
        let out: CGFloat = p.indices.count == 1 && pickedShape() != nil ? 24 : 6
        sizeGrip.center = CGPoint(x: r.maxX + out, y: r.maxY + out)
        for g in [turnGrip, sizeGrip] {
            view.bringSubviewToFront(g)
            g.isHidden = false
        }
    }

    /// A tap away from what is lassoed lets it go (PencilKit drops its lasso then too), so the grips and the box go with it.
    func ensureLassoTap() {
        guard !(canvas.gestureRecognizers ?? []).contains(where: { $0.name == "lassoTap" }) else { return }
        let tap = UITapGestureRecognizer(target: self, action: #selector(lassoTapped(_:)))
        tap.name = "lassoTap"
        tap.allowedTouchTypes = BoardController.anyTouch
        tap.cancelsTouchesInView = false
        tap.delegate = self
        canvas.addGestureRecognizer(tap)
    }

    @objc func lassoTapped(_ g: UITapGestureRecognizer) {
        let at = drawingPoint(g)
        // PencilKit settles its own lasso after the tap: look a moment later
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, let p = self.lassoPick, self.gripDrag == nil, self.moverDrag == nil else { return }
            let reach = 12 / max(self.canvas.zoomScale, 0.1)
            let box = self.pickBox(p).insetBy(dx: -reach, dy: -reach)
            let away = box.isNull || !box.contains(CGPoint(x: at.x, y: at.y))
            if (!p.ours && !self.canvasHasSelection) || (p.ours && away) {
                self.clearLassoPick()
                self.bar.refresh()
            }
        }
    }

    /// Where a touch is, in drawing units.
    func drawingPoint(_ g: UIGestureRecognizer) -> SIMD2<Double> {
        let q = g.location(in: canvas), z = max(canvas.zoomScale, 0.01)
        return SIMD2<Double>(Double(q.x / z), Double(q.y / z))
    }

    @objc func gripDragged(_ g: UIPanGestureRecognizer) {
        guard let grip = g.view as? LassoGrip else { return }
        switch g.state {
        case .began: beginGrip(grip, g)
        case .changed:
            guard var d = gripDrag else { return }
            let now = drawingPoint(g)
            if d.kind == .turn { d.angle = InkTidy.gripAngle(from: d.start, to: now, about: d.center) } else { d.scale = InkTidy.gripScale(from: d.start, to: now, about: d.center) }
            d.preview.transform = CGAffineTransform(rotationAngle: CGFloat(d.angle)).scaledBy(x: CGFloat(d.scale), y: CGFloat(d.scale))
            grip.center = g.location(in: view)
            gripDrag = d
        case .ended: endGrip(keep: true)
        default: endGrip(keep: false)
        }
    }

    func beginGrip(_ grip: LassoGrip, _ g: UIGestureRecognizer) {
        guard !readOnly, let p = currentLassoPick(), !p.indices.isEmpty else { return }
        let before = canvas.drawing
        let box = pickedBox(p.indices, in: before.strokes)
        guard !box.isNull else { return }
        var picked: [PKStroke] = []
        var hidden = before.strokes
        for i in p.indices where hidden.indices.contains(i) {
            let k = hidden[i]
            picked.append(k)
            // kept in its place (the indices stay right) but drawn clear while its picture turns
            hidden[i] = PKStroke(ink: PKInk(k.ink.inkType, color: .clear), path: k.path, transform: k.transform, mask: k.mask)
        }
        let scale = (traitCollection.displayScale > 0 ? traitCollection.displayScale : 2) * canvas.zoomScale
        // drawn in the canvas's own look, so a dark board's ink pictures as it shows; at most 3x (a big pick at a deep zoom is huge)
        var picture = UIImage()
        canvas.traitCollection.performAsCurrent { picture = PKDrawing(strokes: picked).image(from: box, scale: min(scale, 3)) }
        let preview = UIImageView(image: picture)
        preview.frame = box
        overWorld.addSubview(preview)
        hidePickBox()
        shifting = true
        canvas.drawing = PKDrawing(strokes: hidden)
        shifting = false
        let c = SIMD2<Double>(Double(box.midX), Double(box.midY))
        focused.ink.isHidden = true // (its picture has them as they were)
        gripDrag = GripDrag(kind: grip.kind, before: before, indices: p.indices, center: c, start: drawingPoint(g), angle: 0, scale: 1, preview: preview)
        let other: LassoGrip = grip.kind == .turn ? sizeGrip : turnGrip
        other.isHidden = true
    }

    /// The finger lifted (keep) or the drag was called off: the turned ink goes in as one step of Undo, or the drawing goes back.
    func endGrip(keep: Bool) {
        guard let d = gripDrag else { return }
        gripDrag = nil
        d.preview.removeFromSuperview()
        let unchanged = abs(d.angle) < 0.001 && abs(d.scale - 1) < 0.001
        guard keep, !unchanged else {
            shifting = true
            canvas.drawing = d.before
            shifting = false
            if lassoPick != nil { showPickBox() }
            placeLassoGrips()
            return
        }
        var strokes = d.before.strokes
        let s = CGFloat(d.scale)
        for i in d.indices where strokes.indices.contains(i) {
            let k = strokes[i]
            if k.mask != nil {
                // part of it was rubbed out: its mask follows the stroke's own coordinates, so it turns by its transform
                let c = CGPoint(x: d.center.x, y: d.center.y)
                let t = CGAffineTransform(translationX: -c.x, y: -c.y).concatenating(CGAffineTransform(scaleX: s, y: s))
                    .concatenating(CGAffineTransform(rotationAngle: CGFloat(d.angle))).concatenating(CGAffineTransform(translationX: c.x, y: c.y))
                strokes[i] = PKStroke(ink: k.ink, path: k.path, transform: k.transform.concatenating(t), mask: k.mask)
                continue
            }
            var pts: [PKStrokePoint] = []
            for p in k.path {
                let q = p.location.applying(k.transform)
                let n = InkTidy.turn(SIMD2<Double>(Double(q.x), Double(q.y)), about: d.center, angle: d.angle, scale: d.scale)
                pts.append(PKStrokePoint(location: CGPoint(x: n.x, y: n.y), timeOffset: p.timeOffset,
                                         size: CGSize(width: p.size.width * s, height: p.size.height * s),
                                         opacity: p.opacity, force: p.force, azimuth: p.azimuth, altitude: p.altitude))
            }
            strokes[i] = PKStroke(ink: k.ink, path: PKStrokePath(controlPoints: pts, creationDate: k.path.creationDate), transform: .identity, mask: nil)
        }
        setDrawingQuietly(PKDrawing(strokes: strokes), undoTo: d.before, name: "Turn ink")
        noteInk()
        strokeCount = canvas.drawing.strokes.count
        changed()
        updateContentSize()
        var boxes: [CGRect] = []
        for i in d.indices { boxes.append(strokes.indices.contains(i) ? strokes[i].renderBounds : .null) }
        lassoPick = LassoPick(indices: d.indices, count: strokes.count, ours: true, boxes: boxes)
        showPickBox()
        bar.refresh()
        undoToast.show(InkTidy.turnText(count: d.indices.count, angle: d.angle, scale: d.scale), in: view) { [weak self] in
            self?.undo()
            self?.clearLassoPick()
            self?.bar.refresh()
        }
    }
}

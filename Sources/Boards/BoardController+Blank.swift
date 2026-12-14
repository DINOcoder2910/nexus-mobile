import UIKit
import NexusCore

/// Blank out, as on the laptop (nexus canvas.ts addBlank, Dec 13 ask): Insert › Blank out, then drag a box over part of a sheet;
/// it is whited out there (a white rectangle shape marked `blank`, so every Nexus draws it) to write over. Once the board has one,
/// Hide writing puts a clean cover over each blank, above the ink, to try it again; Show writing takes the covers away. Hidden or
/// shown is this iPad's choice per board, never written to the board.
extension BoardController {
    static let blankHideKey = "board.blankHide"

    var blankHidden: Bool { (UserDefaults.standard.dictionary(forKey: BoardController.blankHideKey) as? [String: Bool])?[path] == true }

    func setBlankHidden(_ on: Bool) {
        var m = (UserDefaults.standard.dictionary(forKey: BoardController.blankHideKey) as? [String: Bool]) ?? [:]
        m[path] = on ? true : nil
        UserDefaults.standard.set(m, forKey: BoardController.blankHideKey)
        placeBlankCovers()
        refreshExtraButtons()
    }

    /// Insert › Blank out: the next drag boxes what to white out.
    func blankOut() {
        guard !readOnly else { toast("This board is read-only"); return }
        view.window?.endEditing(true)
        view.subviews.first { $0 is QuestionBoxView }?.removeFromSuperview()
        let box = QuestionBoxView(frame: view.bounds)
        box.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        box.accessibilityIdentifier = "blank-box"
        box.onDone = { [weak self, weak box] r in
            box?.removeFromSuperview()
            guard let self, let r else { return }
            let a = self.view.convert(r.origin, to: self.canvas), b = self.view.convert(CGPoint(x: r.maxX, y: r.maxY), to: self.canvas)
            let z = self.canvas.zoomScale
            self.addBlank(CGRect(x: a.x / z - self.offset.x, y: a.y / z - self.offset.y, width: (b.x - a.x) / z, height: (b.y - a.y) / z))
        }
        view.addSubview(box)
        toast("Drag a box over what to blank out")
    }

    /// A blank over a rect (board units); one undo step.
    @discardableResult
    func addBlank(_ r: CGRect) -> String? {
        guard !readOnly, r.width > 12, r.height > 12 else { return nil }
        let id = BoardFormat.newId(taken: allIds)
        let it = BoardItem(id: id, type: "shape", x: Double(r.minX.rounded()), y: Double(r.minY.rounded()), fields: [
            ("shape", .string("rect")), ("w", .number(Double(r.width.rounded()))), ("h", .number(Double(r.height.rounded()))),
            ("color", .string("#FFFFFF00")), ("fill", .string("#FFFFFFFF")), ("width", .number(0.5)), ("blank", .bool(true)),
        ])
        changeItems("Blank out") { $0.items.append(it) }
        refreshExtraButtons()
        return id
    }

    /// Hide writing / Show writing, once the board has a blank: in the Board menu (⋯), not the bar, so an 11-inch iPad's bar
    /// keeps its zoom pill and Board menu (Dec 13: a bar button there pushed them off, PdfZoomTests in iPad train 14+15).
    func blankMenuItems() -> [UIMenuElement] {
        guard content.items.contains(where: \.isBlank) else { return [] }
        let hidden: Bool = blankHidden
        let a = UIAction(title: hidden ? "Show writing" : "Hide writing", subtitle: "What is written on this board's blanks",
                         image: UIImage(systemName: hidden ? "eye" : "eye.slash")) { [weak self] _ in
            guard let self else { return }
            self.setBlankHidden(!self.blankHidden)
        }
        a.accessibilityIdentifier = "board-blank-writing"
        return [a]
    }

    /// While hidden, a cover over each blank, above the ink (in the world over the canvas, drawing units).
    func placeBlankCovers() {
        guard isViewLoaded else { return }
        blankCovers.forEach { $0.removeFromSuperview() }
        blankCovers = []
        guard blankHidden else { return }
        for it in content.items where it.isBlank {
            let w = it.w ?? 0, h = it.h ?? 0
            let r = CGRect(x: min(it.x, it.x + w) + Double(offset.x), y: min(it.y, it.y + h) + Double(offset.y), width: abs(w), height: abs(h))
            let c = UIView(frame: r)
            c.backgroundColor = .white
            c.isUserInteractionEnabled = false
            c.accessibilityIdentifier = "blank-cover"
            let edge = CAShapeLayer()
            edge.path = UIBezierPath(rect: c.bounds.insetBy(dx: 0.75, dy: 0.75)).cgPath
            edge.fillColor = nil
            edge.strokeColor = UIColor(white: 0.72, alpha: 1).cgColor
            edge.lineWidth = 1.5
            edge.lineDashPattern = [5, 4]
            c.layer.addSublayer(edge)
            let note = UILabel()
            note.text = "Writing hidden"
            note.font = .systemFont(ofSize: 11, weight: .medium)
            note.textColor = UIColor(white: 0.62, alpha: 1)
            note.sizeToFit()
            note.frame.origin = CGPoint(x: max(4, c.bounds.width - note.bounds.width - 6), y: max(2, c.bounds.height - note.bounds.height - 4))
            c.addSubview(note)
            overWorld.addSubview(c)
            blankCovers.append(c)
        }
    }
}

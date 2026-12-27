import UIKit
import NexusCore

/// Something being moved or sized by hand, and what it can line up with (nexus desktop/src/board/lineup.ts; the rule is NexusCore's
/// BoardCards.snap). What is near is read once, at the first move.
@MainActor
final class LineUpOnBoard {
    fileprivate(set) var going = false
    fileprivate var moving = Set<String>()
    /// where it lay (board units)
    fileprivate var start = CGRect.zero
    /// what is near; nil: to be read (again: the board scrolled under it)
    var others: [BoardCards.Box]?
    fileprivate(set) var guides: [BoardCards.Guide] = []
    /// it rests on a line or the grid, across and down: kept there exactly. Until the next one is picked up.
    fileprivate(set) var restsX = false, restsY = false
    /// this move put it on a line, or took it off one
    fileprivate(set) var turned = false
    fileprivate var lines: CAShapeLayer?
    fileprivate let tick = UISelectionFeedbackGenerator()
}

extension BoardController {
    /// `moving` and all that goes along are nothing to line up with; `from`: the box that moves, as it lies.
    func beginLineUp(_ moving: Set<String>, from start: CGRect) {
        endLineUp()
        let l = lineUp
        l.restsX = false
        l.restsY = false
        guard !start.isNull, start.width.isFinite, start.height.isFinite else { return }
        l.going = true
        l.moving = moving
        l.start = start
        l.others = nil
        if BoardWay.lineUp.on { l.tick.prepare() }
    }

    /// How far it goes when the finger went this far. `can`: the sides that go, when it is sized.
    func linedUp(_ dx: Double, _ dy: Double, can: BoardCards.Sides = .all) -> (dx: Double, dy: Double) {
        let l = lineUp, line: Bool = BoardWay.lineUp.on, grid: Double? = BoardWay.grid.on ? boardGrid : nil
        guard l.going, line || grid != nil else { return (dx, dy) }
        let x0: Double = Double(l.start.minX) + (can.contains(.left) ? dx : 0), x1: Double = Double(l.start.maxX) + (can.contains(.right) ? dx : 0)
        let y0: Double = Double(l.start.minY) + (can.contains(.top) ? dy : 0), y1: Double = Double(l.start.maxY) + (can.contains(.bottom) ? dy : 0)
        guard x1 > x0, y1 > y0 else { return (dx, dy) }
        if line, l.others == nil { l.others = lineUpNeighbours(l.moving) }
        let z = Double(max(canvas.zoomScale, 0.1))
        let s = BoardCards.snap(.init(x: x0, y: y0, w: x1 - x0, h: y1 - y0), to: line ? l.others ?? [] : [], reach: 7 / z, can: can, grid: grid)
        let was: [BoardCards.Guide] = l.guides
        l.guides = s.guides
        l.restsX = grid != nil || s.guides.contains { $0.vertical }
        l.restsY = grid != nil || s.guides.contains { !$0.vertical }
        let onto: Bool = BoardCards.linesUp(s.guides, since: was)
        l.turned = onto || BoardCards.linesUp(was, since: s.guides)
        if onto {
            l.tick.selectionChanged()
            l.tick.prepare()
        }
        if l.guides != was || l.lines == nil { drawLineUp(l) }
        return (dx + s.dx, dy + s.dy)
    }

    /// Let go: the lines go.
    func endLineUp() {
        let l = lineUp
        l.going = false
        l.turned = false
        l.guides = []
        guard let lines = l.lines else { return }
        l.lines = nil
        if TestHooks.keepsCardLines {
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { lines.removeFromSuperlayer() }
        } else {
            lines.removeFromSuperlayer()
        }
    }

    /// The paper's own spacing when it has dots or squares, else 24 (the laptop's).
    var boardGrid: Double {
        let p: Paper = paperView.paper
        return [.dots, .grid, .graph].contains(p.kind) && p.size > 0 ? p.size : 24
    }

    /// What lies near the view: things, printouts' pages, sections. Not links, comments or tape, which lie on others.
    private func lineUpNeighbours(_ moving: Set<String>) -> [BoardCards.Box] {
        let v: CGRect = visibleBoard
        let near: CGRect = v.insetBy(dx: -v.width * 0.15, dy: -v.height * 0.15)
        var out: [BoardCards.Box] = []
        func add(_ b: CGRect) {
            if b.width > 0, b.height > 0, near.intersects(b) { out.append(BoardController.cardBox(b)) }
        }
        for it in content.items where !moving.contains(it.id) && !sections.away.contains(it.id) {
            if BoardLinks.isLink(it) || ["mark", "tape"].contains(it.type) { continue }
            if let p = pdfs[it.id] { for s in p.segments { add(PdfPrintout.rect(s)) } } else { add(box(of: it)) }
        }
        return out
    }

    private func drawLineUp(_ l: LineUpOnBoard) {
        let z: CGFloat = max(canvas.zoomScale, 0.1)
        let over: CGFloat = 8 / z
        let path = UIBezierPath()
        for g in l.guides {
            let at = CGFloat(g.at), from = CGFloat(g.from) - over, to = CGFloat(g.to) + over
            if g.vertical {
                path.move(to: CGPoint(x: at + offset.x, y: from + offset.y))
                path.addLine(to: CGPoint(x: at + offset.x, y: to + offset.y))
            } else {
                path.move(to: CGPoint(x: from + offset.x, y: at + offset.y))
                path.addLine(to: CGPoint(x: to + offset.x, y: at + offset.y))
            }
        }
        let lines: CAShapeLayer = l.lines ?? CAShapeLayer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if l.lines == nil {
            l.lines = lines
            lines.fillColor = UIColor.clear.cgColor
            lines.zPosition = 20
            overWorld.layer.addSublayer(lines)
        }
        lines.strokeColor = Kit.ui.accent.resolvedColor(with: traitCollection).cgColor
        lines.lineWidth = 1 / z
        lines.path = path.cgPath
        CATransaction.commit()
    }

    /// The sides a thing goes by when its corner is pulled; empty: it goes freely (a line, whose end can be anywhere).
    static func sizedSides(_ it: BoardItem) -> BoardCards.Sides {
        switch it.type {
        case "text", "image": return .right // (the height goes with the width)
        case "shape": return it.shape == "line" || it.shape == "arrow" ? [] : [.right, .bottom]
        default: return [.right, .bottom]
        }
    }
    static func sides(_ e: BoardSections.Edge) -> BoardCards.Sides {
        var s: BoardCards.Sides = []
        if e.moves("w") { s.insert(.left) }
        if e.moves("e") { s.insert(.right) }
        if e.moves("n") { s.insert(.top) }
        if e.moves("s") { s.insert(.bottom) }
        return s
    }
}

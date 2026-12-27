import UIKit
import NexusCore

/// Titles you can read when the board is zoomed out (nexus desktop/src/board/fartitles.ts; which show and where is NexusCore's
/// BoardFarTitles): over each block that starts with a heading, each card, printout, board and mind map, its title at a size for the
/// screen, the thing's own words faded behind it. A section's tab keeps its size by itself, so it has none here. Between the things
/// and the ink, in screen points: a scroll only moves it, a zoom places what is near the view again in small steps.
final class BoardFarTitlesView: UIView {
    struct Place { var zoom: CGFloat; var box: CGRect; var offset: CGPoint; var tabs: CGFloat }

    fileprivate let plates = UIView(), labels = UIView()
    fileprivate var shown: [String: FarTitleView] = [:]
    fileprivate(set) var on = false
    /// what each thing is called and where it lies; nil: to be read again
    fileprivate var named: [BoardFarTitles.Named]?
    fileprivate var plated = Set<String>()
    fileprivate var at: Place?
    /// the block being typed in when that was read
    fileprivate var open: String?
    /// what each block is called, while its words are these
    fileprivate var called: [String: (md: String, is: (text: String, head: Bool)?)] = [:]
    /// the UI tests' (farSpoken)
    fileprivate var spoken: [String: UIAccessibilityElement] = [:]
    private var widths: [String: Double] = [:]
    private static let measure: [NSAttributedString.Key: Any] = [.font: UIFont.nx(100, .semibold)]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.anchorPoint = .zero
        layer.position = .zero
        alpha = 0
        addSubview(plates)
        addSubview(labels)
        accessibilityElementsHidden = true // (the things say their own names; the UI tests get these from farSpoken)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// How wide words are at 1 point.
    func wide(_ s: String) -> Double {
        if let w = widths[s] { return w }
        if widths.count > 3000 { widths.removeAll() }
        let w = Double((s as NSString).size(withAttributes: BoardFarTitlesView.measure).width) / 100
        widths[s] = w
        return w
    }
}

/// One title, and the plate that fades its thing's own words.
@MainActor
final class FarTitleView {
    /// `foot`: where its plate ends (screen points, as `p`): the thing's own foot, or a section's title lying over it.
    struct Shown: Equatable { var p: BoardFarTitles.Placed; var box: CGRect; var foot: CGFloat; var zoom: CGFloat; var dark: Bool; var plate: Bool }
    let label = UILabel(), pill = UIView()
    let plate = CAGradientLayer(), under = UIView()
    private(set) var shown: Shown?

    init() {
        label.numberOfLines = 2
        label.lineBreakMode = .byClipping
        pill.addSubview(label)
        pill.layer.cornerCurve = .continuous
        under.layer.addSublayer(plate)
        under.layer.cornerRadius = 4
        under.clipsToBounds = true
    }

    /// `words`: its lines, cut to fit.
    func show(_ s: Shown, words: () -> String) {
        guard s != shown else { return }
        shown = s
        let paper: UIColor = BlockLook.rgb(s.dark ? "#1C1C1E" : "#FFFFFF"), ink: UIColor = BlockLook.rgb(s.dark ? "#F2F2EE" : "#1C1C1A")
        let p = s.p
        pill.frame = CGRect(x: p.x, y: p.y, width: p.w, height: p.h)
        label.frame = pill.bounds.insetBy(dx: 5, dy: 0)
        label.font = UIFont.nx(CGFloat(p.font), p.head ? .semibold : .regular)
        label.textColor = p.head ? ink : BlockLook.rgb(s.dark ? "#A9A9A2" : "#5F5F58")
        label.text = words()
        pill.backgroundColor = s.plate ? .clear : paper.withAlphaComponent(0.94)
        pill.layer.cornerRadius = s.plate ? 0 : 5
        pill.layer.borderWidth = s.plate ? 0 : 1
        pill.layer.borderColor = ink.withAlphaComponent(0.12).cgColor
        guard s.plate else { return }
        // (under a section's title, where one lies over the thing's top: the plate leaves it to be read)
        let z: CGFloat = s.zoom, y = CGFloat(p.y), foot = CGFloat(p.y + p.h)
        let top: CGFloat = y > s.box.minY * z + 1 ? y : s.box.minY * z
        under.frame = CGRect(x: s.box.minX * z, y: top, width: s.box.width * z, height: max(s.foot, foot) - top)
        let h: CGFloat = max(1, under.bounds.height), strong: CGColor = paper.withAlphaComponent(0.97).cgColor, thin: CGColor = paper.withAlphaComponent(0.8).cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        plate.frame = under.bounds
        plate.colors = [strong, strong, thin, thin]
        plate.locations = [0, NSNumber(value: Double(min(1, (foot - top) / h))), NSNumber(value: Double(min(1, (foot - top + 8) / h))), 1]
        CATransaction.commit()
    }

    func shift(_ t: CGAffineTransform) {
        if pill.transform != t { pill.transform = t; under.transform = t }
    }
    func fade(_ a: CGFloat) {
        if pill.alpha != a { pill.alpha = a; under.alpha = a }
    }
    func hide(_ on: Bool) {
        if pill.isHidden != on { pill.isHidden = on; under.isHidden = on }
    }
    func remove() {
        pill.removeFromSuperview()
        under.removeFromSuperview()
    }
}

extension BoardController {
    func setUpFarTitles() {
        if !replay { view.insertSubview(farTitles, aboveSubview: world) }
    }

    /// Something on the board changed: read and placed again as the view is next brought in line (rebuildItems does that at its end).
    /// While something is dragged its title only goes with it.
    func farTitlesStale() {
        guard farTitles.on else { farTitles.named = nil; return }
        if let d = drag { farTitlesMoved([d.id]); return }
        guard cards.move == nil, moverDrag == nil, maps.drag == nil else { return }
        farTitles.named = nil
    }

    /// Each frame of a scroll or a zoom.
    func farFollowView() {
        let f = farTitles, z: CGFloat = canvas.zoomScale
        guard f.superview != nil else { return }
        let want: Bool = BoardWay.farTitles.on && Double(z) < BoardFarTitles.from && view.bounds.width > 0
        if want != f.on {
            f.on = want
            f.at = nil
            CardMove.animate(0.14, { f.alpha = want ? 1 : 0 })
        }
        guard want else { return }
        let v: CGRect = visibleBoard, open: String? = writing?.id
        if open != f.open { f.named = nil }
        // (fingers zooming: placed again every few hundredths, and in between as big as they were)
        let slack: CGFloat = zoomingNow ? 0.04 : 0.0005
        let good: Bool = f.named != nil && f.at.map { abs(z / $0.zoom - 1) <= slack && $0.offset == offset && $0.box.contains(v) } ?? false
        if !good { layFarTitles(v, zoom: z) }
        let k: CGFloat = z / (f.at?.zoom ?? z), o: CGPoint = canvas.contentOffset
        f.transform = CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: offset.x * z - o.x, ty: offset.y * z - o.y)
    }

    private func readFarTitles() -> [BoardFarTitles.Named] {
        let f = farTitles
        var out: [BoardFarTitles.Named] = []
        f.plated = []
        f.open = writing?.id
        for it in content.items where !sections.away.contains(it.id) && it.id != f.open {
            var text = "", head = true
            var at: BoardFarTitles.Box?
            switch it.type {
            case "text":
                let md: String = content.texts[shownKey(it.id)] ?? ""
                if f.called[it.id]?.md != md { f.called[it.id] = (md: md, is: BoardContents.called(md)) }
                if let c = f.called[it.id]?.is { text = c.text; head = c.head }
            case BoardCards.type: text = cards.notes[it.id]?.title ?? ""
            case BoardOnBoard.type: text = BoardOnBoard.name(it.src)
            case MindMap.type: text = MindMap.root(it).map { MindMap.pieces($0.text).map(\.text).joined() } ?? ""
            case "pdf":
                text = (((it.src ?? "") as NSString).lastPathComponent as NSString).deletingPathExtension
                if let s = pdfs[it.id]?.segments.first { at = BoardController.sectionBox(PdfPrintout.rect(s)) }
            default: continue
            }
            let words: String = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let b: CGRect = box(of: it)
            guard !words.isEmpty, !b.isNull, b.width.isFinite, b.height.isFinite else { continue }
            if it.type == "text" || it.type == BoardCards.type { f.plated.insert(it.id) }
            out.append(.init(id: it.id, text: words, box: BoardController.sectionBox(b), at: at, head: head, over: MindMap.isMap(it)))
        }
        return out
    }

    /// The titles near the view, for this zoom.
    private func layFarTitles(_ v: CGRect, zoom z: CGFloat) {
        let f = farTitles
        let named: [BoardFarTitles.Named] = f.named ?? readFarTitles()
        f.named = named
        let near: CGRect = v.insetBy(dx: -v.width / 2, dy: -v.height / 2)
        f.at = .init(zoom: z, box: near, offset: offset, tabs: sections.k)
        // the sections' titles win over all
        var taken: [BoardFarTitles.Box] = []
        for it in content.items where BoardSections.isSection(it) && !sections.away.contains(it.id) {
            let r: CGRect = tabRect(it)
            if !r.isNull, near.intersects(r) { taken.append(BoardController.sectionBox(r.applying(CGAffineTransform(scaleX: z, y: z)))) }
        }
        var boxes: [String: CGRect] = [:]
        var mine: [BoardFarTitles.Named] = []
        for n in named {
            let r: CGRect = BoardController.rect(n.box)
            if near.intersects(r) { mine.append(n); boxes[n.id] = r }
        }
        let list: [BoardFarTitles.Placed] = BoardFarTitles.place(mine, z: Double(z), taken: taken, wide: f.wide)
        let dark: Bool = paperView.dark
        UIView.performWithoutAnimation {
            var seen = Set<String>()
            for p in list {
                seen.insert(p.id)
                let t: FarTitleView = f.shown[p.id] ?? FarTitleView()
                if f.shown[p.id] == nil {
                    f.shown[p.id] = t
                    f.plates.addSubview(t.under)
                    f.labels.addSubview(t.pill)
                }
                let plate: Bool = f.plated.contains(p.id)
                t.hide(false)
                if !plate { t.under.isHidden = true }
                t.shift(.identity)
                let box: CGRect = boxes[p.id] ?? .zero
                // (a section's title over its lower part is left to be read, as one over its top is)
                let end: CGFloat = CGFloat(p.y + p.h)
                let low: CGFloat = taken.map { BoardController.rect($0) }
                    .filter { $0.minY >= end && $0.minY < box.maxY * z && $0.maxX > box.minX * z && $0.minX < box.maxX * z }
                    .map(\.minY).min() ?? box.maxY * z
                t.show(.init(p: p, box: box, foot: low, zoom: z, dark: dark, plate: plate)) {
                    let lines: [String] = p.rest.isEmpty ? [p.text] : [p.text, p.rest]
                    return lines.map { BoardFarTitles.cut($0, font: p.font, room: p.w - 10, wide: f.wide) }.joined(separator: "\n")
                }
                t.fade(focusAlpha(p.id))
            }
            let all = Set(named.map(\.id))
            for (id, t) in f.shown where !seen.contains(id) {
                if all.contains(id) { t.hide(true) } else { t.remove(); f.shown[id] = nil }
            }
        }
    }

    /// These are being dragged: their titles go with them.
    func farTitlesMoved(_ ids: Set<String>) {
        let f = farTitles
        guard f.on, let z = f.at?.zoom, !f.shown.isEmpty else { return }
        for it in content.items where ids.contains(it.id) {
            guard let t = f.shown[it.id], let s = t.shown else { continue }
            let b: CGRect = box(of: it)
            t.shift(CGAffineTransform(translationX: (b.minX - s.box.minX) * z, y: (b.minY - s.box.minY) * z))
        }
    }

    /// The titles for the UI tests, beside the cards' (BoardController+Cards.swift CardsSpoken). VoiceOver has the things themselves.
    func farSpoken(in container: UIView) -> [UIAccessibilityElement] {
        let f = farTitles
        guard TestHooks.isWayRun, f.on else { return [] }
        var now: [String: UIAccessibilityElement] = [:]
        for (id, t) in f.shown where !t.pill.isHidden {
            let e: UIAccessibilityElement = f.spoken[id] ?? UIAccessibilityElement(accessibilityContainer: container)
            e.accessibilityIdentifier = "far-title"
            e.accessibilityLabel = t.label.text?.replacingOccurrences(of: "\n", with: " ")
            e.accessibilityFrame = UIAccessibility.convertToScreenCoordinates(t.pill.bounds, in: t.pill)
            now[id] = e
        }
        f.spoken = now
        return now.sorted { $0.key < $1.key }.map(\.value)
    }

    func farTitlesFade() {
        for (id, t) in farTitles.shown { t.fade(focusAlpha(id)) }
    }
}

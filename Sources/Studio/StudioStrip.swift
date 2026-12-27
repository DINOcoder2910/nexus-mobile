import NexusCore
import SwiftUI
import UIKit

/// The film as a strip of its pictures: it moves under a line that stays in the middle, so a finger on it goes through the film, and a
/// clip pressed shows its two ends to drag. A pinch brings it closer.
struct StudioStrip: UIViewRepresentable {
    let model: StudioModel
    /// how close it is: 1 has the whole film in sight
    @Binding var zoom: CGFloat
    /// open comments: their id and their frame in the film as it is now
    let dots: [Dot]
    let onDot: (String) -> Void

    struct Dot: Equatable {
        var id: String
        var now: Int
        var done: Bool
        var label: String
    }

    static let height: CGFloat = 104

    func makeUIView(context: Context) -> StudioStripView {
        let v = StudioStripView(model: model)
        model.strip = v
        return v
    }

    func updateUIView(_ v: StudioStripView, context: Context) {
        v.onZoom = { zoom = $0 }
        v.onDot = onDot
        guard let film = model.film, let url = model.entry?.picture, let edit = model.live else { return }
        v.show(film: film, url: url, edit: edit, picked: model.picked, zoom: zoom, dots: dots, canEdit: model.canWrite, trying: model.trying != nil)
    }
}

final class StudioStripView: UIView, UIScrollViewDelegate {
    private let model: StudioModel
    var onZoom: ((CGFloat) -> Void)?
    var onDot: ((String) -> Void)?

    private let scroll = StudioStripScroll()
    private let line = StudioPlayhead()
    private let startEnd = StudioHandle(start: true)
    private let endEnd = StudioHandle(start: false)
    private var pieceViews: [String: StudioPieceView] = [:]
    private var dotViews: [String: StudioDotView] = [:]

    private var film: StudioFilm?
    private var url: URL?
    private var edit: StudioEdit?
    private var picked: String?
    private var zoom: CGFloat = 1
    private var dots: [StudioStrip.Dot] = []
    private var canEdit = false
    /// points for each frame; kept while an end is dragged, so the strip stays as long as the finger is
    private var perFrame: CGFloat = 1
    private var position: Double = 0
    private var moving = false
    private var laidOut: CGSize = .zero

    /// the drag of an end: the piece as it was, and where the strip stood
    private struct Drag {
        var id: String
        var end: StudioModel.End
        var from: Int
        var to: Int
        var offset: CGFloat
        var right: CGFloat
    }
    private var drag: Drag?
    private var pinchFrom: CGFloat = 1

    static let lane: CGFloat = 28
    static let pictures: CGFloat = 64
    private static let top: CGFloat = 32

    init(model: StudioModel) {
        self.model = model
        super.init(frame: .zero)
        clipsToBounds = true
        scroll.delegate = self
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.scrollsToTop = false
        scroll.clipsToBounds = false
        addSubview(scroll)
        addSubview(line)
        for h in [startEnd, endEnd] {
            h.isHidden = true
            scroll.addSubview(h)
            let pan = UIPanGestureRecognizer(target: self, action: #selector(dragged(_:)))
            pan.maximumNumberOfTouches = 1
            h.addGestureRecognizer(pan)
            scroll.panGestureRecognizer.require(toFail: pan)
            h.onNudge = { [weak self, weak h] n in
                guard let self, let h, let picked = self.picked else { return }
                self.model.nudge(picked, h.start ? .start : .end, by: n * self.tenth)
            }
        }
        line.onStep = { [weak self] n in
            guard let self, let film = self.film else { return }
            self.model.step(n * max(1, Int(film.fps.rounded())))
        }
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:))))
        let tap = UITapGestureRecognizer(target: self, action: #selector(tappedBeside))
        tap.cancelsTouchesInView = false
        tap.delegate = beside
        scroll.addGestureRecognizer(tap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code") }

    /// A tap that isn't on a clip, an end or a comment lets the picked clip go.
    private final class Beside: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { touch.view is UIScrollView }
    }
    private let beside = Beside()

    /// a tenth of a second in frames
    private var tenth: Int { edit?.shortest ?? 3 }

    // MARK: what to show

    func show(film: StudioFilm, url: URL, edit: StudioEdit, picked: String?, zoom: CGFloat, dots: [StudioStrip.Dot], canEdit: Bool, trying: Bool) {
        let newFilm: Bool = self.film?.rev != film.rev || self.url != url
        if newFilm {
            for v in pieceViews.values { v.removeFromSuperview() }
            pieceViews = [:]
        }
        let changed: Bool = newFilm || self.edit != edit || self.picked != picked || self.zoom != zoom || self.dots != dots || self.canEdit != canEdit
        let recut: Bool = !newFilm && self.edit != nil && self.edit != edit && drag == nil && !trying
        self.film = film
        self.url = url
        self.edit = edit
        self.picked = picked
        self.zoom = zoom
        self.dots = dots
        self.canEdit = canEdit
        guard changed, bounds.width > 0 else { return }
        if !moving { position = model.place }
        if recut && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) { self.arrange() }
        } else {
            arrange()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != laidOut else { return }
        laidOut = bounds.size
        scroll.frame = bounds
        line.frame = CGRect(x: bounds.midX - 22, y: 0, width: 44, height: bounds.height)
        let half: CGFloat = bounds.width / 2
        scroll.contentInset = UIEdgeInsets(top: 0, left: half, bottom: 0, right: half)
        arrange()
    }

    private func setScale(_ total: Int, _ fps: Double) {
        guard drag == nil else { return }
        let room: CGFloat = max(80, bounds.width - 40)
        // the whole film in sight, but a short one no wider than 90 points a second
        let whole: CGFloat = min(room / CGFloat(max(1, total)), 90 / CGFloat(fps))
        perFrame = whole * zoom
    }

    /// The closest it goes: about 240 points a second.
    static func most(total: Int, fps: Double, width: CGFloat) -> CGFloat {
        let whole: CGFloat = min(max(80, width - 40) / CGFloat(max(1, total)), 90 / CGFloat(fps))
        return max(1, 240 / CGFloat(fps) / whole)
    }

    private func arrange() {
        guard let film, let edit, bounds.width > 0 else { return }
        let time: StudioTime = edit.time
        setScale(time.total, film.fps)
        let pieces: [StudioPiece] = edit.pieces.filter { !$0.out }
        var seen: Set<String> = []
        startEnd.isHidden = true
        endEnd.isHidden = true
        for p in pieces {
            seen.insert(p.id)
            let x: CGFloat = CGFloat(time.now(p.from)) * perFrame
            let w: CGFloat = CGFloat(p.count) * perFrame
            let v: StudioPieceView
            var fresh = false
            if let had = pieceViews[p.id] {
                v = had
            } else {
                fresh = true
                v = StudioPieceView()
                v.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
                pieceViews[p.id] = v
                scroll.insertSubview(v, at: 0)
            }
            let on: Bool = p.id == picked
            v.id = p.id
            v.piece = p
            let frame = CGRect(x: x + 1, y: Self.top, width: max(2, w - 2), height: Self.pictures)
            if fresh {
                // (a new piece is there at once; only what was there before slides to its place)
                UIView.performWithoutAnimation {
                    v.frame = frame
                    v.layoutIfNeeded()
                }
            } else {
                v.frame = frame
                v.layoutIfNeeded()
            }
            v.show(on: on)
            v.accessibilityIdentifier = "studio-piece-\(p.id)"
            v.accessibilityLabel = "\(p.name), \(Studio.span(p.count, fps: film.fps))"
            v.accessibilityHint = on ? nil : "Shows its ends to trim"
            v.accessibilityTraits = on ? [.button, .selected] : .button
            if on && canEdit {
                startEnd.isHidden = false
                endEnd.isHidden = false
                startEnd.frame = CGRect(x: x - StudioHandle.bar / 2 - 22, y: Self.top - 4, width: 44, height: Self.pictures + 8)
                endEnd.frame = CGRect(x: x + w + StudioHandle.bar / 2 - 22, y: Self.top - 4, width: 44, height: Self.pictures + 8)
                startEnd.accessibilityLabel = "Start of \(p.name)"
                endEnd.accessibilityLabel = "End of \(p.name)"
                let long: String = Studio.span(p.count, fps: film.fps)
                startEnd.accessibilityValue = long
                endEnd.accessibilityValue = long
            }
        }
        for (id, v) in pieceViews where !seen.contains(id) {
            v.removeFromSuperview()
            pieceViews[id] = nil
        }
        scroll.bringSubviewToFront(startEnd)
        scroll.bringSubviewToFront(endEnd)
        scroll.contentSize = CGSize(width: CGFloat(time.total) * perFrame, height: 1)
        arrangeDots()
        if let drag, let p = edit.piece(drag.id) {
            // dragging a start: its other end stays where it is under the hand, and what is before it comes along
            if drag.end == .start {
                let right: CGFloat = CGFloat(time.now(p.from) + p.count) * perFrame
                setOffset(drag.offset + right - drag.right)
            }
        } else if !moving {
            setOffset(CGFloat(position) * perFrame - bounds.width / 2)
        }
        fill()
    }

    private func arrangeDots() {
        var seen: Set<String> = []
        for d in dots {
            seen.insert(d.id)
            let v: StudioDotView
            if let had = dotViews[d.id] {
                v = had
            } else {
                v = StudioDotView()
                v.addTarget(self, action: #selector(dotTapped(_:)), for: .touchUpInside)
                dotViews[d.id] = v
                scroll.addSubview(v)
            }
            v.id = d.id
            v.show(done: d.done)
            v.frame = CGRect(x: CGFloat(d.now) * perFrame - 14, y: 0, width: 28, height: Self.lane)
            v.accessibilityIdentifier = "studio-dot-\(d.id)"
            v.accessibilityLabel = d.label
        }
        for (id, v) in dotViews where !seen.contains(id) {
            v.removeFromSuperview()
            dotViews[id] = nil
        }
    }

    /// The pictures in sight, and a little to each side.
    private func fill() {
        guard let film, let url else { return }
        let shape: CGFloat = CGFloat(film.width) / CGFloat(max(1, film.height))
        let tile: CGFloat = max(28, (Self.pictures * shape).rounded())
        let sight = CGRect(x: scroll.contentOffset.x - 120, y: 0, width: bounds.width + 240, height: bounds.height)
        for v in pieceViews.values {
            v.fill(sight, tile: tile, perFrame: perFrame, film: film, url: url)
        }
    }

    // MARK: moving through it

    private func setOffset(_ x: CGFloat) {
        guard abs(scroll.contentOffset.x - x) > 0.01 else { return }
        scroll.contentOffset = CGPoint(x: x, y: 0)
    }

    /// The film is at this frame (a part of one while it plays). The model calls it, so the screen isn't drawn again for each.
    func move(to p: Double) {
        position = p
        if let film { line.accessibilityValue = Studio.moment(Int(p), fps: film.fps) }
        guard !moving, drag == nil, bounds.width > 0 else { return }
        setOffset(CGFloat(p) * perFrame - bounds.width / 2)
    }

    func scrollViewWillBeginDragging(_ s: UIScrollView) { moving = true }

    func scrollViewDidScroll(_ s: UIScrollView) {
        fill()
        guard moving, drag == nil, perFrame > 0 else { return }
        let at: CGFloat = (s.contentOffset.x + bounds.width / 2) / perFrame
        position = Double(at)
        model.scrub(Int(at.rounded()))
    }

    func scrollViewDidEndDragging(_ s: UIScrollView, willDecelerate slides: Bool) { if !slides { settle() } }
    func scrollViewDidEndDecelerating(_ s: UIScrollView) { settle() }

    private func settle() {
        moving = false
        move(to: Double(model.now))
    }

    // MARK: touching it

    @objc private func tapped(_ v: StudioPieceView) {
        UISelectionFeedbackGenerator().selectionChanged()
        model.picked = model.picked == v.id ? nil : v.id
    }

    @objc private func tappedBeside() { model.picked = nil }

    @objc private func dotTapped(_ v: StudioDotView) { onDot?(v.id) }

    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        guard let film, let edit, drag == nil else { return }
        if g.state == .began {
            pinchFrom = zoom
            // (two fingers pinch, they don't also push the strip along)
            scroll.isScrollEnabled = false
        }
        guard g.state == .began || g.state == .changed else {
            scroll.isScrollEnabled = true
            return
        }
        let most: CGFloat = Self.most(total: edit.time.total, fps: film.fps, width: bounds.width)
        moving = false
        onZoom?(min(most, max(1, pinchFrom * g.scale)))
    }

    @objc private func dragged(_ g: UIPanGestureRecognizer) {
        guard let h = g.view as? StudioHandle else { return }
        switch g.state {
        case .began:
            guard let picked, let edit, let p = edit.piece(picked), !p.out else { return }
            scroll.isScrollEnabled = false
            moving = false
            let right: CGFloat = CGFloat(edit.time.now(p.from) + p.count) * perFrame
            drag = Drag(id: picked, end: h.start ? .start : .end, from: p.from, to: p.to, offset: scroll.contentOffset.x, right: right)
            line.alpha = 0.25
            model.startTrim(picked)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .changed:
            guard let d = drag else { return }
            let by: Int = Int((g.translation(in: self).x / perFrame).rounded())
            model.trim(d.id, d.end, to: (d.end == .start ? d.from : d.to) + by)
        case .ended, .cancelled, .failed:
            guard let d = drag else { return }
            drag = nil
            scroll.isScrollEnabled = true
            UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.22, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                self.line.alpha = 1
                self.model.endTrim(d.id, d.end)
                if let live = self.model.live { self.edit = live }
                self.position = self.model.place
                self.arrange()
            }
        default: break
        }
    }

    /// iOS goes back a page on a sideways drag, from the edge or (iOS 26) from anywhere: not one that starts on the strip.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        var own: [UIGestureRecognizer] = [scroll.panGestureRecognizer]
        for h in [startEnd, endEnd] { own.append(contentsOf: h.gestureRecognizers ?? []) }
        var r: UIResponder? = self
        while let next = r?.next {
            if let nav = next as? UINavigationController {
                for g in own {
                    nav.interactivePopGestureRecognizer?.require(toFail: g)
                    if #available(iOS 26.0, *) { nav.interactiveContentPopGestureRecognizer?.require(toFail: g) }
                }
                return
            }
            r = next
        }
    }
}

/// A scroll view leaves a touch with a control it began on: a finger that rested on a clip for a moment picked it, however far it went
/// then. Here a drag always moves the strip.
private final class StudioStripScroll: UIScrollView {
    override func touchesShouldCancel(in view: UIView) -> Bool { true }
}

/// A piece on the strip: its pictures side by side, the accent round it when it is picked.
private final class StudioPieceView: UIControl {
    var id = ""
    var piece: StudioPiece?
    private let pictures = UIView()
    private let above = UIView()
    private let below = UIView()
    private var tiles: [Int: Tile] = [:]
    private var step: Double = 0

    private final class Tile: UIImageView { var frameAsked = -1 }

    init() {
        super.init(frame: .zero)
        isAccessibilityElement = true
        pictures.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        pictures.isUserInteractionEnabled = false
        pictures.clipsToBounds = true
        pictures.layer.cornerRadius = 7
        pictures.layer.cornerCurve = .continuous
        pictures.backgroundColor = Theme.uiDynamic(Tok.selected)
        addSubview(pictures)
        for v in [above, below] {
            v.backgroundColor = Theme.uiDynamic(Tok.accent)
            v.isUserInteractionEnabled = false
            v.isHidden = true
            addSubview(v)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code") }

    override var isHighlighted: Bool { didSet { pictures.alpha = isHighlighted ? 0.75 : 1 } }

    func show(on: Bool) {
        above.isHidden = !on
        below.isHidden = !on
        pictures.layer.cornerRadius = on ? 0 : min(7, bounds.width / 2)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        pictures.frame = bounds
        above.frame = CGRect(x: -1, y: -4, width: bounds.width + 2, height: 4)
        below.frame = CGRect(x: -1, y: bounds.height, width: bounds.width + 2, height: 4)
    }

    /// The pictures keep to the film's own frames, so they slide out from under an end as it is dragged instead of changing.
    func fill(_ sight: CGRect, tile: CGFloat, perFrame: CGFloat, film: StudioFilm, url: URL) {
        guard let p = piece, perFrame > 0 else { return }
        let across: Double = Double(tile / perFrame)
        if abs(across - step) > 0.0001 {
            for t in tiles.values { t.removeFromSuperview() }
            tiles = [:]
            step = across
        }
        let mine: CGRect = frame.intersection(sight)
        guard !mine.isNull, mine.width > 0, across > 0 else {
            for t in tiles.values { t.removeFromSuperview() }
            tiles = [:]
            return
        }
        let left: Double = Double(p.from) + Double((mine.minX - frame.minX) / perFrame)
        let right: Double = Double(p.from) + Double((mine.maxX - frame.minX) / perFrame)
        let first: Int = Int((left / across).rounded(.down))
        let last: Int = max(first, Int((right / across).rounded(.down)))
        for (k, t) in tiles where k < first || k > last {
            t.removeFromSuperview()
            tiles[k] = nil
        }
        // (one picture for each half second is enough, and serves every closeness)
        let half: Int = max(1, Int((film.fps / 2).rounded()))
        for k in first...last {
            let begins: Double = Double(k) * across
            let x: CGFloat = CGFloat(begins - Double(p.from)) * perFrame
            let t: Tile
            if let had = tiles[k] {
                t = had
            } else {
                t = Tile(frame: .zero)
                t.contentMode = .scaleAspectFill
                t.clipsToBounds = true
                tiles[k] = t
                pictures.addSubview(t)
            }
            t.frame = CGRect(x: x, y: 0, width: tile + 0.5, height: StudioStripView.pictures)
            let middle: Double = min(max(begins + across / 2, Double(p.from)), Double(max(p.from, p.to - 1)))
            let rounded: Int = Int((middle / Double(half)).rounded()) * half
            // (a quarter of a second in at least: a picture may come that much early, and would be the clip's before)
            let soonest: Int = p.lo == 0 ? 0 : p.lo + Int((film.fps / 4).rounded(.up))
            let want: Int = min(max(rounded, soonest), max(p.lo, p.hi - 1))
            if t.frameAsked == want { continue }
            t.frameAsked = want
            if let had = StudioPictures.shared.ready(url, frame: want) {
                t.image = had
            } else {
                Task { @MainActor [weak t] in
                    let got: UIImage? = await StudioPictures.shared.picture(url, film: film, frame: want)
                    if let t, t.frameAsked == want { t.image = got }
                }
            }
        }
    }
}

/// An end of the picked piece. Its bar is slim; the hand has 44 points of it.
private final class StudioHandle: UIView {
    static let bar: CGFloat = 16
    let start: Bool
    var onNudge: ((Int) -> Void)?
    private let shape = UIView()
    private let mark = UIImageView()

    init(start: Bool) {
        self.start = start
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityIdentifier = start ? "studio-trim-start" : "studio-trim-end"
        accessibilityTraits = .adjustable
        shape.backgroundColor = Theme.uiDynamic(Tok.accent)
        shape.layer.cornerRadius = 6
        shape.layer.cornerCurve = .continuous
        shape.layer.maskedCorners = start ? [.layerMinXMinYCorner, .layerMinXMaxYCorner] : [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        shape.isUserInteractionEnabled = false
        addSubview(shape)
        mark.image = UIImage(systemName: start ? "chevron.compact.left" : "chevron.compact.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .bold))
        mark.tintColor = Theme.uiDynamic(Tok.onAccent)
        mark.contentMode = .center
        addSubview(mark)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code") }

    override func layoutSubviews() {
        super.layoutSubviews()
        shape.frame = CGRect(x: bounds.midX - Self.bar / 2, y: 0, width: Self.bar, height: bounds.height)
        mark.frame = shape.frame
    }

    // (up makes the piece longer, down shorter, whichever end it is)
    override func accessibilityIncrement() { onNudge?(start ? -1 : 1) }
    override func accessibilityDecrement() { onNudge?(start ? 1 : -1) }
}

/// The line in the middle: where the film is.
private final class StudioPlayhead: UIView {
    var onStep: ((Int) -> Void)?
    private let shape = UIView()

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityIdentifier = "studio-playhead"
        accessibilityLabel = "Place in the film"
        accessibilityTraits = .adjustable
        shape.backgroundColor = Theme.uiDynamic(Tok.ink)
        shape.layer.cornerRadius = 1.5
        shape.layer.shadowColor = UIColor.black.cgColor
        shape.layer.shadowOpacity = 0.35
        shape.layer.shadowRadius = 1.5
        shape.layer.shadowOffset = .zero
        addSubview(shape)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code") }

    override func layoutSubviews() {
        super.layoutSubviews()
        shape.frame = CGRect(x: bounds.midX - 1.5, y: 24, width: 3, height: 80)
    }

    override func accessibilityIncrement() { onStep?(1) }
    override func accessibilityDecrement() { onStep?(-1) }
}

/// A comment's dot over the strip.
private final class StudioDotView: UIControl {
    var id = ""
    private let dot = UIView()

    init() {
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityTraits = .button
        dot.isUserInteractionEnabled = false
        dot.layer.cornerRadius = 5
        addSubview(dot)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code") }

    func show(done: Bool) { dot.backgroundColor = Theme.uiDynamic(done ? Tok.faint : Tok.accent) }

    override func layoutSubviews() {
        super.layoutSubviews()
        dot.frame = CGRect(x: bounds.midX - 5, y: 12, width: 10, height: 10)
    }

    // 44 points for the finger, though the dots may stand close
    override func point(inside p: CGPoint, with event: UIEvent?) -> Bool { bounds.insetBy(dx: -8, dy: -4).contains(p) }
}

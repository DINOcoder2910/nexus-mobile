import NexusCore
import PDFKit
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// What the page asks the screens around it for: words for a new comment or callout, a text box's words, where a signature or a
/// picture goes.
enum PdfAsk: Identifiable {
    case note(String)
    case callout(String)
    case textBox(page: Int, at: CGPoint, existing: PDFAnnotation?)
    case sign(page: Int, at: CGPoint)
    case image(page: Int, at: CGPoint)
    /// a form's date field: a date picked for it
    case date(PDFAnnotation, fmt: String)
    /// a form's signature field: Sign here, the signature fitted into it
    case signField(page: Int, rect: CGRect)
    /// Edit: a line of the page's own words to change, new words where he tapped, a link to change or make
    case editWords(page: Int, line: PdfEditLine)
    case addWords(page: Int, at: CGPoint, dir: CGVector)
    case link(page: Int, existing: PDFAnnotation?, rect: CGRect)
    var id: String {
        switch self {
        case .note(let id): return "note-" + id
        case .callout(let id): return "callout-" + id
        case .textBox(let p, let at, _): return "text-\(p)-\(at.x)-\(at.y)"
        case .sign(let p, let at): return "sign-\(p)-\(at.x)-\(at.y)"
        case .image(let p, let at): return "image-\(p)-\(at.x)-\(at.y)"
        case .date(let a, _): return "date-\(ObjectIdentifier(a).hashValue)"
        case .signField(let p, let r): return "signfield-\(p)-\(r.minX)-\(r.minY)"
        case .editWords(let p, let l): return "words-\(p)-\(l.id)"
        case .addWords(let p, let at, _): return "addwords-\(p)-\(at.x)-\(at.y)"
        case .link(let p, _, let r): return "link-\(p)-\(r.minX)-\(r.minY)"
        }
    }
}

/// The PDF itself (PDFKit's view, fast and native: pages drawn as they come into view, pinch to zoom, forms that fill in) with
/// Nexus PDF's tools on it: a drag draws, highlights, makes a shape or measures; a tap puts a comment, a text box, a stamp or a
/// signature; Select picks a mark to move, size or change. With an Apple Pencil, the Pencil draws and a finger scrolls (as in
/// Notes); without one, a finger draws and two fingers scroll.
struct PdfCanvas: UIViewRepresentable {
    let tab: PdfTab
    var ask: (PdfAsk) -> Void
    /// the words picked with Select (nil when none), for the bar that marks them
    var picked: (PDFSelection?) -> Void
    @AppStorage("pdfFingerDraws") private var fingerDraws = false

    func makeUIView(context: Context) -> PdfCanvasView {
        let v = PdfCanvasView()
        v.tab = tab
        v.ask = ask
        v.picked = picked
        v.editOverlay.ask = ask
        v.show(tab)
        return v
    }

    func updateUIView(_ v: PdfCanvasView, context: Context) {
        v.ask = ask
        v.picked = picked
        v.editOverlay.ask = ask
        v.fingerDraws = fingerDraws
        if v.tab !== tab { v.tab = tab; v.show(tab) }
        v.apply()
    }
}

final class PdfCanvasView: UIView, UIGestureRecognizerDelegate {
    let pdf = PDFView()
    private let preview = CAShapeLayer()
    private let picker = CAShapeLayer()
    private let darkCover = UIView()
    private let shield = PdfSealShield()
    private let formLayer = PdfFormOverlay()
    /// Edit's frames over the pages (PdfEdit.swift)
    let editOverlay = PdfEditOverlay()
    weak var tab: PdfTab?
    var ask: ((PdfAsk) -> Void)?
    var picked: ((PDFSelection?) -> Void)?
    var fingerDraws = false

    private lazy var drawPan = PenPan(target: self, action: #selector(dragged(_:)))
    private lazy var movePan = UIPanGestureRecognizer(target: self, action: #selector(moving(_:)))
    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
    // Prepare form: a tap picks a field or puts one in, a drag moves the picked one or sizes it by its corner
    private lazy var formTap = UITapGestureRecognizer(target: self, action: #selector(formTapped(_:)))
    private lazy var formPan = UIPanGestureRecognizer(target: self, action: #selector(formMoving(_:)))
    private var formFrom: (id: String, at: CGPoint, rect: [Double], resize: Bool)?
    private var offsetWatch: NSKeyValueObservation?
    private var shownLayout: PdfLayout?

    // a drag in progress
    private var dragPage: PDFPage?
    private var dragStart = CGPoint.zero
    private var strokePts: [Double] = []
    private var strokePress: [Double] = []
    private var moveFrom: (mark: PdfMark, at: CGPoint, resize: Bool)?

    static var pencilSeen: Bool {
        get { UserDefaults.standard.bool(forKey: "pdfPencilSeen") }
        set { UserDefaults.standard.set(newValue, forKey: "pdfPencilSeen") }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        pdf.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pdf)
        NSLayoutConstraint.activate([pdf.leadingAnchor.constraint(equalTo: leadingAnchor), pdf.trailingAnchor.constraint(equalTo: trailingAnchor),
                                     pdf.topAnchor.constraint(equalTo: topAnchor), pdf.bottomAnchor.constraint(equalTo: bottomAnchor)])
        pdf.autoScales = true
        pdf.displayDirection = .vertical
        pdf.displayMode = .singlePageContinuous
        pdf.backgroundColor = Kit.ui.rests
        pdf.pageShadowsEnabled = true
        pdf.accessibilityIdentifier = "pdf-pages"
        // night reading: the pages' colours turned round (white paper dark, black words light)
        darkCover.backgroundColor = .white
        // a signed PDF's form: asked before the first letter (PdfSeal.swift)
        shield.frame = bounds
        shield.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        shield.isField = { [weak self] p in self?.sealedField(p) ?? false }
        shield.pressed = { [weak self] in _ = self?.tab?.held { _ in } }
        shield.scroll = { [weak self] in self?.scroll }
        darkCover.isUserInteractionEnabled = false
        darkCover.layer.compositingFilter = "differenceBlendMode"
        darkCover.isHidden = true
        darkCover.frame = bounds
        darkCover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(shield)
        addSubview(darkCover)
        formLayer.frame = bounds
        formLayer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        formLayer.pdf = pdf
        formLayer.isHidden = true
        addSubview(formLayer)
        editOverlay.frame = bounds
        editOverlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        editOverlay.pdf = pdf
        editOverlay.isHidden = true
        addSubview(editOverlay)
        for l in [preview, picker] {
            l.fillColor = nil
            l.lineCap = .round
            l.lineJoin = .round
            layer.addSublayer(l)
        }
        picker.strokeColor = Kit.ui.accent.cgColor
        picker.lineWidth = 1.5
        picker.lineDashPattern = [5, 3]
        for g in [drawPan, movePan] {
            g.maximumNumberOfTouches = 1
            g.delegate = self
            pdf.addGestureRecognizer(g)
        }
        tap.delegate = self
        // the page's own views still get the touch: PDFKit opens a form's text box for typing from it (PR 158 run 5)
        tap.cancelsTouchesInView = false
        pdf.addGestureRecognizer(tap)
        formPan.maximumNumberOfTouches = 1
        for g in [formTap, formPan] as [UIGestureRecognizer] {
            g.delegate = self
            g.isEnabled = false
            pdf.addGestureRecognizer(g)
        }
        // a field filled in: the form's sums worked out again
        for n in [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(fieldEdited), name: n, object: nil)
        }
        for n in [UITextField.textDidChangeNotification, UITextView.textDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(fieldTyped(_:)), name: n, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: pdf)
        NotificationCenter.default.addObserver(self, selector: #selector(viewMoved), name: .PDFViewScaleChanged, object: pdf)
        NotificationCenter.default.addObserver(self, selector: #selector(selectionChanged), name: .PDFViewSelectionChanged, object: pdf)
        NotificationCenter.default.addObserver(self, selector: #selector(annotationHit(_:)), name: .PDFViewAnnotationHit, object: pdf)
    }

    required init?(coder: NSCoder) { nil }

    /// the tab's document, at the page it opens at
    func show(_ t: PdfTab) {
        pdf.document = t.doc
        t.view = pdf
        shownLayout = nil
        apply()
        if let p = t.startPage {
            t.startPage = nil
            DispatchQueue.main.async { t.go(page: p) }
        }
        if let c = t.startCard {
            t.startCard = nil
            // (once the pages have their size: a jump before that lands at the top)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { t.cards.show(c) }
        }
        DispatchQueue.main.async { [weak self] in self?.watchScroll() }
    }

    private var scroll: UIScrollView? { Self.firstScroll(in: pdf) }
    static func firstScroll(in v: UIView) -> UIScrollView? {
        for s in v.subviews {
            if let sv = s as? UIScrollView { return sv }
            if let found = firstScroll(in: s) { return found }
        }
        return nil
    }

    private func watchScroll() {
        guard offsetWatch == nil, let s = scroll else { return }
        offsetWatch = s.observe(\.contentOffset, options: []) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.drawPicker()
                if self?.formLayer.isHidden == false { self?.formLayer.setNeedsDisplay() }
                if self?.editOverlay.isHidden == false { self?.editOverlay.setNeedsDisplay() }
            }
        }
    }

    /// the tool, the view settings and the picked mark as the tab has them now
    func apply() {
        guard let t = tab else { return }
        if pdf.document !== t.doc { pdf.document = t.doc }
        if shownLayout != t.layout {
            shownLayout = t.layout
            switch t.layout {
            case .continuous:
                pdf.usePageViewController(false, withViewOptions: nil)
                pdf.displayMode = .singlePageContinuous
            case .single:
                pdf.displayMode = .singlePage
                pdf.usePageViewController(true, withViewOptions: [UIPageViewController.OptionsKey.interPageSpacing: 16])
            case .twoUp:
                pdf.usePageViewController(false, withViewOptions: nil)
                pdf.displayMode = .twoUpContinuous
                pdf.displaysAsBook = false
            }
            pdf.autoScales = true
        }
        darkCover.isHidden = !t.dark
        pdf.backgroundColor = t.dark ? UIColor(white: 0.82, alpha: 1) : Kit.ui.rests
        let drags = t.tool.drags && !(t.tool == .shape && (t.shape.byTaps || t.shape == .callout)) && !(t.tool == .measure && t.measure != .distance)
        drawPan.isEnabled = drags
        movePan.isEnabled = t.tool == .select && t.selected != nil
        // the Pencil draws and a finger scrolls once a Pencil has been used here; else one finger draws and two scroll
        let pencilOnly = Self.pencilSeen && !fingerDraws && t.tool != .highlight
        drawPan.allowedTouchTypes = pencilOnly ? [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
            : [NSNumber(value: UITouch.TouchType.direct.rawValue), NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        if let s = scroll {
            s.panGestureRecognizer.minimumNumberOfTouches = drags && !pencilOnly ? 2 : 1
            s.panGestureRecognizer.allowedTouchTypes = drags && pencilOnly ? [NSNumber(value: UITouch.TouchType.direct.rawValue)]
                : [NSNumber(value: UITouch.TouchType.direct.rawValue), NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        }
        // Prepare form takes the page's taps and drags; PDFKit's own form filling and the tools wait
        let preparing = t.form != nil
        _ = t.form?.fields
        _ = t.form?.selected
        formLayer.tab = t
        formLayer.isHidden = !preparing
        formLayer.setNeedsDisplay()
        formTap.isEnabled = preparing
        formPan.isEnabled = preparing
        if preparing {
            drawPan.isEnabled = false
            movePan.isEnabled = false
        }
        tap.isEnabled = !preparing
        // Edit: its layer over the pages, drawn again for each change (the lines and pictures come in page by page)
        _ = t.editTick
        _ = t.editKind
        _ = t.pickedPicture
        editOverlay.tab = t
        editOverlay.isHidden = t.tool != .edit || preparing
        editOverlay.setNeedsDisplay()
        drawPending()
        drawPicker()
    }

    // MARK: page space

    private func pageAt(_ v: CGPoint) -> (PDFPage, CGPoint)? {
        guard let p = pdf.page(for: v, nearest: true) else { return nil }
        return (p, pdf.convert(v, to: p))
    }
    private func index(_ p: PDFPage) -> Int { tab?.doc?.index(for: p) ?? 0 }
    private var zoom: CGFloat { max(0.05, pdf.scaleFactor) }

    // MARK: notifications

    @objc private func pageChanged() {
        guard let t = tab, let p = pdf.currentPage, let d = t.doc else { return }
        let i = d.index(for: p)
        if t.page != i { t.page = i }
        drawPicker()
    }

    @objc private func viewMoved() {
        drawPicker()
        drawPending()
        if !formLayer.isHidden { formLayer.setNeedsDisplay() }
        if !editOverlay.isHidden { editOverlay.setNeedsDisplay() }
    }

    /// a letter typed in one of the form's own boxes: a signed PDF isn't as it was signed any more
    @objc private func fieldTyped(_ n: Notification) {
        guard let v = n.object as? UIView, v.isDescendant(of: pdf) else { return }
        tab?.filled()
    }

    /// a field to fill in, on a PDF whose signature a letter in it would break
    private func sealedField(_ v: CGPoint) -> Bool {
        guard let t = tab, t.guarded, t.form == nil, t.tool == .select, let p = pdf.page(for: v, nearest: false) else { return false }
        let at = pdf.convert(v, to: p)
        return p.annotations.contains { a in
            PdfTab.isWidget(a) && a.widgetFieldType != .signature && a.widgetControlType != .pushButtonControl && !a.isReadOnly && a.bounds.contains(at)
        }
    }

    @objc private func fieldEdited() {
        guard let t = tab, t.form == nil, t.formScripts.values.contains(where: { $0.C != nil }) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { t.recalc() }
    }

    @objc private func selectionChanged() {
        guard let t = tab, t.tool == .select else { return }
        let s = pdf.currentSelection
        picked?((s?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : s)
    }

    /// Make a card and Put on a board… in the menu over picked words too (the bar at the foot has them as well)
    override func buildMenu(with builder: any UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .context, let t = tab, t.tool == .select, t.cards.on, t.form == nil,
              let sel = pdf.currentSelection, let light = PdfLights.of(sel, in: t.doc) else { return }
        let make = UIAction(title: "Make a card", image: UIImage(systemName: "note.text.badge.plus")) { [weak self] _ in
            self?.pdf.clearSelection()
            t.cards.make(light)
        }
        let put = UIAction(title: "Put on a board…", image: UIImage(systemName: "rectangle.on.rectangle")) { [weak self] _ in
            self?.pdf.clearSelection()
            t.cards.askBoard([light])
        }
        let rows = UIMenu(title: "", options: .displayInline, children: [make, put])
        builder.insertSibling(rows, afterMenu: .standardEdit)
    }

    /// a press on a plain text box (the laptop's or another app's) opens its words; links and forms PDFKit takes itself
    @objc private func annotationHit(_ n: Notification) {
        guard let t = tab, t.tool == .select, t.form == nil, let a = n.userInfo?["PDFAnnotationHit"] as? PDFAnnotation, !(a is PdfMarkAnnotation),
              let p = a.page else { return }
        if a.type == "FreeText" { ask?(.textBox(page: index(p), at: a.bounds.origin, existing: a)); return }
        guard PdfTab.isWidget(a), !a.isReadOnly else { return }
        if a.widgetFieldType == .signature {
            // (one signed already has nothing to put in it: what it says is in the bar's Details)
            if t.sealed, a.value(forAnnotationKey: .widgetValue) != nil { return }
            ask?(.signField(page: index(p), rect: a.bounds))
        } else if let fmt = t.dateFormat(a) {
            // the date picked rather than typed
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.endEditing(true) }
            ask?(.date(a, fmt: fmt))
        } else if a.widgetFieldType == .button || a.widgetFieldType == .choice {
            if a.widgetControlType != .pushButtonControl { t.filled() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.fieldEdited() }
        }
    }

    // MARK: Prepare form

    private func fieldAt(_ v: CGPoint, _ t: PdfTab) -> (PdfField, PDFPage)? {
        guard let draft = t.form, let d = t.doc else { return nil }
        for f in draft.fields.reversed() {
            guard let page = d.page(at: f.page) else { continue }
            let r = pdf.convert(PdfTab.rect(f), from: page).insetBy(dx: -6, dy: -6)
            if r.contains(v) { return (f, page) }
        }
        return nil
    }

    @objc private func formTapped(_ g: UITapGestureRecognizer) {
        guard let t = tab, let draft = t.form else { return }
        let v = g.location(in: pdf)
        let hit = fieldAt(v, t)
        if let f = hit?.0, draft.adding == nil || f.id == draft.selected {
            draft.selected = f.id
        } else if let kind = draft.adding, let at = pageAt(v) {
            draft.add(kind, page: index(at.0), at: at.1)
        } else {
            draft.selected = nil
        }
        apply()
    }

    @objc private func formMoving(_ g: UIPanGestureRecognizer) {
        guard let t = tab, let draft = t.form, let from = formFrom, let d = t.doc, let f = draft.fields.first(where: { $0.id == from.id }),
              let page = d.page(at: f.page) else { return }
        let pt = pdf.convert(g.location(in: pdf), to: page)
        let dx = Double(pt.x - from.at.x), dy = Double(pt.y - from.at.y)
        var r = from.rect
        if from.resize {
            r[2] = max(r[0] + 8, r[2] + dx)
            r[1] = min(r[3] - 8, r[1] + dy)
            if !f.kind.full { let s = max(r[2] - r[0], r[3] - r[1]); r[2] = r[0] + s; r[1] = r[3] - s }
        } else {
            r = [r[0] + dx, r[1] + dy, r[2] + dx, r[3] + dy]
        }
        switch g.state {
        case .began:
            draft.set(f.id) { $0.rect = r; $0.found = false }
        case .changed:
            // one Undo for the whole drag: the first step made it, the rest change the field as it is
            if let k = draft.fields.firstIndex(where: { $0.id == f.id }) { draft.fields[k].rect = r }
        default:
            formFrom = nil
        }
        formLayer.setNeedsDisplay()
    }

    // MARK: gestures

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if touch.type == .pencil && !Self.pencilSeen {
            Self.pencilSeen = true
            DispatchQueue.main.async { [weak self] in self?.apply() }
        }
        return true
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        g === tap
    }

    /// moving the picked mark goes first; the page scrolls only when the press wasn't on it
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        (g === movePan || g === formPan) && other === scroll?.panGestureRecognizer
    }

    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        if g === formPan {
            // the picked field's corner sizes it; a press on any field moves it (and picks it)
            guard let t = tab, let draft = t.form, let d = t.doc else { return false }
            let v = g.location(in: pdf)
            if let p = draft.picked, let page = d.page(at: p.page) {
                let corner = pdf.convert(CGPoint(x: p.rect[2], y: p.rect[1]), from: page)
                if hypot(v.x - corner.x, v.y - corner.y) < 22 {
                    formFrom = (p.id, pdf.convert(v, to: page), p.rect, true)
                    return true
                }
            }
            guard let hit = fieldAt(v, t) else { return false }
            draft.selected = hit.0.id
            formFrom = (hit.0.id, pdf.convert(v, to: hit.1), hit.0.rect, false)
            return true
        }
        guard g === movePan, let t = tab, let id = t.selected, let a = t.annotation(id), let page = a.page else { return g !== movePan }
        let v = g.location(in: pdf)
        let pt = pdf.convert(v, to: page)
        let m = a.mark
        let f = m.frame
        let corner = pdf.convert(CGPoint(x: f[2], y: f[1]), from: page)
        let resize = Self.canSize(m) && hypot(v.x - corner.x, v.y - corner.y) < 26
        guard resize || (m.movable && m.hit(pt.x, pt.y, slop: 10 / zoom)) else { return false }
        moveFrom = (m, pt, resize)
        return true
    }

    static func canSize(_ m: PdfMark) -> Bool { PdfMark.byCorners.contains(m.kind) || [.line, .arrow, .polyline, .polygon, .distance, .perimeter, .area].contains(m.kind) }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        guard let t = tab, let hit = pageAt(g.location(in: pdf)) else { return }
        // (asked before a sheet to write in opens, not after)
        if t.guarded, ![.select, .sign, .edit].contains(t.tool) { _ = t.held { _ in }; return }
        let (page, pt) = hit
        let i = index(page)
        let x = Double(pt.x), y = Double(pt.y)
        switch t.tool {
        case .select:
            let hit = page.annotations.reversed().compactMap { $0 as? PdfMarkAnnotation }.first { $0.mark.hit(x, y, slop: 8 / zoom) }
            if hit == nil { t.cards.press(pt, on: page, index: i) } else { t.cards.picked = nil }
            guard t.selected != hit?.mark.id else { return }
            t.selected = hit?.mark.id
            apply()
        case .note:
            let m = PdfMark(page: i, kind: .note, color: t.colors[.note] ?? "#ffd54a", width: 1, rect: [x, y - 22, x + 22, y])
            t.add(m)
            ask?(.note(m.id))
        case .text:
            ask?(.textBox(page: i, at: pt, existing: nil))
        case .stamp:
            guard let def = PdfMark.stamps.first(where: { $0.id == t.stampId }) else { return }
            t.add(PdfMark.stampMark(def, page: i, at: x, y))
        case .sign:
            ask?(.sign(page: i, at: pt))
        case .image:
            ask?(.image(page: i, at: pt))
        case .shape where t.shape == .callout:
            let m = PdfMark(page: i, kind: .callout, color: t.colors[.shape] ?? "#d93025", width: 1, rect: [x + 30, y + 20, x + 200, y + 70], pts: [x, y], size: 12)
            t.add(m)
            ask?(.callout(m.id))
        case .shape where t.shape.byTaps, .measure where t.measure != .distance:
            if t.pendingPage != i { t.pending = []; t.pendingPage = i }
            t.pending += [x, y]
            drawPending()
        case .eraser:
            erase(at: pt, on: page)
        case .edit:
            editOverlay.tap(at: convert(g.location(in: pdf), from: pdf))
        default:
            break
        }
    }

    @objc private func dragged(_ g: UIPanGestureRecognizer) {
        guard let t = tab else { return }
        let v = g.location(in: pdf)
        switch g.state {
        case .began:
            guard let hit = pageAt(v) else { return }
            let (page, pt) = hit
            dragPage = page
            dragStart = pt
            strokePts = [Double(pt.x), Double(pt.y)]
            strokePress = [pressure(g)]
            if t.tool == .eraser { erase(at: pt, on: page) }
        case .changed:
            guard let page = dragPage else { return }
            let pt = pdf.convert(v, to: page)
            switch t.tool {
            case .draw:
                strokePts += [Double(pt.x), Double(pt.y)]
                strokePress.append(pressure(g))
                showPreview(PdfMark(page: 0, kind: .ink, color: t.color, width: t.width, opacity: t.opacity, pts: strokePts), on: page)
            case .eraser:
                erase(at: pt, on: page)
            case .highlight:
                if let d = t.doc, let end = pdf.page(for: v, nearest: true),
                   let sel = d.selection(from: page, at: dragStart, to: end, at: pdf.convert(v, to: end)) {
                    pdf.setCurrentSelection(sel, animate: false)
                }
            case .shape, .measure:
                if let m = dragged(t, to: pt) { showPreview(m, on: page) }
            default: break
            }
        case .ended:
            guard let page = dragPage else { return }
            let pt = pdf.convert(v, to: page)
            preview.path = nil
            switch t.tool {
            case .draw:
                strokePts += [Double(pt.x), Double(pt.y)]
                strokePress.append(pressure(g))
                let s = PdfMark.smooth(strokePts, strokePress)
                let pressed = t.press && s.press.contains { abs($0 - 0.5) > 0.02 }
                var m = PdfMark(page: index(page), kind: .ink, color: t.color, width: t.width, opacity: t.opacity, pts: s.pts, press: pressed ? s.press : nil)
                if s.pts.count < 2 { m.pts = [Double(pt.x), Double(pt.y)] }
                t.add(m, name: "Draw")
            case .highlight:
                if let sel = pdf.currentSelection, !(sel.string ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
                    t.mark(sel, as: t.textStyle)
                }
                pdf.clearSelection()
            case .shape, .measure:
                if var m = dragged(t, to: pt), hypot(pt.x - dragStart.x, pt.y - dragStart.y) > 3 {
                    m.page = index(page)
                    t.add(m)
                }
            default: break
            }
            dragPage = nil
        default:
            preview.path = nil
            pdf.clearSelection()
            dragPage = nil
        }
    }

    /// the shape or the distance the drag makes, from where it started to `pt`
    private func dragged(_ t: PdfTab, to pt: CGPoint) -> PdfMark? {
        let a = dragStart
        let r = [Double(min(a.x, pt.x)), Double(min(a.y, pt.y)), Double(max(a.x, pt.x)), Double(max(a.y, pt.y))]
        let line = [Double(a.x), Double(a.y), Double(pt.x), Double(pt.y)]
        if t.tool == .measure {
            return PdfMark(page: 0, kind: .distance, color: t.colors[.measure] ?? "#d93025", width: t.widths[.measure] ?? 1, pts: line, scale: t.scale)
        }
        let c = t.colors[.shape] ?? "#d93025", w = t.widths[.shape] ?? 2
        switch t.shape {
        case .rect, .ellipse, .cloud: return PdfMark(page: 0, kind: t.shape.kind, color: c, width: w, opacity: t.opacity, rect: r)
        case .line, .arrow: return PdfMark(page: 0, kind: t.shape.kind, color: c, width: w, opacity: t.opacity, pts: line)
        default: return nil
        }
    }

    private func pressure(_ g: UIGestureRecognizer) -> Double {
        // the Pencil's force, 0...1 (a finger reads 0.5)
        guard let f = (g as? PenPan)?.force else { return 0.5 }
        return max(0.05, min(1, f))
    }

    /// the eraser takes away drawings it touches (Nexus's and other apps' ink)
    private func erase(at pt: CGPoint, on page: PDFPage) {
        guard let t = tab else { return }
        let r = Double(10 / zoom)
        for a in page.annotations {
            if let m = a as? PdfMarkAnnotation {
                if m.mark.kind == .ink && m.mark.touches(Double(pt.x), Double(pt.y), r) { t.remove(m.mark.id) }
            } else if a.type == "Ink", a.bounds.insetBy(dx: CGFloat(-r), dy: CGFloat(-r)).contains(pt) {
                t.removePlain(a, name: "Erase")
            }
        }
    }

    @objc private func moving(_ g: UIPanGestureRecognizer) {
        guard let t = tab, let from = moveFrom, let a = t.annotation(from.mark.id), let page = a.page else { return }
        let pt = pdf.convert(g.location(in: pdf), to: page)
        let dx = Double(pt.x - from.at.x), dy = Double(pt.y - from.at.y)
        let now: PdfMark
        if from.resize {
            let f = from.mark.frame
            let to = [f[0], min(f[3] - 4, f[1] + dy), max(f[0] + 4, f[2] + dx), f[3]]
            now = from.mark.resized(from: f, to: to)
        } else {
            now = from.mark.moved(dx, dy)
        }
        switch g.state {
        case .changed:
            a.update(now)
            drawPicker()
        case .ended:
            a.update(from.mark)
            t.change(now, name: from.resize ? "Size" : "Move")
            moveFrom = nil
            drawPicker()
        default:
            a.update(from.mark)
            moveFrom = nil
            drawPicker()
        }
    }

    // MARK: what shows over the pages

    private func showPreview(_ m: PdfMark, on page: PDFPage) {
        let lk = m.look
        let p = CGMutablePath()
        for d in lk.draws { p.addPath(PdfMarkAnnotation.path(d.segs) { [pdf] q in pdf.convert(q, from: page) }) }
        preview.path = p
        preview.strokeColor = PdfMarkAnnotation.cgColor(m.color, alpha: m.opacity)
        preview.lineWidth = max(1, CGFloat(m.width) * zoom)
    }

    /// a polygon's (or a measurement's) points so far, joined
    private func drawPending() {
        guard let t = tab, let i = t.pendingPage, let page = t.doc?.page(at: i), t.pending.count >= 2 else {
            if dragPage == nil { preview.path = nil }
            return
        }
        let p = CGMutablePath()
        var k = 0
        while k + 1 < t.pending.count {
            let v = pdf.convert(CGPoint(x: t.pending[k], y: t.pending[k + 1]), from: page)
            if k == 0 { p.move(to: v) } else { p.addLine(to: v) }
            p.addEllipse(in: CGRect(x: v.x - 3, y: v.y - 3, width: 6, height: 6))
            p.move(to: v)
            k += 2
        }
        preview.path = p
        let c = t.tool == .measure ? t.colors[.measure] : t.colors[.shape]
        preview.strokeColor = PdfMarkAnnotation.cgColor(c ?? "#d93025")
        preview.lineWidth = 2
    }

    /// the picked mark's frame, with its sizing corner
    private func drawPicker() {
        guard let t = tab, t.tool == .select, let id = t.selected, let a = t.annotation(id), let page = a.page else { picker.path = nil; return }
        let b = a.bounds
        let r = pdf.convert(b, from: page).insetBy(dx: -4, dy: -4)
        let p = CGMutablePath()
        p.addRect(r)
        if Self.canSize(a.mark) {
            let f = a.mark.frame
            let c = pdf.convert(CGPoint(x: f[2], y: f[1]), from: page)
            p.addEllipse(in: CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14))
        }
        picker.path = p
    }
}

/// A pan that also reads how hard the Pencil presses (UITouch.force over its most), for the pen's pressure.
final class PenPan: UIPanGestureRecognizer {
    private(set) var force: Double?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        read(touches)
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        read(touches)
    }
    override func reset() {
        super.reset()
        force = nil
    }
    private func read(_ touches: Set<UITouch>) {
        guard let t = touches.first, t.type == .pencil, t.maximumPossibleForce > 0 else { force = nil; return }
        force = Double(t.force / t.maximumPossibleForce) * 1.6
    }
}

import NexusCore
import PDFKit
import SwiftUI
import UIKit

/// Over the pages while each person's boxes are put on them (Send for others to sign): a tap puts one of the usual size, a drag draws
/// one, a box is moved by dragging it and sized by its corner, and two fingers scroll.
struct PdfAskBoxes: UIViewRepresentable {
    let tab: PdfTab
    let draft: PdfAskDraft
    /// the draft's own, handed in so that a change draws the boxes again
    let people: [PdfRequest.Person]
    let own: [PdfRequest.Box]
    let who: String
    func makeUIView(context: Context) -> PdfAskLayer { PdfAskLayer(tab, draft) }
    func updateUIView(_ v: PdfAskLayer, context: Context) {
        v.draft = draft
        v.fill()
    }
}

final class PdfAskLayer: UIView, UIGestureRecognizerDelegate {
    private weak var tab: PdfTab?
    var draft: PdfAskDraft
    /// the page under it, for a test and VoiceOver
    private let paper = UIView()
    private let drawing = CAShapeLayer()
    private var boxes: [PdfAskBox] = []
    private var link: CADisplayLink?
    private var from: CGPoint?
    private var scrolled = CGPoint.zero

    init(_ tab: PdfTab, _ draft: PdfAskDraft) {
        self.tab = tab
        self.draft = draft
        super.init(frame: .zero)
        backgroundColor = .clear
        clipsToBounds = true
        paper.isUserInteractionEnabled = false
        paper.isAccessibilityElement = true
        paper.accessibilityLabel = "The pages: tap to put a box"
        paper.accessibilityIdentifier = "pdf-sign-page"
        addSubview(paper)
        drawing.lineWidth = 1.5
        layer.addSublayer(drawing)
        let one = UIPanGestureRecognizer(target: self, action: #selector(dragged(_:)))
        one.maximumNumberOfTouches = 1
        one.delegate = self
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.delegate = self
        let two = UIPanGestureRecognizer(target: self, action: #selector(scrolling(_:)))
        two.minimumNumberOfTouches = 2
        for g in [one, tap, two] as [UIGestureRecognizer] { addGestureRecognizer(g) }
    }

    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        // the boxes follow the page as it scrolls and zooms
        let l = CADisplayLink(target: self, selector: #selector(follow))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 60)
        l.add(to: .main, forMode: .common)
        link = l
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        paper.frame = bounds
        follow()
    }

    /// a view for each box as the draft has them now, and for the PDF's own fields nobody has yet
    func fill() {
        var want: [(who: PdfRequest.Person?, at: Int, box: PdfRequest.Box)] = []
        for p in draft.signers { for (i, b) in p.boxes.enumerated() { want.append((p, i, b)) } }
        let given = Set(draft.people.flatMap { $0.boxes.filter(\.own).map(\.field) })
        for b in draft.own where !given.contains(b.field) { want.append((nil, 0, b)) }
        while boxes.count > want.count { boxes.removeLast().removeFromSuperview() }
        while boxes.count < want.count {
            let v = PdfAskBox()
            let pan = UIPanGestureRecognizer(target: self, action: #selector(moved(_:)))
            pan.maximumNumberOfTouches = 1
            v.addGestureRecognizer(pan)
            v.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(pressed(_:))))
            v.off.addTarget(self, action: #selector(takeOff(_:)), for: .touchUpInside)
            addSubview(v)
            boxes.append(v)
        }
        for (v, w) in zip(boxes, want) {
            let who = w.who ?? draft.current
            v.show(who: w.who?.id, at: w.at, box: w.box, name: who?.name ?? "", colour: PdfMarkAnnotation.ui(PdfRequest.colour(draft.people, who?.id ?? "")))
        }
        follow()
    }

    @objc private func follow() {
        guard let v = tab?.view, let d = tab?.doc else { return }
        for b in boxes {
            guard let page = d.page(at: b.box.page) else { b.isHidden = true; continue }
            let r = b.box.rect
            let on = convert(v.convert(CGRect(x: r[0], y: r[1], width: r[2] - r[0], height: r[3] - r[1]), from: page), from: v)
            let out = !bounds.insetBy(dx: -40, dy: -40).intersects(on)
            if b.isHidden != out { b.isHidden = out }
            if !out, b.frame != on { b.frame = on }
        }
    }

    // MARK: a new box

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { touch.view === self }

    @objc private func dragged(_ g: UIPanGestureRecognizer) {
        let p = g.location(in: self)
        switch g.state {
        case .began:
            let t = g.translation(in: self)
            from = CGPoint(x: p.x - t.x, y: p.y - t.y)
            let c = PdfMarkAnnotation.ui(PdfRequest.colour(draft.people, draft.who))
            drawing.strokeColor = c.cgColor
            drawing.fillColor = c.withAlphaComponent(0.12).cgColor
        case .changed:
            guard let from else { return }
            drawing.path = UIBezierPath(rect: Self.rect(from, p)).cgPath
        case .ended:
            drawing.path = nil
            guard let from else { return }
            self.from = nil
            put(from, p)
        default:
            drawing.path = nil
            from = nil
        }
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) { put(g.location(in: self), nil) }

    /// one drawn from `a` to `b`, or of the usual size with its left end where he tapped, all on the page
    private func put(_ a: CGPoint, _ b: CGPoint?) {
        guard !draft.signed, let t = tab, let v = t.view, let page = v.page(for: convert(a, to: v), nearest: true), let i = t.doc?.index(for: page) else { return }
        let all = page.bounds(for: .cropBox), start = v.convert(convert(a, to: v), to: page)
        var r = CGRect.zero
        if let b { r = v.convert(convert(Self.rect(a, b), to: v), to: page).standardized.intersection(all) }
        if r.isNull || r.width < 12 || r.height < 8 {
            let size = draft.kind.size
            let w = CGFloat(size.width), h = CGFloat(size.height)
            let x = max(all.minX, min(start.x, all.maxX - w)), y = max(all.minY + 10, min(start.y - h / 2, all.maxY - h))
            r = CGRect(x: x, y: y, width: w, height: h)
        }
        let kind = draft.kind
        draft.change(draft.who) { $0.append(PdfRequest.Box(kind: kind, page: i, rect: Self.rect(r))) }
        changed()
    }

    private func changed() {
        fill()
        if let t = tab { PdfRequests.shared.touched(t, draft) }
    }

    // MARK: a box there already

    @objc private func pressed(_ g: UITapGestureRecognizer) {
        guard let b = g.view as? PdfAskBox else { return }
        if let who = b.who { draft.who = who; return }
        // (one of the PDF's own: it is theirs now)
        let own = b.box
        draft.change(draft.who) { $0.append(own) }
        changed()
    }

    @objc private func takeOff(_ s: UIButton) {
        guard let b = s.superview as? PdfAskBox, let who = b.who else { return }
        let at = b.at
        draft.change(who) { if $0.indices.contains(at) { $0.remove(at: at) } }
        changed()
    }

    @objc private func moved(_ g: UIPanGestureRecognizer) {
        guard let b = g.view as? PdfAskBox, let who = b.who, !b.box.own, let t = tab, let v = t.view, let page = t.doc?.page(at: b.box.page) else { return }
        if g.state == .began {
            let p = g.location(in: b), d = g.translation(in: b)
            b.start = b.frame
            b.sizing = p.x - d.x > b.bounds.width - 16 && p.y - d.y > b.bounds.height - 16
            draft.who = who
        }
        guard g.state == .changed || g.state == .ended else { return }
        let d = g.translation(in: self)
        var on = b.start
        if b.sizing {
            on.size = CGSize(width: max(16, on.width + d.x), height: max(10, on.height + d.y))
        } else {
            on.origin = CGPoint(x: on.minX + d.x, y: on.minY + d.y)
        }
        var r = v.convert(convert(on, to: v), to: page).standardized
        let all = page.bounds(for: .cropBox)
        if b.sizing {
            r = r.intersection(all)
            if r.isNull || r.width < 16 || r.height < 10 { return }
        } else {
            r.origin = CGPoint(x: max(all.minX, min(r.minX, all.maxX - r.width)), y: max(all.minY, min(r.minY, all.maxY - r.height)))
        }
        let at = b.at, rect = Self.rect(r)
        draft.change(who) { if $0.indices.contains(at) { $0[at].rect = rect } }
        changed()
    }

    @objc private func scrolling(_ g: UIPanGestureRecognizer) {
        guard let v = tab?.view, let s = Self.scroll(in: v) else { return }
        if g.state == .began { scrolled = s.contentOffset; drawing.path = nil; from = nil }
        let d = g.translation(in: self), inset = s.adjustedContentInset
        let most = CGPoint(x: max(-inset.left, s.contentSize.width + inset.right - s.bounds.width), y: max(-inset.top, s.contentSize.height + inset.bottom - s.bounds.height))
        s.contentOffset = CGPoint(x: min(most.x, max(-inset.left, scrolled.x - d.x)), y: min(most.y, max(-inset.top, scrolled.y - d.y)))
    }

    private static func rect(_ a: CGPoint, _ b: CGPoint) -> CGRect { CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)) }
    private static func rect(_ r: CGRect) -> [Double] { [Double(r.minX), Double(r.minY), Double(r.maxX), Double(r.maxY)] }
    private static func scroll(in v: UIView) -> UIScrollView? {
        if let s = v as? UIScrollView { return s }
        for c in v.subviews { if let s = scroll(in: c) { return s } }
        return nil
    }
}

/// One box on the page, in its person's colour, with their name in it and a cross to take it off.
final class PdfAskBox: UIView {
    private(set) var box = PdfRequest.Box(kind: .sign, page: 0, rect: [0, 0, 0, 0])
    /// whose it is (nil: a field of the PDF's own nobody has yet) and which of theirs
    private(set) var who: String?
    private(set) var at = 0
    var start = CGRect.zero
    var sizing = false
    let off = UIButton(type: .custom)
    private let words = UILabel()
    private let corner = UIView()
    private let edge = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        words.font = .systemFont(ofSize: 11, weight: .medium)
        words.adjustsFontSizeToFitWidth = true
        words.minimumScaleFactor = 0.6
        words.isAccessibilityElement = true
        words.accessibilityIdentifier = "pdf-sign-box"
        corner.isUserInteractionEnabled = false
        corner.layer.cornerRadius = 4
        off.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        off.accessibilityIdentifier = "pdf-sign-box-off"
        edge.lineWidth = 1.5
        layer.addSublayer(edge)
        for v in [words, corner, off] { addSubview(v) }
    }

    required init?(coder: NSCoder) { nil }

    func show(who: String?, at: Int, box: PdfRequest.Box, name: String, colour: UIColor) {
        self.who = who
        self.at = at
        self.box = box
        words.text = who == nil ? "Give to \(name)" : "\(name) · \(box.kind.label.lowercased())"
        words.accessibilityLabel = who == nil ? "Give to \(name)" : "\(name): \(box.kind.label.lowercased())"
        words.textColor = colour
        backgroundColor = colour.withAlphaComponent(who == nil ? 0.05 : 0.14)
        edge.strokeColor = colour.cgColor
        edge.fillColor = UIColor.clear.cgColor
        edge.lineDashPattern = who == nil || box.own ? [5, 3] : nil
        corner.backgroundColor = colour
        corner.isHidden = who == nil || box.own
        off.isHidden = who == nil
        off.tintColor = colour
        off.accessibilityLabel = box.own ? "Don’t give it to them" : "Take this box off"
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        edge.frame = bounds
        edge.path = UIBezierPath(rect: bounds).cgPath
        CATransaction.commit()
        words.frame = CGRect(x: 4, y: 0, width: max(10, bounds.width - 18), height: bounds.height)
        corner.frame = CGRect(x: bounds.width - 5, y: bounds.height - 5, width: 9, height: 9)
        // half outside the box, so a small one keeps its words
        off.frame = CGRect(x: bounds.width - 15, y: -17, width: 32, height: 32)
    }

    /// a finger's width around it counts too: the cross and the corner stand over its edge
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -8, dy: -8).contains(point) || (!off.isHidden && off.frame.contains(point))
    }
}

/// Under the pages meanwhile: whose box is next, what it is for, and on to the email.
struct PdfAskBar: View {
    let tab: PdfTab
    @Bindable var draft: PdfAskDraft
    @State private var asking = false

    /// who has nowhere to sign
    private var missing: [PdfRequest.Person] { draft.signers.filter { p in !p.boxes.contains { $0.kind == .sign || $0.kind == .initials } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) { ForEach(draft.signers) { p in chip(p) } }
            }
            if draft.signed {
                Text("This PDF is signed with a digital ID, and new boxes would break that." + (draft.own.isEmpty ? " It goes out as it is." : " Give its own signature fields to people, or send it as it is."))
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            } else {
                Picker("Box", selection: $draft.kind) { ForEach(PdfRequest.BoxKind.allCases) { k in Text(k.label).tag(k) } }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("pdf-sign-kind")
                Text("Tap the page, or drag a box. Two fingers scroll.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            HStack(spacing: 8) {
                Button { tab.go(page: tab.page - 1) } label: { Image(systemName: "chevron.up") }.disabled(tab.page <= 0).accessibilityLabel("Page before")
                Text("\(tab.page + 1) of \(tab.pageCount)").font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit().lineLimit(1)
                Button { tab.go(page: tab.page + 1) } label: { Image(systemName: "chevron.down") }.disabled(tab.page >= tab.pageCount - 1).accessibilityLabel("Next page")
                Spacer(minLength: 0)
                Button("Close") { PdfRequests.shared.quit(tab, draft) }.accessibilityIdentifier("pdf-sign-quit")
                Button("Back") {
                    tab.asking = nil
                    PdfRequests.shared.show(.people(tab, draft))
                }
                .accessibilityIdentifier("pdf-sign-back")
            }
            .softButton()
            Button { if missing.isEmpty || (draft.signed && draft.own.isEmpty) { make() } else { asking = true } } label: {
                Text(draft.people.first?.me == true ? "Make the copy to sign" : "Write the email").frame(maxWidth: .infinity)
            }
            .buttonStyle(.kitPrimary)
            .disabled(PdfRequests.shared.busy != nil)
            .accessibilityIdentifier("pdf-sign-make")
        }
        .frame(maxWidth: 460)
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Kit.menuRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pdf-sign-place")
        .alert("\(missing.map(\.name).joined(separator: " and ")) \(missing.count > 1 ? "have" : "has") no signature box", isPresented: $asking) {
            Button("Go on anyway") { make() }
            Button("Go back", role: .cancel) {}
        } message: { Text("They would have to find where to sign on their own, and Nexus can’t check that they did.") }
    }

    private func make() { PdfRequests.shared.make(tab, draft) }

    private func chip(_ p: PdfRequest.Person) -> some View {
        let on = p.id == draft.who, n = p.boxes.count
        return Button { draft.who = p.id } label: {
            HStack(spacing: 6) {
                PdfAskDot(people: draft.people, id: p.id)
                Text(p.name).font(.nx(.subheadline, on ? .semibold : .regular)).foregroundStyle(Kit.ink).lineLimit(1)
                Text(n == 0 ? "none yet" : "\(n)").font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(on ? Kit.selected : Kit.page, in: Capsule())
            .overlay(Capsule().stroke(Kit.line))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("pdf-sign-chip")
    }
}

/// a person's colour (an empty ring for someone who only gets a copy)
struct PdfAskDot: View {
    let people: [PdfRequest.Person]
    let id: String
    var body: some View {
        let signs = people.first { $0.id == id }?.signs ?? false
        let c = Color(uiColor: PdfMarkAnnotation.ui(PdfRequest.colour(people, id)))
        Circle().fill(signs ? c : .clear).frame(width: 9, height: 9).overlay(Circle().stroke(signs ? c : Kit.faint)).accessibilityHidden(true)
    }
}

/// Over a copy he signs himself first: what to do in it, and Next once it is signed.
struct PdfAskMineBar: View {
    let tab: PdfTab
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync

    private var mine: PdfRequest? {
        PdfRequests.shared.rows.first { r in
            r.state == "open" && r.holders.first?.me == true && r.latest.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } == tab.url.resolvingSymlinksInPath().path
        }
    }

    var body: some View {
        if let r = mine, let me = r.holders.first {
            HStack(spacing: 10) {
                Image(systemName: "signature").foregroundStyle(Theme.accent)
                Text("You sign this first: fill your boxes with Sign, then go on to \(r.signers.first { !$0.me }?.name ?? "the finished copy").")
                    .font(.nx(.subheadline)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button("Next") { if !tab.dirty || PdfSaving.save(tab, store: store, sync: sync) { PdfRequests.shared.takeMine(r, me) } }
                    .buttonStyle(.kitPrimary)
                    .accessibilityIdentifier("pdf-sign-mine-next")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Kit.accentWash)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("pdf-sign-mine")
            Divider()
        }
    }
}

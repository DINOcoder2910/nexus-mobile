import SwiftUI
import UIKit
import NexusCore

/// Red pen on a board: Claude's marks on his own writing (NexusCore RedPen). They are drawn over the board from the record's
/// `board.lines[].ids`, never written as ink, so they follow the writing when it moves and the board's files stay his. Select some
/// handwriting › Mark with Red pen, or the board's ⋯ › Mark with Red pen for a paper's questions.
@MainActor final class RedPenOnBoard {
    /// the marked answers on this board, newest first, one a question
    var runs: [RedPenRun] = []
    var views: [RedMarkView] = []
    var hidden = false
    /// the answer shown in the card (iPad) or the sheet (iPhone)
    var shown: RedPenRun?
    weak var card: UIViewController?
    var later: DispatchWorkItem?
    /// the answer shown has come out from under the card (once, so he can move the board after)
    var revealed = false
    /// the pages that stay light on a dark board, as the marks were last drawn for
    var lightPages: [CGRect] = []
    var marking = false
}

extension BoardController {
    // MARK: marking

    /// The lassoed handwriting: the bank question it is in, or a question he says in words.
    func redPenLassoed() {
        let ids: [String] = lassoedStrokeIds().sorted()
        guard !ids.isEmpty else { toast("Circle your answer first, then mark it"); return }
        guard let store, let subject = redPenSubject() else { return }
        saveNow()
        let from: [(String, JSONValue)] = [("path", .string(path)), ("ids", .array(ids.map { .string($0) }))]
        Task { @MainActor in
            do {
                let look = RedPen.Look(try await RedPenRun.call("redPenLook", [("id", .string(subject))] + from, folder: store.folder))
                if let q = look.questions.first {
                    redPenMark(subject, from + [("paper", .string(q.paper)), ("q", .string(q.q))])
                } else { redPenAskQuestion { words, marks in
                    var args = from + [("text", .string(words))]
                    if let marks { args.append(("marks", .number(marks))) }
                    self.redPenMark(subject, args)
                } }
            } catch { tell(RedPenRun.words(error)) }
        }
    }

    private func redPenSubject() -> String? {
        if let id = questionSubject() { return id }
        toast("File this board's notebook under a subject first (one with a Study folder)")
        return nil
    }

    private func redPenAskQuestion(_ go: @escaping (String, Double?) -> Void) {
        let a = UIAlertController(title: "What was the question?", message: "This writing isn't in a question of your bank.", preferredStyle: .alert)
        a.addTextField { $0.placeholder = "The question, in words"; $0.accessibilityIdentifier = "redpen-question" }
        a.addTextField { $0.placeholder = "Marks, if you know"; $0.keyboardType = .numberPad }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Mark it", style: .default) { [weak a] _ in
            let words = (a?.textFields?[0].text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words.isEmpty else { return }
            go(words, Double(a?.textFields?[1].text ?? ""))
        })
        present(a, animated: true)
    }

    private func redPenMark(_ subject: String, _ args: [(String, JSONValue)]) {
        guard let store else { return }
        clearLassoPick()
        bar.refresh()
        let run = RedPenRun(subject)
        redPen.hidden = false
        run.changed = { [weak self, weak run] in
            guard let self, let run else { return }
            self.redPenKeep(run)
            self.redPenDraw()
        }
        // (the card shows a failure's words itself; closed, they would be lost)
        run.stopped = { [weak self, weak run] words in
            guard let self, self.redPen.card == nil || self.redPen.shown !== run else { return }
            self.tell(words)
        }
        redPenShow(run)
        run.mark(store, args)
    }

    /// One marked answer a question: a newer one takes its place.
    private func redPenKeep(_ run: RedPenRun) {
        guard let r = run.record else { return }
        let ids: Set<String> = Set(r.lines.flatMap(\.ids))
        redPen.runs.removeAll { o in
            guard o !== run, let was = o.record else { return o === run }
            if let q = r.q { return was.q == q && was.paper == r.paper }
            return !ids.isDisjoint(with: was.lines.flatMap(\.ids))
        }
        redPen.runs.insert(run, at: 0)
    }

    /// Every question of this board's paper that has writing on it, or the ones picked.
    func redPenPaper(_ subject: String, _ paper: String) {
        guard let store, !redPen.marking else { return }
        redPen.marking = true
        redPen.hidden = false
        saveNow()
        toast("Marking the whole paper", hold: 3)
        let args: [(String, JSONValue)] = [("id", .string(subject)), ("path", .string(path)), ("paper", .string(paper))]
        Task { @MainActor in
            do {
                let v = try await RedPenRun.job("redPenPaper", args, folder: store.folder) { [weak self] p in
                    guard let q = p["q"]?.string, let of = p["of"]?.number, let done = p["done"]?.number else { return }
                    self?.toast("Marking \(QuestionName.of(q)), \(Int(done) + 1) of \(Int(of))", hold: 2)
                }
                let items: [JSONValue] = v["items"]?.array ?? []
                let records: [RedPen.Record] = items.compactMap { RedPen.Record($0) }
                RedPenRun.wrote(store, subject, records)
                redPenLoad()
                let missed: [JSONValue] = items.filter { RedPen.Record($0) == nil }
                var words = "\(RedPen.marks(v["got"]?.number ?? 0)) of \(RedPen.marks(v["of"]?.number ?? 0)) marks. Tap a red or green mark to see why."
                if let first = missed.first {
                    let one: String = first["q"]?.string.map { "Question " + QuestionName.of($0).replacingOccurrences(of: "Question ", with: "") } ?? "1 question"
                    words += " \(missed.count == 1 ? one : "\(missed.count) questions") could not be marked"
                    words += first["error"]?.string.map { ": " + $0 } ?? "."
                }
                tell(words)
            } catch { tell(RedPenRun.words(error)) }
            redPen.marking = false
        }
    }

    /// The board's ⋯ › Mark with Red pen: the questions with writing on this board, the whole paper, and the marks shown or hidden.
    func redPenMenu() -> UIMenu {
        UIMenu(title: "Mark with Red pen", image: UIImage(systemName: "pencil.and.outline"), children: [UIDeferredMenuElement.uncached { [weak self] done in
            guard let self, let store = self.store, let subject = self.questionSubject() else {
                return done([UIAction(title: "File this board under a subject first", attributes: .disabled) { _ in }])
            }
            self.saveNow()
            let args: [(String, JSONValue)] = [("id", .string(subject)), ("path", .string(self.path))]
            Task { @MainActor in
                let v = try? await RedPenRun.call("redPenLook", args, folder: store.folder)
                done(self.redPenRows(subject, v.map { RedPen.Look($0) }))
            }
        }])
    }

    private func redPenRows(_ subject: String, _ look: RedPen.Look?) -> [UIMenuElement] {
        var out: [UIMenuElement] = []
        for q in look?.questions ?? [] {
            let facts: [String] = [q.marks > 0 ? BankView.plural(q.marks, "mark") : "", q.marked == nil ? "" : "marked: mark it again"].filter { !$0.isEmpty }
            let a = UIAction(title: QuestionName.title(q.q), subtitle: facts.joined(separator: ", ")) { [weak self] _ in
                guard let self else { return }
                self.redPenMark(subject, [("path", .string(self.path)), ("paper", .string(q.paper)), ("q", .string(q.q))])
            }
            a.accessibilityIdentifier = "redpen-q-" + q.q
            out.append(a)
        }
        if let look, look.questions.count > 1, let paper = look.paper ?? look.questions.first?.paper {
            let whole = UIAction(title: "The whole paper", image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in self?.redPenPaper(subject, paper) }
            out.append(UIMenu(options: .displayInline, children: [whole]))
        }
        if out.isEmpty {
            out.append(UIAction(title: "No question here has writing yet", subtitle: "Or circle your answer with Select", attributes: .disabled) { _ in })
        }
        if !redPen.runs.isEmpty {
            let show = UIAction(title: redPen.hidden ? "Show the marks" : "Hide the marks", image: UIImage(systemName: redPen.hidden ? "eye" : "eye.slash")) { [weak self] _ in
                guard let self else { return }
                self.redPen.hidden.toggle()
                self.redPenDraw()
            }
            out.append(UIMenu(options: .displayInline, children: [show]))
        }
        return out
    }

    /// A class's paper on a narrow bar: marking it is near the top of ⋯, not under all the menu holds.
    var redPenFirst: Bool { !replay && !readOnly && !pdfs.isEmpty && questionSubject() != nil }

    // MARK: the marks over the board

    /// The marked answers on this board, read a moment after it opens and again after a paper was marked. The files that name the board
    /// are found first, so a board without any asks the backend nothing.
    func redPenLoad() {
        guard let store, let subject = questionSubject(), let w = store.snapshot.workstreams[subject] else { return }
        let dir = store.folder.appendingPathComponent(w.folder + "/study/marked", isDirectory: true)
        let board = path, folder = store.folder
        Task { @MainActor [weak self] in
            let found: [RedPen.Record] = await Task.detached(priority: .utility) { () -> [RedPen.Record] in
                let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasSuffix(".yaml") }.sorted(by: >)
                var out: [RedPen.Record] = []
                for n in names {
                    guard let text = try? String(contentsOf: dir.appendingPathComponent(n), encoding: .utf8), text.contains(board), !text.contains("\nremoved:"), !text.hasPrefix("removed:") else { continue }
                    let v = try? SharedBackend.shared.call("markedGet", [("id", .string(subject)), ("key", .string(String(n.dropLast(5))))], folder: folder)
                    guard let r = v.flatMap({ RedPen.Record($0) }), r.board == board else { continue }
                    out.append(r)
                }
                return out
            }.value
            guard let self, !found.isEmpty else { return }
            self.redPen.runs = []
            for r in found.reversed() {
                let run = RedPenRun(subject, record: r)
                run.changed = { [weak self] in self?.redPenDraw() }
                self.redPenKeep(run)
            }
            self.redPenDraw()
        }
    }

    /// The ink changed: the marks follow once the pen rests.
    func redPenInkChanged() {
        guard !redPen.runs.isEmpty else { return }
        redPen.later?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.penDown { self.redPenInkChanged() } else { self.redPenDraw() }
        }
        redPen.later = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func redPenDraw() {
        redPen.views.forEach { $0.removeFromSuperview() }
        redPen.views = []
        guard !redPen.hidden, !redPen.runs.isEmpty else { return }
        redPen.lightPages = redPenLightPages
        syncStrokes()
        var boxes: [String: CGRect] = [:]
        for s in content.strokes {
            var r = CGRect.null
            for p in s.points where p.count > 1 { r = r.union(CGRect(x: p[0], y: p[1], width: 0.1, height: 0.1)) }
            if !r.isNull { boxes[s.id] = r.insetBy(dx: -1.5, dy: -1.5) }
        }
        var solid: [CGRect] = Array(boxes.values)
        solid += content.items.filter { $0.type != "pdf" && !BoardLinks.isLink($0) && !BoardSections.isSection($0) }.map { box(of: $0) }
        for run in redPen.runs {
            guard let r = run.record else { continue }
            var lines: [Int: CGRect] = [:]
            for l in r.lines {
                let b = l.ids.compactMap { boxes[$0] }.reduce(CGRect.null) { $0.union($1) }
                if !b.isNull { lines[l.n] = b }
            }
            guard !lines.isEmpty else { continue }
            // the marks are as big as his writing is
            let heights: [CGFloat] = lines.values.map(\.height).sorted()
            let scale: CGFloat = min(max(heights[heights.count / 2] / 34, 0.6), 2)
            let end: CGFloat = lines.values.map(\.maxX).max() ?? 0
            let first: CGRect? = r.points.compactMap { $0.line.flatMap { lines[$0] } }.first
            let light: Bool = first.map { b in redPen.lightPages.contains { $0.contains(CGPoint(x: b.midX, y: b.midY)) } } ?? false
            let made: [RedMarkView] = r.points.indices.map { RedMarkView(r.points[$0], scale: scale, light: light) }
            let piece: (RedPen.Point) -> CGRect? = { p in
                let b = p.ids.compactMap { boxes[$0] }.reduce(CGRect.null) { $0.union($1) }
                return b.isNull ? nil : b
            }
            let spots = RedPen.spots(r.points, line: { lines[$0] }, piece: piece, ink: solid, right: end + 320 * scale, gap: 12 * scale) { made[$0].bounds.size }
            for s in spots {
                let v = made[s.point]
                v.run = run
                v.at = s.point
                v.reach = r.points[s.point].line.flatMap { lines[$0] }.map { $0.union(s.box) } ?? s.box
                v.place(s, offset: offset)
                v.accessibilityIdentifier = "red-mark-\(s.point + 1)"
                overWorld.addSubview(v)
                redPen.views.append(v)
                solid.append(s.box)
            }
        }
        if penDown { if !redPen.revealed, redPen.shown?.record != nil { redPenInkChanged() } } else { redPenReveal() }
    }

    /// On a dark board: the printed pages and pictures that stay light (the laptop's `lightPages`).
    private var redPenLightPages: [CGRect] {
        guard boardIsDark else { return [] }
        let pages: [CGRect] = pdfsInverted ? [] : pdfs.values.flatMap(\.frames)
        return pages + content.items.filter { $0.type == "image" }.map { box(of: $0) }
    }

    /// The board went dark or light, or a page came: the marks over it take its colours.
    func redPenPagesChanged() {
        guard !redPen.runs.isEmpty, redPen.lightPages != redPenLightPages else { return }
        redPenInkChanged()
    }

    /// The answer shown comes out from under the card (iPad, at the right) or the sheet (iPhone, the lower half), once.
    private func redPenReveal() {
        guard !redPen.revealed, redPen.card != nil, let run = redPen.shown else { return }
        let marks: [RedMarkView] = redPen.views.filter { $0.run === run }
        guard !marks.isEmpty else { return }
        redPen.revealed = true
        var area: CGRect = marks.reduce(CGRect.null) { $0.union($1.reach) }
        var room = CGRect(x: 0, y: topInset, width: view.bounds.width, height: .greatestFiniteMagnitude)
        if Device.isPhone {
            room.size.height = max(120, view.bounds.height / 2 - topInset - 24)
            // (one he pressed is the one to see)
            if let on = marks.first(where: { $0.at == run.picked }) { area = CGRect(x: area.minX, y: on.reach.minY, width: area.width, height: on.reach.height) }
        } else {
            room.origin.x = view.safeAreaInsets.left
            room.size.width -= view.safeAreaInsets.left + view.safeAreaInsets.right + 380 + 32
        }
        guard let to = RedPen.reveal(area, from: visibleBoard.origin, zoom: canvas.zoomScale, room: room) else { return }
        if to.zoom < canvas.zoomScale {
            canvas.zoomScale = max(canvas.minimumZoomScale, to.zoom)
            updateContentSize()
            sharpenText()
            writing?.rescale()
            bar.refresh()
        }
        scroll(toBoard: to.from)
    }

    /// A tap on a mark (the marks take no touches themselves, so the board scrolls and writes under them as ever).
    func redPenTapped(_ p: CGPoint) -> Bool {
        guard !redPen.hidden else { return false }
        let reach: CGFloat = 8 / max(canvas.zoomScale, 0.3)
        let at = CGPoint(x: p.x + offset.x, y: p.y + offset.y)
        guard let v = redPen.views.first(where: { $0.frame.insetBy(dx: -reach, dy: -reach).contains(at) }), let run = v.run else { return false }
        run.picked = v.at
        redPenShow(run)
        return true
    }

    // MARK: how it went

    /// The result: a sheet on the iPhone, which leaves the board in reach; a card in the corner on the iPad.
    func redPenShow(_ run: RedPenRun) {
        guard let store else { return }
        if redPen.card != nil, redPen.shown === run { return }
        let picked = run.picked
        redPenClose()
        run.picked = picked
        redPen.shown = run
        redPen.revealed = false
        defer { redPenReveal() }
        let close: () -> Void = { [weak self] in self?.redPenClose() }
        let host = UIHostingController(rootView: AnyView(RedPenBoardCard(run: run, close: close).environment(store).tint(Theme.accent)))
        redPen.card = host
        if Device.isPhone {
            host.modalPresentationStyle = .pageSheet
            if let s = host.sheetPresentationController {
                s.detents = [.medium(), .large()]
                s.prefersGrabberVisible = true
                s.largestUndimmedDetentIdentifier = .medium
            }
            present(host, animated: true)
            return
        }
        host.sizingOptions = .intrinsicContentSize
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            host.view.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            host.view.widthAnchor.constraint(equalToConstant: 380),
        ])
        host.didMove(toParent: self)
    }

    func redPenClose() {
        redPen.shown?.picked = nil
        redPen.shown = nil
        guard let c = redPen.card else { return }
        redPen.card = nil
        if c.presentingViewController != nil { c.dismiss(animated: true); return }
        c.willMove(toParent: nil)
        c.view.removeFromSuperview()
        c.removeFromParent()
    }
}

/// The result over a board.
struct RedPenBoardCard: View {
    let run: RedPenRun
    let close: () -> Void

    var body: some View {
        if Device.isPhone {
            ScrollView { RedPenResult(run: run, close: close, again: close).padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 20) }
                .background(Kit.page)
                .modifier(SheetUndoBar())
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(run.record?.name ?? "Red pen").font(.nx(.callout, .semibold))
                    Spacer()
                    Button(action: close) { Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).frame(width: 44, height: 44) }
                        .buttonStyle(.plain).foregroundStyle(Kit.muted)
                        .accessibilityLabel("Close").accessibilityIdentifier("redpen-card-close")
                }
                RedPenResult(run: run, short: true, close: close, again: close)
            }
            .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 18)
            .background(Kit.page, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
            .shadow(color: .black.opacity(0.18), radius: 18, y: 6)
        }
    }
}

/// One mark over the board: a tick with a word or two, or what the mark was lost for, with a ring round its line.
final class RedMarkView: UIView {
    weak var run: RedPenRun?
    var at = 0
    /// its line and itself, in board units
    var reach = CGRect.null
    private let ring = CAShapeLayer()
    private let ink: UIColor
    private let light: Bool

    /// `light`: over a printed page that stays light on a dark board
    init(_ p: RedPen.Point, scale k: CGFloat, light: Bool) {
        ink = p.unsure ? Theme.uiDynamic(Tok.warn) : p.right ? Kit.ui.accent : Theme.uiDynamic(Tok.late)
        self.light = light
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        if light { overrideUserInterfaceStyle = .light }
        let words = RedPen.beside(p)
        let sign = UIImageView(image: UIImage(systemName: p.unsure ? "questionmark" : p.right ? "checkmark" : "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17 * k, weight: .bold)))
        sign.tintColor = ink
        sign.sizeToFit()
        addSubview(sign)
        var size = sign.bounds.size
        if p.right || p.unsure {
            if !words.isEmpty {
                let l = label(words, UIFont.nx(14 * k, .semibold), width: 160 * k)
                l.center = CGPoint(x: l.bounds.midX, y: max(l.bounds.height, size.height) / 2)
                sign.frame.origin = CGPoint(x: l.bounds.width + 8 * k, y: (max(l.bounds.height, size.height) - size.height) / 2)
                size = CGSize(width: sign.frame.maxX, height: max(l.bounds.height, size.height))
            }
        } else {
            // the reason as a teacher's hand writes it
            let hand = UIFont(name: "Noteworthy-Bold", size: 17 * k) ?? UIFont.nx(17 * k, .semibold)
            let why = label(words, hand, width: 230 * k)
            let lost = label(RedPen.lostWords(p.lost), UIFont.nx(13 * k, .semibold), width: 160 * k)
            let w = max(why.bounds.width, lost.bounds.width + 8 * k + size.width)
            why.frame.origin = .zero
            let y = why.bounds.height + 2 * k, h = max(lost.bounds.height, size.height)
            sign.frame.origin = CGPoint(x: w - size.width, y: y + (h - size.height) / 2)
            lost.frame.origin = CGPoint(x: sign.frame.minX - 8 * k - lost.bounds.width, y: y + (h - lost.bounds.height) / 2)
            size = CGSize(width: w, height: y + h)
        }
        bounds = CGRect(origin: .zero, size: size)
        if light {
            // the words can run past the page's edge onto the dark board, so they bring the page's colour (white under its shade, setDim)
            let back = UIView(frame: bounds.insetBy(dx: -4 * k, dy: -4 * k))
            back.backgroundColor = UIColor(white: 0.85, alpha: 1)
            back.layer.cornerRadius = 6 * k
            insertSubview(back, at: 0)
        }
        ring.fillColor = nil
        ring.lineWidth = 2.4 * k
        ring.lineCap = .round
        layer.addSublayer(ring)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = RedPen.says(p)
    }

    required init?(coder: NSCoder) { nil }

    private func label(_ s: String, _ font: UIFont, width: CGFloat) -> UILabel {
        let l = UILabel()
        l.text = s
        l.font = font
        l.textColor = ink
        l.numberOfLines = 0
        // sharp when the board is zoomed in
        l.contentScaleFactor = 5
        let fit = l.sizeThatFits(CGSize(width: width, height: 2000))
        l.bounds = CGRect(x: 0, y: 0, width: min(ceil(fit.width), width), height: ceil(fit.height))
        addSubview(l)
        return l
    }

    func place(_ s: RedPen.Spot, offset: CGPoint) {
        frame = s.box.offsetBy(dx: offset.x, dy: offset.y)
        guard !s.rings.isEmpty else { return }
        // drawn by hand: a loop that doesn't quite meet where it began
        let path = UIBezierPath()
        for r in s.rings {
            let b = r.offsetBy(dx: -s.box.minX, dy: -s.box.minY)
            for i in 0...48 {
                let t: CGFloat = CGFloat(i) / 48
                let a: CGFloat = -2.0 + t * 2 * .pi * 1.03
                let grow: CGFloat = 1 + 0.035 * t
                let p = CGPoint(x: b.midX + b.width / 2 * grow * cos(a), y: b.midY + b.height / 2 * grow * sin(a))
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
        }
        ring.path = path.cgPath
        colourRing()
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        colourRing()
    }

    private func colourRing() {
        ring.strokeColor = ink.resolvedColor(with: light ? UITraitCollection(userInterfaceStyle: .light) : traitCollection).cgColor
    }
}

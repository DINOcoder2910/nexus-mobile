import UIKit
import NexusCore

/// The Writing view (nexus board redesign, picture w5; the laptop's docs/board-writing.md "The Writing view"): one block full
/// screen, as a page. Across the top: back to the board, the outline's button, the block's title, the word count, comments (shows or
/// hides them here and on the board), History, Google Docs, the block's drafts when it has some, and Done. The outline (the heading
/// you're in marked, the block's comments under it; tap one to go to it) is beside the page in a wide view, open or closed as he
/// left it, and floats over the page only when asked for in a narrow one (NexusCore WritingLayout). In the page's right margin: each
/// comment as a card level with its words, with a reply box, Resolve and Delete (a ghost's: Re-pin and Remove). It is the same block
/// on the same board: the words go to the board as you type, and Done (or ⌘↩, Esc) puts you back where you were. The kit's colours,
/// light or dark as the board is.
final class WritingViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    let session: WritingSession
    private let top = UIView()
    private let titleLabel = UILabel()
    private let count = UILabel()
    private let backButton = UIButton(configuration: .plain())
    private let outlineButton = WritingKit.icon("sidebar.left", "Show outline", id: "writing-outline-toggle")
    private let commentsButton = WritingKit.icon("text.bubble", "Comments", id: "writing-comments")
    private let historyButton = WritingKit.icon("clock.arrow.circlepath", "History", id: "writing-history")
    private let draftsButton = WritingKit.icon("square.stack", "Drafts", id: "writing-drafts")
    private let page = UIView()
    /// The room the page is centred in: all of it, or what the outline beside it leaves.
    private let desk = UILayoutGuide()
    private let cards = UIView()
    /// The outline: its header and rows, and what a tap outside it lands on while it floats.
    private let panel = UIView()
    private let side = UITableView(frame: .zero, style: .plain)
    private let scrim = UIControl()
    private var layout = WritingLayout(savedOpen: UserDefaults.standard.object(forKey: WritingViewController.outlineKey) as? Bool ?? true)
    private static let outlineKey = "writing.outline.open"
    private enum Row {
        case heading(Int), empty, commentsHead, comment(Int)
    }
    private var rows: [Row] = []
    private var headings: [(title: String, level: Int, at: Int)] = []
    private var comments: [BoardItem] = []
    private var panelWidth: NSLayoutConstraint?
    /// Beside the page the panel goes down to the keyboard; floating it is as tall as its rows, up to there.
    private var panelBottom: NSLayoutConstraint?
    private var panelFit: NSLayoutConstraint?
    private var deskLeading: NSLayoutConstraint?
    private var pageEdges: [NSLayoutConstraint] = []
    private var pageWidth: NSLayoutConstraint?
    private static let cardWidth: CGFloat = 250
    private var timer: Timer?
    private var scrollWatch: NSKeyValueObservation?
    private var lastCaretHeading = -1
    private var commentsShown: Bool?

    init(session: WritingSession) {
        self.session = session
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private var board: BoardController? { session.board }
    private var dark: Bool { board?.boardIsDark ?? false }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = dark ? .dark : .light
        view.backgroundColor = Kit.ui.rests
        view.tintColor = Kit.ui.accent

        // the top bar
        top.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(top)
        backButton.configuration?.image = UIImage(systemName: "chevron.left")
        backButton.configuration?.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        backButton.configuration?.imagePadding = 6
        backButton.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8)
        backButton.configuration?.baseForegroundColor = Kit.ui.ink
        backButton.configuration?.titleTextAttributesTransformer = WritingKit.font(15)
        backButton.configuration?.titleLineBreakMode = .byTruncatingTail
        backButton.addAction(UIAction { [weak self] _ in self?.close() }, for: .touchUpInside)
        backButton.accessibilityIdentifier = "writing-back"
        backButton.accessibilityLabel = "Back to \(board?.boardName ?? "the board")"
        backButton.toolTip = "Back to the board"
        backButton.setContentCompressionResistancePriority(UILayoutPriority(600), for: .horizontal)
        titleLabel.font = .nx(15, .semibold)
        titleLabel.textColor = Kit.ui.ink
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(UILayoutPriority(500), for: .horizontal)
        count.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        count.textColor = Kit.ui.muted
        count.setContentCompressionResistancePriority(UILayoutPriority(700), for: .horizontal)
        outlineButton.addAction(UIAction { [weak self] _ in self?.changeOutline { $0.toggle() } }, for: .touchUpInside)
        historyButton.addAction(UIAction { [weak self] _ in self?.openHistory() }, for: .touchUpInside)
        commentsButton.addAction(UIAction { [weak self] _ in self?.toggleComments() }, for: .touchUpInside)
        draftsButton.showsMenuAsPrimaryAction = true
        draftsButton.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in
            guard let self, let b = self.board else { done([]); return }
            done(b.draftMenu(self.session.id))
        }])
        // the block's Google Doc (BoardController+GoogleDocs.swift): its panel, as the laptop's Writing view has
        let gdocButton = WritingKit.icon("doc.text", "Google Docs", id: "writing-gdocs")
        gdocButton.addAction(UIAction { [weak self] _ in
            guard let self, let b = self.board else { return }
            b.openGooglePanel(self.session.id)
        }, for: .touchUpInside)
        var doneConf = UIButton.Configuration.filled()
        doneConf.title = "Done"
        doneConf.titleTextAttributesTransformer = WritingKit.font(15, .medium)
        doneConf.baseBackgroundColor = Kit.ui.accent
        doneConf.baseForegroundColor = WritingKit.onAccent
        doneConf.cornerStyle = .fixed
        doneConf.background.cornerRadius = Kit.controlRadius
        doneConf.background.backgroundInsets = NSDirectionalEdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)
        doneConf.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 14)
        let done = UIButton(configuration: doneConf, primaryAction: UIAction { [weak self] _ in self?.close() })
        done.setContentCompressionResistancePriority(.required, for: .horizontal)
        let left = UIStackView(arrangedSubviews: [backButton, outlineButton, titleLabel])
        left.setCustomSpacing(6, after: outlineButton)
        left.alignment = .center
        let right = UIStackView(arrangedSubviews: [count, commentsButton, historyButton, gdocButton, draftsButton, done])
        right.setCustomSpacing(8, after: count)
        right.setCustomSpacing(8, after: gdocButton)
        right.setCustomSpacing(8, after: draftsButton)
        right.alignment = .center
        for v in [left, right] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; top.addSubview(v) }

        // the page
        page.translatesAutoresizingMaskIntoConstraints = false
        page.backgroundColor = Kit.ui.page
        if let fill = session.look.fill { page.backgroundColor = fill }
        page.layer.cornerRadius = Kit.surfaceRadius
        page.layer.shadowColor = UIColor.black.cgColor
        page.layer.shadowOpacity = dark ? 0 : 0.06
        page.layer.shadowRadius = 12
        page.layer.shadowOffset = CGSize(width: 0, height: 2)
        view.addSubview(page)
        // the words: the laptop's editor in a web view (the page's padding is the margins), or the plain text view
        let tv = session.editorView
        tv.translatesAutoresizingMaskIntoConstraints = false
        tv.transform = .identity
        if let r = session.rich {
            session.pageInsets = UIEdgeInsets(top: 56, left: 64, bottom: 280, right: 64)
            r.web.scrollView.alwaysBounceVertical = true
            r.web.scrollView.keyboardDismissMode = .none
        } else {
            session.textView.textContainerInset = UIEdgeInsets(top: 56, left: 64, bottom: 280, right: 64)
            session.textView.alwaysBounceVertical = true
        }
        tv.backgroundColor = .clear
        page.addSubview(tv)

        // comment cards in the page's right margin (over the text view, which leaves the margin empty)
        cards.translatesAutoresizingMaskIntoConstraints = false
        cards.clipsToBounds = true
        page.addSubview(cards)
        buildPanel()
        view.addLayoutGuide(desk)

        let g = view.safeAreaLayoutGuide
        let pw = page.widthAnchor.constraint(equalToConstant: 780)
        pw.priority = .defaultHigh
        pageWidth = pw
        let sw = panel.widthAnchor.constraint(equalToConstant: CGFloat(WritingLayout.besideWidth))
        panelWidth = sw
        let dl = desk.leadingAnchor.constraint(equalTo: g.leadingAnchor)
        deskLeading = dl
        // over the keyboard; where it leaves hardly any room (a phone on its side) the panel keeps its header and a row
        let bottom = panel.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -12)
        bottom.priority = .defaultHigh
        panelBottom = bottom
        let most = panel.bottomAnchor.constraint(lessThanOrEqualTo: view.keyboardLayoutGuide.topAnchor, constant: -12)
        most.priority = UILayoutPriority(900)
        let fit = panel.heightAnchor.constraint(equalToConstant: 96)
        fit.priority = .defaultHigh
        panelFit = fit
        let edges = [page.leadingAnchor.constraint(greaterThanOrEqualTo: desk.leadingAnchor, constant: 16),
                     desk.trailingAnchor.constraint(greaterThanOrEqualTo: page.trailingAnchor, constant: 16)]
        pageEdges = edges
        let centred = page.centerXAnchor.constraint(equalTo: desk.centerXAnchor)
        NSLayoutConstraint.activate(edges + [
            top.topAnchor.constraint(equalTo: g.topAnchor),
            top.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            top.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            top.heightAnchor.constraint(equalToConstant: 56),
            left.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 4),
            left.centerYAnchor.constraint(equalTo: top.centerYAnchor),
            right.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -12),
            right.centerYAnchor.constraint(equalTo: top.centerYAnchor),
            backButton.heightAnchor.constraint(equalToConstant: 44),
            backButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
            backButton.widthAnchor.constraint(lessThanOrEqualToConstant: 220),
            done.heightAnchor.constraint(equalToConstant: 44),
            left.trailingAnchor.constraint(lessThanOrEqualTo: right.leadingAnchor, constant: -4),

            scrim.topAnchor.constraint(equalTo: top.bottomAnchor),
            scrim.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrim.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrim.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            panel.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 8),
            panel.topAnchor.constraint(equalTo: page.topAnchor),
            panel.heightAnchor.constraint(greaterThanOrEqualToConstant: 96),
            bottom, most, sw,
            dl,
            desk.trailingAnchor.constraint(equalTo: g.trailingAnchor),
            page.topAnchor.constraint(equalTo: top.bottomAnchor, constant: 8),
            page.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: Kit.surfaceRadius),
            pw, centred,
            cards.topAnchor.constraint(equalTo: page.topAnchor),
            cards.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            cards.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -20),
            cards.widthAnchor.constraint(equalToConstant: Self.cardWidth),
            tv.topAnchor.constraint(equalTo: page.topAnchor),
            tv.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            tv.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            tv.trailingAnchor.constraint(equalTo: page.trailingAnchor),
        ])

        session.onDone = { [weak self] in self?.close() }
        session.restyle()
        let scroller: UIScrollView = session.rich?.web.scrollView ?? session.textView
        scrollWatch = scroller.observe(\.contentOffset) { [weak self] _, _ in DispatchQueue.main.async { self?.placeCards() } }
        refresh()
        // the outline, comments and count follow the words without redoing them on every key
        timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in self?.refresh() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if session.rich != nil {
            session.openRich(caret: "end")
            session.focus()
            return
        }
        session.textView.becomeFirstResponder()
        session.textView.selectedRange = NSRange(location: (session.text as NSString).length, length: 0)
        session.keepCaretVisible()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // narrow (split view, portrait): the outline floats when asked for; the cards need a page wide enough for a margin
        let w = view.bounds.width
        layout.resize(to: Double(w))
        placeOutline()
        let compact = layout.isCompact
        if titleLabel.isHidden != compact { titleLabel.isHidden = compact; showCount() }
        let name = compact ? nil : board?.boardName ?? "Board"
        if backButton.configuration?.title != name { backButton.configuration?.title = name }
        pageEdges.forEach { $0.constant = compact ? 8 : 16 }
        let margin = CGFloat(layout.margin)
        let showCards = (board?.marksShown ?? true) && !comments.isEmpty && layout.isWide
        let right = showCards ? Self.cardWidth + 40 : margin
        pageWidth?.constant = CGFloat(layout.pageWidth) + right - margin
        let inset = UIEdgeInsets(top: compact ? 24 : 56, left: margin, bottom: 280, right: right)
        if session.rich != nil {
            if session.pageInsets != inset { session.pageInsets = inset; session.restyle() }
        } else if session.textView.textContainerInset != inset {
            session.textView.textContainerInset = inset
        }
        cards.isHidden = !showCards
        placeCards()
    }

    // MARK: the outline's place

    private func buildPanel() {
        scrim.translatesAutoresizingMaskIntoConstraints = false
        scrim.isHidden = true
        scrim.addAction(UIAction { [weak self] _ in self?.changeOutline { $0.dismissFloating() } }, for: .touchDown)
        view.addSubview(scrim)
        panel.translatesAutoresizingMaskIntoConstraints = false
        panel.isHidden = true
        panel.layer.cornerRadius = Kit.surfaceRadius
        panel.layer.shadowColor = UIColor.black.cgColor
        panel.layer.shadowRadius = 20
        panel.layer.shadowOffset = CGSize(width: 0, height: 6)
        view.addSubview(panel)
        let head = UILabel()
        head.text = "Outline"
        head.font = .nx(13, .medium)
        head.textColor = Kit.ui.muted
        head.accessibilityTraits = .header
        let shut = WritingKit.icon("xmark", "Close outline", id: "writing-outline-close")
        shut.configuration?.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        shut.addAction(UIAction { [weak self] _ in self?.changeOutline { $0.close() } }, for: .touchUpInside)
        side.dataSource = self
        side.delegate = self
        side.backgroundColor = .clear
        side.separatorStyle = .none
        side.keyboardDismissMode = .none
        side.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 8, right: 0)
        side.register(OutlineCell.self, forCellReuseIdentifier: "row")
        side.accessibilityIdentifier = "writing-outline"
        for v in [head, shut, side] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; panel.addSubview(v) }
        NSLayoutConstraint.activate([
            head.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16),
            head.centerYAnchor.constraint(equalTo: shut.centerYAnchor),
            shut.topAnchor.constraint(equalTo: panel.topAnchor, constant: 2),
            shut.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -2),
            side.topAnchor.constraint(equalTo: shut.bottomAnchor),
            side.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 6),
            side.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -6),
            side.bottomAnchor.constraint(equalTo: panel.bottomAnchor),
        ])
    }

    /// The outline opened or closed by him; a wide view's choice is kept.
    private func changeOutline(_ change: (inout WritingLayout) -> Void) {
        let saved = layout.savedOpen
        change(&layout)
        if layout.savedOpen != saved { UserDefaults.standard.set(layout.savedOpen, forKey: Self.outlineKey) }
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }

    private var placed: (outline: WritingLayout.Outline, wide: Bool)?

    /// The panel where `layout` says: beside the page on the desk's own tone, or a surface floating over it.
    private func placeOutline() {
        let o = layout.outline
        panelWidth?.constant = CGFloat(layout.panelWidth)
        deskLeading?.constant = o == .beside ? 8 + CGFloat(WritingLayout.besideWidth) : 0
        panelFit?.constant = rows.indices.reduce(46 + 8) { $0 + rowHeight($1) }
        if let p = placed, p.outline == o, p.wide == layout.isWide { return }
        let first = placed == nil
        placed = (o, layout.isWide)
        let floating = o == .floating
        // (off before on, so the two never both hold)
        (floating ? panelBottom : panelFit)?.isActive = false
        (floating ? panelFit : panelBottom)?.isActive = true
        // (in the dark the page's own tone would leave the panel without an edge)
        panel.backgroundColor = floating ? (dark ? Kit.ui.hover : Kit.ui.page) : .clear
        panel.layer.shadowOpacity = floating ? (dark ? 0.5 : 0.16) : 0
        panel.isHidden = o == .hidden
        scrim.isHidden = !floating
        let words = o == .hidden ? "Show outline" : "Hide outline"
        outlineButton.accessibilityLabel = words
        outlineButton.toolTip = words
        side.reloadData() // the rows are taller where they float
        if o != .hidden, !first {
            panel.alpha = 0
            UIView.animate(withDuration: 0.18) { self.panel.alpha = 1 }
        }
    }

    // MARK: following the words

    func refresh() {
        let text = session.text
        let ns = text as NSString
        var hs: [(title: String, level: Int, at: Int)] = []
        for line in LiveMarkdown.parse(text) {
            if case .heading(let n) = line.kind {
                let words = ns.substring(with: NSRange(location: line.content, length: line.range.location + line.range.length - line.content))
                hs.append((LiveMarkdown.visibleText(words), min(n, 4), line.range.location))
            }
        }
        let list = board.map { b in BoardMarks.marks(on: session.id, b.content.items).filter { !BoardMarks.isDone($0) && BoardMarks.kind($0) == "bubble" } } ?? []
        let caret = session.selectedRange.location
        let here = hs.lastIndex { $0.at <= caret } ?? -1
        let changed = hs.map(\.title) != headings.map(\.title) || hs.map(\.level) != headings.map(\.level) || hs.map(\.at) != headings.map(\.at)
            || list.map(\.json) != comments.map(\.json) || here != lastCaretHeading
        headings = hs
        comments = list
        lastCaretHeading = here
        if changed || rows.isEmpty {
            rows = hs.isEmpty ? [.empty] : hs.indices.map { .heading($0) }
            if !list.isEmpty { rows += [.commentsHead] + list.indices.map { .comment($0) } }
            side.reloadData()
            buildCards()
        }
        showCount()
        titleLabel.text = hs.first?.title ?? firstLine(text)
        let shown = board?.marksShown ?? true
        let lit = shown && !list.isEmpty
        let n = list.isEmpty ? nil : "\(list.count)"
        if commentsButton.configuration?.title != n { commentsButton.configuration?.title = n }
        if commentsButton.isSelected != lit || commentsShown != shown {
            commentsShown = shown
            commentsButton.isSelected = lit
            commentsButton.configuration?.image = UIImage(systemName: shown ? "text.bubble.fill" : "text.bubble")
            commentsButton.configuration?.baseForegroundColor = lit ? Kit.ui.accent : Kit.ui.muted
            commentsButton.configuration?.background.backgroundColor = lit ? WritingKit.wash : .clear
        }
        commentsButton.accessibilityLabel = list.isEmpty ? "Comments" : "Comments \(list.count)"
        commentsButton.accessibilityValue = shown ? "shown" : "hidden"
        let drafts = session.item.map { BlockDrafts.list($0) } ?? []
        draftsButton.isHidden = drafts.count < 2
        let draft = drafts.first { $0.id == board?.shownDraft(session.id) }?.name
        draftsButton.accessibilityValue = draft
        draftsButton.toolTip = draft.map { "Drafts: \($0)" } ?? "Drafts"
        view.setNeedsLayout()
    }

    private func showCount() {
        // narrow, only the practice clock keeps its place
        let compact = layout.isCompact
        let c = session.countWords
        count.text = compact ? session.item.flatMap { Practice.left($0) }.map { Practice.clock(max(0, $0)) } : [c.practice, c.text].compactMap { $0 }.joined(separator: " · ")
        count.accessibilityLabel = compact ? c.practice : count.text
        count.textColor = c.over ? WritingKit.warn : Kit.ui.muted
        count.isHidden = compact && c.practice == nil
    }

    private func firstLine(_ s: String) -> String {
        let l = s.split(separator: "\n").first.map(String.init) ?? ""
        let t = LiveMarkdown.visibleText(l).trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? "Writing" : String(t.prefix(60))
    }

    func close() {
        timer?.invalidate()
        scrollWatch = nil
        session.unfocus()
        let board = session.board
        let s = session
        // in the board's own pane (Side by side): the board is still under it and takes the words at once
        if let split = parent as? BoardSplitController {
            board?.writingPane = nil
            split.uncover(self)
            board?.finish(s)
            if let board, !board.readOnly, board.view.window != nil { board.canvas.becomeFirstResponder() }
            board?.updateBar()
            return
        }
        dismiss(animated: true) { board?.finish(s) }
    }

    // MARK: comments

    /// The board's history player: the writing view closes first (it is the board's history, not the block's).
    private func openHistory() {
        let b = board
        close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { b?.openHistory() }
    }

    private func toggleComments() {
        guard let b = board else { return }
        b.marksShown.toggle()
        session.restyle()
        refresh()
    }

    /// The words a comment sits on, in the block now.
    private func range(of m: BoardItem) -> NSRange? {
        guard let at = BoardMarks.anchor(m), let f = Anchor.find(session.text, at) else { return nil }
        return NSRange(location: f.from, length: f.to - f.from)
    }

    private func go(to r: NSRange) {
        if session.rich != nil {
            // the page puts the selection in view itself
            session.selectedRange = r
            session.restyle()
            return
        }
        let tv = session.textView
        tv.selectedRange = r
        let lm = tv.layoutManager
        let rect = lm.boundingRect(forGlyphRange: lm.glyphRange(forCharacterRange: NSRange(location: r.location, length: max(1, r.length)), actualCharacterRange: nil), in: tv.textContainer)
        tv.setContentOffset(CGPoint(x: 0, y: max(0, rect.minY + tv.textContainerInset.top - 80)), animated: true)
        session.restyle()
    }

    private func when(_ iso: String) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let d = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return "" }
        return Calendar.current.isDateInToday(d) ? d.formatted(date: .omitted, time: .shortened) : d.formatted(.dateTime.day().month(.abbreviated))
    }

    private var cardViews: [(id: String, view: UIView)] = []

    private func buildCards() {
        cardViews.forEach { $0.view.removeFromSuperview() }
        cardViews = comments.map { m in (m.id, card(m)) }
        cardViews.forEach { cards.addSubview($0.view) }
        placeCards()
    }

    private func card(_ m: BoardItem) -> UIView {
        let box = UIView()
        box.backgroundColor = Kit.ui.rests
        box.layer.cornerRadius = Kit.controlRadius
        let written = m.json["strokes"] != nil && (m.string("text") ?? "").isEmpty
        let head = UILabel()
        head.font = .nx(13, .semibold)
        head.textColor = Kit.ui.ink
        head.text = [m.string("by") ?? "", when(m.string("made") ?? ""), written ? "written" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
        let body = UILabel()
        body.numberOfLines = 6
        body.font = .nx(14)
        body.textColor = written ? Kit.ui.muted : Kit.ui.ink
        body.text = written ? "Handwritten comment" : WrittenLine.plain(m.string("text") ?? "")
        let replies = BoardMarks.replies(m)
        var rows: [UIView] = [head, body]
        if !replies.isEmpty {
            let r = UILabel()
            r.font = .nx(13)
            r.textColor = Kit.ui.muted
            r.numberOfLines = 8
            r.text = replies.map { "\($0.by): \($0.text.map(WrittenLine.plain) ?? "(written)")" }.joined(separator: "\n")
            rows.append(r)
        }
        let id = m.id
        func link(_ t: String, _ color: UIColor = Kit.ui.muted, _ act: @escaping () -> Void) -> UIButton {
            var c = UIButton.Configuration.plain()
            c.title = t
            c.contentInsets = .zero
            c.titleTextAttributesTransformer = WritingKit.font(14, .medium)
            c.baseForegroundColor = color
            return UIButton(configuration: c, primaryAction: UIAction { _ in act() })
        }
        if !(board?.readOnly ?? true) {
            let ghost = range(of: m) == nil
            if !ghost {
                let field = UITextField()
                field.placeholder = "Reply"
                field.font = .nx(14)
                field.textColor = Kit.ui.ink
                field.borderStyle = .none
                field.backgroundColor = Kit.ui.hover
                field.layer.cornerRadius = Kit.chipRadius
                field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 8, height: 1))
                field.leftViewMode = .always
                field.heightAnchor.constraint(equalToConstant: 34).isActive = true
                field.returnKeyType = .send
                field.addAction(UIAction { [weak self, weak field] _ in
                    guard let self, let b = self.board, let t = field?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return }
                    b.changeMark(id, "Reply") { BoardMarks.reply($0, text: t, by: b.deviceName) }
                    field?.text = ""
                    self.rebuildSoon()
                }, for: .editingDidEndOnExit)
                rows.append(field)
            }
            let actions = UIStackView(arrangedSubviews: ghost ? [
                link("Re-pin", Kit.ui.accent) { [weak self] in self?.board?.repin(id); self?.rebuildSoon() },
                link("Remove") { [weak self] in self?.board?.changeMark(id, "Remove comment") { _ in nil }; self?.rebuildSoon() },
                UIView(),
            ] : [
                link("Resolve", Kit.ui.accent) { [weak self] in self?.board?.changeMark(id, "Resolve") { $0.with("done", .bool(true)) }; self?.rebuildSoon() },
                link("Delete") { [weak self] in self?.board?.changeMark(id, "Delete comment") { _ in nil }; self?.rebuildSoon() },
                UIView(),
            ])
            actions.spacing = 14
            rows.append(actions)
        }
        let stack = UIStackView(arrangedSubviews: rows)
        stack.axis = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: box.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -12),
        ])
        box.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(cardTapped(_:))))
        box.accessibilityIdentifier = id
        return box
    }

    /// After a card's action: the list and cards again, once the change is in.
    private func rebuildSoon() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.comments = []
            self.rows = [] // (so the list is made again when that was the last comment)
            self.refresh()
            self.session.restyle()
        }
    }

    @objc private func cardTapped(_ g: UITapGestureRecognizer) {
        guard let id = g.view?.accessibilityIdentifier, let m = comments.first(where: { $0.id == id }) else { return }
        if let r = range(of: m) { go(to: r) } else { board?.openMark(id) }
    }

    /// Each card beside its words' line, pushed down so none overlap.
    private func placeCards() {
        guard !cards.isHidden, cards.bounds.width > 0 else { return }
        if let r = session.rich {
            // where each comment's words are in the page, asked of the page (page points, not scrolled)
            let list = cardViews.map { c in comments.first { $0.id == c.id }.flatMap { range(of: $0) } ?? NSRange(location: NSNotFound, length: 0) }
            let asked = list.filter { $0.location != NSNotFound }
            r.rects(asked) { [weak self] rects in
                guard let self else { return }
                var k = 0
                let tops: [CGFloat?] = list.map { l in
                    guard l.location != NSNotFound else { return nil }
                    defer { k += 1 }
                    return rects[k].map { $0.minY - r.web.scrollView.contentOffset.y - 4 }
                }
                self.stackCards(tops)
            }
            return
        }
        let tv = session.textView
        let lm = tv.layoutManager
        var y: CGFloat = 0
        for (id, v) in cardViews {
            guard let m = comments.first(where: { $0.id == id }) else { continue }
            var want: CGFloat = y
            if let r = range(of: m), NSMaxRange(r) <= (session.text as NSString).length {
                let rect = lm.boundingRect(forGlyphRange: lm.glyphRange(forCharacterRange: NSRange(location: r.location, length: max(1, r.length)), actualCharacterRange: nil), in: tv.textContainer)
                want = rect.minY + tv.textContainerInset.top - tv.contentOffset.y - 4
            }
            let size = v.systemLayoutSizeFitting(CGSize(width: cards.bounds.width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
            let at = max(want, y)
            v.frame = CGRect(x: 0, y: at, width: cards.bounds.width, height: size.height)
            y = at + size.height + 10
        }
    }

    /// The cards at these heights (nil: under the one before), pushed down so none overlap.
    private func stackCards(_ tops: [CGFloat?]) {
        var y: CGFloat = 0
        for (k, c) in cardViews.enumerated() {
            let v = c.view
            let size = v.systemLayoutSizeFitting(CGSize(width: cards.bounds.width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
            let at = max((k < tops.count ? tops[k] : nil) ?? y, y)
            v.frame = CGRect(x: 0, y: at, width: cards.bounds.width, height: size.height)
            y = at + size.height + 10
        }
    }

    // MARK: the outline and the comments list

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat { rowHeight(indexPath.row) }

    private func rowHeight(_ i: Int) -> CGFloat {
        if case .commentsHead = rows[i] { return 40 }
        if case .empty = rows[i] { return 56 }
        return layout.isWide ? 36 : 44
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
        guard let row = cell as? OutlineCell else { return cell }
        switch rows[indexPath.row] {
        case .heading(let k):
            let h = headings[k]
            row.show(h.title, font: .nx(14, h.level <= 1 ? .medium : .regular), color: h.level <= 2 ? Kit.ui.ink : Kit.ui.muted,
                     indent: CGFloat(max(0, h.level - 1)) * 14, here: k == lastCaretHeading)
        case .empty:
            row.show("Headings you write show here.", font: .nx(14), color: Kit.ui.muted, lines: 2, taps: false)
        case .commentsHead:
            row.show("Comments", font: .nx(13, .medium), color: Kit.ui.muted, taps: false)
        case .comment(let k):
            let m = comments[k]
            let written = m.json["strokes"] != nil && (m.string("text") ?? "").isEmpty
            let words = BoardMarks.anchor(m)?.q ?? (m.string("text") ?? "")
            row.show(words.isEmpty && written ? "Handwritten comment" : "“\(words)”", font: .nx(14), color: Kit.ui.ink)
        }
        return row
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch rows[indexPath.row] {
        case .empty, .commentsHead: return
        case .heading(let k): go(to: NSRange(location: headings[k].at, length: 0))
        case .comment(let k):
            let m = comments[k]
            if let r = range(of: m) { go(to: r) } else { board?.openMark(m.id) }
        }
        changeOutline { $0.dismissFloating() }
    }
}

/// A row of the Writing view's outline: words on one line, on a soft accent wash where the caret is.
private final class OutlineCell: UITableViewCell {
    private let back = UIView()
    private let label = UILabel()
    private var leading: NSLayoutConstraint?
    private var here = false
    private var taps = true

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        back.layer.cornerRadius = Kit.chipRadius
        for v in [back, label] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; contentView.addSubview(v) }
        let l = label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 10)
        leading = l
        NSLayoutConstraint.activate([
            back.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 1),
            back.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -1),
            back.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            back.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            l,
            label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10),
            label.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ words: String, font: UIFont, color: UIColor, indent: CGFloat = 0, lines: Int = 1, here: Bool = false, taps: Bool = true) {
        label.text = words
        label.font = font
        label.textColor = color
        label.numberOfLines = lines
        label.lineBreakMode = .byTruncatingTail
        leading?.constant = 10 + indent
        self.here = here
        self.taps = taps
        accessibilityTraits = here ? [.button, .selected] : taps ? .button : .staticText
        paint(false)
    }

    private func paint(_ pressed: Bool) {
        back.backgroundColor = here ? WritingKit.wash : pressed && taps ? Kit.ui.selected : .clear
    }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        paint(highlighted)
    }
}

/// Find and replace across every block on the board (⌘F): matches listed with their words around them; tap one to open its block
/// there; Replace all is one undo step.
final class FindReplaceController: UIViewController, UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate {
    weak var board: BoardController?
    private let find = UITextField()
    private let replace = UITextField()
    private let list = UITableView(frame: .zero, style: .insetGrouped)
    private var hits: [(id: String, range: NSRange, snippet: String)] = []

    init(board: BoardController) {
        self.board = board
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Kit.ui.page
        preferredContentSize = CGSize(width: 520, height: 600)
        for (f, p) in [(find, "Find on this board"), (replace, "Replace with")] {
            f.placeholder = p
            f.borderStyle = .roundedRect
            f.clearButtonMode = .whileEditing
            f.autocorrectionType = .no
            f.autocapitalizationType = .none
            f.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(f)
        }
        find.returnKeyType = .search
        find.delegate = self
        find.addAction(UIAction { [weak self] _ in self?.search() }, for: .editingChanged)

        let all = UIButton(configuration: .filled())
        all.configuration?.title = "Replace all"
        all.translatesAutoresizingMaskIntoConstraints = false
        all.addAction(UIAction { [weak self] _ in self?.replaceAll() }, for: .touchUpInside)
        view.addSubview(all)

        let close = UIButton(configuration: .plain())
        close.configuration?.title = "Close"
        close.translatesAutoresizingMaskIntoConstraints = false
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
        view.addSubview(close)

        list.translatesAutoresizingMaskIntoConstraints = false
        list.dataSource = self
        list.delegate = self
        list.register(UITableViewCell.self, forCellReuseIdentifier: "hit")
        view.addSubview(list)

        NSLayoutConstraint.activate([
            close.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            close.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            find.topAnchor.constraint(equalTo: close.bottomAnchor, constant: 8),
            find.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            find.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            replace.topAnchor.constraint(equalTo: find.bottomAnchor, constant: 8),
            replace.leadingAnchor.constraint(equalTo: find.leadingAnchor),
            replace.trailingAnchor.constraint(equalTo: all.leadingAnchor, constant: -8),
            all.centerYAnchor.constraint(equalTo: replace.centerYAnchor),
            all.trailingAnchor.constraint(equalTo: find.trailingAnchor),
            list.topAnchor.constraint(equalTo: replace.bottomAnchor, constant: 8),
            list.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            list.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        find.becomeFirstResponder()
    }

    func search() {
        hits = []
        guard let b = board, let q = find.text, !q.isEmpty else { list.reloadData(); return }
        // blocks in reading order: top to bottom, then left to right
        let blocks = b.content.items.filter { $0.type == "text" }.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        for it in blocks {
            let md = b.content.texts[it.id] ?? ""
            let ns = md as NSString
            for r in MarkdownEdit.find(q, in: md) {
                let a = max(0, r.location - 30), e = min(ns.length, r.location + r.length + 30)
                let snippet = (a > 0 ? "…" : "") + ns.substring(with: NSRange(location: a, length: e - a)).replacingOccurrences(of: "\n", with: " ") + (e < ns.length ? "…" : "")
                hits.append((it.id, r, snippet))
            }
        }
        list.reloadData()
    }

    func replaceAll() {
        guard let b = board, let q = find.text, !q.isEmpty else { return }
        let with = replace.text ?? ""
        b.endWriting()
        var n = 0
        b.changeItems("Replace") { c in
            for (id, md) in c.texts {
                let r = MarkdownEdit.replace(q, with: with, in: md)
                if r.count > 0 { c.texts[id] = r.text; n += r.count }
            }
        }
        search()
        b.tell(n == 1 ? "Replaced 1" : "Replaced \(n)", brief: true)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        search()
        return true
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { hits.count }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard let q = find.text, !q.isEmpty else { return nil }
        return hits.count == 1 ? "1 match" : "\(hits.count) matches"
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "hit", for: indexPath)
        var c = cell.defaultContentConfiguration()
        c.text = hits[indexPath.row].snippet
        c.textProperties.numberOfLines = 2
        cell.contentConfiguration = c
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let hit = hits[indexPath.row]
        guard let b = board, let it = b.content.items.first(where: { $0.id == hit.id }) else { return }
        dismiss(animated: true) {
            b.scroll(toBoard: CGPoint(x: it.x - 60, y: it.y - 80))
            b.beginWriting(it)
            b.writing?.selectedRange = hit.range
        }
    }
}

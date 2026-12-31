import UIKit
import NexusCore

/// This device's toolbar layout (NexusCore BarLayout, Murtaza, Dec 24 2026), kept in the app: a wide iPad and an iPhone have different
/// room, so it isn't shared between devices. Every bar on screen draws itself again when it changes.
@Observable final class BoardBarLayout {
    static let shared = BoardBarLayout()
    static let changed = Notification.Name("nexus.board.bar.layout")
    static let key = "board.bar.layout"

    var now: BarLayout {
        didSet {
            guard now != oldValue else { return }
            if let d = now.data() { UserDefaults.standard.set(d, forKey: Self.key) }
            NotificationCenter.default.post(name: Self.changed, object: nil)
        }
    }

    private init() { now = BarLayout.read(UserDefaults.standard.data(forKey: Self.key), phone: Device.isPhone) }

    func reset() { now = BarLayout.standard(phone: Device.isPhone) }

    /// The drawing row's tools, in his order, and `picked` at the end when it isn't among them.
    func tools(with picked: BoardTool?) -> [BoardTool] {
        let row = now.draw.on.compactMap(BoardTool.init(rawValue:))
        guard let picked, !row.contains(picked) else { return row }
        return row + [picked]
    }

    /// What a button is called, on the edit screen and in the menu.
    static let names: [String: (title: String, symbol: String)] = [
        "page": ("Page number", "doc.text"), "zoom": ("Zoom", "plus.magnifyingglass"),
        "undo": ("Undo", "arrow.uturn.backward"), "redo": ("Redo", "arrow.uturn.forward"),
        "record": ("Record", "mic"), "sit": ("Sit it", "timer"), "markscheme": ("Markscheme", "rectangle.split.2x1"),
        "booklet": ("Data booklet", "book.pages"), "tutor": ("Tutor", "sparkles"), "tools": ("Study tools", "flask"),
        "syllabus": ("Syllabus", "list.bullet.rectangle"), "read": ("Read aloud", "speaker.wave.2"),
        "link": ("Link things", "link"), "links": ("Show links", "point.3.connected.trianglepath.dotted"),
        "card": ("Card", "note.text"), "section": ("Section", "square.dashed"), "arrow": ("Arrow", "arrow.triangle.branch"), "mindmap": ("Mind map", "point.3.connected.trianglepath.dotted"),
        "board": ("Board", "rectangle.on.rectangle"), "image": ("Image", "photo"), "pdf": ("PDF printout", "doc.richtext"), "scan": ("Scan a handout", "doc.viewfinder"),
        "question": ("Mark as question", "questionmark.circle"), "cards": ("Picture cards", "rectangle.on.rectangle.angled"),
        "blank": ("Blank out", "eraser"), "newpage": ("New page", "doc.badge.plus"), "cards-panel": ("Cards", "rectangle.stack"), "contents": ("Contents", "list.bullet"), "minimap": ("Minimap", "map"),
        "focus": ("Focus", "eye"), "options": ("Options", "slider.horizontal.3"), "far-titles": ("Titles when zoomed out", "textformat.size.larger"),
        "line-up": ("Line things up", "align.horizontal.left"), "grid": ("Snap to grid", "grid"), "ruler": ("Ruler", "ruler"),
        "ring": ("Quick ring", "circle.circle"),
    ]

    static func title(_ id: String) -> String { names[id]?.title ?? BoardTool(rawValue: id)?.title ?? id }
    static func symbol(_ id: String) -> String { names[id]?.symbol ?? BoardTool(rawValue: id)?.symbol ?? "circle" }
}

extension BoardController {
    /// One of the top bar's buttons; nil when this board has no use for it (no paper, read only).
    func barButton(_ id: String) -> UIButton? {
        func insert(_ title: String) -> UIButton? {
            guard !readOnly, let c = insertChoices().first(where: { $0.title.hasPrefix(title) }) else { return nil }
            return extraButton(c.symbol, BoardBarLayout.title(id)) { c.run() }
        }
        switch id {
        case "undo": return readOnly ? nil : bar.icon("arrow.uturn.backward", "Undo") { [weak self] in self?.undo() }
        case "redo": return readOnly ? nil : bar.icon("arrow.uturn.forward", "Redo") { [weak self] in self?.redo() }
        case "record": return recordButton()
        case "read": return readAloudButton()
        case "sit": return sheetBarButtons().first { $0.accessibilityIdentifier == "sit-it" }
        case "markscheme": return sheetBarButtons().first { $0.accessibilityIdentifier == "board-ms" }
        case "syllabus": return readingBarButtons().first
        case "booklet": return bookletBarButtons().first
        case "tutor": return readOnly ? nil : tutorButton()
        case "tools":
            let b = extraButton("flask", "Tools") { [weak self] in self?.toggleToolPanel() }
            b.tintColor = toolPanel != nil ? .tintColor : .label
            return b
        case "link": return readOnly ? nil : linkBarButtons().first { $0.accessibilityIdentifier != "board.links.menu" }
        case "links": return linkBarButtons().first { $0.accessibilityIdentifier == "board.links.menu" }
        case "image": return insert("Image")
        case "pdf": return insert("PDF printout")
        case "card": return insert("Card")
        case "section": return insert("Section")
        case "arrow": return insert("Arrow")
        case "mindmap": return insert("Mind map")
        case "board": return insert("Board")
        case "scan": return insert("Scan a handout")
        case "question": return insert("Mark as question")
        case "cards": return insert("Picture cards")
        case "blank": return insert("Blank out")
        case "newpage": return insert("New page")
        case "contents": return extraButton("list.bullet", "Contents", tinted: contentsList != nil) { [weak self] in self?.toggleBoardContents() }
        case "focus":
            let b = extraButton("eye", "Focus", tinted: focused.on) { [weak self] in self?.toggleFocus() }
            b.accessibilityIdentifier = "focus-btn"
            return b
        case "options":
            let b = extraButton("slider.horizontal.3", "Options") {}
            b.accessibilityIdentifier = "view-options"
            b.menu = wayMenu()
            b.showsMenuAsPrimaryAction = true
            return b
        case "minimap", "far-titles", "line-up", "grid": return BoardWay(rawValue: id).flatMap(wayButton)
        case "cards-panel":
            return readOnly ? nil : extraButton("rectangle.stack", "Cards", tinted: cards.list != nil) { [weak self] in self?.toggleCardsList() }
        case "ruler":
            return readOnly ? nil : extraButton("ruler", "Ruler", tinted: canvas.isRulerActive) { [weak self] in
                self?.toggleRuler()
                self?.refreshExtraButtons()
            }
        case "ring":
            return readOnly ? nil : extraButton("circle.circle", "Quick ring", tinted: QuickRingPrefs.on) { [weak self] in
                QuickRingPrefs.on.toggle()
                self?.quickRingChanged()
                self?.refreshExtraButtons()
            }
        default: return nil
        }
    }

    /// The buttons that aren't on the bar as rows of the menu. Undo and Redo, the page and the zoom are left to who asks; Insert's and
    /// View's own are in those rows.
    func menuItems(_ ids: [String]) -> [UIMenuElement] {
        ids.filter { !["undo", "redo", "page", "zoom"].contains($0) && !BarLayout.elsewhere.contains($0) }.compactMap { id in
            barButton(id).flatMap { menuElement(for: $0, named: ["tools", "link", "links"].contains(id) ? BoardBarLayout.title(id) : nil) }
        }
    }

    /// The bar's ⋯: what isn't on the bar (by his layout, or for want of room), the board's own menu, Edit toolbar.
    func moreMenu() -> UIMenu {
        UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in
            guard let self else { return done([]) }
            let layout = BoardBarLayout.shared.now, away = self.bar.overflow + layout.top.off
            var out: [UIMenuElement] = []
            let steps = [("undo", "Undo", #selector(BoardController.undo)), ("redo", "Redo", #selector(BoardController.redo))]
            for (id, title, act) in steps where away.contains(id) && !self.readOnly {
                out.append(UIAction(title: title, image: UIImage(systemName: BoardBarLayout.symbol(id))) { [weak self] _ in _ = self?.perform(act) })
            }
            // at a question of the bank the page and the zoom make way for the question
            if away.contains("page") || self.run != nil, !self.pdfs.isEmpty {
                out.append(UIMenu(title: self.pageLabel.isEmpty ? "Pages" : self.pageLabel, image: UIImage(systemName: "doc.text"), children: self.pageMenu().children))
            }
            if away.contains("zoom") || self.run != nil {
                out.append(UIMenu(title: "Zoom \(Int((self.canvas.zoomScale * 100).rounded()))%", image: UIImage(systemName: "plus.magnifyingglass"),
                                  children: self.zoomMenu().children))
            }
            out += self.menuItems(away)
            let tools = layout.draw.off.compactMap(BoardTool.init(rawValue:))
            if !tools.isEmpty, !self.readOnly {
                out.append(UIMenu(title: "More drawing tools", image: UIImage(systemName: "pencil.tip.crop.circle"), children: tools.map { t in
                    UIAction(title: t.title, image: UIImage(systemName: t.symbol)) { [weak self] _ in self?.selectTool(t) }
                }))
            }
            // (as on the laptop: a board's ⋯ › Today's page beside)
            if let page = self.dayPageAction() { out.append(page) }
            out.append(self.editBarAction())
            done([UIMenu(options: .displayInline, children: out)] + self.boardMenu().children)
        }])
    }

    /// Today's page to write on beside the board (over it on an iPhone); nil where a board has no room of its own for it.
    func dayPageAction() -> UIAction? {
        guard split?.makeScreen != nil else { return nil }
        let a = UIAction(title: Device.isPhone ? "Today’s page" : "Today’s page beside", image: UIImage(systemName: SideScreen.dayPage.symbol)) { [weak self] _ in self?.split?.showDayPage() }
        a.accessibilityIdentifier = "board-day-page"
        return a
    }

    func editBarAction() -> UIAction {
        let a = UIAction(title: "Edit toolbar…", image: UIImage(systemName: "slider.horizontal.3")) { [weak self] _ in self?.editBar() }
        a.accessibilityIdentifier = "board-edit-toolbar"
        return a
    }

    /// Where a popover of the bar points when its own button isn't there: under the bar's end.
    var barEnd: CGRect { CGRect(x: view.bounds.maxX - 48, y: bar.frame.maxY - 4, width: 1, height: 1) }
}

extension BoardBar {
    @objc func layoutEdited() { refresh() }

    /// The width changed (turned, a pane beside): what fits is worked out again.
    func fit() {
        if !compact, abs(bounds.width - fitted) > 0.5 { refresh() }
    }

    func pill(_ id: String, _ b: BoardController) -> UIButton? {
        switch id {
        case "page":
            guard !b.pdfs.isEmpty else { return nil }
            pagePill.menu = b.pageMenu()
            return pagePill
        case "zoom":
            zoomPill.menu = b.zoomMenu()
            return zoomPill
        default: return nil
        }
    }

    /// The top row's buttons, as he laid them out, up to where the bar is full: the board's name keeps some room, and what doesn't fit
    /// is in the menu until the bar is wider.
    func fillTrail(_ trail: UIStackView, lead: UIView, _ b: BoardController) {
        fitted = bounds.width
        overflow = []
        func width(_ v: UIView) -> CGFloat { v.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width }
        // tight (a pane beside): "Draw ▾" stands in for the name and the switch, and the pills are in the row under it
        let short = tight && !b.readOnly, solving = b.run != nil
        let row = bounds.width - safeAreaInsets.left - safeAreaInsets.right - 16
        var room = folded
            // the tools and colours are in this row too
            ? min(CGFloat(BarLayout.room(row: Double(row), lead: Double(width(lead)))), bounds.width * 0.42)
            : CGFloat(BarLayout.room(row: Double(row), lead: Double(width(lead)), name: !solving && !short,
                                     modes: b.readOnly ? nil : Double(short ? 84 : width(modePill))))
        for x in b.snipBarButtons() + (solving && !b.readOnly ? [roomButton(b)].compactMap { $0 } : []) {
            trail.addArrangedSubview(x)
            room -= width(x)
        }
        var made: [(id: String, view: UIButton)] = []
        for id in BoardBarLayout.shared.now.top.on {
            if id == "page" || id == "zoom" {
                if !solving, !tight, !folded, !b.readOnly, let p = pill(id, b) { updatePills(); made.append((id, p)) }
            } else if let x = b.barButton(id) {
                made.append((id, holdMenu(x, id, b)))
            }
        }
        trailRoom = Double(room)
        trailWidths = made.map { ($0.id, pillWidth($0.id) ?? Double(width($0.view))) }
        let n = bounds.width > 1 ? BarLayout.fitting(trailWidths.map(\.width), room: trailRoom) : made.count
        for m in made.prefix(n) { trail.addArrangedSubview(m.view) }
        overflow = made.dropFirst(n).map(\.id)
    }

    /// The page or zoom pill's width by its words (nil: another button). The zoom counts as 100% at least, so pinching moves nothing.
    private func pillWidth(_ id: String) -> Double? {
        func words(_ s: String) -> Double {
            let font = UIFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            return Double((s as NSString).size(withAttributes: [.font: font]).width.rounded(.up)) + 20 // (the pill's own insets)
        }
        switch id {
        case "page": return words(pagePill.configuration?.title ?? "—")
        case "zoom": return max(words("100%"), words(zoomPill.configuration?.title ?? ""))
        default: return nil
        }
    }

    /// The page pill's words changed: "—" as the board opens, then "p. 3 of 24", with the printout's name before it when there are
    /// several. The row is built again only when that changes what fits: left alone, the longer words would take the board name's room.
    func fitPills() {
        guard !compact, !folded, !tight, bounds.width > 1, trailWidths.contains(where: { $0.id == "page" || $0.id == "zoom" }) else { return }
        let now = trailWidths.map { pillWidth($0.id) ?? $0.width }
        if BarLayout.fitting(now, room: trailRoom) != trailWidths.count - overflow.count { refresh() }
    }

    /// Touch and hold a button: move it to the menu, or edit the toolbar. Those with a menu or a hold of their own keep it.
    private func holdMenu(_ x: UIButton, _ id: String, _ b: BoardController) -> UIButton {
        guard x.menu == nil, !(x is TutorHoldButton) else { return x }
        x.menu = UIMenu(title: BoardBarLayout.title(id), children: [
            UIAction(title: "Move to the menu", image: UIImage(systemName: "ellipsis.circle")) { _ in BoardBarLayout.shared.now.top.set(id, on: false) },
            b.editBarAction(),
        ])
        return x
    }
}

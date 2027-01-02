import UIKit
import PencilKit
import NexusCore

/// The board's bar (the redesign's Option B): a top row with the way back, where the board is, the tools, undo and redo, the
/// background and the board menu; under it a tool row with what the current tool needs (colours, widths, pen type, eraser kind,
/// shapes, Insert space's choice) and, on the right, the selected item's actions, the page, the zoom and the ruler.
final class BoardBar: UIView {
    static let topHeight: CGFloat = 52
    static let rowHeight: CGFloat = 44
    static var height: CGFloat { topHeight + rowHeight }
    /// This bar's height under the safe area: a third row (the tools) when it is narrow; one row less when it is folded.
    /// On an upright iPhone the tools float at the foot of the board instead (PhoneToolPill.swift): the bar is its top row only.
    var height: CGFloat { pill ? BoardBar.topHeight : BoardBar.topHeight + (compact ? BoardBar.rowHeight : 0) + (folded ? 0 : BoardBar.rowHeight) }
    /// The iPhone's tools pill instead of the bar's tool rows: an iPhone's narrow bar.
    var pill: Bool { compact && Device.isPhone }
    /// The iPhone's tools at the foot of the board, and the tool's sheet (PhoneToolPill.swift).
    let phonePill = PhoneToolPill()
    override var isHidden: Bool { didSet { phonePill.syncShown() } }
    override var alpha: CGFloat { didSet { phonePill.syncShown() } }
    /// The row under the top one is shown (the new look's A) or tucked into the top bar (B). Remembered (BoardBar+Modes.swift).
    /// Folded only when wide: a narrow bar (an iPhone, a narrow pane) always shows its rows.
    var folded: Bool { !compact && UserDefaults.standard.bool(forKey: BoardBar.foldedKey) }
    /// What the row under the top one holds: Draw (the tools, colours and sizes), Insert or View. Each board opens on Draw.
    var mode = BarMode.draw
    /// The Draw | Insert | View switch in the top row.
    let modePill = ModePill()
    lazy var toolRowHeight = toolRow.heightAnchor.constraint(equalToConstant: BoardBar.rowHeight)
    /// Narrow (an iPhone, or a narrow pane on the iPad): the tools get their own row, the rest goes in the ⋯ menu.
    var compact = false {
        didSet {
            guard compact != oldValue else { return }
            middleHeight.constant = compact && !pill ? BoardBar.rowHeight : 0
            toolRowHeight.constant = folded || pill ? 0 : BoardBar.rowHeight
            refresh()
        }
    }
    private lazy var middleHeight = middleRow.heightAnchor.constraint(equalToConstant: 0)
    /// Wide but not wide enough for everything in one top row (a board beside a second pane, the markscheme or a clean PDF):
    /// the page and zoom pills move to the right of the row under it, and "Draw ▾" stands in for the name and the switch.
    var tight = false { didSet { if tight != oldValue { refresh() } } }
    /// room for the tabs' button too (the sidebar closed); narrower, it is only in the board's menu
    var roomy = false { didSet { if roomy != oldValue { refresh() } } }
    static let roomyWidth: CGFloat = 1000
    static let tightWidth: CGFloat = 780 // under a portrait iPad (820, 834), over a board beside a pane (about 700)

    weak var board: BoardController?
    var dark = false { didSet { if dark != oldValue { refresh() } } }

    private let back = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    let topRow = UIStackView()
    /// The tools' own row on a narrow screen (an iPhone, a narrow pane): BoardBar+Compact.swift.
    let middleRow = UIStackView()
    let toolRow = UIStackView()
    let toolsScroll = UIScrollView()
    let toolsStack = UIStackView()
    let rowScroll = UIScrollView()
    let rowStack = UIStackView()
    let rightStack = UIStackView()
    let titleButton = BarButton(type: .system)
    let pagePill = BarButton(type: .system)
    let zoomPill = BarButton(type: .system)
    /// The buttons with no room on the bar at this width: in the menu for now (BoardBar+Layout.swift).
    var overflow: [String] = []
    /// The width the top row was last built for.
    var fitted: CGFloat = 0
    /// What the top row's buttons were given and took when it was last built, those in the menu too (BoardBar+Layout.swift).
    var trailRoom = 0.0
    var trailWidths: [(id: String, width: Double)] = []
    /// The last page place worked out for the page arrows (BoardBar+Modes pageArrows): board, when, "3 of 12"
    static var placeCache: (path: String, at: Date, place: (at: Int, of: Int)?)?
    private let line = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        back.translatesAutoresizingMaskIntoConstraints = false
        addSubview(back)
        line.backgroundColor = Kit.ui.line
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)

        for s in [topRow, middleRow, toolRow] {
            s.axis = .horizontal
            s.alignment = .center
            s.spacing = 4
            s.translatesAutoresizingMaskIntoConstraints = false
            addSubview(s)
        }
        toolsStack.axis = .horizontal
        toolsStack.spacing = 2
        toolsStack.alignment = .center
        toolsStack.translatesAutoresizingMaskIntoConstraints = false
        toolsScroll.showsHorizontalScrollIndicator = false
        toolsScroll.addSubview(toolsStack)
        rowStack.axis = .horizontal
        rowStack.spacing = 6
        rowStack.alignment = .center
        rowStack.translatesAutoresizingMaskIntoConstraints = false
        rowScroll.showsHorizontalScrollIndicator = false
        rowScroll.addSubview(rowStack)
        rightStack.axis = .horizontal
        rightStack.spacing = 6
        rightStack.alignment = .center

        titleButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        titleButton.titleLabel?.lineBreakMode = .byTruncatingMiddle
        titleButton.contentHorizontalAlignment = .leading
        titleButton.tintColor = .label
        titleButton.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        titleButton.setContentHuggingPriority(.init(200), for: .horizontal)
        titleButton.showsMenuAsPrimaryAction = true
        titleButton.accessibilityIdentifier = "board-title"

        for p in [pagePill, zoomPill] {
            var c = UIButton.Configuration.gray()
            c.cornerStyle = .capsule
            c.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10)
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var outgoing = incoming
                outgoing.font = UIFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
                return outgoing
            }
            p.configuration = c
            p.showsMenuAsPrimaryAction = true
        }

        NSLayoutConstraint.activate([
            back.leadingAnchor.constraint(equalTo: leadingAnchor),
            back.trailingAnchor.constraint(equalTo: trailingAnchor),
            back.topAnchor.constraint(equalTo: topAnchor),
            back.bottomAnchor.constraint(equalTo: bottomAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.bottomAnchor.constraint(equalTo: bottomAnchor),
            line.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
            topRow.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 8),
            topRow.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -8),
            topRow.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
            topRow.heightAnchor.constraint(equalToConstant: BoardBar.topHeight),
            toolRow.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 12),
            toolRow.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -12),
            middleRow.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 8),
            middleRow.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -8),
            middleRow.topAnchor.constraint(equalTo: topRow.bottomAnchor),
            middleHeight,
            toolRow.topAnchor.constraint(equalTo: middleRow.bottomAnchor),
            toolRowHeight,
            toolsStack.leadingAnchor.constraint(equalTo: toolsScroll.contentLayoutGuide.leadingAnchor),
            toolsStack.trailingAnchor.constraint(equalTo: toolsScroll.contentLayoutGuide.trailingAnchor),
            toolsStack.topAnchor.constraint(equalTo: toolsScroll.contentLayoutGuide.topAnchor),
            toolsStack.bottomAnchor.constraint(equalTo: toolsScroll.contentLayoutGuide.bottomAnchor),
            toolsStack.heightAnchor.constraint(equalTo: toolsScroll.frameLayoutGuide.heightAnchor),
            toolsScroll.heightAnchor.constraint(equalToConstant: 44),
            rowStack.leadingAnchor.constraint(equalTo: rowScroll.contentLayoutGuide.leadingAnchor),
            rowStack.trailingAnchor.constraint(equalTo: rowScroll.contentLayoutGuide.trailingAnchor),
            rowStack.topAnchor.constraint(equalTo: rowScroll.contentLayoutGuide.topAnchor),
            rowStack.bottomAnchor.constraint(equalTo: rowScroll.contentLayoutGuide.bottomAnchor),
            rowStack.heightAnchor.constraint(equalTo: rowScroll.frameLayoutGuide.heightAnchor),
            rowScroll.heightAnchor.constraint(equalToConstant: 40),
        ])
        // the tools take the room they need, shrinking (and scrolling) only when the bar is narrow
        let toolsWidth = toolsScroll.widthAnchor.constraint(equalTo: toolsStack.widthAnchor)
        toolsWidth.priority = .init(740)
        toolsWidth.isActive = true
        toolsScroll.setContentCompressionResistancePriority(.init(300), for: .horizontal)
        let rowWidth = rowScroll.widthAnchor.constraint(equalTo: rowStack.widthAnchor)
        rowWidth.priority = .init(740)
        rowWidth.isActive = true
        rowScroll.setContentCompressionResistancePriority(.init(300), for: .horizontal)
        rowScroll.setContentHuggingPriority(.init(260), for: .horizontal)
        setUpModes() // BoardBar+Modes.swift: the switch, swiping the bar to fold it
        NotificationCenter.default.addObserver(self, selector: #selector(layoutEdited), name: BoardBarLayout.changed, object: nil)
        phonePill.bar = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: building

    func icon(_ symbol: String, _ label: String, selected: Bool = false, size: CGFloat = 17, action: @escaping () -> Void) -> UIButton {
        var c = UIButton.Configuration.plain()
        c.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .regular))
        c.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 9, bottom: 8, trailing: 9)
        c.background.cornerRadius = Kit.controlRadius
        // the kit: a picked tool rests on a tone, in ink, not on the accent's tint
        if selected { c.background.backgroundColor = Kit.ui.hover }
        c.baseForegroundColor = Kit.ui.ink
        let b = BarButton(configuration: c, primaryAction: UIAction { _ in action() })
        b.accessibilityLabel = label
        if selected { b.accessibilityTraits.insert(.selected) } // VoiceOver says which tool is on
        b.toolTip = label
        b.tintColor = .label
        return b
    }

    func menuButton(_ symbol: String, _ label: String, _ menu: UIMenu) -> UIButton {
        var c = UIButton.Configuration.plain()
        c.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .regular))
        c.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 9, bottom: 8, trailing: 9)
        let b = BarButton(configuration: c)
        b.menu = menu
        b.showsMenuAsPrimaryAction = true
        b.accessibilityLabel = label
        b.toolTip = label
        b.tintColor = .label
        return b
    }

    func spacer() -> UIView {
        let v = UIView()
        v.setContentHuggingPriority(.init(1), for: .horizontal)
        v.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        return v
    }

    func divider() -> UIView {
        let v = UIView()
        v.backgroundColor = .separator
        v.translatesAutoresizingMaskIntoConstraints = false
        v.widthAnchor.constraint(equalToConstant: 1).isActive = true
        v.heightAnchor.constraint(equalToConstant: 22).isActive = true
        return v
    }

    func colorDot(_ hex: String, selected: Bool, action: @escaping () -> Void, edit: @escaping () -> Void) -> UIView {
        let b = BarButton(type: .custom)
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(equalToConstant: 30).isActive = true
        b.heightAnchor.constraint(equalToConstant: 30).isActive = true
        let dot = UIView(frame: CGRect(x: 5, y: 5, width: 20, height: 20))
        dot.isUserInteractionEnabled = false
        // On a dark board, show the colour the ink will show (PencilKit draws black as white there); the stored colour stays the light one.
        let c = InkConvert.color(hex)
        dot.backgroundColor = dark ? PKInkingTool.convertColor(c, from: .light, to: .dark) : c
        dot.layer.cornerRadius = 10
        dot.layer.borderWidth = 1
        dot.layer.borderColor = UIColor.label.withAlphaComponent(0.15).cgColor
        b.addSubview(dot)
        if selected {
            b.layer.cornerRadius = 15
            b.layer.borderWidth = 2
            b.layer.borderColor = UIColor.tintColor.cgColor
        }
        b.addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
        let hold = UILongPressGestureRecognizer(target: nil, action: nil)
        hold.addTarget(HoldTarget.shared, action: #selector(HoldTarget.fire(_:)))
        HoldTarget.shared.actions[ObjectIdentifier(hold)] = edit
        b.addGestureRecognizer(hold)
        b.accessibilityLabel = "Colour"
        b.accessibilityValue = hex + (selected ? ", picked" : "")
        b.accessibilityHint = "Touch and hold to change this colour"
        return b
    }

    func widthDot(_ size: CGFloat, selected: Bool, name: String = "Width", hold: (() -> Void)? = nil, action: @escaping () -> Void) -> UIView {
        var c = selected ? UIButton.Configuration.tinted() : UIButton.Configuration.plain()
        c.cornerStyle = .capsule
        let b = BarButton(configuration: c, primaryAction: UIAction { _ in action() })
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(equalToConstant: 32).isActive = true
        b.heightAnchor.constraint(equalToConstant: 32).isActive = true
        let d = min(18, max(3, size))
        let dot = UIView(frame: CGRect(x: 16 - d / 2, y: 16 - d / 2, width: d, height: d))
        dot.isUserInteractionEnabled = false
        dot.backgroundColor = .label
        dot.layer.cornerRadius = d / 2
        b.addSubview(dot)
        b.accessibilityLabel = name
        b.accessibilityValue = selected ? "Picked" : nil
        if let hold {
            // touch and hold a size to change its width (BoardController+PenExtras.swift)
            let g = UILongPressGestureRecognizer(target: nil, action: nil)
            g.addTarget(HoldTarget.shared, action: #selector(HoldTarget.fire(_:)))
            HoldTarget.shared.actions[ObjectIdentifier(g)] = hold
            b.addGestureRecognizer(g)
            b.accessibilityHint = "Touch and hold to change this size"
        }
        return b
    }

    func label(_ text: String) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = .nx(13)
        l.textColor = Kit.ui.muted
        return l
    }

    func textButton(_ title: String, _ symbol: String?, action: @escaping () -> Void) -> UIButton {
        var c = UIButton.Configuration.gray()
        c.title = title
        c.image = symbol.flatMap { UIImage(systemName: $0) }
        c.imagePadding = 5
        c.cornerStyle = .capsule
        c.buttonSize = .small
        return BarButton(configuration: c, primaryAction: UIAction { _ in action() })
    }

    /// A pill that shows an option's choice (`show` words it); its menu, titled with the option, picks another.
    private func choice<T: Equatable>(_ option: String, _ choices: [(String, T)], _ current: T, show: ((String) -> String)? = nil,
                                      set: @escaping (T) -> Void) -> UIButton {
        let now = choices.first { $0.1 == current }?.0 ?? choices.first?.0 ?? ""
        var c = UIButton.Configuration.gray()
        c.title = show?(now) ?? now
        c.image = UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold))
        c.imagePlacement = .trailing
        c.imagePadding = 4
        c.cornerStyle = .capsule
        c.buttonSize = .small
        let b = BarButton(configuration: c)
        b.menu = UIMenu(title: option, children: choices.map { name, value in
            UIAction(title: name, state: value == current ? .on : .off) { [weak self] _ in
                set(value)
                self?.refresh()
            }
        })
        b.showsMenuAsPrimaryAction = true
        b.accessibilityLabel = option + ": " + now
        return b
    }

    private func segmented(_ items: [String], selected: Int, action: @escaping (Int) -> Void) -> UISegmentedControl {
        let s = UISegmentedControl(items: items)
        s.selectedSegmentIndex = selected
        s.addAction(UIAction { a in action((a.sender as? UISegmentedControl)?.selectedSegmentIndex ?? 0) }, for: .valueChanged)
        return s
    }

    func clear(_ s: UIStackView) {
        for v in s.arrangedSubviews { s.removeArrangedSubview(v); v.removeFromSuperview() }
    }

    /// A board just made could come up with Draw, Insert, View stretched over the whole top row, Undo and the rest pushed off it,
    /// until something built the bar again (seen in the tutor's UI pictures since Dec 22 2026; why is not known).
    func settle() {
        guard !compact, modePill.window != nil, modePill.bounds.width > 360 else { return }
        refresh()
    }

    /// Builds the rows again from the board's state (a tool, colour or selection changed).
    func refresh() {
        guard let b = board else { return }
        if compact { refreshCompact(b); return } // BoardBar+Compact.swift
        refreshWide(b) // BoardBar+Modes.swift
    }

    func fillToolRow(_ b: BoardController) {
        let tools = BoardTools.shared
        let t = tools.tool
        if t.inks {
            let colors = tools.colors(t), layout = BoardBarLayout.shared.now
            for i in BarLayout.shown(pill ? nil : layout.colors, of: colors.count, picked: tools.colorIndex(t)) {
                let hex = colors[i]
                rowStack.addArrangedSubview(colorDot(hex, selected: tools.colorIndex(t) == i, action: { [weak b] in
                    tools.setColorIndex(t, i)
                    b?.toolChanged()
                }, edit: { [weak b] in b?.editColor(t, i) }))
            }
            rowStack.addArrangedSubview(divider())
            // six widths, Extra fine to Extra bold: the dot grows a step at a time, whatever the tool's sizes
            for i in BarLayout.shown(pill ? nil : layout.sizes, of: BoardTools.widths(t).count, picked: tools.widthIndex(t)) {
                rowStack.addArrangedSubview(widthDot(3 + CGFloat(i) * 3, selected: tools.widthIndex(t) == i, name: BoardTools.widthNames[i],
                                                     hold: { [weak b] in b?.editSize(t, i) }) { [weak b] in
                    tools.setWidthIndex(t, i)
                    b?.toolChanged()
                })
            }
            // take the pen of a stroke on the board (BoardController+PenExtras.swift)
            let copy = icon("eyedropper", "Copy from a stroke", selected: b.copyingStroke, size: 15) { [weak b] in b?.startCopyFromStroke() }
            copy.accessibilityIdentifier = "pen-copy-stroke"
            rowStack.addArrangedSubview(copy)
            if t == .pen || t == .shapes {
                rowStack.addArrangedSubview(divider())
                let kinds = BoardTools.PenKind.allCases.map { k in
                    UIAction(title: k.title, state: tools.penKind == k ? .on : .off) { [weak b] _ in
                        tools.penKind = k
                        b?.toolChanged()
                    }
                }
                var c = UIButton.Configuration.gray()
                c.title = tools.penKind.title
                c.cornerStyle = .capsule
                c.buttonSize = .small
                let k = BarButton(configuration: c)
                k.menu = UIMenu(children: kinds)
                k.showsMenuAsPrimaryAction = true
                rowStack.addArrangedSubview(k)
            }
            if t == .highlighter {
                // a highlight that runs roughly straight is laid straight (BoardController+Tidy.swift)
                rowStack.addArrangedSubview(divider())
                let straight = choice("Highlights", [("Straight lines", true), ("As drawn", false)], BoardTidy.straightOn) { BoardTidy.straightOn = $0 }
                straight.accessibilityIdentifier = "mark-straight"
                rowStack.addArrangedSubview(straight)
            }
            if t == .shapes {
                rowStack.addArrangedSubview(divider())
                rowStack.addArrangedSubview(label("Shapes snap as you draw. Or add one:"))
                for (kind, symbol, name) in [("rect", "rectangle", "Rectangle"), ("ellipse", "circle", "Ellipse"),
                                             ("line", "line.diagonal", "Line"), ("arrow", "arrow.up.right", "Arrow")] {
                    rowStack.addArrangedSubview(icon(symbol, name, size: 15) { [weak b] in b?.insertShape(kind) })
                }
            }
        } else if t == .eraser {
            rowStack.addArrangedSubview(segmented(["Whole strokes", "Part of a stroke"], selected: tools.eraserPixel ? 1 : 0) { [weak b] i in
                tools.eraserPixel = i == 1
                b?.toolChanged()
            })
            if tools.eraserPixel {
                for (i, w) in BoardTools.widths(.eraser).enumerated() {
                    rowStack.addArrangedSubview(widthDot(w / 3, selected: tools.widthIndex(.eraser) == i) { [weak b] in
                        tools.setWidthIndex(.eraser, i)
                        b?.toolChanged()
                    })
                }
            }
            // a quick back-and-forth with the pen over ink takes it away (BoardController+Tidy.swift)
            rowStack.addArrangedSubview(divider())
            let scratch = choice("Scratch out with the pen", [("Scratch out: on", true), ("Scratch out: off", false)], BoardTidy.scratchOn) {
                BoardTidy.scratchOn = $0
            }
            scratch.accessibilityIdentifier = "scratch-out"
            rowStack.addArrangedSubview(scratch)
        } else if t == .space {
            rowStack.addArrangedSubview(label(tools.spaceDirection == .follow ? "Drag down or right for room, back to close it." : "Drag down for room, up to close it."))
            // each option a pill showing its choice; its menu names the option and offers the others (defaults as approved)
            rowStack.addArrangedSubview(choice("What moves", [("Everything below", InsertSpace.Moves.everything), ("Only this column", .column)],
                                               tools.spaceMoves) { tools.spaceMoves = $0 })
            rowStack.addArrangedSubview(choice("On a PDF page", [("Open up the page", true), ("Between pages only", false)],
                                               tools.spaceOpensPage) { tools.spaceOpensPage = $0 })
            rowStack.addArrangedSubview(choice("Direction", [("Follow my drag", InsertSpace.Direction.follow), ("Down only", .down)],
                                               tools.spaceDirection) { tools.spaceDirection = $0 })
            rowStack.addArrangedSubview(choice("Size", [("Snap to the background", InsertSpace.Size.snap), ("Free", .free)],
                                               tools.spaceSize) { tools.spaceSize = $0 })
            rowStack.addArrangedSubview(choice("Closing space", [("Stop at content", InsertSpace.Closing.stopAtContent), ("Free", .free)],
                                               tools.spaceClosing, show: { "Closing: " + $0 }) { tools.spaceClosing = $0 })
            rowStack.addArrangedSubview(choice("Tap without dragging", [("Half a screen", InsertSpace.Tap.half), ("Three lines", .threeLines),
                                                                         ("A full screen", .full), ("Nothing", .nothing)],
                                               tools.spaceTap, show: { "Tap: " + $0.lowercased() }) { tools.spaceTap = $0 })
            rowStack.addArrangedSubview(choice("After one use", [("Back to the pen", InsertSpace.After.pen), ("Stay on Insert space", .stay)],
                                               tools.spaceAfter) { tools.spaceAfter = $0 })
        } else if t == .text {
            rowStack.addArrangedSubview(label("Tap where you want to type."))
        } else if t == .lasso {
            let n = b.lassoedCount, m = b.lassoedItemCount
            // what can be done with the pick comes first (it was pushed off the row's end by colours that had nothing to change)
            if m > 0, !b.readOnly {
                // blocks and the tutor's writing in the pick: the board holds it, so its Delete is here (PencilKit's menu is gone)
                let delete = textButton("Delete", "trash") { [weak b] in b?.deleteLassoed() }
                delete.accessibilityIdentifier = "lasso-delete"
                rowStack.addArrangedSubview(delete)
                if b.lassoedToSetOut.count > 1 { rowStack.addArrangedSubview(setOutButton(b)) } // BoardController+CardMove.swift
            }
            if n + m > 0, !b.readOnly {
                let round = textButton("Section", "square.dashed") { [weak b] in b?.sectionRoundPick() } // BoardController+SectionTools.swift
                round.accessibilityIdentifier = "lasso-section"
                round.accessibilityHint = "Puts a section round what is picked"
                rowStack.addArrangedSubview(round)
            }
            if n > 0, !b.readOnly {
                let red = textButton("Mark with Red pen", "pencil.and.outline") { [weak b] in b?.redPenLassoed() } // BoardController+RedPen.swift
                red.accessibilityIdentifier = "lasso-redpen"
                red.accessibilityHint = "Claude marks this answer against the markscheme"
                rowStack.addArrangedSubview(red)
                // with the Select tool a touch and hold on ink is PencilKit's (its colour menu), so attaching lives here
                let attached = b.lassoedMark() != nil
                let attach = textButton(attached ? "Detach from text" : "Attach to text", attached ? "link.badge.plus" : "link") { [weak b] in
                    b?.attachLassoed()
                }
                attach.accessibilityIdentifier = "lasso-attach"
                rowStack.addArrangedSubview(attach)
                // Change the selection: a colour or a size restyles the lassoed ink (BoardController+PenExtras.swift)
                for (i, hex) in tools.colors(.pen).enumerated() {
                    let dot = colorDot(hex, selected: false, action: { [weak b] in b?.restyleLassoed(color: hex) }, edit: { [weak b] in b?.editColor(.pen, i) })
                    dot.accessibilityLabel = "Change to this colour"
                    rowStack.addArrangedSubview(dot)
                }
                rowStack.addArrangedSubview(divider())
                for i in BoardTools.widths(.pen).indices {
                    let dot = widthDot(3 + CGFloat(i) * 3, selected: false, name: "Change to " + BoardTools.widthNames[i]) { [weak b] in b?.restyleLassoed(step: i) }
                    rowStack.addArrangedSubview(dot)
                }
            }
            let picked = PenExtras.pickedText(strokes: n, items: m) ?? ""
            var words = "Circle ink, typed words or the tutor's writing to move it, recolour it or attach it to words."
            if m > 0 {
                words = picked + ": drag the box to move them together, or Delete." + (n > 0 ? " A colour or size changes the ink." : "")
            } else if n > 0 {
                words = picked + ": tap a colour or size to change them, or attach them to the words beside them."
            }
            let hint = label(words)
            hint.accessibilityIdentifier = "lasso-hint"
            rowStack.addArrangedSubview(hint)
        } else if t == .hand {
            rowStack.addArrangedSubview(label(Device.isPhone ? "Your finger scrolls and picks things; nothing is drawn." : "The Pencil scrolls and picks things; nothing is drawn."))
        }
    }

    /// The page and zoom pills (they change while scrolling, so they're kept apart from the rest).
    func updatePills() {
        guard let b = board else { return }
        pagePill.configuration?.title = b.pageLabel.isEmpty ? "—" : b.pageLabel
        zoomPill.configuration?.title = "\(Int((b.canvas.zoomScale * 100).rounded()))%"
    }
}

/// Long-press targets for the colour dots (UIButton keeps a closure only for its primary action).
final class HoldTarget: NSObject {
    static let shared = HoldTarget()
    var actions: [ObjectIdentifier: () -> Void] = [:]

    @objc func fire(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began else { return }
        actions[ObjectIdentifier(g)]?()
    }
}

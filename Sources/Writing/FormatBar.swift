import UIKit
import NexusCore

/// The formatting row over the keyboard (at the bottom of the screen with a keyboard attached), by use:
/// Style | Bold, Italic, Underline, Strike, Highlight | Bullets, Numbers, Checklist, Link | Font, Size, Colour, Background |
/// Superscript, Subscript, H₂O, Code | Spanish, Review, Drafts, … (the block's menu), then the word count and Done (the Writing view
/// has those in its top bar). What is on at the caret is lit, as the rich-text page reports it (the earlier editor doesn't say).
final class FormatBar: UIInputView {
    weak var session: WritingSession?
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private var styleButton = UIButton(type: .system)
    private var countLabel = UILabel()
    /// The buttons that light up, by the name the page gives the mark (RichEditor.State.marks) or list.
    private var markButtons: [String: UIButton] = [:]
    private var listButtons: [String: UIButton] = [:]
    private let highlightKey = "highlight"
    private let linkKey = "link"
    /// á é í ó ú ñ ü ¿ ¡, shown for a Spanish block.
    private let accentStack = UIStackView()
    /// A solid backing: on iPadOS 26 a `.keyboard` input view draws nothing behind its buttons, so the board showed through.
    private let backdrop = UIView()
    private let hairline = UIView()

    init(session: WritingSession) {
        self.session = session
        super.init(frame: CGRect(x: 0, y: 0, width: 800, height: 50), inputViewStyle: .keyboard)
        autoresizingMask = [.flexibleWidth]
        backdrop.backgroundColor = Kit.ui.rests
        backdrop.translatesAutoresizingMaskIntoConstraints = false
        hairline.backgroundColor = Kit.ui.line
        hairline.translatesAutoresizingMaskIntoConstraints = false
        addSubview(backdrop)
        addSubview(hairline)
        scroll.showsHorizontalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .horizontal
        stack.spacing = 2
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            backdrop.leadingAnchor.constraint(equalTo: leadingAnchor),
            backdrop.trailingAnchor.constraint(equalTo: trailingAnchor),
            backdrop.topAnchor.constraint(equalTo: topAnchor),
            backdrop.bottomAnchor.constraint(equalTo: bottomAnchor),
            hairline.leadingAnchor.constraint(equalTo: leadingAnchor),
            hairline.trailingAnchor.constraint(equalTo: trailingAnchor),
            hairline.topAnchor.constraint(equalTo: topAnchor),
            hairline.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
        build()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 50) }

    private func button(_ symbol: String, _ label: String, action: String? = nil, menu: UIMenu? = nil) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: symbol)
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 17, weight: .regular)
        config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4)
        let b = UIButton(configuration: config)
        b.widthAnchor.constraint(greaterThanOrEqualToConstant: 41).isActive = true
        b.configurationUpdateHandler = Self.lit
        b.accessibilityLabel = label
        b.toolTip = label
        if let menu {
            b.menu = menu
            b.showsMenuAsPrimaryAction = true
        } else if let action {
            b.addAction(UIAction { [weak self] _ in self?.session?.perform(action) }, for: .touchUpInside)
        }
        return b
    }

    /// A button's colours: the text colour, or the accent on its wash when it is on.
    private static func lit(_ b: UIButton) {
        var c = b.configuration
        c?.baseForegroundColor = b.isSelected ? Kit.ui.accent : Kit.ui.ink
        c?.background.backgroundColor = b.isSelected ? WritingKit.wash : .clear
        c?.background.cornerRadius = Kit.chipRadius
        b.configuration = c
    }

    /// H₂O: chemistry as you type on or off on this iPad (lit when on), as on the laptop's text bar.
    private lazy var chemButton: UIButton = {
        var config = UIButton.Configuration.plain()
        config.attributedTitle = AttributedString("H₂O", attributes: AttributeContainer([.font: UIFont.nx(14, .semibold)]))
        config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8)
        let b = UIButton(configuration: config)
        b.changesSelectionAsPrimaryAction = false
        b.accessibilityLabel = "Chemistry as you type"
        b.accessibilityIdentifier = "format-chemauto"
        b.toolTip = "Chemistry as you type: H2O, SO42- and Fe3+ written properly when a word ends"
        // (nearly always on, so its colour says so and no wash: it was the loudest thing in the bar)
        b.configurationUpdateHandler = { b in
            Self.lit(b)
            b.configuration?.background.backgroundColor = .clear
        }
        b.addAction(UIAction { [weak self] _ in self?.session?.perform("chemauto") }, for: .touchUpInside)
        b.isSelected = WritingSession.chemAuto
        return b
    }()

    /// Link: the selection or the word at the caret, else it asks for the address (⌘K keeps typing `[]()`).
    private func linkButton() -> UIButton {
        let b = button("link", "Link")
        b.addAction(UIAction { [weak self] _ in self?.session?.linkFromBar() }, for: .touchUpInside)
        return b
    }

    private func divider() -> UIView {
        let v = UIView()
        v.backgroundColor = Kit.ui.line
        v.translatesAutoresizingMaskIntoConstraints = false
        v.widthAnchor.constraint(equalToConstant: 1).isActive = true
        v.heightAnchor.constraint(equalToConstant: 22).isActive = true
        let wrap = UIView()
        wrap.translatesAutoresizingMaskIntoConstraints = false
        wrap.addSubview(v)
        NSLayoutConstraint.activate([
            wrap.widthAnchor.constraint(equalToConstant: 13),
            wrap.heightAnchor.constraint(equalToConstant: 30),
            v.centerXAnchor.constraint(equalTo: wrap.centerXAnchor),
            v.centerYAnchor.constraint(equalTo: wrap.centerYAnchor),
        ])
        return wrap
    }

    private func buildAccents() {
        accentStack.axis = .horizontal
        accentStack.spacing = 0
        for ch in Accents.spanishRow {
            var c = UIButton.Configuration.plain()
            c.title = ch
            c.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 7, bottom: 4, trailing: 7)
            c.titleTextAttributesTransformer = WritingKit.font(18)
            c.baseForegroundColor = Kit.ui.ink
            let b = UIButton(configuration: c, primaryAction: UIAction { [weak self] _ in self?.session?.insert(ch) })
            b.accessibilityLabel = "Type \(ch)"
            accentStack.addArrangedSubview(b)
        }
        accentStack.isHidden = true
    }

    private func build() {
        buildAccents()
        var config = UIButton.Configuration.plain()
        config.title = "Body"
        config.titleTextAttributesTransformer = WritingKit.font(15, .medium)
        config.baseForegroundColor = Kit.ui.ink
        config.image = UIImage(systemName: "chevron.down")
        config.imagePlacement = .trailing
        config.imagePadding = 4
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        styleButton = UIButton(configuration: config)
        styleButton.showsMenuAsPrimaryAction = true
        styleButton.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in done(self?.styleItems() ?? []) }])
        styleButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 110).isActive = true

        markButtons = [
            "b": button("bold", "Bold", action: "bold"),
            "i": button("italic", "Italic", action: "italic"),
            "u": button("underline", "Underline", action: "underline"),
            "s": button("strikethrough", "Strikethrough", action: "strike"),
            highlightKey: button("highlighter", "Highlight", menu: highlightMenu()),
            linkKey: linkButton(),
            "sup": button("textformat.superscript", "Superscript", action: "sup"),
            "sub": button("textformat.subscript", "Subscript", action: "sub"),
            "code": button("chevron.left.forwardslash.chevron.right", "Code", action: "code"),
        ]
        listButtons = [
            "bullet": button("list.bullet", "Bulleted list", action: "bullets"),
            "number": button("list.number", "Numbered list", action: "numbers"),
            "check": button("checklist", "Checklist", action: "checklist"),
        ]
        func marks(_ keys: String...) -> [UIView] { keys.compactMap { markButtons[$0] } }
        func lists(_ keys: String...) -> [UIView] { keys.compactMap { listButtons[$0] } }

        let more = button("ellipsis.circle", "More", menu: deferred { [weak self] in self?.moreItems() ?? [] })
        var views: [UIView] = [styleButton, divider()]
        views += marks("b", "i", "u", "s", highlightKey)
        views.append(divider())
        views += lists("bullet", "number", "check")
        views += marks(linkKey)
        views += [
            divider(),
            button("textformat", "Font", menu: deferred { [weak self] in self?.fontItems() ?? [] }),
            button("textformat.size", "Size", menu: deferred { [weak self] in self?.sizeItems() ?? [] }),
            button("paintpalette", "Colour", menu: colourMenu()),
            button("square.fill.on.square", "Block background", menu: deferred("Block background") { [weak self] in self?.fillItems() ?? [] }),
            divider(),
        ]
        views += marks("sup", "sub")
        views.append(chemButton)
        views += marks("code")
        views += [
            divider(),
            button("globe", "Spanish", menu: deferred { [weak self] in
                guard let s = self?.session, let b = s.board else { return [] }
                return b.spanishMenu(s.id)
            }),
            accentStack,
            button("text.badge.checkmark", "Review", menu: deferred { [weak self] in self?.reviewItems() ?? [] }),
            button("square.on.square", "Drafts", menu: deferred { [weak self] in
                guard let s = self?.session, let b = s.board else { return [] }
                return b.draftMenu(s.id)
            }),
            more,
        ]
        for v in views { stack.addArrangedSubview(v) }
        // the Writing view's top bar has the count and Done
        if session?.fullscreen == true { return }
        stack.setCustomSpacing(8, after: more)
        countLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        countLabel.textColor = Kit.ui.muted
        stack.addArrangedSubview(countLabel)
        var doneConfig = UIButton.Configuration.plain()
        doneConfig.title = "Done"
        doneConfig.titleTextAttributesTransformer = WritingKit.font(15, .semibold)
        doneConfig.baseForegroundColor = Kit.ui.accent
        let done = UIButton(configuration: doneConfig)
        done.addAction(UIAction { [weak self] _ in self?.session?.perform("done") }, for: .touchUpInside)
        stack.addArrangedSubview(done)
    }

    private func deferred(_ title: String = "", _ items: @escaping () -> [UIMenuElement]) -> UIMenu {
        UIMenu(title: title, children: [UIDeferredMenuElement.uncached { done in done(items()) }])
    }

    /// Show where the caret is: its style, marks and list, and the block's word count.
    func refresh() {
        guard let s = session else { return }
        let style = s.currentStyle.label
        if styleButton.configuration?.title != style { styleButton.configuration?.title = style }
        if !s.fullscreen {
            let c = s.countWords
            countLabel.text = [c.practice, c.text].compactMap { $0 }.joined(separator: " · ")
            countLabel.textColor = c.over ? WritingKit.warn : Kit.ui.muted
        }
        let at = s.rich?.state
        for (k, b) in markButtons {
            light(b, k == highlightKey ? at?.highlight != nil : k == linkKey ? at?.link != nil : at?.marks.contains(k) == true)
        }
        for (k, b) in listButtons { light(b, at?.list == k) }
        chemButton.isSelected = WritingSession.chemAuto
        chemButton.accessibilityValue = WritingSession.chemAuto ? "on" : "off"
        let spanish = s.isSpanish
        if accentStack.isHidden == spanish { accentStack.isHidden = !spanish }
    }

    private func light(_ b: UIButton, _ on: Bool) {
        if b.isSelected != on { b.isSelected = on }
    }

    // MARK: menus

    private func styleItems() -> [UIMenuElement] {
        guard let s = session else { return [] }
        let current = s.currentStyle
        let styles: [UIMenuElement] = BlockStyle.allCases.map { st in
            UIAction(title: st.label, state: st == current ? .on : .off) { [weak s] _ in s?.setStyle(st) }
        }
        let id = s.id
        return [UIMenu(options: .displayInline, children: styles),
                UIAction(title: "Edit styles and font…", image: UIImage(systemName: "slider.horizontal.3")) { [weak b = s.board] _ in
                    b?.openStyles(id, style: current)
                }]
    }

    private func swatch(_ c: UIColor) -> UIImage {
        let size = CGSize(width: 18, height: 18)
        return UIGraphicsImageRenderer(size: size).image { _ in
            c.setFill()
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)).fill()
            UIColor(white: 0, alpha: 0.2).setStroke()
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)).stroke()
        }.withRenderingMode(.alwaysOriginal)
    }

    private func highlightMenu() -> UIMenu {
        UIMenu(title: "Highlight", children: BlockLook.highlights.map { h in
            UIAction(title: h.label, image: swatch(h.color)) { [weak self] _ in self?.session?.highlight(h.key) }
        })
    }

    /// Text colour: for the selected words; "Whole block" sets the block's own colour.
    private func colourMenu() -> UIMenu {
        let words = BlockLook.textColors.dropFirst().map { c in
            UIAction(title: c.label, image: swatch(c.color)) { [weak self] _ in self?.session?.textColor(c.key) }
        }
        let block = UIMenu(title: "Whole block", children: [UIDeferredMenuElement.uncached { [weak self] done in
            done(self?.blockColourItems() ?? [])
        }])
        return UIMenu(title: "Text colour", children: [UIMenu(options: .displayInline, children: words), block])
    }

    private func blockColourItems() -> [UIMenuElement] {
        guard let s = session, let it = s.item else { return [] }
        let current = (TextLook.look(it).color ?? TextLook.colors[0].hex).uppercased()
        return TextLook.colors.enumerated().map { i, c in
            UIAction(title: c.label, image: swatch(BlockLook.hex(c.hex)), state: current == c.hex.uppercased() ? .on : .off) { [weak s] _ in
                s?.board?.setBlockLook(s?.id ?? "", "color", i == 0 ? nil : c.hex)
            }
        }
    }

    private func fontItems() -> [UIMenuElement] {
        guard let s = session else { return [] }
        return BlockLook.families.map { f in
            UIAction(title: f.label, state: s.look.family == f.key ? .on : .off) { [weak s] _ in
                s?.board?.setBlockField(s?.id ?? "", "font", f.key == "sans" ? nil : .string(f.key))
            }
        }
    }

    private func sizeItems() -> [UIMenuElement] {
        guard let s = session, let it = s.item else { return [] }
        let current = TextLook.look(it).size ?? TextLook.defaultSize
        return TextLook.sizes.map { z in
            UIAction(title: z.label, state: current == z.px ? .on : .off) { [weak s] _ in
                s?.board?.setBlockLook(s?.id ?? "", "size", String(z.px))
            }
        }
    }

    private func fillItems() -> [UIMenuElement] {
        guard let s = session, let it = s.item else { return [] }
        let current = (TextLook.look(it).fill ?? "").uppercased()
        return TextLook.fills.map { f in
            UIAction(title: f.label, image: f.hex.isEmpty ? UIImage(systemName: "circle.slash") : swatch(BlockLook.hex(f.hex)),
                     state: current == f.hex.uppercased() ? .on : .off) { [weak s] _ in
                s?.board?.setBlockLook(s?.id ?? "", "fill", f.hex.isEmpty ? nil : f.hex)
            }
        }
    }

    private func reviewItems() -> [UIMenuElement] {
        guard let s = session, let b = s.board, let it = s.item else { return [] }
        let id = s.id
        let on = it.json["review"]?.bool ?? false
        let n = s.suggestions.count
        var out: [UIMenuElement] = [
            UIAction(title: "Review mode", subtitle: on ? "Typing suggests changes" : "Typing changes the words", image: UIImage(systemName: "pencil.and.list.clipboard"),
                     state: on ? .on : .off) { [weak b] _ in b?.setBlockField(id, "review", on ? nil : .bool(true)) },
            UIAction(title: n == 1 ? "1 suggestion" : "\(n) suggestions", attributes: .disabled) { _ in },
        ]
        guard n > 0 else { return out }
        out.append(UIMenu(options: .displayInline, children: [
            UIAction(title: "Next suggestion", image: UIImage(systemName: "arrow.down.circle")) { [weak s] _ in s?.nextSuggestion() },
            UIAction(title: "Accept", image: UIImage(systemName: "checkmark")) { [weak s] _ in s?.acceptHere(true) },
            UIAction(title: "Reject", image: UIImage(systemName: "xmark")) { [weak s] _ in s?.acceptHere(false) },
        ]))
        out.append(UIMenu(options: .displayInline, children: [
            UIAction(title: "Accept all", image: UIImage(systemName: "checkmark.circle")) { [weak s] _ in s?.reviewAll(true) },
            UIAction(title: "Reject all", image: UIImage(systemName: "xmark.circle"), attributes: .destructive) { [weak s] _ in s?.reviewAll(false) },
        ]))
        return out
    }

    /// The block's menu, kept short enough to fit above the keyboard: the everyday rows, Fold and Delete at the top, the rest in
    /// Comments, Room and Options submenus.
    private func moreItems() -> [UIMenuElement] {
        guard let s = session, let b = s.board, let it = s.item else { return [] }
        let id = s.id
        let c = LiveMarkdown.count(s.text)
        var out: [UIMenuElement] = []
        out.append(UIAction(title: "Writing view", image: UIImage(systemName: "arrow.up.left.and.arrow.down.right")) { [weak b] _ in b?.openWritingView(id) })
        out.append(UIAction(title: "Find and replace", image: UIImage(systemName: "magnifyingglass")) { [weak b] _ in b?.openFind(id) })
        if it.json["chip"]?.bool == true {
            out.append(UIAction(title: "Unfold", subtitle: "Show the words on the board again", image: UIImage(systemName: "rectangle.expand.vertical")) { [weak b] _ in
                b?.setBlockField(id, "chip", nil)
            })
        } else {
            out.append(UIAction(title: "Fold into a chip", image: UIImage(systemName: "rectangle.compress.vertical")) { [weak b] _ in
                b?.endWriting()
                b?.setBlockField(id, "chip", .bool(true))
            })
        }
        let sel = s.selectedRange
        let shown = b.marksShown
        out.append(UIAction(title: "Add a Nexus task", image: UIImage(systemName: "checkmark.circle.badge.plus")) { [weak b] _ in b?.addNexusTask(from: id, range: sel) })
        out.append(UIMenu(title: "Comments", image: UIImage(systemName: "text.bubble"), children: [
            UIAction(title: "Comment", image: UIImage(systemName: "text.bubble")) { [weak b] _ in b?.addComment(on: id, range: sel) },
            UIAction(title: "All comments", image: UIImage(systemName: "list.bullet.rectangle")) { [weak b] _ in b?.openComments() },
            UIAction(title: "Show comments", image: UIImage(systemName: "eye"), state: shown ? .on : .off) { [weak b] _ in b?.marksShown = !shown },
        ]))
        let push = it.json["push"]?.bool ?? false
        out.append(UIMenu(title: "Room", image: UIImage(systemName: "arrow.down.to.line"), children: [
            UIAction(title: "Make room", image: UIImage(systemName: "arrow.down.to.line")) { [weak b] _ in b?.makeRoom(id) },
            UIAction(title: "Push things below", image: UIImage(systemName: "arrow.down.square"), state: push ? .on : .off) { [weak b] _ in
                b?.setBlockField(id, "push", push ? nil : .bool(true))
            },
        ]))
        out.append(b.googleMenu(id)) // the block's Google Doc (BoardController+GoogleDocs.swift)
        let chem = it.json["chem"]?.bool ?? true
        out.append(UIMenu(title: "Options", image: UIImage(systemName: "gearshape"), children: [
            UIAction(title: "Cover with revision tape", subtitle: "A strip on each line; tap one to peek", image: UIImage(systemName: "rectangle.dashed")) { [weak b] _ in
                b?.endWriting()
                b?.tapeBlock(id)
            },
            UIAction(title: "Chemistry subscripts", image: UIImage(systemName: "flask"), state: chem ? .on : .off) { [weak b] _ in
                b?.setBlockField(id, "chem", chem ? .bool(false) : nil)
            },
        ]))
        out.append(UIAction(title: "\(c.words) words · \(c.characters) characters", attributes: .disabled) { _ in })
        out.append(UIMenu(options: .displayInline, children: [
            UIAction(title: "Delete block", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak b] _ in b?.deleteBlock(id) },
        ]))
        return out
    }
}

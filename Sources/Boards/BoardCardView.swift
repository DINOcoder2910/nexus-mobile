import UIKit
import NexusCore

/// How a card is laid out (the laptop's board/cards.css): 13 above, 16 beside and 12 under, a title in the display face, its words as a
/// text block's, then where it was read and up to three topics. The words' layouts are kept for the cards looked at last, their heights
/// for many more: a card's size has to be known everywhere on the board, its words only near the view.
@MainActor
enum CardLook {
    static let side: CGFloat = 16, top: CGFloat = 13, bottom: CGFloat = 12, foldPad: CGFloat = 11
    static let radius: CGFloat = 14
    static let wordSize: CGFloat = 15
    static let titleFont = UIFont.nx(16.5, .semibold, display: true)
    static let footFont = UIFont.nx(12)
    static let onFont = UIFont.nx(12, .medium)
    static let titleLine: CGFloat = 21.5
    static let footLine: CGFloat = 18
    static let maxPicture: CGFloat = 320
    /// the row under a card for "On 2 boards"
    static let onRow: CGFloat = 26
    static let gone = "This note isn't in your folder any more."

    // MARK: colours, by the board's look (not the window's)

    nonisolated static func back(_ name: String?, dark: Bool) -> UIColor {
        guard let c = CardColor(rawValue: name ?? "") else { return BlockLook.rgb(dark ? CardColor.plainDark : CardColor.plainLight) }
        return BlockLook.rgb(dark ? c.dark : c.light)
    }
    static func ink(_ dark: Bool) -> UIColor { BlockLook.rgb(dark ? "#EDEDEA" : "#1C1C1A") }
    static func muted(_ dark: Bool) -> UIColor { BlockLook.rgb(dark ? "#B4B4AE" : "#5F5F58") }
    static func faint(_ dark: Bool) -> UIColor { BlockLook.rgb(dark ? "#A0A09A" : "#6C6C65") }
    static func wash(_ dark: Bool) -> UIColor { dark ? UIColor(white: 1, alpha: 0.06) : UIColor(red: 20 / 255, green: 22 / 255, blue: 28 / 255, alpha: 0.05) }
    static func edge(_ dark: Bool) -> UIColor { dark ? UIColor(white: 1, alpha: 0.07) : UIColor(red: 20 / 255, green: 22 / 255, blue: 28 / 255, alpha: 0.07) }

    // MARK: words

    private static let layouts: NSCache<NSString, BlockTextLayout> = { let c = NSCache<NSString, BlockTextLayout>(); c.countLimit = 120; return c }()
    private static let heights: NSCache<NSString, NSNumber> = { let c = NSCache<NSString, NSNumber>(); c.countLimit = 4000; return c }()

    private static func key(_ words: String, _ width: CGFloat) -> NSString { "\(Int(width.rounded()))|\(words)" as NSString }

    static func words(_ s: String, width: CGFloat) -> BlockTextLayout {
        let k: NSString = key(s, width)
        if let l = layouts.object(forKey: k) { return l }
        var look = BlockLook(field: wordSize)
        look.chem = true // (as in a board's text block)
        let l = BlockTextLayout(md: s, look: look, width: width, padding: .zero, minWidth: 24, wrap: width)
        SourceFace.dress(l, s)
        layouts.setObject(l, forKey: k)
        heights.setObject(NSNumber(value: Double(l.size.height)), forKey: k)
        return l
    }

    /// How tall the words are, when they have been laid out before.
    static func knownHeight(_ s: String, width: CGFloat) -> CGFloat? {
        heights.object(forKey: key(s, width)).map { CGFloat($0.doubleValue) }
    }
    /// About how tall, until they are.
    static func guessedHeight(_ s: String, width: CGFloat) -> CGFloat {
        var lines: CGFloat = 0
        for l in s.components(separatedBy: "\n") { lines += max(1, (CGFloat(l.utf16.count) * 7.3 / max(1, width)).rounded(.up)) }
        return lines * 22.5
    }
    /// A formula's picture came in: what was laid out without it is laid out again.
    static func forgetLayouts() {
        layouts.removeAllObjects()
        heights.removeAllObjects()
    }

    static func titleText(_ s: String, color: UIColor, oneLine: Bool) -> NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = titleLine
        p.maximumLineHeight = titleLine
        p.lineBreakMode = oneLine ? .byTruncatingTail : .byWordWrapping
        return NSAttributedString(string: s, attributes: [.font: titleFont, .foregroundColor: color, .paragraphStyle: p])
    }
    static func small(_ s: String, _ font: UIFont, _ color: UIColor) -> NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byTruncatingTail
        return NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
    }

    // MARK: pictures

    private static let pictures: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 40; return c }()
    static func keptPicture(_ url: URL) -> UIImage? { pictures.object(forKey: url.path as NSString) }
    static func keep(_ i: UIImage, _ url: URL) { pictures.setObject(i, forKey: url.path as NSString) }
    /// The picture at the size a card shows it. Runs on any thread.
    nonisolated static func readPicture(_ url: URL) -> UIImage? {
        guard let img = UIImage(contentsOfFile: url.path) else { return nil }
        let k: CGFloat = 1280 / max(1, img.size.width, img.size.height)
        guard k < 1 else { return img }
        return img.preparingThumbnail(of: CGSize(width: img.size.width * k, height: img.size.height * k)) ?? img
    }
}

/// Where everything on a card is, in its own coordinates.
struct CardParts {
    struct Chip {
        var text: String
        var box: CGRect
        var isSource: Bool
    }
    var size = CGSize.zero
    /// as tall as its words would have it
    var natural: CGFloat = 0
    var picture: CGRect?
    var title = CGRect.zero
    var words: CGRect?
    /// less than the words need: they fade at the foot
    var cut = false
    var chips: [Chip] = []
    /// the words' real height is known
    var measured = true

    var source: CGRect? { chips.first { $0.isSource }?.box }
}

/// One card on the board. The board places it and handles touches (BoardController+Cards.swift); it draws again only when its item,
/// its note or the board's light or dark look changed, so a drag only moves it.
final class BoardCardView: UIView {
    /// Everything a card is drawn from.
    struct Shown: Equatable {
        var w: CGFloat
        var h: CGFloat?
        var fold: Bool
        var color: String?
        /// nil while it is being read, or when it can't be: the file's name stands for it
        var note: CardNote?
        var name: String
        /// the picture's own size, when it has one
        var picture: CGSize?
        var boards: Int
        var dark: Bool
    }

    private(set) var shown: Shown?
    private(set) var parts = CardParts()
    private let face = CardFace(frame: .zero)
    var pictureURL: URL?

    /// Close to what is on screen: only then are its words laid out and drawn.
    private(set) var near = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.cornerRadius = CardLook.radius
        layer.borderWidth = 1
        layer.shadowColor = UIColor(red: 20 / 255, green: 22 / 255, blue: 28 / 255, alpha: 1).cgColor
        layer.shadowRadius = 9
        layer.shadowOffset = CGSize(width: 0, height: 5)
        face.card = self
        face.isHidden = true
        addSubview(face)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Brings the card in line with what it shows. True when its size changed.
    @discardableResult
    func update(_ s: Shown, again: Bool = false) -> Bool {
        if s == shown, !again { return false }
        shown = s
        return layOut()
    }

    /// Near the view or not. True when its size changed (its words are laid out now).
    @discardableResult
    func setNear(_ on: Bool) -> Bool {
        guard on != near else { return false }
        near = on
        guard on else {
            face.isHidden = true
            face.layer.contents = nil
            return false
        }
        var moved = false
        if !parts.measured { moved = measure() }
        face.isHidden = false
        readPicture()
        face.setNeedsDisplay()
        return moved
    }

    /// Lays the words out now, wherever the card is. True when its size changed.
    @discardableResult
    func measure() -> Bool {
        guard let s = shown, !parts.measured else { return false }
        return layOut(measure: true)
    }

    private func layOut(measure: Bool = false) -> Bool {
        guard let s = shown else { return false }
        let was: CGSize = parts.size
        parts = Self.parts(s, measure: measure || near)
        frame = CGRect(origin: frame.origin, size: parts.size)
        let on: CGFloat = s.boards > 1 ? CardLook.onRow : 0
        face.frame = CGRect(x: 0, y: 0, width: parts.size.width, height: parts.size.height + on)
        backgroundColor = CardLook.back(s.color, dark: s.dark)
        layer.borderColor = CardLook.edge(s.dark).cgColor
        layer.shadowOpacity = s.dark ? 0.28 : 0.07
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: CardLook.radius).cgPath
        alpha = s.note?.missing == true ? 0.75 : 1
        if near { readPicture(); face.setNeedsDisplay() }
        return was != parts.size
    }

    /// How tall the card is at `width` when nothing is cut (its corner being dragged).
    static func natural(_ s: Shown, width: CGFloat) -> CGFloat {
        var x = s
        x.w = width
        x.h = nil
        return parts(x, measure: true).natural
    }

    /// `measure`: lay the words out if their height isn't known yet; else a guess stands in for it.
    static func parts(_ s: Shown, measure: Bool) -> CardParts {
        var p = CardParts()
        let inner: CGFloat = max(24, s.w - 2 * CardLook.side)
        let title: NSAttributedString = CardLook.titleText(Self.title(s), color: .black, oneLine: s.fold)
        if s.fold {
            p.title = CGRect(x: CardLook.side, y: CardLook.foldPad, width: inner, height: CardLook.titleLine)
            p.natural = p.title.maxY + CardLook.foldPad
            p.size = CGSize(width: s.w, height: p.natural)
            return p
        }
        var y: CGFloat = CardLook.top
        if let h = SourceFace.height(s.note, width: inner) {
            // something to watch, hear or read: its top (SourceCardFace.swift)
            let r = CGRect(x: CardLook.side, y: y, width: inner, height: h)
            p.picture = r
            y = r.maxY + 10
        } else if let pic = s.picture, pic.width > 0, pic.height > 0 {
            let r = CGRect(x: CardLook.side, y: y, width: inner, height: min(CardLook.maxPicture, inner * pic.height / pic.width))
            p.picture = r
            y = r.maxY + 10
        }
        let tall: CGFloat = title.boundingRect(with: CGSize(width: inner, height: 10_000), options: [.usesLineFragmentOrigin], context: nil).height
        p.title = CGRect(x: CardLook.side, y: y, width: inner, height: max(CardLook.titleLine, tall.rounded(.up)))
        y = p.title.maxY
        let words: String = Self.words(s)
        var wordsTall: CGFloat = 0
        if !words.isEmpty {
            if let h = CardLook.knownHeight(words, width: inner) { wordsTall = h }
            else if measure { wordsTall = CardLook.words(words, width: inner).size.height }
            else { wordsTall = CardLook.guessedHeight(words, width: inner); p.measured = false }
            y += 5
            p.words = CGRect(x: CardLook.side, y: y, width: inner, height: wordsTall)
            y += wordsTall
        }
        // the foot: where it was read, then its topics, in as many rows as they take
        var chips: [CardParts.Chip] = []
        var x: CGFloat = 0, row: CGFloat = 0
        func add(_ text: String, pad: CGFloat, source: Bool) {
            let w: CGFloat = min(inner, (text as NSString).size(withAttributes: [.font: CardLook.footFont]).width.rounded(.up) + 1 + 2 * pad)
            if x > 0, x + w > inner { x = 0; row += CardLook.footLine + 4 }
            chips.append(CardParts.Chip(text: text, box: CGRect(x: CardLook.side + x, y: row, width: w, height: CardLook.footLine), isSource: source))
            x += w + 8
        }
        if let n = s.note, !n.missing {
            let from: String = SourceCard.what(n) == nil ? n.sourceWords : "" // (its top says it)
            if !from.isEmpty { add(from, pad: 0, source: true) }
            for t in n.topics.prefix(3) { add(t, pad: 7, source: false) }
        }
        let foot: CGFloat = chips.isEmpty ? 0 : row + CardLook.footLine
        if foot > 0 { y += 10 }
        p.natural = (y + foot + CardLook.bottom).rounded(.up)
        let h: CGFloat = s.h.map { max(CGFloat(BoardCards.minHeight), $0) } ?? p.natural
        p.size = CGSize(width: s.w, height: h)
        let footTop: CGFloat = h - CardLook.bottom - foot
        for i in chips.indices { chips[i].box.origin.y += footTop }
        p.chips = chips
        if var r = p.words {
            let room: CGFloat = max(0, footTop - (foot > 0 ? 10 : 0) - r.minY)
            if room < r.height - 1 { r.size.height = room; p.cut = true }
            p.words = r
        }
        return p
    }

    static func title(_ s: Shown) -> String {
        guard let n = s.note else { return s.name }
        return n.title.isEmpty ? (n.missing ? s.name : "Untitled") : n.title
    }
    static func words(_ s: Shown) -> String {
        guard let n = s.note else { return "" }
        return n.missing ? CardLook.gone : n.shownText
    }

    // MARK: touches (points in the card's own coordinates)

    /// The line of `shownText` whose checkbox is under a point.
    func taskLine(at p: CGPoint) -> Int? {
        guard let s = shown, s.note?.missing == false, let r = parts.words, r.insetBy(dx: -10, dy: 0).contains(p) else { return nil }
        return CardLook.words(Self.words(s), width: r.width).taskLine(at: CGPoint(x: p.x - r.minX, y: p.y - r.minY))
    }

    /// The card's chip among its words under a point, and its box.
    func card(at p: CGPoint) -> (ref: String, box: CGRect)? {
        guard let s = shown, s.note?.missing == false, let r = parts.words, r.contains(p),
              let hit = CardLook.words(Self.words(s), width: r.width).card(at: CGPoint(x: p.x - r.minX, y: p.y - r.minY)) else { return nil }
        return (hit.ref, hit.box.offsetBy(dx: r.minX, dy: r.minY))
    }

    /// "On 2 boards", under the card.
    var onBox: CGRect? {
        guard let s = shown, s.boards > 1 else { return nil }
        let w: CGFloat = (Self.onWords(s) as NSString).size(withAttributes: [.font: CardLook.onFont]).width
        return CGRect(x: CardLook.side, y: parts.size.height + 6, width: w.rounded(.up) + 1, height: 16)
    }
    static func onWords(_ s: Shown) -> String { "On \(s.boards) boards" }

    // MARK: drawing

    /// Drawn sharp at the board's zoom (as TextBlockView); a board zoomed far out needs fewer pixels.
    func setRenderScale(_ zoom: CGFloat) {
        let screen: CGFloat = max(1, traitCollection.displayScale)
        var k: CGFloat = max(0.5, min(zoom, 4)) * screen
        let area: CGFloat = max(1, face.bounds.width * face.bounds.height)
        k = max(1, min(k, (16_000_000 / area).squareRoot()))
        guard abs(face.contentScaleFactor - k) > 0.01 else { return }
        face.contentScaleFactor = k
        if near { face.setNeedsDisplay() }
    }

    fileprivate var picture: UIImage? { pictureURL.flatMap { CardLook.keptPicture($0) } }

    private func readPicture() {
        guard parts.picture != nil, let url = pictureURL, CardLook.keptPicture(url) == nil else { return }
        Task { [weak self] in
            guard await SourcePictures.there(url) else { return }
            let img: UIImage? = await Task.detached(priority: .userInitiated) { CardLook.readPicture(url) }.value
            guard let img else { return }
            CardLook.keep(img, url)
            self?.face.setNeedsDisplay()
        }
    }

    /// Drawn at once for a picture of the board (Share as PDF, its thumbnail): near or not, light on white paper, its picture read here.
    func forPicture() {
        guard let s = shown else { return }
        if let url = pictureURL, parts.picture != nil, CardLook.keptPicture(url) == nil, let img = CardLook.readPicture(url) { CardLook.keep(img, url) }
        near = true
        var light: Shown = s
        light.dark = false
        light.boards = 0
        overrideUserInterfaceStyle = .light
        updateTraitsIfNeeded()
        update(light, again: true)
        face.isHidden = false
        face.layer.setNeedsDisplay()
        face.layer.displayIfNeeded()
    }
    /// The board's own look again after `forPicture`.
    func backOnBoard(_ s: Shown) {
        overrideUserInterfaceStyle = .unspecified
        update(s, again: true)
    }
}

/// A card's words, title and foot, drawn as one picture.
private final class CardFace: UIView {
    weak var card: BoardCardView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(_ rect: CGRect) {
        guard let card, let s = card.shown, let ctx = UIGraphicsGetCurrentContext() else { return }
        let p: CardParts = card.parts
        ctx.saveGState()
        ctx.clip(to: CGRect(origin: .zero, size: p.size))
        if let r = p.picture, let n = s.note, SourceCard.what(n) != nil {
            SourceFace.draw(n, in: r, dark: s.dark, image: card.picture, ctx)
        } else if let r = p.picture {
            ctx.saveGState()
            UIBezierPath(roundedRect: r, cornerRadius: 8).addClip()
            if let img = card.picture, img.size.width > 0, img.size.height > 0 {
                let k: CGFloat = max(r.width / img.size.width, r.height / img.size.height)
                let size = CGSize(width: img.size.width * k, height: img.size.height * k)
                img.draw(in: CGRect(x: r.midX - size.width / 2, y: r.midY - size.height / 2, width: size.width, height: size.height))
            } else {
                CardLook.wash(s.dark).setFill()
                ctx.fill(r)
            }
            ctx.restoreGState()
        }
        CardLook.titleText(BoardCardView.title(s), color: CardLook.ink(s.dark), oneLine: s.fold)
            .draw(with: p.title, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        if let r = p.words, r.height > 0 { drawWords(s, p, r, ctx) }
        for c in p.chips {
            if c.isSource {
                CardLook.small(c.text, CardLook.footFont, CardLook.muted(s.dark)).draw(with: lined(c.box), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            } else {
                CardLook.wash(s.dark).setFill()
                UIBezierPath(roundedRect: c.box, cornerRadius: c.box.height / 2).fill()
                CardLook.small(c.text, CardLook.footFont, CardLook.faint(s.dark))
                    .draw(with: lined(c.box.insetBy(dx: 7, dy: 0)), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            }
        }
        ctx.restoreGState()
        if let on = card.onBox { CardLook.small(BoardCardView.onWords(s), CardLook.onFont, CardLook.muted(s.dark)).draw(at: on.origin) }
    }

    /// A foot's words in the middle of their row.
    private func lined(_ r: CGRect) -> CGRect {
        let h: CGFloat = CardLook.footFont.lineHeight
        return CGRect(x: r.minX, y: r.minY + (r.height - h) / 2, width: r.width, height: h + 1)
    }

    private func drawWords(_ s: BoardCardView.Shown, _ p: CardParts, _ r: CGRect, _ ctx: CGContext) {
        let l: BlockTextLayout = CardLook.words(BoardCardView.words(s), width: r.width)
        ctx.saveGState()
        ctx.clip(to: CGRect(x: r.minX - 10, y: r.minY, width: r.width + 20, height: r.height))
        if p.cut { ctx.beginTransparencyLayer(auxiliaryInfo: nil) }
        ctx.saveGState()
        ctx.translateBy(x: r.minX, y: r.minY)
        l.draw(in: ctx)
        ctx.restoreGState()
        if p.cut {
            let ends = [UIColor.black.cgColor, UIColor.clear.cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: ends, locations: [0, 1]) {
                ctx.setBlendMode(.destinationIn)
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: max(r.minY, r.maxY - 28)), end: CGPoint(x: 0, y: r.maxY),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            ctx.endTransparencyLayer()
        }
        ctx.restoreGState()
    }
}

import UIKit
import NexusCore

/// Where everything is in the top of a card of something to watch, hear or read (the laptop's sources/SourceCard.tsx, laid out for
/// touch), in the slot's own coordinates. The drawn card and the live player over it are both laid out from this, so nothing moves as
/// it starts.
@MainActor
struct SourceLayout {
    enum Spot: String { case play, scrub, back, on, speed, read, episodes, outside, open }

    var what: SourceCard.What
    var size: CGSize
    var picture: CGRect?
    var by = CGRect.zero
    /// an episode's line, and the times under it
    var line = CGRect.zero
    var times = CGRect.zero
    /// what can be touched, as large as it is drawn
    var spots: [(spot: Spot, box: CGRect)] = []
    /// where "Note at 1:14" comes while it plays
    var note = CGRect.zero

    static let byFont = UIFont.nx(13)
    static let actFont = UIFont.nx(13, .medium)
    static let timeFont = UIFont.nx(12)
    static let gap: CGFloat = 5, row: CGFloat = 28

    init?(_ n: CardNote, width w: CGFloat) {
        guard let what = SourceCard.what(n) else { return nil }
        self.what = what
        func wide(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: Self.actFont]).width.rounded(.up) + 16 }
        switch what {
        case .video:
            let p = CGRect(x: 0, y: 0, width: w, height: (w * 9 / 16).rounded())
            picture = p
            let y: CGFloat = p.maxY + Self.gap
            size = CGSize(width: w, height: y + Self.row)
            let k: CGFloat = min(52, p.height * 0.6)
            spots = [(.play, CGRect(x: p.midX - k / 2, y: p.midY - k / 2, width: k, height: k))]
            by = CGRect(x: 0, y: y, width: w, height: Self.row)
            note = CGRect(x: max(0, w - 36 - 128), y: y, width: min(128, w - 36), height: Self.row)
        case .page:
            var y: CGFloat = 0, x: CGFloat = 0, h: CGFloat = Self.row
            if n.pic != nil {
                let p = CGRect(x: 0, y: 0, width: w, height: (w * 9 / 16).rounded())
                picture = p
                y = p.maxY + Self.gap
            } else {
                // (no picture: a small one drawn beside the words)
                picture = CGRect(x: 0, y: 0, width: 44, height: 44)
                x = 56
                h = 44
            }
            size = CGSize(width: w, height: y + h)
            var right: CGFloat = w
            let read: CGFloat = wide("Read")
            right -= read
            spots = [(.read, CGRect(x: right, y: y, width: read, height: h))]
            if SourceCard.isShow(n.url) {
                let pick: CGFloat = min(wide("Pick an episode"), right - x)
                right -= pick
                spots.append((.episodes, CGRect(x: right, y: y, width: pick, height: h)))
            }
            by = CGRect(x: x, y: y, width: max(0, right - x - 4), height: h)
        case .sound:
            var x: CGFloat = 0
            if w >= 230 { picture = CGRect(x: 0, y: 0, width: 58, height: 58); x = 70 }
            let out: CGFloat = n.url == nil ? 0 : 28
            by = CGRect(x: x, y: 0, width: w - x - out, height: 20)
            if out > 0 { spots.append((.outside, CGRect(x: w - out, y: 0, width: out, height: 20))) }
            line = CGRect(x: x, y: 20, width: w - x, height: 22)
            times = CGRect(x: x, y: 42, width: w - x, height: 16)
            spots.append((.scrub, line))
            var at: CGFloat = 0
            let keys: [(Spot, CGFloat)] = [(.back, 44), (.play, 44), (.on, 44), (.speed, 48)]
            for (k, kw) in keys where at + kw <= w {
                spots.append((k, CGRect(x: at, y: 62, width: kw, height: 44)))
                at += kw
            }
            note = CGRect(x: min(at + 2, w), y: 62, width: max(0, w - at - 2), height: 44)
            size = CGSize(width: w, height: 106)
        case .book:
            size = CGSize(width: w, height: 66)
            picture = CGRect(x: 8, y: 8, width: 38, height: 50)
            by = CGRect(x: 58, y: 8, width: max(0, w - 66), height: 50)
            spots = [(.open, CGRect(origin: .zero, size: size))]
        }
    }

    func box(_ s: Spot) -> CGRect? { spots.first { $0.spot == s }?.box }

    /// What a finger at `p` is on: each at least 44 points of the board either way, the nearest when two reach it.
    func hit(_ p: CGPoint) -> Spot? {
        var best: (Spot, CGFloat)?
        for (s, b) in spots {
            let r = b.insetBy(dx: -max(0, 44 - b.width) / 2, dy: -max(0, 44 - b.height) / 2)
            guard r.contains(p) else { continue }
            // (how far it is from the drawn box itself, so a neighbour's margin never wins over it)
            let dx = max(0, b.minX - p.x, p.x - b.maxX), dy = max(0, b.minY - p.y, p.y - b.maxY)
            let d: CGFloat = dx + dy
            if best == nil || d < best!.1 { best = (s, d) }
        }
        return best?.0
    }
}

/// The top of such a card, drawn: before it plays there is no player and no web view, so the pencil writes over it as over any card.
@MainActor
enum SourceFace {
    /// How tall it is on a card (nil: not such a card).
    static func height(_ n: CardNote?, width: CGFloat) -> CGFloat? { n.flatMap { SourceLayout($0, width: width) }?.size.height }

    static func draw(_ n: CardNote, in slot: CGRect, dark: Bool, image: UIImage?, _ ctx: CGContext) {
        guard let l = SourceLayout(n, width: slot.width) else { return }
        ctx.saveGState()
        ctx.translateBy(x: slot.minX, y: slot.minY)
        defer { ctx.restoreGState() }
        let ink = CardLook.ink(dark), muted = CardLook.muted(dark)
        switch l.what {
        case .video:
            picture(l.picture!, image, "play.rectangle", dark, ctx)
            if let b = l.box(.play) {
                UIColor(red: 20 / 255, green: 22 / 255, blue: 28 / 255, alpha: 0.72).setFill()
                UIBezierPath(ovalIn: b).fill()
                icon("play.fill", b.width * 0.38, .white, in: b.offsetBy(dx: b.width * 0.03, dy: 0))
            }
            if let len = n.length, len >= 1, let p = l.picture { badge(SourceCard.clock(len), p) }
            text(SourceCard.by(n), SourceLayout.byFont, muted, l.by)
        case .page:
            picture(l.picture!, n.pic == nil ? nil : image, "globe", dark, ctx)
            text(SourceCard.by(n), SourceLayout.byFont, muted, l.by)
            if let b = l.box(.read) { text("Read", SourceLayout.actFont, ink, b, .center) }
            if let b = l.box(.episodes) { text("Pick an episode", SourceLayout.actFont, ink, b, .center) }
        case .sound:
            if let p = l.picture { picture(p, image, "mic", dark, ctx) }
            text(SourceCard.by(n), SourceLayout.byFont, muted, l.by)
            if let b = l.box(.outside) { icon("arrow.up.right.square", 14, muted, in: b) }
            let at: Double = SourceHeard.to(n.id), len: Double = n.length ?? 0
            let part: CGFloat = len > 0 ? CGFloat(min(1, at / len)) : 0
            let bar = CGRect(x: l.line.minX, y: l.line.midY - 2, width: l.line.width, height: 4)
            CardLook.edge(dark).withAlphaComponent(dark ? 0.2 : 0.14).setFill()
            UIBezierPath(roundedRect: bar, cornerRadius: 2).fill()
            accent(dark).setFill()
            UIBezierPath(roundedRect: CGRect(x: bar.minX, y: bar.minY, width: bar.width * part, height: 4), cornerRadius: 2).fill()
            UIBezierPath(ovalIn: CGRect(x: bar.minX + (bar.width - 14) * part, y: bar.midY - 7, width: 14, height: 14)).fill()
            text(SourceCard.clock(at), SourceLayout.timeFont, CardLook.faint(dark), l.times)
            if len > 0 { text(SourceCard.clock(len), SourceLayout.timeFont, CardLook.faint(dark), l.times, .right) }
            if let b = l.box(.back) { icon("gobackward.15", 21, ink, in: b) }
            if let b = l.box(.on) { icon("goforward.30", 21, ink, in: b) }
            if let b = l.box(.play) {
                let d = CGRect(x: b.midX - 18, y: b.midY - 18, width: 36, height: 36)
                ink.setFill()
                UIBezierPath(ovalIn: d).fill()
                icon("play.fill", 15, CardLook.back(nil, dark: dark), in: d.offsetBy(dx: 1, dy: 0))
            }
            if let b = l.box(.speed) { text(SourceCard.speedWords(SourceHeard.speed), SourceLayout.actFont, ink, b, .center) }
        case .book:
            CardLook.wash(dark).setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: l.size), cornerRadius: 10).fill()
            let book: BookPage.Book? = SourceBooks.book(n.source)
            picture(l.picture!, image, "book.closed", dark, ctx, radius: 5)
            text(book?.title ?? SourceCard.fileName(n.source ?? ""), UIFont.nx(14, .semibold), ink, CGRect(x: l.by.minX, y: l.by.minY + 5, width: l.by.width, height: 20))
            var bits: [String] = []
            if let who = n.place ?? n.page.map({ "Page \($0)" }) ?? n.by ?? book?.author, !who.isEmpty { bits.append(who) }
            if let p = book?.progress { bits.append(p) }
            text(bits.joined(separator: " · "), SourceLayout.byFont, muted, CGRect(x: l.by.minX, y: l.by.minY + 26, width: l.by.width, height: 18))
        }
    }

    static func accent(_ dark: Bool) -> UIColor { Kit.ui.accent.resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light)) }

    /// Its picture filling the box, or a quiet drawn one (none, offline, not come yet).
    private static func picture(_ r: CGRect, _ img: UIImage?, _ symbol: String, _ dark: Bool, _ ctx: CGContext, radius: CGFloat = 9) {
        ctx.saveGState()
        UIBezierPath(roundedRect: r, cornerRadius: radius).addClip()
        if let img, img.size.width > 0, img.size.height > 0 {
            let k: CGFloat = max(r.width / img.size.width, r.height / img.size.height)
            let s = CGSize(width: img.size.width * k, height: img.size.height * k)
            img.draw(in: CGRect(x: r.midX - s.width / 2, y: r.midY - s.height / 2, width: s.width, height: s.height))
        } else {
            CardLook.wash(dark).setFill()
            ctx.fill(r)
            // (a video's play button stands in the middle of it already)
            if symbol != "play.rectangle" { icon(symbol, min(26, r.width * 0.45), CardLook.faint(dark), in: r) }
        }
        ctx.restoreGState()
    }

    private static func badge(_ s: String, _ p: CGRect) {
        let w: CGFloat = (s as NSString).size(withAttributes: [.font: SourceLayout.timeFont]).width.rounded(.up) + 12
        let r = CGRect(x: p.maxX - 7 - w, y: p.maxY - 7 - 18, width: w, height: 18)
        UIColor(red: 20 / 255, green: 22 / 255, blue: 28 / 255, alpha: 0.78).setFill()
        UIBezierPath(roundedRect: r, cornerRadius: 5).fill()
        text(s, SourceLayout.timeFont, .white, r, .center)
    }

    private static func icon(_ name: String, _ size: CGFloat, _ color: UIColor, in r: CGRect) {
        guard let i = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .regular))?.withTintColor(color, renderingMode: .alwaysOriginal) else { return }
        i.draw(in: CGRect(x: r.midX - i.size.width / 2, y: r.midY - i.size.height / 2, width: i.size.width, height: i.size.height))
    }

    private static func text(_ s: String, _ font: UIFont, _ color: UIColor, _ r: CGRect, _ align: NSTextAlignment = .left) {
        guard r.width > 4, !s.isEmpty else { return }
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byTruncatingTail
        p.alignment = align
        let h: CGFloat = font.lineHeight.rounded(.up)
        NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
            .draw(with: CGRect(x: r.minX, y: r.midY - h / 2, width: r.width, height: h + 1), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
    }

    // MARK: moments in the card's words

    /// A moment in the words is a small time to press, not a link. Only its colours change: the words keep their size.
    static func dress(_ l: BlockTextLayout, _ words: String) {
        let ink = UIColor { CardLook.ink($0.userInterfaceStyle == .dark) }
        for m in SourceCard.moments(words) where NSMaxRange(m.link) <= l.storage.length {
            l.storage.removeAttribute(.underlineStyle, range: m.link)
            l.storage.addAttributes([.backgroundColor: BlockLook.codeBack, .foregroundColor: ink], range: m.shown)
        }
    }
}

extension BoardCardView {
    /// The card's top, when it is of something to watch, hear or read.
    var sourceSlot: (box: CGRect, layout: SourceLayout)? {
        guard let s = shown, !s.fold, let n = s.note, let r = parts.picture, let l = SourceLayout(n, width: r.width) else { return nil }
        return (r, l)
    }

    /// The moments in its words that show, each where it is on the card.
    var moments: [(moment: SourceCard.Moment, box: CGRect)] {
        guard near, let s = shown, let n = s.note, let r = parts.words, [.video, .sound].contains(SourceCard.what(n)) else { return [] }
        let words: String = Self.words(s), found = SourceCard.moments(words)
        guard !found.isEmpty else { return [] }
        let l: BlockTextLayout = CardLook.words(words, width: r.width)
        return found.compactMap { m in
            let b: CGRect = l.rect(of: m.shown).offsetBy(dx: r.minX, dy: r.minY)
            return b.isNull || b.midY > r.maxY ? nil : (m, b)
        }
    }

    /// Drawn again as it is: what its top says is kept outside the note (where he stopped, a book's place).
    func redrawSource() { if let s = shown { update(s, again: true) } }
}

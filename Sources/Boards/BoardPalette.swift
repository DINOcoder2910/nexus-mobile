import UIKit
import NexusCore

/// The board's palette as drawn (the laptop's board/things.css `data-pal`): what sections, mind maps and arrows mix their colours from.
/// The colours are the board's look's (`dark`), not the window's.
enum BoardPalette {
    static let night = BlockLook.rgb("#1C1C1E")

    static func hue(_ c: CardColor?) -> UIColor { BlockLook.rgb(c?.hex ?? "#8A8A82") }

    /// `share` of `a`, the rest `b`.
    static func mix(_ a: UIColor, _ share: CGFloat, _ b: UIColor) -> UIColor {
        var p: (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) = (0, 0, 0, 0), q: (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) = (0, 0, 0, 0)
        a.getRed(&p.r, green: &p.g, blue: &p.b, alpha: &p.a)
        b.getRed(&q.r, green: &q.g, blue: &q.b, alpha: &q.a)
        let rest: CGFloat = 1 - share
        let r: CGFloat = p.r * share + q.r * rest
        let g: CGFloat = p.g * share + q.g * rest
        let bl: CGFloat = p.b * share + q.b * rest
        return UIColor(red: r, green: g, blue: bl, alpha: 1)
    }

    static func solid(_ hue: UIColor, dark: Bool) -> UIColor { dark ? mix(hue, 0.28, night) : mix(hue, 0.17, .white) }
    static func line(_ hue: UIColor, dark: Bool) -> UIColor { dark ? mix(hue, 0.55, night) : mix(hue, 0.48, .white) }
    static func ink(_ hue: UIColor, dark: Bool) -> UIColor { dark ? mix(hue, 0.42, .white) : mix(hue, 0.58, .black) }
}

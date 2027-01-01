import SwiftUI
import UIKit

/// The Nexus kit, the same on the laptop, the iPad and the iPhone: its values are the tokens in Tokens.swift, written from nexus
/// design/tokens.json (Dec 20 2026), never typed here (the new-look picks, Nov 20 2026; project files new-look/mockups/kit.png):
/// - surfaces are told apart by tone, not lines: page, rests (a card, the sidebar), hover and chips, selected, one line where a line
///   is needed, and the board's paper;
/// - colour is spent in four places only: the accent (green, one primary action), Claude (blue), due and partly (amber), late and
///   delete (red), plus the key date's gold; a subject's own colour is the thread that connects it everywhere;
/// - type: Gabarito for titles and figures, Onest for the rest (KitFonts);
/// - shape: radii 14 for surfaces, 10 for controls, 8 for chips, 12 for menus, on a 4 pt grid; one spring for everything that moves,
///   and nothing moves on its own.
enum Kit {
    // MARK: surfaces

    static let page = Theme.dynamic(Tok.page)
    static let rests = Theme.dynamic(Tok.rests)
    static let hover = Theme.dynamic(Tok.hover)
    static let selected = Theme.dynamic(Tok.selected)
    static let line = Theme.dynamic(Tok.line)
    static let paper = Theme.dynamic(Tok.paper)

    // MARK: words

    static let ink = Theme.dynamic(Tok.ink)
    static let muted = Theme.dynamic(Tok.muted)
    static let faint = Theme.dynamic(Tok.faint)

    // MARK: colour's washes (a chip's or a done unit's background)

    static let accentWash = Theme.dynamic(Tok.accentWash)
    /// words on the accent
    static let onAccent = Theme.dynamic(Tok.onAccent)
    static let warnWash = Theme.dynamic(Tok.warnWash)
    static let lateWash = Theme.dynamic(Tok.lateWash)
    /// The default ink: navy, the first of the pen's colours in the new look.
    static let defaultInk = "#1D2650"

    // MARK: shape

    static let surfaceRadius = Tok.surfaceRadius
    static let controlRadius = Tok.controlRadius
    static let chipRadius = Tok.chipRadius
    static let menuRadius = Tok.menuRadius

    // MARK: motion

    /// The one spring: everything that moves moves with it.
    static let spring = Animation.spring(response: Tok.spring.response, dampingFraction: Tok.spring.damping)
    /// A quicker one, for a press or a small change of state.
    static let snap = Animation.spring(response: Tok.snap.response, dampingFraction: Tok.snap.damping)

    /// The same colours for UIKit (the board's bar, the quick ring).
    enum ui {
        static let page = Theme.uiDynamic(Tok.page)
        static let rests = Theme.uiDynamic(Tok.rests)
        static let hover = Theme.uiDynamic(Tok.hover)
        static let selected = Theme.uiDynamic(Tok.selected)
        static let line = Theme.uiDynamic(Tok.line)
        static let ink = Theme.uiDynamic(Tok.ink)
        static let muted = Theme.uiDynamic(Tok.muted)
        static let accent = Theme.uiDynamic(Tok.accent)
        static let accentWash = Theme.uiDynamic(Tok.accentWash)
    }
}

extension Theme {
    /// A light and dark pair as a UIColor.
    /// A token's light and dark pair (Tokens.swift) as a UIColor.
    static func uiDynamic(_ pair: (light: String, dark: String)) -> UIColor { uiDynamic(light: pair.light, dark: pair.dark) }
    static func uiDynamic(light: String, dark: String) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? uiColor(dark) : uiColor(light) }
    }
}

/// The kit's buttons: the accent for the one primary action, a tone for the rest, Claude's blue tint for anything Claude does.
struct KitButtonStyle: ButtonStyle {
    enum Kind { case primary, tone, claude, plain }
    var kind: Kind = .tone
    var small = false

    func makeBody(configuration: Configuration) -> some View {
        ShortWhole { HStack { configuration.label } }
            .font(.nx(small ? .subheadline : .callout, .medium))
            .foregroundStyle(foreground)
            .padding(.horizontal, small ? 10 : 14)
            .frame(minHeight: small ? 30 : 36)
            .background(background, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            // (a plain one has no background to press: only its words took the finger)
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(Kit.snap, value: configuration.isPressed)
    }

    private var foreground: Color {
        switch kind {
        case .primary: return Kit.onAccent
        case .tone, .plain: return Kit.ink
        case .claude: return Theme.claude
        }
    }

    private var background: Color {
        switch kind {
        case .primary: return Theme.accent
        case .tone: return Kit.hover
        case .claude: return Theme.claudeTint
        case .plain: return .clear
        }
    }
}

/// A button's words never break inside one: in a tight row on the iPhone "Tomorrow" was drawn as "Tomorro / w". A label up to `cap`
/// points wide keeps its one line and the row's other words give way; a longer one still wraps between its words.
struct ShortWhole: Layout {
    var cap: CGFloat = 100

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let s = subviews.first else { return .zero }
        return s.sizeThatFits(asked(proposal, s))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }

    private func asked(_ p: ProposedViewSize, _ s: LayoutSubview) -> ProposedViewSize {
        guard let w = p.width else { return p }
        let whole = s.sizeThatFits(.unspecified).width
        return ProposedViewSize(width: whole <= cap ? max(w, whole) : w, height: p.height)
    }
}

/// The kit's button in a redrawn screen: it looks the same and takes the press on at least `space.tap`.
struct KitTapStyle: ButtonStyle {
    var kind: KitButtonStyle.Kind = .tone
    var small = true
    /// another least side than the spacing's
    var least: CGFloat?
    @Environment(\.space) private var space

    func makeBody(configuration: Configuration) -> some View {
        KitButtonStyle(kind: kind, small: small).makeBody(configuration: configuration)
            .frame(minWidth: least ?? space.tap, minHeight: least ?? space.tap)
            .contentShape(Rectangle())
    }
}

extension ButtonStyle where Self == KitButtonStyle {
    static var kit: KitButtonStyle { KitButtonStyle() }
    static var kitPrimary: KitButtonStyle { KitButtonStyle(kind: .primary) }
    static var kitClaude: KitButtonStyle { KitButtonStyle(kind: .claude) }
}

extension View {
    /// A surface at rest: the kit's tone and radius, no line.
    func kitSurface(_ fill: Color = Kit.rests, radius: CGFloat = Kit.surfaceRadius) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// The kit's switch (Week | Month, Draw | Insert | View): the picked one lifts onto the page's tone, the rest rest on the switch.
struct KitSwitch<T: Hashable>: View {
    let items: [(T, String)]
    @Binding var selection: T
    /// 44 points to press on each segment (the redrawn screens)
    var tall = false
    /// each segment's id for a UI test
    var ids: [String] = []
    /// less room beside each word, where the whole wouldn't fit
    var tight = false
    @Namespace private var lift

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items.indices, id: \.self) { i in
                let value = items[i].0, title = items[i].1
                let on = value == selection
                Button {
                    withAnimation(Kit.spring) { selection = value }
                } label: {
                    Text(title)
                        .font(.nx(.subheadline, on ? .semibold : .regular))
                        .foregroundStyle(on ? Kit.ink : Kit.muted)
                        .padding(.horizontal, tight ? 7 : 12)
                        .frame(height: tall ? 38 : 30)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Kit.page)
                                    .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "lift", in: lift)
                            }
                        }
                        .padding(.vertical, tall ? 3 : 0)
                        .contentShape(Rectangle()) // (the whole segment takes the press, not only its letters)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .modifier(NamedPart(id: i < ids.count ? ids[i] : nil))
                .id(value)
            }
        }
        .padding(.horizontal, 3)
        .padding(.vertical, tall ? 0 : 3)
        .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
    }
}

/// An id where there is one: an empty one would take the place of an id set on the whole.
private struct NamedPart: ViewModifier {
    let id: String?
    func body(content: Content) -> some View {
        if let id { content.accessibilityIdentifier(id) } else { content }
    }
}
